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
  optional legacy normalization metadata. It intentionally **does not** contain
  `institution_id`.
- `public.institution_memberships` holds the institution-specific status:
  `pending`, `active`, or `rejected`.
- A director/admin/coach can access only the institution attached to their
  active membership.
- A supervisor is platform-level and has **no** automatic institution access.
  Each allowed institution must appear in `supervisor_institution_access`.
- `app.my_context()` returns role, active flag, accessible institution IDs and
  effective permissions. This replaces the old `profiles.institution_id` helper.

## 4. Authorization flow

```text
Supabase Auth JWT
  -> auth.uid()
  -> profiles.role + institution_memberships.status / supervisor grants
  -> app_private.is_active_user()
  -> app_private.has_permission(<action>)
  -> app_private.can_access_institution(<uuid>)
  -> RLS policy or SECURITY DEFINER RPC
  -> audit trigger / append-only history
```

Pending and rejected memberships do not pass `is_active_user()`. A supervisor
without an explicit grant sees no institutional rows, even though the role is a
platform role.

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
  `auth.admin.inviteUserByEmail()` using the project's existing SMTP.
- `invitation-expiry`: supervisor-triggered `app.expire_invitations()` sweep.
- `membership-decision`: verifies and reports a persisted decision without
  claiming an e-mail was sent (no generic notification provider exists).

Shared helpers keep the service-role key server-only and fail closed. Nothing
is wired to a remote project, key or domain in this local mission.

## 8. Local-only boundary

This design is local evidence only. No remote operation or live verification has
occurred; see `docs/TESTING.md` and `docs/RISK_RECHECK.md`.
