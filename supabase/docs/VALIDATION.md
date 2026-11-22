# Validation

## 1. Checks already executed locally

From `application/`:

```bash
npm.cmd test
node scripts/verify-static.mjs
npm.cmd run build
npm.cmd audit --omit=dev
node supabase/tests/run-static-checks.mjs
node scripts/build-supabase-package.mjs
```

The Supabase validator is static only: it checks migration order, duplicate
objects, FK/RLS/grant patterns, Storage policies, Auth/invitation rules,
frontend surface, documentation presence, standalone SQL structure, placeholder
environment values and absence of the obsolete project reference. It does **not**
execute SQL or contact Supabase.

## 2. Post-execution SQL checks — TO BE RUN AFTER AUTHORISATION

The following are templates for a future authorised environment. They have
**not** been executed here.

```sql
-- 1. Four roles only, manager never stored as a role
select role from public.app_roles order by role;

-- 2. RLS enabled on protected tables
select tablename from pg_tables
where schemaname = 'public' and rowsecurity = false
order by tablename;

-- 3. No forbidden broad policy
select schemaname, tablename, policyname
from pg_policies
where schemaname in ('public', 'storage') and cmd = 'ALL';

-- 4. Private buckets
select id, public, file_size_limit from storage.buckets
where id in ('institution-logos', 'training-programs');

-- 5. Exactly seven object policies and no program DELETE policy
select policyname from pg_policies
where schemaname = 'storage' and tablename = 'objects';
```

Expected: four roles (`admin`, `coach`, `director`, `supervisor`); no
`rowsecurity = false` rows for protected public tables; no `cmd = 'ALL'` policy;
both buckets `public = false`; seven storage object policies with no training
program DELETE.

## 3. Live behavioral checks still required

- Two institutions with real JWTs: cross-institution SELECT/INSERT/UPDATE/DELETE
  denied for every role.
- Supervisor sees no institution data before an explicit grant.
- Pending/rejected memberships receive no data.
- Coach notebook is owner-only for all four operations.
- Invitation flow: token hash, single-use acceptance, TTL, resend rotation,
  cancellation, email confirmation match, supervisor-only approval.
- Triggers: append-only audit, status history, retention guards.
- Storage path prefix, MIME/size limits, no public access.
- Edge Function header/CORS/CSP behavior after deployment.
- Backup/recovery rehearsal.
