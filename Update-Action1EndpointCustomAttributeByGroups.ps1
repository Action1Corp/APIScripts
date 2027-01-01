#Requires -Version 5.1

# Name: Update-Action1EndpointCustomAttributeByGroups.ps1
# Documentation: https://github.com/Action1Corp/PSAction1/
# Use Action1 Roadmap system (https://roadmap.action1.com/) to submit feedback or enhancement requests.
# WARNING: Carefully study the provided scripts and components before using them. Test in your non-production lab first.
#
# Action1 Public Repository Material
# Subject to TERMS_OF_USE.md (https://github.com/Action1Corp/APIScripts/blob/main/TERMS_OF_USE.md)
# Provided AS IS
# Use at your own risk
# Review and test before production deployment
# © Action1 Corporation

<#
.SYNOPSIS
Updates an endpoint custom attribute with its group memberships.

.DESCRIPTION
Processes all organizations available to the API credentials in the selected
region, or one organization when OrgName is supplied. Group membership is matched
by endpoint ID. Group names are sorted and separated by a comma and a space.
AttributeName defaults to Groups. Endpoints without group memberships receive
an empty custom attribute value.

.PARAMETER APIKey
Action1 API key with access to the organizations to process.

.PARAMETER Secret
Action1 API secret as a nonempty SecureString. Use Read-Host -AsSecureString.

.PARAMETER Region
Action1 region containing the organizations to process.

.PARAMETER OrgName
Optional organization name. If omitted, processes all available organizations
in the selected region. The name must identify exactly one organization.

.PARAMETER AttributeName
Name of the endpoint custom attribute to update. Defaults to Groups. The custom
attribute must already exist in Action1 with this exact name.

.EXAMPLE
$secret = Read-Host -Prompt 'Action1 API secret' -AsSecureString
$scriptParameters = @{
    APIKey = 'api-key-YourKeyHere@action1.com'
    Secret = $secret
    Region = 'NorthAmerica'
}
.\Update-Action1EndpointCustomAttributeByGroups.ps1 @scriptParameters -WhatIf
Previews updates across all available organizations without updating attributes.
Authentication and read requests still run.

.EXAMPLE
$secret = Read-Host -Prompt 'Action1 API secret' -AsSecureString
.\Update-Action1EndpointCustomAttributeByGroups.ps1 -APIKey 'api-key-YourKeyHere@action1.com' -Secret $secret -Region Europe -OrgName 'My Organization' -Confirm
Requests confirmation before updating each endpoint in the selected organization.
Omit -Confirm to run without per-endpoint confirmation.

.EXAMPLE
.\Update-Action1EndpointCustomAttributeByGroups.ps1 @scriptParameters -AttributeName 'Endpoint Groups' *> .\EndpointGroupsUpdate.log
Uses the credentials and region in the first example's scriptParameters and writes
group memberships to the Endpoint Groups custom attribute. Redirects all
PowerShell output streams to the specified file. Use *>> instead of *> to append.

.NOTES
Install PSAction1 before running: Install-Module -Name PSAction1 -Scope CurrentUser
In Action1 Console, under Advanced > Endpoint Custom Attributes, name an attribute
to match AttributeName (Groups by default). Spelling, capitalization, and spacing
must match exactly.
Credentials must have permission to read organizations, endpoints, and endpoint
groups, and to update endpoint custom attributes.
Status messages use Write-Information, warnings use Write-Warning, and failures
use Write-Error. No log file is created by the script; redirect output when needed.
Per-organization retrieval failures and individual endpoint update failures are
reported as nonterminating errors so processing can continue with other targets.
Use -Debug to enable PSAction1 diagnostic output or -Debug:$false to disable it.
Remove -WhatIf from the preview example to apply updates to all available
organizations in the selected region. Windows PowerShell 5.1 is supported.
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$APIKey,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ $_.Length -gt 0 })]
    [System.Security.SecureString]$Secret,

    [Parameter(Mandatory = $true)]
    [ValidateSet(
        'NorthAmerica', 'NA',
        'NorthAmerica2', 'NA2',
        'NorthAmerica3', 'NA3',
        'Europe', 'EU',
        'Europe2', 'EU2',
        'Australia', 'AU',
        'UnitedKingdom', 'UK'
    )]
    [string]$Region,

    [Parameter()]
    [Alias('OgrName')]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$OrgName,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$AttributeName = 'Groups'
)

