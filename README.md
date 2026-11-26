# Database migrations (local preparation only)

These files are **reviewable preparation only**. The application does not run
them, and no Supabase, staging or production database has been touched. No SQL
from any file in this directory was executed by the preparation work.

## File status

| File | Status |
| --- | --- |
| `001_performance_sportive_additive.sql` | **Historical** domain provenance: sections, BARÈME, Hooper, measurements, conversations, programs, notes, rehab tables and the first audit trigger. Do not re-apply without fresh review. |
| `002_role_model_sur20_features.sql` | **Historical** domain provenance: canonical role model, training years, SUR20 levels, cancellations, supervisor grants and first bulk RPC. Superseded by 003. |
| `002_STAGING_NOTES.md` | Historical staging catalogue; update object names before any future use. |
| `003_consolidated_supabase_preparation.sql` | **Historical, self-contained consolidated preparation** (`ps3_` objects). Still **LOCAL PREPARATION ONLY — NOT EXECUTED**. See `003_CONSOLIDATED_NOTES.md`. |
| `003_CONSOLIDATED_NOTES.md` | 003 rationale, object inventory, read-only catalog queries and unresolved decisions. |
| `004_role_invitation_status_retention_addendum.sql` | **NEW additive follow-up** for the approved 2026-11-22 requirements. `ps4_` objects only; 003 is not edited or replaced. Still **LOCAL PREPARATION ONLY — NOT EXECUTED**. |
| `004_ROLE_INVITATION_STATUS_RETENTION_NOTES.md` | 004 object inventory, RLS honesty note, storage-policy correction and remote-verification list. |

## What 004 adds (additive, not executed)

- Four official roles (`supervisor`, `director`, `admin`, `coach`) with legacy
  `manager` → `director` normalisation metadata.
- Invitations with SHA-256 token hashes only, TTL, bounded resend, cancellation
  and single-use redemption; the plaintext token is returned once by the RPC
  and **no email delivery** exists.
- `pending` / `active` / `rejected` memberships with fail-closed helpers and
  **supervisor-only** approval/rejection.
- The four-role invitation matrix (supervisor → director/admin/coach,
  director → admin/coach, admin → coach, coach → nobody).
- Coach remains read-only on institutional data; only Hooper and attendance
  writes are retained, and the private notebook remains owner-only.
- Result status (`pending` / `performed` / `exempt`) plus immutable status
  history; pending and exempt rows are excluded from averages and denominators.
- Program and year deletion-request archives that preserve linked history and
  audit rows; no hard-delete policy.
- Adult-only BMI classification (minors keep the number without a category) and
  Hooper muscle-pain level 7 = `very severe`.

## Safety properties across the preparation files

- Additive with respect to historical SQL files: nothing is edited, replaced or
  deleted on disk.
- RLS enabled on every new table; new policies are `TO authenticated` only.
- No `service_role` key, client or bypass anywhere in the preparation files.
- The gated `ps_bootstrap_institution` RPC from 003 is **disabled by default**;
  004 neither enables nor duplicates it.
- 003 creates **seven** `storage.objects` policies, not eight: four for
  `institution-logos` (read/insert/update/delete) and three for
  `training-programs` (read/insert/update). There is deliberately **no programs
  DELETE policy** — program retention is a soft archive. The earlier "eight"
  wording in the 003 notes was incorrect and has been corrected.
- PostgreSQL policies combine with OR, so 004 does **not** claim to narrow 003
  SELECT policies. It adds active-member-gated policies on new tables, DML
  fail-closed triggers and a NOT INSTALLED replacement-policy template for a
  future reviewed migration.

## Still requires remote verification (not done)

SQL parse/execution and idempotency; catalog diffs; two-institution RLS
isolation; coach read-only and owner-only notebook behaviour; supervisor-only
membership review; invitation TTL/resend/cancel/single-use; result-status
history and denominator exclusion; deletion archives and audit preservation;
private storage access; Supabase Auth; edge headers/CORS/CSP; backup/recovery.
A disposable staging project and explicit owner approval are required first.

## Historical decision list from 001 (partially resolved locally)

The original 001 file deliberately left these undecided. The running app and
the approved 2026-11-22 requirements now give safe local answers for several of
them; the SQL files remain evidence of their original state:

1. BMI thresholds — adults only from age 18; minors unclassified.
2. Hooper level-7 muscle pain — `very severe`.
3. Training-program replacement/deletion — versioned archive plus 004
   deletion-request archive; no hard delete.
4. Incomplete-result rules — `pending` / `exempt` excluded from denominators.
5. Ambiguous BARÈME cells — preserved as `NULL`; no guessed endpoints.
6. Manager vs admin — legacy `manager` metadata normalised to `director`.
