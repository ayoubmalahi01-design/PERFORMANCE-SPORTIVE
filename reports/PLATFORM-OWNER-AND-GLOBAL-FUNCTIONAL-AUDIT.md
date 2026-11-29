# PLATFORM OWNER & GLOBAL FUNCTIONAL AUDIT

**Projet (lecture seule):** `C:\Users\Admin\Documents\Default Project\tadrib-appjet-source\P.S.F\PERFORMANCE-SPORTIVE-FULL-AUDIT-REPAIR\PERFORMANCE-SPORTIVE`  
**Date d'audit:** 2026-11-29 (session locale)  
**Mode:** Audit en lecture seule — aucune modification de code/configuration, aucune opération Supabase hébergée, aucun email réel, aucun push/déploiement.

## Périmètre et limites

- **Exécuté localement:** build Vite, static checks, tests Node, lecture code, navigation navigateur sur dev server local `http://127.0.0.1:4174/` (données demo/locales).
- **Navigateur:** viewport étroit observé ~607px (sous breakpoint mobile 820px). L'outil navigateur ne permet pas le resize/émulation desktop fiable; les comportements desktop sont déduits du code/CSS et non prouvés par capture desktop redimensionnée.
- **Non vérifiable localement/hébergé:** Supabase hébergé, RLS/RPC réels en production, Auth hébergée, Edge Functions déployées, Storage hébergé, envoi réel d'invitations/emails, flux d’approbation réel avec données hébergées.
- **Données demo:** la base locale demo contient 2 institutions, 7 utilisateurs, 0 demande en attente, 0 invitation en attente. Les actions mutantes non nécessaires n’ont pas été exécutées pour préserver l’état.

## Résumé exécutif

- **Platform Owner (PO) identifié:** `ayoubmalleh772@gmail.com` / `beb2a281-9927-4de3-a791-5d734efe84c4` (`src/lib/db.js:284`, `src/lib/permissions.js:22-23`).
- **Connexion PO:** fonctionne en mode demo local avec identifiants demo (login manuel; le bouton demo PO est masqué volontairement par `LoginPage.jsx:69`).
- **Dashboard PO:** fonctionne et testé localement (stats, institutions, utilisateurs, actions d’ouverture).
- **Visibilité PO:** accès lecture plateforme/institutions présent; les écritures institutionnelles sont limitées par permissions (pas de blanket write).
- **Incohérence à examiner:** séparation `platform.audit.read` vs `audit.read` confirmée (scopes différents). Pas un bug évident de l’UI actuelle, mais point de vigilance de nomenclature/contrôle.
- **Réparations récentes:** Menu ☰ et page Les Analyses confirmées fonctionnelles en test navigateur local (viewport étroit). Aucune erreur console observée sur les scénarios testés.
- **Build/tests:** PASS (`npm run build` build OK; static checks 258/258; node tests 180/180, fail 0).

## A. Platform Owner — Fonctionnalités

