# RLS and permissions matrix

Derived from `application/src/lib/permissions.js`, `0011_storage_and_seeds.sql`,
`0009_rls_policies.sql`, and `0010_rpc_and_privileges.sql`. Not live-verified.

## 1. Effective permission catalog

| Permission | supervisor | director | admin | coach |
|---|:--:|:--:|:--:|:--:|
| `platform.institutions.write` | ✓ | — | — | — |
| `platform.users.write` | ✓ | — | — | — |
| `platform.invitations.write` | ✓ | — | — | — |
| `platform.audit.read` | ✓ | — | — | — |
| `institutions.write` | — | ✓ | — | — |
| `years.write` | — | ✓ | — | — |
| `years.view` | ✓ | ✓ | ✓ | ✓ |
| `tests.cancel` | — | ✓ | — | — |
| `students.write` | — | ✓ | ✓ | — |
| `students.delete` | — | ✓ | ✓ | — |
| `sections.write` | — | ✓ | ✓ | — |
| `attendance.write` | — | ✓ | ✓ | ✓ |
| `sessions.write` | — | ✓ | ✓ | — |
| `tests.write` | — | ✓ | ✓ | — |
| `barme.write` | — | ✓ | ✓ | — |
| `results.write` | — | ✓ | ✓ | — |
| `bulk.write` | — | ✓ | ✓ | — |
| `hooper.write` | — | ✓ | ✓ | ✓ |
| `measurements.write` | — | ✓ | ✓ | — |
| `programs.write` | ✓ | ✓ | ✓ | — |
| `notes.write` | — | ✓ | ✓ | — |
| `conversations.write` | — | ✓ | ✓ | — |
| `reports.view` | ✓ | ✓ | ✓ | ✓ |
| `reports.export` | — | ✓ | ✓ | — |
| `users.write` | — | ✓ | ✓ | — |
| `invitations.write` | — | ✓ | ✓ | — |
| `notebook.write` | — | — | — | ✓ |

Notes:
- `manager` is not a role. It is normalized to `director` and recorded as legacy metadata.
- Pending/rejected memberships have no effective permissions, even if a global role exists.
- `students.delete` remains in the translated catalog for compatibility with the
  legacy permission names, but no direct DELETE route is granted: students are
  archived with `status='archived'`.
- `reports.export` is a catalog permission; server-side export RPCs are not part
  of this local implementation. See `UNRESOLVED_DECISIONS.md`.

## 2. Institution access

| Actor | Rule |
|---|---|
| director / admin / coach | Exactly one active membership institution; all scoped reads/writes use that institution. |
| supervisor | Platform role only. Access requires an explicit row in `supervisor_institution_access`. No row means no institution data. |
| pending / rejected | Denied by `app_private.is_active_user()` regardless of role. |
| unauthenticated (`anon`) | No schema/table/function grants in this implementation. |

## 3. Table operation policy summary

| Table family | SELECT | INSERT | UPDATE | DELETE |
|---|---|---|---|---|
| institutions | active role; supervisor or scoped | platform institutions write | platform institutions write | none |
| profiles | self, supervisor, or scoped institution users with `users.write` | RPC only | RPC only | none |
| memberships | self, supervisor, or scoped `users.write` | RPC only | RPC only | none |
| supervisor grants | self/supervisor or scoped `users.write` | supervisor RPC | none | supervisor RPC |
| invitations/events | supervisor, inviter, or scoped `invitations.write` | RPC only | RPC only | none |
| sections/years/tests/BARÈME/students/notes/cancellations | scoped | per-action permission + scope | per-action permission + scope | limited: sections/notes/cancellations only; students archive via UPDATE; years/BARÈME removal RPC-only/none |
| results | scoped | `results.write` + scope | `results.write` + scope | **none** |
| result history | scoped | append-only trigger | none | none |
| attendance | scoped | `attendance.write` + scope | `attendance.write` + scope | none |
| sessions | scoped | `sessions.write` + scope | none | none |
| rehab markers | scoped | `attendance.write` + scope | none | none |
| Hooper | scoped | `hooper.write` + scope | `hooper.write` + scope | none |
| measurements | scoped | `measurements.write` + scope | `measurements.write` + scope | none |
| conversations/messages | scoped **and participant-only** | scoped + participant/sender rules | none | none |
| programs | scoped | `programs.write` + scope | `programs.write` + scope | none |
| coach notebook | **owner only** | **owner only** | **owner only** | **owner only** |
| audit and archives | scoped non-supervisor, non-coach roles; supervisor only via redacted `app.supervisor_audit()` | trigger/RPC only | none | none |

## 4. Storage policies

Two private buckets with object path `<institution_uuid>/<filename>`:

| Bucket | SELECT | INSERT | UPDATE | DELETE |
|---|---|:--:|:--:|:--:|
| `institution-logos` | scoped | `institutions.write` + scoped | `institutions.write` + scoped | `institutions.write` + scoped |
| `training-programs` | scoped | `programs.write` + scoped | `programs.write` + scoped | **no client policy** |

Exactly seven object policies are defined. Storage byte deletion is intentionally
not exposed to clients.

## 5. RPC-only workflows

`app.create_invitation`, `app.accept_invitation`, `app.resend_invitation`,
`app.cancel_invitation`, `app.approve_membership`, `app.reject_membership`,
`app.grant_supervisor_access`, `app.revoke_supervisor_access`,
`app.set_result_status`, `app.mark_rehab_handled`, `app.activate_sur20_barme`,
`app.request_year_deletion`, `app.permanently_delete_year`,
`app.permanently_delete_program`, and `app.supervisor_audit` are the intended
write entry points. Each checks role, active membership and institution scope
before mutating data.

## Platform Owner account lifecycle (migration 0016)

- Only the fixed Platform Owner identity may call `app.set_account_status`.
- `active`, `suspended`, and `deleted` are global profile lifecycle states; they are separate from institution membership approval (`pending`, `active`, `rejected`).
- `app_private.is_active_user()` requires `profiles.account_status = 'active'`, so suspension/deletion immediately closes RLS and RPC access across institutions.
- Auth suspension/restoration and final-delete banning are performed only by the server-side `account-management` Edge Function. The service-role key is never sent to the browser.
- Final deletion is a tombstone, not a SQL DELETE: the profile/Auth UUID and FK references are retained so results, attendance, sessions, student notes, coach notebook ownership and audit history are not cascaded away.
