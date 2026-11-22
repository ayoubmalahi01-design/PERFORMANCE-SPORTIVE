// Optional Supabase preparation client.
//
// This application currently persists to localStorage. This module is NOT
// imported by the running app. It is kept as a safe preparation surface for a
// future, separately authorised staging integration. Configuration variables
// alone do not prove that Supabase Auth, persistence or RLS works.

import { createClient } from '@supabase/supabase-js'

const env = import.meta.env || {}
const configuredUrl = typeof env.VITE_SUPABASE_URL === 'string' ? env.VITE_SUPABASE_URL.trim() : ''
const configuredKey = typeof env.VITE_SUPABASE_ANON_KEY === 'string' ? env.VITE_SUPABASE_ANON_KEY.trim() : ''

function hasUsableConfiguration() {
  return Boolean(configuredUrl && configuredKey)
}

function createOptionalClient() {
  if (!hasUsableConfiguration()) return null
  try {
    return createClient(configuredUrl, configuredKey, {
      auth: {
        autoRefreshToken: false,
        persistSession: false,
        detectSessionInUrl: false
      }
    })
  } catch {
    // A malformed configuration must not break the local application build.
    return null
  }
}

/** Null until configuration is present AND a client is successfully created. */
export const supabase = createOptionalClient()

export const verifyConfig = () => {
  const urlValid = /^https:\/\/[a-z0-9.-]+\.supabase\.co\/?$/i.test(configuredUrl)
  const keyPresent = Boolean(configuredKey)
  return {
    urlValid,
    keyValid: keyPresent,
    configured: hasUsableConfiguration(),
    clientCreated: Boolean(supabase),
    authenticated: false,
    connected: false,
    mode: supabase ? 'configured_unverified' : 'local_demo'
  }
}

export const getSupabase = () => supabase

export const getCurrentUserId = async () => {
  if (!supabase) return null
  const { data } = await supabase.auth.getUser()
  return data?.user?.id || null
}

export const getCurrentInstitutionId = async () => {
  if (!supabase) return null
  const userId = await getCurrentUserId()
  if (!userId) return null
  const { data, error } = await supabase
    .from('profiles')
    .select('institution_id')
    .eq('id', userId)
    .single()
  return error ? null : data?.institution_id || null
}

export const getCurrentRole = async () => {
  if (!supabase) return null
  const userId = await getCurrentUserId()
  if (!userId) return null
  const { data, error } = await supabase
    .from('profiles')
    .select('role')
    .eq('id', userId)
    .single()
  return error ? null : data?.role || null
}

export const signIn = async (email, password) => {
  if (!supabase) throw new Error('backend_unavailable')
  const { data, error } = await supabase.auth.signInWithPassword({ email, password })
  if (error) throw error
  return data
}

export const signOut = async () => {
  if (!supabase) return
  const { error } = await supabase.auth.signOut()
  if (error) throw error
}

/**
 * Attach an institution scope. There is deliberately no unfiltered fallback:
 * a query that cannot be proven institution-scoped must fail closed.
 */
export const withInstitutionScope = async (queryBuilder, explicitInstitutionId = null) => {
  if (!supabase) throw new Error('backend_unavailable')
  const institutionId = explicitInstitutionId || await getCurrentInstitutionId()
  if (!institutionId) throw new Error('institution_scope_required')
  return queryBuilder.eq('institution_id', institutionId)
}

export default supabase
