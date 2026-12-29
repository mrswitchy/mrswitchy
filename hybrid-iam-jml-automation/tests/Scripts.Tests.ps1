# Run from the lab folder: Invoke-Pester tests
# Active Directory and Azure are replaced by mocks, so this runs anywhere.
# Shared test state is global, because the scripts run in their own scope.

BeforeAll {
    $Scripts = Join-Path $PSScriptRoot "../scripts"

    # Stand-ins, so that the commands exist on machines without the AD module
    function New-ADUser { param($Name, $GivenName, $Surname, $SamAccountName, $UserPrincipalName, $Path, $AccountPassword, $Enabled, $ChangePasswordAtLogon) }
    function Get-ADUser { param($Identity, $Filter, $Properties) }
    function Get-ADGroup { param($Identity) }
    function Add-ADGroupMember { param($Identity, $Members) }
    function Remove-ADGroupMember { [CmdletBinding(SupportsShouldProcess)] param($Identity, $Members) }
    function Move-ADObject { param($Identity, $TargetPath) }
    function Disable-ADAccount { param($Identity) }

    $Common = @{ Domain = "DC=test,DC=local"; LogPath = "" }
}

Describe "Joiner, Mover and Leaver scripts" {
    BeforeEach {
        $Common.LogPath = Join-Path $TestDrive "$([guid]::NewGuid()).csv"
        $global:TestCalls = [System.Collections.Generic.List[string]]::new()

        Mock Get-ADGroup { [PSCustomObject]@{ Name = "$Identity"; DistinguishedName = "CN=$Identity,DC=test,DC=local" } }
        Mock Get-ADUser {
            [PSCustomObject]@{
                DistinguishedName = "CN=Doe\, Jane,OU=Finance,DC=test,DC=local"
                ObjectGUID = "guid-1"
                MemberOf = @("CN=GRP-Finance-Users,DC=test,DC=local", "CN=Project-X,DC=test,DC=local")
            }
        }
        Mock New-ADUser { $global:TestCalls.Add("create $SamAccountName") }
        Mock Add-ADGroupMember { $global:TestCalls.Add("add $Identity") }
        Mock Remove-ADGroupMember { $global:TestCalls.Add("remove $Identity") }
        Mock Move-ADObject { $global:TestCalls.Add("move $TargetPath") }
        Mock Disable-ADAccount { $global:TestCalls.Add("disable $Identity") }
    }

    AfterEach { Remove-Variable TestCalls -Scope Global }

    It "creates a joiner, adds the group and logs the approver" {
        & "$Scripts/New-Joiner.ps1" -FirstName Jane -LastName Doe -Department Finance -Group GRP-Finance-Users -Approver "A.Lee" @Common
        $TestCalls | Should -Be @("create jane.doe", "add GRP-Finance-Users")
        $Log = Import-Csv $Common.LogPath
        $Log.Approver | Should -Be "A.Lee"
        $Log.Status | Should -Be "Success"
    }

    It "does not create an account when the group is missing" {
        Mock Get-ADGroup { throw "group not found" }
        { & "$Scripts/New-Joiner.ps1" -FirstName Jane -LastName Doe -Department Finance -Group GRP-Typo -Approver "A.Lee" @Common } | Should -Throw "*group not found*"
        $TestCalls | Should -BeNullOrEmpty
        (Import-Csv $Common.LogPath).Status | Should -BeLike "FAILED*"
    }

    It "treats a non-terminating error as a failure" {
        Mock New-ADUser { Write-Error "account already exists" }
        { & "$Scripts/New-Joiner.ps1" -FirstName Jane -LastName Doe -Department Finance -Group GRP-Finance-Users -Approver "A.Lee" @Common } | Should -Throw
        (Import-Csv $Common.LogPath).Status | Should -BeLike "FAILED*"
    }

    It "moves a user and removes the old group last" {
        & "$Scripts/Move-User.ps1" -SamAccountName jane.doe -NewDepartment Sales -OldGroup GRP-Finance-Users -NewGroup GRP-Sales-Users -Approver "A.Lee" @Common
        $TestCalls | Should -Be @("add GRP-Sales-Users", "move OU=Sales,DC=test,DC=local", "remove GRP-Finance-Users")
    }

    It "undoes a move when the old group cannot be removed" {
        Mock Remove-ADGroupMember { throw "access denied" } -ParameterFilter { $Identity -eq "GRP-Finance-Users" }
        { & "$Scripts/Move-User.ps1" -SamAccountName jane.doe -NewDepartment Sales -OldGroup GRP-Finance-Users -NewGroup GRP-Sales-Users -Approver "A.Lee" @Common } | Should -Throw "*access denied*"
        $TestCalls | Should -Be @("add GRP-Sales-Users", "move OU=Sales,DC=test,DC=local", "move OU=Finance,DC=test,DC=local", "remove GRP-Sales-Users")
    }

    It "removes every group from a leaver and logs them" {
        & "$Scripts/Remove-Leaver.ps1" -SamAccountName jane.doe -Approver "A.Lee" @Common
        $TestCalls | Should -Contain "disable jane.doe"
        $TestCalls | Should -Contain "move OU=Disabled Users,DC=test,DC=local"
        Should -Invoke Remove-ADGroupMember -Times 2 -Exactly
        (Import-Csv $Common.LogPath).GroupRemoved | Should -BeLike "*GRP-Finance-Users*; *Project-X*"
    }
}

