// Supabase persistence adapter.
//
// This is the only bridge between the domain snapshot used by every page and
// Supabase. It is fail-closed: no local demo data is seeded in Supabase mode,
// no synthetic success is returned, and unsupported destructive operations
// surface a real error instead of pretending that remote rows were removed.

import { getBackendStatus, getSupabase, isSupabaseMode } from '../supabaseClient.js'
import { getContext } from './authService.js'
import { createRepositories } from './repositories.js'
import { requireClient, unwrap } from './errors.js'
import { normalizeRole, PLATFORM_OWNER_EMAIL, PLATFORM_OWNER_USER_ID } from '../permissions.js'
import { normalizeDB, prepareInstitution } from '../db.js'

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

function snakeToCamel(key) {
  return key.replace(/_([a-z0-9])/g, (_, char) => char.toUpperCase())
}

function camelToSnake(key) {
  return key.replace(/([A-Z])/g, '_$1').toLowerCase()
}

function isUuid(value) {
  return typeof value === 'string' && UUID_RE.test(value)
}

function uuid() {
  if (globalThis.crypto?.randomUUID) return globalThis.crypto.randomUUID()
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, char => {
    const random = Math.floor(Math.random() * 16)
    const value = char === 'x' ? random : ((random & 0x3) | 0x8)
    return value.toString(16)
  })
}

function dataUrlToBytes(dataUrl) {
  if (typeof dataUrl !== 'string' || !dataUrl.startsWith('data:')) throw new Error('data_url_required')
  const comma = dataUrl.indexOf(',')
  if (comma < 0) throw new Error('data_url_invalid')
  const header = dataUrl.slice(5, comma)
  const contentType = header.split(';')[0] || 'application/octet-stream'
  const encoded = dataUrl.slice(comma + 1)
  let binary
  if (header.includes(';base64')) {
    if (typeof atob === 'function') {
      binary = atob(encoded)
    } else if (typeof Buffer !== 'undefined') {
      binary = Buffer.from(encoded, 'base64').toString('binary')
    } else {
      throw new Error('base64_unavailable')
    }
  } else {
    binary = decodeURIComponent(encoded)
  }
  const bytes = new Uint8Array(binary.length)
  for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index)
  return { bytes, contentType }
}

function normalizeDate(value) {
  if (typeof value !== 'string') return value || null
  return value.slice(0, 10)
}

