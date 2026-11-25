// Builds the final PERFORMANCE SPORTIVE NEW distributable and verifies it.
// Local file work only: no network, no SQL, no Supabase/dashboard operation.
// Run from the project root: node scripts/build-final-zip.mjs

import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import crypto from 'node:crypto'
import { fileURLToPath } from 'node:url'
import JSZip from 'jszip'

const appDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const zipName = 'PERFORMANCE-SPORTIVE-FINAL.zip'
const zipPath = path.join(appDir, zipName)
const resultPath = path.join(appDir, 'NEW_ZIP_VERIFICATION.json')
const sidecarPath = `${zipPath}.sha256`

const EXCLUDED_DIR_RE = /^(node_modules|\.git|\.vite|\.cache|dist-cache|CLEANUP-QUARANTINE|_PRE_.*|.*-temp.*|backups?)$/i
const EXCLUDED_FILE_RE = /(^|\/)(?:\.env|\.DS_Store|Thumbs\.db|NEW_ZIP_VERIFICATION\.json|INDEPENDENT_ZIP_VERIFICATION\.json|ZIP_VERIFICATION\.json)$|\.zip$|\.sha256$|\.log$|(?:-temp|debug-.*)\.mjs$|\.tmp$/i
const BINARY_RE = /\.(png|jpe?g|gif|ico|ttf|woff2?|pdf|webp)$/i

const REQUIRED = [
  'package.json',
  'package-lock.json',
  'index.html',
  'vite.config.js',
  'wrangler.jsonc',
  '.gitignore',
  '.env.example',
  '.env.production',
  'reference/LOCAL_PREPARATION_ADDENDUM_2026-11-22.md',
  'src/context/AppContext.jsx',
  'src/pages/PlatformOwnerDashboard.jsx',
  'src/lib/permissions.js',
  'supabase/migrations/0013_add_platform_owner_role.sql',
  'supabase/migrations/0014_platform_owner_identity.sql',
  'supabase/migrations/0015_platform_owner_runtime_compatibility.sql',
  'supabase/migrations/0016_platform_owner_account_lifecycle.sql',
  'src/lib/office.js',
  'src/lib/supabase/invitationService.js',
  'src/lib/supabase/accountService.js',
  'src/lib/supabase/authService.js',
  'src/lib/supabase/repositories.js',
  'src/lib/supabaseClient.js',
  'supabase/MASTER_SETUP.sql',
  'supabase/config.toml',
  'supabase/functions/_shared/server.ts',
  'supabase/functions/invitation-email/index.ts',
  'supabase/functions/account-management/index.ts',
  'supabase/functions/invitation-expiry/index.ts',
  'supabase/functions/membership-decision/index.ts',
  'supabase/docs/EDGE_FUNCTIONS.md',
  'public/fonts/Cairo_400Regular.ttf',
  'public/fonts/Cairo_700Bold.ttf',
  'public/sw.js',
  'public/_headers',
  'dist/index.html',
  'PERFORMANCE_SPORTIVE_NEW_PROJECT_REPORT.md',
  'PERFORMANCE_SPORTIVE_FINAL_COMPLETION_REPORT.md',
  'PERFORMANCE_SPORTIVE_COMPLETION_REPORT_2026-11-24.md',
  'PERFORMANCE_SPORTIVE_AUDIT_AND_REPAIR_2026-11-25.md',
  'PLATFORM_OWNER_RELEASE_NOTES_2026-11-25.md',
  'BUILD_STATUS.md'
]

const SECRET_PATTERNS = [
  { name: 'jwt_like_key', re: /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/ },
  { name: 'supabase_secret_key', re: /sb_secret_[A-Za-z0-9_-]{12,}/ },
  // Built from parts so this scanner does not trip its own literal check.
  { name: 'obsolete_project_reference', re: new RegExp('xbjthe' + 'tphqxhdhwufkmly', 'i') }
]
const ASSIGNMENT_PATTERNS = [
  { name: 'service_role_value', re: /^\s*(?:(?:VITE_|SUPABASE_)?SERVICE[_-]?ROLE(?:_KEY)?|SB_SECRET_KEY)\s*=/i },
  { name: 'smtp_password_value', re: /^\s*(?:SMTP|SMTP_HOST|SMTP_PORT|SMTP_LOGIN)?_*(?:PASSWORD|PASS)\s*=/i }
]

