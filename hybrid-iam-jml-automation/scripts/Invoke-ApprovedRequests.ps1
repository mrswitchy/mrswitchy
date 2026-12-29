<#
.SYNOPSIS
    Polls Azure Table Storage for approved, unprocessed JML requests and
    executes the corresponding Joiner/Mover/Leaver script.

.DESCRIPTION
    Part of a hybrid IAM lifecycle automation lab. This script is the bridge
    between a cloud-based approval workflow (Azure Table Storage + Logic Apps)
    and an on-premises Active Directory domain controller. It is designed to
    run on a schedule (Task Scheduler) so that approved requests are
    provisioned automatically, with no manual intervention after approval.

    Each request ends with Processed set to one of:
      Yes     the change was made in Active Directory
      Failed  nothing more will happen until someone checks FailureReason
              and sets Processed back to No

    A request is refused if ApprovedBy is empty, or if the approver is also
    the requester. ApprovedBy is written by the approval Logic App (see
    logic-apps/README.md) and is the name that goes into the audit log.

.CONFIGURATION
    Set these environment variables for the account that runs the task.
    Never write the key into this file.
      JML_STORAGE_ACCOUNT   storage account name
      JML_STORAGE_KEY       storage account key

    The key gives full control of the approval table. In production, use a
    managed identity or Azure Key Vault instead.

.NOTES
    Author: Ahmed Said
    Project: Hybrid IAM JML Automation Lab
#>

param(
    [string]$ScriptsPath = $PSScriptRoot,
    [string]$TableName   = "JMLRequests"
)

$ErrorActionPreference = "Stop"

$StorageAccountName = $env:JML_STORAGE_ACCOUNT
$StorageAccountKey  = $env:JML_STORAGE_KEY
if (-not $StorageAccountName -or -not $StorageAccountKey) {
    throw "Set JML_STORAGE_ACCOUNT and JML_STORAGE_KEY first."
}

function Get-TableHeader {
    param([string]$Resource)

    $Date = [DateTime]::UtcNow.ToString("R")
    $HMAC = New-Object System.Security.Cryptography.HMACSHA256
    $HMAC.Key = [Convert]::FromBase64String($StorageAccountKey)
    $Bytes = $HMAC.ComputeHash([Text.Encoding]::UTF8.GetBytes("$Date`n/$StorageAccountName/$Resource"))

    @{
        "x-ms-date"     = $Date
        "x-ms-version"  = "2020-12-06"
        "Authorization" = "SharedKeyLite ${StorageAccountName}:$([Convert]::ToBase64String($Bytes))"
        "Accept"        = "application/json;odata=nometadata"
    }
}

function Set-RequestResult {
    param($Item, [string]$Processed, [string]$FailureReason = "")

    $Resource = "$TableName(PartitionKey='$($Item.PartitionKey)',RowKey='$($Item.RowKey)')"
    $Headers = Get-TableHeader -Resource $Resource
    $Headers["If-Match"] = "*"
    $Headers["X-HTTP-Method"] = "MERGE"
    $Body = @{ Processed = $Processed; FailureReason = $FailureReason } | ConvertTo-Json

    Invoke-RestMethod -Method Post -Uri "https://$StorageAccountName.table.core.windows.net/$Resource" `
        -Headers $Headers -Body $Body -ContentType "application/json" | Out-Null
}

$Uri = "https://$StorageAccountName.table.core.windows.net/$TableName()"
$AllItems = (Invoke-RestMethod -Method Get -Uri $Uri -Headers (Get-TableHeader -Resource "$TableName()")).value

$PendingItems = @($AllItems | Where-Object {
    $_.ApprovalStatus -eq "Approved" -and $_.Processed -eq "No"
})

if ($PendingItems.Count -eq 0) {
    Write-Host "No approved, unprocessed requests found." -ForegroundColor Yellow
    return
}

$FailedCount = 0

foreach ($Item in $PendingItems) {
    Write-Host "Processing: $($Item.RequestType) - $($Item.RowKey)" -ForegroundColor Cyan

    try {
        if ([string]::IsNullOrWhiteSpace($Item.ApprovedBy)) {
            throw "ApprovedBy is empty, so the approval cannot be attributed."
        }
        if ($Item.ApprovedBy -eq $Item.RequestedBy) {
            throw "The requester cannot approve their own request."
        }

        switch ($Item.RequestType) {
            "Joiner" {
                & (Join-Path $ScriptsPath "New-Joiner.ps1") `
                    -FirstName $Item.FirstName -LastName $Item.LastName `
                    -Department $Item.Department -Group $Item.GroupName `
                    -Approver $Item.ApprovedBy
            }
            "Mover" {
                & (Join-Path $ScriptsPath "Move-User.ps1") `
                    -SamAccountName $Item.SamAccountName -NewDepartment $Item.Department `
                    -OldGroup $Item.OldGroupName -NewGroup $Item.GroupName `
                    -Approver $Item.ApprovedBy
            }
            "Leaver" {
                & (Join-Path $ScriptsPath "Remove-Leaver.ps1") `
                    -SamAccountName $Item.SamAccountName -Approver $Item.ApprovedBy
            }
            default { throw "Unknown request type '$($Item.RequestType)'." }
        }

        $Result = "Yes"
        $Reason = ""
    }
    catch {
        $FailedCount++
        $Result = "Failed"
        $Reason = "$_"
        Write-Host "Request $($Item.RowKey) failed: $Reason" -ForegroundColor Red
    }

    # Kept apart from the work above: a storage error here must not be
    # mistaken for a provisioning error.
    try {
        Set-RequestResult -Item $Item -Processed $Result -FailureReason $Reason
        Write-Host "Marked $($Item.RowKey) as Processed = $Result"
    }
    catch {
        $FailedCount++
        Write-Host "Could not update request $($Item.RowKey): $_" -ForegroundColor Red
    }
}

# Lets Task Scheduler show the run as failed
if ($FailedCount -gt 0) { exit 1 }
