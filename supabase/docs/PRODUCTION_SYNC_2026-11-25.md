# Supabase / ZIP synchronisation report — 2026-11-25

## Applied to hosted project

Project ref: `dnauaplmyccplqxfjzur`

- Migration `add_platform_owner_role_enum` (ZIP migration 0013): applied.
- Migration `platform_owner_identity_and_authorization` (ZIP migration 0014): applied.
- Migration `complete_platform_owner_trigger_and_invitation_authorization` (ZIP migration 0015): applied.
- Edge Function `invitation-email`: deployed version 4.
- Edge Function `invitation-expiry`: deployed version 2.
- Edge Function `membership-decision`: deployed version 2.

## Verified

- The only Platform Owner identity is `ayoubmalleh772@gmail.com` with the expected profile UUID.
- `app.my_context()` returns `role=platform_owner`, `active=true`, and the platform permission catalog for that account.
- The five existing institutions remain present and active.
- Transactional rollback tests passed for approval, rejection, explicit institution access grant/revoke, invitation creation, resend, and cancellation.
- Invitation acceptance remains `pending` until the Platform Owner approves it; the approval test reached `active` and recorded the Platform Owner as approver. All test data was rolled back.
- No institution, student, result, membership, or invitation data was deleted by the migrations.

## Compatibility implementation detail

The legacy enum value `supervisor` and internal role checks remain as a non-assignable compatibility sentinel for existing audited RPC/RLS functions. It is not available as a profile role, institution role, or invitation role. The public context exposes only `platform_owner` for the exact owner identity.

## Important limits

- Edge Functions were deployed and reported ACTIVE, but no real invitation email was sent during validation.
- A real browser login using the owner's credentials and end-to-end UI test were not performed in this session.
- The ZIP is a source package; this sync does not create a new production `dist` build or deploy Cloudflare.
