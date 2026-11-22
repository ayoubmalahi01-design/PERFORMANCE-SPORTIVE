import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react'
import {
  SESSION_KEY,
  acceptInvitation as acceptInvitationDomain,
  activeTrainingYear,
  authenticate,
  backendStatus,
  can,
  canAccessInstitution,
  createSession,
  ensureSeeded,
  institutionIdFor,
  loadDB,
  readSession,
  saveDB,
  visibleInstitutionIds
} from '../lib/db.js'
import { dirFor, makeT } from '../lib/i18n.js'

const AppContext = createContext(null)

function clone(value) {
  if (typeof structuredClone === 'function') return structuredClone(value)
  return JSON.parse(JSON.stringify(value))
}

function parseHash() {
  const raw = typeof window !== 'undefined' ? window.location.hash.replace(/^#\/?/, '') : ''
  if (!raw) return { page: 'dashboard', id: null }
  const [page, id] = raw.split('/')
  return { page: page || 'dashboard', id: id || null }
}

export function AppProvider({ children }) {
  const [db, setDb] = useState(null)
  const [user, setUser] = useState(null)
  const [lang, setLangState] = useState(() => {
    try {
      return localStorage.getItem('ps_lang') || 'ar'
    } catch {
      return 'ar'
    }
  })
  const [institutionOverride, setInstitutionOverride] = useState(null)
  const [selectedYearId, setSelectedYearId] = useState(null)
  const [route, setRoute] = useState(parseHash)
  const [toasts, setToasts] = useState([])
  const [ready, setReady] = useState(false)
  const toastId = useRef(0)

  useEffect(() => {
    let cancelled = false
    ;(async () => {
      const seeded = await ensureSeeded()
      if (cancelled) return
      setDb(seeded)
      try {
        const stored = localStorage.getItem(SESSION_KEY)
        const found = readSession(stored, seeded.users)
        if (found) setUser(found)
        else if (stored) localStorage.removeItem(SESSION_KEY)
      } catch {
        /* ignore */
      }
      setReady(true)
    })()
    return () => {
      cancelled = true
    }
  }, [])

  useEffect(() => {
    const onHash = () => setRoute(parseHash())
    window.addEventListener('hashchange', onHash)
    return () => window.removeEventListener('hashchange', onHash)
  }, [])

  useEffect(() => {
    try {
      localStorage.setItem('ps_lang', lang)
    } catch {
      /* ignore */
    }
    document.documentElement.lang = lang
    document.documentElement.dir = dirFor(lang)
  }, [lang])

  const setLang = useCallback(code => setLangState(code), [])
  const t = useMemo(() => makeT(lang), [lang])

  const toast = useCallback((message, tone = 'success') => {
    const id = ++toastId.current
    setToasts(current => [...current, { id, message, tone }])
    setTimeout(() => {
      setToasts(current => current.filter(item => item.id !== id))
    }, 4200)
  }, [])

  const dismissToast = useCallback(id => {
    setToasts(current => current.filter(item => item.id !== id))
  }, [])

  const navigate = useCallback((page, id = null) => {
    const target = id ? `#/${page}/${id}` : `#/${page}`
    if (window.location.hash !== target) window.location.hash = target
    setRoute({ page, id })
  }, [])

  const login = useCallback(async (email, password) => {
    const current = loadDB() || db
    const found = await authenticate(current, email, password)
    if (!found) return { ok: false }
    try {
      localStorage.setItem(SESSION_KEY, createSession(found.id))
    } catch {
      /* ignore */
    }
    setUser(found)
    setInstitutionOverride(null)
    setSelectedYearId(null)
    navigate(found.membershipStatus === 'active' ? 'dashboard' : 'awaiting-approval')
    return { ok: true, user: found }
  }, [db, navigate])

  /** Accept a secure invitation token and enter pending membership. */
  const acceptInvitation = useCallback(async (token, password) => {
    const current = loadDB() || db
    if (!current) return { ok: false, error: 'not_ready' }
    const draft = clone(current)
    const result = await acceptInvitationDomain(draft, token, { password })
    if (!result.ok) return result
    saveDB(draft)
    setDb(draft)
    try {
      localStorage.setItem(SESSION_KEY, createSession(result.user.id))
    } catch {
      /* ignore */
    }
    setUser(result.user)
    setInstitutionOverride(null)
    setSelectedYearId(null)
    navigate('awaiting-approval')
    return result
  }, [db, navigate])

  const logout = useCallback(() => {
    try {
      localStorage.removeItem(SESSION_KEY)
    } catch {
      /* ignore */
    }
    setUser(null)
    setInstitutionOverride(null)
    setSelectedYearId(null)
    navigate('dashboard')
  }, [navigate])

  const refresh = useCallback(() => {
    const fresh = loadDB()
    if (fresh) setDb(fresh)
    return fresh
  }, [])

  /**
   * Apply a domain mutation to a clone, persist, and publish the new snapshot.
   * The mutator receives (draftDB, actor) and may be async.
   */
  const mutate = useCallback(async mutator => {
    const current = loadDB() || db
    if (!current) return { ok: false, error: 'not_ready' }
    const draft = clone(current)
    const result = await mutator(draft, user)
    // A rejected mutation must never be persisted, even if the domain function
    // changed the draft before detecting the violation.
    if (result && result.ok === false) return result
    try {
      saveDB(draft)
    } catch (error) {
      console.error('Persistence failed:', error)
      return { ok: false, error: 'storage' }
    }
    setDb(draft)
    return result === undefined ? { ok: true } : result
  }, [db, user])

  const backend = backendStatus()
  const institutionId = user ? institutionIdFor(user, institutionOverride) : null
  const institution = db && institutionId ? db.institutions.find(i => i.id === institutionId) : null
  const defaultYear = db && institutionId ? activeTrainingYear(db, institutionId) : null
  const effectiveYearId = selectedYearId || defaultYear?.id || null
  const visibleInstitutions = useMemo(
    () => (db ? visibleInstitutionIds(user).map(id => db.institutions.find(i => i.id === id)).filter(Boolean) : []),
    [db, user]
  )

  const value = useMemo(() => ({
    ready,
    db,
    user,
    membershipStatus: user?.membershipStatus || null,
    isPendingMember: Boolean(user && user.membershipStatus === 'pending'),
    isRejectedMember: Boolean(user && user.membershipStatus === 'rejected'),
    lang,
    dir: dirFor(lang),
    t,
    setLang,
    login,
    acceptInvitation,
    logout,
    navigate,
    route,
    institutionId,
    institution,
    institutionOverride,
    setInstitutionOverride,
    visibleInstitutions,
    selectedYearId: effectiveYearId,
    setSelectedYearId,
    canAccessInstitution: id => canAccessInstitution(user, id, institutionOverride),
    mutate,
    refresh,
    toast,
    toasts,
    dismissToast,
    canDo: action => can(user, action),
    backendStatus: backend,
    supabase: backend
  }), [
    ready, db, user, lang, t, setLang, login, acceptInvitation, logout, navigate, route,
    institutionId, institution, institutionOverride, visibleInstitutions,
    effectiveYearId, mutate, refresh, toast, toasts, dismissToast, backend
  ])

  return <AppContext.Provider value={value}>{children}</AppContext.Provider>
}

export function useApp() {
  const context = useContext(AppContext)
  if (!context) throw new Error('useApp must be used inside AppProvider')
  return context
}