Describe "Invoke-ApprovedRequests" {
    BeforeAll {
        # Fake child scripts that record how they were called
        $Fakes = Join-Path $TestDrive "fakes"
        New-Item -ItemType Directory $Fakes | Out-Null
        Set-Content "$Fakes/New-Joiner.ps1" 'param($FirstName,$LastName,$Department,$Group,$Approver) if ($LastName -eq "Broken") { throw "account already exists" }; $global:SeenApprovers += $Approver'
        Set-Content "$Fakes/Remove-Leaver.ps1" 'param($SamAccountName,$Approver) $global:SeenApprovers += $Approver'

        function New-Request {
            param($Id, $LastName = "Doe", $ApprovedBy = "A.Lee", $Status = "Approved", $Type = "Joiner")
            [PSCustomObject]@{
                PartitionKey = $Type; RowKey = $Id; RequestType = $Type; FirstName = "Jane"; LastName = $LastName
                Department = "IT"; GroupName = "GRP-IT-Helpdesk"; SamAccountName = "jane.doe"
                RequestedBy = "M.Smith"; ApprovedBy = $ApprovedBy; ApprovalStatus = $Status; Processed = "No"
            }
        }
    }

    BeforeEach {
        $env:JML_STORAGE_ACCOUNT = "testaccount"
        $env:JML_STORAGE_KEY = [Convert]::ToBase64String([byte[]](1..32))
        $global:SeenApprovers = @()
        $global:TestUpdates = @{}
        Mock Invoke-RestMethod { [PSCustomObject]@{ value = $global:TestRequests } } -ParameterFilter { $Method -eq "Get" }
        Mock Invoke-RestMethod {
            $Id = [regex]::Match("$Uri", "RowKey='([^']+)'").Groups[1].Value
            $global:TestUpdates[$Id] = $Body | ConvertFrom-Json
        } -ParameterFilter { $Method -eq "Post" }
    }

    AfterEach {
        Remove-Item Env:JML_STORAGE_ACCOUNT, Env:JML_STORAGE_KEY -ErrorAction SilentlyContinue
        Remove-Variable SeenApprovers, TestRequests, TestUpdates -Scope Global -ErrorAction SilentlyContinue
    }

    It "passes the approver, not the requester" {
        $global:TestRequests = @(New-Request -Id "r1")
        & "$Scripts/Invoke-ApprovedRequests.ps1" -ScriptsPath $Fakes
        $SeenApprovers | Should -Be @("A.Lee")
        $TestUpdates["r1"].Processed | Should -Be "Yes"
    }

    It "marks a failed request as Failed and carries on" {
        $global:TestRequests = @((New-Request -Id "r1" -LastName "Broken"), (New-Request -Id "r2" -Type "Leaver"))
        & "$Scripts/Invoke-ApprovedRequests.ps1" -ScriptsPath $Fakes
        $TestUpdates["r1"].Processed | Should -Be "Failed"
        $TestUpdates["r1"].FailureReason | Should -BeLike "*already exists*"
        $TestUpdates["r2"].Processed | Should -Be "Yes"
    }

    It "refuses a request when <Case>" -ForEach @(
        @{ Case = "nobody is recorded as approver"; By = "" }
        @{ Case = "the requester approved it"; By = "M.Smith" }
    ) {
        $global:TestRequests = @(New-Request -Id "r1" -ApprovedBy $By)
        & "$Scripts/Invoke-ApprovedRequests.ps1" -ScriptsPath $Fakes
        $SeenApprovers | Should -BeNullOrEmpty
        $TestUpdates["r1"].Processed | Should -Be "Failed"
    }

    It "ignores requests that are <Status>" -ForEach @(@{ Status = "Pending" }, @{ Status = "Rejected" }) {
        $global:TestRequests = @(New-Request -Id "r1" -Status $Status)
        & "$Scripts/Invoke-ApprovedRequests.ps1" -ScriptsPath $Fakes
        $SeenApprovers | Should -BeNullOrEmpty
        $TestUpdates.Count | Should -Be 0
    }

    It "stops when the storage key is not set" {
        Remove-Item Env:JML_STORAGE_KEY
        { & "$Scripts/Invoke-ApprovedRequests.ps1" -ScriptsPath $Fakes } | Should -Throw "*JML_STORAGE_KEY*"
    }
}

Describe "Get-AccessAudit" {
    It "flags only accounts past the limit, or never used" {
        Mock Get-ADGroup { [PSCustomObject]@{ Name = "GRP-IT-Helpdesk" } }
        Mock Get-ADUser {
            foreach ($Case in @(@("recent", 16), @("old", 45), @("never", $null))) {
                [PSCustomObject]@{
                    SamAccountName = $Case[0]; Enabled = $true; MemberOf = @("x"); whenCreated = Get-Date
                    DistinguishedName = "CN=$($Case[0]),OU=IT,DC=test,DC=local"
                    LastLogonDate = if ($null -ne $Case[1]) { (Get-Date).AddDays(-$Case[1]) }
                }
            }
        }
        & "$Scripts/Get-AccessAudit.ps1" -ReportFolder $TestDrive
        $Report = Import-Csv (Get-ChildItem $TestDrive -Filter "AccessAudit_*.csv").FullName
        ($Report | Where-Object StaleAccount -eq "True").SamAccountName | Sort-Object | Should -Be @("never", "old")
    }
}
