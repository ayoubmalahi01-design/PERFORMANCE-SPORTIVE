# LOCAL PREPARATION ADDENDUM — 2026-11-22

Workspace: `C:\Users\Admin\Documents\PERFORMANCE-SPORTIVE-MASTER`
Classification: **LOCAL PREPARATION ONLY — NOT EXECUTED, NOT DEPLOYED, NOT REMOTELY VERIFIED**

This addendum finalises local preparation for the approved 2026-11-22
requirements. It records the current state honestly; it does not overwrite the
evidence in earlier reports.

## 1. Authoritative facts and explicit negative statements

- The **running application persists to browser `localStorage`**
  (`ps_master_db_v1`, `ps_master_session`, `ps_lang`). No live Supabase
  persistence or Supabase Auth is active.
- **No SQL has been executed** from `001`, `002`, `003`, `004`, any quarantined
  file, or any other file. All SQL is preparation-only.
- **No remote verification** has been performed: no staging or production
  database was contacted, no RLS/policy test ran, no Auth flow was exercised,
  no catalog diff was captured, and no edge/backend check was made.
- **No email delivery** exists. Invitation tokens are returned once to the
  issuing caller and stored only as SHA-256 hashes.
- **No deployment** to Cloudflare (or anywhere else) was performed. No GitHub,
  remote account, DNS, domain or edge setting was changed.
- No dependency install/update, app build, test suite, SQL execution or
  Auth/Storage/RLS change was part of this preparation pass.
- No `service_role` key or client exists in configuration, SQL or frontend
  source. No key was invented.

## 2. Supabase target reference (preparation only)

- New target reference: `dnauaplmyccplqxfjzur`
- New target URL: `https://dnauaplmyccplqxfjzur.supabase.co`
- `application/.env` and `application/.env.example` use the new URL plus
  placeholder values only; `.env` is **excluded from the final ZIP**.
- The old reference must not appear in any active owned file. The final scan
  found it only in
  `CLEANUP-QUARANTINE/2026-11-21/conflicting-sql-documents/SUPABASE_MIGRATION.sql`
  (two lines). No current `dist` asset contains it. `CLEANUP-QUARANTINE` and
  `dist` are both outside this preparation owner's editable file scope.

## 3. Approved requirement state

### Four roles and legacy normalisation

Official roles are `supervisor`, `director`, `admin` and `coach` (single source
of truth: `application/src/lib/permissions.js`). Legacy `manager` is kept only
as historical metadata and normalises to `director` in the data layer and in
the prepared `ps4_role_normalization` table. It is not selectable.

### Invitations and membership gating

- Matrix: supervisor → director/admin/coach; director → admin/coach;
  admin → coach; coach → nobody.
- Tokens are SHA-256 hashes with TTL, bounded resend, cancellation and a
  single-use redemption guard. The plaintext token is returned once; no email
  is sent.
- Membership states are `pending`, `active` and `rejected`. Pending and
  rejected members receive **no permission at all** (fail-closed in both the
  running permission model and the prepared SQL helpers/policies).
- Accepting an invitation creates a pending membership. Only a platform
  supervisor can approve or reject it (`ps4_review_membership`).

### Privacy, statuses and documented domain rules

- The coach's private notebook remains owner-only: SELECT for its owner only,
  no INSERT/UPDATE/DELETE policy in 003 or 004.
- Coach is read-only on institutional data; its only institutional writes are
  Hooper and attendance.
- Result status is `pending` / `performed` / `exempt` with an append-only status
  history. Pending, exempt and `excluded` results are excluded from averages
  and denominators; they are never coerced to zero.
- BMI classification is for adults only (age 18+). Minors keep the numeric BMI
  with **no classification**.
- Hooper muscle-pain level 7 is documented as **very severe** (`شديد جداً`);
  no descriptions for other levels were invented.
- The Arabic rehabilitation label **`إعادة التأهيل`** is used in the UI: the
  marker remains visible for exactly two attended sessions after five
  consecutive absences, then expires while its historical record is kept.

### Retention

Program replacement/archive, year deletion requests and test cancellation keep
prior rows and audit records. The additive 004 preparation records
deletion-request archives with linked-record counts and audit preservation; it
introduces no hard-delete policy and does not remove storage objects.

## 4. SQL preparation files

- `database/migrations/001_...sql`, `002_...sql` and
  `003_consolidated_supabase_preparation.sql` remain **historical** evidence.
  003 is self-contained and is not rewritten.
