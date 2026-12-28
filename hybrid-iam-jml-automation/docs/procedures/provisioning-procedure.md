# New user provisioning procedure

**Process:** Joiner
**Owner:** IAM / Identity team
**Applies to:** All new user accounts in the `uwmlab.local` Active Directory domain

## Purpose

This procedure defines the steps for requesting, approving, and provisioning access for a new employee, ensuring that no account is created without documented approval and that access granted matches the employee's role from day one.

## Trigger

A new hire is confirmed and requires system access, effective a specific start date.

## Procedure

### 1. Request submission

The requester (typically the hiring manager or HR) submits a provisioning request specifying:

- First and last name
- Department (`IT`, `Finance`, `Sales`, `HR`, or `Servicing`)
- Required access group (e.g. `GRP-IT-Helpdesk`)
- Requested by (name of requester, for audit trail)

In this lab, this is done via `scripts/New-JMLRequest.ps1`, which writes the request to a central queue (Azure Table Storage) with a status of `Pending`.

### 2. Approval routing

A scheduled workflow (Azure Logic App) checks the queue for pending requests and notifies the designated approver by email. The notification includes the requester's details and two options: **Approve** or **Reject**.

No request proceeds to provisioning without an explicit approval decision.

### 3. Approval decision

The approver reviews the request against business need and role requirements, then selects Approve or Reject. The decision and the approver (`ApprovedBy`) are recorded against the request. The approver must be someone other than the requester.

- **Approved** requests move to `Approved` status and await provisioning.
- **Rejected** requests are closed with no account created. The requester is expected to follow up with HR/hiring manager if the rejection needs revisiting.

### 4. Provisioning

A scheduled script (`scripts/Invoke-ApprovedRequests.ps1`) polls for approved, unprocessed requests and, for each one:

1. Creates the AD user account in the correct department Organizational Unit
2. Adds the user to the requested security group
3. Sets a temporary password with a forced change at next logon
4. Writes an entry to the audit log (`JML-Log.csv`) recording the action, approver, and timestamp
5. Sets `Processed` to `Yes` in the queue

If any step fails, `Processed` is set to `Failed` with a `FailureReason`. The request is not tried again until someone fixes the cause and sets `Processed` back to `No`.

### 5. Verification

The requester or IT confirms the new account is active and correctly scoped by checking:

- The user object exists in the expected OU (Active Directory Users and Computers)
- Group membership matches the request
- The account appears correctly in Microsoft Entra ID following the next sync cycle

## Roles and responsibilities

| Role | Responsibility |
|---|---|
| Requester (HR / hiring manager) | Submits accurate provisioning request |
| Approver | Reviews and approves/rejects based on business need |
| IAM system (automated) | Provisions access only after approval, logs the action |
| New employee's manager | Confirms access received matches what was requested |

## Audit trail

Every provisioning action is logged with: timestamp, action type, username, department, group granted, approver, and status. This log is the primary artifact reviewed during account audits — see `scripts/Get-AccessAudit.ps1` for the corresponding reporting tool.

## Related documents

- `docs/rbac-model.md` — group and OU design referenced in this procedure
- `docs/procedures/offboarding-procedure.md` — the corresponding Leaver process
- `docs/procedures/access-review-policy.md` — periodic recertification of access granted here
