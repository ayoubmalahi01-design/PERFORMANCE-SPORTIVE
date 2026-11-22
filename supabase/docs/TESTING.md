# Testing record

All commands below were run locally from `application/` on 2026-11-22.
No command contacted Supabase or any other remote service.

## 1. Application tests

```bash
npm.cmd test
```

Final result: `tests 112`, `pass 112`, `fail 0`, `skipped 0`.
This includes 105 pre-existing/regression tests plus 7 new completion-feature
tests in `tests/completion-features.test.js`: real XLSX reading, student import
preview/duplicates/audited insert, opt-in quarter BARÈME precision, analysis
unit/protocol/missing handling, annual comparison counts and mixed-unit rules,
authorized exports, and explicit overwrite confirmation with old/new audit.

## 2. Application static checks

```bash
node scripts/verify-static.mjs
```

Final result: `checks 39`, `passed 39`, `failed 0`, `skipped 0`.
Covers i18n completeness, PWA manifest/service worker/icons, source guards for
fail-closed Supabase behavior, permission/route guards, SQL preparation status,
credential placeholders, storage policy documentation, Cloudflare config state
and local-only documentation.

## 3. Build, service worker and dependency audit

```bash
npm.cmd run build
node --check public/sw.js
npm.cmd audit --omit=dev
```

- Build: succeeded, 2163 modules transformed, `dist/index.html` 0.75 kB,
  CSS 22.20 kB (gzip 5.14 kB), JS 773.46 kB (gzip 211.53 kB), 14.98 s on the
  final post-package build. The only diagnostic was the known non-failing Vite
  chunk-size warning (>500 kB).
- Service worker syntax: `node --check public/sw.js` exit code 0.
- Dependency audit: `found 0 vulnerabilities`.

## 4. Supabase package static validator

```bash
node supabase/tests/run-static-checks.mjs
```

Final result: `checks 185`, `passed 185`, `failed 0`, `failures []`.
It checks migration numbering/order, duplicate objects, parentheses/dollar
quotes, RLS and grant coverage, role/invitation/auth rules, business-rule
markers, Storage policies, prepared frontend surface, documentation presence,
the standalone `MASTER_SETUP.sql`, placeholder environment values, and absence
of the obsolete project reference. It does not execute SQL or contact Supabase.

## 5. Package generation

```bash
node scripts/build-supabase-package.mjs
```

Generated `supabase/MASTER_SETUP.sql` (127368 bytes, 11 migrations in order) and
`PERFORMANCE-SPORTIVE-SUPABASE-FINAL-PACKAGE.zip` (final size recorded in the
completion report; 39 files and 8 directory entries). `.env` and temporary files
are excluded.

## 6. Live checks NOT performed

No local PostgreSQL/Supabase runtime was authorised or found. Therefore the
following remain unverified: SQL parse/application/idempotency on a real
database; catalog diff; RLS isolation with two institutions and real JWTs;
supervisor grant/denial behavior; pending/rejected fail-closed access; Auth
signup/confirmation/token lifecycle; trigger behavior; Storage policy behavior;
Edge Function deployment/headers/email delivery; backup/recovery rehearsal; and
production deployment. See `VALIDATION.md` for the exact future test plan.
