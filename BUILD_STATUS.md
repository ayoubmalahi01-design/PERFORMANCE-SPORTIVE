# Build status — 25 November 2026

This handoff archive contains the complete repaired application source, SQL migrations, Edge Function source, tests, and release scripts. It intentionally does **not** contain a `dist/` directory because a fresh production build could not be generated in the preparation environment.

## Verification performed

- ZIP/source input integrity: passed before edits.
- `node scripts/verify-static.mjs`: 44 passed, 0 failed, 1 skipped (45 checks).
- `node supabase/tests/run-static-checks.mjs`: 234 passed, 0 failed.
- Selected dependency-free application tests: 110 passed, 0 failed.
- Full `npm test`: 119 passed; 5 test files could not load because packages (`jszip`, `@supabase/supabase-js`, and PDF dependencies) were absent.
- JavaScript `.js` / `.mjs` syntax checks and service-worker syntax: passed.

## Why `dist/` is absent

`npm ci` could not finish because the environment could not resolve/reach `registry.npmjs.org` (`EAI_AGAIN`). The release ZIP builder correctly requires `dist/index.html` and will not label this source archive as a production release.

## Rebuild on a network-enabled machine

```bash
npm ci
npm test
npm run verify:static
npm run test:supabase
npm run build
npm run build:zip
npm run verify:zip
```

Only after all commands pass should `PERFORMANCE-SPORTIVE-FINAL.zip` be treated as the deployable bundle.

## Database and deployment boundary

Migrations 0013 and 0014 are prepared but not executed. Do not run `MASTER_SETUP.sql` against the existing Supabase project; it is a one-time bootstrap for a new empty project. Apply migration 0013 and then 0014 separately only after confirming the exact owner Auth profile. No Supabase, Cloudflare, GitHub, Auth, Storage, SMTP, or production deployment action was performed during this preparation.
