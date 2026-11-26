// Single source of truth for the PERFORMANCE SPORTIVE permission model.
//
// Official roles (2026-11-22):
//   platform_owner - the single platform owner. It has NO automatic access to
//                 institutional records, private coach notebooks or
//                 conversations. Explicit institution access and an active
//                 institution scope are always required.
//   director    - institution-level management, including training years,
//                 BARÈME SUR 20, programs, official results and cancellations.
//   admin       - institutional data operations; read-only on training years.
//   coach       - read-only institutional data, with private notebook ownership
//                 plus the two institutional write exceptions: Hooper and
//                 attendance/absence reasons.
//
// Legacy `manager` accounts normalize to `director`. The old SQL `supervisor`
// enum remains an internal compatibility sentinel only; it is not a public role.
// Only the fixed Platform Owner identity can receive platform permissions.

export const PLATFORM_OWNER_EMAIL = 'ayoubmalleh772@gmail.com'
export const PLATFORM_OWNER_USER_ID = 'beb2a281-9927-4de3-a791-5d734efe84c4'
export const ROLE_KEYS = Object.freeze(['platform_owner', 'director', 'admin', 'coach'])

/** Normalize any legacy role value without losing the original for audit. */
export function normalizeRole(role) {
  if (role === 'manager') return 'director'
  // Legacy database rows are converted by migration 0014; this fallback keeps
  // pre-migration snapshots readable while authorization remains email-bound.
  return role === 'supervisor' ? 'platform_owner' : role
}

const INSTITUTIONAL_DATA_ACTIONS = [
  'students.write',
  'students.delete',
  'sections.write',
  'attendance.write',
  'sessions.write',
  'tests.write',
  'barme.write',
  'results.write',
  'hooper.write',
  'measurements.write',
  'programs.write',
  'notes.write',
  'reports.export',
  'conversations.write',
  'audit.read'
]

// View-only actions are intentionally separate from export/write actions.
const INSTITUTIONAL_VIEW_ACTIONS = ['reports.view', 'years.view']

const DIRECTOR_ONLY_ACTIONS = ['years.write', 'tests.cancel', 'institutions.write']
const ADMIN_OPERATIONAL_ACTIONS = ['bulk.write', 'users.write', 'invitations.write']

const DIRECTOR_PERMISSIONS = [
  ...INSTITUTIONAL_DATA_ACTIONS,
  ...INSTITUTIONAL_VIEW_ACTIONS,
  ...ADMIN_OPERATIONAL_ACTIONS,
  ...DIRECTOR_ONLY_ACTIONS
]

const ADMIN_PERMISSIONS = [
  ...INSTITUTIONAL_DATA_ACTIONS,
  ...INSTITUTIONAL_VIEW_ACTIONS,
  ...ADMIN_OPERATIONAL_ACTIONS
]

export const PERMISSIONS = Object.freeze({
  platform_owner: Object.freeze([
    'platform.institutions.write',
    'platform.users.write',
    'platform.invitations.write',
    'platform.audit.read',
    'reports.view',
    'years.view',
    'programs.write'
  ]),
  director: Object.freeze(DIRECTOR_PERMISSIONS),
  admin: Object.freeze(ADMIN_PERMISSIONS),
  coach: Object.freeze([
    ...INSTITUTIONAL_VIEW_ACTIONS,
    'audit.read',
    'sessions.write',
    'hooper.write',
    'attendance.write',
    'notebook.write'
  ])
})

// Kept as an empty frozen object for compatibility with older callers.
export const LEGACY_BLOCKED_ACTIONS = Object.freeze({})

export const ROLE_LABEL_KEYS = Object.freeze({
  platform_owner: 'role.platform_owner',
  director: 'role.director',
  admin: 'role.admin',
  coach: 'role.coach'
})

/** Pending/rejected members must never receive a permission. */
export function isMembershipActive(user) {
  if (!user) return false
  const status = user.membershipStatus || 'active'
  return status === 'active'
}

