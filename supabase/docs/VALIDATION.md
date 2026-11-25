# Validation

## 1. Current local validation status (2026-11-25)

The independent audit workspace was validated locally:

| Command | Result |
|---|---|
| `npm ci` | PASS — 57 packages, 0 vulnerabilities |
| `npm test` | PASS — 151/151 |
| `npm run verify:static` | PASS — 45/45 |
| `npm run test:supabase` | PASS — 244/244 |
| `npm run build` | PASS — Vite 8.3.8, 2,391 modules, 23 files in `dist/` |

The Supabase validator is **static only**. It does not execute SQL or contact
the hosted project. A successful build is not proof of live RLS, Auth, Storage
or Edge Function behaviour. See `TEST_RESULTS.md` and `FINAL_BUILD_STATUS.md`.

## 2. Hosted state — recorded, not re-verified here

The project's own sync record states that:

- Migrations `0013`–`0016` were applied to `dnauaplmyccplqxfjzur`.
- `invitation-email` v5, `invitation-expiry` v2, `membership-decision` v2 and
  `account-management` v1 were deployed.
- `app.my_context()` returned `role=platform_owner`, `active=true` for the
  exact owner identity.

This audit did **not** connect to the hosted project and did not independently
re-run those checks. Treat the hosted state as unverified until the read-only
queries in `SUPABASE_PENDING_CHANGES.md` are executed.

Historical advisor snapshot from the earlier sync: one leaked-password
protection warning, one informational internal `app_private.role_permissions`
RLS/no-policy finding, 36 unindexed foreign keys, 16 RLS initplan warnings and
52 unused indexes. These are recorded for review; no Auth setting was changed.

## 3. Additional hosted SQL checks — NOT YET RUN

```sql
-- 1. Internal permission catalog: four internal roles.
select role from app_private.role_permissions order by role;

-- 2. Public enum values: includes platform_owner after migration 0013.
select enum_range(null::public.app_role);

-- 3. RLS enabled on protected public tables.
select tablename from pg_tables
where schemaname = 'public' and rowsecurity = false
order by tablename;

-- 4. No forbidden broad policy.
select schemaname, tablename, policyname
from pg_policies
where schemaname in ('public', 'storage') and cmd = 'ALL';

-- 5. Private buckets.
select id, public, file_size_limit from storage.buckets
where id in ('institution-logos', 'training-programs');

-- 6. Storage object policies: exactly seven, no program DELETE.
select policyname, cmd from pg_policies
where schemaname = 'storage' and tablename = 'objects'
order by policyname;
```

Expected:

- Four rows in `app_private.role_permissions`: `admin`, `coach`, `director`,
  `supervisor`.
- The enum includes `platform_owner`; the internal Sentinel remains for
  compatibility and is not assignable to memberships or invitations.
- No `rowsecurity = false` rows for protected public tables.
- No `cmd = 'ALL'` policy.
- Both buckets `public = false`.
- Seven storage object policies with no training-program DELETE.

## 4. Live behavioral checks still required

- Two institutions with real JWTs: cross-institution SELECT/INSERT/UPDATE/DELETE
  denied for every role.
- Platform Owner sees no unrelated institution data without an explicit grant;
  creator-derived access is limited to institutions they created.
- Pending/rejected memberships receive no data.
- Coach notebook is owner-only for all four operations, including against
  Director and Platform Owner accounts.
- Invitation flow: token hash, single-use acceptance, TTL, resend rotation,
  cancellation, email confirmation match, Platform Owner-only approval.
- Account lifecycle: suspend, restore, final-delete tombstone, and immediate
  access denial through `is_active_user()`.
- Triggers: append-only audit, status history, retention guards.
- Storage path prefix, MIME/size limits, no public access.
- Edge Function header/CORS/CSP behavior after deployment.
- Backup/recovery rehearsal.
- Browser/mobile/RTL acceptance and PWA installation.
