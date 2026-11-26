// Browser-side calls to the secured invitation Edge Functions.
// No service-role key, SMTP credential or direct admin API call exists here.
// The browser sends only the signed-in user's JWT; the Edge Function performs
// the authorization-sensitive work with server-only Supabase secrets.

import { getSupabase, getSupabaseFunctionsUrl } from '../supabaseClient.js'

async function callFunction(name, body) {
  const client = getSupabase()
  if (!client) throw new Error('backend_unavailable')
  const functionsUrl = getSupabaseFunctionsUrl()
  if (!functionsUrl) throw new Error('functions_url_missing')

  const { data: sessionData, error: sessionError } = await client.auth.getSession()
  if (sessionError) throw sessionError
  const token = sessionData?.session?.access_token
  if (!token) throw new Error('authentication_required')

  const response = await fetch(`${functionsUrl}/${name}`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: `Bearer ${token}`
    },
    body: JSON.stringify(body)
  })

  const payload = await response.json().catch(() => ({}))
  if (!response.ok) {
    const error = new Error(payload.error || `edge_function_${response.status}`)
    error.code = payload.error || `edge_function_${response.status}`
    error.details = payload.details || null
    throw error
  }
  return payload
}

/** Creates the application invitation and asks Supabase Auth to send the email. */
export function sendInvitationEmail({ name, email, role, institutionId }) {
  return callFunction('invitation-email', {
    action: 'create', name, email, role, institutionId
  })
}

/** Rotates the 7-day token and re-sends the Supabase Auth invitation email. */
export function resendInvitationEmail(invitationId) {
  return callFunction('invitation-email', { action: 'resend', invitationId })
}

/** Verifies that a supervisor decision was persisted (no fabricated e-mail). */
export function notifyMembershipDecision({ userId, institutionId, decision, reason = '' }) {
  return callFunction('membership-decision', { userId, institutionId, decision, reason })
}

/** Triggers the documented 7-day application expiry sweep. */
export function expireInvitations() {
  return callFunction('invitation-expiry', {})
}
