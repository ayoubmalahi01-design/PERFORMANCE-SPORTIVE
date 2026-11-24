# Architecture

Status: local preparation design. Nothing in this document describes a deployed
or remotely verified system.

## 1. Design principles

1. **Institution isolation is enforced at the database boundary.** Browser-side
   permission checks in `application/src/lib/permissions.js` remain the model
   source, but RLS and SECURITY DEFINER helpers are the authoritative boundary.
2. **No broad grants.** No `FOR ALL` policies, no client audit writes, no direct
   invitation/membership writes, and no result DELETE policy.
3. **Fail closed.** Missing auth context, pending/rejected membership, missing
   explicit supervisor grant, or missing institution scope leads to denial.
4. **Retention by design.** Status changes, cancellations, archiving, and
   "permanent" configuration deletion never erase historical records or audit.
5. **Historical scores are frozen.** Results carry their BARÈME system, version,
   gender and snapshot. A newer BARÈME cannot silently rewrite an old score.
6. **Separation of prepared and running code.** The new frontend integration is
   added as new files only; the running localStorage application is unchanged.

## 2. Schemas

| Schema | Purpose | Client privileges |
|---|---|---|
| `public` | Application tables, enums, audit and archives | `USAGE`; per-table SELECT/INSERT/UPDATE/DELETE only where required |
| `app` | SECURITY DEFINER RPC entry points | `USAGE` + `EXECUTE` on approved functions for `authenticated` |
| `app_private` | Authorization helpers and permission catalog | No table privileges; `authenticated` gets only USAGE + EXECUTE on named RLS helpers |
| `extensions` | `pgcrypto` functions | Used by SECURITY DEFINER code for random tokens and SHA-256 |
| `storage` | Supabase Storage buckets/objects | Seven policies in `0011` only |

`app_private` helpers are owned by the migrating role and use empty
`search_path`, preventing client-controlled search-path resolution.

## 3. Identity and tenancy

- `auth.users` remains the authentication source.
- `public.profiles` holds one row per Auth user with immutable global role and
  optional legacy normalization metadata and `platform_role` (supervisor only). It intentionally **does not** contain
  `institution_id`.
- `public.institution_memberships` holds the institution-specific status:
  `pending`, `active`, or `rejected`.
- A director/admin/coach can access only the institution attached to their
  active membership.
- A supervisor is platform-level. Access is limited to an explicit
  `supervisor_institution_access` grant or an institution whose immutable
  `created_by` is that supervisor; there is no access to unrelated institutions.
- `app.my_context()` returns role, active flag, accessible institution IDs and
  effective permissions. This replaces the old `profiles.institution_id` helper.

## 4. Authorization flow

```text
Supabase Auth JWT
  -> auth.uid()
  -> profiles.platform_role + institution_memberships.role/status + supervisor grants
  -> app_private.is_active_user()
  -> app_private.has_permission(<action>, <institution_id>)
  -> app_private.can_access_institution(<uuid>)
  -> RLS policy or SECURITY DEFINER RPC
  -> audit trigger / append-only history
```

Pending and rejected memberships do not pass `is_active_user()`. A supervisor without an explicit grant or creator relationship sees no
institutional rows, even though the role is platform-level.

## 5. Direct DML vs RPC

| Path | Used for | Reason |
|---|---|---|
| Direct RLS DML | Simple scoped reads/writes: students, results, attendance, Hooper, measurements, programs, notebook | Policies enforce institution scope and permissions directly |
| SECURITY DEFINER RPC | Invitations, approval/rejection, supervisor grants, status transitions, permanent deletion, BARÈME activation, context | Atomic multi-table transitions, token secrecy, confirmation tokens and archive writes must not be bypassable |
| Triggers | Audit, status history, lineage checks, immutability, append-only guards | Enforced regardless of which authenticated path is used |

## 6. Domain groups

- **Platform identity:** institutions, profiles, memberships, supervisor grants, invitations and events.
- **Institution configuration:** sections, years, test definitions, SUR20 and legacy BARÈME versions, students, notes, cancellations.
- **Records:** results, status history, attendance, sessions, rehab markers, Hooper, measurements.
- **Communication/files:** conversations, participants, messages/read receipts, programs, logo history, private notebook.
- **Audit/retention:** audit log, year/program deletion archives, BARÈME cleanup log.
- **Storage:** private logo and program buckets with institution-prefixed object names.

## 7. Edge Functions

`supabase/functions/` contains locally implemented, non-deployed functions:

- `invitation-email`: verifies the caller JWT, creates/rotates the audited
  invitation (7-day application validity) and calls
  `auth.admin.inviteUserByEmail()` through Supabase Auth. No external SMTP provider is configured or added; delivery follows the project's current Supabase Auth settings and limits.
- `invitation-expiry`: supervisor-triggered `app.expire_invitations()` sweep.
- `membership-decision`: verifies and reports a persisted decision without
  claiming an e-mail was sent (no generic notification provider exists).

Shared helpers keep the service-role key server-only and fail closed. No live
client credentials are stored in this repository; the browser connects only
when the owner supplies the Supabase URL and publishable/anon key as build
environment variables.

## 8. Local-only boundary

This source design was compared with the hosted project through read-only
catalog inspection. Hosted additive migrations 0012–0014 were then applied and
catalog-verified. No live two-user/two-institution behavior test was performed;
see `docs/TESTING.md` and `docs/RISK_RECHECK.md`.