$ErrorActionPreference = 'Stop'

Write-Information -MessageData "Starting '$AttributeName' custom attribute update." -InformationAction Continue

Import-Module -Name PSAction1 -ErrorAction Stop
if ($PSBoundParameters.ContainsKey('Debug')) {
    Set-Action1Debug -Enabled ([bool]$PSBoundParameters['Debug']) -ErrorAction Stop
}
Set-Action1Credentials -APIKey $APIKey -Secret $Secret
Set-Action1Region -Region $Region -ErrorAction Stop

$organizations = @(Get-Action1Organizations -ErrorAction Stop)
if ($PSBoundParameters.ContainsKey('OrgName')) {
    $organizations = @($organizations | Where-Object { $_.name -eq $OrgName })
    if ($organizations.Count -ne 1) {
        throw "Expected one organization named '$OrgName' in region '$Region'; found $($organizations.Count)."
    }
}

if ($organizations.Count -eq 0) {
    Write-Warning -Message "No organizations are available in region '$Region'."
    return
}

foreach ($organization in $organizations) {
    Write-Information -MessageData "Processing organization '$($organization.name)'." -InformationAction Continue

    try {
        Set-Action1DefaultOrg -OrgId $organization.id -ErrorAction Stop
        $endpoints = @(Get-Action1Endpoints -ErrorAction Stop)
        if ($endpoints.Count -eq 0) {
            Write-Information -MessageData "Organization '$($organization.name)' has no endpoints." -InformationAction Continue
            continue
        }

        $endpointGroups = @(Get-Action1EndpointGroups -ErrorAction Stop)
        $groupNamesByEndpointId = @{}
        foreach ($endpoint in $endpoints) {
            $groupNamesByEndpointId[$endpoint.id] = New-Object 'System.Collections.Generic.List[string]'
        }

        foreach ($endpointGroup in $endpointGroups) {
            $groupMembers = @(
                Get-Action1EndpointGroupMembers -GroupId $endpointGroup.id -ErrorAction Stop
            )
            foreach ($groupMember in $groupMembers) {
                if ($groupNamesByEndpointId.ContainsKey($groupMember.id)) {
                    $groupNamesByEndpointId[$groupMember.id].Add($endpointGroup.name)
                }
            }
        }
    }
    catch {
        Write-Error -Message (
            "Skipping organization '$($organization.name)': unable to retrieve complete " +
            "endpoint group membership. $($_.Exception.Message)"
        ) -ErrorAction Continue
        continue
    }

    foreach ($endpoint in $endpoints) {
        $attributeValue = ($groupNamesByEndpointId[$endpoint.id] | Sort-Object -Unique) -join ', '
        $updateTarget = "$($endpoint.name) [$($endpoint.id)] in organization '$($organization.name)'"
        $updateAction = "Set '$AttributeName' custom attribute to '$attributeValue'"
        if ($PSCmdlet.ShouldProcess($updateTarget, $updateAction)) {
            try {
                Update-Action1 -Action Modify -Type CustomAttribute -Id $endpoint.id `
                    -AttributeName $AttributeName -AttributeValue $attributeValue -ErrorAction Stop |
                    Out-Null
                Write-Information -MessageData "Updated $updateTarget with $AttributeName = '$attributeValue'." -InformationAction Continue
            }
            catch {
                Write-Error -Message (
                    "Unable to update '$AttributeName' on ${updateTarget}: $($_.Exception.Message)"
                ) -ErrorAction Continue
            }
        }
    }
}

Write-Information -MessageData "'$AttributeName' custom attribute update completed." -InformationAction Continue
