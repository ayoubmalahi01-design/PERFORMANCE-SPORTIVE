// Supabase Auth integration for sign-in, invitations and membership context.
// supabase-js takes the schema separately from the function name: every app
// function is invoked through a schema selector followed by rpc with a plain
// (undotted) function name. Passing a dotted name such as "app.my_context" to
// rpc is incorrect and must not be used. App functions use an empty search_path.
// This service never activates a membership itself: approval remains a
// supervisor-only database operation.

import { getSupabase } from '../supabaseClient.js'
import { MembershipNotActiveError, requireClient, unwrap } from './errors.js'

export async function getContext() {
  const client = requireClient(getSupabase())
  const { data, error } = await client.schema('app').rpc('my_context')
  if (error) throw error
  return data
}

export async function assertActiveMembership() {
  const context = await getContext()
  if (!context?.active) throw new MembershipNotActiveError()
  return context
}

export async function signInWithPassword(email, password) {
  const client = requireClient(getSupabase())
  const { data, error } = await client.auth.signInWithPassword({ email, password })
  if (error) throw error
  return {
    user: data.user,
    session: data.session,
    context: await getContext()
  }
}

function invitationRedirectUrl(token) {
  if (typeof window === 'undefined' || !window.location?.origin) return ''
  return `${window.location.origin}/?invite=${encodeURIComponent(token)}`
}

/**
 * Creates the Auth account when needed, then redeems the one-time token.
 * When email confirmation is required, Supabase returns no session; in that
 * case the caller must open the invitation link, which establishes a PKCE
 * session before acceptExistingSessionInvitation() is called.
 */
export async function signUpAndAcceptInvitation(email, password, token) {
  const client = requireClient(getSupabase())
  const existing = await client.auth.getUser()
  let user = existing.data?.user || null
  let session = existing.data?.session || null

  if (!user) {
    const signUp = await client.auth.signUp({
      email,
      password,
      options: {
        emailRedirectTo: invitationRedirectUrl(token),
        data: { invitation_token: token }
      }
    })
    if (signUp.error) throw signUp.error
    user = signUp.data.user
    session = signUp.data.session
  }

  if (!user || !session) {
    return { needsEmailConfirmation: true, user, session: null, institutionId: null, context: null }
  }

  const institutionId = unwrap(await client.schema('app').rpc('accept_invitation', { p_token: token }))
  return { user, session, institutionId, context: await getContext() }
}

export async function acceptExistingSessionInvitation(token) {
  const client = requireClient(getSupabase())
  const institutionId = unwrap(await client.schema('app').rpc('accept_invitation', { p_token: token }))
  return { institutionId, context: await getContext() }
}

export async function signOut() {
  const client = requireClient(getSupabase())
  const { error } = await client.auth.signOut()
  if (error) throw error
}

export function onAuthStateChange(callback) {
  const client = requireClient(getSupabase())
  const { data } = client.auth.onAuthStateChange(callback)
  return () => data?.subscription?.unsubscribe?.()
}
