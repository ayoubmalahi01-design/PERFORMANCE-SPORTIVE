> Historical report: the current public platform role is now `platform_owner` for `ayoubmalleh772@gmail.com`. See `PLATFORM_OWNER_RELEASE_NOTES_2026-11-25.md` for the current role and migration plan.

# PERFORMANCE SPORTIVE — New Clean Project Report

Date: 2026-11-22  
Project root: `C:\Users\Admin\Documents\PERFORMANCE-SPORTIVE-NEW`  
Source of truth (read-only): `C:\Users\Admin\Documents\PERFORMANCE-SPORTIVE-MASTER\application`  
Final archive: `PERFORMANCE-SPORTIVE-NEW-COMPLETE.zip`  
Authoritative archive hash: `PERFORMANCE-SPORTIVE-NEW-COMPLETE.zip.sha256`  
Builder report: `NEW_ZIP_VERIFICATION.json`  
Independent report: `INDEPENDENT_ZIP_VERIFICATION.json`

---

## 1. Objective and guarantees

This is an independent, clean and complete project. The source project was only
read from; no source file was modified, moved or deleted. The UI, pages, design,
navigation, roles, permissions, BARÈME logic, PDF/Excel/report generation,
PWA assets, Supabase Auth/RLS design, Edge Functions and the `TEST-DEMO` seed
were preserved byte-for-byte from the authoritative source where they are code.

The obsolete archive `PERFORMANCE-SPORTIVE-REAL-PRODUCTION.zip` was **not** used,
copied or trusted: it predates the RPC schema fix and still contains the invalid
`client.rpc('app.<name>')` form.

## 2. What was transferred

- 134 files copied from `application`: all of `src/` (46), `public/` (20),
  `tests/` (14), `scripts/` (3 before improvement), `supabase/` (41),
  plus 10 root files (package manifests, HTML entry, Vite config, ignore rules,
  environment example, agent rules, READMEs and the historical completion report).
- 11 read-only historical reference files copied from the MASTER folder into
  `reference/` so `scripts/verify-static.mjs` no longer depends on files outside
  this project.
- `node_modules/` regenerated locally with `npm.cmd ci --offline --no-audit --no-fund`
  from the copied `package-lock.json`. No network access was used.
- `dist/` regenerated with `npm.cmd run build`. It was not copied from the source.
- `supabase/MASTER_SETUP.sql` regenerated from the 11 numbered migrations with
  `node scripts/build-supabase-package.mjs`.
- A file-by-file SHA-256 comparison of the 134 copied files against the source
  returned **0 mismatches**.

## 3. Exclusion decisions

| Excluded item | Reason |
|---|---|
| `application/node_modules/` | Derived from `package-lock.json`; regenerated offline in the new project. |
| `application/dist/` | Old build output; replaced by a fresh `npm run build` so the RPC fix is present in the bundle. |
| `_PRE_PRODUCTION_BACKUP_20261122/` | Stale backup containing old RPC code, old `.env` and old reports. Left untouched in the source. |
| `.env` | Placeholder-only, but excluded by project policy; `.env.example` is kept. No key, secret or SMTP password is distributed. |
| `PERFORMANCE-SPORTIVE-REAL-PRODUCTION.zip` and its `.sha256` / `ZIP_VERIFICATION.json` | Describe the stale archive with the invalid RPC form. |
| `PERFORMANCE-SPORTIVE-SUPABASE-FINAL-PACKAGE.zip` | Stale intermediate Supabase archive; SQL is regenerated directly from migrations now. |
| `PERFORMANCE_SPORTIVE_PRODUCTION_FINAL_REPORT.md` | Predates the RPC fix and refers to the stale archive/hash. Superseded by this report. |
| `supabase/migrations/PERFORMANCE-SPORTIVE-MASTER-SETUP-APPLIED.sql` | Non-numbered, divergent second installer not produced by the generator. The 11 numbered migrations remain the single source of truth. Left untouched in the source. |
| `scripts/build-production-zip.mjs` | Replaced by `scripts/build-final-zip.mjs` with the new archive name, stricter exclusions and RPC/secret checks. |
| Other master-level historical reports and quarantine folders | Not required to run, build, test or deploy this application; remain in the source. |

## 4. Technical decisions

1. **RPC fix preserved.** All 19 app RPC call sites use
   `client.schema('app').rpc('<name>', args)`. No `app.<name>` string is passed
   as an RPC function name in executable code. `.from()` operations remain on
   the default `public` schema.
2. **Self-contained static verification.** `scripts/verify-static.mjs` originally
   read files from the parent of the source project. Those 11 historical files
   are now inside `reference/`, and the script paths were rewritten accordingly.
3. **SQL generation is SQL-only.** `scripts/build-supabase-package.mjs` no longer
   creates an intermediate ZIP; it only regenerates `supabase/MASTER_SETUP.sql`
   from `0001`–`0011`. The regenerated file hash is
   `1F8CD1B97F417A67C6C073EFF08AADC307A30708C9F4A040765B7569AF3C9A8A`,
   identical to the authoritative source.
4. **Historical report labelled.** The copied completion report remains for
   provenance but carries a header stating that its paths belong to the source
   project.
5. **New ZIP tooling.** `build-final-zip.mjs` builds and self-checks the archive;
   `verify-final-zip.mjs` independently rebuilds the expected manifest, compares
   every archived byte to the working tree, rescans for secrets and RPC errors,
   and validates the SHA-256 sidecar.

## 5. Verification results in this project

| Check | Result |
|---|---|
| `npm.cmd test` | 122 / 122 passed, 0 failed |
| `node scripts/verify-static.mjs` | 39 / 39 passed, 0 failed |
| `node supabase/tests/run-static-checks.mjs` | 190 / 190 passed, 0 failed |
| `npm.cmd run build` | exit 0 — `dist/assets/index-CYxrVBoE.js`, `index-DXgA03qL.css` |
| Copied-file hash comparison | 134 / 134 identical to source |
| Regenerated `MASTER_SETUP.sql` | hash identical to source |

## 6. TEST-DEMO and data preservation

No file is literally named `TEST-DEMO`. The demo dataset is code-generated:

- `src/lib/db.js` → `buildSeed()` creates the two institutions, seven demo
  accounts, training years, sections, eight students, attendance, results,
  notebook and audit records.
- Local browser keys are `ps_master_db_v1`, `ps_master_session` and `ps_lang`.
- `supabase/migrations/0011_storage_and_seeds.sql` seeds permissions and
  per-institution defaults.

All of those files were copied byte-for-byte. No database was touched and no
localStorage state was cleared or rewritten.

## 7. Not performed (remote boundary)

No SQL execution, migration application, RLS test with real accounts, Auth/SMTP
delivery test, Edge Function deployment, Exposed Schemas check in the hosted
project, Cloudflare/DNS change, or any other remote operation was performed.
The hosted Exposed Schemas setting remains **unverified**; `supabase/config.toml`
only declares it for the local CLI.
