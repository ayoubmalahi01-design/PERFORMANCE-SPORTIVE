# 002 — staging notes (local preparation only)

**STATUS: LOCAL PREPARATION ONLY — NOT EXECUTED. NO PRODUCTION ACTION IS AUTHORIZED.**

- `migrations/002_role_model_sur20_features.sql` has **not** been executed against Supabase, staging or production.
- No SQL in this migration has been run by the preparation agent; no external system was contacted.
- These notes are a checklist for a future staging review. Production use requires a passing staging run, explicit owner approval, and a backup. Never point any command in this document at a production project.
- Apply `001_performance_sportive_additive.sql` first. 002 extends that additive model; it does not replace it.

## 1. Preflight read-only catalog checks

Run only `SELECT`/catalog queries first (for example, adapt `database/test-scenarios/V6_READ_ONLY_SCHEMA_DIAGNOSTICS.sql` to the 001/002 object names). Confirm:

1. `001_performance_sportive_additive.sql` artifacts exist: `public.sections`, `public.barme_versions`, `public.barme_rows`, `public.hooper_entries`, `public.measurements`, `public.conversations*`, `public.training_programs`, `public.student_notes`, `public.rehab_handled`, `public.audit_log` append-only trigger, and the `test_results` columns `test_key`, `result_date`, `barme_id`, `barme_version`, `barme_gender`, `raw_value_num`, `excluded`.
2. `public.profiles.role` values are within the canonical set and note any legacy `supervisor` row with a non-NULL `institution_id` (the new CHECK is `NOT VALID` deliberately; remediation is a separate owner decision).
3. No duplicate `test_results (student_id, test_key, result_date)` rows exist before the upsert path is used.
4. Record existing RLS policies on all tables touched by 002 (`pg_policies`) so the replacement can be diffed; never disable RLS to "fix" a failing test.
5. Confirm no `service_role` key or credential is present in client configuration; 002 introduces no service-role grant.
6. Confirm `auth.uid()` is non-NULL for the test sessions and that `authenticated` (not `anon`) is the acting role.
7. Check that `public.tests` has `test_key`, `enabled`; `public.students` has `gender`, `section_id`, `status`; `public.attendance` accepts `'late'`; `public.audit_log` has the columns used by the audit inserts.
8. Do **not** apply `database/SUPABASE_MIGRATION.sql` in this staging exercise; it is a conflicting design document.

## 2. Two-institution role tests

Create disposable institutions A and B with distinct users for each canonical role. For every table in the `ps_*` policy set, verify:

- A `director`, `admin`, `manager` and `coach` of A can read only A rows; B rows are invisible.
- Cross-institution writes fail on `USING`/`WITH CHECK` and on the SECURITY DEFINER guard triggers (student, section, training year, BARÈME version, cancellation).
- A `director` of A can create/activate/close/archive a training year for A; an `admin`, `manager` or `coach` cannot.
- An `admin` of A can perform bulk entry and ordinary data writes; attempts to write `training_years` or `test_cancellations` fail.
- A `coach` of A reads A data but every non-Hooper/non-attendance write fails.
- A platform `supervisor` (NULL `institution_id`) sees no institutional rows until an explicit grant is inserted by A's director/admin/manager; after a grant to A, only the narrow `institutions` metadata and `training_years` SELECT policies return A rows, and B remains invisible.

## 3. Idempotency (run twice)

1. Apply 002 to a clean staging schema, record `pg_policies`, `pg_trigger`, `pg_constraint` and object counts.
2. Re-run the identical file. Expect zero errors, no duplicate policy names, no duplicate constraints/triggers, and identical catalog counts.
3. Confirm no data row was deleted or rewritten by the re-run (especially `audit_log`, `test_results`, `training_years`, `test_cancellations`).
4. Confirm the append-only triggers were recreated under the same `ps_*` names without stacking duplicates.

## 4. Coach isolation attempts (expected: all writes denied)

- INSERT/UPDATE/DELETE on `test_results`, `barme_versions`, `barme_rows`, `sur20_barme_levels`, `measurements`, `student_notes`, `sessions`, `training_programs`, `conversations`, `conversation_participants`, `conversation_messages`, `conversation_message_reads`, `audit_log`, `training_years`, `test_cancellations`.
- Allowed: INSERT/UPDATE on `hooper_entries` and `attendance` **only** for students of the coach's own institution; the guard trigger must reject a student from institution B even if the coach supplies B's `institution_id`.
- Attempt to rewrite `recorded_by` on an existing attendance/Hooper row: must fail (original recorder preserved).
- Attempt to read `coach_notes` belonging to another user: the base owner-only policy must still deny it.

## 5. Supervisor isolation attempts (expected: all denied)

- With no explicit grant: SELECT on `test_results`, `students`, `profiles` (other than own row), `attendance`, `hooper_entries`, `measurements`, `conversations*`, `student_notes`, `audit_log`, `training_years` → zero rows.
- With an explicit grant to A: confirm only `institutions` metadata and `training_years` for A are visible; private institutional records, private coach notes and conversations remain invisible.
- Attempt to self-grant `supervisor_institution_access` rows → denied (no supervisor write policy).
- Attempt platform-wide `FOR ALL` access by guessing a policy name → no such policy exists.
- Attempt to insert a new supervisor profile with a non-NULL `institution_id` → rejected by the new `NOT VALID` CHECK for new rows.

## 6. SUR20 validation

