# Decisions requiring owner approval

Nothing in this list was silently implemented. Work outside these items
continued normally.

| # | Item | Why it is open | What is needed from the owner |
|---|---|---|---|
| 1 | OBER test | No authoritative scientific protocol or source was found in the code, reports or references available locally. Several similarly named versions may exist. | Provide the approved protocol/source, or confirm that OBER stays out of scope. No protocol was invented or attributed. |
| 2 | Supabase live connection | Remote SQL/Auth/RLS/Storage operations are outside this mandate. | Authorise a disposable local or remote environment and a separate verification window. |
| 3 | Invitation email delivery | Implemented locally with Supabase Auth `inviteUserByEmail()`; no Resend/Brevo or external SMTP provider is configured or added. Delivery depends on the existing Supabase Auth email settings and limits. | Authorise deployment, set `APP_URL`/`ALLOWED_ORIGINS` secrets and verify one real Supabase Auth invite within current delivery limits. |
| 4 | Invitation expiry scheduler | Implemented locally as a supervisor-triggered Edge Function; redemption independently rejects expired tokens. | Approve a recurring scheduler or accept on-demand expiry. |
| 5 | Searchable PDF text layer | Implemented locally with embedded Cairo TTFs, bidi/Arabic shaping and ToUnicode maps; no raster XObjects. | Verify rendering/search on desktop and mobile after deployment. |
| 6 | Storage byte deletion after permanent program deletion | Metadata retention is implemented; deleting private bytes is destructive. | Decide whether byte deletion is required and under what approval. |
| 7 | Restore workflow for permanently deleted years/programs | Metadata archives exist, no restore RPC/UI. | Approve a restore contract before implementation. |
| 8 | Frontend persistence switch to Supabase | Wired locally at the `AppContext` persistence boundary with RLS-scoped repositories; no localStorage writes in Supabase mode. | Authorise deployment and live verification of a configured environment. |
| 9 | Server-side export RPC | Exports currently use scoped SELECT plus client builders with `assertExport()`. | Approve an export contract if server-side generation is required. |
| 10 | Production readiness sign-off | Live integration, RLS/Auth/Storage tests and deployment checks were not performed. | Review this package and authorise the remaining validation/deployment steps. |

The prepared schema also contains the earlier unresolved operational items
recorded in `UNRESOLVED_DECISIONS.md`; those remain unchanged.
