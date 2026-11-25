# Auth and invitation workflow

Hosted-project update (2026-11-25): Platform Owner migrations 0013–0016 are applied; `invitation-email` is deployed as v5 and no longer blocks Director/Admin invitations with a platform-only permission check. Transactional rollback tests passed for invite acceptance, pending status, approval and rejection. Real Auth email delivery and browser end-to-end login were not exercised.

## 1. Roles and authority

| Inviter | May invite |
|---|---|
| Platform Owner (`ayoubmalleh772@gmail.com`) | director, admin, coach — into an institution within the owner access scope |
| director | admin, coach — into their own institution |
| admin | coach — into their own institution |
| coach | nobody |
| pending / rejected | nobody |

Platform Owner cannot invite another Platform Owner. No Platform Owner role is assignable; the legacy enum value is internal compatibility only.

## 2. Issue

`app.create_invitation(email, name, role, institution_id)`:

1. Checks `app_private.can_invite_role(...)`.
2. Validates lowercased email, nonblank name and duplicate-account rules.
3. Rejects another live invitation for the same email/institution.
4. Generates 32 random bytes with `pgcrypto` and encodes them as a hex token.
5. Stores only `encode(digest(token,'sha256'),'hex')` in `invitations.token_hash`.
6. Sets a 7-day expiry and writes an append-only `created` event.
7. Returns the raw token **once** to the caller.

The raw token is never stored in SQL, audit, application logs, or the prepared
frontend repository. The stored hash is also excluded from client table SELECT
at column level; the prepared invitation listing uses an explicit column list.
Actual delivery is implemented locally in the secured `invitation-email` Edge
Function: after the RPC returns the raw token once, the function calls
`auth.admin.inviteUserByEmail()` so Supabase Auth sends the message via the
Supabase Auth invitation mechanism. No external SMTP provider is configured or added. Delivery is subject to the current Supabase Auth email settings and limits. The function is recorded as deployed in the hosted project's sync record, but this audit did not re-verify it; if delivery fails, the fresh invitation is cancelled server-side rather than reported as sent. See `EDGE_FUNCTIONS.md`.

## 3. Redeem

`app.accept_invitation(token)`:

1. Requires an authenticated Supabase Auth user.
2. Hashes the supplied token and resolves only a live, unexpired `sent` invitation.
3. Verifies the Auth user's confirmed email exactly matches the invitation email.
4. Rejects an identity whose email is already attached to another account.
5. Creates or validates the profile using the invitation role.
6. Creates/refreshs an institution membership with status `pending` and records
   `email_verified_at` from Supabase Auth.
7. Marks the invitation `accepted` and appends an `accepted` event.

Acceptance **never** activates a membership. This closes the legacy gap where a
pending or rejected account could authenticate and rely only on UI checks.

## 4. Platform Owner approval

- `app.approve_membership(membership_id)` requires role `Platform Owner`,
  `platform.users.write`, a `pending` row, and verified email identity.
- `app.reject_membership(membership_id, reason)` requires the same authority and
  a nonblank reason.
- Only a Platform Owner may appear as approver/rejecter; the trigger
  `trg_membership_transition` independently enforces this.
- Approval/rejection writes an append-only invitation event and the normal audit row.

## 5. Resend, cancel, expire

- `app.resend_invitation(id)` rotates the token/hash, resets the 7-day TTL,
  increments `resend_count`, and appends a `resent` event. Old tokens stop working.
- `app.cancel_invitation(id, reason)` requires a live invitation, records a
  `cancelled` event, and replaces the stored hash so the token cannot resolve.
- `app.expire_invitations()` marks expired `sent` invitations and appends expiry
  events. A scheduler is **not** deployed; this is an unresolved operational item.

## 6. Fail-closed behavior

| Condition | Outcome |
|---|---|
| No authenticated user | RPC rejects |
| Token invalid, expired, or reused | RPC rejects |
| Auth email differs from invitation | RPC rejects |
| Auth email not confirmed | RPC rejects |
| Membership pending or rejected | `is_active_user()` is false; all scoped RLS/RPCs deny |
| Platform Owner lacks institution access | Institution data remains invisible |
| Direct client UPDATE of invitation/membership/profile role | No policy grants it |

## 7. Honest status

No email was sent, no Auth project was contacted, and no token flow was executed.
These are local SQL definitions only. Live Auth/RLS testing remains required.