// Each entry maps one domain array to one Supabase table. `columns` is an
// explicit allow-list so transient UI fields never reach SQL.
const TABLES = [
  {
    domain: 'institutions', table: 'institutions', writable: true, deletable: false,
    columns: ['id', 'code', 'name_ar', 'name_fr', 'name_en', 'logo_path', 'created_at', 'created_by', 'updated_at'],
    from: { logo_path: 'logoPath' },
    to: { logoPath: 'logo_path' }
  },
  {
    domain: 'sections', table: 'sections', writable: true, deletable: true,
    columns: ['id', 'institution_id', 'name_ar', 'name_fr', 'name_en', 'created_at', 'created_by', 'updated_at']
  },
  {
    domain: 'trainingYears', table: 'training_years', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'label', 'start_date', 'end_date', 'status', 'archived',
      'deletion_pending', 'deletion_requested_by', 'deletion_requested_at', 'created_at', 'created_by', 'updated_at']
  },
  {
    domain: 'tests', table: 'test_definitions', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'key', 'name_ar', 'name_fr', 'name_en', 'unit', 'canonical_unit',
      'seconds', 'enabled', 'created_at', 'updated_at'],
    from: { seconds: value => (value ? 60 : 0) },
    to: { seconds: value => Boolean(Number(value) > 0) }
  },
  {
    domain: 'sur20Barmes', table: 'sur20_barmes', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'gender', 'version', 'label', 'levels', 'warnings', 'active', 'archived',
      'created_at', 'created_by', 'replaced_version_id']
  },
  {
    domain: 'barmes', table: 'legacy_barmes', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'gender', 'label', 'version', 'rows', 'warnings', 'active', 'archived',
      'created_at', 'created_by', 'created_by_name']
  },
  {
    domain: 'students', table: 'students', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'training_year_id', 'section_id', 'code', 'first_name_ar', 'last_name_ar',
      'first_name_fr', 'last_name_fr', 'gender', 'birth_date', 'status', 'created_at', 'created_by', 'updated_at']
  },
  {
    domain: 'notes', table: 'student_notes', writable: true, deletable: true,
    columns: ['id', 'institution_id', 'student_id', 'author_id', 'body', 'created_at'],
    from: { body: 'text', created_at: 'at' },
    to: { text: 'body', at: 'created_at' }
  },
  {
    domain: 'results', table: 'results', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'student_id', 'training_year_id', 'test_key', 'result_date', 'raw', 'score',
      'mark', 'unit', 'comparison', 'warning', 'barme_system', 'barme_id', 'barme_version', 'barme_gender',
      'barme_snapshot', 'status', 'excluded', 'navette', 'source', 'recorded_by', 'recorded_at', 'updated_at',
      'status_updated_by', 'status_updated_at'],
    from: { result_date: 'date' },
    to: { date: 'result_date', barmeSnapshot: 'barme_snapshot' }
  },
  {
    domain: 'resultStatusHistory', table: 'result_status_history', writable: false, deletable: false,
    columns: ['id', 'institution_id', 'result_id', 'student_id', 'test_key', 'previous_status', 'new_status',
      'reason', 'actor_id', 'actor_name', 'occurred_at'],
    from: { occurred_at: 'at' }
  },
  {
    domain: 'attendance', table: 'attendance', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'student_id', 'training_year_id', 'section_id', 'attendance_date', 'status',
      'absence_reason', 'minutes_late', 'recorded_by', 'coach_name', 'created_at', 'updated_at'],
    from: { attendance_date: 'date' },
    to: { date: 'attendance_date' }
  },
  {
    domain: 'sessions', table: 'sessions', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'training_year_id', 'section_id', 'coach_id', 'coach_name', 'session_date',
      'start_time', 'end_time', 'duration_min', 'created_at'],
    from: { session_date: 'date', start_time: 'start', end_time: 'end' },
    to: { date: 'session_date', start: 'start_time', end: 'end_time' }
  },
  {
    domain: 'rehabHandled', table: 'rehab_handled', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'student_id', 'triggered_at', 'marked_by', 'marked_at'],
    from: { marked_by: 'by', marked_at: 'at' },
    to: { by: 'marked_by', at: 'marked_at' }
  },
  {
    domain: 'hooper', table: 'hooper', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'student_id', 'training_year_id', 'hooper_date', 'sleep', 'fatigue', 'pain',
      'stress', 'total', 'classification', 'recorded_by', 'recorded_at'],
    from: { hooper_date: 'date' },
    to: { date: 'hooper_date' }
  },
  {
    domain: 'measurements', table: 'measurements', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'student_id', 'training_year_id', 'measurement_date', 'weight_kg', 'height_cm',
      'bmi', 'bmi_category', 'age_years', 'recorded_by', 'recorded_at'],
    from: { measurement_date: 'date' },
    to: { date: 'measurement_date' }
  },
  {
    domain: 'testCancellations', table: 'test_cancellations', writable: true, deletable: true,
    columns: ['id', 'institution_id', 'training_year_id', 'test_key', 'reason', 'cancelled_by', 'cancelled_at']
  },
  {
    domain: 'conversations', table: 'conversations', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'title', 'created_by', 'created_at', 'updated_at']
  },
  {
    domain: 'messages', table: 'messages', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'conversation_id', 'sender_id', 'sender_name', 'body', 'created_at'],
    from: { conversation_id: 'conversationId' },
    to: { conversationId: 'conversation_id' }
  },
  {
    domain: 'programs', table: 'programs', writable: true, deletable: false,
    columns: ['id', 'institution_id', 'title', 'description', 'file_name', 'mime_type', 'size_bytes', 'storage_path',
      'version', 'archived', 'supersedes_id', 'uploaded_by', 'uploaded_by_name', 'uploaded_at', 'archived_at', 'updated_at'],
    from: { size_bytes: 'size', storage_path: 'storagePath', supersedes_id: 'replacesId' },
    to: { size: 'size_bytes', storagePath: 'storage_path', replacesId: 'supersedes_id' }
  },
  {
    domain: 'coachNotebook', table: 'coach_notebook', writable: true, deletable: true,
    columns: ['id', 'owner_id', 'institution_id', 'student_id', 'title', 'body', 'created_at', 'updated_at'],
    from: { body: 'text' },
    to: { text: 'body' }
  },
  {
    domain: 'invitations', table: 'invitations', writable: false, deletable: false,
    columns: ['id', 'email', 'name', 'role', 'institution_id', 'invited_by', 'invited_by_name', 'status',
      'created_at', 'expires_at', 'accepted_at', 'cancelled_at', 'last_sent_at', 'resend_count']
  },
  {
    domain: 'audit', table: 'audit_log', writable: false, deletable: false,
    columns: ['id', 'institution_id', 'actor_id', 'actor_name', 'action', 'entity_type', 'entity_id', 'old_value',
      'new_value', 'occurred_at'],
    from: { entity_type: 'entity', occurred_at: 'at' }
  },
  {
    domain: 'yearHistoryArchives', table: 'year_deletion_archive', writable: false, deletable: false,
    columns: ['id', 'institution_id', 'original_year_id', 'label', 'start_date', 'end_date', 'status', 'linked_counts',
      'deleted_by', 'deleted_at', 'reason', 'original_row', 'audit_preserved']
  },
  {
    domain: 'programHistoryArchives', table: 'program_deletion_archive', writable: false, deletable: false,
    columns: ['id', 'institution_id', 'original_program_id', 'title', 'file_name', 'mime_type', 'size_bytes',
      'storage_path', 'version', 'lineage', 'supersedes_id', 'archived_at', 'deleted_by', 'deleted_at', 'reason',
      'original_row', 'file_bytes_retained', 'audit_preserved']
  },
  {
    domain: 'ambiguousBarmeCleanupLog', table: 'barme_cleanup_log', writable: false, deletable: false,
    columns: ['id', 'institution_id', 'barme_id', 'barme_system', 'target_date', 'field_name', 'removed_value',
      'reason', 'removed_by', 'removed_at', 'historical_results_unchanged']
  }
]

