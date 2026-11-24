# Setup guide

Status: **LOCAL PREPARATION + HOSTED MIGRATIONS 0012–0014 APPLIED; EDGE/CLOUDFLARE NOT DEPLOYED**

## 1. Environment variables

Copy `supabase/.env.example` to the application root `.env` only for local
inspection. It contains placeholder names only:

```text
VITE_SUPABASE_URL=https://dnauaplmyccplqxfjzur.supabase.co
VITE_SUPABASE_ANON_KEY=REPLACE_WITH_SUPABASE_ANON_KEY
```

Never add a real anon key, service-role key or `sb_secret_*` value to the
repository, the ZIP, or any frontend file. The frontend has no service-role
code path.

## 2. Database

- `MASTER_SETUP.sql` is a one-time clean bootstrap for a new, empty, disposable
  project only. **Do not run it against the existing Performance Sportive
  project** (`dnauaplmyccplqxfjzur`), which already contains tables and data.
- The existing project has been inspected read-only. Its current schema and
  migration history do not match the local numbered files one-to-one. The
  additive institution-creation patch is `migrations/0012_atomic_institution_creation.sql`;
  it still requires a separately approved, reviewed application step.
- Do not replay migrations 0001–0012 on the populated project.

## 3. Auth and invitations (dashboard settings, not external SMTP)

- Enable email sign-in and the required email confirmation policy in Supabase
  Auth.
- The invitation Edge Function uses Supabase Auth `inviteUserByEmail()`.
  This project does not configure Resend, Brevo, or another external SMTP
  provider. Actual delivery is subject to the current Supabase Auth email
  settings and provider limits; do not claim an invitation was sent unless the
  Auth API succeeds.
- Invitations store only a SHA-256 token hash. The raw token is returned once
  to the secured Edge Function and is not stored in the browser database.
- Accepting an invitation creates a `pending` membership. Access remains denied
  until a platform supervisor explicitly approves it.
- Expired invitations are rejected at redemption; the expiry sweep is a
  separate Edge Function and is not deployed yet.

## 4. Storage

Two private buckets are prepared: `institution-logos` (2 MiB, images) and
`training-programs` (8 MiB, PDF/DOC/DOCX). Object names must start with the
institution UUID followed by `/`. There are exactly seven object policies and
**no** client `DELETE` policy for training programs.

## 5. Edge Functions

`functions/invitation-email`, `functions/invitation-expiry` and
`functions/membership-decision` contain prepared handlers with JWT verification enabled in `config.toml`. Publishing
them is a remote operation and is explicitly **not** performed here. Review
CORS/CSP and secrets before any deployment.

## 6. Frontend integration

`src/lib/supabase/` is wired into `AppContext.jsx` and the persistence adapter.
When valid Supabase environment variables are present, the app uses Supabase
Auth and RLS-scoped repositories. Local demo mode remains available for local
development only. Production builds fail closed and do not seed or expose demo
accounts when Supabase configuration is missing.

## 7. Cloudflare build and deployment

- Build command: `npm ci && npm run build`
- Output directory: `dist`
- Root configuration: `wrangler.jsonc` (static assets only; SPA fallback)
- Required build variables: `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`
- No deployment or remote Cloudflare configuration was performed in this work.

