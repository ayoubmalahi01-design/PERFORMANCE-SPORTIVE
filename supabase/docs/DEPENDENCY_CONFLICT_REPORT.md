# Dependency and conflict report

Status: static review only; no SQL executed, no remote project contacted.

## 1. Source of truth

The only authoritative schema source in this package is
`supabase/migrations/0001_…0011_…sql`. `MASTER_SETUP.sql` is generated from them
in numeric order by `application/scripts/build-supabase-package.mjs`. The
generator checks for exactly 11 files and fails on a missing or renamed file.

The older root-level `database/migrations/001…004` files, staging notes,
quarantine SQL and prior reports are **historical evidence only**. They are not
copied into this package, not merged, and not executed. Therefore there are no
duplicate table/function/policy definitions between the standalone file and the
numbered migrations: the former is literally the latter concatenated once.

## 2. Dependency chain

`0001` schemas/enums → `0002` identity → `0003` configuration → `0004` results
and health → `0005` communication/files → `0006` audit/retention → `0007`
authorization helpers → `0008` triggers → `0009` RLS → `0010` RPC/privileges →
`0011` Storage/seeds. Every file states its prerequisite in its header. Later
files reference earlier objects only; there are no forward references.

## 3. Conflicts checked locally

- No duplicate table, type, function, trigger or policy name definitions were
  found by `tests/run-static-checks.mjs`.
- Re-runnable objects use `IF NOT EXISTS`, `CREATE OR REPLACE`, `DROP POLICY IF
  EXISTS`, `DROP TRIGGER IF EXISTS` or `ON CONFLICT`.
- No `DROP TABLE`, `TRUNCATE`, or application `DELETE FROM` statement exists.
- The obsolete project reference from the historical analysis is absent; the
  approved reference `dnauaplmyccplqxfjzur` is used in documentation and
  environment examples.
- No service-role key, real anon key or secret is present.

## 4. Application-side dependencies

- Runtime UI: browser `localStorage` via `src/lib/db.js` (unchanged).
- Prepared only: `src/lib/supabase/` integration services and
  `src/lib/supabaseClient.js`; neither is wired to application state.
- Existing `jszip` dependency is used for both XLSX export and the new XLSX
  reader; no new runtime dependency was added.
- Edge Functions are prepared but not deployed; Auth/SMTP dashboard settings
  remain a separate owner action.

## 5. Residual risks

Live catalog conflicts against an existing non-empty target cannot be ruled out
without executing in an authorised disposable environment. No claim of live SQL
compatibility, RLS behavior or migration idempotency is made.