const CONFIG_BY_DOMAIN = new Map(TABLES.map(config => [config.domain, config]))

// Tables that carry institution operational/private data. Platform Owner must not
// receive these rows before an institution is explicitly selected, and must only
// receive the selected institution's rows afterwards. Institution directory rows
// (`institutions`) remain visible platform-wide.
const OPERATIONAL_DOMAINS = new Set([
  'sections', 'trainingYears', 'tests', 'sur20Barmes', 'barmes', 'students', 'notes',
  'results', 'resultStatusHistory', 'attendance', 'sessions', 'rehabHandled',
  'hooper', 'measurements', 'testCancellations', 'conversations', 'messages',
  'programs', 'coachNotebook', 'yearHistoryArchives', 'programHistoryArchives',
  'ambiguousBarmeCleanupLog'
])

// Audit entities safe to expose in the platform-owner general snapshot. Mirrors the
// platform audit redaction boundary used by db.platformAuditFor().
const PLATFORM_AUDIT_ENTITIES = new Set(['database', 'institution'])

function isPlatformOwnerContext(context, profile) {
  const email = String(profile?.email || context?.email || '').toLowerCase()
  const id = profile?.id || context?.user_id || context?.id || null
  const role = normalizeRole(context?.role || profile?.platform_role || profile?.role)
  return role === 'platform_owner' && email === PLATFORM_OWNER_EMAIL && id === PLATFORM_OWNER_USER_ID
}

function applyOverride(target, sourceKey, override, value) {
  if (typeof override === 'function') {
    const mapped = override(value)
    if (mapped && typeof mapped === 'object' && !Array.isArray(mapped)) Object.assign(target, mapped)
    else target[sourceKey] = mapped
    return
  }
  if (override === null || override === undefined) return
  target[override] = value
}

