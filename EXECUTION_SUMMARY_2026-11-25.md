# PERFORMANCE SPORTIVE — execution summary (25 November 2026)

## Hosted Supabase

- Applied additive migration `0016_platform_owner_account_lifecycle` to project `dnauaplmyccplqxfjzur`.
- Verified Platform Owner remains `active`; `app.my_context()` returns all six owned institutions.
- Verified lifecycle columns exist, `authenticated` can execute `app.set_account_status`, and `anon` cannot.
- Deployed `invitation-email` v5. The platform-only invitation pre-check is removed; PostgreSQL RPCs enforce the Platform Owner / Director / Admin invitation matrix.
- Deployed `account-management` v1 with JWT verification. It bans/restores Auth users and calls the audited account-status RPC.
- No actual member account was suspended, restored or deleted; no invitation was sent; no business records were modified.

## Frontend source

- Added global institution selector in the top bar and direct institution-entry actions on the Platform Owner dashboard.
- Added Platform Owner account controls: suspend, restore, final-delete tombstone.
- Added disabled-account messaging and profile tombstone display handling.
- Invitation form remains institution-scoped and uses Supabase Auth email delivery; no external SMTP provider.

## Checks

- Static application verification: 44 passed, 0 failed, 1 skipped.
- Supabase source static verification: 244 passed, 0 failed.
- Unit tests: 119 passed; 5 test files failed to load because dependencies `jszip` and `@supabase/supabase-js` were unavailable.
- `npm ci --no-audit --no-fund` timed out reaching the package registry. No fresh Vite build or `dist/` output was generated.
- No Cloudflare deployment or GitHub push was performed.

This archive is the updated source package, not a production build. Complete dependency installation, the full test suite, Vite build, and browser/mobile acceptance tests before production deployment.
