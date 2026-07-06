<#
.SYNOPSIS
    Mover script - transfers a user to a new department/role.

.DESCRIPTION
    Part of a hybrid IAM lifecycle automation lab. Simulates the "Mover"
    stage of the JML lifecycle: moves the AD user object to the new
    department Organizational Unit, removes them from their old role
    group, adds them to the new role group, and logs the action -
    including what was removed, which matters for preventing access
    creep. A mover who keeps old access alongside new access is a
    common real-world audit finding; this script treats removal of the
    old group as equally required as adding the new one.

.PARAMETER SamAccountName
    The existing AD account being moved.

.PARAMETER NewDepartment
    The department OU to move the user into.

.PARAMETER OldGroup
    The security group to remove the user from.

.PARAMETER NewGroup
    The security group to add the user to.

.PARAMETER Approver
    The name of the person who approved this request.

.EXAMPLE
    .\Move-User.ps1 -SamAccountName "jane.doe" -NewDepartment "Sales" `
        -OldGroup "GRP-Finance-Users" -NewGroup "GRP-Sales-Users" -Approver "M.Smith"

.NOTES
    Author: [Your Name]
    Project: Hybrid IAM JML Automation Lab
    Update $Domain below to match your own AD domain before running.
#>

param(
    [Parameter(Mandatory=$true)][string]$SamAccountName,
    [Parameter(Mandatory=$true)][ValidateSet("IT","Finance","Sales","HR","Servicing")][string]$NewDepartment,
    [Parameter(Mandatory=$true)][string]$OldGroup,
    [Parameter(Mandatory=$true)][string]$NewGroup,
    [Parameter(Mandatory=$true)][string]$Approver
)

$LogPath = "C:\IAM-Lab\Logs\JML-Log.csv"
$Domain  = "DC=<YOUR-DOMAIN>,DC=<local>"     # e.g. "DC=uwmlab,DC=local"
$NewOUPath = "OU=$NewDepartment,$Domain"

try {
    $User = Get-ADUser -Identity $SamAccountName -Properties DistinguishedName
    $OldDN = $User.DistinguishedName

    # Move the AD object to the new OU
    Move-ADObject -Identity $OldDN -TargetPath $NewOUPath

    # Remove old role-based group membership
    Remove-ADGroupMember -Identity $OldGroup -Members $SamAccountName -Confirm:$false

    # Add new role-based group membership
    Add-ADGroupMember -Identity $NewGroup -Members $SamAccountName

    $LogEntry = [PSCustomObject]@{
        Timestamp     = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Action        = "Mover"
        User          = $SamAccountName
        Department    = $NewDepartment
        GroupRemoved  = $OldGroup
        GroupAdded    = $NewGroup
        Approver      = $Approver
        Status        = "Success"
    }

    $LogEntry | Export-Csv -Path $LogPath -Append -NoTypeInformation
    Write-Host "Successfully moved $SamAccountName to $NewDepartment. Removed from $OldGroup, added to $NewGroup." -ForegroundColor Green
}
catch {
    $LogEntry = [PSCustomObject]@{
        Timestamp     = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Action        = "Mover"
        User          = $SamAccountName
        Department    = $NewDepartment
        GroupRemoved  = $OldGroup
        GroupAdded    = $NewGroup
        Approver      = $Approver
        Status        = "FAILED: $_"
    }

    $LogEntry | Export-Csv -Path $LogPath -Append -NoTypeInformation
    Write-Host "Failed to move user: $_" -ForegroundColor Red
}
