# Name: Create-OrganizationsCsv.ps1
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

#Requires -Version 5.1

<#
.SYNOPSIS
Creates Action1 organizations from a CSV file.

.DESCRIPTION
Imports an installed PSAction1 module, authenticates with the supplied API
credentials, and creates organizations using Get-Action1Organizations and
New-Action1Organization. The API account must have Manage Organization rights;
use an account with only the rights needed for this operation.

The CSV must contain exactly two columns: organization name first and description
second. Every row is organization data; do not include a header row. Blank
descriptions default to "Created by automation for <Name>". Existing organization
names and names already created during this run are skipped without regard to
case. Individual creation failures are reported, and processing continues.

All four script parameters must be supplied. Missing arguments cause an error
without prompting. The script does not install modules or ask for credentials,
region, a file path, or creation confirmation. Install PSAction1 before running.
Refresh the Action1 Console after organizations have been created.

.PARAMETER APIKey
Action1 API key with permission to manage organizations.

.PARAMETER Secret
Action1 API secret as a nonempty System.Security.SecureString. Plaintext strings
are not accepted.

.PARAMETER Region
Action1 region supported by Set-Action1Region, such as NorthAmerica, Europe,
Australia, or UnitedKingdom. Get-Action1Regions lists supported regions.

.PARAMETER CsvFilePath
Path to an existing CSV file without a header row. The first column contains the
organization name and the second its description. Every name must be nonblank.

.EXAMPLE
$parameters = @{
    APIKey      = $apiKey
    Secret      = $secureSecret
    Region      = 'Europe'
    CsvFilePath = 'C:\Input\Organizations.csv'
}
.\Create-OrganizationsCsv.ps1 @parameters

Creates organizations using API credentials supplied by the calling session.

.EXAMPLE
.\Create-OrganizationsCsv.ps1 @parameters -Debug

Enables PSAction1 diagnostic logging through Set-Action1Debug before connecting.

.NOTES
Requires Windows PowerShell 5.1 or later and an installed PSAction1 module
providing Get-Action1Organizations and New-Action1Organization.

Example CSV:
Contoso,Contoso client organization
Fabrikam,

.LINK
https://github.com/Action1Corp/APIScripts
#>

# Throwing defaults reject omitted parameters without interactive prompts.
[CmdletBinding()]
param(
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({
        if ([string]::IsNullOrWhiteSpace($_)) {
            throw 'Parameter -APIKey cannot be empty or whitespace.'
        }
        $true
    })]
    [string]$APIKey = $(throw 'Parameter -APIKey is required.'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({
        if ($_.Length -eq 0) {
            throw 'Parameter -Secret cannot be empty.'
        }
        $true
    })]
    [System.Security.SecureString]$Secret = $(throw 'Parameter -Secret is required.'),

    [Parameter()]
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
    [string]$Region = $(throw 'Parameter -Region is required.'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [ValidateScript({
        if ([string]::IsNullOrWhiteSpace($_)) {
            throw 'Parameter -CsvFilePath cannot be empty or whitespace.'
        }
        if (-not (Test-Path -LiteralPath $_ -PathType Leaf)) {
            throw "CSV file '$_' was not found. Supply a valid file path."
        }
        $true
    })]
    [string]$CsvFilePath = $(throw 'Parameter -CsvFilePath is required.')
)

# Validate the CSV before authenticating or creating organizations.
$csvOrganizations = @(
    Import-Csv -LiteralPath $CsvFilePath -Header Name,Description -ErrorAction Stop
)
if ($csvOrganizations.Count -eq 0) {
    throw "CSV file '$CsvFilePath' contains no organization rows."
}

$csvRowNumber = 0
foreach ($csvOrganization in $csvOrganizations) {
    $csvRowNumber++
    if ([string]::IsNullOrWhiteSpace($csvOrganization.Name)) {
        throw "CSV data row $csvRowNumber must contain a nonblank Name."
    }
}

if (-not (Get-Module -Name PSAction1)) {
    Import-Module -Name PSAction1 -ErrorAction Stop
}

if ($PSBoundParameters.ContainsKey('Debug') -and $PSBoundParameters['Debug']) {
    # The common -Debug switch otherwise sets Inquire, which can prompt.
    $DebugPreference = 'Continue'
    Set-Action1Debug -Enabled $true -ErrorAction Stop
}

Set-Action1Credentials -APIKey $APIKey -Secret $Secret -ErrorAction Stop
Set-Action1Region -Region $Region -ErrorAction Stop

Write-Information "Loaded $($csvOrganizations.Count) organizations from CSV: $CsvFilePath" `
    -InformationAction Continue

$existingOrgNames = @{}
foreach ($existingOrg in (Get-Action1Organizations -ErrorAction Stop)) {
    $existingOrgNames[$existingOrg.name] = $true
}

foreach ($csvOrganization in $csvOrganizations) {
    $orgName = $csvOrganization.Name

    if ($existingOrgNames.ContainsKey($orgName)) {
        Write-Information "Organization '$orgName' already exists. Skipping..." `
            -InformationAction Continue
        continue
    }

    if (-not [string]::IsNullOrWhiteSpace($csvOrganization.Description)) {
        $orgDescription = $csvOrganization.Description
    }
    else {
        $orgDescription = "Created by automation for $orgName"
    }

    try {
        $createParameters = @{
            Name        = $orgName
            Description = $orgDescription
            Confirm     = $false
            ErrorAction = 'Stop'
        }
        $result = New-Action1Organization @createParameters

        if ($null -eq $result -or [string]::IsNullOrWhiteSpace($result.id)) {
            throw 'The API did not return an organization ID.'
        }

        $existingOrgNames[$orgName] = $true
        Write-Information "Created organization '$orgName' with ID: $($result.id)" `
            -InformationAction Continue
    }
    catch {
        Write-Warning "Failed to create organization '$orgName': $($_.Exception.Message)"
    }
}
