# Frontend integration surface

Status: **wired locally at the persistence boundary; not remotely verified.**
`application/src/context/AppContext.jsx` imports the modules below and boots a
real Supabase client when valid configuration is present. Without it, the
unchanged local-demo mode remains active.

## Files under `application/src/lib/supabase/`

| File | Purpose |
|---|---|
| `errors.js` | Explicit fail-closed errors: not configured, no institution scope, inactive membership. |
| `authService.js` | Supabase Auth sign-in/sign-up, invitation redemption, `app.my_context()`, sign-out and auth listener. |
| `repositories.js` | Institution-scoped reads/writes for students, results, status history, attendance, Hooper, measurements, programs, Storage, notebook and invitations. |
| `dbAdapter.js` | Real snapshot load and diff persistence, camel/snake mapping, UUID remapping, fail-closed deletes. |
| `invitationService.js` | Calls the secured invitation Edge Functions with only the signed-in user's JWT. |
| `types.ts` | Hand-written types for the new enums, core rows and client context. |
| `index.js` | Barrel export. |

## Compatibility notes

- Institution scope comes from RPC `app.my_context()` (`institution_ids`), not
  from `profiles.institution_id`, which does not exist in the new schema.
- All app-schema RPC calls use `client.schema('app').rpc('<name>', args)`.
  supabase-js requires the schema as a separate selector; passing
  `client.rpc('app.<name>', args)` sends the wrong function name and must never
  be used. Table reads/writes via `.from()` remain on the default `public`
  schema; the client's default schema is never changed to `app`.
- The `app` schema must be listed under Supabase Data API **Exposed schemas**
  for PostgREST to reach these functions. `supabase/config.toml` declares it
  for local development only; the hosted project's setting has **not** been
  verified in this local mission.
- `getSupabase()` returns `null` unless placeholder-free configuration exists;
  services throw instead of falling back to local demo data.
- No service-role key path exists. No fake success object is returned.
- File bytes are uploaded to private Storage with institution-prefixed object
  paths; reads use signed URLs.
- In Supabase mode no application data is written to localStorage; local demo
  storage is used only when Supabase is not configured.

## Still required before a production claim

1. Apply and live-test the SQL migrations in an authorized environment.
2. Verify two-institution RLS isolation and Auth/invitation flows.
3. Deploy the four Edge Functions (`invitation-email`, `invitation-expiry`,
   `membership-decision`, `account-management`) with server-only secrets and
   verify one real invitation e-mail plus the expiry/decision/account endpoints.
4. Add integration tests asserting denied cross-institution access and denied
   non-owner notebook access.