function fromRemote(config, row) {
  const domainRow = {}
  for (const [column, value] of Object.entries(row || {})) {
    const genericKey = snakeToCamel(column)
    domainRow[genericKey] = value
    if (config.from && Object.prototype.hasOwnProperty.call(config.from, column)) {
      const override = config.from[column]
      if (typeof override === 'function') {
        const mapped = override(value)
        if (mapped && typeof mapped === 'object' && !Array.isArray(mapped)) Object.assign(domainRow, mapped)
        else domainRow[genericKey] = mapped
      } else if (override !== genericKey) {
        domainRow[override] = value
      }
    }
  }
  if (['date', 'startDate', 'endDate', 'birthDate', 'triggeredAt', 'targetDate'].some(key => key in domainRow)) {
    for (const key of ['date', 'startDate', 'endDate', 'birthDate', 'triggeredAt', 'targetDate']) {
      if (key in domainRow) domainRow[key] = normalizeDate(domainRow[key])
    }
  }
  return domainRow
}

function toRemote(config, row, previousRow = null) {
  const remote = {}
  for (const column of config.columns) {
    if (!(column in row)) {
      if (previousRow && column in previousRow && ['storage_path', 'logo_path'].includes(column)) remote[column] = previousRow[column]
      continue
    }
    let value = row[column]
    const genericKey = camelToSnake(column)
    let sourceKey = genericKey
    if (config.to) {
      for (const [domainKey, sqlColumn] of Object.entries(config.to)) {
        if (sqlColumn === column && domainKey in row) sourceKey = domainKey
      }
    }
    value = row[sourceKey]
    if (config.to && Object.prototype.hasOwnProperty.call(config.to, sourceKey)) {
      const override = config.to[sourceKey]
      if (typeof override === 'function') value = override(value)
      else if (override !== column && override in row) value = row[override]
    }
    if ((column === 'id' || column.endsWith('_id') || column.endsWith('_by')) && value && !isUuid(value)) value = null
    if (typeof value === 'undefined') value = null
    if (column.endsWith('_date') && value) value = normalizeDate(value)
    remote[column] = value
  }
  return remote
}

function replacementMap(draft) {
  const map = new Map()
  for (const config of TABLES) {
    if (!config.writable) continue
    for (const row of draft[config.domain] || []) {
      if (typeof row?.id === 'string' && !isUuid(row.id) && !map.has(row.id)) map.set(row.id, uuid())
    }
  }
  return map
}

function replaceIds(value, map, seen = new WeakSet()) {
  if (!map.size) return
  if (typeof value === 'string') {
    if (map.has(value)) return map.get(value)
    return value
  }
  if (!value || typeof value !== 'object' || seen.has(value)) return
  seen.add(value)
  if (Array.isArray(value)) {
    for (let index = 0; index < value.length; index += 1) value[index] = replaceIds(value[index], map, seen)
    return
  }
  for (const [key, child] of Object.entries(value)) value[key] = replaceIds(child, map, seen)
}

function mapUser({ authUser, profile, context, memberships, accessRows, institutions }) {
  const relevant = (memberships || []).filter(item => item.user_id === authUser.id)
  const membership = relevant.find(item => item.status === 'active')
    || relevant.find(item => item.status === 'pending')
    || relevant.find(item => item.status === 'rejected')
    || relevant[0]
  const rawRole = profile?.platform_role || profile?.role || membership?.role || context?.role || 'coach'
  const email = String(profile?.email || authUser.email || '').trim().toLowerCase()
  const role = rawRole === 'supervisor'
    ? (email === 'ayoubmalleh772@gmail.com' && authUser.id === 'beb2a281-9927-4de3-a791-5d734efe84c4' ? 'platform_owner' : (membership?.role || 'coach'))
    : normalizeRole(rawRole)
  const explicitAccess = (accessRows || []).map(item => item.institution_id).filter(Boolean)
  const createdAccess = (institutions || [])
    .filter(item => item.createdBy === authUser.id)
    .map(item => item.id)
    .filter(Boolean)
  // my_context() is the database-authoritative list produced by
  // accessible_institution_ids(). Include it directly so supervisor access
  // does not depend solely on the optional explicit-access table or on the
  // institutions SELECT response being the only source of creator access.
  const contextInstitutions = Array.isArray(context?.institution_ids) ? context.institution_ids : []
  const platformOwner = role === 'platform_owner'
    && email === 'ayoubmalleh772@gmail.com'
    && authUser.id === 'beb2a281-9927-4de3-a791-5d734efe84c4'
  // Platform Owner: read visibility covers all institutions in the platform
  // snapshot, but mutation scope remains explicit (grants/created-by). Do not
  // promote snapshot/context-visible institutions into institutionAccess; that
  // would blur the server-side read/write split.
  const snapshotInstitutions = platformOwner ? (institutions || []).map(item => item.id).filter(Boolean) : []
  const institutionAccess = Array.from(new Set([
    ...explicitAccess,
    ...createdAccess
  ].filter(Boolean)))
  const institutionId = membership?.institution_id || institutionAccess[0] || contextInstitutions[0] || null
  return {
    id: authUser.id,
    email: profile?.account_status === 'deleted' ? '' : (profile?.email || authUser.email || ''),
    name: profile?.full_name || profile?.email || authUser.email || '',
    role,
    legacyRole: profile?.legacy_role || null,
    roleNormalizedFrom: profile?.role_normalized_from || null,
    accountStatus: profile?.account_status || 'active',
    membershipStatus: profile?.account_status === 'suspended' || profile?.account_status === 'deleted'
      ? 'rejected'
      : (role === 'platform_owner' ? (context?.active === false ? 'pending' : 'active') : (membership?.status || (context?.active ? 'active' : 'pending'))),
    suspendedAt: profile?.suspended_at || null,
    deletedAt: profile?.deleted_at || null,
    membershipId: membership?.id || null,
    institutionId,
    institutionAccess,
    permissions: Array.isArray(context?.permissions) ? context.permissions : [],
    active: Boolean(context?.active),
    knownInstitutionIds: Array.from(new Set([
      ...contextInstitutions,
      ...institutionAccess,
      ...relevant.map(item => item.institution_id),
      ...(institutions || []).map(item => item.id)
    ])).filter(Boolean)
  }
}

