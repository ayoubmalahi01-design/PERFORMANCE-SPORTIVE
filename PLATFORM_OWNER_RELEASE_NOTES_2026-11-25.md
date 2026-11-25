# PERFORMANCE SPORTIVE — Platform Owner release notes

## Public identity and role

- The only Platform Owner is `ayoubmalleh772@gmail.com`.
- The trusted identity is bound to the existing Auth/profile UUID `beb2a281-9927-4de3-a791-5d734efe84c4` as well as the email address.
- The public application role is `platform_owner`. The old `supervisor` role is not offered in the UI, role catalog, or invitation choices.
- Existing SQL RPC/RLS code retains the old enum label and helper/table names as an internal compatibility sentinel only. `app.my_context()` returns `platform_owner` to clients. The database constraint prevents any other profile from holding the owner role, and platform roles cannot be used as institution membership or invitation roles.

## Platform Owner dashboard

- The Platform Owner receives a dedicated platform-wide dashboard.
- It displays institution metadata, account metadata, active/pending account counts, and pending invitation counts.
- Platform audit and platform settings are accessible from the dashboard.
- The dashboard deliberately does not load student records, results, attendance, conversations, or private coach notebooks.
- Access to institution-level private records remains explicit. The Platform Owner can grant/revoke their own access per institution through the new `app.platform_owner_set_institution_access(uuid, boolean)` RPC. No blanket institutional access is silently granted.

## Supabase migration order

For the existing project `dnauaplmyccplqxfjzur`:

1. Confirm the Auth profile exists for the exact email and UUID above.
2. Apply `supabase/migrations/0013_add_platform_owner_role.sql`.
3. Apply `supabase/migrations/0014_platform_owner_identity.sql`.
4. Deploy the updated Edge Functions (`invitation-email`, `invitation-expiry`, `membership-decision`) after the database migration, because they now expect `app.my_context().role = 'platform_owner'`.
5. Verify the owner login, platform dashboard, institution access grant/revoke, invitation approval, and audit view with the real owner account.

**Do not run `supabase/MASTER_SETUP.sql` against the existing project.** It is only a bootstrap for a new empty project. It includes migrations 0001–0013. Migration 0014 is intentionally separate because it requires the real owner profile to exist first.

## Verification boundary

- No Supabase SQL was executed by preparing this package.
- No live Auth account, institution, membership, or application data was changed.
- No Cloudflare or Edge Function deployment was performed.
- No SMTP provider or SMTP configuration was changed. Invitation email continues through the existing Supabase Auth `inviteUserByEmail()` flow.
- The source test suite and static validators are included. A fresh Vite production build still requires dependency installation in a network-enabled environment; this environment could not reach the npm registry during this work.


## Hosted follow-up completed — 25 November 2026

- Migration 0016 adds account suspension, restoration and final-delete tombstones.
- Suspended/deleted accounts are blocked by the central database active-user check.
- Final deletion keeps the profile UUID and all historical result, attendance, session, notebook and audit references; the Auth user is banned and the live profile is anonymized.
- `invitation-email` v5 now delegates the exact invitation matrix to database RPCs so Director and Admin invitations are not rejected by a platform-only gate.
- `account-management` v1 is deployed with JWT verification and server-only Auth Admin operations.
- Frontend source adds a global institution selector, direct institution entry, account lifecycle controls and correct disabled-account messaging.
- Full npm dependency installation and production build remain unverified because the package registry timed out.
