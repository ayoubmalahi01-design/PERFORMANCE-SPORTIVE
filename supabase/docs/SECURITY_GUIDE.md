# Security guide

Status: **local design review only — no live RLS/Auth/Storage test executed**

## 1. Boundaries

- Institution isolation is enforced by RLS predicates and SECURITY DEFINER
  helpers, not by hiding buttons in the UI.
- Client roles have broad default privileges revoked; access is granted per
  table and per operation. No `FOR ALL` policy and no RLS disabling exists. The internal
  `app_private.role_permissions` catalog intentionally has RLS with no client
  policy; SECURITY DEFINER helpers read it.
- `profiles` has no `institution_id`; membership is per institution through
  `institution_memberships`. A platform supervisor has no broad automatic data
  access; scope is limited to explicit `supervisor_institution_access` grants or
  immutable creator-derived access to institutions they created.
- Pending/rejected memberships fail closed in both helpers and policies.

## 2. Sensitive tables

| Surface | Rule |
|---|---|
| `coach_notebook` | owner-only SELECT/INSERT/UPDATE/DELETE (`owner_id = auth.uid()`); excluded from audit capture so private text never reaches logs |
| `results`, `result_status_history` | scoped to active members; status-only rows carry no raw/score; history is append-only |
| `sur20_barmes`, `legacy_barmes` | scoped reads; active/archived versions cannot be silently changed; historical results keep their own BARÈME snapshot |
| `audit_log` | append-only, scoped reads only, no client write policy; supervisor path is redacted metadata via RPC |
| `invitations` | token hash column revoked from client SELECT; email identity and confirmation checked at acceptance |
| Storage buckets | both private, institution UUID path prefix, no public read, no program DELETE policy |

## 3. SECURITY DEFINER hygiene

Authorization helpers pin `search_path = ''`, use fully qualified names and fail
closed. Sensitive multi-table operations (invitation lifecycle, membership
decision, permanent deletion, supervisor audit) go through audited RPCs rather
than broad client grants.

## 4. Secrets

- No real anon key, service-role key or `sb_secret_*` exists in the application,
  this package or the ZIP.
- `.env` is excluded from the ZIP; only `.env.example` with placeholders ships.
- No secret is embedded in Edge Function source or docs.

## 5. Known limits

Live penetration-style checks were not possible: no disposable local
PostgreSQL/Supabase runtime was authorised or found. Cross-institution denial,
JWT-based RLS behavior, Auth flows and Storage policy behavior still require the
validation plan in `VALIDATION.md` after owner approval.
