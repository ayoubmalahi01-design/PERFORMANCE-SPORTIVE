// Builds the final PERFORMANCE SPORTIVE distributable and verifies it.
// Local file work only: no network, no SQL, no Supabase/dashboard operation.

import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import crypto from 'node:crypto'
import { fileURLToPath } from 'node:url'
import JSZip from 'jszip'

const appDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const zipPath = path.join(appDir, 'PERFORMANCE-SPORTIVE-REAL-PRODUCTION.zip')
const resultPath = path.join(appDir, 'ZIP_VERIFICATION.json')
const sidecarPath = `${zipPath}.sha256`

const EXCLUDED_DIRS = new Set([
  'node_modules', '.git', '.vite', '.cache', 'dist-cache',
  '_PRE_PRODUCTION_BACKUP_20261122'
])
// ZIP_VERIFICATION.json and the .sha256 sidecar are generated artifacts that
// describe the archive; including them would make the hash self-referential.
const EXCLUDED_FILE_RE = /(^|\/)(?:\.env|\.DS_Store|Thumbs\.db|ZIP_VERIFICATION\.json)$|\.zip$|\.sha256$|\.log$|(?:-temp|debug-.*)\.mjs$|\.tmp$/i
const BINARY_RE = /\.(png|jpe?g|gif|ico|ttf|woff2?|pdf|webp)$/i

const REQUIRED = [
  'package.json',
  'package-lock.json',
  'index.html',
  'vite.config.js',
  '.gitignore',
  '.env.example',
  'src/context/AppContext.jsx',
  'src/lib/office.js',
  'src/lib/supabase/invitationService.js',
  'supabase/MASTER_SETUP.sql',
  'supabase/config.toml',
  'supabase/functions/_shared/server.ts',
  'supabase/functions/invitation-email/index.ts',
  'supabase/functions/invitation-expiry/index.ts',
  'supabase/functions/membership-decision/index.ts',
  'supabase/docs/EDGE_FUNCTIONS.md',
  'public/fonts/Cairo_400Regular.ttf',
  'public/fonts/Cairo_700Bold.ttf',
  'public/sw.js',
  'public/_headers',
  'dist/index.html',
  'PERFORMANCE_SPORTIVE_PRODUCTION_FINAL_REPORT.md'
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
      if (EXCLUDED_DIRS.has(entry.name) || EXCLUDED_FILE_RE.test(relative)) continue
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
const bytes = await zip.generateAsync({ type: 'nodebuffer', compression: 'DEFLATE', compressionOptions: { level: 9 } })
fs.writeFileSync(zipPath, bytes)

// --- Extraction test --------------------------------------------------------
const extractDir = fs.mkdtempSync(path.join(os.tmpdir(), 'ps-zip-verify-'))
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
const backupPresent = fs.readdirSync(extractDir).some(name => name.startsWith('_PRE_PRODUCTION_BACKUP_'))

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

const sha256 = crypto.createHash('sha256').update(bytes).digest('hex').toUpperCase()
const result = {
  zip: path.basename(zipPath),
  bytes: bytes.length,
  sha256,
  files: files.length,
  extraction: { ok: true, directory: extractDir },
  content: { total: REQUIRED.length, missing },
  secrets: { envPresent, backupPresent, findings },
  sidecar: path.basename(sidecarPath),
  ok: missing.length === 0 && !envPresent && !backupPresent && findings.length === 0
}

fs.writeFileSync(resultPath, JSON.stringify(result, null, 2) + '\n')
// Authoritative hash lives in the sidecar; the final report refers to it
// instead of duplicating it (which would be circular once the ZIP changes).
fs.writeFileSync(sidecarPath, `${sha256}  ${path.basename(zipPath)}\n`)
fs.rmSync(extractDir, { recursive: true, force: true })
console.log(JSON.stringify(result, null, 2))
if (!result.ok) process.exitCode = 1
