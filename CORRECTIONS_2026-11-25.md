# Corrections 2026-11-25

1. package.json + package-lock.json: removed all "latest" ranges (react, react-dom, vite,
   @vitejs/plugin-react, lucide-react, typescript). They are now pinned (^) to the exact
   majors already resolved in package-lock.json, so a future major release cannot break the build.
2. public/_redirects removed: wrangler.jsonc already sets "not_found_handling": "single-page-application",
   so the rule `/* /index.html 200` is redundant and can be rejected by Workers static assets as a redirect loop.
   scripts/verify-final-zip.mjs no longer requires dist/_redirects.
3. No business logic, UI, SQL or tests were changed.

Still to do on a machine WITH internet: npm ci, npm test, npm run build, deploy.
Set VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY as build variables on Cloudflare (a production build without them shows a configuration error by design).

## Round 2
4. supabase/functions/invitation-email/index.ts: the platform supervisor only holds `platform.invitations.write`,
   but the function required `invitations.write` (institution roles only) -> every invitation sent by the supervisor
   returned 403 "forbidden". Now either permission is accepted (scope still enforced by app.create_invitation).
   >>> The Edge Function must be (re)deployed for this to take effect: `supabase functions deploy invitation-email`.
5. SettingsPage.jsx + i18n.js: every invitation failure used to display "not allowed". Now the real reason is shown
   (forbidden / e-mail delivery failed / service not deployed / invalid data).
6. styles.css: desktop scale starts at 821px (root font 14px, tighter paddings, auto-fit form grid).
7. SettingsPage.jsx: institution creation errors now show the real code/message.
8. src/lib/supabase/repositories.js: selectTable (and listResults/listAttendance) did not await the Supabase query, so every table read returned null -> empty institutions/users/students in the UI even though rows exist in Supabase. Fixed with await.
