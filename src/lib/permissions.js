// Single source of truth for the PERFORMANCE SPORTIVE permission model.
//
// Official roles (2026-11-22):
//   platform_owner - the single platform owner. It has platform-wide READ
//                 visibility over every institution (directory, sections,
//                 users, invitations and institutional content) so it can
//                 administer the platform without ordinary memberships. This
//                 visibility is not a blanket write grant: institutional
//                 mutations still require the role/permission checks below and
//                 the private coach notebook remains owner-only.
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
    'years.view'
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
 * Return true only when `user` is authorised for `institutionId`.
 *
 * Institution roles are pinned to their own institution. The Platform Owner
 * has read visibility over all institutions in the platform snapshot; this is
 * read visibility, not a write grant. Mutation scope is enforced separately.
 */
export function canAccessInstitution(user, institutionId, override = null) {
  if (!isMembershipActive(user) || !institutionId) return false
  const role = normalizeRole(user.role)
  if (isInstitutionRole(user)) return user.institutionId === institutionId
  if (isPlatformOwner(user)) {
    return !override || override === institutionId
  }
  return false
}

/**
 * Resolve the institution for a domain mutation. Client-supplied institution
 * IDs are never trusted for institution-scoped roles.
 *
 * Platform Owner read visibility over every institution is deliberately NOT a
 * write grant. Only institutions present in `institutionAccess` (explicit
 * grants plus institutions created by the owner) may receive mutations. This
 * mirrors the server-side split between `can_access_institution` and
 * `role_for_institution`/`has_permission`.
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
    const explicit = Array.isArray(user.institutionAccess) ? user.institutionAccess : []
    if (!target || !explicit.includes(target)) return null
    return canAccessInstitution(user, target, override) ? target : null
  }
  return null
}

/**
 * Resolve the institutions visible to a user.
 *
 * When the authoritative platform snapshot is supplied, the Platform Owner
 * sees every institution in that snapshot. Without a snapshot the function
 * falls back to the owner's known/explicit scope so pure permission helpers
 * remain deterministic in tests and in pre-load states.
 */
export function visibleInstitutionIds(user, institutions = null) {
  if (!isMembershipActive(user)) return []
  const role = normalizeRole(user.role)
  if (isInstitutionRole(user)) return user.institutionId ? [user.institutionId] : []
  if (role === 'platform_owner' && isPlatformOwner(user)) {
    if (Array.isArray(institutions)) {
      return Array.from(new Set(
        institutions
          .map(item => (typeof item === 'string' ? item : item?.id))
          .filter(Boolean)
      ))
    }
    const explicit = Array.isArray(user.institutionAccess) ? user.institutionAccess : []
    const known = Array.isArray(user.knownInstitutionIds) ? user.knownInstitutionIds : []
    return Array.from(new Set([...explicit, ...known]))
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
