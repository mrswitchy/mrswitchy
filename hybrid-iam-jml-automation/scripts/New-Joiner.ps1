<#
.SYNOPSIS
    Joiner script - provisions a new AD user account based on department/role.

.DESCRIPTION
    Part of a hybrid IAM lifecycle automation lab. Simulates the "Joiner"
    stage of the JML lifecycle: creates a new AD user, places them in the
    correct department Organizational Unit, adds them to the correct
    role-based security group, and logs the action to a central audit log.

.PARAMETER FirstName
    The new user's first name.

.PARAMETER LastName
    The new user's last name.

.PARAMETER Department
    The department OU to place the user in. Must match an existing OU.

.PARAMETER Group
    The security group to add the user to (see docs/rbac-model.md).

.PARAMETER Approver
    The name of the person who approved this request, recorded for audit
    purposes.

.EXAMPLE
    .\New-Joiner.ps1 -FirstName "Jane" -LastName "Doe" -Department "Finance" `
        -Group "GRP-Finance-Users" -Approver "M.Smith"

.NOTES
    Author: Ahmed Said
    Project: Hybrid IAM JML Automation Lab
    Pass -Domain, or change its default, to match your own AD domain.
    Errors are logged and then thrown again, so the caller knows that the
    request failed.
#>

param(
    [Parameter(Mandatory=$true)][string]$FirstName,
    [Parameter(Mandatory=$true)][string]$LastName,
    [Parameter(Mandatory=$true)][ValidateSet("IT","Finance","Sales","HR","Servicing")][string]$Department,
    [Parameter(Mandatory=$true)][string]$Group,
    [Parameter(Mandatory=$true)][string]$Approver,
    [string]$Domain  = "DC=<YOUR-DOMAIN>,DC=<local>",     # e.g. "DC=uwmlab,DC=local"
    [string]$LogPath = "C:\IAM-Lab\Logs\JML-Log.csv"
)

# Without this, some cmdlet errors would not reach the catch block, and a
# failed step would be logged as a success.
$ErrorActionPreference = "Stop"

$OUPath  = "OU=$Department,$Domain"
$SamAccountName = ("$FirstName.$LastName").ToLower()
$UserPrincipalName = "$SamAccountName@<YOUR-DOMAIN>.local"

# Generate a temporary password (lab only - in production this would follow
# a secure onboarding process, e.g. a randomly generated password delivered
# out-of-band, never hardcoded in a script).
$TempPassword = ConvertTo-SecureString "<TEMP-PASSWORD>" -AsPlainText -Force

try {
    # Check the group first, so that a typo does not leave an account without one
    Get-ADGroup -Identity $Group | Out-Null

    New-ADUser `
        -Name "$FirstName $LastName" `
        -GivenName $FirstName `
        -Surname $LastName `
        -SamAccountName $SamAccountName `
        -UserPrincipalName $UserPrincipalName `
        -Path $OUPath `
        -AccountPassword $TempPassword `
        -Enabled $true `
        -ChangePasswordAtLogon $true

    Add-ADGroupMember -Identity $Group -Members $SamAccountName

    $LogEntry = [PSCustomObject]@{
        Timestamp     = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Action        = "Joiner"
        User          = $SamAccountName
        Department    = $Department
        GroupRemoved  = ""
        GroupAdded    = $Group
        Approver      = $Approver
        Status        = "Success"
    }

    $LogEntry | Export-Csv -Path $LogPath -Append -NoTypeInformation

    Write-Host "Successfully created user: $SamAccountName in $Department, added to $Group" -ForegroundColor Green
}
catch {
    $LogEntry = [PSCustomObject]@{
        Timestamp     = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Action        = "Joiner"
        User          = $SamAccountName
        Department    = $Department
        GroupRemoved  = ""
        GroupAdded    = $Group
        Approver      = $Approver
        Status        = "FAILED: $_"
    }

    $LogEntry | Export-Csv -Path $LogPath -Append -NoTypeInformation
    Write-Host "Failed to create user: $_" -ForegroundColor Red
    throw
}
