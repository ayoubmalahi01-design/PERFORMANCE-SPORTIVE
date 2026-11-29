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
4. Apply `supabase/migrations/0015_platform_owner_runtime_compatibility.sql`.
5. Apply `supabase/migrations/0016_platform_owner_account_lifecycle.sql`.
6. Deploy the updated Edge Functions (`invitation-email`, `invitation-expiry`, `membership-decision`, `account-management`) after the database migrations, because they expect `app.my_context().role = 'platform_owner'` and the account lifecycle RPC.
7. Verify the owner login, platform dashboard, institution access grant/revoke, invitation approval, account suspension/restoration, and audit view with the real owner account.

**Do not run `supabase/MASTER_SETUP.sql` against the existing project.** It is only a bootstrap for a new empty project. It includes migrations 0001–0013. Migrations 0014–0016 are intentionally separate because they require the real owner profile to exist first and are additive upgrades for an already-populated project.

## Verification boundary

- No Supabase SQL was executed by preparing this package.
- No live Auth account, institution, membership, or application data was changed.
- No Cloudflare or Edge Function deployment was performed.
- No SMTP provider or SMTP configuration was changed. Invitation email continues through the existing Supabase Auth `inviteUserByEmail()` flow.
- The local audit of 25 November 2026 ran `npm ci`, `npm test`, `npm run verify:static`, `npm run test:supabase` and `npm run build` successfully in a network-enabled environment. See `TEST_RESULTS.md` and `FINAL_BUILD_STATUS.md`.
- The hosted state recorded below (migrations 0013–0016 and Edge Function versions) is owner-reported history. This audit did not connect to the hosted project to re-verify it.


## Hosted follow-up recorded — 25 November 2026

- Migration 0015 completes Platform Owner runtime compatibility: only the exact owner identity may approve/reject memberships or receive institution-access grants; invitation cancel/resend authorization accepts the Platform Owner path.
- Migration 0016 adds account suspension, restoration and final-delete tombstones.
- Suspended/deleted accounts are blocked by the central database active-user check.
- Final deletion keeps the profile UUID and all historical result, attendance, session, notebook and audit references; the Auth user is banned and the live profile is anonymized.
- `invitation-email` v5 now delegates the exact invitation matrix to database RPCs so Director and Admin invitations are not rejected by a platform-only gate.
- `account-management` v1 is recorded as deployed with JWT verification and server-only Auth Admin operations.
- Frontend source adds a global institution selector, direct institution entry, account lifecycle controls and correct disabled-account messaging.
- Local dependency installation, the full test suite, static validators and the Vite production build all pass in this audit workspace. Hosted runtime behaviour and the owner login still require live verification.