async function signedUrl(repos, bucket, path) {
  if (!path || !bucket) return null
  try {
    return await repos.client.storage.from(bucket).createSignedUrl(path, 600).then(({ data, error }) => {
      if (error) throw error
      return data?.signedUrl || null
    })
  } catch {
    return null
  }
}

export function isRemotePersistenceEnabled() {
  return isSupabaseMode()
}

export async function loadSnapshot(options = {}) {
  if (!isSupabaseMode()) throw new Error('supabase_mode_required')
  const client = requireClient(getSupabase())
  const repos = createRepositories(client)
  repos.client = client

  const { data: authData, error: authError } = await client.auth.getUser()
  if (authError) throw authError
  if (!authData?.user) return { db: null, user: null, context: null, status: await getBackendStatus() }

  const context = await getContext()
  const contextRole = normalizeRole(context?.role)
  const authEmail = String(authData.user.email || '').toLowerCase()
  const isPO = contextRole === 'platform_owner'
    || (contextRole === 'supervisor' && authEmail === PLATFORM_OWNER_EMAIL && authData.user.id === PLATFORM_OWNER_USER_ID)
  const requestedScope = typeof options.institutionId === 'string' && options.institutionId ? options.institutionId : null
  // Platform Owner: no institution selected => platform-only snapshot. Selected
  // institution => only that institution's operational data. Non-PO keeps existing behavior.
  const poScoped = isPO
  const scopeInstitutionId = poScoped ? requestedScope : null

  const tableRequests = Object.fromEntries(await Promise.all(TABLES.map(async config => {
    // Never fetch invitation token hashes into the browser snapshot.
    const columns = config.table === 'invitations'
      ? 'id,institution_id,email,name,role,invited_by,invited_by_name,status,created_at,expires_at,accepted_at,cancelled_at,last_sent_at,resend_count,updated_at'
      : '*'
    if (poScoped && OPERATIONAL_DOMAINS.has(config.domain)) {
      if (!scopeInstitutionId) return [config.domain, []]
      // Private coach notebooks remain owner-only; never expose them in PO snapshots.
      if (config.domain === 'coachNotebook') return [config.domain, []]
      if (config.domain === 'audit') {
        const [institutionRows, platformRows] = await Promise.all([
          unwrap(client.from(config.table).select(columns).eq('institution_id', scopeInstitutionId).in('entity_type', [...PLATFORM_AUDIT_ENTITIES])),
          unwrap(client.from(config.table).select(columns).is('institution_id', null).in('entity_type', [...PLATFORM_AUDIT_ENTITIES]))
        ])
        const seen = new Set()
        const merged = []
        for (const row of [...(institutionRows || []), ...(platformRows || [])]) {
          if (!row?.id || seen.has(row.id)) continue
          seen.add(row.id)
          merged.push(row)
        }
        return [config.domain, merged]
      }
      return [config.domain, await unwrap(client.from(config.table).select(columns).eq('institution_id', scopeInstitutionId))]
    }
    if (poScoped && config.domain === 'audit' && !scopeInstitutionId) {
      const query = client.from(config.table).select(columns).in('entity_type', [...PLATFORM_AUDIT_ENTITIES])
      return [config.domain, await unwrap(query)]
    }
    return [config.domain, await repos.selectTable(config.table, columns)]
  })))
  const membershipRows = await repos.selectTable('institution_memberships')
  const accessRows = await repos.selectTable('supervisor_institution_access')
  const profileRows = await repos.selectTable('profiles')

  const membershipByUser = new Map()
  for (const membership of membershipRows || []) {
    const existing = membershipByUser.get(membership.user_id) || []
    existing.push(membership)
    membershipByUser.set(membership.user_id, existing)
  }
  const accessByUser = new Map()
  for (const access of accessRows || []) {
    const existing = accessByUser.get(access.user_id) || []
    existing.push(access.institution_id)
    accessByUser.set(access.user_id, existing)
  }
  const createdInstitutionsByUser = new Map()
  for (const institution of tableRequests.institutions || []) {
    if (!institution.created_by) continue
    const existing = createdInstitutionsByUser.get(institution.created_by) || []
    existing.push(institution.id)
    createdInstitutionsByUser.set(institution.created_by, existing)
  }

  const db = {
    version: 2,
    createdAt: new Date().toISOString(),
    users: (profileRows || []).map(row => {
      const memberships = membershipByUser.get(row.id) || []
      const membership = memberships.find(item => item.status === 'active')
        || memberships.find(item => item.status === 'pending')
        || memberships.find(item => item.status === 'rejected')
        || memberships[0]
      return {
        ...fromRemote({
          from: { full_name: 'name', created_at: 'createdAt', updated_at: 'updatedAt' }
        }, row),
        role: (() => {
          const rawRole = row.platform_role || row.role || membership?.role
          if (rawRole === 'supervisor') {
            return String(row.email || '').toLowerCase() === PLATFORM_OWNER_EMAIL && row.id === PLATFORM_OWNER_USER_ID
              ? 'platform_owner'
              : (membership?.role || 'coach')
          }
          return normalizeRole(rawRole)
        })(),
        accountStatus: row.account_status || 'active',
        membershipStatus: row.account_status === 'suspended' || row.account_status === 'deleted'
          ? 'rejected'
          : (membership?.status
            || ((() => {
              const rawRole = row.platform_role || row.role
              return rawRole === 'platform_owner'
                || (rawRole === 'supervisor' && String(row.email || '').toLowerCase() === PLATFORM_OWNER_EMAIL && row.id === PLATFORM_OWNER_USER_ID)
            })() ? 'active' : 'pending')),
        suspendedAt: row.suspended_at || null,
        deletedAt: row.deleted_at || null,
        institutionId: membership?.institution_id || (accessByUser.get(row.id) || [])[0]
          || (createdInstitutionsByUser.get(row.id) || [])[0] || null,
        explicitInstitutionAccess: Array.from(new Set(accessByUser.get(row.id) || [])),
        createdInstitutionIds: Array.from(new Set(createdInstitutionsByUser.get(row.id) || [])),
        institutionAccess: Array.from(new Set([
          ...(accessByUser.get(row.id) || []),
          ...(createdInstitutionsByUser.get(row.id) || [])
        ])),
        membershipId: membership?.id || null
      }
    })
  }
  for (const config of TABLES) db[config.domain] = (tableRequests[config.domain] || []).map(row => fromRemote(config, row))

  // Derived UI fields: private Storage paths become short-lived signed URLs.
  db.programs = await Promise.all((db.programs || []).map(async program => ({
    ...program,
    dataUrl: await signedUrl(repos, 'training-programs', program.storagePath)
  })))
  db.institutions = await Promise.all((db.institutions || []).map(async institution => ({
    ...institution,
    logoDataUrl: await signedUrl(repos, 'institution-logos', institution.logoPath)
  })))

  const user = mapUser({
    authUser: authData.user,
    profile: (profileRows || []).find(row => row.id === authData.user.id),
    context,
    memberships: membershipRows,
    accessRows,
    institutions: db.institutions
  })

  return {
    db: normalizeDB(db, { allowBootstrapDefaults: false }),
    user,
    context,
    status: await getBackendStatus()
  }
}