export function can(user, action) {
  if (!isMembershipActive(user)) return false
  const role = normalizeRole(user.role)
  if (role === 'platform_owner' && !isPlatformOwner(user)) return false
  const list = PERMISSIONS[role] || []
  return list.includes(action)
}

export function isInstitutionRole(user) {
  if (!user) return false
  return ['director', 'admin', 'coach'].includes(normalizeRole(user.role))
}

export function isPlatformOwner(user) {
  return Boolean(user)
    && normalizeRole(user.role) === 'platform_owner'
    && String(user.email || '').trim().toLowerCase() === PLATFORM_OWNER_EMAIL
    && String(user.id || '') === PLATFORM_OWNER_USER_ID
}

// Compatibility export for domain modules that still use the historical
// helper name. No user-facing Supervisor role remains.
export const isPlatformSupervisor = isPlatformOwner

/**
 * Return true only when `user` is explicitly authorised for `institutionId`.
 * The platform owner receives no implicit access to private institutional records.
 */
export function canAccessInstitution(user, institutionId, override = null) {
  if (!isMembershipActive(user) || !institutionId) return false
  const role = normalizeRole(user.role)
  if (isInstitutionRole(user)) return user.institutionId === institutionId
  if (isPlatformOwner(user)) {
    const explicit = Array.isArray(user.institutionAccess) ? user.institutionAccess : []
    return explicit.includes(institutionId) && (!override || override === institutionId)
  }
  return false
}

/**
 * Resolve the institution for a domain mutation. Client-supplied institution
 * IDs are never trusted for institution-scoped roles.
 */
export function mutationInstitutionId(user, requestedId = null, override = null) {
  if (!isMembershipActive(user)) return null
  const role = normalizeRole(user.role)
  if (isInstitutionRole(user)) {
    if (requestedId && requestedId !== user.institutionId) return null
    return user.institutionId
  }
  if (role === 'platform_owner' && isPlatformOwner(user)) {
    const target = override || requestedId
    return canAccessInstitution(user, target, override) ? target : null
  }
  return null
}

export function visibleInstitutionIds(user) {
  if (!isMembershipActive(user)) return []
  const role = normalizeRole(user.role)
  if (isInstitutionRole(user)) return user.institutionId ? [user.institutionId] : []
  if (role === 'platform_owner' && isPlatformOwner(user)) {
    // The Supabase adapter may know institution IDs from the authoritative
    // my_context() response even when explicit access rows are absent. Keep
    // the owner scope aligned with the database-authorized snapshot.
    return Array.from(new Set([
      ...(Array.isArray(user.institutionAccess) ? user.institutionAccess : []),
      ...(Array.isArray(user.knownInstitutionIds) ? user.knownInstitutionIds : [])
    ].filter(Boolean)))
  }
  return []
}

export function isReadOnlyRole(user) {
  return Boolean(user) && normalizeRole(user.role) === 'coach'
}

/**
 * Exact invitation authority matrix. A role above the inviter is never allowed
 * and institution users are confined to their own institution.
 */
export function canInviteRole(user, targetRole, institutionId = null) {
  if (!isMembershipActive(user)) return false
  const role = normalizeRole(user.role)
  const invitedRole = normalizeRole(targetRole)
  if (!ROLE_KEYS.includes(invitedRole)) return false
  if (role === 'platform_owner' && isPlatformOwner(user)) {
    return ['director', 'admin', 'coach'].includes(invitedRole)
  }
  if (role === 'director') {
    if (institutionId && user.institutionId !== institutionId) return false
    return ['admin', 'coach'].includes(invitedRole)
  }
  if (role === 'admin') {
    if (institutionId && user.institutionId !== institutionId) return false
    return invitedRole === 'coach'
  }
  return false
}

export const COACH_INSTITUTIONAL_WRITE_EXCEPTIONS = Object.freeze(['hooper.write', 'attendance.write', 'sessions.write'])
export const COACH_PRIVATE_ACTIONS = Object.freeze(['notebook.write'])
