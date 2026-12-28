<#
.SYNOPSIS
    Access audit/reporting script.

.DESCRIPTION
    Part of a hybrid IAM lifecycle automation lab. Pulls a live snapshot
    of Active Directory state for audit purposes: every user, their
    department (derived from OU), group memberships, enabled/disabled
    status, and last logon date. Flags accounts that haven't logged on
    within a configurable threshold (default 30 days) as stale -
    a common real-world audit finding. Exports to a timestamped CSV.

.PARAMETER StaleThresholdDays
    Number of days of inactivity before an account is flagged as stale.
    Defaults to 30.

.PARAMETER ReportFolder
    Where the CSV is written.

.EXAMPLE
    .\Get-AccessAudit.ps1
    .\Get-AccessAudit.ps1 -StaleThresholdDays 60

.NOTES
    Author: Ahmed Said
    Project: Hybrid IAM JML Automation Lab

    On a single domain controller, LastLogonDate is a reasonably accurate
    signal. In a multi-DC production environment, LastLogonTimestamp only
    replicates every 9-14 days by design (to reduce replication traffic),
    so a more accurate stale-account check would query lastLogon across
    every DC and take the maximum value, rather than relying on a single
    DC's LastLogonDate attribute.
#>

param(
    [int]$StaleThresholdDays = 30,
    [string]$ReportFolder = "C:\IAM-Lab\Logs"
)

$ReportDate = Get-Date -Format "yyyy-MM-dd_HHmm"
$ReportPath = Join-Path $ReportFolder "AccessAudit_$ReportDate.csv"
$StaleCutoff = (Get-Date).AddDays(-$StaleThresholdDays)

$AllUsers = Get-ADUser -Filter * -Properties MemberOf, Enabled, LastLogonDate, DistinguishedName, whenCreated

$Report = foreach ($User in $AllUsers) {

    # Derive department from the OU path in the DistinguishedName
    $OU = ($User.DistinguishedName -split ',')[1] -replace 'OU=', ''

    $Groups = if ($User.MemberOf) {
        ($User.MemberOf | ForEach-Object { (Get-ADGroup -Identity $_).Name }) -join "; "
    } else {
        "None"
    }

    $IsStale = if ($User.LastLogonDate -and $User.LastLogonDate -lt $StaleCutoff) {
        $true
    } elseif (-not $User.LastLogonDate) {
        $true   # never logged on - flag it too
    } else {
        $false
    }

    [PSCustomObject]@{
        SamAccountName = $User.SamAccountName
        Department     = $OU
        Enabled        = $User.Enabled
        Groups         = $Groups
        LastLogonDate  = $User.LastLogonDate
        AccountCreated = $User.whenCreated
        StaleAccount   = $IsStale
    }
}

$Report | Sort-Object Department, SamAccountName | Export-Csv -Path $ReportPath -NoTypeInformation

# Console summary - useful for a quick glance without opening the CSV
$TotalUsers   = $Report.Count
$EnabledCount = ($Report | Where-Object { $_.Enabled -eq $true }).Count
$StaleCount   = ($Report | Where-Object { $_.StaleAccount -eq $true }).Count

Write-Host "`n--- Access Audit Summary ---" -ForegroundColor Cyan
Write-Host "Total accounts audited : $TotalUsers"
Write-Host "Enabled accounts       : $EnabledCount"
Write-Host "Disabled accounts      : $($TotalUsers - $EnabledCount)"
Write-Host "Stale accounts (>$StaleThresholdDays days) : $StaleCount" -ForegroundColor Yellow
Write-Host "Full report saved to   : $ReportPath`n"
