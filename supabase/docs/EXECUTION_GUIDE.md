# Execution guide — MASTER_SETUP.sql

Status: **LOCAL PREPARATION ONLY — NOT EXECUTED AGAINST ANY PROJECT**

Target reference: `dnauaplmyccplqxfjzur` — `https://dnauaplmyccplqxfjzur.supabase.co`.
The obsolete project reference recorded in the historical analysis is excluded
from this package.

## 1. What to run

`MASTER_SETUP.sql` is self-contained. Open the Supabase SQL Editor of an
**authorised disposable target**, create one new query, paste the whole file and
run it as the owning role. It contains no `psql \i`, `\connect` or other
shell-only commands, and it does not read other files.

The numbered `migrations/0001_*.sql` … `migrations/0011_*.sql` are the single
source of truth. `MASTER_SETUP.sql` is their ordered concatenation, regenerated
by `application/scripts/build-supabase-package.mjs`. Do not edit them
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

Skipping or reordering a step breaks later dependencies. The runner must stop on
the first error.

## 3. Re-execution and data protection

- Tables use `CREATE TABLE IF NOT EXISTS`; functions use `CREATE OR REPLACE`.
- Policies and triggers are replaced **by name** with `DROP POLICY IF EXISTS` /
  `DROP TRIGGER IF EXISTS` before recreation. No table, schema or application
  row is dropped.
- Seed rows use `ON CONFLICT`, so re-running does not duplicate roles or buckets.
- The file contains no `DROP TABLE`, `DROP SCHEMA`, `DROP DATABASE`,
  `TRUNCATE` or `DELETE FROM` against an application table.
- Historical results, archived BARÈME versions and retention archives are never
  rewritten by setup.

## 4. What SQL alone does NOT do

The following remain separate, explicitly authorised operations and are **not**
claimed to be performed by this file:

1. Auth provider settings, email confirmation policy, SMTP/email delivery.
2. Dashboard project settings, API settings, network restrictions.
3. Deployment of the two Edge Functions in `functions/`.
4. DNS, Cloudflare, GitHub or any hosting/deploy action.
5. Loading real historical data from the browser localStorage application.
6. Live validation of RLS, Auth, Storage and triggers (see `VALIDATION.md`).

## 5. After execution

Run the read-only checks in `VALIDATION.md`, review the results with the owner,
and only then consider the separate frontend integration steps in
`SETUP_GUIDE.md`. Stop if any check fails.
