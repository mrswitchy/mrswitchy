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

.CONFIGURATION
    Before running, replace the placeholder values below with your own
    environment's details. Do NOT commit real values to source control.

    Recommended production approach: store the storage account key in
    Windows Credential Manager or Azure Key Vault and retrieve it at runtime,
    rather than hardcoding it in the script (hardcoding is used here only to
    keep the lab's moving parts easy to follow).

.NOTES
    Author: [Your Name]
    Project: Hybrid IAM JML Automation Lab
#>

# --- Configuration (replace with your own values) ---
$StorageAccountName = "<YOUR-STORAGE-ACCOUNT-NAME>"
$StorageAccountKey  = "<YOUR-STORAGE-ACCOUNT-KEY>"      # see .CONFIGURATION note above
$TableName          = "JMLRequests"

$Version = "2020-12-06"
$Date = [DateTime]::UtcNow.ToString("R")
$Uri = "https://$StorageAccountName.table.core.windows.net/$TableName()"

$StringToSign = "$Date`n/$StorageAccountName/$TableName()"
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
    "Accept"        = "application/json;odata=nometadata"
}

$AllItems = (Invoke-RestMethod -Method Get -Uri $Uri -Headers $Headers).value

$PendingItems = $AllItems | Where-Object {
    $_.ApprovalStatus -eq "Approved" -and $_.Processed -eq "No"
}

if ($PendingItems.Count -eq 0) {
    Write-Host "No approved, unprocessed requests found." -ForegroundColor Yellow
    return
}

foreach ($Item in $PendingItems) {
    Write-Host "Processing: $($Item.RequestType) - $($Item.FirstName) $($Item.LastName)" -ForegroundColor Cyan

    try {
        switch ($Item.RequestType) {
            "Joiner" {
                & "C:\IAM-Lab\Scripts\New-Joiner.ps1" `
                    -FirstName $Item.FirstName -LastName $Item.LastName `
                    -Department $Item.Department -Group $Item.GroupName `
                    -Approver $Item.RequestedBy
            }
            "Mover" {
                & "C:\IAM-Lab\Scripts\Move-User.ps1" `
                    -SamAccountName $Item.SamAccountName -NewDepartment $Item.Department `
                    -OldGroup $Item.OldGroupName -NewGroup $Item.GroupName `
                    -Approver $Item.RequestedBy
            }
            "Leaver" {
                & "C:\IAM-Lab\Scripts\Remove-Leaver.ps1" `
                    -SamAccountName $Item.SamAccountName -Approver $Item.RequestedBy
            }
        }

        # Mark as processed
        $UpdateDate = [DateTime]::UtcNow.ToString("R")
        $UpdateStringToSign = "$UpdateDate`n/$StorageAccountName/$TableName(PartitionKey='$($Item.PartitionKey)',RowKey='$($Item.RowKey)')"
        $UpdateSigBytes = $HMAC.ComputeHash([Text.Encoding]::UTF8.GetBytes($UpdateStringToSign))
        $UpdateSignature = [Convert]::ToBase64String($UpdateSigBytes)
        $UpdateAuthHeader = "SharedKeyLite ${StorageAccountName}:${UpdateSignature}"

        $UpdateUri = "https://$StorageAccountName.table.core.windows.net/$TableName(PartitionKey='$($Item.PartitionKey)',RowKey='$($Item.RowKey)')"
        $UpdateHeaders = @{
            "x-ms-date"     = $UpdateDate
            "x-ms-version"  = $Version
            "Authorization" = $UpdateAuthHeader
            "Accept"        = "application/json;odata=nometadata"
            "If-Match"      = "*"
            "X-HTTP-Method" = "MERGE"
        }
        $UpdateBody = @{ Processed = "Yes" } | ConvertTo-Json

        Invoke-RestMethod -Method Post -Uri $UpdateUri -Headers $UpdateHeaders -Body $UpdateBody -ContentType "application/json"

        Write-Host "Marked as processed: $($Item.RowKey)" -ForegroundColor Green
    }
    catch {
        Write-Host "Error processing $($Item.RowKey): $_" -ForegroundColor Red
    }
}
