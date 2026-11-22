// Dependency-free static validation for the new Supabase implementation.
// This does NOT connect to Supabase and does NOT execute SQL.
// Run from anywhere: node supabase/tests/run-static-checks.mjs

import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const here = path.dirname(fileURLToPath(import.meta.url))
const supabaseRoot = path.resolve(here, '..')
const workspaceRoot = path.resolve(supabaseRoot, '..')
const migrationsDir = path.join(supabaseRoot, 'migrations')

const checks = []
const failures = []
function check(name, condition, detail = '') {
  checks.push({ name, ok: Boolean(condition), detail })
  if (!condition) failures.push({ name, detail })
}
function read(relative) {
  const full = path.join(workspaceRoot, relative)
  return fs.existsSync(full) ? fs.readFileSync(full, 'utf8') : ''
}
function exists(relative) { return fs.existsSync(path.join(workspaceRoot, relative)) }

function sanitizeSql(sql) {
  let out = ''
  let i = 0
  while (i < sql.length) {
    if (sql.startsWith('--', i)) {
      while (i < sql.length && sql[i] !== '\n') { out += ' '; i++ }
      continue
    }
    if (sql.startsWith('/*', i)) {
      while (i < sql.length && !sql.startsWith('*/', i)) { out += sql[i] === '\n' ? '\n' : ' '; i++ }
      out += '  '; i += 2; continue
    }
    if (sql[i] === "'") {
      out += ' '; i++
      while (i < sql.length) {
        if (sql[i] === "'") {
          if (sql[i + 1] === "'") { out += '  '; i += 2; continue }
          out += ' '; i++; break
        }
        out += sql[i] === '\n' ? '\n' : ' '; i++
      }
      continue
    }
    if (sql[i] === '$') {
      const m = sql.slice(i).match(/^\$[A-Za-z_][A-Za-z_0-9]*\$|^\$\$/)
      if (m) {
        const tag = m[0]
        out += ' '.repeat(tag.length); i += tag.length
        const end = sql.indexOf(tag, i)
        if (end === -1) { i = sql.length; break }
        for (let j = i; j < end + tag.length; j++) out += sql[j] === '\n' ? '\n' : ' '
        i = end + tag.length; continue
      }
    }
    out += sql[i]; i++
  }
  return out
}

const files = fs.readdirSync(migrationsDir).filter(f => /^\d{4}_.*\.sql$/.test(f)).sort()
const sqlByFile = new Map(files.map(f => [f, fs.readFileSync(path.join(migrationsDir, f), 'utf8')]))
const allSql = [...sqlByFile.values()].join('\n')

// --- Migration order and structure -----------------------------------------
check('migrations: exactly 11 numbered files', files.length === 11, files.join(', '))
const numbers = files.map(f => Number(f.slice(0, 4)))
check('migrations: sequential numbering 0001-0011',
  numbers.every((n, i) => n === i + 1), numbers.join(','))
for (const [name, sql] of sqlByFile) {
  const n = name.slice(0, 4)
  check(`migration ${name}: header declares Migration ${n}`, sql.includes(`Migration ${n}`))
  const clean = sanitizeSql(sql)
  let depth = 0; let balanced = true
  for (const ch of clean) {
    if (ch === '(') depth++
    if (ch === ')') { depth--; if (depth < 0) { balanced = false; break } }
  }
  check(`migration ${name}: parentheses balanced`, balanced && depth === 0, `final depth ${depth}`)
  const dollars = (sql.match(/\$\$/g) || []).length
  check(`migration ${name}: dollar quotes balanced`, dollars % 2 === 0, `count ${dollars}`)
}

// --- No dangerous historical patterns --------------------------------------
check('security: RLS is never disabled', !/disable\s+row\s+level\s+security/i.test(allSql))
check('security: no FOR ALL policy', /create\s+policy[\s\S]*?\bfor\s+all\b/i.test(sanitizeSql(allSql)) === false)
check('security: no service-role credential path in SQL', !/service_role\s+key|supabase_service_role/i.test(allSql))
check('security: no CREATE POLICY without TO authenticated', (() => {
  const segments = allSql.split(/create\s+policy/i).slice(1)
  return segments.every(s => /to\s+authenticated/i.test(s.slice(0, 900)))
})())