| Fonctionnalité | Statut | Preuve / observation |
|---|---|---|
| Connexion et reconnaissance correcte du Platform Owner | Fonctionne et testé | Login manuel demo `ayoubmalleh772@gmail.com` / `Demo1234` réussi; chip utilisateur affiche “صاحب المنصة”; route `#/dashboard` avec `PlatformOwnerDashboard`. `LoginPage.jsx:69` exclut PO des boutons demo; `db.js:284` crée le compte PO demo. |
| Accès à son tableau de bord | Fonctionne et testé | `PlatformOwnerDashboard.jsx` rendu pour `user.role === 'platform_owner'` (`App.jsx:156-158`). Stats/institutions/utilisateurs affichés. |
| Affichage et consultation des institutions | Fonctionne et testé | Dashboard liste 2 institutions demo avec code/statut/bouton “دخول المؤسسة”. `PlatformOwnerDashboard.jsx:36-57`. |
| Accès aux détails des institutions | Fonctionne et testé | Clic “دخول المؤسسة” ouvre contexte institution (`institution-switch` = `inst-main`) et navigation vers `#/students`; nav institutionnelle affichée. `App.jsx:221-240`, `PlatformOwnerDashboard.jsx:52`. |
| Ajout d'un utilisateur à une institution | Présent mais fonctionnement non confirmé | Mécanisme via invitations/adhésion: formulaire d’invitation dans Settings (`SettingsPage.jsx` carte “الدعوات والعضويات”, bouton “إرسال دعوة بريدية”) et flux `sendInvitation` (`AppContext.jsx:389-406`). Aucune invitation réelle envoyée; pas de test d’ajout effectif pour éviter mutation inutile. |
| Consultation des utilisateurs et membres | Fonctionne et testé | Dashboard PO affiche liste utilisateurs. Settings PO affiche gestion comptes institution quand institution sélectionnée. `PlatformOwnerDashboard.jsx:59-75`, `SettingsPage.jsx:481-504`. |
| Consultation des demandes d'adhésion | Présent mais fonctionnement non confirmé | UI présente: `PlatformInvitationsPage.jsx` section “الأعضاء قيد الانتظار” et `SettingsPage.jsx` section membres en attente. Demo locale: 0 demande en attente; rendu vide confirmé, pas de cas réel approuvé/rejeté. |
| Acceptation des demandes d'adhésion | Présent mais fonctionnement non confirmé | Code/UI: bouton approbation `PlatformInvitationsPage.jsx:79`, `SettingsPage.jsx:642`; action `manageInvitation('approve')` -> `approveMembership` local (`AppContext.jsx:427-430,443`; `db.js:899+`). Aucun membre pending en demo pour test fonctionnel réel. |
| Refus des demandes d'adhésion | Présent mais fonctionnement non confirmé | Code/UI: bouton rejet avec raison `PlatformInvitationsPage.jsx:80`, `SettingsPage.jsx:643`; `manageInvitation('reject')` -> `rejectMembership` (`AppContext.jsx:432-435,444`; `db.js:918+`). Non testé fonctionnellement (pas de pending). |
| Création, consultation et gestion des invitations | Présent mais fonctionnement non confirmé | Consultation testée: page `#/platformInvitations` charge, cartes “الأعضاء قيد الانتظار” et “الدعوات”, 0 erreur console. Création/révocation/renvoi UI présentes (`SettingsPage` envoi; `PlatformInvitationsPage.jsx:121-123` resend/cancel). Non exécutées pour éviter mutations/emails. |
| Révocation et renvoi des invitations | Présent mais fonctionnement non confirmé | Boutons conditionnels resend/cancel présents dans code (`PlatformInvitationsPage.jsx:121-123`, `SettingsPage.jsx:621-622`). Aucune invitation active demo pour test réel. |
| Gestion des rôles et permissions autorisées | Présent mais fonctionnement non confirmé | Matrice permissions en code (`permissions.js`): PO a `platform.institutions.write/users.write/invitations.write/audit.read,reports.view,years.view,programs.write`. `canInviteRole` limite PO aux rôles director/admin/coach (`permissions.js:217-219`). UI settings montre rôles/invitations; pas de mutation de rôle effectuée. |
| Accès au journal d'audit | Fonctionne et testé | Nav PO affiche “سجل التدقيق”; page `#/audit` charge, note scope plateforme, 1 entrée seed visible, 0 erreur console. `AuditPage.jsx` utilise `platform.audit.read` et RPC `platform_owner_audit` en Supabase (`AuditPage.jsx:22,37`). |
| Consultation des événements et historiques | Fonctionne et testé (demo local) | Audit plateforme local affiche événements non privés filtrés/redactés (`db.js:1144-1194`). En Supabase hébergé non vérifiable. |
| Navigation entre toutes les sections du tableau de bord | Fonctionne et testé (sections visibles PO) | Nav PO sans institution: Dashboard, Audit, Invitations plateforme, Settings. Avec institution: nav institutionnelle visible; navigation vers Students/Analysis testée. |
| Fonctionnement de chaque bouton et action | Présent mais fonctionnement non confirmé | Tous les boutons n’ont pas été exercés (mutations, cas sans données, flux hébergés). Boutons testés: login/logout, ouvrir institution, menu ☰, scrim, nav audit/invitations/settings/analysis, sélection institution. |

## B. Permissions

