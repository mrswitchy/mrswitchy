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
    Author: Ahmed Said
    Project: Hybrid IAM JML Automation Lab
    Pass -Domain, or change its default, to match your own AD domain.
    Errors are logged and then thrown again, so the caller knows that the
    request failed.
#>

param(
    [Parameter(Mandatory=$true)][string]$SamAccountName,
    [Parameter(Mandatory=$true)][ValidateSet("IT","Finance","Sales","HR","Servicing")][string]$NewDepartment,
    [Parameter(Mandatory=$true)][string]$OldGroup,
    [Parameter(Mandatory=$true)][string]$NewGroup,
    [Parameter(Mandatory=$true)][string]$Approver,
    [string]$Domain  = "DC=<YOUR-DOMAIN>,DC=<local>",     # e.g. "DC=uwmlab,DC=local"
    [string]$LogPath = "C:\IAM-Lab\Logs\JML-Log.csv"
)

# Without this, some cmdlet errors would not reach the catch block, and a
# failed step would be logged as a success.
$ErrorActionPreference = "Stop"

$NewOUPath = "OU=$NewDepartment,$Domain"

$Moved = $false
$Added = $false

try {
    $User = Get-ADUser -Identity $SamAccountName -Properties DistinguishedName, MemberOf, ObjectGUID
    $OldParent = $User.DistinguishedName -replace '^.+?(?<!\\),', ''

    # Check both groups before changing anything
    $NewGroupDN = (Get-ADGroup -Identity $NewGroup).DistinguishedName
    Get-ADGroup -Identity $OldGroup | Out-Null
    $AlreadyMember = $User.MemberOf -contains $NewGroupDN

    # Add new role-based group membership
    if (-not $AlreadyMember) {
        Add-ADGroupMember -Identity $NewGroup -Members $SamAccountName
        $Added = $true
    }

    # Move the AD object to the new OU
    Move-ADObject -Identity $User.ObjectGUID -TargetPath $NewOUPath
    $Moved = $true

    # Remove the old group last. If this fails, the catch block takes the new
    # access away again, so the user never keeps both roles.
    Remove-ADGroupMember -Identity $OldGroup -Members $SamAccountName -Confirm:$false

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
    $Failure = "$_"

    # Put back whatever had already changed
    try {
        if ($Moved) { Move-ADObject -Identity $User.ObjectGUID -TargetPath $OldParent }
        if ($Added) { Remove-ADGroupMember -Identity $NewGroup -Members $SamAccountName -Confirm:$false }
    }
    catch {
        $Failure += " | ROLLBACK FAILED, check this account by hand: $_"
    }

    $LogEntry = [PSCustomObject]@{
        Timestamp     = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Action        = "Mover"
        User          = $SamAccountName
        Department    = $NewDepartment
        GroupRemoved  = $OldGroup
        GroupAdded    = $NewGroup
        Approver      = $Approver
        Status        = "FAILED: $Failure"
    }

    $LogEntry | Export-Csv -Path $LogPath -Append -NoTypeInformation
    Write-Host "Failed to move user: $Failure" -ForegroundColor Red
    throw $Failure
}