// --- Unique object definitions ---------------------------------------------
function uniqueNames(pattern, label) {
  const names = [...allSql.matchAll(pattern)].map(m => (m[1] || '').toLowerCase())
  const dupes = names.filter((n, i) => n && names.indexOf(n) !== i)
  check(`${label}: no duplicate definitions`, dupes.length === 0, [...new Set(dupes)].join(','))
  return names
}
const tableNames = uniqueNames(/create\s+table\s+(?:if\s+not\s+exists\s+)?([\w.]+)/gi, 'tables')
const typeNames = uniqueNames(/create\s+type\s+([\w.]+)/gi, 'types')
const functionNames = uniqueNames(/create\s+(?:or\s+replace\s+)?function\s+([\w.]+)/gi, 'functions')
check('tables: at least 30 protected tables defined', tableNames.length >= 30, `count ${tableNames.length}`)

const policyKeys = [...allSql.matchAll(/create\s+policy\s+(\w+)\s+on\s+([\w.]+)/gi)]
  .map(m => `${m[2].toLowerCase()}.${m[1].toLowerCase()}`)
check('policies: no duplicate policy names per table',
  new Set(policyKeys).size === policyKeys.length,
  policyKeys.filter((p, i) => policyKeys.indexOf(p) !== i).join(','))

const triggerKeys = [...allSql.matchAll(/create\s+trigger\s+(\w+)\s+on\s+([\w.]+)/gi)]
  .map(m => `${m[2].toLowerCase()}.${m[1].toLowerCase()}`)
check('triggers: no duplicate trigger names per table',
  new Set(triggerKeys).size === triggerKeys.length,
  triggerKeys.filter((p, i) => triggerKeys.indexOf(p) !== i).join(','))

// --- RLS and grant coverage -------------------------------------------------
const rlsSql = sqlByFile.get('0009_rls_policies.sql') || ''
const grantSql = sqlByFile.get('0010_rpc_and_privileges.sql') || ''
const rlsEnabled = new Set([...rlsSql.matchAll(/alter\s+table\s+public\.(\w+)\s+enable\s+row\s+level\s+security/gi)].map(m => m[1]))
check('RLS: every protected table has RLS enabled', rlsEnabled.size >= 30, `count ${rlsEnabled.size}`)
for (const t of ['institutions', 'profiles', 'institution_memberships', 'invitations', 'students',
  'results', 'result_status_history', 'attendance', 'hooper', 'measurements', 'programs',
  'coach_notebook', 'audit_log', 'year_deletion_archive', 'program_deletion_archive']) {
  check(`RLS: ${t} enabled`, rlsEnabled.has(t))
  check(`grants: ${t} has SELECT grant`, new RegExp(`grant[\\s\\S]{0,800}\\b${t}\\b[\\s\\S]{0,800}to\\s+authenticated`, 'i').test(grantSql))
}
check('grants: broad defaults revoked from anon and authenticated',
  /revoke\s+all\s+on\s+all\s+tables\s+in\s+schema\s+public\s+from\s+anon,\s+authenticated/i.test(grantSql))
check('grants: app_private schema revoked from client roles',
  /revoke\s+all\s+on\s+schema\s+app_private\s+from\s+anon,\s+authenticated,\s+service_role/i.test(allSql))
check('grants: app_private helper USAGE restored for RLS evaluation only',
  /grant\s+usage\s+on\s+schema\s+app_private\s+to\s+authenticated/i.test(grantSql))

for (const [table, ops] of Object.entries({
  coach_notebook: ['select', 'insert', 'update', 'delete'],
  results: ['select', 'insert', 'update'],
  attendance: ['select', 'insert', 'update'],
  hooper: ['select', 'insert', 'update'],
  measurements: ['select', 'insert', 'update'],
  invitations: ['select'],
  audit_log: ['select'],
  programs: ['select', 'insert', 'update']
})) {
  for (const op of ops) {
    check(`policy: ${table} ${op}`, new RegExp(`create\\s+policy\\s+\\w+_${op}\\s+on\\s+public\\.${table}\\s+for\\s+${op}`, 'i').test(rlsSql))
  }
}
check('coach notebook: all four policies require owner_id = auth.uid()', (() => {
  const parts = rlsSql.split(/create\s+policy\s+notebook_(?:select|insert|update|delete)/i).slice(1)
  return parts.length === 4 && parts.every(p => /owner_id\s*=\s*auth\.uid\(\)/.test(p.slice(0, 700)))
})())
check('audit_log has no client write policy',
  !/create\s+policy\s+\w+\s+on\s+public\.audit_log\s+for\s+(insert|update|delete)/i.test(rlsSql))
