# 003 — consolidated Supabase preparation (local preparation only)

> **STATUS: LOCAL PREPARATION ONLY — NOT EXECUTED.**
>
> `migrations/003_consolidated_supabase_preparation.sql` has **not** been run
> against Supabase, staging or production. The preparation agent executed **no
> SQL**, connected to no database, contacted no external service, and modified
> no existing file. This document and the SQL file are new files only.
>
> A disposable-staging run, a diff report, and **explicit owner approval** are
> required before any production action. Nothing in this document authorises a
> production deployment.
>
> **Historical status (2026-11-22 update):** 003 remains a historical,
> self-contained preparation artifact and is not rewritten by later work.
> `004_role_invitation_status_retention_addendum.sql` and its notes are an
> **additive** follow-up for the approved four-role, invitation, status and
> retention requirements. 004 uses `ps4_` objects, leaves 003 untouched and
> does not enable the gated bootstrap RPC. See
> `004_ROLE_INVITATION_STATUS_RETENTION_NOTES.md`.

---

## 1. Purpose

`003` is a single, internally consistent consolidation of the local model
(`supabase/schema.sql`, `migrations/001_...`, `migrations/002_...`) with the
audit findings remediated. It is **additive with respect to historical SQL
files**: no existing file is edited, replaced or deleted. Where a runtime
object created by 001/002 is insecure or stacked, 003 replaces it **by name**
using `DROP ... IF EXISTS` before `CREATE`, never by rewriting the old file.

All 003 policy names use the `ps3_` prefix. All 003 trusted helpers and RPCs
use the `ps_` prefix and carry `SET search_path = public, pg_temp` plus explicit
`REVOKE ... FROM public, anon` / `GRANT ... TO authenticated`.

---

## 2. Inventory of existing files

| File | Status | Notes |
| --- | --- | --- |
| `supabase/schema.sql` | **Historical baseline — still relevant** | Original nine-table vocabulary (`profiles`, `students`, `attendance`, `tests`, `test_results`, `sessions`, `coach_notes`, `audit_log`, `institutions`). Its RLS and `ON DELETE CASCADE` choices are superseded by 003; its column vocabulary is retained. |
| `migrations/001_performance_sportive_additive.sql` | **Historical — superseded** | Source of `sections`, `barme_versions`, `barme_rows`, `hooper_entries`, `measurements`, conversation tables, `training_programs`, `student_notes`, `rehab_handled`, the exact BARÈME binding columns, and the first audit trigger. Its manager/admin `FOR ALL` policies and coach writes are **superseded** by 003. Keep the file for provenance; do not re-apply it after 003 without review. |
| `migrations/002_role_model_sur20_features.sql` | **Historical — superseded by 003** | Source of the canonical role model, `training_years`, `sur20_barme_levels`, `test_cancellations`, `supervisor_institution_access`, and the first bulk RPC. Its attendance/Hooper UPDATE policies omitted `recorded_by = auth.uid()`, it kept two stacked audit triggers alongside 001's, and its `ps_` policies are replaced by `ps3_`. Keep for domain-rule provenance only. |
| `migrations/002_STAGING_NOTES.md` | **Still relevant — test catalogue** | Excellent checklist, but update object names to 003's `ps3_` policies and `ps_bulk_upsert_results` before using it. Its expectations about two-institution isolation, SUR20 endpoints, cancellation preservation and coach isolation remain valid. |
| `migrations/README.md` | **Historical — still relevant context** | Describes 001 only. Its "deliberately not decided" list overlaps the unresolved decisions in §6. Do not treat it as a description of 003. |
| `sql-reviews/V5_REVIEW_REPORT.md` | **Historical review — not applied** | Reviews a different file (`20261109_...v5.sql`) with a different vocabulary (`scale_versions`, `body_measurements`, `observations`, `coach_notebook`, `chat_messages`). Useful only for rehab/attendance rule context. |
| `sql-reviews/V6_REVIEW_REPORT.md` | **Historical review — not applied** | Same caveat. Its public-read storage policy and service-role bypass are explicitly **not** adopted by 003. |
| `test-scenarios/V6_READ_ONLY_SCHEMA_DIAGNOSTICS.sql` | **Still relevant as a read-only template** | References V6 table names that do not exist in the 001/002/003 vocabulary; adapt it (see §5). |
| `test-scenarios/V6_TEST_SCENARIOS_REPORT.md` | Historical | Read-only reference for the V6 line; not applied. |
| `database/SUPABASE_MIGRATION.sql` | **Referenced as "not applied" — absent from this directory** | 002_STAGING_NOTES.md warns against it. It was not found on disk and was not created. Do not introduce it. |

