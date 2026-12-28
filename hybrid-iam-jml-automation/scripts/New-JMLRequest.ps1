<#
.SYNOPSIS
    Submits a new JML request into Azure Table Storage (the intake queue).

.DESCRIPTION
    Part of a hybrid IAM lifecycle automation lab. Simulates the "intake"
    step of the JML lifecycle - the entry point that would, in a real
    organization, be a form or ticketing system. Writes a new request
    row to Azure Table Storage with an ApprovalStatus of "Pending",
    which a scheduled Logic App then picks up to route for approval.

.PARAMETER RequestType
    Joiner, Mover, or Leaver.

.PARAMETER FirstName
    Required for Joiner requests.

.PARAMETER LastName
    Required for Joiner requests.

.PARAMETER Department
    Required for Joiner and Mover requests.

.PARAMETER GroupName
    The security group being granted.

.PARAMETER OldGroupName
    Required for Mover requests - the group being removed.

.PARAMETER SamAccountName
    Required for Mover and Leaver requests - the existing account being
    changed or offboarded.

.PARAMETER RequestedBy
    The name of the requester, recorded for audit purposes.

.EXAMPLE
    .\New-JMLRequest.ps1 -RequestType "Joiner" -FirstName "Alex" -LastName "Rivera" `
        -Department "IT" -GroupName "GRP-IT-Helpdesk" -RequestedBy "M.Smith"

.NOTES
    Author: Ahmed Said
    Project: Hybrid IAM JML Automation Lab

    This uses the Azure Table Storage REST API directly with SharedKeyLite
    signing, rather than the Az.Storage PowerShell module, to keep the
    lab's moving parts transparent and dependency-free. In a production
    script, prefer the Az.Storage module or an Azure SDK.

    Set JML_STORAGE_ACCOUNT and JML_STORAGE_KEY as environment variables
    before running. Never write the key into this file.
#>

param(
    [Parameter(Mandatory=$true)][ValidateSet("Joiner","Mover","Leaver")][string]$RequestType,
    [string]$FirstName,
    [string]$LastName,
    [string]$Department,
    [string]$GroupName,
    [string]$OldGroupName,
    [string]$SamAccountName,
    [Parameter(Mandatory=$true)][string]$RequestedBy
)

# --- Configuration ---
$StorageAccountName = $env:JML_STORAGE_ACCOUNT
$StorageAccountKey  = $env:JML_STORAGE_KEY
if (-not $StorageAccountName -or -not $StorageAccountKey) {
    throw "Set JML_STORAGE_ACCOUNT and JML_STORAGE_KEY first."
}
$TableName          = "JMLRequests"

# --- Build the auth signature for the Azure Table Storage REST API ---
$Version   = "2020-12-06"
$Date      = [DateTime]::UtcNow.ToString("R")
$RowKey    = [guid]::NewGuid().ToString()
$PartitionKey = $RequestType

$Uri = "https://$StorageAccountName.table.core.windows.net/$TableName"

$Body = @{
    PartitionKey    = $PartitionKey
    RowKey          = $RowKey
    RequestType     = $RequestType
    FirstName       = $FirstName
    LastName        = $LastName
    Department      = $Department
    GroupName       = $GroupName
    OldGroupName    = $OldGroupName
    SamAccountName  = $SamAccountName
    RequestedBy     = $RequestedBy
    ApprovalStatus  = "Pending"
    Processed       = "No"
} | ConvertTo-Json

$StringToSign = "$Date`n/$StorageAccountName/$TableName"
$KeyBytes = [Convert]::FromBase64String($StorageAccountKey)
$HMAC = New-Object System.Security.Cryptography.HMACSHA256
$HMAC.Key = $KeyBytes
$SignatureBytes = $HMAC.ComputeHash([Text.Encoding]::UTF8.GetBytes($StringToSign))
$Signature = [Convert]::ToBase64String($SignatureBytes)

$AuthHeader = "SharedKeyLite ${StorageAccountName}:${Signature}"

$Headers = @{
    "x-ms-date"    = $Date
    "x-ms-version" = $Version
    "Authorization" = $AuthHeader
    "Content-Type"  = "application/json"
    "Accept"        = "application/json;odata=nometadata"
}

try {
    Invoke-RestMethod -Method Post -Uri $Uri -Headers $Headers -Body $Body
    Write-Host "Request submitted successfully. RequestType: $RequestType, RowKey: $RowKey" -ForegroundColor Green
}
catch {
    Write-Host "Failed to submit request: $_" -ForegroundColor Red
}
