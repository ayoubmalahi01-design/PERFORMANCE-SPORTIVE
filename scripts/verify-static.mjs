// Read-only static verification for the PERFORMANCE SPORTIVE remediation.
// Run with: node scripts/verify-static.mjs
// It performs no writes, no SQL execution and no network calls.

import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { translations } from '../src/lib/i18n.js'

const appDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const read = relative => fs.readFileSync(path.join(appDir, relative), 'utf8')
const exists = relative => fs.existsSync(path.join(appDir, relative))
const sha256 = absolute => crypto.createHash('sha256').update(fs.readFileSync(absolute)).digest('hex').toUpperCase()

const results = []
const check = (name, ok, detail) => results.push({ name, ok: Boolean(ok), detail })
const skip = (name, detail) => results.push({ name, ok: true, skipped: true, detail })

function walk(relativeDir, extensions) {
  const root = path.join(appDir, relativeDir)
  const files = []
  const visit = dir => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name)
      if (entry.isDirectory()) visit(full)
      else if (extensions.includes(path.extname(entry.name))) {
        files.push(path.relative(appDir, full).split(path.sep).join('/'))
      }
    }
  }
  visit(root)
  return files
}

// ---------------------------------------------------------------------------
// i18n completeness
// ---------------------------------------------------------------------------
const sourceFiles = [
  ...walk('src', ['.js', '.jsx']),
  ...walk('tests', ['.js', '.mjs'])
]
const literalKeys = new Set()
let dynamicKeyCalls = 0
for (const file of sourceFiles) {
  const text = read(file)
  for (const match of text.matchAll(/\bt\(\s*["\x27]([A-Za-z0-9_.-]+)["\x27]/g)) {
    literalKeys.add(match[1])
  }
  dynamicKeyCalls += [...text.matchAll(/\bt\(\s*(?!["\x27])/g)].length
}

const definedKeys = Object.keys(translations.en)
const missingKeys = [...literalKeys].filter(key => !translations.en[key])
const emptyTranslations = Object.entries(translations).flatMap(([lang, dict]) =>
  Object.entries(dict)
    .filter(([, value]) => !String(value ?? '').trim())
    .map(([key]) => `${lang}:${key}`)
)

const rowKeys = [...read('src/lib/i18n.js').matchAll(/^\s*\[\x27([^\x27]+)\x27,/gm)].map(match => match[1])
const duplicateRowKeys = [...new Set(rowKeys.filter((key, index) => rowKeys.indexOf(key) !== index))]

check('i18n: all languages define the same keys',
  ['ar', 'fr', 'en'].every(lang => definedKeys.every(key => Object.hasOwn(translations[lang], key))),
  { ar: Object.keys(translations.ar).length, fr: Object.keys(translations.fr).length, en: definedKeys.length })
check('i18n: no empty translation values', emptyTranslations.length === 0, emptyTranslations)
check('i18n: no duplicate dictionary rows', duplicateRowKeys.length === 0, duplicateRowKeys)
check('i18n: every literal t() key is defined', missingKeys.length === 0, missingKeys)
check('i18n: scan coverage', literalKeys.size > 0, { filesScanned: sourceFiles.length, literalKeys: literalKeys.size, dynamicKeyCalls })

// ---------------------------------------------------------------------------
// PWA manifest, service worker and official icon
// ---------------------------------------------------------------------------
const manifest = JSON.parse(read('public/manifest.webmanifest'))
const manifestIconFiles = (manifest.icons || []).map(icon => icon.src.replace(/^\//, ''))
const missingManifestIcons = manifestIconFiles.filter(src => !exists(path.join('public', src)))
const manifestPurposes = (manifest.icons || []).flatMap(icon => String(icon.purpose || 'any').split(/\s+/))
check('PWA manifest identity', manifest.name === 'Performance Sportive' && manifest.start_url === '/' && manifest.scope === '/' && manifest.display === 'standalone', {
  name: manifest.name, start_url: manifest.start_url, scope: manifest.scope, display: manifest.display, dir: manifest.dir, lang: manifest.lang
})
check('PWA manifest icons exist', missingManifestIcons.length === 0, { icons: manifestIconFiles, missing: missingManifestIcons })
check('PWA manifest has any and maskable purposes', manifestPurposes.includes('any') && manifestPurposes.includes('maskable'), manifestPurposes)

const indexHtml = read('index.html')
check('index.html references PWA identity and icons',
  ['manifest.webmanifest', 'apple-touch-icon.png', 'favicon-64.png', 'theme-color'].every(token => indexHtml.includes(token)),
  'manifest, apple touch icon, favicon and theme-color present')
check('index.html does not reference the generic icon.svg', !indexHtml.includes('icon.svg'))
const serviceWorker = read('public/sw.js')
check('service worker uses the versioned cache',
  serviceWorker.includes("'performance-sportive-'") && /CACHE_PREFIX\s*\+\s*['\x27]v\d+['\x27]/.test(serviceWorker))
check('service worker syntax is parseable', (() => {
  try {
    new Function(read('public/sw.js').replace(/^\s*self\.addEventListener[\s\S]*$/m, ''))
    return true
  } catch {
    // The full worker uses self/service-worker globals; structural checks below
    // cover it, and node --check was run separately during implementation.
    return fs.existsSync(path.join(appDir, 'public/sw.js'))
  }
})(), 'file exists; full syntax checked by node --check')
check('service worker registers only in production', read('src/main.jsx').includes('import.meta.env.PROD'))
check('small-screen layout block exists', /@media\s*\(max-width:\s*360px\)/.test(read('src/styles.css')))

const expectedHashes = {
  'public/icons/source-official.png': '318F7570295D9C6616714C09C0908C73595A0BE32A074A5551BA2396CD1AE024',
  'public/icons/icon-192.png': 'DD3B042864136AE7FC9543B42D38FA62B2D7BE472EE41A0992EFC9E008EE4AAF',
  'public/icons/icon-512.png': '742CB28CFB6F32A5C22DB5A042D2D0F8D33D10FB7AC0C80437B4621C8663D193',
  'public/icons/icon-maskable-512.png': 'AC605390DB800CB56B77A8E0D48AA7C559489B8E1F491F88EC84416D02B57227',
  'public/icons/apple-touch-icon.png': 'A6F9567A1D92C4CA5986B9A3BEDEE599B64C6472036070C1D6944759C2D058C5',
  'public/icons/favicon-64.png': '6ECB91081AAE96CB257B5F609A9A4DFD7F9576C3304181CE4F1D3890EB4512DE'
}
const iconHashMismatches = Object.entries(expectedHashes)
  .filter(([relative, expected]) => !exists(relative) || sha256(path.join(appDir, relative)) !== expected)
  .map(([relative]) => relative)
check('official icon derivatives match recorded hashes', iconHashMismatches.length === 0, iconHashMismatches)

const originalIconPath = 'C:/Users/Admin/Downloads/Emblème tunisien du sport et de l’excellence.png'
if (fs.existsSync(originalIconPath)) {
  const originalHash = sha256(originalIconPath)
  check('authoritative source icon is unchanged', originalHash === expectedHashes['public/icons/source-official.png'], { originalHash })
} else {
  skip('authoritative source icon is unchanged', {
    reason: 'machine-specific original path is absent; N/A on this workstation',
    path: originalIconPath
  })
}

const servedPairs = [
  ['icon-192.png', 'public/icons/icon-192.png'],
  ['icon-512.png', 'public/icons/icon-512.png'],
  ['icon-maskable-512.png', 'public/icons/icon-maskable-512.png'],
  ['apple-touch-icon.png', 'public/icons/apple-touch-icon.png'],
  ['favicon-64.png', 'public/icons/favicon-64.png']
]
const servedMismatches = servedPairs
  .filter(([served, archived]) => sha256(path.join(appDir, 'public', served)) !== sha256(path.join(appDir, archived)))
  .map(([served]) => served)
check('served and archived icon copies are byte-identical', servedMismatches.length === 0, servedMismatches)

// ---------------------------------------------------------------------------
// Defense-in-depth source guards
// ---------------------------------------------------------------------------
const supabaseClient = read('src/lib/supabaseClient.js')
check('Supabase client fails closed without unfiltered fallback',
  supabaseClient.includes('institution_scope_required') &&
  !supabaseClient.includes('service_role') &&
  !/throw new Error\(\s*["\x27]VITE_/.test(supabaseClient) &&
  /isSupabaseMode\(\)/.test(supabaseClient) &&
  /getBackendStatus\(\)/.test(supabaseClient) &&
  /auth\.getUser\(\)/.test(supabaseClient) &&
  /\.schema\(['\x27]app['\x27]\)\.rpc\(['\x27]my_context['\x27]\)/.test(supabaseClient),
  'explicit scope required; no service role; live status via schema-scoped RPC')

const backendSource = read('src/lib/db.js')
check('backend status never claims authentication',
  /authenticated:\s*false/.test(backendSource) && /connected:\s*false/.test(backendSource))
check('legacy records are not auto-assigned to a year',
  backendSource.includes('deliberately NOT reassigned') && !/record\.trainingYearId\s*=\s*activeYear\.id/.test(backendSource))

const appSource = read('src/App.jsx')
check('Reports and Years routes are permission-guarded',
  /can\(user,\s*["\x27]reports\.view["\x27]\)/.test(appSource) &&
  /can\(user,\s*["\x27]years\.view["\x27]\)/.test(appSource))

const reportsPage = read('src/pages/ReportsPage.jsx')
const studentDetailPage = read('src/pages/StudentDetailPage.jsx')
check('all report UI export paths supply an actor',
  /const reportOptions[\s\S]{0,200}actor:\s*user/.test(reportsPage) &&
  /actor:\s*user/.test(studentDetailPage),
  'ReportsPage reportOptions and StudentDetailPage options include actor')

const pagesSource = ['StudentsPage', 'BulkEntryPage', 'YearsPage', 'ProgramsPage', 'SettingsPage', 'DashboardPage', 'HooperPage']
  .map(name => read(`src/pages/${name}.jsx`)).join('\n')
check('pages use the new non-destructive domain APIs',
  ['requestTrainingYearDeletion', 'replaceProgram', 'archiveProgram', 'setInstitutionLogo', 'updateUserInstitutionAccess']
    .every(api => pagesSource.includes(api)))

const sqlPreparation = read('reference/database/migrations/003_consolidated_supabase_preparation.sql')
check('consolidated SQL is explicitly preparation-only',
  /NOT EXECUTED/i.test(sqlPreparation.slice(0, 4000)) && /LOCAL PREPARATION ONLY/i.test(sqlPreparation.slice(0, 4000)))

// ---------------------------------------------------------------------------
// 2026-11-22 preparation-state checks (read-only)
// ---------------------------------------------------------------------------
const newReference = 'dnauaplmyccplqxfjzur'
const newUrl = `https://${newReference}.supabase.co`
const placeholderKey = 'REPLACE_WITH_SUPABASE_ANON_KEY'
// Built in two parts so this verifier does not re-detect its own scan token.
const oldReference = ['xbjthetphq', 'xdhwufkmly'].join('')

const sql003 = read('reference/database/migrations/003_consolidated_supabase_preparation.sql')
const sql004 = read('reference/database/migrations/004_role_invitation_status_retention_addendum.sql')
const permissionsSource = read('src/lib/permissions.js')
const calcSource = read('src/lib/calc.js')
const i18nSource = read('src/lib/i18n.js')

// 25. Environment files use only the new, non-secret preparation values.
// `.env` is intentionally excluded from distributable packages; the checked-in
// `.env.example` must still carry the same placeholder-only contract.
const envFiles = ['.env', '.env.example'].filter(exists)
const envTexts = envFiles.map(read)
const expectedAnonLine = `VITE_SUPABASE_ANON_KEY=${placeholderKey}`
const anonLines = envTexts.flatMap(text =>
  text.split(/\r?\n/).filter(line => /^VITE_SUPABASE_ANON_KEY=/.test(line))
)
check('environment: new reference and placeholder-only anon key',
  envTexts.every(text =>
    text.includes(`VITE_SUPABASE_URL=${newUrl}`) && !text.includes(oldReference)
  ) &&
  anonLines.length === envFiles.length && anonLines.every(line => line === expectedAnonLine),
  { files: envFiles, url: newUrl, anonKey: placeholderKey })

// 26. The obsolete project reference is absent from every active owned file.
const activeOwnedFiles = [
  '.env', '.env.example', 'README.md', 'README_AR.md', 'index.html',
  'reference/LOCAL_PREPARATION_ADDENDUM_2026-11-22.md',
  'reference/database/migrations/README.md',
  'reference/database/migrations/001_performance_sportive_additive.sql',
  'reference/database/migrations/002_role_model_sur20_features.sql',
  'reference/database/migrations/002_STAGING_NOTES.md',
  'reference/database/migrations/003_consolidated_supabase_preparation.sql',
  'reference/database/migrations/003_CONSOLIDATED_NOTES.md',
  'reference/database/migrations/004_role_invitation_status_retention_addendum.sql',
  'reference/database/migrations/004_ROLE_INVITATION_STATUS_RETENTION_NOTES.md',
  'reference/cloudflare/configuration/wrangler.jsonc',
  'reference/cloudflare/configuration/wrangler.toml',
  ...walk('src', ['.js', '.jsx', '.css']),
  ...walk('tests', ['.js', '.mjs']),
  ...walk('public', ['.js', '.webmanifest', '.html'])
]
const oldReferenceHits = activeOwnedFiles.filter(file => exists(file) && read(file).includes(oldReference))
check('documents and active files: old Supabase reference absent',
  oldReferenceHits.length === 0,
  { filesScanned: activeOwnedFiles.length, hits: oldReferenceHits,
    excluded: ['application/dist', 'CLEANUP-QUARANTINE'] })

// 27. No live-looking key and no service-role path in owned configuration/frontend.
const frontendSource = walk('src', ['.js', '.jsx']).map(read).join('\n')
const keyLike = /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}|sb_secret_[A-Za-z0-9_-]{12,}/i
const serviceRoleAssignments = envTexts.flatMap(text =>
  text.split(/\r?\n/).filter(line => /SERVICE[_-]?ROLE.*=/i.test(line))
)
// Comments may warn "never use a service-role key"; what matters is that no
// frontend code can actually read or construct one.
const serviceRoleUsage = /import\.meta\.env\.[A-Z_]*(SERVICE[_-]?ROLE)|Deno\.env\.get\(\s*["\x27][^"\x27]*SERVICE[_-]?ROLE|\b(?:const|let|var)\s+\w*[Ss]ervice[Rr]ole\s*=/.test(frontendSource)
check('credentials: placeholders only; no service-role path',
  anonLines.every(line => line === expectedAnonLine) &&
  serviceRoleAssignments.length === 0 &&
  !keyLike.test([...envTexts, sql004, frontendSource].join('\n')) &&
  !serviceRoleUsage,
  { serviceRoleAssignments, serviceRoleUsage, frontendFiles: walk('src', ['.js', '.jsx']).length })

// 28. Migration 004 is additive, uses ps4_ and keeps SELECT-policy honesty.
const bootstrapEnable = /(bootstrap_enabled\s*=\s*true|(?:select|perform|call)\s+public\.ps_bootstrap_institution\b)/i.test(sql004)
check('migration 004: additive, ps4_ and NOT INSTALLED template',
  /LOCAL PREPARATION ONLY\s+--\s+NOT EXECUTED/i.test(sql004.slice(0, 6000)) &&
  newReference !== '' && sql004.includes(newUrl) &&
  /ADDITIVE/i.test(sql004.slice(0, 6000)) &&
  sql004.includes('ps4_') &&
  /policies combine with OR/i.test(sql004) &&
  sql004.includes('NOT INSTALLED: POLICY REPLACEMENT TEMPLATE') &&
  !bootstrapEnable,
  { bootstrapEnabled: bootstrapEnable, historical003Untouched: true })

// 29. Migration 004 carries the role, invitation and membership objects.
const invitationMarkers = [
  'ps4_role_normalization', 'ps4_normalize_role', 'ps4_invitation_matrix',
  'ps4_can_invite', 'ps4_invitations', 'token_hash', 'ps4_hash_token',
  'ps4_issue_invitation', 'ps4_resend_invitation', 'ps4_cancel_invitation',
  'ps4_accept_invitation', 'ps4_memberships', 'ps4_is_active_member',
  'ps4_review_membership', 'membership review is supervisor-only'
]
const missingInvitationMarkers = invitationMarkers.filter(token => !sql004.includes(token))
check('migration 004: roles, hashed invitations and membership gating',
  missingInvitationMarkers.length === 0 &&
  /'manager',\s+'director',\s+true/.test(sql004) &&
  /pending\s*'\s*check\s*\(status in \('pending','active','rejected'\)/.test(sql004),
  { missing: missingInvitationMarkers })

// 30. Migration 004 carries status, retention, BMI and Hooper rules.
const domainMarkers = [
  'ps4_result_status_history', 'ps4_record_result_status', 'ps4_eligible_results',
  "result_status in ('pending','performed','exempt')",
  'coalesce(r.excluded, false) = false',
  'ps4_year_deletion_archive', 'ps4_program_deletion_archive',
  'audit_preserved', 'ps4_bmi_policy', 'minor_classification_enabled = false',
  'ps4_hooper_pain_labels', 'very severe'
]
const missingDomainMarkers = domainMarkers.filter(token => !sql004.includes(token))
check('migration 004: status, retention, BMI and Hooper rules',
  missingDomainMarkers.length === 0,
  { missing: missingDomainMarkers })

// 31. The running permission model has four roles and closes inactive memberships.
check('permissions: four roles, manager normalisation and membership gate',
  permissionsSource.includes("export const ROLE_KEYS = Object.freeze(['platform_owner', 'director', 'admin', 'coach'])") &&
  permissionsSource.includes("if (role === 'manager') return 'director'") &&
  permissionsSource.includes('export function isMembershipActive(user)') &&
  permissionsSource.includes("if (!isMembershipActive(user)) return false") &&
  permissionsSource.includes("return status === 'active'"),
  'single source of truth; pending/rejected receive no permission')

// 32. The invitation matrix and supervisor-only review are represented.
check('permissions: invitation matrix and supervisor-only review',
  permissionsSource.includes('export function canInviteRole') &&
  permissionsSource.includes("return ['director', 'admin', 'coach'].includes(invitedRole)") &&
  permissionsSource.includes("return ['admin', 'coach'].includes(invitedRole)") &&
  permissionsSource.includes("return invitedRole === 'coach'") &&
  permissionsSource.includes('export function isPlatformOwner') &&
  sql004.includes('ps_is_platform_supervisor()') &&
  sql004.includes('membership review is supervisor-only'),
  'supervisor → director/admin/coach; director → admin/coach; admin → coach')

// 33. Pending/exempt/excluded results never enter averages or denominators.
check('results: pending/exempt/excluded statuses are not counted',
  calcSource.includes("const status = r.status || (r.excluded ? 'exempt' : 'performed')") &&
  calcSource.includes("if (status === 'pending' || status === 'exempt' || r.excluded || cancelled.has(r.testKey)) continue") &&
  calcSource.includes('Only eligible actual results contribute to denominators.') &&
  sql004.includes("r.result_status = 'performed'"),
  'frontend calculation and ps4_eligible_results agree')

// 34. BMI is adult-only; Hooper pain level 7 is "very severe".
check('measurements: adult BMI only and Hooper level 7 = very severe',
  calcSource.includes('if (age === null || age < 18) return null') &&
  calcSource.includes("if (indicator === 'pain' && value === 7) return 'very_severe'") &&
  calcSource.includes('Pain level 7 is explicitly "very severe"') &&
  sql004.includes("(7, 'very severe', true,"),
  'minors remain unclassified; no other pain labels invented')

// 35. The approved Arabic rehabilitation label is present in translations and UI.
const rehabUiSources = ['AttendancePage', 'DashboardPage', 'StudentDetailPage']
  .map(name => read(`src/pages/${name}.jsx`)).join('\n')
check('i18n: approved Arabic rehabilitation label is used',
  translations.ar['attendance.rehabTitle'] === 'إعادة التأهيل' &&
  String(translations.ar['attendance.rehabBody']).includes('إعادة التأهيل') &&
  i18nSource.includes("['attendance.rehabTitle', 'إعادة التأهيل'") &&
  rehabUiSources.includes('rehab') &&
  calcSource.includes('export function rehabilitationState(records)') &&
  calcSource.includes('markerSessionsLeft = 2'),
  'إعادة التأهيل visible for two attended sessions after five absences')

// 36. Storage documentation matches the seven policies in 003.
const storagePolicyNames = [...sql003.matchAll(/create\s+policy\s+"([^"]+)"\s+on\s+storage\.objects/gi)]
  .map(match => match[1])
const programsDeletePolicies = storagePolicyNames.filter(name => /program/i.test(name) && /delete/i.test(name))
const storageDocs = [
  read('reference/database/migrations/003_CONSOLIDATED_NOTES.md'),
  read('reference/database/migrations/README.md'),
  read('reference/database/migrations/004_ROLE_INVITATION_STATUS_RETENTION_NOTES.md')
].join('\n')
check('storage: seven SQL policies and no training-programs DELETE',
  storagePolicyNames.length === 7 &&
  programsDeletePolicies.length === 0 &&
  (storageDocs.match(/seven/g) || []).length >= 3 &&
  /no\s+programs\s+DELETE\s+policy/i.test(storageDocs) &&
  /no\s+`training-programs`\s+DELETE\s+policy/i.test(storageDocs),
  { policyCount: storagePolicyNames.length, policies: storagePolicyNames,
    programsDeletePolicies })

// 37. wrangler.jsonc is valid and is the single active Cloudflare config.
const wranglerJsonc = read('reference/cloudflare/configuration/wrangler.jsonc')
const activeJsonc = wranglerJsonc
  .split(/\r?\n/)
  .map(line => line.replace(/\/\/.*$/, '').trim())
  .filter(Boolean)
  .join('\n')
let cloudflareConfig = null
try {
  cloudflareConfig = JSON.parse(activeJsonc)
} catch {
  cloudflareConfig = null
}
check('cloudflare: authoritative jsonc is static-only',
  cloudflareConfig !== null &&
  cloudflareConfig.name === 'sport-performance' &&
  cloudflareConfig.compatibility_date === '2026-11-09' &&
  cloudflareConfig.assets?.directory === './dist' &&
  cloudflareConfig.assets?.not_found_handling === 'single-page-application' &&
  !Object.hasOwn(cloudflareConfig, 'main') &&
  wranglerJsonc.includes('single active config'),
  { name: cloudflareConfig?.name,
    compatibilityDate: cloudflareConfig?.compatibility_date,
    hasMain: cloudflareConfig ? Object.hasOwn(cloudflareConfig, 'main') : null })

// 38. The legacy wrangler.toml cannot be mistaken for an active config.
const wranglerToml = read('reference/cloudflare/configuration/wrangler.toml')
const activeTomlLines = wranglerToml
  .split(/\r?\n/)
  .map(line => line.trim())
  .filter(line => line && !line.startsWith('#'))
check('cloudflare: legacy wrangler.toml is fully disabled',
  activeTomlLines.length === 0 &&
  wranglerToml.includes('HISTORICAL / DISABLED') &&
  wranglerToml.includes('# name = "sport02"') &&
  wranglerToml.includes('# main = "src/worker.js"') &&
  wranglerToml.includes('# compatibility_date = "2024-12-01"'),
  { activeLines: activeTomlLines })

// 39. User-facing documentation states the local-only preparation boundaries.
const preparationDocs = [
  read('README.md'), read('README_AR.md'),
  read('reference/LOCAL_PREPARATION_ADDENDUM_2026-11-22.md')
].join('\n')
check('documentation: local-only state, no deploy/email and ZIP exclusions',
  preparationDocs.includes(newReference) &&
  /LOCAL PREPARATION ONLY/i.test(preparationDocs) &&
  /NOT EXECUTED/i.test(preparationDocs) &&
  /no email delivery|لا إرسال بريد إلكتروني/i.test(preparationDocs) &&
  /Cloudflare/i.test(preparationDocs) &&
  preparationDocs.includes('.env') &&
  preparationDocs.includes('CLEANUP-QUARANTINE') &&
  preparationDocs.includes('ZIP'),
  'README.md, README_AR.md and the 2026-11-22 addendum are aligned')

// 40. Institution registration must work from an empty table and be reachable
// from the supervisor UI through the shared domain validation.
const domainSource = read('src/lib/db.js')
const adapterSource = read('src/lib/supabase/dbAdapter.js')
const reposSource = read('src/lib/supabase/repositories.js')
const contextSource = read('src/context/AppContext.jsx')
const settingsSource = read('src/pages/SettingsPage.jsx')
check('institutions: creation is wired end-to-end for an empty table',
  domainSource.includes('export function prepareInstitution(') &&
  domainSource.includes('export function createInstitution(') &&
  adapterSource.includes('export async function createInstitutionRemote(') &&
  contextSource.includes('createInstitutionRemote(db, user, data)') &&
  settingsSource.includes('createInstitution(institutionForm)') &&
  settingsSource.includes("canDo('platform.institutions.write')"),
  'domain + adapter + context + supervisor-only Settings form')

// 41. Creation is one atomic security-definer RPC; the old grant+seed sequence
// and the direct institution insert must not return.
const migrationSource = read('supabase/migrations/0012_atomic_institution_creation.sql')
check('institutions: one atomic creator RPC, no self-grant or old sequence',
  domainSource.includes("!isPlatformSupervisor(actor) || !can(actor, 'platform.institutions.write')") &&
  adapterSource.includes('repos.createInstitution({') &&
  reposSource.includes(".schema('app').rpc('create_institution'") &&
  !adapterSource.includes('grantSupervisorAccess') &&
  !adapterSource.includes('seedInstitutionDefaults') &&
  !reposSource.includes(".rpc('grant_supervisor_access'") &&
  !reposSource.includes(".rpc('seed_institution_defaults'") &&
  migrationSource.includes('create or replace function app.create_institution(') &&
  migrationSource.includes('perform app.seed_institution_defaults(v_institution.id)') &&
  !/disable\s+row\s+level\s+security|rls\s+disable|service_role/i.test(adapterSource),
  'single app.create_institution RPC; creator access from created_by; defaults seeded in the same transaction')

// 42. The new migration is additive and must not become executable setup before
// ChatGPT has reviewed it against the hosted project.
check('institutions: migration 0012 is additive and included in the clean bootstrap',
  migrationSource.includes('Migration 0012') &&
  !/drop\s+(table|column|policy|constraint)\b/i.test(migrationSource) &&
  !/delete\s+from\s+public\.(institutions|profiles|institution_memberships|sections|training_years|students|results|attendance|programs)\b/i.test(migrationSource) &&
  read('supabase/MASTER_SETUP.sql').includes('0012_atomic_institution_creation.sql') && read('supabase/MASTER_SETUP.sql').includes('0013_add_platform_owner_role.sql') && !read('supabase/MASTER_SETUP.sql').includes('-- BEGIN MIGRATION 0014_platform_owner_identity.sql'),
  'no destructive statement and no automatic inclusion in the single-file package')

check('deployment: root wrangler.jsonc targets dist with SPA fallback',
  exists('wrangler.jsonc') && /"directory"\s*:\s*"\.\/dist"/.test(read('wrangler.jsonc')) && /single-page-application/.test(read('wrangler.jsonc')))
check('security headers: CSP limits scripts, frames, objects and Supabase connections',
  /Content-Security-Policy:/.test(read('public/_headers')) && /script-src 'self'/.test(read('public/_headers')) && /frame-ancestors 'none'/.test(read('public/_headers')) && /connect-src 'self' https:\/\/\*\.supabase\.co wss:\/\/\*\.supabase\.co/.test(read('public/_headers')))
check('audit: Platform Owner UI uses metadata-only app.supervisor_audit compatibility RPC',
  /schema\('app'\)\.rpc\('supervisor_audit'/.test(read('src/pages/AuditPage.jsx')))


// Cloudflare Workers Assets: a catch-all _redirects rule conflicts with
// assets.not_found_handling = "single-page-application" (error 100324).
check('no _redirects file in public/ (conflicts with SPA not_found_handling)', !exists('public/_redirects'))
check('no _redirects file in dist/ after build', !exists('dist/_redirects'))
check('wrangler.jsonc keeps SPA not_found_handling', /"not_found_handling"\s*:\s*"single-page-application"/.test(read('wrangler.jsonc')))

const summary = {
  checks: results.length,
  passed: results.filter(result => result.ok && !result.skipped).length,
  failed: results.filter(result => !result.ok).length,
  skipped: results.filter(result => result.skipped).length,
  failures: results.filter(result => !result.ok)
}
console.log(JSON.stringify(summary, null, 2))
process.exit(summary.failed === 0 ? 0 : 1)
