# PERFORMANCE SPORTIVE — Déploiement pas à pas (2026-11-25)

Le ZIP est une **source complète**. Le dossier `dist/` n'y est pas : Cloudflare le fabrique
(`npm run build`). La clé Supabase n'est PAS dans le ZIP, volontairement : elle se colle une seule fois (étape 2).

## 1) Supabase (une seule fois)
1. SQL : migrations 0001 à 0012 déjà appliquées → **rien de nouveau à exécuter**.
2. Settings → API → **Exposed schemas** : `public` ET `app`.
3. Authentication → URL Configuration : Site URL = votre lien Cloudflare ;
   Redirect URLs : `<lien>/**` (ou `<lien>/login`).
4. Edge Functions → Secrets : `APP_URL` = votre lien Cloudflare (sans `/` final).
   (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` sont fournis automatiquement.)
5. Déployer les 3 fonctions :
   `supabase functions deploy invitation-email`
   `supabase functions deploy invitation-expiry`
   `supabase functions deploy membership-decision`

## 2) La clé (la seule chose à coller)
Supabase → Settings → API Keys → copier la clé **anon / publishable** (`eyJ…` ou `sb_publishable_…`).
JAMAIS `service_role` ni `sb_secret_…`.

Cloudflare → Workers & Pages → sport-performance → Settings → **Build** → **Variables and secrets**
(variables de BUILD, pas de runtime) :
- `VITE_SUPABASE_URL` = `https://dnauaplmyccplqxfjzur.supabase.co`
- `VITE_SUPABASE_ANON_KEY` = la clé anon copiée
Build command : `npm ci && npm run build` — puis **Retry deployment**.

(Test en local : copier `.env.example` en `.env`, remplacer la ligne ANON_KEY, `npm ci`, `npm run build`.)

## 3) GitHub
Supprimer du dépôt : le dossier `dist/` et le fichier `.env`. Ajouter `.gitignore` (inclus).
Envoyer le contenu du ZIP (sans `node_modules`).

## 4) Vérification (2 minutes)
1. Ouvrir le site, vider les données du site une fois (PWA : cache v4).
2. F12 → Network → se connecter :
   - aucune requête vers `supabase.co` ⇒ clé/URL absentes du build (étape 2) ;
   - `auth/v1/token` rouge 400 ⇒ e-mail/mot de passe ;
   - une requête `rest/v1/<table>` rouge ⇒ noter la table et le code.
3. Paramètres → créer une institution → elle apparaît dans « Invitations » → inviter un directeur.
