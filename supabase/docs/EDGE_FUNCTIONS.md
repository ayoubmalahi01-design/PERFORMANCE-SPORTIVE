# Edge Functions — deployment prerequisites and verification

Hosted-project status (2026-11-25, updated): ACTIVE — `invitation-email` v5, `invitation-expiry` v2, `membership-decision` v2, `account-management` v1. The invitation function delegates inviter role/institution authorization to PostgreSQL RPCs (Owner/Director/Admin matrix); account management is Platform Owner-only and uses Auth Admin ban/unban plus the audited `app.set_account_status` RPC. A real Auth email and real account lifecycle action were not executed during validation; browser end-to-end testing remains outstanding.

## 1. Server secrets (owner action, never commit)

Set these in the Supabase project (CLI or Dashboard → Edge Functions → Secrets):

```bash
supabase secrets set APP_URL=https://performance-sportive.ayoubmalahi01.workers.dev
supabase secrets set ALLOWED_ORIGINS=https://performance-sportive.ayoubmalahi01.workers.dev
```

`SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` are injected
automatically by Supabase. No external SMTP provider (including Resend or Brevo) is configured or added by this project. Invitation delivery uses the Supabase Auth `inviteUserByEmail()` flow and remains subject to the current Auth email delivery limits/settings.

### Exposed schemas (hosted project — verification required)

Both the browser client and these Edge Functions call every `app` function as
`client.schema('app').rpc('<name>', args)`. PostgREST can only reach that schema
when `app` is listed under **Settings → API → Exposed schemas** in the hosted
project. The `schemas` entry in `supabase/config.toml` declares it for the local
CLI only and does **not** change the hosted project. No dashboard access was
used in this mission, so the hosted setting remains **unverified** and must be
confirmed separately before any of these RPC calls can succeed.

## 2. Deploy

```bash
supabase functions deploy invitation-email --verify-jwt
supabase functions deploy invitation-expiry --verify-jwt
supabase functions deploy membership-decision --verify-jwt
supabase functions deploy account-management --verify-jwt
```

## 3. Invitation lifecycle to verify after deployment

| Step | Expected result |
|---|---|
| Create | Platform Owner/director invites `name`, `email`, `role`, `institutionId`; function calls `app.create_invitation` (7-day `expires_at`, `created` audit row) and `auth.admin.inviteUserByEmail()` through Supabase Auth. Response contains `invitationId`, `token`, `expiresAt`, `emailSent: true`. |
| Pending | Invitee clicks the Auth link, lands on `/login?invite=<token>&...`, Supabase Auth establishes a session, and the app calls `app.accept_invitation(token)`. Membership becomes `pending`, not `active`. |
| Accept | `app.accept_invitation` requires verified e-mail and matching address; it never activates access. |
| Approve / Reject | Only a Platform Owner may call `app.approve_membership` / `app.reject_membership(p_membership_id, p_reason)`; rejection reason is mandatory. History is appended to `invitation_events`. |
| Expire | `app.expire_invitations()` marks `sent` rows with `expires_at <= now()` as `expired` and appends `expired` events. The `invitation-expiry` endpoint is a Platform Owner-triggered wrapper; a scheduler may be added later. |
| Revoke (cancel) | `app.cancel_invitation(p_invitation_id, p_reason)` rotates the stored hash so the old token cannot be redeemed, and logs `cancelled`. |
| Resend | `app.resend_invitation` rotates the token and restarts the 7-day window; the function then calls `inviteUserByEmail()` again. If Auth refuses a second invite, the function returns `email_delivery_failed` rather than claiming success. |
| History | Read `invitation_events` through RLS (inviter, Platform Owner or institution user with `invitations.write`). |

## 4. Account lifecycle (`account-management`)

- Only the fixed Platform Owner identity may suspend, restore, or final-delete an institutional account.
- The function verifies the target membership belongs to an institution in `app.my_context().institution_ids` before using the Auth Admin API.
- Suspension bans the Auth user and sets `profiles.account_status = suspended`; the shared `app_private.is_active_user()` gate denies database access immediately.
- Restore removes the Auth ban and returns the profile to `active`; the existing institution membership status still applies (pending/rejected memberships are not automatically approved).
- Final deletion bans the Auth user, changes its Auth email to a non-deliverable tombstone address, and anonymizes the profile. It deliberately does not delete the profile/Auth UUID or any historical rows; results, attendance, sessions, student notes, private coach notebook ownership and audit references remain intact.
- Deleted accounts cannot be restored through this workflow. The Platform Owner account cannot be modified.


The seven-day validity is an **application** rule enforced by the database. It
is separate from the Supabase Auth invite link lifetime; do not describe them
as the same clock.

## 5. Failure behavior

- Missing server env var → HTTP 500 `missing_server_config:*`, no synthetic data.
- `inviteUserByEmail()` fails → `email_delivery_failed`; for creation the fresh
  invitation is cancelled server-side so no undelivered token remains live.
- `membership-decision` never claims an e-mail was sent. It returns
  `notified: false, reason: "auth_email_flow_is_auth_only"` with the authoritative
  status, because no generic e-mail provider is configured.

## 6. Why this is not yet "live verified"

Deployment, secret configuration, live RLS/Auth tests, Supabase Auth invitation delivery and the
expiry scheduler all require authorization and dashboard/CLI access that were
not granted for this local mission. See the final production report.
