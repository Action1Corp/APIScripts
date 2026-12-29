# Name: Clone-Automation.ps1
# Description: Clones one named automation between Action1 organizations.

# Action1 Public Repository Material
# Subject to TERMS_OF_USE.md (https://github.com/Action1Corp/APIScripts/blob/main/TERMS_OF_USE.md)
# Provided AS IS
# Use at your own risk
# Review and test before production deployment
# (c) Action1 Corporation

#Requires -Version 5.1

<#
.SYNOPSIS
Clones an Action1 automation to another organization without interactive prompts.

.DESCRIPTION
Finds one automation by its exact name in SourceOrg and creates a copy with the
same name, actions, retry interval, and schedule in TargetOrg. Organization,
endpoint group, and endpoint names are matched exactly, without wildcard
expansion. Missing or ambiguous names stop the script before creation.

TargetEndpointGroupNames and TargetEndpointNames select targets in TargetOrg and
replace all source targets. Groups are added first, followed by individual
endpoints, in the order supplied. When both parameters are omitted or empty, the
clone has no targets and is disabled, as required by New-Action1Automation. With
any targets, the source schedule is preserved and an enabled automation can run
at its scheduled time.

Set-Action1Region detects Enterprise Threat Protection (ETP). When ETP is enabled,
Action1KeyPath and Passphrase are required. Set-Action1Sign configures the signing
credentials; New-Action1Automation signs the completed request before submission.
The source automation and its signatures are not changed or submitted as a copy.

The common Debug switch enables module diagnostics with Set-Action1Debug.
WhatIf performs authentication, lookups, and local construction, then skips
signing credential setup and creation. The module's default organization is left
set to TargetOrg.

Documentation: https://github.com/Action1Corp/APIScripts/
Module documentation: https://github.com/Action1Corp/PSAction1/
Submit feedback or enhancement requests at https://roadmap.action1.com/.

.PARAMETER APIKey
Action1 API key with access to the source and target organizations.

.PARAMETER Secret
Action1 API secret as a SecureString or a nonempty string. Prefer a SecureString.

.PARAMETER Action1KeyPath
Optional path to a nonempty Action1 signing key file. Required when ETP is enabled.

.PARAMETER Passphrase
Optional signing key passphrase as a SecureString. Required when ETP is enabled.

.PARAMETER Region
Action1 region name or alias: NorthAmerica (NA), NorthAmerica2 (NA2),
NorthAmerica3 (NA3), Europe (EU), Europe2 (EU2), Australia (AU), or
UnitedKingdom (UK). Legacy aliases NorthAmerica-2 and NA-2 are also accepted.

.PARAMETER SourceOrg
Exact source organization name.

.PARAMETER TargetOrg
Exact target organization name.

.PARAMETER AutomationName
Exact name of the automation to clone. The clone retains this name.

.PARAMETER TargetEndpointGroupNames
Optional array of exact endpoint group names in TargetOrg. Duplicate selections
are included once, in the order supplied. Omit both target parameters for a
disabled clone with no targets.

.PARAMETER TargetEndpointNames
Optional array of exact endpoint names in TargetOrg. Each name must identify one
existing endpoint. Duplicate selections are included once, in the order supplied.
Can be combined with TargetEndpointGroupNames. Omit both target parameters for a
disabled clone with no targets.

.EXAMPLE
$cloneParameters = @{
    APIKey = $apiKey
    Secret = $apiSecret
    Region = 'Europe'
    SourceOrg = 'Source organization'
    TargetOrg = 'Target organization'
    AutomationName = 'Weekly maintenance'
    TargetEndpointGroupNames = @('Servers', 'Workstations')
    TargetEndpointNames = @('APP01', 'APP02')
}
.\Clone-Automation.ps1 @cloneParameters

Clones the named automation with its schedule and the target organization's groups
and individual endpoints.
The apiSecret variable can hold a SecureString supplied by your secret store.

.EXAMPLE
$cloneParameters.Action1KeyPath = 'C:\Keys\Action1.key'
$cloneParameters.Passphrase = $signingPassphrase
.\Clone-Automation.ps1 @cloneParameters -Debug -WhatIf

Uses a SecureString signingPassphrase for an ETP-enabled region and previews the
clone with diagnostics. Remove WhatIf to configure signing and create the clone.

.INPUTS
None. Supply values through named parameters.

.OUTPUTS
System.Management.Automation.PSCustomObject
The created automation returned by New-Action1Automation. WhatIf returns no object.

.NOTES
Requires Windows PowerShell 5.1 or later and PSAction1 2.0.17 or later.
Install a compatible PSAction1 module before running this script.
ETP signing requires Windows and an Action1 signing tool configured for the module.
Carefully review and test the script in a non-production lab before deployment.
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$APIKey,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({
        ($_ -is [System.Security.SecureString] -and $_.Length -gt 0) -or
        ($_ -is [string] -and -not [string]::IsNullOrWhiteSpace($_))
    })]
    [object]$Secret,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$Action1KeyPath,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ $_.Length -gt 0 })]
    [System.Security.SecureString]$Passphrase,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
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

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$SourceOrg,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$TargetOrg,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string]$AutomationName,

    [Parameter()]
    [AllowEmptyCollection()]
    [ValidateNotNull()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string[]]$TargetEndpointGroupNames = @(),

    [Parameter()]
    [AllowEmptyCollection()]
    [ValidateNotNull()]
    [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) })]
    [string[]]$TargetEndpointNames = @()
)

