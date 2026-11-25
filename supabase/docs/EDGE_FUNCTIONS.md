# Edge Functions — deployment prerequisites and verification

Hosted-project status (2026-11-25): deployed and ACTIVE — `invitation-email` v4, `invitation-expiry` v2, `membership-decision` v2. The functions were deployed after migrations 0013–0015. A real Auth email was not sent during validation; browser end-to-end testing remains outstanding.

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

The seven-day validity is an **application** rule enforced by the database. It
is separate from the Supabase Auth invite link lifetime; do not describe them
as the same clock.

## 4. Failure behavior

- Missing server env var → HTTP 500 `missing_server_config:*`, no synthetic data.
- `inviteUserByEmail()` fails → `email_delivery_failed`; for creation the fresh
  invitation is cancelled server-side so no undelivered token remains live.
- `membership-decision` never claims an e-mail was sent. It returns
  `notified: false, reason: "auth_email_flow_is_auth_only"` with the authoritative
  status, because no generic e-mail provider is configured.

## 5. Why this is not yet "live verified"

Deployment, secret configuration, live RLS/Auth tests, Supabase Auth invitation delivery and the
expiry scheduler all require authorization and dashboard/CLI access that were
not granted for this local mission. See the final production report.
