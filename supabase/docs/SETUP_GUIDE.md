# Setup guide

Status: **LOCAL PREPARATION ONLY — NOT CONNECTED**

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

1. Apply `MASTER_SETUP.sql` as described in `EXECUTION_GUIDE.md` in an authorised
   disposable environment.
2. Run the validation queries in `VALIDATION.md`.
3. Confirm the permission catalog contains exactly four roles:
   `supervisor`, `director`, `admin`, `coach`. `manager` is normalised to
   `director` and is never a stored role.

## 3. Auth and invitations (dashboard steps, not SQL)

- Enable email sign-in and email confirmation in Auth settings.
- Configure an approved SMTP/email provider before expecting invitation email
  delivery. The `invitation-email` Edge Function is a `501 not_implemented`
  placeholder until an approved sender is supplied.
- Invitations store only a SHA-256 token hash. The raw token is returned once by
  `app.create_invitation`; plan a secure handoff until email delivery exists.
- Accepting an invitation creates a `pending` membership. Access remains denied
  until a platform supervisor explicitly approves it.
- Expired invitations are rejected at redemption; scheduling `app.expire_invitations()`
  is a separate operational decision.

## 4. Storage

Two private buckets are prepared: `institution-logos` (2 MiB, images) and
`training-programs` (8 MiB, PDF/DOC/DOCX). Object names must start with the
institution UUID followed by `/`. There are exactly seven object policies and
**no** client `DELETE` policy for training programs.

## 5. Edge Functions

`functions/invitation-email` and `functions/membership-decision` contain
prepared handlers with JWT verification enabled in `config.toml`. Publishing
them is a remote operation and is explicitly **not** performed here. Review
CORS/CSP and secrets before any deployment.

## 6. Frontend integration

`src/lib/supabase/` contains fail-closed prepared services (`errors.js`,
`authService.js`, `repositories.js`, `types.ts`, `index.js`). They are not wired
into `AppContext.jsx`/pages: the running app still uses `localStorage` through
`src/lib/db.js`. Switching persistence is a separate authorised change; no fake
fallback or synthetic success is provided. Use `app.my_context()` rather than
the older `supabaseClient.js` helper, which targets the previous schema shape.
