# Action1 Public Repository Material
# Subject to TERMS_OF_USE.md (https://github.com/Action1Corp/APIScripts/blob/main/TERMS_OF_USE.md)
# Provided AS IS
# Use at your own risk
# Review and test before production deployment
# © Action1 Corporation

<#
Core HTTP 429 retry logic for PowerShell 5.1.

Invoke-WebRequest must use ErrorAction = 'Stop', so HTTP 429 is handled in catch.
Expected response JSON: { "details": { "retry_after": 5 } }

Default values below call the /me endpoint.
Replace <TOKEN> with a valid API access token before running the snippet.
The Uri is only an example. Build it as: <region base Uri> + <endpoint path>.

Region base Uri examples:
NorthAmerica  https://app.action1.com/api/3.0
NorthAmerica2 https://app.na-2.action1.com/api/3.0
NorthAmerica3 https://app.na-3.action1.com/api/3.0
Europe        https://app.eu.action1.com/api/3.0
Europe2       https://app.eu-2.action1.com/api/3.0
Australia     https://app.au.action1.com/api/3.0
UnitedKingdom https://app.uk.action1.com/api/3.0

These URLs use the default API version, 3.0. PSAction1 can select API 4.0 for
ETP. In an already configured PSAction1 session, Get-Action1BaseUri returns the
regional base URI including the selected API version, or no output if unset.
It does not configure the region. Alternatively, set the standalone URI below.

Values to replace or tune:
<TOKEN>                API access token.
$baseUri               Region-specific Action1 API base Uri.
$endpointPath          Final API endpoint path to call.
$max429Retries         Maximum number of 429 retry attempts before throwing.
$baseRetryDelaySeconds Fallback delay seed when retry_after is missing.
#>

$headers = New-Object "System.Collections.Generic.Dictionary[[String],[String]]"
$headers.Add("Accept", "application/json")
$headers.Add("Authorization", "Bearer <TOKEN>")

$baseUri = 'https://app.action1.com/api/3.0'
$endpointPath = '/me'

$invokeWebRequestParams = @{
    Uri             = "$baseUri$endpointPath"
    Method          = 'GET'
    Headers         = $headers
    UseBasicParsing = $true
    ErrorAction     = 'Stop'
}

$max429Retries = 3
$baseRetryDelaySeconds = 2
$retry429Count = 0

while ($true) {
    try {
        return (Invoke-WebRequest @invokeWebRequestParams).Content
    }
    catch {
        $requestError = $_
        $response = $null
        $statusCode = $null

        if ($requestError.Exception.PSObject.Properties['Response']) {
            $response = $requestError.Exception.Response
        }

        if ($null -ne $response -and $response.PSObject.Properties['StatusCode']) {
            $statusCode = $response.StatusCode -as [int]
        }

        # Parse JSON response body. ErrorDetails.Message is the fallback source.
        $responseBody = $null
        if ($requestError.ErrorDetails) {
            $responseBody = $requestError.ErrorDetails.Message
        }
        $reader = $null

        try {
            if ($response -is [System.Net.WebResponse]) {
                $stream = $response.GetResponseStream()

                if ($stream) {
                    $reader = New-Object System.IO.StreamReader($stream)
                    $streamBody = $reader.ReadToEnd()

                    if (-not [string]::IsNullOrWhiteSpace($streamBody)) {
                        $responseBody = $streamBody
                    }
                }
            }
        }
        catch {
            # Keep ErrorDetails.Message if the stream is unavailable or unreadable.
            $responseBody = $null
            if ($requestError.ErrorDetails) {
                $responseBody = $requestError.ErrorDetails.Message
            }
        }
        finally {
            if ($reader) {
                $reader.Dispose()
            }
        }

        $responseJson = $null
        if (-not [string]::IsNullOrWhiteSpace($responseBody)) {
            try {
                $responseJson = ConvertFrom-Json -InputObject $responseBody `
                    -ErrorAction Stop
            }
            catch {
                $responseJson = $null
            }
        }

        if (
            $null -eq $statusCode -and $null -ne $responseJson -and
            $responseJson.PSObject.Properties['status']
        ) {
            $parsedStatusCode = 0
            if ([int]::TryParse([string]$responseJson.status, [ref]$parsedStatusCode)) {
                $statusCode = $parsedStatusCode
            }
        }

        if ($statusCode -ne 429) {
            throw
        }

        if ($retry429Count -ge $max429Retries) {
            throw "HTTP 429 retry limit reached after $retry429Count retries."
        }

        $retryAfterSeconds = $null
        if ($null -ne $responseJson -and $responseJson.PSObject.Properties['details']) {
            $details = $responseJson.details

            if ($null -ne $details -and $details.PSObject.Properties['retry_after']) {
                $retryAfter = 0
                $parsedRetryAfter = [int]::TryParse(
                    [string]$details.retry_after,
                    [ref]$retryAfter
                )

                if ($parsedRetryAfter -and $retryAfter -gt 0) {
                    $retryAfterSeconds = $retryAfter
                }
            }
        }

        if ($null -eq $retryAfterSeconds) {
            $retryAfterSeconds = [int](
                [Math]::Pow(2, $retry429Count) * $baseRetryDelaySeconds
            )
        }

        $retry429Count++
        Start-Sleep -Seconds $retryAfterSeconds -ErrorAction Stop
    }
}
