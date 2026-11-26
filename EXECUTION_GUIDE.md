# Execution guide — MASTER_SETUP.sql

Status: **LOCAL PREPARATION ONLY — NOT EXECUTED AGAINST ANY PROJECT**

Target reference: `dnauaplmyccplqxfjzur` — `https://dnauaplmyccplqxfjzur.supabase.co`.
The obsolete project reference recorded in the historical analysis is excluded
from this package.

## 1. What to run

`MASTER_SETUP.sql` is self-contained. It is a one-time bootstrap for a **new, empty, disposable Supabase project only**. Never paste it into the existing Performance Sportive project (`dnauaplmyccplqxfjzur`): that project already has application tables and existing data. The current project needs a separately reviewed additive patch, not a full bootstrap. It contains no `psql \i`, `\connect` or other shell-only commands, and it does not read other files.

The numbered `migrations/0001_*.sql` … `migrations/0012_*.sql` are the single
source of truth. `MASTER_SETUP.sql` is their ordered concatenation, regenerated
by `scripts/build-supabase-package.mjs`. Do not edit them
independently.

## 2. Order and dependencies

| Step | File | Creates |
|---|---|---|
| 0001 | `foundations` | schemas, extensions, enum types |
| 0002 | `platform_identity` | institutions, profiles, memberships, invitations, role catalog |
| 0003 | `institution_configuration` | sections, years, test definitions, BARÈME, students, notes, cancellations |
| 0004 | `results_health_attendance` | results, status history, attendance, sessions, Hooper, measurements |
| 0005 | `communication_files_notebook` | conversations, messages, programs, logo history, private coach notebook |
| 0006 | `audit_and_retention` | append-only audit log, deletion archives |
| 0007 | `authorization_functions` | authoritative role/scope helpers |
| 0008 | `triggers` | timestamps, lineage, validation, append-only guards, audit capture |
| 0009 | `rls_policies` | Row Level Security on all protected tables |
| 0010 | `rpc_and_privileges` | audited RPCs, invitations, approvals, retention, privilege hardening |
| 0011 | `storage_and_seeds` | private buckets, seven Storage policies, permission catalog seed, context RPC |
| 0012 | `atomic_institution_creation` | atomic institution creation RPC, creator-derived supervisor scope, immutable creator attribution, direct-insert closure |

Skipping or reordering a step breaks later dependencies. The runner must stop on
the first error. This is not a repeatable upgrade migration and must not be run against the existing populated project.

## 3. One-time execution and data protection

- This is a one-time bootstrap, not a repeatable migration. Do not run it twice.
- Do not run it against the existing Performance Sportive project. The hosted
  project already has application tables and data; use only a separately
  reviewed additive patch for that project.
- The bootstrap defines archive-backed deletion RPCs but does not call them.
- Historical results and archived BARÈME versions are not rewritten by setup.

## 4. What SQL alone does NOT do

The following remain separate, explicitly authorised operations and are **not**
claimed to be performed by this file:

1. Auth provider settings and email confirmation policy. The app uses Supabase Auth `inviteUserByEmail()` and does not configure an external SMTP provider.
2. Dashboard project settings, API settings, network restrictions.
3. Deployment of the three Edge Functions in `functions/`.
4. DNS, Cloudflare, GitHub or any hosting/deploy action.
5. Loading real historical data from the browser localStorage application.
6. Live validation of RLS, Auth, Storage and triggers (see `VALIDATION.md`).

## 5. After execution

Run the read-only checks in `VALIDATION.md` in the disposable environment and
review the results with the owner. The frontend integration is already prepared
in this source tree. Stop if any check fails; do not migrate the populated
hosted project with this bootstrap.
