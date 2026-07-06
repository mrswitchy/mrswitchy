# Hybrid IAM Lifecycle Automation Lab

A hands on lab that automates the full **Joiner / Mover / Leaver (JML)** lifecycle across a hybrid identity environment: an on premises Active Directory domain controller (AWS EC2), synced to **Microsoft Entra ID**, with governed access extended to **AWS** via SAML federation.

Built to mirror the day to day responsibilities of an IAM Analyst role — account provisioning, approval gated access requests, RBAC, access recertification, and audit reporting — using infrastructure I stood up and automated myself.

---

## Why this project

Most IAM portfolio projects stop at "I created some AD users." This lab goes further: it models the **process** a real IAM team runs — a request comes in, it's routed for approval, only then is access granted, and every action is logged for audit. The goal was to demonstrate not just tool familiarity, but an understanding of *access governance* as a discipline.

## Architecture

![Hybrid identity architecture](docs/architecture/hybrid_identity_architecture.svg)

| Layer | Technology |
|---|---|
| Identity source | Windows Server 2025 (AWS EC2) — Active Directory Domain Services |
| Hybrid sync | Microsoft Entra Connect Sync |
| Cloud identity & governance | Microsoft Entra ID — groups, Access Reviews |
| Approval workflow | Azure Table Storage + Azure Logic Apps + email based approval |
| Automation | PowerShell (Joiner / Mover / Leaver / Audit scripts) |
| Downstream cloud access | AWS IAM Identity Center — SAML federation with Entra ID |

## How a request flows through the system

![JML request flow](docs/architecture/jml_request_flow.svg)

1. A request (Joiner, Mover, or Leaver) is submitted and written to an Azure Table Storage queue.
2. A scheduled Logic App finds pending requests and emails the approver with **Approve** / **Reject** links.
3. The approver clicks a link — no login required, the decision is carried in a signed URL.
4. A second Logic App updates the request's status in the table.
5. A scheduled PowerShell script on the domain controller polls for approved but unprocessed requests, runs the matching AD script, and logs the action.

Nothing is provisioned in Active Directory until a human has explicitly approved it — that approval gate is the core governance control this lab is built around.

## The lab in action

**Approval request, delivered by email:**

![Approval email](screenshots/04-approval-email.png)

**New account, correctly placed in Active Directory:**

![User created in AD](screenshots/08-user-created-in-ad.png)

**A completed access review, with real approve/deny decisions and reasons on record:**

![Access review results](screenshots/14-access-review-results.png)

**Entra ID group membership federated to an AWS account assignment:**

![AWS group and account assignment](screenshots/16-aws-group-account-assignment.png)

The full sequence — from request submission through provisioning, sync, and cross cloud access — is documented step by step in [`screenshots/`](screenshots/).

## What's inside

```
├── docs/
│   ├── architecture/         Diagrams (system view + request flow)
│   ├── procedures/           Provisioning, offboarding, and access review procedures
│   └── rbac-model.md         OU and group design, and the reasoning behind it
├── scripts/                  PowerShell automation (Joiner, Mover, Leaver, audit, request submission, polling)
├── logic-apps/               Exported (sanitized) Logic App definitions
├── screenshots/               The lifecycle in action, end to end
└── sample-output/             Sample audit log and access report output
```

## Core capabilities

- **Provisioning and deprovisioning** — PowerShell scripts create, move, and disable AD accounts, placing users in the correct OU and security group based on role (least privilege by design)
- **Approval gate** — no account is created or modified without a logged approval decision
- **RBAC** — department based OUs and `GRP-<Department>-<Role>` security groups model least privilege access
- **Access recertification** — Microsoft Entra Access Reviews on privileged groups, with real approve/deny decisions and reasons on record
- **Audit reporting** — a script that pulls live AD state and flags stale or disabled accounts, exported to CSV
- **Cross cloud access** — Entra ID group membership federates to AWS console access via SAML, so identity governance extends past Microsoft's ecosystem

## Notes on scope and honesty

This is a personal lab, not a production deployment, and a couple of things are worth calling out directly rather than glossing over:

- **AWS SCIM auto provisioning was not completed.** SAML federation between Entra ID and AWS IAM Identity Center is fully configured and working. Automatic group and user provisioning via SCIM hit a persistent `UnauthorizedException` from AWS's SCIM endpoint that I wasn't able to resolve within the scope of this lab (verified: fresh tokens, both IPv4 and dual stack endpoints, and confirmed identity source configuration, all correct). Group membership on the AWS side is mirrored manually as a result. In a production environment, this would use SCIM for continuous, automatic sync.
- **Secrets are placeholders.** Every script in this repo has had real credentials replaced with `<PLACEHOLDER>` values. See each script's header comment for what needs to be filled in, and consider Azure Key Vault or Windows Credential Manager for real deployments instead of hardcoding.
- **Entra ID P2 was used on a free trial** to demonstrate Access Reviews, since this feature requires premium licensing in a production tenant.

## How this maps to a real IAM Analyst role

| Job requirement | Where it's demonstrated |
|---|---|
| Creating, editing, disabling user accounts | `scripts/New-Joiner.ps1`, `Move-User.ps1`, `Remove-Leaver.ps1` |
| Ensuring approvals before granting access | Azure Table Storage + Logic Apps approval workflow |
| Least privilege / RBAC | `docs/rbac-model.md`, OU and group design |
| Joiner / Mover / Leaver process | End to end flow, see diagram above |
| Account audits and permission reporting | `scripts/Get-AccessAudit.ps1`, `sample-output/` |
| Access governance and recertification | Entra ID Access Reviews, `docs/procedures/access-review-policy.md` |
| Policies and procedures | `docs/procedures/` |

## Getting started (if you want to reproduce this)

1. Stand up a Windows Server 2025 instance and promote it to a domain controller
2. Run the scripts in `scripts/` against your own AD environment (fill in the placeholder config at the top of each)
3. Provision an Azure Storage Account with a `JMLRequests` table, matching the schema used in `New-JMLRequest.ps1`
4. Recreate the two Logic Apps described in `docs/procedures/` using your own storage connection and approver email
5. Install Entra Connect Sync to bring your AD into Entra ID
6. Optionally, federate an AWS account via IAM Identity Center for the downstream access piece

## Author's note

This project intentionally documents where things went wrong, not just where they went right — the SCIM troubleshooting process, the Logic Apps authorization quirks, and the connector limitations I hit along the way. I think that's a more honest and more useful signal of hands on experience than a lab where everything worked on the first try.
