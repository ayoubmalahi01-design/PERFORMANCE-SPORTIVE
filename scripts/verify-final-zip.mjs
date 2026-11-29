// Independent verification of the final PERFORMANCE SPORTIVE NEW archive.
// It does not trust the builder's report: it rebuilds the expected manifest from
// the working tree, compares every extracted byte to its source file, rescans
// for secrets and for the obsolete RPC form, and checks the SHA-256 sidecar.
// Local file work only. Run: node scripts/verify-final-zip.mjs

import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { fileURLToPath } from 'node:url'
import JSZip from 'jszip'

const appDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const zipName = 'PERFORMANCE-SPORTIVE-FINAL.zip'
const zipPath = path.join(appDir, zipName)
const sidecarPath = `${zipPath}.sha256`
const builderReportPath = path.join(appDir, 'NEW_ZIP_VERIFICATION.json')
const outputPath = path.join(appDir, 'INDEPENDENT_ZIP_VERIFICATION.json')

const skipDir = /^(node_modules|\.git|\.vite|\.cache|dist-cache|CLEANUP-QUARANTINE|_PRE_.*|backups?)$/i
const skipFile = /(^|\/)(?:\.env|\.DS_Store|Thumbs\.db|NEW_ZIP_VERIFICATION\.json|INDEPENDENT_ZIP_VERIFICATION\.json|ZIP_VERIFICATION\.json)$|\.zip$|\.sha256$|\.log$|(?:-temp|debug-.*)\.mjs$|\.tmp$/i
const binary = /\.(png|jpe?g|gif|ico|ttf|woff2?|pdf|webp)$/i

function expectedFiles(dir, base = '') {
  const out = []
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const rel = base ? `${base}/${entry.name}` : entry.name
    if (entry.isDirectory()) {
      if (skipDir.test(entry.name) || skipFile.test(rel)) continue
      out.push(...expectedFiles(path.join(dir, entry.name), rel))
    } else if (entry.isFile() && !skipFile.test(rel)) {
      out.push(rel)
    }
  }
  return out.sort()
}

const checks = []
const check = (name, ok, detail = '') => checks.push({ name, ok: Boolean(ok), detail })

if (!fs.existsSync(zipPath)) {
  const result = { ok: false, fatal: `missing ${zipName}`, checks }
  fs.writeFileSync(outputPath, JSON.stringify(result, null, 2) + '\n')
  console.error(result.fatal)
  process.exit(1)
}

const bytes = fs.readFileSync(zipPath)
const sha256 = crypto.createHash('sha256').update(bytes).digest('hex').toUpperCase()
const sidecar = fs.existsSync(sidecarPath) ? fs.readFileSync(sidecarPath, 'utf8') : ''
const builderReport = fs.existsSync(builderReportPath)
  ? JSON.parse(fs.readFileSync(builderReportPath, 'utf8'))
  : null

check('sha256 sidecar matches archive bytes', sidecar.includes(sha256), { computed: sha256 })
check('builder report hash agrees with independent hash', builderReport?.sha256 === sha256)

const zip = await JSZip.loadAsync(bytes)
const entries = Object.values(zip.files).filter(entry => !entry.dir).map(entry => entry.name).sort()
const expected = expectedFiles(appDir)

check('archive entry count matches expected project manifest',
  entries.length === expected.length,
  { archive: entries.length, expected: expected.length })
check('archive entry names exactly match expected manifest',
  JSON.stringify(entries) === JSON.stringify(expected),
  {
    missing: expected.filter(name => !entries.includes(name)),
    unexpected: entries.filter(name => !expected.includes(name))
  })