- Build a version with 21 rows (marks 0..20) for each of `hold`, `forearm`, `abs`, `navette` for each gender: 84 endpoint rows per version.
- Blank any endpoint → activation must fail; `validation_state` must not become `'valid'`.
- Verify derived units/directions: `hold` male `reps60`/`higher`; `hold` female `seconds`/`lower`; `forearm` and `abs` `reps60`/`higher`; `navette` `paliers`/`higher`. Client-supplied unit/direction values are overwritten by the trigger.
- Verify a zero time endpoint for female `hold` and non-integer repetition/Palier endpoints are rejected.
- Activate versions for both genders; confirm the partial unique index prevents two active non-archived versions per institution/gender.
- Score checks with administrator-defined endpoints only: below the first endpoint yields the defined 0 mark, above the last yields the defined 20 mark, no extrapolated number; `navette` is scored independently; strength average divides by the number of completed active strength tests (1, 2 or 3), never by three when fewer valid results exist; cancelled tests are excluded; general average = (strength average + Navette mark)/2.
- Confirm blank raw cells in bulk input are skipped and never stored as zero.

## 7. Cancellation history preservation

- Insert a result for a test in an active year, then cancel that test as director; the result row must still exist unchanged with its exact BARÈME version binding.
- Confirm a second cancellation of the same `(institution, training_year, test_key)` fails on the unique constraint.
- Confirm admin/manager/coach/supervisor INSERT into `test_cancellations` fails.
- Confirm bulk entry for a cancelled test fails before any row is written.
- Attempt UPDATE/DELETE on an existing cancellation → no policy permits it.

## 8. Bulk atomicity (`public.bulk_upsert_results`)

- Valid batch of mixed male/female rows → `successes` and `failures` arrays align with input indices; one `audit_log` row per successful row.
- Batch with an ineligible student, invalid number, missing gender or missing active BARÈME → those rows appear in `failures` and are not written; valid rows in the same call are written (per-row validation failures are reported, not partially applied).
- Force an unexpected write error (for example a duplicate legacy key or a revoked trigger) → the entire call must fail and **no** result or audit row from that call may remain.
- Batch size 0 and > 500 must be rejected before any write.
- Cross-institution `p_institution_id`, `p_section_id`, archived training year, cancelled test, disabled/missing test → call rejected before writes.
- Re-run the same batch → upsert updates the existing `(student, test_key, result_date)` row and keeps identity/BARÈME binding immutable; audit records each update.
- Verify only `director`, `admin` and legacy `manager` can EXECUTE the RPC; `anon`/`PUBLIC`/`coach`/`supervisor` cannot.

## 9. Audit append-only

- `UPDATE`, `DELETE` and `TRUNCATE` on `public.audit_log` must all fail (001's trigger plus 002's `ps_audit_no_update_delete` / `ps_audit_no_truncate`).
- Confirm bulk entry and cancellation append audit rows with actor, institution, entity id, reason and timestamp.
- Confirm coaches cannot append audit rows directly.

## 10. Known contradictions this migration deliberately avoids

**Within 001:**

- 001 grants `FOR ALL` to manager/admin on several tables and lets any member write `measurements`, append `student_notes` and create conversations. That contradicts the confirmed coach read-only-except-two model; 002 replaces those policies by name.
- 001's results policy includes DELETE, which contradicts "cancellation preserves history"; 002 has no DELETE policy for results.
- 001's `profiles.institution_id NOT NULL` and role list exclude `director` and a NULL-institution platform supervisor; 002 extends them additively.
- 001's `barme_rows` (forearm/navette/hold/abs/assigned) is a legacy imported table, not a SUR20 21-mark table; 002 adds `sur20_barme_levels` and version metadata instead of reinterpreting legacy rows or inventing scores.
- 001's `current_institution_id()` / `has_role()` helpers are left untouched; 002 adds canonical `ps_*` helpers with `SET search_path = public, pg_temp` and explicit REVOKE/GRANT rather than silently redefining them.

**Within the V5/V6 review line:**

- V6's `my_institution`, `role_rank`, `is_staff`, `is_admin_level` assume an ordered role hierarchy and a different table vocabulary (`scale_versions`, `test_definitions`, `body_measurements`, `observations`, `coach_notebook`, `chat_messages`, `session_id`). 001/002 use `barme_versions`, `sur20_barme_levels`, `measurements`, `student_notes`, `conversations`, `result_date`. 002 does not merge the two vocabularies.
- V6 allows service-role bypass (`auth.uid() IS NULL`) in guard triggers; 002 introduces no service-role path.
- V6 permits attendance status `'permission'/'exempt'/'official_duty'` while 001 constrains status to `('present','absent','late')`; 002 keeps 001's status model and treats absence reason separately.
- V6 insists on never dropping policies ("additive only"), which would leave 001's overly broad policies active via OR. 002 uses narrow `DROP POLICY IF EXISTS` + `CREATE POLICY` for the affected names only.
- V6's storage bucket policies rely on app-enforced path prefixes; they are out of scope here and are not applied.
- V6's NOTICE-only audit verification proves nothing; 002 adds explicit triggers and requires empirical staging tests.

**In `database/SUPABASE_MIGRATION.sql` (not applied):**

- Its `barmes`, `barme_thresholds`, `coach_identities`, `institution_test_program`, `institution_facilities`, `test_facility_requirements`, `rehab_notifications` and `rehab_history` tables duplicate or conflict with the 001/SUR20 model.
- Its bare `role = 'admin'` policies are not schema-qualified and encode only admin/coach roles; its DELETE policies on history tables contradict append-only history.
- Its "existing 9 tables preserved completely, no alterations" rule contradicts the required exact BARÈME version binding on `test_results` and the new director/admin/supervisor role model.
- Its `coach_identities` mapping conflicts with the base `coach_notes` owner-only privacy rule.

## 11. Final gate

After every checklist item passes on disposable staging, produce a diff report, obtain **explicit owner approval**, and only then plan a separate production rollout. Until that happens: **no production action is authorized.**
