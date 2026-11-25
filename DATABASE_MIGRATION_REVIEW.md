# DATABASE_MIGRATION_REVIEW

## Scope
Reviewed existing migrations `0001`–`0016` and added `0017` as a local, additive repair migration. No migration was applied to live Supabase.

## Existing Migration Review (High-level)
- `0001`–`0011`: baseline schema, RLS, RPCs, storage/seeds/bootstrap.
- `0012`: atomic institution creation, creator-derived access, `created_by` protection, supervisor access hardening.
- `0013`–`0016`: platform owner identity/compatibility/account lifecycle hardening.
- No migration renumbering or edits to historical migrations were made.

## New Migration

### `0017_platform_owner_institution_scope_repair.sql`
- **Type**: Additive, idempotent data-scope repair.
- **Purpose**: Grant fixed Platform Owner explicit `supervisor_institution_access` for legacy institutions where `created_by IS NULL` or `created_by = Platform Owner`, when no explicit access row exists. This repairs the empty selector/management gap caused by legacy unscoped institutions.
- **Why needed**: `0009` allows supervisor read-all on institutions, but `0012 accessible_institution_ids()` only includes explicit grants + created_by institutions. NULL-created_by legacy institutions are readable but not in management scope.
- **Safety guards**:
  - Aborts if fixed Platform Owner profile identity is missing/inconsistent.
  - Inserts only into `public.supervisor_institution_access`.
  - `ON CONFLICT (user_id, institution_id) DO NOTHING`.
  - No `DELETE`, `DROP`, `TRUNCATE`, `UPDATE` of business data, no table/column/policy recreation.
  - No fake memberships, no demo data, no second owner.
- **Data impact**: Adds explicit access rows for the fixed Platform Owner only. Existing institutions/users/memberships/invitations/audit data preserved.
- **Rollback/repair strategy**: If an inserted row is later proven unnecessary, remove only that specific `supervisor_institution_access` row after human review; do not delete institutions or memberships.
- **Application status**: **NOT APPLIED**. Requires explicit approval after preflight evidence.

## Preflight Required Before Any Live Apply
1. Read-only confirm live schema/migration state: are `0013`–`0017` applied?
2. Inspect `public.institutions`: ids, codes, names, `created_by`, created_at.
3. Inspect `public.supervisor_institution_access` for Platform Owner UUID.
4. Inspect `public.profiles` for Platform Owner account status/role/email/id.
5. Confirm RLS policies on `institutions` and `supervisor_institution_access` match expected migrations.
6. Confirm Edge Function versions/parity if invitation behavior is tested.
7. Take/confirm backup/restore point per project SOP (no destructive action).

## Remote Actions Requiring Explicit Approval
- Applying `0017_platform_owner_institution_scope_repair.sql` to live Supabase.
- Any RLS/policy/function/grant change on live DB.
- Any Edge Function deploy.
- Any Auth/Storage configuration change.
- Any live test that creates/modifies real data.

## Static Verification
- `supabase/tests/run-static-checks.mjs` updated to expect 17 migrations and validate 0017 presence/safety.
- `npm run test:supabase`: 248/248 pass.