# PERFORMANCE SPORTIVE — final Supabase preparation package

Status: **LOCAL PREPARATION ONLY — NOT DEPLOYED, NOT CONNECTED, NOT VERIFIED LIVE**

Target reference: `dnauaplmyccplqxfjzur`
Target URL: `https://dnauaplmyccplqxfjzur.supabase.co`

The obsolete project reference recorded in the historical analysis is excluded
from this package.
No remote Supabase project was contacted. No SQL was executed. No migration was
applied. No Auth, RLS, Storage, Edge Function, DNS, GitHub, Cloudflare or secret
change was performed.

## Layout

```text
supabase/
  MASTER_SETUP.sql          self-contained SQL Editor file (generated, ordered)
  .env.example             placeholder-only environment variables
  config.toml              local preparation skeleton (no credentials)
  migrations/              0001–0011, the single source of truth
  functions/               secured Edge Functions (implemented, not deployed)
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
7. `docs/DECISIONS_REQUIRING_APPROVAL.md` — items deliberately left open (including OBER).

## Implemented in SQL

- Four roles: `supervisor`, `director`, `admin`, `coach`; `manager` normalised
  to `director` and never stored as a fifth role.
- Institution isolation through RLS predicates and SECURITY DEFINER helpers;
  supervisor requires an explicit institution grant.
- Hashed email invitations, pending membership, supervisor-only approval, fail-closed access.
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
  `invitation-email` Edge Function with the project's existing SMTP.
- PDF reports now use embedded Cairo fonts with ToUnicode maps, so text is
  selectable, searchable and copyable in French and Arabic, with pagination,
  repeated headers, footers and optional institution logo.

## Deliberately not done

- No real secret, Edge deployment, remote SQL/Auth/Storage operation or SMTP
  change. The Brevo password is never stored in code or in this repository.
- No production-ready claim: live SQL/RLS/Auth/Storage and e-mail delivery
  tests remain pending owner authorization.

## Validation entry points

From `PERFORMANCE-SPORTIVE-NEW/`:

```bash
node supabase/tests/run-static-checks.mjs
node scripts/build-supabase-package.mjs
```

The first command is read-only. The second regenerates `MASTER_SETUP.sql` from
the numbered migrations and rebuilds the final ZIP; it performs no network or
database access.