---

## 3. What 003 corrects

1. **Coach writes narrowed.** Coach may write **only** `hooper_entries` and
   `attendance`. All coach INSERT/UPDATE/DELETE policies on `coach_notes`,
   `measurements`, `sessions`, `student_notes`, results, BARÈME, programs,
   conversations, audit, years and cancellations are removed. `coach_notes`
   has a **SELECT-only owner policy** in 003; no write policy exists.
2. **Coach UPDATE fix.** `ps3 attendance update own` and `ps3 hooper update own`
   require `recorded_by = auth.uid()` in **both** `USING` and `WITH CHECK`.
   The `ps_validate_owned_student_write()` trigger additionally makes
   `recorded_by` and `student_id` immutable on UPDATE.
3. **One audit trigger.** `audit_log_no_update` (001),
   `ps_audit_no_update_delete` + `ps_audit_no_truncate` (002) and any previous
   `ps3_audit_append_only_trg` are dropped; exactly one statement-level
   trigger `ps3_audit_append_only_trg` remains and blocks UPDATE, DELETE and
   TRUNCATE.
4. **No destructive FKs.** A guarded `DO` block converts every legacy
   `ON DELETE CASCADE` in `public` to `ON DELETE RESTRICT` (audit, results,
   BARÈME, cancellations, student/institution links included). No DELETE
   policy exists on history tables; `ps_history_no_delete()` adds row-level
   delete guards; years and programs use status/`archived` soft archiving.
5. **No implicit supervisor access.** Institution roles require
   `institution_id = ps_institution_id()`; supervisors receive only two narrow
   SELECT policies (`ps3 institutions read supervisor granted`,
   `ps3 years read supervisor granted`) gated on rows in
   `supervisor_institution_access`. Full audit payloads are not exposed to
   supervisors; they use `ps_supervisor_audit_view(uuid)`, which returns only
   `created_at`, `action`, `entity_type`, `entity_id`.
6. **Server-side scope validation.** `ps_validate_institution_year_scope()`
   is attached to nine dated tables; `ps_validate_owned_student_write()` to
   attendance and Hooper; `ps_validate_cancellation_scope()` to cancellations;
   the bulk RPC validates institution, year, section, test, cancellation,
   student eligibility and BARÈME before writing.
7. **BARÈME integrity.** `ps_results_binding_immutable()` prevents changes to
   result identity and version. Scoring uses only administrator-defined
   `sur20_barme_levels` endpoints (0..20); no value is recomputed or
   extrapolated. Blank inputs are failures, never zeroes.
8. **Gated bootstrap.** No public INSERT policy on `institutions` or
   `profiles`. `ps_bootstrap_institution(...)` is disabled by default via
   `public.ps_bootstrap_control.bootstrap_enabled = false` and refuses to act
   unless the caller is the new director and has no profile.
9. **Private storage.** Buckets `institution-logos` and `training-programs`
   are `public = false`; all **seven** `storage.objects` policies in the SQL are
   `TO authenticated` and institution-scoped by the first path segment:
   four logo policies (read/insert/update/delete) and three training-program
   policies (read/insert/update). There is deliberately **no programs DELETE
   policy**: program retention is a soft archive. Older notes that said "eight"
   were wrong; the SQL has seven. No live policy count has been verified.
10. **Explicit policy replacement.** Every `CREATE POLICY` is preceded by
    `DROP POLICY IF EXISTS` for the new name **and** for all known legacy names
    from the base schema, 001 and 002.

---

## 4. Exact object names created or replaced by 003

### Tables
`public.institutions`, `public.profiles`, `public.supervisor_institution_access`,
`public.ps_bootstrap_control`, `public.sections`, `public.training_years`,
`public.students`, `public.tests`, `public.barme_versions`, `public.barme_rows`,
`public.sur20_barme_levels`, `public.test_results`, `public.attendance`,
`public.sessions`, `public.hooper_entries`, `public.measurements`,
`public.conversations`, `public.conversation_participants`,
`public.conversation_messages`, `public.conversation_message_reads`,
`public.training_programs`, `public.student_notes`, `public.rehab_handled`,
`public.rehab_notifications`, `public.rehab_history`,
`public.test_cancellations`, `public.coach_notes`, `public.audit_log`.

