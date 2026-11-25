# INSTITUTION_SCHEMA_AUDIT

## Scope
Audit performed on the working copy:
`C:\Users\Admin\Documents\Default Project\tadrib-appjet-source\P.S.F\PERFORMANCE-SPORTIVE-FULL-AUDIT-REPAIR\PERFORMANCE-SPORTIVE`

Date: 2026-11-25 (local execution).  
No live Supabase SQL/RLS/Auth/Storage/Edge changes were applied.

## Method
- Reviewed actual migration SQL (`0001`–`0017`), not filenames only.
- Reviewed RLS policies in `0009_rls_policies.sql` and later compatibility migrations.
- Reviewed RPCs in `0010`, `0012`, `0014`, `0015`, `0016`.
- Reviewed Edge Functions: `invitation-email`, `account-management`, `_shared/server.ts`.
- Reviewed app code: `dbAdapter.js`, `AppContext.jsx`, `permissions.js`, `db.js`, `SettingsPage.jsx`, `PlatformOwnerDashboard.jsx`, invitation/account services, repositories.
- Ran static/runtime checks: `npm test`, `npm run verify:static`, `npm run test:supabase`, `npm run build`.

## Key Tables / Objects

| Object | Status | Notes | Action |
|---|---|---|---|
| `public.institutions` | Present | Has `created_by`, RLS enabled. `institutions_select` allows supervisor to read all institutions; write/update guarded by permission checks. | No schema change. Frontend scope handling repaired. |
| `public.profiles` | Present | Platform owner identity bound in 0014/0015/0016; account lifecycle fields added in 0016. | No schema change. |
| `public.institution_memberships` | Present | Active/pending/rejected model; approval/rejection gated by Platform Owner triggers/RPCs. | No schema change. |
| `public.supervisor_institution_access` | Present | Explicit access grants for Platform Owner; 0014 self-service RPC and 0015 role validation present. | **0017 added**: idempotent repair grant for NULL/owner-created legacy institutions. |
| `public.invitations` | Present | Token hash, expiry, status, resend/cancel/accept flow via RPCs. | No schema change. |
| `public.invitation_events` | Present | Audit trail for invitation lifecycle. | No schema change. |
| `public.audit_log` | Present | Append-only audit with triggers; supervisor direct select restricted by 0009 policy. | No schema change. |
| `public.coach_notebook` | Present | Owner-only RLS (`owner_id = auth.uid()` and notebook permission). | Preserved. |
| `app_private.accessible_institution_ids()` | Present | 0012 includes supervisor explicit grants + institutions created by supervisor. Does not include NULL-created_by legacy institutions without explicit grant. | Mitigated by 0017 explicit grant + frontend snapshot-scope handling. |
| `app_private.can_access_institution()` | Present | Uses `accessible_institution_ids()` and active-user gate. | No change; DB remains authoritative. |
| `app.create_institution()` | Present | Atomic RPC; creator attribution; idempotent seeding. | No change. |
| `app.create_invitation()` | Present | Server-side role matrix via `can_invite_role`; duplicate/live-invitation guards. | No change. |
| `app.resend_invitation()` / `app.cancel_invitation()` | Present | 0015 hardened institution-scope checks. | No change. |
| `app.accept_invitation()` | Present | Token-hash acceptance; creates pending membership/profile linkage as designed. | No change; live behavior not re-verified. |
| `app.approve_membership()` / `app.reject_membership()` | Present | Platform Owner only; 0015 trigger validation enforces identity. | No change. |
| `app.my_context()` | Present | 0014 exposes `platform_owner` public role; maps to internal supervisor sentinel for permissions. | No change. |
| `app.platform_owner_set_institution_access()` | Present | Explicit self-service grant/revoke for fixed Platform Owner. | No change. |
| `app.set_account_status()` | Present | 0016 tombstone lifecycle, Platform Owner only. | No change. |

## RLS / Grants / Constraints Observations
- RLS enabled on protected tables in 0009; policies split by operation.
- `institutions_select` (0009): active supervisor can read all institutions. This explains why snapshot can contain institutions that were not in explicit/created_by access scope.
- `institutions_insert` is closed to direct client in 0012; atomic creation through `app.create_institution`.
- `profiles` writes are RPC-only by design.
- `coach_notebook` policies enforce `owner_id = auth.uid()` for all operations.
- `audit_log` direct select excludes supervisor; supervisor uses `app.supervisor_audit()` (metadata-only).
- No destructive migration was added. 0017 is additive and idempotent.

## Gaps Found / Repaired
1. **Platform Owner visible institution gap**: frontend scope relied on `user.institutionAccess`; legacy institutions with `created_by IS NULL` and no explicit grant could be missing from selector while still readable by RLS.  
   **Repair**: `dbAdapter.mapUser` now includes RLS-filtered snapshot institutions for the fixed Platform Owner and keeps `knownInstitutionIds`; `permissions.js` allows Platform Owner access/visibility for known snapshot institutions; `AppContext` shows all snapshot institutions for Platform Owner and exposes load error/retry.
2. **Silent empty list on load failure**: no dedicated institution load error state.  
   **Repair**: `AppContext` tracks `institutionLoadError`, clears on success, sets on failure; `SettingsPage` and `PlatformOwnerDashboard` show clear error with retry.
3. **Platform Owner context-active masking**: `dbAdapter` forced Platform Owner active even when `context.active === false`.  
   **Repair**: Platform Owner becomes pending when `context.active === false` (unless suspended/deleted).
4. **Legacy scope repair for hosted DB**: missing explicit grant for NULL-created_by institutions.  
   **Repair**: `0017_platform_owner_institution_scope_repair.sql` added (pending approval before live apply).

## Unverified Hosted Items
- Actual 6 institutions, their `created_by`, explicit grants, membership rows.
- Whether 0013–0017 are applied on live Supabase.
- Edge Function deployment parity (reported v5/v2/v2/v1 previously).
- Live RLS behavior with real user JWTs and real invitation email delivery.
- Any storage bucket policies beyond static migration review.