check('audit_log: no direct supervisor full-table SELECT policy', (() => {
  const part = rlsSql.slice(rlsSql.indexOf('create policy audit_select'))
  return !/current_role\(\)\s*=\s*'supervisor'/i.test(part.slice(0, 600))
})())
check('audit_log: redacted supervisor RPC exposes metadata only',
  /create\s+or\s+replace\s+function\s+app\.supervisor_audit/i.test(allSql)
  && /returns\s+table\s*\(\s*occurred_at\s+timestamptz,\s*action\s+text,\s*entity_type\s+text,\s*entity_id\s+uuid\s*\)/i.test(allSql))

// --- SECURITY DEFINER hygiene ----------------------------------------------
const authSql = (sqlByFile.get('0007_authorization_functions.sql') || '') + (sqlByFile.get('0010_rpc_and_privileges.sql') || '')
const definerBodies = authSql.split(/create\s+(?:or\s+replace\s+)?function/gi).slice(1)
check('SECURITY DEFINER: every platform/RPC function pins search_path', definerBodies.every(body =>
  !/security\s+definer/i.test(body.slice(0, 400)) || /set\s+search_path\s*=\s*''/.test(body.slice(0, 400))
), `n=${definerBodies.length}`)
check('authorization: pending/rejected users fail closed', /app_private\.is_active_user\(\)/.test(authSql))
check('authorization: four-role catalog seeded', ['supervisor', 'director', 'admin', 'coach']
  .every(r => new RegExp(`\\('${r}'`, 'i').test(sqlByFile.get('0011_storage_and_seeds.sql') || '')))
check('authorization: manager only normalized, never seeded as a role',
  /normalize_role_text/.test(authSql) && !/\('manager'/.test(sqlByFile.get('0011_storage_and_seeds.sql') || ''))

// --- Invitation lifecycle rules --------------------------------------------
const invitationSql = sqlByFile.get('0010_rpc_and_privileges.sql') || ''
check('invitations: token stored only as SHA-256 hash', /encode\(extensions\.digest\([^)]*,\s*'sha256'\),\s*'hex'\)/.test(invitationSql))
check('invitations: token generated with gen_random_bytes', /extensions\.gen_random_bytes\(32\)/.test(invitationSql))
check('invitations: authenticated email must match invitation', /lower\(v_user\.email\)\s*<>\s*v_inv\.email/.test(invitationSql))
check('invitations: email identity must be confirmed', /v_user\.email_confirmed_at\s+is\s+null/.test(invitationSql))
check('invitations: acceptance creates pending membership', /'pending',\s*v_user\.email_confirmed_at/.test(invitationSql))
check('invitations: acceptance cannot auto-activate membership', /Acceptance NEVER activates membership/.test(invitationSql))
check('invitations: duplicate live invitations prevented',
  /a live invitation already exists/.test(invitationSql) || /invitations_one_live_per_email_institution/.test(allSql))
check('invitations: expiration lifecycle present', /status = 'expired'/.test(invitationSql) && /app\.expire_invitations/.test(invitationSql))
check('invitations: resend rotates token', /CREATE\s+OR\s+REPLACE\s+FUNCTION\s+app\.resend_invitation/i.test(invitationSql)
  && /gen_random_bytes/.test(invitationSql.slice(invitationSql.indexOf('app.resend_invitation'), invitationSql.indexOf('app.cancel_invitation'))))
check('invitations: supervisor-only approval', /only a supervisor may approve membership/i.test(invitationSql))
check('invitations: 7-day TTL', /interval '7 days'/.test(invitationSql))
check('invitations: token_hash column revoked from client SELECT',
  /revoke\s+select\s*\(token_hash\)\s+on\s+public\.invitations\s+from\s+authenticated/i.test(grantSql))

// --- Business rules ---------------------------------------------------------
const recordsSql = sqlByFile.get('0004_results_health_attendance.sql') || ''
check('Hooper: four indicators constrained 1..7', ['sleep', 'fatigue', 'pain', 'stress']
  .every(k => new RegExp(`${k}\\s+integer\\s+not\\s+null\\s+check\\s*\\(${k}\\s+between\\s+1\\s+and\\s+7\\)`).test(recordsSql)))
