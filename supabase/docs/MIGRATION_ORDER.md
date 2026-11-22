# Migration order

Apply these files **only in numeric order** to an empty, disposable,
locally authorised database. No migration has been applied here.

| # | File | Depends on | Creates / changes | Critical invariant |
|---:|---|---|---|---|
| 0001 | `0001_foundations.sql` | empty DB | `extensions`, `app`, `app_private` schemas; `pgcrypto`; nine enums | Only four roles; no legacy role enum |
| 0002 | `0002_platform_identity.sql` | 0001 | institutions, logo history, profiles, memberships, supervisor grants, invitations, events, permission catalog table | Profiles have no `institution_id`; only token hash stored |
| 0003 | `0003_institution_configuration.sql` | 0002 | sections, years, tests, SUR20/legacy BARÈME, students, notes, cancellations | One active year; one active SUR20 per gender; active levels immutable |
| 0004 | `0004_results_health_attendance.sql` | 0003 | results, status history, attendance, sessions, rehab markers, Hooper, measurements | Result unique per student/test/year/date; Hooper and BMI invariants |
| 0005 | `0005_communication_files_notebook.sql` | 0004 | conversations, participants, messages, reads, programs, private notebook | Participant-only messaging; owner-only notebook |
| 0006 | `0006_audit_and_retention.sql` | 0005 | audit log and three retention/cleanup archives | Append-only audit; deletion metadata retained |
| 0007 | `0007_authorization_functions.sql` | 0006 | role normalization, active-user, permission, accessible-institution, invite-authority and audit-context helpers | Pending/rejected fail closed; supervisor has no implicit scope |
| 0008 | `0008_triggers.sql` | 0007 | timestamps, lineage, validation, append-only guards, audit capture, status history | Server-side enforcement independent of client code |
| 0009 | `0009_rls_policies.sql` | 0008 | RLS on all protected tables and operation-specific policies | No `FOR ALL`; no client audit/invitation/membership writes |
| 0010 | `0010_rpc_and_privileges.sql` | 0009 | invitation, approval, status, retention, BAREME and audit RPCs; final grants/revokes | Raw token returned once; exact `PERMANENT_DELETE`; broad grants revoked |
| 0011 | `0011_storage_and_seeds.sql` | 0010 | two private buckets, seven storage policies, permission catalog seed, default bootstrap and context RPC | No client program DELETE; no invented BARÈME values |

## Re-run and application notes

- Enums and role permissions use guarded/`ON CONFLICT` patterns where practical.
- Table/trigger/policy definitions use `IF NOT EXISTS` or explicit `DROP … IF EXISTS` followed by `CREATE`, so individual files are defensively written; the intended workflow remains a single ordered application to an empty database.
- The migration runner, not this repository, controls any eventual remote state. No remote runner was invoked.
- If a local runtime becomes available, parse and apply in a throwaway database first, then run catalog, RLS, Auth and Storage tests from `docs/TESTING.md`.

## Files intentionally outside this sequence

- Old `database/migrations/001`–`004`: historical references only.
- Staging notes, addendums, quarantine SQL and V5/V6 reports: evidence only.
- Existing Cloudflare configuration: unchanged and outside this implementation.