/**
 * Register a new institution in Supabase mode through one atomic RPC.
 *
 * Every authorization decision is made in SQL from auth.uid(): supervisor role,
 * platform.institutions.write, creator attribution and institution scope. The
 * browser supplies only the four display fields. created_by is not sent, no
 * supervisor_institution_access row is inserted, and no second RPC is used for
 * seeding. A failure inside the RPC rolls back the institution insert and its
 * defaults together.
 */
export async function createInstitutionRemote(db, actor, data = {}) {
  if (!isSupabaseMode()) throw new Error('supabase_mode_required')
  const client = requireClient(getSupabase())
  const prepared = prepareInstitution(db, actor, data)
  if (!prepared.ok) {
    const error = new Error(prepared.error)
    error.code = prepared.error
    throw error
  }

  const repos = createRepositories(client)
  repos.client = client
  const row = await repos.createInstitution({
    code: prepared.institution.code,
    nameAr: prepared.institution.nameAr,
    nameFr: prepared.institution.nameFr,
    nameEn: prepared.institution.nameEn
  })

  const config = TABLES.find(item => item.domain === 'institutions')
  return { ...prepared.institution, ...fromRemote(config, row) }
}

async function uploadInstitutionLogo(repos, institutionId, logo) {
  const { bytes, contentType } = dataUrlToBytes(logo.dataUrl)
  const safeName = String(logo.fileName || 'logo').replace(/[^a-zA-Z0-9._-]/g, '_').slice(-80)
  const path = `${institutionId}/${Date.now()}-${safeName}`
  const { error } = await repos.client.storage.from('institution-logos')
    .upload(path, bytes, { contentType, upsert: false })
  if (error) throw error
  await repos.insertRows('institution_logo_history', [{
    institution_id: institutionId,
    storage_path: path,
    uploaded_by: logo.uploadedBy || null
  }])
  return path
}

