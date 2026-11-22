# 004 — role / invitation / status / retention addendum (local preparation only)

> **STATUS: LOCAL PREPARATION ONLY — NOT EXECUTED.**
>
> `migrations/004_role_invitation_status_retention_addendum.sql` has **not** been
> run against Supabase, staging or production. No SQL, RPC, RLS policy or DDL
> from it was executed. No external service, database or remote account was
> contacted. A disposable-staging run, a diff report and **explicit owner
> approval** are required before any production action.

## Target reference and credentials

- Supabase target reference (preparation only): `dnauaplmyccplqxfjzur`
- Target URL (preparation only): `https://dnauaplmyccplqxfjzur.supabase.co`
- No key is embedded in the SQL or notes. No `service_role` key, client or
  bypass is created. `application/.env` and `.env.example` contain placeholders
  only, and `application/.env` is excluded from the final ZIP.

## Relationship to 001 / 002 / 003

- `001` and `002` remain historical domain-provenance files.
- `003` remains a historical, self-contained consolidated preparation artifact.
  It is **not** rewritten, replaced or deleted by 004.
- `004` is strictly additive, uses the `ps4_` prefix, and adds no bootstrap
  path. The gated `ps_bootstrap_institution` RPC from 003 remains **disabled by
  default** (`ps_bootstrap_control.bootstrap_enabled = false`); 004 does not
  enable or call it.

## What 004 adds (all additive, none executed)

| Area | Prepared objects |
| --- | --- |
| Roles | `ps4_role_normalization` (supervisor, director, admin, coach plus legacy `manager` → `director` metadata), `ps4_normalize_role()`, additive `profiles.legacy_role`, `profiles.normalized_role`, `profiles.membership_status` |
| Invitations | `ps4_invitations` with `token_hash` (SHA-256 hex only), `expires_at` TTL, `resend_count` / `max_resends`, `use_count` single-use guard, cancel fields, `ps4_hash_token()`, `ps4_issue_invitation()`, `ps4_resend_invitation()`, `ps4_cancel_invitation()`, `ps4_accept_invitation()` |
| Invitation matrix | `ps4_invitation_matrix` (16 explicit rows), `ps4_can_invite()`: supervisor → director/admin/coach; director → admin/coach; admin → coach; coach → nobody |
| Membership | `ps4_memberships` with `pending`/`active`/`rejected`, `ps4_is_active_member()` fail-closed helper, `ps4_review_membership()` restricted to an active platform supervisor with `ps_is_platform_supervisor()` |
| Results | `test_results.result_status` (`pending`/`performed`/`exempt`), `ps4_result_status_history` (append-only transitions), `ps4_eligible_results` view for averages/denominators; pending, exempt and `excluded` rows never counted as zero or as attempts |
| Retention | `ps4_year_deletion_archive`, `ps4_program_deletion_archive`, `ps4_request_year_deletion()`, `ps4_request_program_deletion()`; requests only, with `audit_log` rows and preserved linked-history counts — no hard DELETE policy |
| BMI | `ps4_bmi_policy` (adult only from age 18; minors never classified), additive `measurements.age_at_measurement`, `is_adult`, `bmi_classification` and a constraint forbidding a classification for a known minor |
| Hooper | `ps4_hooper_pain_labels` with the documented level 7 = `very severe`, `ps4_hooper_pain_label()`; other level labels are intentionally not invented |
| Fails closed | `ps4_fail_closed_membership()` DML triggers on dated institutional tables; pending/rejected/missing memberships cannot write institutional data |
| Privacy | The 003 `coach_notes` owner-only SELECT policy is untouched: no coach-notebook write policy is added. Coach's only institutional writes remain Hooper and attendance (003 policies) |

## Honest RLS scope of this addendum

PostgreSQL combines permissive RLS policies with OR. An additive file cannot
narrow an existing SELECT policy by merely adding another policy. 004 therefore:

1. gates all **new** tables with `to authenticated` policies that call
   `ps4_is_active_member()` and institution scope;
2. adds fail-closed **DML** triggers on existing dated tables;
3. provides a clearly marked, **NOT INSTALLED** policy-replacement template at
   the end of the SQL for a future reviewed migration.

No claim is made that 003 SELECT policies are now membership-gated. That change
requires a separate owner-approved migration and two-institution staging tests.

## Storage policy count correction (honesty note)

`003_consolidated_supabase_preparation.sql` creates **seven** `storage.objects`
policies, not eight:

1. `ps3 logos read scoped`
2. `ps3 logos insert scoped`
3. `ps3 logos update scoped`
4. `ps3 logos delete scoped`
5. `ps3 programs objects read scoped`
6. `ps3 programs objects insert scoped`
7. `ps3 programs objects update scoped`

There is deliberately **no `training-programs` DELETE policy**: program
retention is a soft archive in `public.training_programs`, now with an additive
004 deletion-request archive. `003_CONSOLIDATED_NOTES.md` has been corrected to
say seven. 004 adds no storage policy and changes no bucket visibility.

## Still unverified remotely

- SQL parse/execution, idempotency and catalog diffs on a disposable staging
  project; confirmation that no legacy permissive policy survives.
- Supabase Auth: real sign-up, invitation token redemption, single-use and TTL
  expiry, resend rotation and cancellation behaviour.
- Supervisor-only approval/rejection with real accounts, including a supervisor
  with no explicit institution grant (must see nothing) and a rejected member
  (must have no access).
- RLS isolation across two institutions, coach read-only behaviour, and the
  owner-only private notebook under real authenticated sessions.
- Result status transitions, history append-only behaviour and exclusion from
  averages/denominators with live data.
- Deletion-request archives, audit preservation and the no-hard-delete triggers
  under a privileged staging attempt.
- Edge headers/CORS/CSP, backup/recovery, email delivery (not implemented), and
  any Cloudflare deployment (not performed).

No remote verification has been performed by this preparation pass.