let byteMismatches = []
let secrets = []
let oldRpc = 0
let schemaRpc = 0
let staleArchiveNames = []
for (const name of entries) {
  const content = await zip.files[name].async('nodebuffer')
  const source = path.join(appDir, name)
  if (!fs.existsSync(source) || !content.equals(fs.readFileSync(source))) byteMismatches.push(name)
  if (/PERFORMANCE-SPORTIVE-REAL-PRODUCTION|ZIP_VERIFICATION\.json/.test(name)) staleArchiveNames.push(name)
  if (binary.test(name)) continue

  const text = content.toString('utf8')
  const jwt = /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/
  const secretKey = /sb_secret_[A-Za-z0-9_-]{12,}/
  if (jwt.test(text)) secrets.push({ file: name, pattern: 'jwt_like_key' })
  if (secretKey.test(text)) secrets.push({ file: name, pattern: 'supabase_secret_key' })
  if (text.includes(['xbjthetphq', 'xdhwufkmly'].join(''))) {
    secrets.push({ file: name, pattern: 'obsolete_project_reference' })
  }
  for (const line of text.split(/\r?\n/)) {
    const t = line.trim()
    if (/^(#|--|\/\/|\*)/.test(t)) continue
    if (/^\s*(?:(?:VITE_|SUPABASE_)?SERVICE[_-]?ROLE(?:_KEY)?|SB_SECRET_KEY)\s*=/i.test(line)) {
      secrets.push({ file: name, pattern: 'service_role_value' })
    }
    if (/^\s*(?:SMTP|SMTP_HOST|SMTP_PORT|SMTP_LOGIN)?_*(?:PASSWORD|PASS)\s*=/i.test(line)) {
      secrets.push({ file: name, pattern: 'smtp_password_value' })
    }
  }
  if (/^src\/.*\.(js|jsx)$/.test(name) || /^supabase\/functions\/.*\.ts$/.test(name) || /^dist\/assets\/.*\.js$/.test(name)) {
    oldRpc += [...text.matchAll(/\.rpc\(\s*['"`]app\./g)].length
    schemaRpc += [...text.matchAll(/\.schema\(['"`]app['"`]\)\.rpc\(/g)].length
  }
}

check('every archived byte equals its source file', byteMismatches.length === 0, byteMismatches)
check('no secret-like values in archive', secrets.length === 0, secrets)
check('no stale archive names inside archive', staleArchiveNames.length === 0, staleArchiveNames)
check('no obsolete .rpc(\'app.name\') calls', oldRpc === 0, { count: oldRpc })
check('schema-scoped app RPC calls are present', schemaRpc >= 19, { count: schemaRpc })

const required = [
  'package.json', 'package-lock.json', 'index.html', 'vite.config.js',
  'src/pages/PlatformOwnerDashboard.jsx',
  'supabase/migrations/0013_add_platform_owner_role.sql',
  'supabase/migrations/0014_platform_owner_identity.sql',
  'supabase/migrations/0015_platform_owner_runtime_compatibility.sql',
  'supabase/migrations/0016_platform_owner_account_lifecycle.sql',
  '.env.example', '.env.production', 'dist/index.html', 'wrangler.jsonc', 'supabase/MASTER_SETUP.sql',
  'supabase/config.toml', 'supabase/functions/_shared/server.ts',
  'supabase/functions/invitation-email/index.ts',
  'supabase/functions/account-management/index.ts',
  'supabase/functions/invitation-expiry/index.ts',
  'supabase/functions/membership-decision/index.ts',
  'public/fonts/Cairo_400Regular.ttf', 'public/fonts/Cairo_700Bold.ttf',
  'public/sw.js', 'public/_headers', 'dist/_redirects', 'dist/manifest.webmanifest',
  'PERFORMANCE_SPORTIVE_NEW_PROJECT_REPORT.md',
  'PERFORMANCE_SPORTIVE_COMPLETION_REPORT_2026-11-24.md',
  'PLATFORM_OWNER_RELEASE_NOTES_2026-11-25.md',
  'BUILD_STATUS.md',
  'tests/supabase-rpc-schema.test.js',
  'scripts/build-final-zip.mjs', 'scripts/verify-final-zip.mjs'
]
const missingRequired = required.filter(name => !entries.includes(name))
check('all required deployment, test and documentation files present',
  missingRequired.length === 0, missingRequired)

const result = {
  zip: zipName,
  verifiedAt: new Date().toISOString(),
  bytes: bytes.length,
  sha256,
  entries: entries.length,
  checks,
  passed: checks.filter(item => item.ok).length,
  failed: checks.filter(item => !item.ok).length,
  ok: checks.every(item => item.ok)
}
fs.writeFileSync(outputPath, JSON.stringify(result, null, 2) + '\n')
console.log(JSON.stringify(result, null, 2))
if (!result.ok) process.exitCode = 1