### Trusted helpers (all `security definer`, `search_path = public, pg_temp`)
`ps_current_role()`, `ps_institution_id()`, `ps_is_platform_supervisor()`,
`ps_is_institution_role()`, `ps_is_coach()`, `ps_is_data_admin_role()`,
`ps_can_manage_institutions()`, `ps_can_write_years()`, `ps_can_cancel_tests()`,
`ps_can_bulk_write()`, `ps_has_explicit_institution_access(uuid)`,
`ps_can_access_institution(uuid)`, `ps_is_conversation_participant(uuid)`,
`ps_can_manage_conversation(uuid)`, `ps_is_message_participant(uuid)`,
`ps_try_numeric(text)`, `ps_path_institution_id(text)`.

### Validation / audit functions
`ps_training_year_lifecycle()`, `ps_validate_institution_year_scope()`,
`ps_validate_owned_student_write()`, `ps_validate_sur20_level()`,
`ps_sur20_activation_guard()`, `ps_results_binding_immutable()`,
`ps_validate_cancellation_scope()`, `ps_audit_cancellation()`,
`ps_validate_supervisor_grant()`, `ps_archive_rehab_notification()`,
`ps_program_archive_metadata()`, `ps_history_no_delete()`,
`ps_audit_append_only()`.

### RPCs
`public.ps_bootstrap_institution(text, text, uuid, text)` — gated first
institution + director.
`public.ps_bulk_upsert_results(uuid, uuid, uuid, text, date, jsonb)` — returns
`batchId`, `attempted`, `saved`, `failed`, `successes[]`, `failures[]`.
`public.ps_supervisor_audit_view(uuid)` — redacted audit columns only.
The 002-era `public.bulk_upsert_results(uuid, uuid, uuid, text, date, jsonb)` is
**not dropped** (no historical object is destroyed) but all EXECUTE grants are
revoked from `PUBLIC`, `anon` and `authenticated` by a guarded `DO` block.

### Triggers
`ps_ty_lifecycle_trg`; `ps_ty_scope_students`, `ps_ty_scope_test_results`,
`ps_ty_scope_attendance`, `ps_ty_scope_sessions`, `ps_ty_scope_hooper`,
`ps_ty_scope_measurements`, `ps_ty_scope_student_notes`,
`ps_ty_scope_rehab_handled`, `ps_ty_scope_training_programs`;
`ps_owned_write_hooper`, `ps_owned_write_attendance`;
`ps_sur20_level_validate_trg`, `ps_sur20_activation_guard_trg`,
`ps_results_binding_immutable_trg`, `ps_cancellation_scope_trg`,
`ps_cancellation_audit_trg`, `ps_supervisor_grant_scope`,
`ps_rehab_archive_trg`, `ps_program_archive_trg`;
`ps_no_delete_test_results`, `ps_no_delete_barme_versions`,
`ps_no_delete_barme_rows`, `ps_no_delete_sur20_levels`,
`ps_no_delete_cancellations`, `ps_no_delete_training_years`,
`ps_no_delete_rehab_history`, `ps_no_delete_training_programs`,
`ps_no_delete_attendance`, `ps_no_delete_hooper`;
and the single audit guard `ps3_audit_append_only_trg`.

### Policies
`ps3_` prefixed on every table listed in §4 (no policy on
`public.ps_bootstrap_control`). Storage policies:
`ps3 logos read scoped`, `ps3 logos insert scoped`, `ps3 logos update scoped`,
`ps3 logos delete scoped`, `ps3 programs objects read scoped`,
`ps3 programs objects insert scoped`, `ps3 programs objects update scoped`.

### Storage buckets
`institution-logos` (private), `training-programs` (private).
Required object path: `<institution_uuid>/<filename>`.

---

## 5. How staging should validate later (future owner action — not executed now)

Run these as **read-only** catalog queries on a disposable staging project
after 003 is applied by the owner. They are documentation only; the preparation
agent did not run them.

