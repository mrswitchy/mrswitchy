<#
.SYNOPSIS
    Leaver script - offboards an AD user account.

.DESCRIPTION
    Part of a hybrid IAM lifecycle automation lab. Simulates the "Leaver"
    stage of the JML lifecycle: disables the account, removes ALL group
    memberships (not just the department-based one, to prevent access
    creep from being missed), moves the user to the Disabled Users OU,
    and logs every group that was removed for audit purposes.

    Group membership is captured BEFORE any removal happens. Capturing
    it after removal would silently produce an audit log that says
    "removed from: (nothing)" even though removals genuinely occurred -
    a subtle failure mode this script deliberately avoids.

.PARAMETER SamAccountName
    The AD account being offboarded.

.PARAMETER Approver
    The name of the person who approved this offboarding request.

.EXAMPLE
    .\Remove-Leaver.ps1 -SamAccountName "john.smith" -Approver "M.Smith"

.NOTES
    Author: [Your Name]
    Project: Hybrid IAM JML Automation Lab
    Update $Domain below to match your own AD domain before running.
#>

param(
    [Parameter(Mandatory=$true)][string]$SamAccountName,
    [Parameter(Mandatory=$true)][string]$Approver
)

$LogPath = "C:\IAM-Lab\Logs\JML-Log.csv"
$Domain  = "DC=<YOUR-DOMAIN>,DC=<local>"     # e.g. "DC=uwmlab,DC=local"
$DisabledOUPath = "OU=Disabled Users,$Domain"

try {
    $User = Get-ADUser -Identity $SamAccountName -Properties MemberOf, DistinguishedName

    # Capture all current group memberships BEFORE removing them (for the audit log)
    $Groups = $User.MemberOf | ForEach-Object { (Get-ADGroup -Identity $_).Name }
    $GroupsRemovedList = $Groups -join "; "

    # Remove from every group (except Domain Users, which is the default primary
    # group and cannot be removed this way)
    foreach ($GroupDN in $User.MemberOf) {
        Remove-ADGroupMember -Identity $GroupDN -Members $SamAccountName -Confirm:$false
    }

    # Disable the account
    Disable-ADAccount -Identity $SamAccountName

    # Move to Disabled Users OU
    Move-ADObject -Identity $User.DistinguishedName -TargetPath $DisabledOUPath

    $LogEntry = [PSCustomObject]@{
        Timestamp     = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Action        = "Leaver"
        User          = $SamAccountName
        Department    = "Disabled Users"
        GroupRemoved  = $GroupsRemovedList
        GroupAdded    = ""
        Approver      = $Approver
        Status        = "Success"
    }

    $LogEntry | Export-Csv -Path $LogPath -Append -NoTypeInformation
    Write-Host "Successfully offboarded $SamAccountName. Removed from: $GroupsRemovedList" -ForegroundColor Green
}
catch {
    $LogEntry = [PSCustomObject]@{
        Timestamp     = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Action        = "Leaver"
        User          = $SamAccountName
        Department    = "Disabled Users"
        GroupRemoved  = ""
        GroupAdded    = ""
        Approver      = $Approver
        Status        = "FAILED: $_"
    }

    $LogEntry | Export-Csv -Path $LogPath -Append -NoTypeInformation
    Write-Host "Failed to offboard user: $_" -ForegroundColor Red
}
