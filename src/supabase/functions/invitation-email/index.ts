// Invitation creation / resend with real Supabase Auth e-mail delivery.
//
// The browser never calls auth.admin and never holds a service-role key. It
// sends only its signed-in JWT; this function verifies the caller through
// app.my_context(), creates/rotates the application invitation through the
// audited app.* RPC, then asks Supabase Auth to deliver the e-mail using the
// Supabase Auth email-invitation mechanism. No external SMTP provider is added. The 7-day application expiry is set by the
// RPC (now() + interval '7 days') and logged in invitation_events.

import {
  adminClient,
  bearer,
  fail,
  handle,
  invitationRedirect,
  readBody,
  requireContext,
  requirePermission,
  respond,
  rpcError,
  userClient
} from '../_shared/server.ts'

const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
const INVITABLE_ROLES = new Set(['coach', 'director', 'admin', 'supervisor'])

type InvitationRow = {
  invitation_id?: string
  token?: string
  expires_at?: string
}

/** Uses Supabase Auth inviteUserByEmail(); no Resend/Brevo or external SMTP provider is configured by this application. */
async function deliver(email: string, redirectTo: string, metadata: Record<string, string>): Promise<void> {
  const admin = adminClient()
  const { error } = await admin.auth.admin.inviteUserByEmail(email, {
    redirectTo,
    data: metadata
  })
  if (error) {
    // Fail closed: an undelivered invitation must never look sent.
    throw Object.assign(new Error('email_delivery_failed'), {
      status: 502,
      details: error.message
    })
  }
}

Deno.serve(async (req: Request): Promise<Response> => handle(req, async () => {
  const client = userClient(bearer(req))
  const context = await requireContext(client)
  // Institution roles carry `invitations.write`; the platform supervisor carries
  // `platform.invitations.write` instead. Either one may call this function; the
  // role/institution scope is still enforced again by app.create_invitation.
  const perms = Array.isArray(context.permissions) ? context.permissions : []
  if (!perms.includes('invitations.write') && !perms.includes('platform.invitations.write')) {
    return fail(req, 'forbidden', 403)
  }

  const body = await readBody(req)
  const action = body.action === 'resend' ? 'resend' : 'create'

  if (action === 'create') {
    const email = String(body.email || '').trim().toLowerCase()
    const name = String(body.name || '').trim()
    const role = String(body.role || '').trim()
    const institutionId = String(body.institutionId || '').trim()

    if (!EMAIL_RE.test(email)) return fail(req, 'invalid_email', 400)
    if (!name) return fail(req, 'name_required', 400)
    if (!INVITABLE_ROLES.has(role)) return fail(req, 'invalid_role', 400)
    if (!UUID_RE.test(institutionId)) return fail(req, 'invalid_institution', 400)
    // Role/institution authorization is enforced again by app.create_invitation.

    const { data, error } = await client.schema('app').rpc('create_invitation', {
      p_email: email,
      p_name: name,
      p_role: role,
      p_institution_id: institutionId
    })
    if (error) throw rpcError(error)
    const invitation = (Array.isArray(data) ? data[0] : data) as InvitationRow | null
    if (!invitation?.token || !invitation.invitation_id) {
      throw Object.assign(new Error('invitation_create_failed'), { status: 502 })
    }

    try {
      await deliver(email, invitationRedirect(invitation.token), {
        invitation_id: invitation.invitation_id,
        institution_id: institutionId,
        invited_name: name,
        invited_role: role
      })
    } catch (deliveryError) {
      // Revoke the orphaned token so no undelivered invitation stays live.
      await client.schema('app').rpc('cancel_invitation', {
        p_invitation_id: invitation.invitation_id,
        p_reason: 'email_delivery_failed'
      })
      throw deliveryError
    }

    return respond(req, {
      ok: true,
      action: 'create',
      invitationId: invitation.invitation_id,
      token: invitation.token,
      expiresAt: invitation.expires_at || null,
      emailSent: true,
      message: 'invitation_sent'
    })
  }

  // action === 'resend'
  const invitationId = String(body.invitationId || '').trim()
  if (!UUID_RE.test(invitationId)) return fail(req, 'invalid_invitation', 400)

  const { data: rotated, error: rotateError } = await client.schema('app').rpc('resend_invitation', {
    p_invitation_id: invitationId
  })
  if (rotateError) throw rpcError(rotateError)
  const token = typeof rotated === 'string' ? rotated : ''
  if (!token) throw Object.assign(new Error('invitation_resend_failed'), { status: 502 })

  // RLS allows the inviter/supervisor to read the e-mail and new expiry.
  const { data: invitation, error: readError } = await client
    .from('invitations')
    .select('email, name, role, institution_id, expires_at')
    .eq('id', invitationId)
    .maybeSingle()
  if (readError) throw rpcError(readError)
  if (!invitation?.email) throw Object.assign(new Error('invitation_not_found'), { status: 404 })

  await deliver(invitation.email, invitationRedirect(token), {
    invitation_id: invitationId,
    institution_id: String(invitation.institution_id || ''),
    invited_name: String(invitation.name || ''),
    invited_role: String(invitation.role || '')
  })

  return respond(req, {
    ok: true,
    action: 'resend',
    invitationId,
    token,
    expiresAt: invitation.expires_at || null,
    emailSent: true,
    message: 'invitation_resent'
  })
}))