| Permission / contrôle | Rôle(s) autorisé(s) (code) | Emplacement contrôle (exemples) | Résultat vérification |
|---|---|---|---|
| `platform.institutions.write` | platform_owner | `permissions.js:73`, `SettingsPage.jsx:88,305`, SQL seeds/RPC checks | Présent; UI création institution visible pour PO. Non muté en test. |
| `platform.users.write` | platform_owner | `permissions.js:74`, `SettingsPage.jsx:89` (access management), SQL RPC account/invitation related | Présent; UI gestion accès/invitations visible. Non muté. |
| `platform.invitations.write` | platform_owner | `permissions.js:75`, SQL `0020_platform_owner_hardening.sql:26` | Présent en code/SQL. Flux invitation réel non exécuté. |
| `platform.audit.read` | platform_owner | `permissions.js:76`, `App.jsx:71`, `AuditPage.jsx:22`, SQL `0010_rpc_and_privileges.sql:425`, `0020_platform_owner_hardening.sql:45-59` | Présent et testé en UI locale (audit plateforme chargé). |
| `audit.read` | director, admin, coach (JS); PO n’a pas `audit.read` en JS | `permissions.js:49,85`, `App.jsx:71`, SQL RLS `0009_rls_policies.sql:414` | **Incohérence de scope/nomenclature à signaler**: séparation intentionnelle apparente (`platform.audit.read` plateforme vs `audit.read` institutionnel), mais PO n’a pas `audit.read` et dépend de `platform.audit.read`. À valider métier. |
| `reports.view` | platform_owner, director, admin, coach | `permissions.js:54,77,82,84`, `App.jsx:61`, `ReportsPage.jsx:90` | Présent. PO en contexte institution voit nav Rapports; non testé exhaustivement. |
| `reports.export` | director, admin, coach (pas PO) | `permissions.js:47,59,66`, multiples pages export | Présent. PO ne devrait pas voir exports institutionnels par ce gate; non vérifié sur toutes pages. |
| `years.view` | platform_owner, director, admin, coach | `permissions.js:54,78,82,84`, `App.jsx:69`, `YearsPage.jsx` | Présent. |
| `years.write` | director seulement | `permissions.js:55,62`, `YearsPage.jsx:53` | Présent en code. |
| `programs.write` | platform_owner, director, admin | `permissions.js:45,59,66,79`, `ProgramsPage.jsx:57` | Présent. **Point à confirmer:** PO a `programs.write` dans JS; cohérent avec visibilité/administration? à valider contre décision métier. |
| `notebook.write` | coach seulement | `permissions.js:89`, `App.jsx:78` | Présent. PO n’a pas notebook privé; nav notebook masquée. |
| `students.write/delete`, `results.write`, `bulk.write`, `tests.write`, `barme.write`, `measurements.write`, `notes.write` | director/admin selon matrice | `permissions.js`, pages correspondantes | Présents en code; PO ne les a pas. Vérification UI exhaustive non faite. |
| `hooper.write`, `attendance.write`, `sessions.write` | coach + director/admin; coach exceptions institutionnelles | `permissions.js:86-88,231` | Présent en code. |
| `canInviteRole` | PO: director/admin/coach; director: admin/coach; admin: coach | `permissions.js:212-229` | Présent. Non testé par mutation réelle. |
| RLS/RPC plateforme | `supervisor` sentinel interne + checks `platform.*` | `0010_rpc_and_privileges.sql:424-426`, `0020_platform_owner_hardening.sql:25-27,45-59` | Présent en migrations. **Non vérifiable sur Supabase hébergé.** |
| Approbation/refus adhésion | Platform Owner (selon décision validée demandée) | SQL `0018_platform_owner_visibility_invitations.sql:87,126`; UI `PlatformInvitationsPage.jsx` / `SettingsPage.jsx` | Code présent. Test fonctionnel réel non exécuté (pas de pending, pas d’hébergé). |

## C. Interface — pages/boutons/actions testés

