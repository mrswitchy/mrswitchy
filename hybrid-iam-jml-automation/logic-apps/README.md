# Approval workflows

Two Azure Logic Apps connect the request table to a person. Their definitions are not exported here. This page describes what each one does, so they can be rebuilt.

## 1. Send approval email

- **Trigger:** a schedule.
- **Reads:** rows in `JMLRequests` where `ApprovalStatus` is `Pending`.
- **Does:** emails the approver the request details, with one link to approve and one to reject.

## 2. Record decision

- **Trigger:** an HTTP request, made when the approver opens a link.
- **Reads:** `PartitionKey`, `RowKey` and `Decision` from the link.
- **Writes to the row:**

| Field | Value |
|---|---|
| `ApprovalStatus` | `Approved` or `Rejected` |
| `ApprovedBy` | The approver that the email was sent to |

`Invoke-ApprovedRequests.ps1` refuses any request where `ApprovedBy` is empty or matches `RequestedBy`. The scripts used for the July 2026 screenshots did not have this field, so a workflow built for them needs it added first.

## Security notes

- The link contains the workflow's shared access signature. Treat it like a password: keep it out of screenshots, logs and tickets, and regenerate the workflow's access key if it leaks.
- The signature does not cover the `Decision` or `RowKey` values, and the approver does not sign in. `ApprovedBy` therefore says who was asked, not who clicked. The main README lists the planned fix.
- Remove callback URLs, connection details and subscription IDs before sharing an exported definition.
