# PERFORMANCE SPORTIVE — Full source audit and repair report

**Audit date:** 25 November 2026  
**Input archive:** `PERFORMANCE-SPORTIVE-SOURCE-FIXED-2026-11-25.zip`  
**Input SHA-256:** `e09605b6d8b1bb6f5c57d12568a072063debc379220166d712fba89d3b55e786`  
**Scope:** local source archive only. No Supabase, Cloudflare, GitHub, Auth, Storage, DNS, or user data was changed.

## 1. Archive integrity and structure

- ZIP extraction and CRC check: passed.
- Input archive size: 5,100,190 bytes.
- Input archive entries: 184.
- Source tree includes React/Vite UI, 20 page modules, domain and calculation services, Supabase client/repositories, 12 numbered migrations, 3 SQL patch files, Edge Functions, static validators, and unit tests.
- No `dist/` build output or installed `node_modules/` was present.
- No `.env` file was present; `.env.example` contains placeholders only.

## 2. Repairs applied to this working copy

### 2.1 Desktop UI scale

The previous desktop rule set `body { font-size: 14px }`, but most component sizes use `rem`, which is based on the `html` root size. The root remained at the browser default 16px, so the supposed desktop reduction did not scale most headings, controls, and cards.

**Repair:** desktop breakpoint (`min-width: 1025px`) now sets `html { font-size: 14px }`, reduces sidebar width to 232px, and tightens selected content/grid spacing. Tablet and phone breakpoints were left intact.

### 2.2 Supervisor invitation institution selector

The invitation dropdown used `(db.institutions || [])` instead of the authorized `visibleInstitutions` collection already derived from the supervisor's database-authoritative access context. It could therefore omit institutions that were available to the supervisor through `app.my_context()`.

**Repair:** the selector now renders `visibleInstitutions`, includes each institution code beside its name, selects a valid available institution when the list loads, and selects a newly-created institution after its snapshot refresh. Successful invitations clear the name/email fields but retain the selected institution.

### 2.3 Permanent deletion lifecycle — years and programs

The UI/domain layer removed archived years/programs from the local snapshot, but the Supabase persistence adapter marked both tables non-deletable and did not route the action through the audited SQL RPCs. The UI could consequently report a persistence error even though `app.permanently_delete_year()` and `app.permanently_delete_program()` existed.

**Repair:** repository methods now call the existing schema-scoped RPCs. The adapter routes year deletion requests through `app.request_year_deletion()` and confirmed permanent year/program deletions through their corresponding RPCs, then reloads the authoritative snapshot. No SQL migration was added or executed.

The year workflow was also aligned with the SQL rules:
- an active, non-archived year cannot be requested for deletion;
- permanent deletion is available only after the year is archived and deletion is pending;
- the local domain function enforces the same archived/pending preconditions as PostgreSQL.

### 2.4 Rehabilitation follow-up action

The attendance page displayed the rehabilitation marker but did not provide the coach action to record that the case had been handled. The domain helper and secured SQL RPC already existed, but the Supabase adapter was not routing new records through that RPC.

**Repair:** the attendance page now exposes a role-gated “mark handled” action per student, displays the handled state, and records the action through `app.mark_rehab_handled()` in Supabase mode. Local handling is idempotent for the same student/trigger date. Added Arabic, French and English labels and a regression test. No migration or remote data change was made.

### 2.5 Mobile navigation and PWA update delivery

The source navigation drawer is rendered synchronously; there is no loading state in the drawer component itself. The reported stuck-loading behavior therefore could not be reproduced from source inspection alone.

**Repair:** the hamburger control now exposes `aria-expanded` and `aria-controls`, and the sidebar has the matching stable ID. The service-worker cache version was advanced from v3 to v4 so an installed client can retire the previous cache and receive the repaired frontend after deployment/update.

**Not yet proven:** the drawer must still be tested on the actual installed phone app and a mobile browser. This source-only check cannot prove that the deployed Worker or installed PWA has received the update.

### 2.6 Regression protection

Added `tests/ui-regressions.test.js` to guard the desktop root scaling, supervisor institution source/selection, mobile drawer accessibility, RPC-backed deletion, and service-worker cache version. Updated the Supabase static validator's expected RPC call count to reflect the three newly wired existing RPCs. Updated year deletion tests to reflect the database's archived/closed and pending-request requirements.

## 3. Verification results after repairs

| Check | Result |
|---|---:|
| General static validator | 44 passed, 0 failed, 1 skipped (45 checks) |
| Supabase static validator | 227 passed, 0 failed |
| Dependency-free automated test subset | 110 passed, 0 failed |
| Full `npm test` | 119 passed, 5 failed to load/execute because required packages are missing |
| Service worker syntax | passed (`node --check public/sw.js`) |
| Production Vite build | blocked: `vite: not found` |

The five full-suite failures are dependency-resolution failures involving `jszip` and `@supabase/supabase-js`; they are not recorded as passing tests. `npm ci --offline` failed because the Vite package was not cached, and the online install attempt timed out. Consequently, no fresh `dist/` or production build was generated.

