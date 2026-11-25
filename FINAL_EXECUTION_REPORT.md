# FINAL_EXECUTION_REPORT

## Summary
Completed a code-level audit and repair pass for the Platform Owner institution visibility/selection/invitation blocker in the working copy. Implemented frontend scope/error-handling fixes, added an additive migration candidate (`0017`) for legacy NULL-created_by institution scope, added regression tests, and passed all required verification commands. No live Supabase/DB/RLS/Auth/Storage/Edge changes were made.

## Root Cause (Confirmed in Code/SQL)
- `institutions_select` RLS allowed supervisors to read all institutions, but frontend visibility depended on `user.institutionAccess` derived from explicit grants/created_by/context. Legacy institutions with `created_by IS NULL` and no explicit grant could be absent from selector.
- `AppContext` had no dedicated institution load error/retry state, risking unclear empty behavior on failures.
- `dbAdapter.mapUser` forced Platform Owner `membershipStatus` active when `context.active === false`.

## Changes Made

### Code
- `src/lib/supabase/dbAdapter.js` — include RLS-filtered snapshot institutions in Platform Owner access/known IDs; do not force active when `context.active === false`.
- `src/lib/permissions.js` — Platform Owner `canAccessInstitution`/`visibleInstitutionIds` consider `knownInstitutionIds`; preserves override checks.
- `src/context/AppContext.jsx` — added `institutionLoadError`, robust refresh/bootstrap error handling, Platform Owner visible institutions from snapshot, exposed error state.
- `src/pages/SettingsPage.jsx` — clear institution-load error + retry in selectors; uses `errors.institutionsLoadFailed` and `common.retry`.
- `src/pages/PlatformOwnerDashboard.jsx` — clear institution-load error + retry.
- `src/lib/db.js` — export `isPlatformOwner`; `usersForInstitution` excludes Platform Owner as institution member and supports access-based institution-role inclusion.
- `src/lib/i18n.js` — added `common.retry`, `errors.institutionsLoadFailed`.

### Migration
- `supabase/migrations/0017_platform_owner_institution_scope_repair.sql` — **additive/idempotent, NOT APPLIED**. Grants explicit Platform Owner access for legacy NULL-created_by/owner-created unscoped institutions.

### Tests / Checks
- `tests/institution-access-repair.test.js` — new regression coverage for role matrix, visibility, access guard, invitation creation/acceptance/duplicate, load-error/retry source checks, migration presence.
- `supabase/tests/run-static-checks.mjs` — updated to expect 17 migrations and check 0017 safety.

### Reports
- `INSTITUTION_SCHEMA_AUDIT.md`
- `INSTITUTION_ACCESS_REPAIR_REPORT.md`
- `INVITATION_FLOW_AUDIT.md`
- `DATABASE_MIGRATION_REVIEW.md`
- `FINAL_EXECUTION_REPORT.md`

## 17 Scenario Coverage

| # | Scenario | Status | Evidence |
|---:|---|---|---|
| 1 | Platform Owner logs in | Partially local/static | Identity/active checks in tests; live login previously user-confirmed but not re-run here. |
| 2 | Institutions in scope shown | Pass (local/static) | `visibleInstitutionIds`/AppContext/dbAdapter fixes; repair test. |
| 3 | Can select institution | Pass (local/static) | `canAccessInstitution`/selector logic. |
| 4 | Can open institution details | Partially local/static | access/override logic covered; live UI navigation not automated. |
| 5 | Can invite Director | Pass (local) | permission + invitation tests. |
| 6 | Can invite Admin | Pass (local) | permission + invitation tests. |
| 7 | Can invite Coach | Pass (local) | permission + invitation tests. |
| 8 | Cannot invite disallowed role | Pass (local) | repair test. |
| 9 | Director sees only authorized institutions | Pass (local) | repair test. |
| 10 | Director invites Admin/Coach only | Pass (local) | repair test. |
| 11 | Admin invites Coach only | Pass (local) | repair test. |
| 12 | Coach cannot invite anyone | Pass (local) | repair test. |
| 13 | Cannot access other institution by changing institution_id | Pass (local) | `assertInstitutionAccess`/mutation guards. |
| 14 | Accepting invitation creates correct membership | Pass (local) | local domain acceptance creates pending membership. |
| 15 | No duplicate memberships/invitations | Pass (local) | duplicate invitation guard; domain coverage. |
| 16 | Unauthorized institutions not shown | Pass (local) | visibility tests. |
| 17 | Load failure does not show empty list without explanation | Pass (source/static) | AppContext error state + Settings/PlatformOwner retry UI. |

Live RLS/Auth/Edge/Supabase scenarios remain **unverified** without approved remote access.

## Verification Commands

| Command | Result |
|---|---|
| `npm ci` | Pass (57 packages added, 0 vulnerabilities) |
| `npm test` | Pass (161/161) |
| `npm run verify:static` | Pass (45/45) |
| `npm run test:supabase` | Pass (248/248) |
| `npm run build` | Pass (Vite build succeeded; chunk-size warning only) |

## Unresolved / Requires Explicit Approval
- **Live Supabase inspection/apply not performed**. 0017 is pending approval.
- Hosted truth unverified: actual 6 institutions, `created_by`, explicit access rows, Platform Owner profile/account status, migration application state, Edge Function deployment parity.
- Live RLS/invitation email delivery/acceptance against real Supabase users not executed.
- If any institution has non-null `created_by` not matching Platform Owner and lacks explicit grant, 0017 will not grant it; UI may show it from RLS snapshot but DB writes may be blocked until scope is explicitly reviewed/granted.

## Explicit Approval Request
Before any remote action, I need explicit approval to:
1. Run read-only preflight SQL checks on live Supabase (institutions, access rows, profiles, migrations, policies/functions).
2. Apply `0017_platform_owner_institution_scope_repair.sql` if preflight confirms the gap.
3. Deploy/verify Edge Functions only if parity mismatch is confirmed.
4. Run live end-to-end invitation/RLS tests with approved test accounts.