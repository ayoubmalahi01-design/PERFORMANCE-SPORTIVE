# Migration order

The `0001`–`0012` chain is a one-time bootstrap for an empty, disposable,
locally authorised database. **Never replay it on the existing hosted project.**
The hosted project was upgraded additively with `0013`–`0016`; these are the
Platform Owner follow-up migrations recorded in its migration history.

| # | File | Depends on | Creates / changes | Critical invariant |
|---:|---|---|---|---|
| 0001 | `0001_foundations.sql` | empty DB | `extensions`, `app`, `app_private` schemas; `pgcrypto`; nine base enums; the owner role is added by upgrade migration 0013 | Only four roles; no legacy role enum |
| 0002 | `0002_platform_identity.sql` | 0001 | institutions, logo history, profiles, memberships, Platform Owner institution-scope grants, invitations, events, permission catalog table | Profiles have no `institution_id`; only token hash stored |
| 0003 | `0003_institution_configuration.sql` | 0002 | sections, years, tests, SUR20/legacy BARÈME, students, notes, cancellations | One active year; one active SUR20 per gender; active levels immutable |
| 0004 | `0004_results_health_attendance.sql` | 0003 | results, status history, attendance, sessions, rehab markers, Hooper, measurements | Result unique per student/test/year/date; Hooper and BMI invariants |
| 0005 | `0005_communication_files_notebook.sql` | 0004 | conversations, participants, messages, reads, programs, private notebook | Participant-only messaging; owner-only notebook |
| 0006 | `0006_audit_and_retention.sql` | 0005 | audit log and three retention/cleanup archives | Append-only audit; deletion metadata retained |
| 0007 | `0007_authorization_functions.sql` | 0006 | role normalization, active-user, permission, accessible-institution, invite-authority and audit-context helpers | Pending/rejected fail closed; Platform Owner institution scope is explicit or creator-derived |
| 0008 | `0008_triggers.sql` | 0007 | timestamps, lineage, validation, append-only guards, audit capture, status history | Server-side enforcement independent of client code |
| 0009 | `0009_rls_policies.sql` | 0008 | RLS on all protected tables and operation-specific policies | No `FOR ALL`; no client audit/invitation/membership writes |
| 0010 | `0010_rpc_and_privileges.sql` | 0009 | invitation, approval, status, retention, BAREME and audit RPCs; final grants/revokes | Raw token returned once; exact `PERMANENT_DELETE`; broad grants revoked |
| 0011 | `0011_storage_and_seeds.sql` | 0010 | two private buckets, seven storage policies, permission catalog seed, default bootstrap and context RPC | No client program DELETE; no invented BARÈME values |
| 0012 | `0012_atomic_institution_creation.sql` | 0011 | atomic `app.create_institution`, neutralized creator self-grant trigger, owner creator-derived `accessible_institution_ids`/`role_for_institution`, `created_by` protection, direct-insert closure, scoped grant/revoke hardening | One transaction; no self-grant row; `current_role` remains platform-only; director institution update preserved |

| 0013 | `0013_add_platform_owner_role.sql` | 0012 + hosted project patches | Adds the `platform_owner` enum value in a separate committed migration | Enum value is committed before any function/constraint references it |
| 0014 | `0014_platform_owner_identity.sql` | 0013 | Binds `platform_owner` to `ayoubmalleh772@gmail.com`, exposes the public owner role from `app.my_context()`, and adds explicit owner institution-scope RPC | Only the exact owner UUID/email can hold the role; legacy SQL authorization maps internally |
| 0015 | `0015_platform_owner_runtime_compatibility.sql` | 0014 | Updates membership decision triggers and invitation cancel/resend authorization for the new owner identity | Only Platform Owner can approve/reject; invitation actions retain institution scope |
| 0016 | `0016_platform_owner_account_lifecycle.sql` | 0015 + hosted project | Adds active/suspended/deleted profile state, a central active-user gate, PII-redacted profile audit payloads, and the Platform Owner account-status RPC | Suspended/deleted accounts lose access immediately; final deletion preserves profile UUID and all historical references |

> **Corrected chain:** `0002` creates `profiles` before `institutions` (required by the `created_by` foreign key). `0007`/`0008` use `profiles.platform_role` for platform identity and resolve institution roles through active `institution_memberships`. Institution permissions use `has_permission(text, uuid)`; the one-argument overload is reserved for platform permissions. `0012` is included in the one-time clean bootstrap but is also the separately reviewed additive patch required by the existing hosted project.

## Application and safety notes

- This is a one-time bootstrap for a new empty database, not a repeatable migration or an upgrade script.
- Some object definitions are intentionally one-time (`CREATE TABLE`, trigger creation); do not replay the chain.
- The hosted project received additive migrations 0013–0016 on 2026-11-25. Never replay the bootstrap chain on the existing database.
- If a local runtime becomes available, parse and apply in a throwaway database first, then run catalog, RLS, Auth and Storage tests from `docs/TESTING.md`.

## Files intentionally outside this sequence

- Old `database/migrations/001`–`004`: historical references only.
- Staging notes, addendums, quarantine SQL and V5/V6 reports: evidence only.
- Existing Cloudflare configuration: unchanged and outside this implementation.

## Hosted-project role compatibility

The user-facing platform role is `platform_owner`, assigned only to `ayoubmalleh772@gmail.com`. The old PostgreSQL enum value `supervisor` and legacy SQL function/table names remain only as an internal compatibility sentinel for existing RLS and audited RPCs; they are not assignable to profiles, institution memberships, or invitations.