```sql
-- A. No legacy / permissive policy survived.
select tablename, policyname, roles, cmd
from pg_policies
where schemaname = 'public'
  and (policyname not like 'ps3\_%' escape '\'
       or roles::text like '%anon%'
       or roles::text like '%public%')
order by tablename, policyname;

-- B. Exactly one audit trigger, and it covers UPDATE/DELETE/TRUNCATE.
select tgname, tgrelid::regclass, pg_get_triggerdef(oid)
from pg_trigger
where tgrelid = 'public.audit_log'::regclass and not tgisinternal;

-- C. No ON DELETE CASCADE remains in public.
select conrelid::regclass as tbl, conname, pg_get_constraintdef(oid)
from pg_constraint
where contype = 'f' and confdeltype = 'c'
  and connamespace = 'public'::regnamespace;

-- D. Every table has RLS enabled.
select c.relname, c.relrowsecurity
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind in ('r','p') and not c.relrowsecurity;

-- E. All trusted functions have a pinned search_path.
select p.oid::regprocedure, p.prosecdef, p.proconfig
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and (p.proname like 'ps\_%' escape '\' or p.proname = 'ps_bulk_upsert_results')
  and (not p.prosecdef or coalesce(p.proconfig, '{}'::text[])
       <> array['search_path=public, pg_temp']::text[])
order by 1;

-- F. Storage is private and has no anon policy.
select id, name, public from storage.buckets
where id in ('institution-logos','training-programs');
select policyname, roles, cmd from pg_policies
where schemaname = 'storage' and tablename = 'objects'
  and (roles::text like '%anon%' or roles::text like '%public%');

-- G. No duplicate stacked trigger names on any table.
select tgrelid::regclass as tbl, tgname, count(*)
from pg_trigger where not tgisinternal
group by 1, 2 having count(*) > 1;
```

Behavioural checks for two disposable institutions A and B (each with a
director, admin, manager, coach, and one platform supervisor):

- A coach sees only A rows; every A-row write outside Hooper and attendance
  fails; cross-institution B writes fail even if `institution_id` is forged.
- Attendance/Hooper: coach updates own rows; an UPDATE of a row whose
  `recorded_by` belongs to another user fails; `recorded_by` cannot be changed;
  DELETE fails.
- `coach_notes`: owner can SELECT but every INSERT/UPDATE/DELETE fails.
- Supervisor with no grant sees no institutional rows; after a director grant,
  only the narrow institutions/training-years reads return A rows; B stays
  invisible; `ps_supervisor_audit_view(A)` returns only the four redacted
  columns; direct SELECT on `audit_log` returns no private payloads.
- `ps_bulk_upsert_results`: valid batch writes rows and appends **one audit row
  per successful row** with a shared `batchId`; invalid rows appear in
  `failures` only; blank raw values are never stored as zero; re-running the
  same batch does not change `barme_version`, `excluded`, `recorded_by`,
  `student_id`, `test_key`, `result_date` or `training_year_id`, but preserves
  raw Navette metrics in `navette`/`shuttles`.
- Director-only: years lifecycle, cancellation, institution update, supervisor
  grant/revoke. `admin`/`manager` cannot cancel tests or write years.
- Cancellation after a result exists leaves the result row byte-for-byte
  identical, including its BARÈME binding.
- SUR20: 21 marks × 4 tests × 2 genders = 84 endpoints per version; activation
  with any blank endpoint fails; units/directions are derived by trigger.
- `UPDATE`, `DELETE`, `TRUNCATE` on `audit_log` all fail.
- Bootstrap: with the flag false, `ps_bootstrap_institution` raises; after the
  owner toggles it true, it creates exactly one institution + director profile
  + one audit row, and a second call fails; flag must be returned to false.
- Idempotency: apply 003 twice; catalog counts for policies, triggers,
  constraints, functions and indexes must be unchanged and no data row lost.

---

## 6. Unresolved owner decisions (deliberately NOT encoded)

1. **Manager mapping.** `manager` remains a legacy role retained for ordinary
   data writes and bulk entry. It is **not** granted `ps_can_manage_institutions`,
   `ps_can_write_years`, `ps_can_cancel_tests`, supervisor grant/revoke, or any
   DELETE power. Whether manager == admin, or a distinct reduced role, is an
   owner decision. If the owner confirms equivalence, add `'manager'` to the
   relevant helpers and profile-update policy only after a fresh review.
