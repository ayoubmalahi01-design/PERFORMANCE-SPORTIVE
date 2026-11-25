# Unresolved decisions

Per the approved policy, unresolved rules are not silently implemented. Each
item below records impact and a safe proposed default for owner review.

| # | Decision / source conflict | Impact | Safe proposed default (not silently applied) |
|---:|---|---|---|
| 1 | Invitation email delivery | Resolved locally: `invitation-email` now calls Supabase Auth `inviteUserByEmail()` through Supabase Auth; no Resend/Brevo or external SMTP provider is configured or added. Delivery remains subject to the current Supabase Auth email settings and limits; deployment and server secrets are still required. | Deploy `invitation-email` with `APP_URL`/`ALLOWED_ORIGINS` secrets and verify one real invite; no new provider or SMTP change |
| 2 | Invitation expiry scheduling | Resolved locally: `app.expire_invitations()` logs `expired` events and the `invitation-expiry` Edge Function exposes a supervisor-triggered sweep. Redemption independently rejects `expires_at <= now()`. A recurring scheduler is still not configured. | Keep redemption-time check authoritative; add an owner-approved cron only after deployment |
| 3 | Storage byte deletion on program permanent deletion | Metadata archive is retained, but bytes remain in private Storage | Current implementation retains bytes; require explicit owner decision before any deletion mechanism |
| 4 | Restoring permanently deleted programs/years | Metadata lineage is preserved but no restore RPC exists | Keep non-restorable; expose archive metadata read-only and document that recovery is metadata-only |
| 5 | Program version browsing/restoration UI | Legacy UI has lineage but no restore/browse workflow | No UI change; new API exposes `programs` rows and lineage for a future authorized UI |
| 6 | Server-side report/export RPC | `reports.export` exists in the permission catalog, but no dedicated export RPC is created | Continue using scoped SELECT plus client builders until an export contract is approved; do not grant broad reads |
| 7 | Result status vs formal director-only test cancellation | `exempt` status and cancellation both affect averages through different fields | Keep both distinct: status is result-level; cancellation is institution/year/test-level and director-only |
| 8 | Bulk status-only partial success | Legacy bulk entry performs individual mutations with per-row failures | Prepared repository does not implement bulk status RPC; require an explicit atomic-vs-partial contract before adding one |
| 9 | BARÈME legacy import/cleanup API | Legacy BARÈME rows are read-only in the new schema; no new import RPC is provided | Continue read-only historical lineage; any cleanup must be an approved audited RPC |
| 10 | Ambiguous BARÈME cleanup scope | Cleanup log exists; only active nonarchived versions should be cleaned | Current design never alters archived versions or historical results; keep that invariant |
| 11 | Rehabilitation handled marker UI | Legacy UI does not call `markRehabHandled`; new DB RPC exists but is unwired | Keep RPC available; UI wiring is a separate authorized change |
| 12 | Attendance reason qualification for rehab trigger | Source says five consecutive absences; not explicit whether reason changes the count | Current design counts absence records only; any reason-based exception requires owner decision |
| 13 | Hooper/measurements page institution/year fields | Some legacy pages omit explicit year while StudentDetail includes it | New writes require explicit institution/year lineage; UI adaptation needs separate approval |
| 14 | BulkEntry local year resync | Legacy local year can drift from global active year | New writes require an explicit training-year UUID; no silent fallback |
| 15 | Supervisor reports without explicit grant | Supervisor has `reports.view` but no broad automatic institution data | Fail closed with empty scope except explicit grants or creator-derived institution scope |
| 16 | Non-supervisor audit payload redaction | Legacy supervisor audit is redacted; ordinary institution audit may include old/new payloads | Institution audit is scoped to active institution roles with `audit.read`, including coaches; platform supervisor audit remains metadata-only |
| 17 | Session attribution for alternate coaches | Legacy sessions always attribute current user | Keep `coach_id`/`coach_name` truthful from authenticated actor; alternate attribution needs an authorized workflow |
| 18 | Backup/recovery and monitoring | No remote mutations or account-setting changes were performed; read-only catalog inspection only | Define owner-owned runbook before deployment; no configuration invented here |
| 19 | Edge CORS/CSP and headers | Functions now send `no-store`, restrictive CORS from `APP_URL`/`ALLOWED_ORIGINS` and JWT verification; nothing is deployed | Confirm the allowlist and CSP with the owner at deployment time before enabling public endpoints |
| 20 | Production-readiness claim | Live SQL/RLS/Auth/Storage tests are unavailable | Do not claim production-ready; record limitations in final report |

No item above was resolved by changing the running application or by contacting a
remote service.