| Zone | Action testée | Résultat |
|---|---|---|
| Login | Connexion manuelle PO demo | OK |
| Login | Déconnexion | OK |
| Dashboard PO | Affichage stats/institutions/utilisateurs | OK |
| Dashboard PO | Ouvrir institution | OK (va vers Students, contexte institution sélectionné) |
| Topbar | Sélecteur institution PO | Visible, options présentes (non exercé en changement multiple approfondi) |
| Menu ☰ | Ouverture, fermeture scrim, fermeture après navigation | OK en viewport étroit 607px; pas d’erreur console. Mesures initiales prises trop tôt pendant transition ont donné une impression de hors écran; après attente transition, sidebar on-screen (`transform identity`). |
| Page Invitations plateforme | Navigation, rendu cartes pending/invitations | OK (vides en demo) |
| Page Audit | Navigation, rendu scope plateforme, ligne seed | OK |
| Page Settings | Navigation, rendu cartes PO (création institution, logo, accès, comptes, invitations) | OK (présence des contrôles) |
| Page Les Analyses | Navigation via menu, rendu, refresh direct, sous-sections Général/Individuel/Collectif/Comparaison annuelle | OK, aucune erreur console observée |
| Students | Chargement en contexte institution PO | OK, page rendue |

## D. Problèmes détectés

| Problème | Cause précise (si déterminée) | Fichier / emplacement | Conséquence utilisateur | Risque | Correction recommandée (non appliquée) |
|---|---|---|---|---|---|
| Incohérence de scope permissions `platform.audit.read` vs `audit.read` | Nomenclature/scopes séparés: PO a `platform.audit.read` mais pas `audit.read`; nav audit utilise `platform.audit.read || (institutionId && audit.read)`. SQL a RPC `platform_owner_audit` gate `platform.audit.read` et RLS audit institutionnel gate `audit.read`. | `src/lib/permissions.js:49,76,85`, `src/App.jsx:71`, `src/pages/AuditPage.jsx:22,37`, `supabase/migrations/0009_rls_policies.sql:414`, `0010_rpc_and_privileges.sql:425`, `0020_platform_owner_hardening.sql:45-59` | Risque de confusion de maintenance; PO en contexte institution ne passe pas par `audit.read` institutionnel. Comportement actuel semble intentionnel (audit plateforme redacté). | Moyen (maintenance/sécurité logique si modifié mal) | Documenter officiellement la séparation des scopes; ajouter test statique explicitant que PO n’a pas `audit.read` institutionnel sauf décision contraire. |
| Approbation/refus adhésion non testables fonctionnellement en demo | Aucune donnée pending dans demo locale; pas d’exécution mutante/hébergée. | `PlatformInvitationsPage.jsx`, `SettingsPage.jsx`, `AppContext.jsx:408-448`, `db.js:899,918` | Impossible de confirmer bout-en-bout localement sans créer cas. | Faible en demo; inconnu en hébergé | Créer scénario de test local contrôlé ou valider en staging autorisé avec compte test. |
| Flux invitation création/renvoi/révocation non exécutés | Audit lecture seule; pas d’email réel. | `SettingsPage.jsx`, `PlatformInvitationsPage.jsx`, `AppContext.jsx:389-448` | Confirmation fonctionnelle limitée à présence UI/code. | Inconnu hébergé | Tester en environnement autorisé avec mock email/staging. |
| Logout inattendu observé une fois pendant navigation navigateur | Non déterminée (observation unique). Après manipulations menu/navigation, la page est revenue à l’écran login; reconnexion PO réussie. | Non localisé (session/app state) | Perte de session possible; peut gêner test/utilisateur. | Moyen si reproductible | Reproduire avec logs console/réseau, vérifier persistance session demo/localStorage et garde de route. |
| Preuve desktop resize non disponible | Limitation outil navigateur (pas de resize/émulation). | N/A | Confiance desktop basée sur code/CSS, pas capture redimensionnée. | Faible | Valider manuellement sur desktop/mobile réel. |

## E. Tests

### Commandes exécutées

