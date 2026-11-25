# INSTITUTION_ACCESS_REPAIR_REPORT

## Problem
The Platform Owner could log in, but institutions previously created in Supabase did not appear in the app institution selector. This blocked opening/managing an institution and blocked invitations because invitation creation requires selecting an institution.

## Reproduced / Diagnosed Cause (Code + SQL Evidence)

### 1. RLS vs Frontend scope mismatch
- `0009_rls_policies.sql` `institutions_select` allows `app_private.current_role() = 'supervisor'` to read all institutions.
- `0012_atomic_institution_creation.sql` defines `accessible_institution_ids()` for supervisor as: explicit `supervisor_institution_access` rows + institutions where `created_by = auth.uid()`.
- Legacy institutions with `created_by IS NULL` and no explicit grant are therefore:
  - **Readable by RLS select** (supervisor read-all policy),
  - **Not included in `accessible_institution_ids()` / `my_context().institution_ids`**,
  - **Not included in frontend visible scope** when UI relied on `user.institutionAccess`.

### 2. Frontend visibility source
- `dbAdapter.mapUser()` built `institutionAccess` from explicit grants, createdBy matches, and `my_context.institution_ids`. It did not include snapshot institutions already returned by RLS for the Platform Owner.
- `permissions.visibleInstitutionIds()` returned only `user.institutionAccess` for Platform Owner.
- `AppContext.visibleInstitutions` mapped `visibleInstitutionIds(user)` to `db.institutions`, producing an empty selector when access metadata was missing.
- `PlatformOwnerDashboard` displayed `db.institutions` directly, causing inconsistency (dashboard could show institutions, selector could be empty).

### 3. No dedicated load error/retry state
- `AppContext.refresh()` let snapshot load errors propagate; UI had no dedicated `institutionLoadError` and no retry affordance in institution selectors. A failed load could be perceived as an empty/unclear state.

## Repairs Implemented

### Frontend / App State
- `src/context/AppContext.jsx`
  - Added `institutionLoadError` state.
  - `refresh()` now catches Supabase snapshot errors, sets error state/backend error, and returns `null`.
  - Bootstrap sets/clears load error on success/failure.
  - `visibleInstitutions` returns all RLS-filtered `db.institutions` for `isPlatformOwner(user)`.
  - Exposes `institutionLoadError` through context.
  - Adds effect to ensure Platform Owner `knownInstitutionIds` includes snapshot institution IDs (local/supabase consistency).

- `src/pages/SettingsPage.jsx`
  - Uses `institutionLoadError` and shows clear error + retry button in Platform Owner institution selector and invitation institution selector.
  - Uses `common.retry` and `errors.institutionsLoadFailed`.

- `src/pages/PlatformOwnerDashboard.jsx`
  - Shows clear load error + retry instead of presenting empty list when institution load fails.

- `src/lib/i18n.js`
  - Added `common.retry` and `errors.institutionsLoadFailed` (ar/fr/en).

### Access Mapping
- `src/lib/supabase/dbAdapter.js`
  - `mapUser()` now includes RLS-filtered snapshot institutions in Platform Owner `institutionAccess`.
  - Sets/keeps `knownInstitutionIds`.
  - Platform Owner membership status no longer forced active when `context.active === false`.

- `src/lib/permissions.js`
  - `canAccessInstitution()` for Platform Owner allows access when institution is in explicit access or `knownInstitutionIds` (snapshot scope), while still requiring override match when override is provided.
  - `visibleInstitutionIds()` unions explicit and known IDs for Platform Owner.

- `src/lib/db.js`
  - Exported `isPlatformOwner` for consistency.
  - `usersForInstitution()` now excludes Platform Owner from institution member lists and allows institution-role access matches when present.

## Database Repair (Pending Approval)
- Added `supabase/migrations/0017_platform_owner_institution_scope_repair.sql`.
- Idempotent, additive repair: inserts `supervisor_institution_access` rows for the fixed Platform Owner for institutions where `created_by IS NULL OR created_by = owner`, only if missing.
- No deletes/updates/drops. No fake memberships. No demo data.
- **Not applied to live Supabase**.

## Verification
- `npm ci` — pass.
- `npm test` — 161/161 pass.
- `npm run verify:static` — 45/45 pass.
- `npm run test:supabase` — 248/248 pass.
- `npm run build` — pass.

## Remaining Hosted Caveat
Live confirmation still requires approved read-only/authorized checks on Supabase: actual 6 institutions, their `created_by`, `supervisor_institution_access` rows, Platform Owner profile/account state, migration application state, and Edge Function deployment parity. No remote changes were made.