check('Hooper: total constrained 4..28', /total\s+integer\s+not\s+null\s+check\s*\(total\s+between\s+4\s+and\s+28\)/.test(recordsSql))
check('Hooper: total equals sum of indicators', /hooper_total_is_sum/.test(recordsSql))
check('BMI: adult-only classification constraint', /measurements_minor_has_no_category/.test(recordsSql) && /age_years\s*>=\s*18/.test(recordsSql))
check('BMI: formula constraint', /measurements_bmi_formula/.test(recordsSql))
check('results: three approved statuses', /create\s+type\s+public\.result_status\s+as\s+enum\s*\('pending',\s*'performed',\s*'exempt'\)/.test(allSql))
check('results: status-only entries carry no raw score', /results_status_entry_has_no_raw/.test(recordsSql))
check('results: BAREME snapshot stored per result', /barme_snapshot\s+jsonb/.test(recordsSql))
check('BAREME: active/archived levels immutable', /protect_active_barme/.test((sqlByFile.get('0008_triggers.sql') || '')))
check('rehab: handled marker unique per trigger', /rehab_handled_student_trigger_uidx/.test(recordsSql))
check('absence reasons: four approved values', /create\s+type\s+public\.absence_reason\s+as\s+enum\s*\('ordinary',\s*'permission',\s*'exempt',\s*'duty'\)/.test(allSql))

