# RBAC model

This document describes the role-based access control (RBAC) structure used in this lab, and the reasoning behind it. The goal was to model a design that scales cleanly and enforces least privilege by default, not just a flat list of users.

## Design principles

- **Access follows role, not individual.** Users are never granted permissions directly — they're placed in a group that represents a role, and the group holds the access. This means access can be audited, changed, or revoked at the group level.
- **Department as the primary boundary.** Organizational Units (OUs) are structured by department, matching how the organization actually operates and making delegation and Group Policy scoping straightforward.
- **Groups are Global scope.** All role-based security groups use Global scope rather than Domain Local or Universal, since this is a single-domain environment and Global groups sync cleanly to Microsoft Entra ID for hybrid/cloud access scenarios.
- **Naming is predictable.** Every group follows `GRP-<Department>-<Role>`, so anyone reviewing Active Directory can understand what a group grants without needing separate documentation open next to it.

## OU structure

```
uwmlab.local
├── IT
├── Finance
├── Sales
├── HR
├── Servicing
├── Disabled Users
└── Service Accounts
```

- Department OUs (`IT`, `Finance`, `Sales`, `HR`, `Servicing`) hold active user accounts, organized by business function.
- **Disabled Users** is a dedicated landing zone for offboarded accounts. Moving a disabled account out of its department OU keeps department OUs limited to active employees, and makes stale/disabled accounts easy to locate and periodically clean up.
- **Service Accounts** is reserved for non-human accounts (automation, applications), kept separate from human identities so they can be governed under different policies.

## Group structure

| Group | Scope | Type | Purpose |
|---|---|---|---|
| `GRP-IT-Admins` | Global | Security | Elevated IT access — administrative tasks |
| `GRP-IT-Helpdesk` | Global | Security | Standard IT support access |
| `GRP-Finance-Users` | Global | Security | Standard Finance department access |
| `GRP-Finance-ReadOnly` | Global | Security | Read-only Finance access (e.g. auditors, cross-functional viewers) |
| `GRP-Sales-Users` | Global | Security | Standard Sales department access |
| `GRP-HR-Users` | Global | Security | Standard HR department access |
| `GRP-Servicing-Users` | Global | Security | Standard Loan Servicing department access |

## Why Global scope, specifically

Active Directory offers three group scopes, and the choice matters for how cleanly a design extends to hybrid identity:

- **Global** groups can contain users from the same domain only, but can be granted permissions anywhere in the forest — and critically, sync cleanly to Microsoft Entra ID, where they can be used directly for group-based access and licensing. This is the correct choice for groups that represent **people grouped by role**.
- **Domain Local** groups can contain accounts from any domain but can only grant permissions within the same domain — the right choice for groups that represent **access to a specific resource** (e.g. a shared folder), not people.
- **Universal** groups solve multi-domain/multi-forest scenarios, which don't apply to this single-domain lab, and add unnecessary Global Catalog replication overhead.

In a larger, multi-resource environment, the standard enterprise pattern is **A-G-DL-P** (Accounts → Global groups → Domain Local groups → Permissions). This lab implements the "A-G" half — role-based Global groups — since it doesn't yet have shared resources requiring their own Domain Local permission groups, but the design leaves room to add that layer without restructuring anything that already exists.

## How this ties into the JML lifecycle

- **Joiner**: a new user is created directly in their department OU and added to the appropriate `GRP-<Department>-<Role>` group in a single automated step — see `scripts/New-Joiner.ps1`.
- **Mover**: a role or department change moves the AD object to the new OU and swaps group membership — old group removed, new group added — see `scripts/Move-User.ps1`. This is deliberately explicit: a mover who keeps their old group membership is a common source of access creep in real organizations, and this design treats "remove the old access" as equally important as "grant the new access."
- **Leaver**: every group membership is captured and stripped, the account is disabled, and the object is relocated to `Disabled Users` — see `scripts/Remove-Leaver.ps1`.

## Known limitation

This lab uses a flat, department-based role model with a small number of groups per department. A larger organization would likely need finer-grained roles within each department (e.g. multiple approval tiers within Finance) and Domain Local groups mapped to specific resources. The structure here is intentionally kept simple enough to fully automate and audit within the scope of a personal lab, while still reflecting the same design principles a larger deployment would use.