## 4. Remaining functional gaps found in the source

These are not safe to silently invent or claim as repaired:

1. **Test catalog is hard-coded to four keys:** `hold`, `forearm`, `abs`, `navette`. The UI can enable/disable existing tests but cannot add a new test. The SQL `test_definitions` constraint also permits only those four keys. The requested `pompe` and `perfix` tests are not present. Supporting new/custom tests requires a deliberate domain model, scoring/unit definitions, report/analysis handling, and a reviewed additive migration. No scientific protocol or BARÈME values were invented.
2. **Live runtime validation remains outstanding:** real JWT-based two-institution RLS isolation, coach notebook ownership, invitation delivery through Supabase Auth, approval/rejection, Storage signed URLs, Edge Function deployment/CORS, and cron execution were not tested in this source-only repair.
3. **PWA/mobile menu runtime:** no browser automation package or installed test browser session was available for the app itself. A real-device acceptance pass is still required.
4. **Historical documentation:** the ZIP contains earlier reports with older status statements. They should be treated as historical evidence; this report is the authoritative result for this audit/working copy.

## 5. Safety and deployment boundary

- No SQL was run and no Supabase migration was applied.
- No remote institution, membership, student, result, attendance, invitation, audit, or Storage row/object was changed.
- No real invitation email was sent.
- No external SMTP provider was configured or introduced. The source invitation function uses Supabase Auth `inviteUserByEmail()`.
- No Cloudflare deployment, DNS change, secret update, GitHub push, or production release was performed.
- The ZIP produced from this work is a **repaired source archive**, not a compiled production bundle. Do not deploy it as-is until dependencies are installed, the full suite passes, `npm run build` succeeds, and the browser/device and remote integration checks are completed.

## 6. Recommended next gate

On a network-enabled development machine, run:

```bash
npm ci
npm test
npm run verify:static
npm run test:supabase
npm run build
```

Then test desktop at common widths (1280, 1366, 1440, 1920), mobile at 360/390/412px in RTL and LTR, and the installed PWA after the service-worker v4 update. Only after those pass should the remaining test-catalog and rehabilitation UI requirements be designed and migrated.

## 7. Platform Owner role update (local package)

- The only Platform Owner identity is `ayoubmalleh772@gmail.com` with the existing profile UUID `beb2a281-9927-4de3-a791-5d734efe84c4`.
- The user-facing role is `platform_owner`; the old `supervisor` role is removed from the application role catalog and invitation choices.
- Migrations `0013` and `0014` add the enum value and migrate the exact owner profile. The old enum label and SQL function/table names remain only as an internal compatibility sentinel for existing RLS/RPC logic.
- Migration `0014` clears legacy platform-role assignment from any other profile and adds a constraint binding `platform_owner` to the exact UUID and email.
- The owner dashboard reports platform metadata only; it does not read student records, results, attendance, conversations or private coach notebooks without an explicit institution grant.
- These migrations are prepared only; they have not been executed against Supabase.

## 8. Final verification update after Platform Owner implementation

- General static validator: 44 passed, 0 failed, 1 skipped (45 checks).
- Supabase static validator: 234 passed, 0 failed.
- Dependency-free application regression selection: 110 passed, 0 failed.
- Full `npm test`: 119 passed; 5 test files could not load because required packages were unavailable in this environment.
- JavaScript `.js`/`.mjs` and service-worker syntax checks passed.
- `npm ci` could not complete because npm registry DNS resolution failed (`EAI_AGAIN`). No fresh Vite build or updated `dist/` was produced. See `BUILD_STATUS.md`.


## 7. Hosted follow-up implementation (25 November 2026)

The follow-up execution added hosted migration 0016 (`platform_owner_account_lifecycle`) and deployed `invitation-email` v5 plus `account-management` v1. The new migration adds a central account status gate and an audited Platform Owner RPC. Suspended/deleted accounts fail `app_private.is_active_user()`; final deletion is a retained profile tombstone so historical UUID foreign keys, results, attendance, sessions, coach notebook ownership and audit references are not cascaded away. The Auth user is banned; final deletion also moves its Auth email to a non-deliverable tombstone address and removes profile email/phone/name from the live profile.

The invitation Edge Function no longer requires the platform-only invitation permission before invoking PostgreSQL. `create_invitation`, `resend_invitation` and `cancel_invitation` remain the authoritative role/institution checks, allowing the intended Platform Owner / Director / Admin invitation matrix. Supabase Auth `inviteUserByEmail()` remains the delivery mechanism; no external SMTP provider was introduced.

The matching frontend source adds a Platform Owner institution switcher, direct institution entry from the Platform Owner dashboard, account suspend/restore/final-delete controls, and suspended/deleted login-state messaging. These source changes are packaged in the updated ZIP; a production build and real-user end-to-end verification still need to be completed before release.
