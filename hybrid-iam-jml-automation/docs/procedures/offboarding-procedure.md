# Offboarding procedure

**Process:** Leaver
**Owner:** IAM / Identity team
**Applies to:** All user accounts in the `uwmlab.local` Active Directory domain

## Purpose

This procedure defines the steps for revoking access when an employee leaves the organization or changes roles in a way that requires full deprovisioning. Timely, complete offboarding is one of the most common gaps in real-world access governance — this procedure treats removal of access with the same rigor as granting it.

## Trigger

An employee's departure (voluntary, involuntary, or contract end) is confirmed, with an effective date.

## Procedure

### 1. Request submission

The requester (typically the manager or HR) submits an offboarding request specifying:

- The employee's account (`SamAccountName`)
- Requested by (name of requester, for audit trail)

In this lab, this is submitted via `scripts/New-JMLRequest.ps1` with request type `Leaver`, written to the central request queue with status `Pending`.

### 2. Approval routing

As with provisioning, a scheduled Logic App notifies the designated approver by email with **Approve** / **Reject** options. Offboarding requests are approved through the same governed workflow as new access — deprovisioning is not treated as a "lesser" action that can bypass review, since incorrect or premature offboarding can disrupt business operations just as much as delayed offboarding creates security risk.

### 3. Approval decision

The approver confirms the request is legitimate (correct employee, correct effective date) and approves or rejects. The decision and the approver are recorded.

### 4. Deprovisioning

A scheduled script (`scripts/Invoke-ApprovedRequests.ps1`) polls for approved Leaver requests and, for each one, runs `scripts/Remove-Leaver.ps1`, which:

1. **Captures every group the user is currently a member of**, before making any changes — this list becomes part of the audit record
2. **Removes the user from every group** — not just the department group the user was originally provisioned into. Real employees accumulate access over time (project groups, temporary elevated access, cross-department groups); removing only the "obvious" group is a common source of leftover access after offboarding
3. **Disables the account** — the account is not deleted at this stage, preserving it for any legal/compliance hold requirements
4. **Moves the account** to the `Disabled Users` Organizational Unit, separating it from active department OUs
5. **Logs the action**, including the full list of groups that were removed, to the audit log

### 5. Downstream access revocation

Following the next Microsoft Entra Connect sync cycle, the disabled state propagates to Microsoft Entra ID. Since AWS access in this lab is federated through Entra ID (SAML), a disabled Entra identity is no longer able to authenticate into AWS — access is cut off at the source rather than needing to be separately revoked in each downstream system.

### 6. Verification

IT or the requester confirms:

- The account shows as disabled in Active Directory Users and Computers
- The account has no remaining group memberships (aside from the default `Domain Users`)
- The account has moved to the `Disabled Users` OU
- The account no longer appears able to authenticate to federated systems (AWS)

## Roles and responsibilities

| Role | Responsibility |
|---|---|
| Requester (manager / HR) | Submits accurate, timely offboarding request |
| Approver | Confirms legitimacy of the request |
| IAM system (automated) | Fully revokes access, disables the account, logs every group removed |
| IT | Verifies downstream systems no longer permit access |

## Why full group capture matters

A design decision worth calling out: the offboarding script logs the **complete list of groups removed**, captured before any changes are made. If group membership were only checked after removal, the log would incorrectly show no access was removed at all, even though it was — a subtle failure mode that would make the audit trail useless at the exact moment it matters most. This is treated as a required, not optional, part of the deprovisioning step.

## Retention note

This lab disables and relocates accounts rather than deleting them, consistent with standard practice around legal hold and audit trail preservation. Deletion, if required, would be a separate, deliberate step outside this automated procedure.

## Related documents

- `docs/rbac-model.md` — group and OU design referenced in this procedure
- `docs/procedures/provisioning-procedure.md` — the corresponding Joiner process
- `docs/procedures/access-review-policy.md` — periodic recertification that can also surface access requiring removal outside of a formal offboarding event
