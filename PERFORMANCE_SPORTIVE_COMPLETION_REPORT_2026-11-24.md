> Historical report: the current public platform role is now `platform_owner` for `ayoubmalleh772@gmail.com`. See `PLATFORM_OWNER_RELEASE_NOTES_2026-11-25.md` for the current role and migration plan.

# PERFORMANCE SPORTIVE — Completion and verification report

Date: 2026-11-24  
Project: `PERFORMANCE SPORTIVE`  
Supabase project: `dnauaplmyccplqxfjzur`

## 1. Result

The source package has been reconciled and repaired, the Supabase clean-install
migration chain has been corrected through migration 0012, and the hosted
project has received additive migrations 0012–0014. Static checks and the
selected dependency-free unit-test subset pass.

**This package is not yet production-ready.** The runtime could not download npm
dependencies, so the full test suite, Vite build, `dist/` output, final
production ZIP verification, browser tests and Cloudflare deployment remain
incomplete. The archive supplied with this report is therefore a repaired
source package, not a compiled deployment bundle.

## 2. Source corrections

- Fixed migration ordering: `profiles` is created before `institutions` uses its
  `created_by` foreign key.
- Separated global `profiles.platform_role` from institution roles in active
  memberships; added institution-scoped `has_permission(text, uuid)`.
- Corrected membership scope when `platform_role` is NULL.
- Corrected invitation acceptance so the institution role is stored in
  `institution_memberships`, not `profiles`.
- Corrected institution-scoped RLS/RPC checks.
- Made coach notebook institution association required in the clean-install
  schema and preserved owner-only notebook policies.
- Added coach `sessions.write` and `audit.read`; session creation by coaches is
  restricted to `coach_id = auth.uid()`.
- Supervisor audit RPC returns metadata only, checks explicit/creator-derived
  institution scope, and excludes private student/result/attendance/message
  entities.
- Added production fail-closed behavior: a production build without valid
  Supabase configuration no longer seeds or exposes local demo accounts.
- Added the root Cloudflare `wrangler.jsonc` static-assets configuration and
  stricter response security headers.
- Invitation flow uses Supabase Auth `inviteUserByEmail()`. No Resend, Brevo or
  external SMTP provider is configured or added.
- Current application UI/layout was preserved; no training-program generator or
  suggestion feature was introduced.

## 3. Hosted Supabase changes applied

| Migration | Hosted version | Result |
|---|---:|---|
| `0012_atomic_institution_creation` | `20261124195454` | Applied and verified |
| `0013_coach_sessions_audit_notebook` | `20261124195559` | Applied and verified |
| `0014_sessions_rls_initplan_fix` | `20261124195641` | Applied and verified |

Verified outcomes:

- `app.create_institution(text,text,text,text)` now exists; `authenticated` can
  execute it and `anon` cannot.
- The creator self-grant trigger function now returns `NEW` without inserting a
  self-grant row. Creator access is derived from immutable `institutions.created_by`.
- The creator-protection trigger and `institutions_created_by_idx` exist.
- Direct client INSERT on `public.institutions` is closed; the RPC is the
  controlled creation path.
- Coach permission catalog now includes `sessions.write` and `audit.read`.
- Coach session policy checks `coach_id = (select auth.uid())`.
- Institution audit policy is permission-scoped; supervisor audit is
  metadata-only and institution-scoped.
- Migration history now contains six records (three original records plus
  0012–0014).
- No institution or application data rows were inserted or deleted. Institution
  count remained zero during verification.

## 4. Current hosted advisor snapshot

- Security: one warning — leaked-password protection is disabled; one
  informational finding — `app_private.role_permissions` has RLS with no direct
  policy. The latter is intentional because access is through SECURITY DEFINER
  helpers.
- Performance: 36 foreign keys without covering indexes, 16 RLS initplan
  warnings, and 52 unused indexes. Migration 0012 added an index on
  `institutions.created_by`; pre-existing unused indexes were not removed.
- No Auth settings, Storage buckets, Edge Functions, DNS, Cloudflare or secrets
  were changed. The two existing Storage buckets remain private; zero Edge
  Functions are deployed.

## 5. Local verification

- Supabase static validator: **227 checks passed, 0 failed**.
- General static validator: **44 passed, 1 skipped, 0 failed**.
- Selected dependency-free Node tests: **103 passed, 0 failed**.
- TypeScript parser pass across 53 JS/JSX/TS/MJS source files: **0 parse errors**.
- `supabase/MASTER_SETUP.sql` regenerated from all 12 numbered migrations
  (149,653 bytes). It is a one-time bootstrap for a new empty project only; do
  not run it against the populated hosted project.

## 6. Blocked verification

`npm ci` / npm registry connectivity failed with `EAI_AGAIN` while resolving
`registry.npmjs.org`. As a result:

- Full `npm test` was not completed (some suites require installed `jszip` and
  `@supabase/supabase-js`).
- `npm run build` and the Vite production build were not completed.
- No compiled `dist/` directory was produced.
- `npm audit --omit=dev`, browser/PWA testing and final deployable ZIP checks
  were not completed.
- Edge Function deployment and Cloudflare deployment remain pending.

## 7. Required final checks on a network-enabled Windows or Linux machine

From the extracted project root:

```bash
npm ci
npm test
npm run verify:static
npm run test:supabase
npm run build
npm audit --omit=dev
npm run build:zip
npm run verify:zip
```

Then test two real institutions with real JWTs, cross-institution isolation,
coach notebook ownership, coach session attribution, audit visibility,
invitation/confirmation/approval, Storage policies, all three Edge Functions,
PWA installation/offline behavior, and Cloudflare preview before production
release.

## 8. Safety boundary

The original uploaded ZIP was not overwritten. All local edits were made in a
separate working copy. The hosted Supabase work was limited to the three
reviewed additive migrations above; no user/application rows were deleted or
rewritten. No external SMTP provider was configured.