2. **BMI thresholds / weight-appropriateness categories.** None invented.
   `measurements` stores kg, cm and a generated `bmi` only.
3. **Hooper level-7 muscle-pain wording.** Not invented. The 1..7 inputs and
   generated total/classification are stored; wording remains a UI/owner text
   decision.
4. **Incomplete result rules.** Results stay nullable; averages are not stored
   or recomputed by the DB. Blank bulk cells are reported as `blank_raw`
   failures, never coerced to zero. Whether a partial attempt should count as
   a result remains open.
5. **Ambiguous BARÈME cells.** Preserved as NULL with warnings on the version;
   no endpoint value is guessed. Interpretation of legacy `barme_rows` remains
   an owner decision; 003 does not reinterpret them as SUR20 levels.
6. **Training-program retention final policy.** 003 adds `version`,
   `previous_version_id`, `archived`, `archived_at`, `archived_by` and no DELETE
   policy (including on storage objects). Whether old files may ever be
   physically removed is undecided.
7. **Training-year deletion.** No DELETE policy and a no-delete trigger. Years
   are `draft`/`active`/`closed`/`archived`; archived years cannot be reopened.
   Whether any year may ever be deleted is undecided.
8. **Absence-reason rule.** Status is `present`/`absent`/`late` and
   `absence_reason` is `ordinary`/`permission`/`exempt`/`duty` (or NULL). The
   V6 vocabulary (`permission`/`exempt`/`official_duty` as *status* values) is
   not adopted. Which reasons count as qualifying absences for rehab triggering
   is still an owner decision; 003 preserves the data but does not auto-create
   rehab notifications.
9. **Bootstrap enablement policy.** The gated RPC is disabled by default. The
   owner must decide whether to use the documented manual bootstrap, enable the
   RPC once in staging, or leave it permanently disabled.
10. **Supervisor visibility beyond the two narrow reads.** No private
    institutional payloads, coach notes or conversations are exposed. Any
    expansion is an owner decision.

---

## 7. Bootstrap procedure (owner, future staging only)

**Manual option (recommended).** With a privileged SQL session in staging,
insert the institution, then the director profile referencing an existing
`auth.users` id, then an audit row with `action = 'bootstrap_institution'`.
No INSERT policy is added by 003.

**Gated RPC option.** In staging only:

1. `update public.ps_bootstrap_control set bootstrap_enabled = true, updated_at = now() where singleton;`
2. As the intended director's authenticated session, call
   `select public.ps_bootstrap_institution('Institution name', 'CODE', '<director-auth-uuid>', 'Director Name');`
3. Verify the returned `institutionId`, the single profile row with `role =
   'director'`, and the single `bootstrap_institution` audit row.
4. `update public.ps_bootstrap_control set bootstrap_enabled = false, updated_at = now() where singleton;`

Never perform this on production without explicit owner approval and a backup.

---

## 8. Limitations

- No SQL was executed and no live database, Supabase project or external
  service was contacted. There is **no live verification** of syntax, policy
  behaviour or idempotency.
- The SQL is written for PostgreSQL/Supabase and assumes the `auth` and
  `storage` schemas exist. Storage statements are guarded by `to_regclass`
  checks, but a non-Supabase PostgreSQL instance will lack `auth.uid()` and
  cannot run the policy/helper sections.
- Constraint names in the cascade-to-RESTRICT conversion are discovered from
  `pg_constraint`, so no assumed legacy FK names are required.
- 003 is a preparation artifact, not a deployment plan. Apply order, backups,
  two-institution tests and owner sign-off remain the owner's responsibility.

---

## 9. Remote verification still outstanding (none performed)

Everything below still requires an owner-authorised disposable Supabase project;
the preparation pass executed no SQL and contacted no remote service:

- SQL parse/execution of 003 (and, separately, 004), idempotency on a second
  run, and a recorded catalog diff of policies, triggers, constraints and views.
- Live RLS behaviour for two institutions, coach read-only narrowness,
  owner-only `coach_notes`, supervisor explicit grants and redacted audit.
- Private storage access with real authenticated users; the SQL defines seven
  storage policies and no `training-programs` DELETE policy — the live count
  has not been observed.
- Supabase Auth, invite lifecycle, result-status behaviour, deletion archives,
  edge headers/CORS/CSP, backup/recovery and any deployment.
