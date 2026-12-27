# Name: Update-Action1EndpointCustomAttributeFromAD.ps1
# Description: Copies an Active Directory computer attribute to an Action1 custom attribute.

# Documentation: https://www.action1.com/documentation/add-custom-packages-to-app-store/
# Use Action1 Roadmap system (https://roadmap.action1.com/) to submit feedback or enhancement requests.

# Action1 Public Repository Material
# Subject to TERMS_OF_USE.md (https://github.com/Action1Corp/PSAction1/blob/main/TERMS_OF_USE.md)
# Provided AS IS
# Use at your own risk
# Review and test before production deployment
# © Action1 Corporation

#Requires -Version 5.1

<#
.SYNOPSIS
Copies an Active Directory computer attribute to an Action1 endpoint custom attribute.

.DESCRIPTION
Matches Active Directory computer DNSHostName values to Action1 endpoint names in
one organization. Copies nonempty AD attribute values to the named Action1 custom
attribute. Endpoint name matching is case-sensitive, as in the original script.

Before submitting any updates, validates that the Action1 attribute name exists
on every matched endpoint with a nonempty AD value. Attribute name matching is
case-sensitive. Empty Action1 values are allowed. Missing endpoint metadata or a
missing attribute stops the script before any updates are submitted.

.PARAMETER APIKey
The Action1 API key used to access the organization.

.PARAMETER Secret
The Action1 API secret as a nonempty SecureString.

.PARAMETER OrgName
The Action1 organization name.

.PARAMETER Region
The Action1 region. Defaults to NorthAmerica.

.PARAMETER ADAttributeName
The Active Directory computer attribute to read. Defaults to Location.

.PARAMETER Action1AttributeName
The existing Action1 endpoint custom attribute to update. Defaults to Location.
The name must match the endpoint custom attribute name exactly, including case.

.EXAMPLE
$secret = Read-Host -Prompt 'Action1 API secret' -AsSecureString
.\Update-Action1EndpointCustomAttributeFromAD.ps1 -APIKey $apiKey -Secret $secret -OrgName $orgName -WhatIf

Previews Location updates. Remove -WhatIf to submit the updates.

.EXAMPLE
.\Update-Action1EndpointCustomAttributeFromAD.ps1 -APIKey $apiKey -Secret $secret -OrgName $orgName `
    -Region Europe -ADAttributeName Department -Action1AttributeName 'AD Department'

Copies the AD Department value to the Action1 custom attribute named AD Department.

.NOTES
Requires PSAction1 2.0 with Get-Action1Endpoints and the ActiveDirectory module.
The Action1 custom attribute must already exist. -WhatIf still configures the
Action1 connection and reads Action1 endpoints and Active Directory computers.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$APIKey,

    [Parameter(Mandatory = $true)]
    [ValidateNotNull()]
    [ValidateScript({ $_.Length -gt 0 })]
    [System.Security.SecureString]$Secret,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$OrgName,

    [Parameter()]
    [ValidateSet(
        'NorthAmerica', 'NA', 'NorthAmerica2', 'NA2',
        'NorthAmerica3', 'NA3', 'Europe', 'EU', 'Europe2', 'EU2',
        'Australia', 'AU', 'UnitedKingdom', 'UK'
    )]
    [string]$Region = 'NorthAmerica',

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$ADAttributeName = 'Location',

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$Action1AttributeName = 'Custom Attribute 1'
)

$ErrorActionPreference = 'Stop'

if ($PSBoundParameters.ContainsKey('Debug')) {
    Set-Action1Debug -Enabled ([bool]$PSBoundParameters['Debug']) -ErrorAction Stop
}

Set-Action1Credentials -APIKey $APIKey -Secret $Secret -ErrorAction Stop
Set-Action1Region -Region $Region -ErrorAction Stop
Set-Action1DefaultOrg -OrgName $OrgName -ErrorAction Stop

$action1Endpoints = New-Object 'System.Collections.Generic.Dictionary[System.String, System.Object]'
foreach ($endpoint in (Get-Action1Endpoints -ErrorAction Stop)) {
    if ([string]::IsNullOrWhiteSpace($endpoint.name) -or
        [string]::IsNullOrWhiteSpace($endpoint.id)) {
        continue
    }

    $action1Endpoints.Add($endpoint.name, $endpoint)
}

if ($action1Endpoints.Count -eq 0) {
    throw 'Cannot validate custom attributes: no usable Action1 endpoints were returned.'
}

# Validate every intended update before submitting the first request.
$pendingUpdates = New-Object 'System.Collections.Generic.List[System.Object]'
Get-ADComputer -Filter * -Properties $ADAttributeName -ErrorAction Stop | ForEach-Object {
    $computer = $_
    $dnsHostName = $computer.DNSHostName

    if (-not [string]::IsNullOrEmpty($dnsHostName) -and
        $action1Endpoints.ContainsKey($dnsHostName)) {
        $attributeValue = $computer.$ADAttributeName

        if (-not [string]::IsNullOrEmpty($attributeValue)) {
            $endpoint = $action1Endpoints[$dnsHostName]

            if ($null -eq $endpoint.PSObject.Properties['custom'] -or
                $null -eq $endpoint.custom) {
                $message = "Cannot validate custom attribute '$Action1AttributeName' "
                $message += "on endpoint '$dnsHostName': custom attribute metadata is unavailable."
                throw $message
            }

            $attributeExists = @(
                $endpoint.custom | Where-Object { $_.name -ceq $Action1AttributeName }
            ).Count -gt 0

            if (-not $attributeExists) {
                $message = "Custom attribute '$Action1AttributeName' was not found "
                $message += "on endpoint '$dnsHostName'. The name must match exactly."
                throw $message
            }

            $pendingUpdates.Add([pscustomobject]@{
                EndpointId = $endpoint.id
                DNSHostName = $dnsHostName
                AttributeValue = $attributeValue
            })
        }
    }
}

foreach ($pendingUpdate in $pendingUpdates) {
    $target = '{0} [{1}]' -f $pendingUpdate.DNSHostName, $pendingUpdate.EndpointId
    $operation = "Set Action1 custom attribute '$Action1AttributeName'"

    if ($PSCmdlet.ShouldProcess($target, $operation)) {
        Update-Action1 Modify CustomAttribute `
            -Id $pendingUpdate.EndpointId `
            -AttributeName $Action1AttributeName `
            -AttributeValue $pendingUpdate.AttributeValue `
            -ErrorAction Stop
    }
}