- `database/migrations/004_role_invitation_status_retention_addendum.sql` is a
  **new additive** preparation file using `ps4_` objects. It explicitly carries
  the `LOCAL PREPARATION ONLY — NOT EXECUTED` header, stores no key, enables no
  bootstrap, adds no storage policy, and includes a NOT INSTALLED policy
  replacement template rather than falsely claiming that 003 SELECT policies
  were narrowed (PostgreSQL policies combine with OR).
- Details: `database/migrations/004_ROLE_INVITATION_STATUS_RETENTION_NOTES.md`.
- Storage policy count correction: the 003 SQL defines **seven**
  `storage.objects` policies (four logo, three program) and deliberately **no
  training-programs DELETE policy**. The earlier "eight" wording in the 003
  notes was incorrect and is corrected there.
- The gated `ps_bootstrap_institution` RPC remains disabled by default; 004
  does not enable or duplicate it.

## 5. Cloudflare local configuration conflict resolved (no deployment)

- `cloudflare/configuration/wrangler.jsonc` is the **single authoritative**
  local config: name `sport-performance`, compatibility date `2026-11-09`,
  static assets from `./dist`, and no missing worker `main`.
- `cloudflare/configuration/wrangler.toml` is marked **HISTORICAL / DISABLED**.
  Its legacy `sport02` name, `src/worker.js` entry and old compatibility date
  are fully commented out and cannot be mistaken for active config.
- No deployment, preview publication or remote Cloudflare change was made.

## 6. Older reports remain historical

The following records are retained unchanged as evidence of their own
sessions; they are **not** rewritten by this addendum and do not describe the
2026-11-22 preparation state:

- `IMPLEMENTATION_FINAL_REPORT_2026-11-21.md` — final evidence for the
  2026-11-21 audit remediation session (24 static checks at that time).
- `MASTER_PROJECT_FINAL_STATUS.md` and `MASTER_PROJECT_STATUS.md` — earlier
  status narratives with inherited browser evidence.
- `FINAL_COMPLIANCE_REPORT.md`, the cleanup/quarantine reports and the
  discovery reports — historical source-selection and cleanup evidence.
- `003_CONSOLIDATED_NOTES.md` — historical 003 rationale (corrected only for
  the seven-policy count and given a pointer to 004; its evidence is intact).

Where an old report says "24/24 static checks", read that as its historical
count; the current count is recorded in section 8.

## 7. Remote items still unverified

None of the following was performed; all require a disposable owner-authorised
Supabase project and explicit approval:

1. SQL parse/execution, idempotency and catalog diffs for 003 and 004.
2. RLS isolation with two institutions, including coach read-only behaviour,
   owner-only notebook, supervisor explicit access and redacted audit.
3. Supabase Auth sign-up/invite redemption, TTL expiry, resend rotation,
   cancellation, single-use and supervisor-only approve/reject.
4. Result-status transitions, append-only history and denominator exclusion
   with live data.
5. Deletion archives, no-hard-delete triggers and audit preservation under a
   privileged staging attempt.
6. Private storage policies (seven in SQL) and actual object access paths.
7. Edge headers/CORS/CSP, backup/recovery, monitoring and email delivery
   (not implemented).
8. Any Cloudflare deployment or remote account change (not performed).

## 8. Static verification

Command (from `application/`):

```cmd
cmd.exe /c node scripts/verify-static.mjs
```

Result of the final run:

```json
{
  "checks": 39,
  "passed": 39,
  "failed": 0,
  "skipped": 0,
  "failures": []
}
```

`passed` excludes skipped checks. The external original-icon path exists on this
workstation, so that check ran and passed; `skipped` is therefore `0`. The
verifier still reports that check as `skipped` (N/A, not a failure) on machines
where the machine-specific path is absent. In-package icon hashes and
served/archived byte identity remain mandatory in every environment.

The verifier is read-only: no writes, no network calls, no SQL. It keeps the
original 24 checks and adds checks for the new reference, placeholders, 004
objects, role/permission markers, result-status/BMI/Hooper/retention markers,
single active Cloudflare config, documentation markers and absence of
service-role strings in frontend source.

## 9. Final packaging exclusions

Exclude from the final ZIP:

- `application/node_modules`
- `application/.env`
- `CLEANUP-QUARANTINE` (entire directory, untouched)
- caches: `.cache`, `node_modules/.vite`, `*.tmp`, and any tool/browser cache

Keep `package.json`, `package-lock.json`, source, public assets, scripts,
database preparation files, cloudflare configuration and documentation.
