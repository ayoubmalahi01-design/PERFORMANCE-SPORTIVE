# Build and production status — 25 November 2026 (updated)

## Hosted Supabase changes completed

- Project `dnauaplmyccplqxfjzur` remains `ACTIVE_HEALTHY` (Postgres 17.11).
- Existing Platform Owner identity remains unchanged and active.
- Additive migration `0016_platform_owner_account_lifecycle` was applied successfully. It adds a global account status gate (`active`, `suspended`, `deleted`) and an audited Platform Owner RPC.
- `app_private.is_active_user()` now denies suspended/deleted accounts immediately at the database/RLS layer.
- Final account deletion is a retained tombstone: profile UUID and historical foreign-key references remain; the Auth user is banned and its email is changed to a non-deliverable tombstone address. Profile PII is removed from the live profile; future profile audit snapshots redact email, phone and full name.
- Edge Function `invitation-email` is ACTIVE v5. Its incorrect platform-only permission pre-check was removed; PostgreSQL invitation RPCs remain the authority for Platform Owner / Director / Admin role and institution rules. Delivery remains Supabase Auth `inviteUserByEmail()`; no external SMTP provider was added.
- Edge Function `account-management` is ACTIVE v1 with JWT verification enabled. It performs Auth ban/unban and calls the audited database RPC.
- `invitation-expiry` v2 and `membership-decision` v2 remain ACTIVE.
- Read-only post-migration verification confirmed: Platform Owner context active, all six owned institutions returned, account lifecycle columns present, authenticated EXECUTE granted, anon EXECUTE denied, and owner profile status remains active. No institution, membership, student, result, attendance, session, notebook or invitation rows were inserted/deleted during verification.

## Frontend changes in this source package

- Added a persistent Platform Owner institution selector in the top bar; selecting an institution opens its Students page.
- Added direct “Open institution” actions to the Platform Owner institution directory.
- Added account management controls in Settings: suspend, restore, and final-delete tombstone. The current Platform Owner cannot suspend/delete itself.
- Suspended/deleted accounts receive a distinct access-denied screen; deleted identity email is not shown in app state.
- The institution and account views consume the database-authoritative context and RLS-visible data; no local demo fallback is introduced.

## Verification status

- `node scripts/verify-static.mjs`: 44 passed, 0 failed, 1 skipped.
- `node supabase/tests/run-static-checks.mjs`: 244 passed, 0 failed (includes migration 0016 and account lifecycle checks).
- `npm test`: 119 tests passed; 5 test files failed to load because `jszip` and `@supabase/supabase-js` dependencies are not installed in this environment.
- `npm ci --no-audit --no-fund` timed out while attempting to reach the package registry. Therefore a fresh Vite production build and browser/mobile runtime tests could not be run here. No `dist/` output is claimed.

## Safety boundary

- No Cloudflare deployment, DNS update, GitHub push, or secret change was performed.
- No Auth user was suspended, restored, or deleted during verification.
- No business data was deleted or modified.
- The updated ZIP is a source package, not a compiled production release. Run `npm ci`, `npm test`, `npm run verify:static`, `npm run test:supabase`, `npm run build`, then desktop/mobile acceptance tests before production deployment.
