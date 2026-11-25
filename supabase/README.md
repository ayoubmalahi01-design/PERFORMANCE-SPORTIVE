# PERFORMANCE SPORTIVE — final Supabase preparation package

Status: **LOCAL SOURCE AUDIT COPY; HOSTED PROJECT RECORDED AS UPGRADED TO 0016; NO SQL/EDGE/CLOUDFLARE ACTION IN THIS AUDIT**

Target reference: `dnauaplmyccplqxfjzur`
Target URL: `https://dnauaplmyccplqxfjzur.supabase.co`

The obsolete project reference recorded in the historical analysis is excluded
from this package.
The target Supabase project was previously inspected read-only. This local package preparation did not execute any SQL, migration, Auth, Storage, Edge Function, DNS, GitHub, Cloudflare or secret change.

This copy was extracted from `PERFORMANCE-SPORTIVE-UPDATED-SOURCE-2026-11-25.zip` for a local audit and safe repairs. Hosted migration and Edge Function state described below is taken from the project's own recorded history; this audit did not connect to the hosted project and did not independently re-verify that state.

## Layout

```text
supabase/
  MASTER_SETUP.sql          self-contained SQL Editor file (generated, ordered)
  .env.example             placeholder-only environment variables
  config.toml              local preparation skeleton (no credentials)
  migrations/              0001–0016, the single source of truth
  functions/               secured Edge Functions (implemented, not deployed)
  patches/                 additive patches for the existing hosted project
  docs/                    architecture, schema, security, setup, recovery, decisions
  tests/run-static-checks.mjs  dependency-free static validator
```

## Start here

1. `docs/EXECUTION_GUIDE.md` — how to run the SQL and what each migration creates.
2. `docs/SETUP_GUIDE.md` — Auth, Storage, Edge and frontend steps outside SQL.
3. `docs/VALIDATION.md` — checks already run and the live checks still required.
4. `docs/SECURITY_GUIDE.md` — RLS/privilege model and secret handling.
5. `docs/RECOVERY_GUIDE.md` — data protection and backup/recovery limits.
6. `docs/DEPENDENCY_CONFLICT_REPORT.md` — source-of-truth and conflict review.
7. `patches/README.md` — applied hosted patch history and safe order.
8. `docs/DECISIONS_REQUIRING_APPROVAL.md` — items deliberately left open (including OBER).

## Implemented in SQL

- Public roles: `platform_owner`, `director`, `admin`, `coach`. The Platform Owner is bound to the exact account `ayoubmalleh772@gmail.com`; the old `supervisor` enum label remains only as an internal compatibility sentinel and cannot be assigned to a profile, membership or invitation. `manager` normalises to `director`.
- Institution isolation through RLS predicates and SECURITY DEFINER helpers;
  Platform Owner access to private institution records is limited to explicit grants or institutions they created.
- Hashed email invitations, pending membership, Platform Owner-only approval, fail-closed access.
- BARÈME/result snapshots, result status history, append-only audit, retention archives.
- Private Storage buckets with seven object policies and no client program DELETE.
- Hooper 1–7, adult-only BMI, five-absence rehabilitation marker rules.

## Implemented in the application (locally)

- `AppContext.jsx` now boots from Supabase when configured, uses real Auth and
  RLS-scoped repositories for persistence, and stays in explicit local-demo
  mode otherwise. No localStorage writes occur in Supabase mode.
- All `app` functions are invoked from the browser and Edge Functions as
  `client.schema('app').rpc('<name>', args)`; `.from()` reads stay on `public`.
  The `app` schema must be in the Data API's exposed schemas — declared for
  local CLI in `config.toml`, but **not verified** on the hosted project.
- Invitation e-mail uses `auth.admin.inviteUserByEmail()` from the secured
  `invitation-email` Edge Function through Supabase Auth. No external SMTP provider is configured or added; delivery follows the project’s current Supabase Auth settings and limits.
- PDF reports now use embedded Cairo fonts with ToUnicode maps, so text is
  selectable, searchable and copyable in French and Arabic, with pagination,
  repeated headers, footers and optional institution logo.

## Deliberately not done

- No real secret, SQL execution, migration, Edge deployment, Auth/Storage setting
  change or external SMTP provider configuration. No external SMTP provider credential is used or stored in code or in this repository.
- No production-ready claim: live SQL/RLS/Auth/Storage and e-mail delivery
  tests remain pending owner authorization.

## Validation entry points

From `PERFORMANCE-SPORTIVE-FULL-AUDIT-REPAIR/PERFORMANCE-SPORTIVE/`:

```bash
npm ci
npm test
npm run verify:static
npm run test:supabase
npm run build
node supabase/tests/run-static-checks.mjs
node scripts/build-supabase-package.mjs
```

The static commands are read-only. `build-supabase-package.mjs` regenerates `MASTER_SETUP.sql` from the numbered migrations; it performs no network or database access. The one-time `MASTER_SETUP.sql` includes 0001–0013 only and must never be run on the existing project. Migrations 0014–0016 are separate additive upgrades. This audit did not execute any of them.


## Hosted project sync — 2026-11-25 (recorded)

The existing hosted project is recorded as upgraded additively with migrations 0013–0016. Edge Functions are recorded as deployed as `invitation-email` v5, `invitation-expiry` v2, `membership-decision` v2 and `account-management` v1. Do not rerun `MASTER_SETUP.sql` or the `0001`–`0012` bootstrap chain on that existing project. See `docs/PRODUCTION_SYNC_2026-11-25.md` for the recorded changes and verification limits.

This audit did not connect to the hosted project. Treat the recorded hosted state as unverified until a read-only SQL check confirms migration history, `app.my_context()`, exposed schemas and Edge Function versions.