async function uploadProgramFile(repos, program) {
  const { bytes, contentType } = dataUrlToBytes(program.dataUrl)
  return repos.uploadProgramFile(program.institutionId, program.fileName, bytes, contentType)
}

function changedPairs(draftRows, previousRows) {
  const previousById = new Map((previousRows || []).map(row => [row.id, row]))
  const draftById = new Map((draftRows || []).map(row => [row.id, row]))
  const changed = []
  for (const [id, row] of draftById) {
    const previous = previousById.get(id)
    if (!previous || JSON.stringify(row) !== JSON.stringify(previous)) changed.push({ row, previous })
  }
  const removed = (previousRows || []).filter(row => !draftById.has(row.id)).map(row => row.id)
  return { changed, removed }
}

async function persistDerivedRows(repos, draft, previous) {
  const previousConversations = new Map((previous.conversations || []).map(row => [row.id, row]))
  const participantRows = []
  for (const conversation of draft.conversations || []) {
    const before = previousConversations.get(conversation.id)?.participantIds || []
    const after = conversation.participantIds || []
    for (const userId of after) {
      if (!isUuid(userId) || before.includes(userId)) continue
      participantRows.push({
        conversation_id: conversation.id,
        institution_id: conversation.institutionId,
        user_id: userId
      })
    }
  }
  if (participantRows.length) await repos.insertRows('conversation_participants', participantRows)

  const previousMessages = new Map((previous.messages || []).map(row => [row.id, row]))
  const readRows = []
  for (const message of draft.messages || []) {
    const before = previousMessages.get(message.id)?.readBy || []
    for (const userId of message.readBy || []) {
      if (!isUuid(userId) || before.includes(userId)) continue
      readRows.push({ message_id: message.id, user_id: userId })
    }
  }
  if (readRows.length) await repos.insertRows('message_reads', readRows)
}