function collectFiles(dir, base = '') {
  const out = []
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const relative = base ? `${base}/${entry.name}` : entry.name
    if (entry.isDirectory()) {
      if (EXCLUDED_DIR_RE.test(entry.name) || EXCLUDED_FILE_RE.test(relative)) continue
      out.push(...collectFiles(path.join(dir, entry.name), relative))
    } else if (entry.isFile() && !EXCLUDED_FILE_RE.test(relative)) {
      out.push(relative)
    }
  }
  return out.sort()
}

const zip = new JSZip()
const files = collectFiles(appDir)
for (const relative of files) {
  zip.file(relative, fs.readFileSync(path.join(appDir, relative)))
}
const bytes = await zip.generateAsync({
  type: 'nodebuffer',
  compression: 'DEFLATE',
  compressionOptions: { level: 9 }
})
fs.writeFileSync(zipPath, bytes)

// --- Extraction test --------------------------------------------------------
const extractDir = fs.mkdtempSync(path.join(os.tmpdir(), 'ps-new-zip-verify-'))
const extracted = await JSZip.loadAsync(bytes)
for (const entry of Object.values(extracted.files)) {
  if (entry.dir) continue
  const target = path.join(extractDir, entry.name)
  fs.mkdirSync(path.dirname(target), { recursive: true })
  fs.writeFileSync(target, await entry.async('nodebuffer'))
}

const contentCheck = REQUIRED.map(file => ({
  file,
  present: fs.existsSync(path.join(extractDir, file))
}))
const missing = contentCheck.filter(item => !item.present).map(item => item.file)
const envPresent = fs.existsSync(path.join(extractDir, '.env'))
const backupPresent = fs.readdirSync(extractDir).some(name => /^_PRE_|CLEANUP-QUARANTINE/i.test(name))

// --- No-secret scan ---------------------------------------------------------
const findings = []
function scanFile(relative) {
  if (BINARY_RE.test(relative)) return
  const text = fs.readFileSync(path.join(extractDir, relative), 'utf8')
  for (const pattern of SECRET_PATTERNS) {
    if (pattern.re.test(text)) findings.push({ file: relative, pattern: pattern.name })
  }
  for (const line of text.split(/\r?\n/)) {
    const trimmed = line.trim()
    if (trimmed.startsWith('#') || trimmed.startsWith('--') || trimmed.startsWith('//') || trimmed.startsWith('*')) continue
    for (const pattern of ASSIGNMENT_PATTERNS) {
      if (pattern.re.test(line)) findings.push({ file: relative, pattern: pattern.name })
    }
  }
}
for (const relative of files) scanFile(relative)

// --- RPC invariant scan (executable code only) -------------------------------
const codeFiles = files.filter(f =>
  /^src\/.*\.(js|jsx)$/.test(f) ||
  /^supabase\/functions\/.*\.ts$/.test(f) ||
  /^dist\/assets\/.*\.js$/.test(f)
)
let oldRpcForm = 0
let schemaRpcForm = 0
for (const relative of codeFiles) {
  const text = fs.readFileSync(path.join(extractDir, relative), 'utf8')
  oldRpcForm += [...text.matchAll(/\.rpc\(\s*['"`]app\./g)].length
  schemaRpcForm += [...text.matchAll(/\.schema\(['"`]app['"`]\)\.rpc\(/g)].length
}

const sha256 = crypto.createHash('sha256').update(bytes).digest('hex').toUpperCase()
const result = {
  zip: zipName,
  bytes: bytes.length,
  sha256,
  files: files.length,
  extraction: { ok: true, directory: extractDir },
  content: { total: REQUIRED.length, missing },
  secrets: { envPresent, backupPresent, findings },
  rpc: { oldFormCalls: oldRpcForm, schemaScopedCalls: schemaRpcForm, ok: oldRpcForm === 0 && schemaRpcForm >= 19 },
  sidecar: path.basename(sidecarPath),
  ok: missing.length === 0 && !envPresent && !backupPresent && findings.length === 0 &&
    oldRpcForm === 0 && schemaRpcForm >= 19
}

fs.writeFileSync(resultPath, JSON.stringify(result, null, 2) + '\n')
fs.writeFileSync(sidecarPath, `${sha256}  ${zipName}\n`)
fs.rmSync(extractDir, { recursive: true, force: true })
console.log(JSON.stringify(result, null, 2))
if (!result.ok) process.exitCode = 1