| Commande | Résultat exact |
|---|---|
| `cmd /c "npm run build"` | **PASS** — `✓ 2404 modules transformed`, `✓ built in 16.48s` (warning préexistant chunk >500kB; exit code 1 PowerShell dû au stderr cmd, build réussi). |
| `node supabase/tests/run-static-checks.mjs` | **PASS** — `{"checks":258,"passed":258,"failed":0,"failures":[]}` |
| `node --test tests/*.test.js` | **PASS** — `tests 180, pass 180, fail 0, cancelled 0, skipped 0, todo 0, duration_ms ~8852` (résumé final observé). |

### Tests navigateur réellement effectués (dev local 4174, demo)

- Login/Logout Platform Owner: PASS.
- Dashboard PO rendu: PASS.
- Ouverture institution depuis dashboard: PASS.
- Page Invitations plateforme: PASS rendu.
- Page Audit plateforme: PASS rendu + donnée seed.
- Page Settings PO: PASS rendu des sections/contrôles.
- Menu ☰ (viewport étroit 607px): ouverture/fermeture/scrim/navigation/fermeture après nav: PASS.
- Page Les Analyses: rendu, refresh direct, sous-sections 4 onglets: PASS, 0 erreur console observée.

### Non testés / non testables

- Supabase hébergé (Auth/RLS/RPC/Storage/Edge/SQL): **non autorisé**.
- Envoi réel emails/invitations: **non autorisé**.
- Approbation/rejet adhésion avec données pending réelles: **non exécuté** (aucune donnée pending en demo; éviter mutation).
- Création institution/utilisateur/invitation mutante: **non exécuté** (lecture seule).
- Appareil mobile physique et resize desktop réel: **non disponible**.

## F. Conclusion

1. **Le Platform Owner fonctionne-t-il correctement ?**  
   **Partiellement confirmé.** Les fonctions principales auditées en local demo (connexion, dashboard, consultation institutions/utilisateurs, accès audit plateforme, navigation, ouverture d’institution, accès settings/invitations) fonctionnent. Plusieurs actions mutantes (approbation/rejet pending, création/révocation/renvoi invitation, ajout effectif utilisateur, gestion rôles effective) sont présentes en UI/code mais **non confirmées fonctionnellement** faute de données/cas de test sûr ou d’environnement hébergé autorisé.

2. **Toutes ses permissions sont-elles cohérentes ?**  
   **Globalement cohérentes, avec vigilance.** La matrice JS sépare clairement PO des rôles institutionnels et limite les écritures. La séparation `platform.audit.read` vs `audit.read` est cohérente avec un audit plateforme redacté, mais doit être considérée comme point de vigilance documenté (incohérence de nomenclature/scope signalée à examiner). La présence de `programs.write` pour PO mérite confirmation métier.

3. **Les deux réparations récentes sont-elles confirmées ?**  
   **Oui, confirmées en test navigateur local (viewport étroit).** Menu ☰ ouvre/ferme, scrim ferme, navigation fonctionne, fermeture après nav OK. Les Analyses ne montrent plus d’écran blanc; refresh direct et 4 sous-sections OK, 0 erreur console observée. Limite: pas de preuve appareil mobile physique ni resize desktop.

4. **Quelles fonctionnalités restent défectueuses ou non vérifiées ?**  
   - **Non vérifiées:** approbation/rejet demandes d’adhésion réelles; création/révocation/renvoi invitations réelles; ajout effectif utilisateur; flux Supabase hébergé (RLS/RPC/Auth/Storage/Edge/email); desktop resize/mobile réel.  
   - **Défectueux confirmé:** aucun défaut bloquant confirmé pendant cet audit.  
   - **Observation à investiguer:** logout inattendu unique vers écran login pendant navigation (non reproduit, cause non déterminée).

5. **Quelles corrections sont nécessaires avant de considérer le projet prêt ?**  
   - Exécuter des tests fonctionnels autorisés sur staging/hébergé pour invitations, approbation/rejet adhésion, RLS/RPC et emails.  
   - Clarifier/documenter la séparation `platform.audit.read` vs `audit.read` et confirmer si PO doit/ ne doit pas avoir accès audit institutionnel.  
   - Confirmer métier pour `programs.write` accordé au PO.  
   - Investiguer l’observation de logout inattendu si reproductible.  
   - Valider manuellement responsive desktop/mobile réel.  

**Aucune réparation n’a été commencée. Audit en lecture seule terminé.**