# Validation

## 1. Current validation status (2026-11-24)

- Read-only hosted inspection completed for the target project: project
  reference, migration history, public/app schemas, table/RLS counts, Storage
  buckets, Edge Function deployment count, relevant authorization functions,
  policies and security/performance advisor findings.
- Additive migrations 0012–0014 were applied and verified. No institution or
  application data rows were inserted or deleted. No Edge Function or Cloudflare
  deployment was performed.
- Hosted advisor snapshot: one leaked-password-protection warning; one
  informational internal `app_private.role_permissions` RLS/no-policy finding;
  36 unindexed foreign keys; 16 RLS initplan warnings; 52 unused indexes.
  These are documented for review; migration 0012 added the `institutions.created_by` index, and no Auth setting was changed.
- Local static checks and Node unit tests are being run against the corrected
  source tree. A full `npm ci`, production Vite build and ZIP build are blocked
  in this environment because `registry.npmjs.org` cannot be resolved (EAI_AGAIN).
  Do not treat the application as production-ready until those checks pass in a
  network-enabled environment.
- The Supabase validator is static only. It does not execute SQL or contact the
  hosted project.

## 2. Additional hosted SQL checks — NOT YET RUN

The following additional checks remain for a dedicated live behavioral pass.
The migration verification queries were run separately; these broader checks
have **not** been executed.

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
- Supervisor sees no unrelated institution data without an explicit grant; creator-derived access is limited to institutions they created.
- Pending/rejected memberships receive no data.
- Coach notebook is owner-only for all four operations.
- Invitation flow: token hash, single-use acceptance, TTL, resend rotation,
  cancellation, email confirmation match, supervisor-only approval.
- Triggers: append-only audit, status history, retention guards.
- Storage path prefix, MIME/size limits, no public access.
- Edge Function header/CORS/CSP behavior after deployment.
- Backup/recovery rehearsal.