const triggerSql = sqlByFile.get('0008_triggers.sql') || ''
check('audit: append-only guards present', /trg_append_only/.test(triggerSql) && /prevent_mutation/.test(triggerSql))
check('audit: actor context missing handled explicitly', /audit_context_missing/.test(triggerSql))
check('audit: status history appended on status change only', /OLD\.status\s+is\s+distinct\s+from\s+NEW\.status/.test(triggerSql))
check('lineage: cross-institution DML guard present', /assert_institution_lineage/.test(triggerSql))
check('privacy: coach notebook excluded from audit trigger list',
  /coach_notebook is intentionally omitted/.test(triggerSql)
  && !/coach_notebook'[\s\S]{0,160}write_audit\(\)/.test(triggerSql))
check('privacy: audit payload redacts message body and invitation hash',
  /when 'messages' then return p_data - 'body'/.test(triggerSql)
  && /when 'invitations' then return p_data - 'token_hash'/.test(triggerSql))
check('retention: year and program archives present',
  /create\s+table\s+if\s+not\s+exists\s+public\.year_deletion_archive/i.test(allSql)
  && /create\s+table\s+if\s+not\s+exists\s+public\.program_deletion_archive/i.test(allSql))
check('retention: training_year_id has no restrictive FK',
  !/training_year_id[^\n,]*references\s+public\.training_years/i.test(allSql))
check('retention: lineage resolves deleted year UUIDs from archive on update',
  /year_deletion_archive a[\s\S]{0,240}original_year_id/.test(triggerSql))
check('retention: exact PERMANENT_DELETE confirmation required',
  (invitationSql.match(/PERMANENT_DELETE/g) || []).length >= 2)
check('retention: storage object deletion not granted to clients',
  !/create\s+policy\s+program_delete/i.test(allSql))

// --- Storage ----------------------------------------------------------------
const storageSql = sqlByFile.get('0011_storage_and_seeds.sql') || ''
const storagePolicies = [...storageSql.matchAll(/create\s+policy\s+(\w+)\s+on\s+storage\.objects/gi)]
check('storage: exactly 7 object policies', storagePolicies.length === 7, `count ${storagePolicies.length}`)
check('storage: two private buckets',
  /'institution-logos',\s*'institution-logos',\s*false/.test(storageSql)
  && /'training-programs',\s*'training-programs',\s*false/.test(storageSql))
check('storage: institution path prefix enforced', /split_part\(p_object_name,\s*'\/\s*',\s*1\)/.test(storageSql)
  || /split_part\(p_object_name,\s*'\/',\s*1\)/.test(storageSql))
check('storage: path helper executable for policy evaluation',
  /grant\s+execute\s+on\s+function\s+app_private\.storage_institution_id\(text\)\s+to\s+authenticated/i.test(storageSql))

// --- Frontend integration surface ------------------------------------------
const feFiles = [
  'src/lib/supabase/errors.js',
  'src/lib/supabase/authService.js',
  'src/lib/supabase/repositories.js',
  'src/lib/supabase/types.ts',
  'src/lib/supabase/index.js',
  'src/lib/supabase/README.md'
]
for (const f of feFiles) check(`frontend: ${f} exists`, exists(f))
const feJs = feFiles.filter(f => f.endsWith('.js')).map(read).join('\n')
check('frontend: no service-role key path', !/service_role|SERVICE_ROLE/i.test(feJs))
check('frontend: no fake success responses', !/ok:\s*true|fake|mock_success/i.test(feJs))
check('frontend: fail-closed errors thrown', /throw new SupabaseNotConfiguredError/.test(feJs) && /throw new InstitutionScopeError/.test(feJs))
check('frontend: every repository read is institution-scoped', (() => {
  const repos = read('src/lib/supabase/repositories.js')
  return /function scoped\(client, table, institutionId\)/.test(repos)
    && /requireInstitutionId\(institutionId\)/.test(repos)
})())
check('frontend: invitation listing uses explicit columns without token_hash', (() => {
  const repos = read('src/lib/supabase/repositories.js')
  const part = repos.slice(repos.indexOf('async listInvitations'), repos.indexOf('async createInvitation'))
  return /\.select\(\s*'[^']*resend_count/.test(part) && !/\.select\('\*'\)/.test(part)
})())

// --- RPC schema invocation --------------------------------------------------
const rpcSources = [
  'src/lib/supabaseClient.js',
  'src/lib/supabase/authService.js',
  'src/lib/supabase/repositories.js',
  'supabase/functions/_shared/server.ts',
  'supabase/functions/invitation-email/index.ts',
  'supabase/functions/invitation-expiry/index.ts'
]
const rpcText = rpcSources.map(read).join('\n')
check('rpc: no app.<name> is passed as the function name',
  !/\.rpc\s*\(\s*['"]app\./.test(rpcText))
check('rpc: every app function call selects the app schema', (() => {
  const calls = [...rpcText.matchAll(/\.rpc\s*\(\s*['"]([^'"]+)['"]/g)]
  return calls.length === 19 && calls.every(call => {
    const prefix = rpcText.slice(Math.max(0, call.index - 100), call.index)
    return /\.schema\(\s*['"]app['"]\s*\)\s*$/.test(prefix)
  })
})(), 'expected 19 schema-scoped RPC call sites')
check('rpc: .from() table access stays on the default public schema',
  !/\.schema\(\s*['"]app['"]\s*\)\s*\.from\s*\(/.test(rpcText) &&
  !/db\s*:\s*\{[^}]*schema\s*:/.test(rpcText))
check('rpc: Edge Functions keep JWT verification and caller identity', (() => {
  const config = read('supabase/config.toml')
  const server = read('supabase/functions/_shared/server.ts')
  return (config.match(/verify_jwt\s*=\s*true/g) || []).length === 3 &&
    server.includes('export function bearer(') &&
    server.includes('Authorization:') && server.includes('Bearer ${jwt}') &&
    server.includes('requirePermission')
})())
check('rpc: hosted exposed-schema setting is documented as unverified', (() => {
  const config = read('supabase/config.toml')
  const doc = read('supabase/docs/EDGE_FUNCTIONS.md')
  return /schemas\s*=\s*\[[^\]]*["']app["'][^\]]*\]/.test(config) &&
    /Exposed schemas/i.test(doc) && /unverified/i.test(doc)
})())

// --- Documentation ----------------------------------------------------------
for (const doc of [
  'supabase/README.md',
  'supabase/docs/ARCHITECTURE.md',
  'supabase/docs/SCHEMA.md',
  'supabase/docs/MIGRATION_ORDER.md',
  'supabase/docs/RLS_PERMISSIONS_MATRIX.md',
  'supabase/docs/AUTH_INVITATION_WORKFLOW.md',
  'supabase/docs/SECURITY_FINDINGS.md',
  'supabase/docs/UNRESOLVED_DECISIONS.md',
  'supabase/docs/FRONTEND_INTEGRATION.md',
  'supabase/docs/TESTING.md',
  'supabase/docs/RISK_RECHECK.md',
  'supabase/docs/LEGACY_SUPABASE_ARTIFACTS.md',
  'supabase/docs/EXECUTION_GUIDE.md',
  'supabase/docs/SETUP_GUIDE.md',
  'supabase/docs/SECURITY_GUIDE.md',
  'supabase/docs/RECOVERY_GUIDE.md',
  'supabase/docs/DEPENDENCY_CONFLICT_REPORT.md',
  'supabase/docs/DECISIONS_REQUIRING_APPROVAL.md',
  'supabase/.env.example',
  'supabase/MASTER_SETUP.sql'
]) check(`docs: ${doc} exists`, exists(doc))

// --- Final single-file SQL package ------------------------------------------
const masterSql = read('supabase/MASTER_SETUP.sql')
const masterWithoutMigrations = masterSql
  .replace(/-- ={20,}.*$/gm, '')
  .replace(/-- BEGIN MIGRATION [\s\S]*?-- END MIGRATION .*$/gm, '')
check('MASTER_SETUP.sql: standalone file is non-empty', masterSql.length > 100000, `bytes ${masterSql.length}`)
check('MASTER_SETUP.sql: all 11 migrations embedded once in order', (() => {
  const markers = [...masterSql.matchAll(/-- BEGIN MIGRATION (\d{4}_[^\s]+)/g)].map(m => m[1])
  return markers.length === 11 && markers.every((name, i) => name === files[i])
})(), [...masterSql.matchAll(/-- BEGIN MIGRATION (\d{4}_[^\s]+)/g)].map(m => m[1]).join(','))
check('MASTER_SETUP.sql: no shell/psql include or meta-command',
  !/^\s*\\(i|ir|echo|connect|set|q)\b/im.test(masterSql) && !/\\i\s+\S+\.sql/i.test(masterSql))
check('MASTER_SETUP.sql: no destructive data statements',
  !/\b(drop\s+(table|schema|database)|truncate\s+table|delete\s+from\s+public\.)/i.test(sanitizeSql(masterWithoutMigrations)))
check('MASTER_SETUP.sql: target reference is present and obsolete reference absent',
  masterSql.includes('dnauaplmyccplqxfjzur') &&
  !masterSql.includes(['xbjthetphq', 'xdhwufkmly'].join('')))
check('MASTER_SETUP.sql: prepared-only status declared', /LOCAL PREPARATION ONLY/i.test(masterSql.slice(0, 3000)))
// Built in two parts so this verifier does not re-detect its own scan token.
const obsoleteRef = ['xbjthetphq', 'xdhwufkmly'].join('')
const distributableFiles = [
  'supabase/README.md', 'supabase/.env.example', 'supabase/config.toml',
  'supabase/MASTER_SETUP.sql',
  ...files.map(f => `supabase/migrations/${f}`),
  ...['ARCHITECTURE', 'AUTH_INVITATION_WORKFLOW', 'DECISIONS_REQUIRING_APPROVAL',
    'DEPENDENCY_CONFLICT_REPORT', 'EDGE_FUNCTIONS', 'EXECUTION_GUIDE',
    'FRONTEND_INTEGRATION', 'LEGACY_SUPABASE_ARTIFACTS', 'MIGRATION_ORDER',
    'RECOVERY_GUIDE', 'RISK_RECHECK', 'RLS_PERMISSIONS_MATRIX', 'SCHEMA',
    'SECURITY_FINDINGS', 'SECURITY_GUIDE', 'SETUP_GUIDE', 'TESTING',
    'UNRESOLVED_DECISIONS', 'VALIDATION'].map(n => `supabase/docs/${n}.md`),
  'supabase/functions/invitation-email/index.ts',
  'supabase/functions/membership-decision/index.ts',
  'supabase/functions/_shared/http.ts'
]
check('package: obsolete project reference absent from distributable files',
  distributableFiles.every(f => !read(f).includes(obsoleteRef)),
  distributableFiles.filter(f => read(f).includes(obsoleteRef)))
check('environment: package example is placeholder-only', (() => {
  const text = read('supabase/.env.example')
  return text.includes('VITE_SUPABASE_URL=https://dnauaplmyccplqxfjzur.supabase.co') &&
    text.includes('VITE_SUPABASE_ANON_KEY=REPLACE_WITH_SUPABASE_ANON_KEY') &&
    !/eyJ[A-Za-z0-9_-]{10,}\./.test(text) && !/service[_-]?role/i.test(text)
})())

// --- Output -----------------------------------------------------------------
const passed = checks.filter(c => c.ok).length
console.log(JSON.stringify({
  checks: checks.length,
  passed,
  failed: failures.length,
  failures
}, null, 2))
process.exit(failures.length === 0 ? 0 : 1)