export async function persistMutations(draft, previous, options = {}) {
  if (!isSupabaseMode()) throw new Error('supabase_mode_required')
  const client = requireClient(getSupabase())
  const repos = createRepositories(client)
  repos.client = client
  const ids = replacementMap(draft)
  replaceIds(draft, ids)

  const plans = []
  const unsupportedDeletes = []
  const rpcManagedDeletes = new Set(['trainingYears', 'programs'])
  for (const config of TABLES) {
    if (!config.writable) continue
    const pair = changedPairs(draft[config.domain] || [], previous?.[config.domain] || [])
    if (pair.removed.length && !config.deletable && !rpcManagedDeletes.has(config.domain)) {
      unsupportedDeletes.push(config.domain)
    }
    plans.push({ config, ...pair })
  }
  if (unsupportedDeletes.length) {
    const error = new Error(`remote_delete_not_supported: ${unsupportedDeletes.join(', ')}`)
    error.code = 'remote_delete_not_supported'
    error.domains = unsupportedDeletes
    throw error
  }

  for (const { config, changed, removed } of plans) {
    if (config.domain === 'trainingYears') {
      // These lifecycle operations must use their audited, permission-checked
      // RPCs; direct client upserts/deletes would bypass database attribution.
      const deletionRequests = changed.filter(({ row, previous: before }) =>
        row.deletionPending && !before?.deletionPending
      )
      for (const { row } of deletionRequests) await repos.requestYearDeletion(row.id)
      const regularChanges = changed.filter(({ row, previous: before }) =>
        !(row.deletionPending && !before?.deletionPending)
      )
      for (const id of removed) await repos.permanentlyDeleteYear(id, 'PERMANENT_DELETE')
      if (regularChanges.length) {
        await repos.upsertRows(config.table, regularChanges.map(({ row, previous: before }) =>
          toRemote(config, row, before ? toRemote(config, before) : null)
        ))
      }
      continue
    }
    if (config.domain === 'programs' && removed.length) {
      for (const id of removed) await repos.permanentlyDeleteProgram(id, 'PERMANENT_DELETE')
    } else if (removed.length) {
      await repos.deleteRows(config.table, removed)
    }
    if (!changed.length) continue

    if (config.domain === 'rehabHandled') {
      const additions = changed.filter(({ previous: before }) => !before)
      for (const { row } of additions) {
        await repos.markRehabHandled(row.studentId, row.triggeredAt)
      }
      const updates = changed.filter(({ previous: before }) => before)
      if (updates.length) {
        await repos.upsertRows(config.table, updates.map(({ row, previous: before }) =>
          toRemote(config, row, before ? toRemote(config, before) : null)
        ))
      }
      continue
    }

    if (config.domain === 'institutions') {
      // Direct institution insertion is disabled. Creation must use the atomic
      // app.create_institution RPC so creator attribution and seeding cannot be
      // split into separate, partially successful client operations.
      if (changed.some(({ previous: before }) => !before)) {
        const error = new Error('institution_creation_requires_rpc')
        error.code = 'institution_creation_requires_rpc'
        throw error
      }
      const updates = []
      for (const { row, previous: before } of changed) {
        const remote = toRemote(config, row, before ? toRemote(config, before) : null)
        if (row.logo?.dataUrl && String(row.logo.dataUrl).startsWith('data:')) {
          remote.logo_path = await uploadInstitutionLogo(repos, row.id, row.logo)
        }
        // created_by is immutable and was already verified by the database
        // trigger. Do not include it in an UPDATE payload.
        delete remote.created_by
        delete remote.created_at
        updates.push(remote)
      }
      await repos.updateRows(config.table, updates)
      continue
    }

    const rows = []
    for (const { row, previous: before } of changed) {
      const remote = toRemote(config, row, before ? toRemote(config, before) : null)
      if (config.domain === 'programs') {
        if (typeof row.dataUrl === 'string' && row.dataUrl.startsWith('data:')) {
          remote.storage_path = await uploadProgramFile(repos, row)
        }
      }
      rows.push(remote)
    }
    await repos.upsertRows(config.table, rows)
  }

  await persistDerivedRows(repos, draft, previous || {})
  return loadSnapshot(options)
}

export async function persistProfileName(fullName) {
  if (!isSupabaseMode()) throw new Error('supabase_mode_required')
  const repos = createRepositories(requireClient(getSupabase()))
  return repos.updateMyProfile(fullName)
}
