# Build and production status — 25 November 2026 (local audit re-run)

## Source and workspace

- Source archive: `PERFORMANCE-SPORTIVE-UPDATED-SOURCE-2026-11-25.zip`.
- Audit workspace: `PERFORMANCE-SPORTIVE-FULL-AUDIT-REPAIR/PERFORMANCE-SPORTIVE`.
- This workspace is an independent copy. The original source archive and the existing project folders were not modified.

## Hosted Supabase changes recorded before this audit

These facts come from the project's own recorded history. This audit did not connect to the hosted project, execute SQL, or re-verify the hosted state.

- Project `dnauaplmyccplqxfjzur` is recorded as `ACTIVE_HEALTHY` (Postgres 17.11).
- The existing Platform Owner identity is recorded as unchanged and active.
- Additive migrations `0013`–`0016` are recorded as applied.
- `0016_platform_owner_account_lifecycle` adds a global account status gate (`active`, `suspended`, `deleted`) and an audited Platform Owner RPC.
- `app_private.is_active_user()` denies suspended/deleted accounts immediately at the database/RLS layer.
- Final account deletion is a retained tombstone: profile UUID and historical foreign-key references remain; the Auth user is banned and its email is changed to a non-deliverable tombstone address. Profile PII is removed from the live profile; future profile audit snapshots redact email, phone and full name.
- Edge Function `invitation-email` is recorded as ACTIVE v5. Its incorrect platform-only permission pre-check was removed; PostgreSQL invitation RPCs remain the authority for Platform Owner / Director / Admin role and institution rules. Delivery remains Supabase Auth `inviteUserByEmail()`; no external SMTP provider was added.
- Edge Function `account-management` is recorded as ACTIVE v1 with JWT verification enabled. It performs Auth ban/unban and calls the audited database RPC.
- `invitation-expiry` v2 and `membership-decision` v2 are recorded as ACTIVE.

## Frontend changes present in this source

- Persistent Platform Owner institution selector in the top bar; selecting an institution opens its Students page.
- Direct “Open institution” actions on the Platform Owner institution directory.
- Account management controls in Settings: suspend, restore, and final-delete tombstone. The current Platform Owner cannot suspend/delete itself.
- Suspended/deleted accounts receive a distinct access-denied screen; deleted identity email is not shown in app state.
- The institution and account views consume the database-authoritative context and RLS-visible data; no local demo fallback is introduced.

## Local verification results (this workspace)

| Command | Result |
|---|---|
| `npm ci` | PASS — 57 packages installed, 58 audited, 0 vulnerabilities |
| `npm test` | PASS — 151 tests passed, 0 failed |
| `npm run verify:static` | PASS — 45 checks passed, 0 failed, 0 skipped |
| `npm run test:supabase` | PASS — 244 checks passed, 0 failed |
| `npm run build` | PASS — Vite 8.3.8, 2,391 modules, 23 files in `dist/` |

### Build output

```text
dist/index.html                     1.14 kB │ gzip:   0.55 kB
dist/assets/index-BroiDmYN.css     23.22 kB │ gzip:   5.36 kB
dist/assets/index-CmvlakOC.js   2,202.58 kB │ gzip: 796.87 kB
```

The only build warning is Vite's chunk-size advisory for the single JavaScript bundle. It is not a build failure.

## Repair applied in this workspace

- `tests/supabase-rpc-schema.test.js`: the expected number of `verify_jwt = true` function entries was corrected from 3 to 4 because `account-management` is now configured. No application behaviour was changed.

## Readiness

- **Production build:** PASS locally.
- **Ready to push to GitHub:** source is internally consistent and builds, but this workspace is not a Git repository and no push was performed. Review `REMAINING_ISSUES.md` and `SUPABASE_PENDING_CHANGES.md` first.
- **Ready to deploy to Cloudflare:** not yet. A production deploy still needs browser/mobile acceptance tests, hosted schema/RLS/Edge runtime verification, and the owner-login issue resolved.
- **Production-ready claim:** no. Local static/unit/build evidence is complete, but live Supabase/Auth/RLS/Storage/Edge behaviour is not verified.

## Safety boundary

- No Cloudflare deployment, DNS update, GitHub push, or secret change was performed.
- No Supabase SQL, migration, Auth, Storage, or Edge Function change was performed.
- No Auth user was suspended, restored, or deleted during verification.
- No business data was deleted or modified.
- No `dist/` output is claimed as a deployed release; it is a local build artifact.
