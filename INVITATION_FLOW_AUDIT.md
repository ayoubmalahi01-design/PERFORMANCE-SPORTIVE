# INVITATION_FLOW_AUDIT

## Scope
Audited invitation creation, resend/cancel, acceptance, approval/rejection, role matrix, institution scoping, and related frontend/server/DB controls.

## Flow Map

1. **UI selection** — `SettingsPage.jsx` invitation form requires name, email, role, and institution for Platform Owner.
2. **Client action** — `AppContext.sendInvitation()` calls `sendInvitationEmail()` in Supabase mode, or local domain `createInvitationDomain()`.
3. **Edge Function** — `supabase/functions/invitation-email/index.ts`:
   - Verifies caller through `userClient(bearer)` + `requireContext()`.
   - Validates email/name/role/institution UUID.
   - Calls audited RPC `app.create_invitation` or `app.resend_invitation` using caller JWT client.
   - Delivers email through Supabase Auth `inviteUserByEmail()` (no external SMTP).
   - On create delivery failure, revokes by calling `app.cancel_invitation`.
4. **DB RPC / RLS / Triggers**
   - `app.create_invitation` (0010): validates role/institution through `app_private.can_invite_role`, validates email/name, blocks active/pending duplicate membership and live duplicate invitation, inserts invitation, logs event, returns token/expiry.
   - `app.resend_invitation` / `app.cancel_invitation` (0015): institution-scope and permission checks; resend rotates token/expiry; cancel revokes token.
   - `app.accept_invitation` (0010): validates token hash/expiry/status, creates/links pending membership as designed.
   - `app.approve_membership` / `app.reject_membership` (0010 + 0015 validation trigger): only fixed Platform Owner identity can approve/reject; email verified required before activation.
5. **Account lifecycle gates** — 0016 `profiles.account_status` and `app_private.is_active_user()` gate active access; suspended/deleted accounts are blocked.

## Role Matrix (Required)

| Current role | Can invite | Enforced where | Result |
|---|---|---|:---:|
| Platform Owner | Director, Admin, Coach | `permissions.canInviteRole`, `app_private.can_invite_role` (SQL), Edge Function input role whitelist | Pass (local/static) |
| Director | Admin, Coach | same | Pass (local/static) |
| Admin | Coach | same | Pass (local/static) |
| Coach | none | same | Pass (local/static) |

Additional checks:
- Platform Owner cannot invite `platform_owner`/`supervisor`; legacy `manager` normalizes to `director`.
- Institution-scoped roles cannot invite into another institution (`mutationInstitutionId`/`assertInstitutionAccess` in local domain, SQL scope checks in RPCs).
- Invitation requires institution; UI select is required and server validates UUID/role.

## Findings
- Invitation flow is structurally sound in code: server-side RPC authorization, token hashing, expiry, resend rotation, delivery-failure cancel, and approval gate.
- Frontend gap fixed: Platform Owner institution selector could be empty due scope mapping; now shows RLS-scoped snapshot institutions and displays load error + retry.
- Edge Function does not use external SMTP; uses Supabase Auth `inviteUserByEmail()`.
- No remote deployment/reconfiguration performed.

## Tests

| Scenario | Coverage | Status |
|---|---|---|
| Platform Owner can invite Director/Admin/Coach | `tests/institution-access-repair.test.js`, `tests/roles-and-invitations.test.js` | Pass (local) |
| Platform Owner cannot invite disallowed role | `tests/institution-access-repair.test.js` | Pass (local) |
| Director sees only authorized institutions; invites Admin/Coach only | `tests/institution-access-repair.test.js` | Pass (local) |
| Admin invites Coach only | `tests/institution-access-repair.test.js` | Pass (local) |
| Coach cannot invite anyone | `tests/institution-access-repair.test.js` | Pass (local) |
| User cannot access other institution by changing institution_id | `tests/institution-access-repair.test.js` | Pass (local) |
| Accepting invitation creates correct pending membership | `tests/institution-access-repair.test.js` | Pass (local) |
| No duplicate invitations/memberships | `tests/institution-access-repair.test.js` (duplicate invitation), existing domain guards | Pass (local) |
| Live email delivery / real Auth invite / RLS as different JWT users | Not executable without approved remote access/test accounts | **Unverified** |

## Caveats
- Live Supabase invitation delivery and RLS enforcement were not re-run against the hosted project.
- `accept_invitation`/`create_invitation` SQL definitions were reviewed statically; hosted deployed parity is unverified.