if (-not (Get-Module -Name PSAction1 | Where-Object {
    $_.Version -ge [version]'2.0.17'
})) {
    Import-Module -Name PSAction1 -MinimumVersion 2.0.17 -ErrorAction Stop
}

if ($PSBoundParameters.ContainsKey('Debug')) {
    Set-Action1Debug -Enabled ([bool]$PSBoundParameters['Debug']) -ErrorAction Stop
}

Set-Action1Credentials -APIKey $APIKey -Secret $Secret -ErrorAction Stop
Set-Action1Region -Region $Region -ErrorAction Stop
$etpEnabled = Test-Action1ETP -ErrorAction Stop
if ($etpEnabled -and (
    -not $PSBoundParameters.ContainsKey('Action1KeyPath') -or
    -not $PSBoundParameters.ContainsKey('Passphrase')
)) {
    throw 'ETP is enabled. Supply both Action1KeyPath and Passphrase.'
}

Set-Action1DefaultOrg -OrgName $SourceOrg -ErrorAction Stop
$matchingAutomations = @(
    Get-Action1Automations -ErrorAction Stop | Where-Object {
        if ($_.PSObject.Properties.Name -contains 'configuration') {
            $_.configuration.name -eq $AutomationName
        }
        else {
            $_.name -eq $AutomationName
        }
    }
)
if ($matchingAutomations.Count -eq 0) {
    throw "Automation '$AutomationName' was not found in organization '$SourceOrg'."
}
if ($matchingAutomations.Count -gt 1) {
    throw "Automation name '$AutomationName' is not unique in organization '$SourceOrg'."
}

$sourceAutomation = Get-Action1Automation -AutomationId $matchingAutomations[0].id `
    -ErrorAction Stop
$sourceConfiguration = Get-Action1AutomationConfiguration -Automation $sourceAutomation `
    -ErrorAction Stop
$schedule = Get-Action1AutomationSchedule -Automation $sourceAutomation -ErrorAction Stop

Set-Action1DefaultOrg -OrgName $TargetOrg -ErrorAction Stop
$selectedGroupIds = @{}
$selectedEndpointIds = @{}
$endpoints = @(
    if ($TargetEndpointGroupNames.Count -gt 0) {
        $endpointGroups = @(Get-Action1EndpointGroups -ErrorAction Stop)
        foreach ($groupName in $TargetEndpointGroupNames) {
            $matchingGroups = @($endpointGroups | Where-Object { $_.name -eq $groupName })
            if ($matchingGroups.Count -eq 0) {
                throw "Endpoint group '$groupName' was not found in organization '$TargetOrg'."
            }
            if ($matchingGroups.Count -gt 1) {
                throw "Endpoint group name '$groupName' is not unique in organization '$TargetOrg'."
            }
            $groupId = [string]$matchingGroups[0].id
            if (-not $selectedGroupIds.ContainsKey($groupId)) {
                New-Action1AutomationEndpoint -Id $groupId -Type EndpointGroup -ErrorAction Stop
                $selectedGroupIds[$groupId] = $true
            }
        }
    }
    if ($TargetEndpointNames.Count -gt 0) {
        $targetEndpoints = @(Get-Action1Endpoints -ErrorAction Stop)
        foreach ($endpointName in $TargetEndpointNames) {
            $matchingEndpoints = @($targetEndpoints | Where-Object { $_.name -eq $endpointName })
            if ($matchingEndpoints.Count -eq 0) {
                throw "Endpoint '$endpointName' was not found in organization '$TargetOrg'."
            }
            if ($matchingEndpoints.Count -gt 1) {
                throw "Endpoint name '$endpointName' is not unique in organization '$TargetOrg'."
            }
            $endpointId = [string]$matchingEndpoints[0].id
            if (-not $selectedEndpointIds.ContainsKey($endpointId)) {
                New-Action1AutomationEndpoint -Id $endpointId -Type Endpoint -ErrorAction Stop
                $selectedEndpointIds[$endpointId] = $true
            }
        }
    }
)

if ($endpoints.Count -eq 0) {
    $schedule.settings = 'DISABLED'
    Write-Verbose 'Creating a disabled clone without endpoint targets.'
}

$configuration = New-Action1AutomationConfiguration -Name $sourceConfiguration.name `
    -Actions $sourceConfiguration.actions -Schedule $schedule -ErrorAction Stop

if ($PSCmdlet.ShouldProcess("$AutomationName in $TargetOrg", 'Clone automation')) {
    if ($etpEnabled) {
        Set-Action1Sign -Action1KeyPath $Action1KeyPath -Passphrase $Passphrase `
            -Force -ErrorAction Stop
    }
    New-Action1Automation -AutomationConfiguration $configuration -Endpoints $endpoints `
        -Force -ErrorAction Stop
}
