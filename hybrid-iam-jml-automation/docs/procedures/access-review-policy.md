# Access review and recertification policy

**Process:** Periodic access review
**Owner:** IAM / Identity team
**Applies to:** Security groups granting elevated or sensitive access within `uwmlab.local` and its federated Microsoft Entra ID tenant

## Purpose

Provisioning and offboarding handle access changes triggered by an event (a hire, a role change, a departure). This policy addresses the access that accumulates silently in between those events — the goal is to catch and correct access that no longer matches a person's actual role, independent of any specific request.

## Why this exists

Access granted correctly at the time of hire can become inappropriate over time without any single triggering event: responsibilities shift informally, temporary project access is never removed, or a manager approves a request without realizing the requester already has equivalent access elsewhere. Periodic recertification is the control that catches this category of drift.

## Scope

This policy applies first to the highest-risk groups — administrative and privileged access — and is designed to extend to standard department groups over time:

- `GRP-IT-Admins` (initial scope for this lab)
- Additional groups to be brought into scope: `GRP-IT-Helpdesk`, `GRP-Finance-ReadOnly`, and other groups granting non-standard access

## Review cycle

| Setting | Value |
|---|---|
| Frequency | Quarterly |
| Duration per review | 14 days |
| Reviewer | Group owner or designated manager |
| Scope | All current members of the in-scope group |
| Default if reviewer doesn't respond | No change (access is not automatically removed on non-response, to avoid disrupting business operations from an administrative gap — see note below) |

## Procedure

### 1. Review initiation

Microsoft Entra ID Access Reviews automatically initiates a new review cycle for each in-scope group on the configured schedule (quarterly). The designated reviewer receives notification that a review is open and pending their input.

### 2. Reviewer evaluation

For each member of the group, the reviewer answers a simple question: **does this person still need this access?** The reviewer records:

- A decision: **Approve** (access remains appropriate) or **Deny** (access should be removed)
- A written reason for the decision

Reasons are required, not optional — a decision without a rationale is not useful evidence during an actual audit, and requiring a reason also prompts the reviewer to actually think about the access rather than approving by default.

### 3. Results and enforcement

Once the review period closes:

- **Approved** members retain their group membership, with the decision and reason on record
- **Denied** members are automatically removed from the group (auto-apply is enabled for this policy)

### 4. Audit record

Every review's results — who was reviewed, the decision, the reason, and the reviewer — are retained in Microsoft Entra ID and can be exported on demand to satisfy an audit request.

## Relationship to the Joiner/Mover/Leaver process

Access reviews are a complementary control, not a replacement for JML procedures. Provisioning and offboarding handle access tied to a known event; access reviews handle everything that falls outside those events. A well-run identity program needs both — event-driven controls catch the moment access changes, and periodic review catches everything that slips through in between.

## Known limitation in this lab

Microsoft Entra Access Reviews requires Entra ID P2 (or Entra ID Governance) licensing. This lab used a time-limited free trial license to configure access reviews and open them for the role groups. The screenshots show reviews that are open, with no decisions entered yet. In a production deployment, this would run on properly licensed seats for every user in scope, on an ongoing basis.

## Related documents

- `docs/procedures/provisioning-procedure.md` — the Joiner process that initially grants access reviewed here
- `docs/procedures/offboarding-procedure.md` — full deprovisioning, distinct from a review-driven removal
- `docs/rbac-model.md` — the group structure that defines what is being reviewed
