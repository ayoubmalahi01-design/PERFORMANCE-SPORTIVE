-- =============================================================================
-- PERFORMANCE SPORTIVE — MASTER_SETUP.sql
-- Generated clean-install SQL for a NEW, EMPTY Supabase project only
-- =============================================================================
-- STATUS: GENERATED LOCALLY. NOT EXECUTED. NOT APPLIED TO ANY HOSTED PROJECT.
-- Reference project: dnauaplmyccplqxfjzur (https://dnauaplmyccplqxfjzur.supabase.co) — DO NOT RUN THIS FILE THERE.
--
-- HOW TO USE:
--   1. Create a brand-new, empty Supabase project.
--   2. Ensure the fixed Platform Owner Auth identity exists before migrations that
--      enforce it (0014+). See supabase/docs/MIGRATION_ORDER.md / INSTALLATION.
--   3. Run this file once in the SQL editor, or apply numbered migrations in order.
--   4. Stop on the first SQL error. This file is not repeatable on a non-empty DB.
--
-- DATA SAFETY:
--   Defines schema, RLS, functions, triggers and RPCs. Some RPCs support
--   archive-backed deletion only after explicit role checks and exact confirmation.
--   Defining an RPC does not execute it.
--
-- NOT PERFORMED BY THIS FILE: Edge Function deployment, Auth email settings,
-- DNS, hosting, secrets, live verification, or any remote operation.
--
-- SOURCE OF TRUTH: numbered migrations in supabase/migrations are the historical
-- source record. This file is regenerated from them by
-- scripts/build-supabase-package.mjs. Do not edit generated file independently.
-- =============================================================================

-- BEGIN MIGRATION 0001_foundations.sql
-- Source: supabase/migrations/0001_foundations.sql
-- =============================================================================
-- PERFORMANCE SPORTIVE — NEW SUPABASE IMPLEMENTATION
-- Migration 0001 — Foundations: schemas, extensions, enumerations
-- =============================================================================
-- Prerequisites:
--   * Empty Supabase database (no existing application schema).
--   * Migration executed in numeric order by the Supabase migration runner.
--     If applied manually with psql, use: psql -v ON_ERROR_STOP=1 -1 -f <file>
--   * No remote operation is performed by this repository itself.
--
-- Scope: schemas and shared enum types only. No application table is created
-- here; every later migration depends on these objects.
-- =============================================================================

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- Application API schema (SECURITY DEFINER RPC entry points).
create schema if not exists app;

-- Private helper schema. No table privileges are ever granted here; 0010 grants
-- only schema USAGE and EXECUTE on the named helpers that RLS must evaluate.
create schema if not exists app_private;

revoke all on schema app_private from public, anon, authenticated, service_role;
grant usage on schema app to authenticated;
grant usage on schema public to authenticated;

-- -----------------------------------------------------------------------------
-- Enumerations. DO blocks make the migration safely re-runnable at the type
-- level without changing existing enumeration values.
-- -----------------------------------------------------------------------------

do $$ begin
  create type public.app_role as enum ('supervisor', 'platform_owner', 'director', 'admin', 'coach');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.membership_status as enum ('pending', 'active', 'rejected');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.invitation_status as enum ('sent', 'accepted', 'expired', 'cancelled', 'revoked');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.year_status as enum ('planning', 'active', 'closed', 'archived');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.result_status as enum ('pending', 'performed', 'exempt');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.attendance_status as enum ('present', 'absent', 'late');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.absence_reason as enum ('ordinary', 'permission', 'exempt', 'duty');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.hooper_classification as enum ('excellent', 'good', 'moderate', 'poor', 'very_poor');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.gender as enum ('male', 'female');
exception when duplicate_object then null; end $$;

comment on type public.app_role is
  'Public roles are platform_owner, director, admin and coach. The legacy supervisor enum label is retained only as an internal compatibility sentinel and is never assignable to a user or membership.';

comment on schema app_private is
  'Private SECURITY DEFINER helpers. No direct privileges are granted to client roles.';
-- END MIGRATION 0001_foundations.sql

-- BEGIN MIGRATION 0002_platform_identity.sql
-- Source: supabase/migrations/0002_platform_identity.sql

-- =============================================================================
-- Migration 0002 — Platform identity and institution memberships
-- Depends on: 0001_foundations.sql
--
-- Architecture:
--   * profiles = global user identity only.
--   * institution_memberships.role = institution-specific role.
--   * profiles.platform_role = platform-level role only (supervisor).
--   * A user may have different roles in different institutions.
--   * Supervisor access to an institution is explicit and separately granted.
--   * No institution is visible to a supervisor merely because of that role.
--
-- IMPORTANT:
--   Migrations 0007–0011 must use this architecture.
--   They must not reference profiles.role or assume a global institution role.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Global user profiles
-- -----------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key
    references auth.users(id) on delete cascade,

  email text,
  full_name text not null default '',

  -- Platform-level role only.
  -- Institution roles MUST NOT be stored here.
  platform_role public.app_role,

  phone text,
  avatar_path text,

  preferred_language text not null default 'ar',

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint profiles_email_normalized
    check (email is null or email = lower(btrim(email))),

  constraint profiles_full_name_not_blank
    check (btrim(full_name) <> ''),

  constraint profiles_platform_role_check
    check (
      platform_role is null
      or platform_role = 'supervisor'
    ),

  constraint profiles_preferred_language_check
    check (preferred_language in ('ar', 'fr', 'en'))
);

create unique index profiles_email_uidx
  on public.profiles (email)
  where email is not null;

create index profiles_platform_role_idx
  on public.profiles (platform_role)
  where platform_role is not null;


-- -----------------------------------------------------------------------------


-- 2. Institutions
-- -----------------------------------------------------------------------------

create table public.institutions (
  id uuid primary key default gen_random_uuid(),

  code text not null,
  name_ar text not null,
  name_fr text not null default '',
  name_en text not null default '',

  logo_path text,
  is_active boolean not null default true,

  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint institutions_code_not_blank
    check (btrim(code) <> ''),

  constraint institutions_name_ar_not_blank
    check (btrim(name_ar) <> '')
);

create unique index institutions_code_uidx
  on public.institutions (lower(btrim(code)));

create index institutions_active_idx
  on public.institutions (is_active);


-- -----------------------------------------------------------------------------
-- 3. Institution memberships
-- -----------------------------------------------------------------------------

create table public.institution_memberships (
  id uuid primary key default gen_random_uuid(),

  user_id uuid not null
    references public.profiles(id) on delete cascade,

  institution_id uuid not null
    references public.institutions(id) on delete restrict,

  -- The user's role belongs to this institution only.
  role public.app_role not null,

  status public.membership_status not null default 'pending',

  email_verified_at timestamptz,

  approved_by uuid
    references public.profiles(id) on delete set null,

  approved_at timestamptz,

  rejected_by uuid
    references public.profiles(id) on delete set null,

  rejected_at timestamptz,

  rejection_reason text,

  -- Legacy role normalization belongs to the membership,
  -- not to the global profile.
  legacy_role text,
  role_normalized_from text,
  role_normalized_at timestamptz,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint institution_memberships_unique_user
    unique (user_id, institution_id),

  constraint institution_memberships_no_supervisor_role
    check (role <> 'supervisor'),

  constraint institution_memberships_legacy_role_check
    check (
      legacy_role is null
      or legacy_role = 'manager'
    ),

  constraint institution_memberships_normalization_check
    check (
      (role_normalized_from is null and role_normalized_at is null)
      or
      (role_normalized_from is not null and role_normalized_at is not null)
    ),

  constraint institution_memberships_decision_fields_check
    check (
      (
        status = 'pending'
        and approved_by is null
        and approved_at is null
        and rejected_by is null
        and rejected_at is null
        and rejection_reason is null
      )
      or
      (
        status = 'active'
        and approved_by is not null
        and approved_at is not null
        and rejected_by is null
        and rejected_at is null
        and rejection_reason is null
      )
      or
      (
        status = 'rejected'
        and approved_by is null
        and approved_at is null
        and rejected_by is not null
        and rejected_at is not null
        and rejection_reason is not null
        and btrim(rejection_reason) <> ''
      )
    )
);

create index institution_memberships_user_idx
  on public.institution_memberships (user_id);

create index institution_memberships_institution_idx
  on public.institution_memberships (institution_id);

create index institution_memberships_active_idx
  on public.institution_memberships (institution_id, user_id)
  where status = 'active';

create index institution_memberships_role_idx
  on public.institution_memberships (institution_id, role, status);


-- -----------------------------------------------------------------------------
-- 4. Explicit supervisor-to-institution access
-- -----------------------------------------------------------------------------

create table public.supervisor_institution_access (
  id uuid primary key default gen_random_uuid(),

  user_id uuid not null
    references public.profiles(id) on delete cascade,

  institution_id uuid not null
    references public.institutions(id) on delete cascade,

  granted_by uuid
    references public.profiles(id) on delete restrict,

  granted_at timestamptz not null default now(),

  constraint supervisor_institution_access_unique
    unique (user_id, institution_id),

  constraint supervisor_access_not_self_granted
    check (granted_by is null or granted_by <> user_id)
);

create index supervisor_institution_access_user_idx
  on public.supervisor_institution_access (user_id);

create index supervisor_institution_access_institution_idx
  on public.supervisor_institution_access (institution_id);


-- -----------------------------------------------------------------------------
-- 5. Institution invitations
-- -----------------------------------------------------------------------------

create table public.invitations (
  id uuid primary key default gen_random_uuid(),

  token_hash text not null,

  email text not null,
  name text not null,

  role public.app_role not null,

  institution_id uuid not null
    references public.institutions(id) on delete restrict,

  invited_by uuid
    references public.profiles(id) on delete set null,

  invited_by_name text not null default '',

  status public.invitation_status not null default 'sent',

  expires_at timestamptz not null,

  last_sent_at timestamptz not null default now(),
  resend_count integer not null default 0,

  accepted_at timestamptz,
  cancelled_at timestamptz,
  revoked_at timestamptz,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint invitations_token_hash_format
    check (token_hash ~ '^[0-9a-f]{64}$'),

  constraint invitations_email_normalized
    check (email = lower(btrim(email))),

  constraint invitations_email_not_blank
    check (btrim(email) <> ''),

  constraint invitations_name_not_blank
    check (btrim(name) <> ''),

  constraint invitations_role_check
    check (role <> 'supervisor'),

  constraint invitations_resend_count_check
    check (resend_count >= 0),

  constraint invitations_terminal_fields_check
    check (
      (accepted_at is null or status = 'accepted')
      and
      (cancelled_at is null or status = 'cancelled')
      and
      (revoked_at is null or status = 'revoked')
    )
);

-- A recipient may have only one outstanding invitation
-- for the same institution.
create unique index invitations_one_live_per_institution_uidx
  on public.invitations (institution_id, email)
  where status = 'sent';

create index invitations_institution_status_idx
  on public.invitations (institution_id, status, created_at desc);

create index invitations_email_idx
  on public.invitations (email);

create index invitations_expiry_idx
  on public.invitations (expires_at)
  where status = 'sent';


-- -----------------------------------------------------------------------------
-- 6. Invitation event history
-- -----------------------------------------------------------------------------

create table public.invitation_events (
  id uuid primary key default gen_random_uuid(),

  invitation_id uuid not null
    references public.invitations(id) on delete restrict,

  event_type text not null,

  actor_id uuid
    references public.profiles(id) on delete set null,

  detail jsonb not null default '{}'::jsonb,

  created_at timestamptz not null default now(),

  constraint invitation_events_type_check
    check (
      event_type in (
        'created',
        'resent',
        'accepted',
        'expired',
        'cancelled',
        'revoked',
        'approval_granted',
        'approval_rejected'
      )
    ),

  constraint invitation_events_detail_object
    check (jsonb_typeof(detail) = 'object')
);

create index invitation_events_invitation_idx
  on public.invitation_events (invitation_id, created_at desc);

create index invitation_events_actor_idx
  on public.invitation_events (actor_id, created_at desc);


-- -----------------------------------------------------------------------------
-- 7. Authoritative role permission catalog
-- -----------------------------------------------------------------------------

create table app_private.role_permissions (
  role public.app_role primary key,

  permissions text[] not null default array[]::text[],

  updated_at timestamptz not null default now(),

  constraint role_permissions_no_null_entries
    check (array_position(permissions, null) is null),

  constraint role_permissions_unique_entries
    check (
      cardinality(permissions) =
      cardinality(array(select distinct unnest(permissions)))
    )
);

-- Permission catalog is internal authorization data.
-- No direct client access is granted.
alter table app_private.role_permissions enable row level security;
alter table app_private.role_permissions force row level security;

revoke all on table app_private.role_permissions
  from public, anon, authenticated, service_role;


-- -----------------------------------------------------------------------------
-- 8. Table comments documenting security boundaries
-- -----------------------------------------------------------------------------

comment on table public.profiles is
  'Global identity only. Institution roles are stored exclusively in institution_memberships.role.';

comment on column public.profiles.platform_role is
  'Platform-level role only. Currently permits supervisor or NULL. Never stores director, admin or coach.';

comment on table public.institution_memberships is
  'Institution-specific roles and approval state. A user may hold different roles in different institutions.';

comment on column public.institution_memberships.role is
  'Role valid only inside the institution identified by institution_id.';

comment on table public.supervisor_institution_access is
  'Explicit grants controlling which institutions a platform supervisor may access. No implicit global access.';

comment on table public.invitations is
  'Institution-scoped invitations. Only SHA-256 token hashes are stored; raw tokens are returned once by the invitation RPC.';

comment on table public.invitation_events is
  'Append-only invitation lifecycle history.';

comment on table app_private.role_permissions is
  'Authoritative permission catalog. Role lookup must be scoped to the target institution except for platform supervisor permissions.';


-- -----------------------------------------------------------------------------
-- 9. Supporting indexes for identity and membership lookups
-- -----------------------------------------------------------------------------

create index institution_memberships_pending_idx
  on public.institution_memberships (institution_id, created_at)
  where status = 'pending';

create index supervisor_access_grantor_idx
  on public.supervisor_institution_access (granted_by);


-- =============================================================================
-- END MIGRATION 0002
-- =============================================================================
-- END MIGRATION 0002_platform_identity.sql

-- BEGIN MIGRATION 0003_institution_configuration.sql
-- Source: supabase/migrations/0003_institution_configuration.sql
-- =============================================================================
-- Migration 0003 — Institution configuration: sections, training years, test
-- definitions, BARÈME versions, students, notes and test cancellations.
-- Depends on: 0002_platform_identity.sql
-- =============================================================================

create table if not exists public.sections (
  id          uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  name_ar     text not null,
  name_fr     text not null default '',
  name_en     text not null default '',
  created_at  timestamptz not null default now(),
  created_by  uuid references public.profiles(id) on delete set null,
  updated_at  timestamptz not null default now(),
  constraint sections_name_ar_not_blank check (btrim(name_ar) <> '')
);
create unique index if not exists sections_active_name_uidx
  on public.sections (institution_id, lower(name_ar));
create index if not exists sections_institution_idx on public.sections (institution_id);

-- -----------------------------------------------------------------------------
-- Training years. Permanent deletion is an explicit archived operation: the
-- configuration row is removed only after its metadata is copied to
-- year_deletion_archive (0006) by an audited RPC (0010).
-- -----------------------------------------------------------------------------
create table if not exists public.training_years (
  id                  uuid primary key default gen_random_uuid(),
  institution_id      uuid not null references public.institutions(id) on delete restrict,
  label               text not null,
  start_date          date,
  end_date            date,
  status              public.year_status not null default 'planning',
  archived            boolean not null default false,
  deletion_pending    boolean not null default false,
  deletion_requested_by uuid references public.profiles(id) on delete set null,
  deletion_requested_at timestamptz,
  created_at          timestamptz not null default now(),
  created_by          uuid references public.profiles(id) on delete set null,
  updated_at          timestamptz not null default now(),
  constraint training_years_label_not_blank check (btrim(label) <> ''),
  constraint training_years_date_order check (end_date is null or start_date is null or end_date >= start_date),
  constraint training_years_archived_status check (not archived or status = 'archived'),
  constraint training_years_deletion_request_fields check (
    (deletion_pending and deletion_requested_by is not null and deletion_requested_at is not null)
    or (not deletion_pending and deletion_requested_at is null)
  )
);
create unique index if not exists training_years_label_uidx
  on public.training_years (institution_id, lower(label));
create unique index if not exists training_years_one_active_uidx
  on public.training_years (institution_id) where status = 'active' and not archived;
create index if not exists training_years_institution_idx
  on public.training_years (institution_id, status, start_date desc);

-- -----------------------------------------------------------------------------
-- Test definitions. Only the four tests present in the application exist.
-- -----------------------------------------------------------------------------
create table if not exists public.test_definitions (
  id                uuid primary key default gen_random_uuid(),
  institution_id    uuid not null references public.institutions(id) on delete restrict,
  key               text not null,
  name_ar           text not null default '',
  name_fr           text not null default '',
  name_en           text not null default '',
  unit              text,
  canonical_unit    text,
  seconds           boolean not null default false,
  enabled           boolean not null default true,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint test_definitions_key_allowed check (key in ('hold', 'forearm', 'abs', 'navette'))
);
create unique index if not exists test_definitions_institution_key_uidx
  on public.test_definitions (institution_id, key);
create index if not exists test_definitions_institution_idx
  on public.test_definitions (institution_id, enabled);

-- -----------------------------------------------------------------------------
-- BARÈME SUR20 versions. `levels` is an immutable snapshot once a version is
-- active or archived. Results store their own copy of the snapshot so scores
-- are reproducible and historical results never change silently.
-- -----------------------------------------------------------------------------
create table if not exists public.sur20_barmes (
  id                  uuid primary key default gen_random_uuid(),
  institution_id      uuid not null references public.institutions(id) on delete restrict,
  gender              public.gender not null,
  version             integer not null check (version > 0),
  label               text not null default '',
  levels              jsonb not null default '{}'::jsonb,
  warnings            jsonb not null default '[]'::jsonb,
  active              boolean not null default false,
  archived            boolean not null default false,
  created_at          timestamptz not null default now(),
  created_by          uuid references public.profiles(id) on delete set null,
  replaced_version_id uuid references public.sur20_barmes(id) on delete set null,
  constraint sur20_barmes_label_not_blank check (btrim(label) <> ''),
  constraint sur20_barmes_not_active_and_archived check (not (active and archived))
);
create unique index if not exists sur20_barmes_institution_gender_version_uidx
  on public.sur20_barmes (institution_id, gender, version);
create unique index if not exists sur20_barmes_one_active_per_gender
  on public.sur20_barmes (institution_id, gender) where active and not archived;
create index if not exists sur20_barmes_list_idx
  on public.sur20_barmes (institution_id, gender, archived, created_at desc);

-- Legacy BARÈME versions are retained read-only for historical result lineage.
-- No new legacy version may be created by the new API.
create table if not exists public.legacy_barmes (
  id                  uuid primary key default gen_random_uuid(),
  institution_id      uuid not null references public.institutions(id) on delete restrict,
  gender              public.gender not null,
  label               text not null,
  version             integer not null check (version > 0),
  rows                jsonb not null,
  warnings            jsonb not null default '[]'::jsonb,
  active              boolean not null default false,
  archived            boolean not null default false,
  created_at          timestamptz not null default now(),
  created_by          uuid references public.profiles(id) on delete set null,
  created_by_name     text not null default '',
  constraint legacy_barmes_label_not_blank check (btrim(label) <> '')
);
create unique index if not exists legacy_barmes_institution_gender_version_uidx
  on public.legacy_barmes (institution_id, gender, version);
create index if not exists legacy_barmes_list_idx
  on public.legacy_barmes (institution_id, gender, archived, created_at desc);

-- -----------------------------------------------------------------------------
-- Students
-- -----------------------------------------------------------------------------
create table if not exists public.students (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references public.institutions(id) on delete restrict,
  -- No FK on training_year_id: permanent year deletion removes only the live
  -- configuration row while historical rows keep the original UUID. Institution
  -- lineage is enforced by app_private.assert_institution_lineage() in 0008.
  training_year_id uuid,
  section_id      uuid references public.sections(id) on delete restrict,
  code            text not null,
  first_name_ar   text not null,
  last_name_ar    text not null,
  first_name_fr   text not null default '',
  last_name_fr    text not null default '',
  gender          public.gender not null,
  birth_date      date,
  status          text not null default 'active' check (status in ('active', 'archived')),
  created_at      timestamptz not null default now(),
  created_by      uuid references public.profiles(id) on delete set null,
  updated_at      timestamptz not null default now(),
  constraint students_code_not_blank check (btrim(code) <> ''),
  constraint students_names_not_blank check (
    btrim(first_name_ar) <> '' and btrim(last_name_ar) <> ''
  )
);
-- Future birth dates are rejected by the write RPC and by trigger
-- trg_students_validate_birth_date in 0008_triggers.sql (current_date is not
-- immutable and must not be used inside a CHECK expression).
create unique index if not exists students_active_code_uidx
  on public.students (institution_id, lower(code)) where status = 'active';
create index if not exists students_list_idx
  on public.students (institution_id, status, section_id, last_name_ar);
create index if not exists students_year_idx on public.students (training_year_id);

create table if not exists public.student_notes (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references public.institutions(id) on delete restrict,
  student_id      uuid not null references public.students(id) on delete restrict,
  author_id       uuid not null references public.profiles(id) on delete restrict,
  body            text not null,
  created_at      timestamptz not null default now(),
  constraint student_notes_body_not_blank check (btrim(body) <> '')
);
create index if not exists student_notes_student_idx
  on public.student_notes (student_id, created_at desc);
create index if not exists student_notes_institution_idx
  on public.student_notes (institution_id, created_at desc);

-- -----------------------------------------------------------------------------
-- Test cancellations. Preserve historical results but exclude cancelled tests
-- from current averages and denominators.
-- -----------------------------------------------------------------------------
create table if not exists public.test_cancellations (
  id               uuid primary key default gen_random_uuid(),
  institution_id   uuid not null references public.institutions(id) on delete restrict,
  training_year_id uuid not null, -- retained historical UUID; see 0008 lineage trigger
  test_key         text not null,
  reason           text not null default '',
  cancelled_by     uuid references public.profiles(id) on delete set null,
  cancelled_at     timestamptz not null default now(),
  constraint test_cancellations_key_allowed check (test_key in ('hold', 'forearm', 'abs', 'navette')),
  constraint test_cancellations_reason_not_blank check (btrim(reason) <> '')
);
create unique index if not exists test_cancellations_uidx
  on public.test_cancellations (institution_id, training_year_id, test_key);
create index if not exists test_cancellations_institution_idx
  on public.test_cancellations (institution_id, training_year_id);
-- END MIGRATION 0003_institution_configuration.sql

-- BEGIN MIGRATION 0004_results_health_attendance.sql
-- Source: supabase/migrations/0004_results_health_attendance.sql
-- =============================================================================
-- Migration 0004 — Result, status-history, attendance, session, Hooper and
-- measurement records. Depends on: 0003_institution_configuration.sql
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Results. Each row stores the exact BARÈME snapshot used at write time.
-- Recomputing a score from a newer BARÈME version is therefore impossible to
-- do silently: the historical snapshot and version remain attached to the row.
-- -----------------------------------------------------------------------------
create table if not exists public.results (
  id                uuid primary key default gen_random_uuid(),
  institution_id    uuid not null references public.institutions(id) on delete restrict,
  student_id        uuid not null references public.students(id) on delete restrict,
  training_year_id  uuid not null, -- retained historical UUID; see 0008 lineage trigger
  test_key          text not null,
  result_date       date not null,
  raw               numeric,
  score             numeric,
  mark              numeric,
  unit              text,
  comparison        text,
  warning           text,
  barme_system      text not null,
  barme_id          uuid,
  barme_version     integer,
  barme_gender      public.gender,
  barme_snapshot    jsonb not null default '{}'::jsonb,
  status            public.result_status not null default 'performed',
  excluded          boolean not null default false,
  navette           jsonb,
  source            text not null default 'manual',
  recorded_by       uuid references public.profiles(id) on delete set null,
  recorded_at       timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  status_updated_by uuid references public.profiles(id) on delete set null,
  status_updated_at timestamptz,
  constraint results_test_key_allowed check (test_key in ('hold', 'forearm', 'abs', 'navette')),
  constraint results_barme_system_allowed check (barme_system in ('sur20', 'legacy', 'status_only')),
  constraint results_raw_nonnegative check (raw is null or raw >= 0),
  constraint results_score_nonnegative check (score is null or score >= 0),
  constraint results_mark_nonnegative check (mark is null or mark >= 0),
  constraint results_source_allowed check (source in ('manual', 'bulk', 'status_entry')),
  constraint results_status_entry_has_no_raw check (
    source <> 'status_entry' or (raw is null and score is null and mark is null and navette is null)
  )
);
create unique index if not exists results_student_test_year_date_uidx
  on public.results (student_id, test_key, training_year_id, result_date);
create index if not exists results_institution_idx
  on public.results (institution_id, result_date desc);
create index if not exists results_year_idx on public.results (training_year_id);
create index if not exists results_student_idx on public.results (student_id, result_date desc);
create index if not exists results_barme_idx on public.results (barme_system, barme_id, barme_version);

create table if not exists public.result_status_history (
  id               uuid primary key default gen_random_uuid(),
  institution_id   uuid not null references public.institutions(id) on delete restrict,
  result_id        uuid not null references public.results(id) on delete cascade,
  student_id       uuid not null references public.students(id) on delete restrict,
  test_key         text not null,
  previous_status  public.result_status,
  new_status       public.result_status not null,
  reason           text,
  actor_id         uuid,
  actor_name       text,
  actor_context_missing boolean not null default false,
  occurred_at      timestamptz not null default now()
);
create index if not exists result_status_history_result_idx
  on public.result_status_history (result_id, occurred_at desc);
create index if not exists result_status_history_institution_idx
  on public.result_status_history (institution_id, occurred_at desc);

-- -----------------------------------------------------------------------------
-- Attendance, sessions, rehabilitation markers
-- -----------------------------------------------------------------------------
create table if not exists public.attendance (
  id               uuid primary key default gen_random_uuid(),
  institution_id   uuid not null references public.institutions(id) on delete restrict,
  student_id       uuid not null references public.students(id) on delete restrict,
  training_year_id uuid not null, -- retained historical UUID; see 0008 lineage trigger
  section_id       uuid references public.sections(id) on delete restrict,
  attendance_date  date not null,
  status           public.attendance_status not null,
  absence_reason   public.absence_reason,
  minutes_late     integer not null default 0 check (minutes_late >= 0),
  recorded_by      uuid references public.profiles(id) on delete set null,
  coach_name       text not null default '',
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint attendance_late_has_minutes check (
    status <> 'late' or minutes_late > 0
  ),
  constraint attendance_reason_only_when_absent check (
    status = 'absent' or absence_reason is null
  ),
  constraint attendance_nonlate_has_zero_minutes check (
    status = 'late' or minutes_late = 0
  )
);
create unique index if not exists attendance_student_year_date_uidx
  on public.attendance (student_id, training_year_id, attendance_date);
create index if not exists attendance_institution_date_idx
  on public.attendance (institution_id, attendance_date desc);
create index if not exists attendance_section_date_idx
  on public.attendance (section_id, attendance_date);

create table if not exists public.sessions (
  id               uuid primary key default gen_random_uuid(),
  institution_id   uuid not null references public.institutions(id) on delete restrict,
  training_year_id uuid not null, -- retained historical UUID; see 0008 lineage trigger
  section_id       uuid references public.sections(id) on delete restrict,
  coach_id         uuid references public.profiles(id) on delete set null,
  coach_name       text not null default '',
  session_date     date not null,
  start_time       time not null,
  end_time         time not null,
  duration_min     integer not null check (duration_min > 0),
  created_at       timestamptz not null default now(),
  constraint sessions_end_after_start check (end_time > start_time)
);
create index if not exists sessions_institution_date_idx
  on public.sessions (institution_id, session_date desc);
create index if not exists sessions_year_section_idx
  on public.sessions (training_year_id, section_id, session_date);

create table if not exists public.rehab_handled (
  id             uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id     uuid not null references public.students(id) on delete restrict,
  triggered_at   date not null,
  marked_by      uuid references public.profiles(id) on delete set null,
  marked_at      timestamptz not null default now()
);
create unique index if not exists rehab_handled_student_trigger_uidx
  on public.rehab_handled (student_id, triggered_at);

-- -----------------------------------------------------------------------------
-- Hooper daily questionnaire. Four indicators 1..7, total 4..28, classification
-- derived from the total. These constraints are authoritative at DB level.
-- -----------------------------------------------------------------------------
create table if not exists public.hooper (
  id               uuid primary key default gen_random_uuid(),
  institution_id   uuid not null references public.institutions(id) on delete restrict,
  student_id       uuid not null references public.students(id) on delete restrict,
  training_year_id uuid, -- retained historical UUID; see 0008 lineage trigger
  hooper_date      date not null,
  sleep            integer not null check (sleep between 1 and 7),
  fatigue          integer not null check (fatigue between 1 and 7),
  pain             integer not null check (pain between 1 and 7),
  stress           integer not null check (stress between 1 and 7),
  total            integer not null check (total between 4 and 28),
  classification   public.hooper_classification not null,
  recorded_by      uuid references public.profiles(id) on delete set null,
  recorded_at      timestamptz not null default now(),
  constraint hooper_total_is_sum check (total = sleep + fatigue + pain + stress),
  constraint hooper_classification_matches check (
    classification = (
      case
        when total between 4 and 7 then 'excellent'
        when total between 8 and 15 then 'good'
        when total between 16 and 19 then 'moderate'
        when total between 20 and 23 then 'poor'
        when total between 24 and 28 then 'very_poor'
      end
    )::public.hooper_classification
  )
);
create unique index if not exists hooper_student_year_date_uidx
  on public.hooper (student_id, training_year_id, hooper_date);
create index if not exists hooper_institution_date_idx
  on public.hooper (institution_id, hooper_date desc);
create index if not exists hooper_student_idx
  on public.hooper (student_id, hooper_date desc);

-- -----------------------------------------------------------------------------
-- Body measurements / adult-only BMI. Minors keep the numeric BMI but receive
-- no adult classification; the classification is computed from age at write
-- time by app.write_measurement() and validated by trigger.
-- -----------------------------------------------------------------------------
create table if not exists public.measurements (
  id               uuid primary key default gen_random_uuid(),
  institution_id   uuid not null references public.institutions(id) on delete restrict,
  student_id       uuid not null references public.students(id) on delete restrict,
  training_year_id uuid, -- retained historical UUID; see 0008 lineage trigger
  measurement_date date not null,
  weight_kg        numeric not null check (weight_kg > 0 and weight_kg <= 500),
  height_cm        numeric not null check (height_cm > 0 and height_cm <= 300),
  bmi              numeric not null check (bmi > 0 and bmi <= 200),
  bmi_category     text,
  age_years        integer,
  recorded_by      uuid references public.profiles(id) on delete set null,
  recorded_at      timestamptz not null default now(),
  constraint measurements_category_allowed check (
    bmi_category is null or bmi_category in ('underweight', 'normal', 'overweight', 'obesity_1', 'obesity_2', 'obesity_3')
  ),
  constraint measurements_minor_has_no_category check (
    bmi_category is null or age_years is null or age_years >= 18
  ),
  constraint measurements_bmi_formula check (
    abs(bmi - round(weight_kg / power(height_cm / 100.0, 2), 2)) <= 0.01
  )
);
create unique index if not exists measurements_student_year_date_uidx
  on public.measurements (student_id, training_year_id, measurement_date);
create index if not exists measurements_institution_date_idx
  on public.measurements (institution_id, measurement_date desc);
-- END MIGRATION 0004_results_health_attendance.sql

-- BEGIN MIGRATION 0005_communication_files_notebook.sql
-- Source: supabase/migrations/0005_communication_files_notebook.sql
-- =============================================================================
-- Migration 0005 — Conversations, program files, institution logo references,
-- and the private coach notebook. Depends on: 0004_results_health_attendance.sql
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Conversations. Participants are a separate table so RLS can enforce
-- participant-only reads without trusting a JSON array supplied by the client.
-- -----------------------------------------------------------------------------
create table if not exists public.conversations (
  id             uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  title          text not null,
  created_by     uuid references public.profiles(id) on delete set null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint conversations_title_not_blank check (btrim(title) <> '')
);
create index if not exists conversations_institution_idx
  on public.conversations (institution_id, updated_at desc);

create table if not exists public.conversation_participants (
  id              uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  institution_id  uuid not null references public.institutions(id) on delete restrict,
  user_id         uuid not null references public.profiles(id) on delete cascade,
  joined_at       timestamptz not null default now()
);
create unique index if not exists conversation_participants_uidx
  on public.conversation_participants (conversation_id, user_id);
create index if not exists conversation_participants_user_idx
  on public.conversation_participants (user_id, conversation_id);

create table if not exists public.messages (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references public.institutions(id) on delete restrict,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id       uuid not null references public.profiles(id) on delete restrict,
  sender_name     text not null default '',
  body            text not null,
  created_at      timestamptz not null default now(),
  constraint messages_body_not_blank check (btrim(body) <> '')
);
create index if not exists messages_conversation_idx
  on public.messages (conversation_id, created_at desc);
create index if not exists messages_institution_idx
  on public.messages (institution_id, created_at desc);

create table if not exists public.message_reads (
  id         uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  read_at    timestamptz not null default now()
);
create unique index if not exists message_reads_uidx on public.message_reads (message_id, user_id);

-- -----------------------------------------------------------------------------
-- Training programs. File bytes live in private Supabase Storage; only a
-- storage path is stored here (the legacy dataUrl design is not reused).
-- -----------------------------------------------------------------------------
create table if not exists public.programs (
  id                uuid primary key default gen_random_uuid(),
  institution_id    uuid not null references public.institutions(id) on delete restrict,
  title             text not null,
  description       text not null default '',
  file_name         text not null,
  mime_type         text not null,
  size_bytes        bigint not null check (size_bytes > 0 and size_bytes <= 8388608),
  storage_path      text not null,
  version           integer not null default 1 check (version > 0),
  archived          boolean not null default false,
  supersedes_id     uuid references public.programs(id) on delete set null,
  uploaded_by       uuid references public.profiles(id) on delete set null,
  uploaded_by_name  text not null default '',
  uploaded_at       timestamptz not null default now(),
  archived_at       timestamptz,
  updated_at        timestamptz not null default now(),
  constraint programs_title_not_blank check (btrim(title) <> ''),
  constraint programs_file_name_not_blank check (btrim(file_name) <> ''),
  constraint programs_mime_allowed check (
    mime_type in ('application/pdf', 'application/msword',
                  'application/vnd.openxmlformats-officedocument.wordprocessingml.document')
  ),
  constraint programs_archive_fields check (
    (archived and archived_at is not null) or (not archived and archived_at is null)
  )
);
create index if not exists programs_institution_idx
  on public.programs (institution_id, archived, uploaded_at desc);
create index if not exists programs_lineage_idx on public.programs (supersedes_id);

-- -----------------------------------------------------------------------------
-- Private coach notebook. Owner-only RLS is defined in 0009; no other role,
-- RPC, report, audit entry or export may read these rows.
-- -----------------------------------------------------------------------------
create table if not exists public.coach_notebook (
  id             uuid primary key default gen_random_uuid(),
  owner_id       uuid not null references public.profiles(id) on delete cascade,
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id     uuid references public.students(id) on delete restrict,
  title          text not null default '',
  body           text not null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint coach_notebook_body_not_blank check (btrim(body) <> '')
);
create index if not exists coach_notebook_owner_idx
  on public.coach_notebook (owner_id, updated_at desc);
-- END MIGRATION 0005_communication_files_notebook.sql

-- BEGIN MIGRATION 0006_audit_and_retention.sql
-- Source: supabase/migrations/0006_audit_and_retention.sql
-- =============================================================================
-- Migration 0006 — Append-only audit log and explicit retention archives.
-- Depends on: 0005_communication_files_notebook.sql
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Audit log. No client role receives INSERT/UPDATE/DELETE privileges. Rows are
-- written only by the SECURITY DEFINER trigger function in 0008.
-- -----------------------------------------------------------------------------
create table if not exists public.audit_log (
  id             uuid primary key default gen_random_uuid(),
  institution_id uuid,
  actor_id       uuid,
  actor_name     text,
  actor_context_missing boolean not null default false,
  action         text not null,
  entity_type    text not null,
  entity_id      uuid,
  old_value      jsonb,
  new_value      jsonb,
  occurred_at    timestamptz not null default now(),
  request_id     text,
  constraint audit_log_action_not_blank check (btrim(action) <> ''),
  constraint audit_log_entity_not_blank check (btrim(entity_type) <> '')
);
create index if not exists audit_log_institution_idx
  on public.audit_log (institution_id, occurred_at desc);
create index if not exists audit_log_actor_idx
  on public.audit_log (actor_id, occurred_at desc);
create index if not exists audit_log_entity_idx
  on public.audit_log (entity_type, entity_id, occurred_at desc);

comment on table public.audit_log is
  'Append-only. Client roles have SELECT only through RLS; writes are performed exclusively by SECURITY DEFINER triggers.';

-- -----------------------------------------------------------------------------
-- Retention archives. These store metadata and lineage, not live bytes.
-- -----------------------------------------------------------------------------
create table if not exists public.year_deletion_archive (
  id                  uuid primary key default gen_random_uuid(),
  institution_id      uuid not null references public.institutions(id) on delete restrict,
  original_year_id    uuid not null,
  label               text not null,
  start_date          date,
  end_date            date,
  status              text,
  linked_counts       jsonb not null default '{}'::jsonb,
  deletion_requested_by uuid,
  deletion_requested_at timestamptz,
  deleted_by          uuid references public.profiles(id) on delete set null,
  deleted_at          timestamptz not null default now(),
  reason              text not null default '',
  original_row        jsonb not null,
  audit_preserved     boolean not null default true,
  constraint year_deletion_archive_label_not_blank check (btrim(label) <> '')
);
create unique index if not exists year_deletion_archive_year_uidx
  on public.year_deletion_archive (original_year_id);
create index if not exists year_deletion_archive_institution_idx
  on public.year_deletion_archive (institution_id, deleted_at desc);

create table if not exists public.program_deletion_archive (
  id                  uuid primary key default gen_random_uuid(),
  institution_id      uuid not null references public.institutions(id) on delete restrict,
  original_program_id uuid not null,
  title               text not null,
  file_name           text not null,
  mime_type           text not null,
  size_bytes          bigint not null,
  storage_path        text,
  version             integer not null,
  lineage             jsonb not null default '{}'::jsonb,
  supersedes_id       uuid,
  archived_at         timestamptz,
  deleted_by          uuid references public.profiles(id) on delete set null,
  deleted_at          timestamptz not null default now(),
  reason              text not null default '',
  original_row        jsonb not null,
  file_bytes_retained boolean not null default true,
  audit_preserved     boolean not null default true,
  constraint program_deletion_archive_title_not_blank check (btrim(title) <> '')
);
create unique index if not exists program_deletion_archive_program_uidx
  on public.program_deletion_archive (original_program_id);
create index if not exists program_deletion_archive_institution_idx
  on public.program_deletion_archive (institution_id, deleted_at desc);

create table if not exists public.barme_cleanup_log (
  id               uuid primary key default gen_random_uuid(),
  institution_id   uuid not null references public.institutions(id) on delete restrict,
  barme_id         uuid not null,
  barme_system     text not null check (barme_system in ('sur20', 'legacy')),
  target_date      date,
  field_name       text not null,
  removed_value    jsonb,
  reason           text not null,
  removed_by       uuid references public.profiles(id) on delete set null,
  removed_at       timestamptz not null default now(),
  historical_results_unchanged boolean not null default true,
  constraint barme_cleanup_log_reason_not_blank check (btrim(reason) <> '')
);
create index if not exists barme_cleanup_log_institution_idx
  on public.barme_cleanup_log (institution_id, removed_at desc);
create index if not exists barme_cleanup_log_barme_idx
  on public.barme_cleanup_log (barme_id, removed_at desc);
-- END MIGRATION 0006_audit_and_retention.sql

-- BEGIN MIGRATION 0007_authorization_functions.sql
-- Source: supabase/migrations/0007_authorization_functions.sql
-- =============================================================================
-- Migration 0007 — Authoritative authorization helpers.
-- Depends on: 0006_audit_and_retention.sql
--
-- All helpers are SECURITY DEFINER with an empty search_path. They are owned by
-- the migrating (postgres) role, so they can read profile/membership tables
-- without recursively applying their RLS policies. This is the single source
-- of truth for role, permission and institution-scope decisions.
-- =============================================================================

create or replace function app_private.normalize_role_text(p_role text)
returns public.app_role
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_role is null then
    return null;
  end if;
  if lower(btrim(p_role)) = 'manager' then
    return 'director'::public.app_role;
  end if;
  return lower(btrim(p_role))::public.app_role;
exception
  when invalid_text_representation then return null;
end;
$$;

comment on function app_private.normalize_role_text(text) is
  'Legacy manager normalizes to director. No fifth role can be created.';

create or replace function app_private.current_role()
returns public.app_role
language sql
stable
security definer
set search_path = ''
as $$
  select p.platform_role
  from public.profiles p
  where p.id = auth.uid()
$$;

create or replace function app_private.is_active_user()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p where p.id = auth.uid()
  )
  and (
    app_private.current_role() = 'supervisor'
    or exists (
      select 1 from public.institution_memberships m
      where m.user_id = auth.uid() and m.status = 'active'
    )
  )
$$;

comment on function app_private.is_active_user() is
  'Pending and rejected memberships fail closed. Supervisors are platform users without requiring an institution membership.';

create or replace function app_private.has_permission(p_permission text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select p_permission = any(rp.permissions)
      from app_private.role_permissions rp
      where rp.role = app_private.current_role()
    ),
    false
  )
  and app_private.is_active_user()
$$;

create or replace function app_private.accessible_institution_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  -- Institution roles are pinned to their own active membership.
  select m.institution_id
  from public.institution_memberships m
  where m.user_id = auth.uid()
    and m.status = 'active'
    and app_private.current_role() is distinct from 'supervisor'::public.app_role
  union
  -- Supervisors receive only explicitly granted institutions.
  select s.institution_id
  from public.supervisor_institution_access s
  where s.user_id = auth.uid()
$$;

comment on function app_private.accessible_institution_ids() is
  'Supervisor has no automatic institution access; explicit grant is mandatory.';

create or replace function app_private.can_access_institution(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_institution_id is not null
    and app_private.is_active_user()
    and exists (
      select 1
      from app_private.accessible_institution_ids() x
      where x = p_institution_id
    )
$$;

create or replace function app_private.role_for_institution(p_institution_id uuid)
returns public.app_role
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when app_private.current_role() = 'supervisor'::public.app_role then
      case when exists (
        select 1 from public.supervisor_institution_access s
        where s.user_id = auth.uid() and s.institution_id = p_institution_id
      ) then 'supervisor'::public.app_role else null::public.app_role end
    else (
      select m.role
      from public.institution_memberships m
      where m.user_id = auth.uid()
        and m.institution_id = p_institution_id
        and m.status = 'active'
      limit 1
    )
  end
$$;

create or replace function app_private.has_permission(
  p_permission text,
  p_institution_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app_private.is_active_user()
    and app_private.can_access_institution(p_institution_id)
    and coalesce((
      select p_permission = any(rp.permissions)
      from app_private.role_permissions rp
      where rp.role = app_private.role_for_institution(p_institution_id)
    ), false)
$$;

comment on function app_private.role_for_institution(uuid) is
  'Returns the authenticated user role only within the requested active institution; platform role remains separate.';
comment on function app_private.has_permission(text, uuid) is
  'Institution-scoped permission check. Never infers an institution role from profiles.platform_role.';

create or replace function app_private.can_invite_role(
  p_target_role public.app_role,
  p_institution_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    app_private.is_active_user()
    and p_target_role <> 'supervisor'
    and p_institution_id is not null
    and app_private.can_access_institution(p_institution_id)
    and case
      when app_private.current_role() = 'supervisor'::public.app_role
        then p_target_role in ('director', 'admin', 'coach')
      when app_private.role_for_institution(p_institution_id) = 'director'::public.app_role
        then p_target_role in ('admin', 'coach')
      when app_private.role_for_institution(p_institution_id) = 'admin'::public.app_role
        then p_target_role = 'coach'
      else false
    end
$$;

create or replace function app_private.audit_actor_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    auth.uid(),
    nullif(current_setting('app.actor_id', true), '')::uuid
  )
$$;

create or replace function app_private.audit_actor_name()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select p.full_name
  from public.profiles p
  where p.id = app_private.audit_actor_id()
$$;

create or replace function app_private.audit_context_missing()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app_private.audit_actor_id() is null
$$;

comment on function app_private.audit_context_missing() is
  'Missing authentication context is recorded explicitly instead of forging a system identity.';
-- END MIGRATION 0007_authorization_functions.sql

-- BEGIN MIGRATION 0008_triggers.sql
-- Source: supabase/migrations/0008_triggers.sql
-- =============================================================================
-- Migration 0008 — Triggers: timestamps, validation, lineage, append-only guards
-- and audit capture. Depends on: 0007_authorization_functions.sql
-- =============================================================================

create or replace function app_private.set_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  NEW.updated_at := now();
  return NEW;
end;
$$;

-- -----------------------------------------------------------------------------
-- Timestamp maintenance
-- -----------------------------------------------------------------------------
drop trigger if exists trg_set_updated_at on public.institutions;
create trigger trg_set_updated_at before update on public.institutions
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.profiles;
create trigger trg_set_updated_at before update on public.profiles
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.institution_memberships;
create trigger trg_set_updated_at before update on public.institution_memberships
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.sections;
create trigger trg_set_updated_at before update on public.sections
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.training_years;
create trigger trg_set_updated_at before update on public.training_years
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.test_definitions;
create trigger trg_set_updated_at before update on public.test_definitions
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.students;
create trigger trg_set_updated_at before update on public.students
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.results;
create trigger trg_set_updated_at before update on public.results
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.attendance;
create trigger trg_set_updated_at before update on public.attendance
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.conversations;
create trigger trg_set_updated_at before update on public.conversations
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.programs;
create trigger trg_set_updated_at before update on public.programs
  for each row execute function app_private.set_updated_at();
drop trigger if exists trg_set_updated_at on public.coach_notebook;
create trigger trg_set_updated_at before update on public.coach_notebook
  for each row execute function app_private.set_updated_at();

-- -----------------------------------------------------------------------------
-- Cross-institution lineage guard. Prevents a row from referencing a student,
-- section, year or conversation belonging to another institution.
-- -----------------------------------------------------------------------------
create or replace function app_private.assert_institution_lineage()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_row jsonb := to_jsonb(NEW);
  v_owner uuid;
  v_key text;
begin
  if v_row ? 'student_id' and v_row->>'student_id' is not null then
    select s.institution_id into v_owner from public.students s
      where s.id = (v_row->>'student_id')::uuid;
    if v_owner is null or v_owner <> NEW.institution_id then
      raise exception 'student does not belong to the target institution' using errcode = '23514';
    end if;
  end if;

  if v_row ? 'section_id' and v_row->>'section_id' is not null then
    select s.institution_id into v_owner from public.sections s
      where s.id = (v_row->>'section_id')::uuid;
    if v_owner is null or v_owner <> NEW.institution_id then
      raise exception 'section does not belong to the target institution' using errcode = '23514';
    end if;
  end if;

  if v_row ? 'training_year_id' and v_row->>'training_year_id' is not null then
    -- New records may reference only a live, non-archived, non-deletion-pending
    -- year. Updates to historical records may reference a year that has since
    -- been permanently deleted, whose UUID survives in year_deletion_archive.
    select y.institution_id into v_owner from public.training_years y
      where y.id = (v_row->>'training_year_id')::uuid
        and (TG_OP <> 'INSERT' or (not y.archived and not y.deletion_pending));
    if v_owner is null and TG_OP <> 'INSERT' then
      select a.institution_id into v_owner from public.year_deletion_archive a
        where a.original_year_id = (v_row->>'training_year_id')::uuid;
    end if;
    if v_owner is null or v_owner <> NEW.institution_id then
      raise exception 'training year does not belong to the target institution' using errcode = '23514';
    end if;
  end if;

  if v_row ? 'conversation_id' and v_row->>'conversation_id' is not null then
    select c.institution_id into v_owner from public.conversations c
      where c.id = (v_row->>'conversation_id')::uuid;
    if v_owner is null or v_owner <> NEW.institution_id then
      raise exception 'conversation does not belong to the target institution' using errcode = '23514';
    end if;
  end if;

  if v_row ? 'barme_id' and v_row->>'barme_id' is not null and v_row->>'barme_system' = 'sur20' then
    select b.institution_id into v_owner from public.sur20_barmes b
      where b.id = (v_row->>'barme_id')::uuid;
    if v_owner is null or v_owner <> NEW.institution_id then
      raise exception 'BAREME version does not belong to the target institution' using errcode = '23514';
    end if;
  end if;

  return NEW;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array[
    'students', 'student_notes', 'results', 'attendance', 'sessions',
    'hooper', 'measurements', 'rehab_handled', 'test_cancellations',
    'conversation_participants', 'messages', 'coach_notebook'
  ]
  loop
    execute format('drop trigger if exists trg_assert_institution_lineage on public.%I', t);
    execute format(
      'create trigger trg_assert_institution_lineage before insert or update on public.%I '
      || 'for each row execute function app_private.assert_institution_lineage()', t
    );
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- Specific validation triggers
-- -----------------------------------------------------------------------------
create or replace function app_private.validate_student_birth_date()
returns trigger language plpgsql set search_path = '' as $$
begin
  if NEW.birth_date is not null and NEW.birth_date > current_date then
    raise exception 'birth date cannot be in the future' using errcode = '23514';
  end if;
  return NEW;
end;
$$;
drop trigger if exists trg_students_validate_birth_date on public.students;
create trigger trg_students_validate_birth_date before insert or update on public.students
  for each row execute function app_private.validate_student_birth_date();

create or replace function app_private.validate_supervisor_access_role()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_role public.app_role;
begin
  select p.platform_role into v_role from public.profiles p where p.id = NEW.user_id;
  if v_role is distinct from 'supervisor'::public.app_role then
    raise exception 'explicit institution access is only valid for supervisors' using errcode = '23514';
  end if;
  return NEW;
end;
$$;
drop trigger if exists trg_supervisor_access_role on public.supervisor_institution_access;
create trigger trg_supervisor_access_role before insert or update on public.supervisor_institution_access
  for each row execute function app_private.validate_supervisor_access_role();

create or replace function app_private.validate_membership_transition()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_approver_role public.app_role;
begin
  if NEW.status = 'active' then
    if NEW.email_verified_at is null then
      raise exception 'membership cannot be activated without verified email identity' using errcode = '23514';
    end if;
    select p.platform_role into v_approver_role from public.profiles p where p.id = NEW.approved_by;
    if v_approver_role is distinct from 'supervisor'::public.app_role then
      raise exception 'only a supervisor may approve a membership' using errcode = '42501';
    end if;
  end if;
  if NEW.status = 'rejected' then
    select p.platform_role into v_approver_role from public.profiles p where p.id = NEW.rejected_by;
    if v_approver_role is distinct from 'supervisor'::public.app_role then
      raise exception 'only a supervisor may reject a membership' using errcode = '42501';
    end if;
  end if;
  return NEW;
end;
$$;
drop trigger if exists trg_membership_transition on public.institution_memberships;
create trigger trg_membership_transition before insert or update on public.institution_memberships
  for each row execute function app_private.validate_membership_transition();

create or replace function app_private.protect_active_barme()
returns trigger language plpgsql set search_path = '' as $$
begin
  if (OLD.active or OLD.archived) and OLD.levels is distinct from NEW.levels then
    raise exception 'active or archived BAREME levels are immutable; create a new version' using errcode = '23514';
  end if;
  return NEW;
end;
$$;
drop trigger if exists trg_protect_active_barme on public.sur20_barmes;
create trigger trg_protect_active_barme before update on public.sur20_barmes
  for each row execute function app_private.protect_active_barme();

create or replace function app_private.require_retention_archive()
returns trigger language plpgsql set search_path = '' as $$
begin
  if TG_TABLE_NAME = 'training_years'
     and (not OLD.archived or not OLD.deletion_pending) then
    raise exception 'training year must be archived and requested for deletion before removal' using errcode = '23514';
  end if;
  if TG_TABLE_NAME = 'programs' and not OLD.archived then
    raise exception 'program must be archived before permanent removal' using errcode = '23514';
  end if;
  return OLD;
end;
$$;
drop trigger if exists trg_require_retention_archive on public.training_years;
create trigger trg_require_retention_archive before delete on public.training_years
  for each row execute function app_private.require_retention_archive();
drop trigger if exists trg_require_retention_archive on public.programs;
create trigger trg_require_retention_archive before delete on public.programs
  for each row execute function app_private.require_retention_archive();

-- -----------------------------------------------------------------------------
-- Append-only guards. No client role can update or delete these records.
-- -----------------------------------------------------------------------------
create or replace function app_private.prevent_mutation()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception '% is append-only', TG_TABLE_NAME using errcode = '42501';
end;
$$;

do $$
declare t text;
begin
  foreach t in array array[
    'audit_log', 'result_status_history', 'invitation_events',
    'barme_cleanup_log', 'year_deletion_archive', 'program_deletion_archive'
  ]
  loop
    execute format('drop trigger if exists trg_append_only on public.%I', t);
    execute format(
      'create trigger trg_append_only before update or delete on public.%I '
      || 'for each row execute function app_private.prevent_mutation()', t
    );
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- Audit payload redaction. Message bodies and invitation hashes are never
-- copied into audit rows. The private coach notebook is excluded from audit
-- entirely below, so its text and metadata never leave owner-only storage.
-- -----------------------------------------------------------------------------
create or replace function app_private.audit_payload(p_table text, p_data jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
begin
  if p_data is null then return null; end if;
  case p_table
    when 'messages' then return p_data - 'body';
    when 'invitations' then return p_data - 'token_hash';
    else return p_data;
  end case;
end;
$$;

-- -----------------------------------------------------------------------------
-- Audit capture. SECURITY DEFINER so the insert is not blocked by RLS.
-- -----------------------------------------------------------------------------
create or replace function app_private.write_audit()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_old jsonb;
  v_new jsonb;
  v_action text;
  v_institution uuid;
  v_entity_id uuid;
begin
  if TG_OP = 'DELETE' then
    v_old := app_private.audit_payload(TG_TABLE_NAME, to_jsonb(OLD));
    v_new := null;
    v_action := 'delete';
  elsif TG_OP = 'UPDATE' then
    v_old := app_private.audit_payload(TG_TABLE_NAME, to_jsonb(OLD));
    v_new := app_private.audit_payload(TG_TABLE_NAME, to_jsonb(NEW));
    v_action := 'update';
  else
    v_old := null;
    v_new := app_private.audit_payload(TG_TABLE_NAME, to_jsonb(NEW));
    v_action := 'insert';
  end if;

  v_institution := coalesce(
    nullif(v_new->>'institution_id', '')::uuid,
    nullif(v_old->>'institution_id', '')::uuid
  );
  v_entity_id := coalesce(
    nullif(v_new->>'id', '')::uuid,
    nullif(v_old->>'id', '')::uuid
  );

  insert into public.audit_log (
    institution_id, actor_id, actor_name, actor_context_missing,
    action, entity_type, entity_id, old_value, new_value, occurred_at
  ) values (
    v_institution,
    app_private.audit_actor_id(),
    app_private.audit_actor_name(),
    app_private.audit_context_missing(),
    v_action,
    TG_TABLE_NAME,
    v_entity_id,
    v_old,
    v_new,
    now()
  );

  if TG_OP = 'DELETE' then return OLD; end if;
  return NEW;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array[
    'institutions', 'profiles', 'institution_memberships', 'supervisor_institution_access',
    'invitations', 'sections', 'training_years', 'test_definitions', 'sur20_barmes',
    'students', 'student_notes', 'test_cancellations', 'results', 'attendance',
    'sessions', 'rehab_handled', 'hooper', 'measurements', 'conversations',
    'conversation_participants', 'messages', 'programs'
    -- coach_notebook is intentionally omitted: private notebook writes produce
    -- no audit row, preserving owner-only privacy as in the domain layer.
  ]
  loop
    execute format('drop trigger if exists trg_write_audit on public.%I', t);
    execute format(
      'create trigger trg_write_audit after insert or update or delete on public.%I '
      || 'for each row execute function app_private.write_audit()', t
    );
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- Result status history. Appended only when the status actually changes.
-- -----------------------------------------------------------------------------
create or replace function app_private.record_result_status_change()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if TG_OP = 'INSERT' or OLD.status is distinct from NEW.status then
    insert into public.result_status_history (
      institution_id, result_id, student_id, test_key,
      previous_status, new_status, reason,
      actor_id, actor_name, actor_context_missing, occurred_at
    ) values (
      NEW.institution_id, NEW.id, NEW.student_id, NEW.test_key,
      case when TG_OP = 'INSERT' then null else OLD.status end,
      NEW.status,
      nullif(current_setting('app.status_reason', true), ''),
      app_private.audit_actor_id(),
      app_private.audit_actor_name(),
      app_private.audit_context_missing(),
      now()
    );
  end if;
  return NEW;
end;
$$;
drop trigger if exists trg_result_status_history on public.results;
create trigger trg_result_status_history after insert or update on public.results
  for each row execute function app_private.record_result_status_change();
-- END MIGRATION 0008_triggers.sql

-- BEGIN MIGRATION 0009_rls_policies.sql
-- Source: supabase/migrations/0009_rls_policies.sql
-- =============================================================================
-- Migration 0009 — Row Level Security. All protected tables are enabled.
-- Depends on: 0008_triggers.sql
--
-- Policies are split by operation. There are no broad FOR ALL grants. Writes
-- that require atomic multi-table work (invitations, approvals, permanent
-- deletion, exports) are deliberately NOT granted here; they go through audited
-- SECURITY DEFINER RPCs in 0010.
-- =============================================================================

create or replace function app_private.is_conversation_participant(p_conversation_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.conversation_participants cp
    where cp.conversation_id = p_conversation_id and cp.user_id = auth.uid()
  )
$$;

-- -----------------------------------------------------------------------------
-- Compatibility: institution_logo_history is referenced by RLS/grants/docs but
-- was missing from the historical migration sequence. Additive, non-destructive.
-- -----------------------------------------------------------------------------
create table if not exists public.institution_logo_history (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references public.institutions(id) on delete cascade,
  storage_path    text not null check (length(btrim(storage_path)) > 0),
  replaced_at     timestamptz,
  created_at      timestamptz not null default now(),
  created_by      uuid references public.profiles(id) on delete set null
);
create index if not exists institution_logo_history_institution_idx
  on public.institution_logo_history (institution_id, created_at desc);

-- -----------------------------------------------------------------------------
-- Enable RLS. FORCE is intentionally NOT used: SECURITY DEFINER helpers are
-- owned by the migrating role and would otherwise be unable to read control
-- tables, causing recursive policy evaluation.
-- -----------------------------------------------------------------------------
alter table public.institutions enable row level security;
alter table public.institution_logo_history enable row level security;
alter table public.profiles enable row level security;
alter table public.institution_memberships enable row level security;
alter table public.supervisor_institution_access enable row level security;
alter table public.invitations enable row level security;
alter table public.invitation_events enable row level security;
alter table public.sections enable row level security;
alter table public.training_years enable row level security;
alter table public.test_definitions enable row level security;
alter table public.sur20_barmes enable row level security;
alter table public.legacy_barmes enable row level security;
alter table public.students enable row level security;
alter table public.student_notes enable row level security;
alter table public.test_cancellations enable row level security;
alter table public.results enable row level security;
alter table public.result_status_history enable row level security;
alter table public.attendance enable row level security;
alter table public.sessions enable row level security;
alter table public.rehab_handled enable row level security;
alter table public.hooper enable row level security;
alter table public.measurements enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_participants enable row level security;
alter table public.messages enable row level security;
alter table public.message_reads enable row level security;
alter table public.programs enable row level security;
alter table public.coach_notebook enable row level security;
alter table public.audit_log enable row level security;
alter table public.year_deletion_archive enable row level security;
alter table public.program_deletion_archive enable row level security;
alter table public.barme_cleanup_log enable row level security;

-- -----------------------------------------------------------------------------
-- Platform identity
-- -----------------------------------------------------------------------------
drop policy if exists institutions_select on public.institutions;
create policy institutions_select on public.institutions for select to authenticated
using (
  app_private.is_active_user()
  and (app_private.current_role() = 'supervisor' or app_private.can_access_institution(id))
);

drop policy if exists institutions_insert on public.institutions;
create policy institutions_insert on public.institutions for insert to authenticated
with check (app_private.has_permission('platform.institutions.write'));

drop policy if exists institutions_update on public.institutions;
create policy institutions_update on public.institutions for update to authenticated
using (app_private.has_permission('platform.institutions.write'))
with check (app_private.has_permission('platform.institutions.write'));

drop policy if exists logo_history_select on public.institution_logo_history;
create policy logo_history_select on public.institution_logo_history for select to authenticated
using (app_private.can_access_institution(institution_id));

drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated
using (
  id = auth.uid()
  or (
    app_private.is_active_user()
    and (
      app_private.current_role() = 'supervisor'
      or exists (
        select 1 from public.institution_memberships m
        where m.user_id = public.profiles.id
          and m.status = 'active'
          and app_private.can_access_institution(m.institution_id)
      )
    )
  )
);
-- Profile writes are intentionally RPC-only so that role and membership
-- fields cannot be forged by a direct UPDATE.

drop policy if exists memberships_select on public.institution_memberships;
create policy memberships_select on public.institution_memberships for select to authenticated
using (
  user_id = auth.uid()
  or (app_private.is_active_user() and app_private.current_role() = 'supervisor')
  or (app_private.is_active_user() and app_private.can_access_institution(institution_id)
      and app_private.has_permission('users.write', institution_id))
);

drop policy if exists supervisor_access_select on public.supervisor_institution_access;
create policy supervisor_access_select on public.supervisor_institution_access for select to authenticated
using (
  (user_id = auth.uid() and app_private.current_role() = 'supervisor')
  or (app_private.is_active_user() and app_private.can_access_institution(institution_id)
      and app_private.has_permission('users.write', institution_id))
);

drop policy if exists invitations_select on public.invitations;
create policy invitations_select on public.invitations for select to authenticated
using (
  app_private.is_active_user()
  and (
    app_private.current_role() = 'supervisor'
    or invited_by = auth.uid()
    or (app_private.can_access_institution(institution_id)
        and app_private.has_permission('invitations.write', institution_id))
  )
);

drop policy if exists invitation_events_select on public.invitation_events;
create policy invitation_events_select on public.invitation_events for select to authenticated
using (
  exists (
    select 1 from public.invitations i
    where i.id = public.invitation_events.invitation_id
      and (
        app_private.current_role() = 'supervisor'
        or i.invited_by = auth.uid()
        or (app_private.can_access_institution(i.institution_id)
            and app_private.has_permission('invitations.write', i.institution_id))
      )
  )
);

-- -----------------------------------------------------------------------------
-- Institution configuration
-- -----------------------------------------------------------------------------
drop policy if exists sections_select on public.sections;
create policy sections_select on public.sections for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists sections_insert on public.sections;
create policy sections_insert on public.sections for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('sections.write', institution_id));
drop policy if exists sections_update on public.sections;
create policy sections_update on public.sections for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('sections.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('sections.write', institution_id));
drop policy if exists sections_delete on public.sections;
create policy sections_delete on public.sections for delete to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('sections.write', institution_id));

drop policy if exists years_select on public.training_years;
create policy years_select on public.training_years for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists years_insert on public.training_years;
create policy years_insert on public.training_years for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('years.write', institution_id));
drop policy if exists years_update on public.training_years;
create policy years_update on public.training_years for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('years.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('years.write', institution_id));
-- Permanent year deletion is RPC-only and requires an archive row and audit.

drop policy if exists tests_select on public.test_definitions;
create policy tests_select on public.test_definitions for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists tests_update on public.test_definitions;
create policy tests_update on public.test_definitions for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('tests.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('tests.write', institution_id));

drop policy if exists sur20_barmes_select on public.sur20_barmes;
create policy sur20_barmes_select on public.sur20_barmes for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists sur20_barmes_insert on public.sur20_barmes;
create policy sur20_barmes_insert on public.sur20_barmes for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('barme.write', institution_id));
drop policy if exists sur20_barmes_update on public.sur20_barmes;
create policy sur20_barmes_update on public.sur20_barmes for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('barme.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('barme.write', institution_id));

drop policy if exists legacy_barmes_select on public.legacy_barmes;
create policy legacy_barmes_select on public.legacy_barmes for select to authenticated
using (app_private.can_access_institution(institution_id));

drop policy if exists students_select on public.students;
create policy students_select on public.students for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists students_insert on public.students;
create policy students_insert on public.students for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('students.write', institution_id));
drop policy if exists students_update on public.students;
create policy students_update on public.students for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('students.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('students.write', institution_id));
-- Students are archived by UPDATE status; direct DELETE is not granted.

drop policy if exists student_notes_select on public.student_notes;
create policy student_notes_select on public.student_notes for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists student_notes_insert on public.student_notes;
create policy student_notes_insert on public.student_notes for insert to authenticated
with check (
  app_private.can_access_institution(institution_id)
  and app_private.has_permission('notes.write', institution_id)
  and author_id = auth.uid()
);
drop policy if exists student_notes_update on public.student_notes;
create policy student_notes_update on public.student_notes for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('notes.write', institution_id) and author_id = auth.uid())
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('notes.write', institution_id) and author_id = auth.uid());
drop policy if exists student_notes_delete on public.student_notes;
create policy student_notes_delete on public.student_notes for delete to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('notes.write', institution_id) and author_id = auth.uid());

drop policy if exists cancellations_select on public.test_cancellations;
create policy cancellations_select on public.test_cancellations for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists cancellations_insert on public.test_cancellations;
create policy cancellations_insert on public.test_cancellations for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('tests.cancel', institution_id));
drop policy if exists cancellations_delete on public.test_cancellations;
create policy cancellations_delete on public.test_cancellations for delete to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('tests.cancel', institution_id));

-- -----------------------------------------------------------------------------
-- Records
-- -----------------------------------------------------------------------------
drop policy if exists results_select on public.results;
create policy results_select on public.results for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists results_insert on public.results;
create policy results_insert on public.results for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('results.write', institution_id));
drop policy if exists results_update on public.results;
create policy results_update on public.results for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('results.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('results.write', institution_id));

drop policy if exists result_history_select on public.result_status_history;
create policy result_history_select on public.result_status_history for select to authenticated
using (app_private.can_access_institution(institution_id));

drop policy if exists attendance_select on public.attendance;
create policy attendance_select on public.attendance for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists attendance_insert on public.attendance;
create policy attendance_insert on public.attendance for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('attendance.write', institution_id));
drop policy if exists attendance_update on public.attendance;
create policy attendance_update on public.attendance for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('attendance.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('attendance.write', institution_id));

drop policy if exists sessions_select on public.sessions;
create policy sessions_select on public.sessions for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists sessions_insert on public.sessions;
create policy sessions_insert on public.sessions for insert to authenticated
with check (
  app_private.can_access_institution(institution_id)
  and app_private.has_permission('sessions.write', institution_id)
  and (app_private.role_for_institution(institution_id) <> 'coach'::public.app_role or coach_id = (select auth.uid()))
);

drop policy if exists rehab_select on public.rehab_handled;
create policy rehab_select on public.rehab_handled for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists rehab_insert on public.rehab_handled;
create policy rehab_insert on public.rehab_handled for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('attendance.write', institution_id));

drop policy if exists hooper_select on public.hooper;
create policy hooper_select on public.hooper for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists hooper_insert on public.hooper;
create policy hooper_insert on public.hooper for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('hooper.write', institution_id));
drop policy if exists hooper_update on public.hooper;
create policy hooper_update on public.hooper for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('hooper.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('hooper.write', institution_id));

drop policy if exists measurements_select on public.measurements;
create policy measurements_select on public.measurements for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists measurements_insert on public.measurements;
create policy measurements_insert on public.measurements for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('measurements.write', institution_id));
drop policy if exists measurements_update on public.measurements;
create policy measurements_update on public.measurements for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('measurements.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('measurements.write', institution_id));

-- -----------------------------------------------------------------------------
-- Communication and private notebook
-- -----------------------------------------------------------------------------
drop policy if exists conversations_select on public.conversations;
create policy conversations_select on public.conversations for select to authenticated
using (
  app_private.can_access_institution(institution_id)
  and app_private.is_conversation_participant(id)
);
drop policy if exists conversations_insert on public.conversations;
create policy conversations_insert on public.conversations for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('conversations.write', institution_id));

drop policy if exists participants_select on public.conversation_participants;
create policy participants_select on public.conversation_participants for select to authenticated
using (
  app_private.can_access_institution(institution_id)
  and (user_id = auth.uid() or app_private.is_conversation_participant(conversation_id))
);
drop policy if exists participants_insert on public.conversation_participants;
create policy participants_insert on public.conversation_participants for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('conversations.write', institution_id));

drop policy if exists messages_select on public.messages;
create policy messages_select on public.messages for select to authenticated
using (
  app_private.can_access_institution(institution_id)
  and app_private.is_conversation_participant(conversation_id)
);
drop policy if exists messages_insert on public.messages;
create policy messages_insert on public.messages for insert to authenticated
with check (
  app_private.can_access_institution(institution_id)
  and app_private.has_permission('conversations.write', institution_id)
  and app_private.is_conversation_participant(conversation_id)
  and sender_id = auth.uid()
);

drop policy if exists message_reads_select on public.message_reads;
create policy message_reads_select on public.message_reads for select to authenticated
using (
  user_id = auth.uid()
  or exists (
    select 1 from public.messages m
    where m.id = public.message_reads.message_id
      and app_private.is_conversation_participant(m.conversation_id)
  )
);
drop policy if exists message_reads_insert on public.message_reads;
create policy message_reads_insert on public.message_reads for insert to authenticated
with check (
  user_id = auth.uid()
  and exists (
    select 1 from public.messages m
    where m.id = public.message_reads.message_id
      and app_private.is_conversation_participant(m.conversation_id)
  )
);

-- Coach private notebook: owner-only for every operation.
drop policy if exists notebook_select on public.coach_notebook;
create policy notebook_select on public.coach_notebook for select to authenticated
using (owner_id = auth.uid() and app_private.has_permission('notebook.write', institution_id));
drop policy if exists notebook_insert on public.coach_notebook;
create policy notebook_insert on public.coach_notebook for insert to authenticated
with check (owner_id = auth.uid() and app_private.has_permission('notebook.write', institution_id));
drop policy if exists notebook_update on public.coach_notebook;
create policy notebook_update on public.coach_notebook for update to authenticated
using (owner_id = auth.uid() and app_private.has_permission('notebook.write', institution_id))
with check (owner_id = auth.uid() and app_private.has_permission('notebook.write', institution_id));
drop policy if exists notebook_delete on public.coach_notebook;
create policy notebook_delete on public.coach_notebook for delete to authenticated
using (owner_id = auth.uid() and app_private.has_permission('notebook.write', institution_id));

-- Programs, audit and archives
-- -----------------------------------------------------------------------------
drop policy if exists programs_select on public.programs;
create policy programs_select on public.programs for select to authenticated
using (app_private.can_access_institution(institution_id));
drop policy if exists programs_insert on public.programs;
create policy programs_insert on public.programs for insert to authenticated
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('programs.write', institution_id));
drop policy if exists programs_update on public.programs;
create policy programs_update on public.programs for update to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('programs.write', institution_id))
with check (app_private.can_access_institution(institution_id) and app_private.has_permission('programs.write', institution_id));

drop policy if exists audit_select on public.audit_log;
-- Supervisors do NOT receive direct SELECT on full audit payloads. They use
-- app.supervisor_audit(), which returns only metadata columns. This closes the
-- legacy leak where a broad platform SELECT exposed old/new values.
create policy audit_select on public.audit_log for select to authenticated
using (
  app_private.can_access_institution(institution_id)
  and app_private.has_permission('audit.read', institution_id)
  and app_private.current_role() is distinct from 'supervisor'::public.app_role
);

drop policy if exists year_archive_select on public.year_deletion_archive;
create policy year_archive_select on public.year_deletion_archive for select to authenticated
using (app_private.can_access_institution(institution_id) and app_private.role_for_institution(institution_id) <> 'coach'::public.app_role);
drop policy if exists program_archive_select on public.program_deletion_archive;
create policy program_archive_select on public.program_deletion_archive for select to authenticated
using (app_private.can_access_institution(institution_id) and app_private.role_for_institution(institution_id) <> 'coach'::public.app_role);
drop policy if exists barme_cleanup_select on public.barme_cleanup_log;
create policy barme_cleanup_select on public.barme_cleanup_log for select to authenticated
using (app_private.can_access_institution(institution_id) and app_private.has_permission('barme.write', institution_id));
-- END MIGRATION 0009_rls_policies.sql

-- BEGIN MIGRATION 0010_rpc_and_privileges.sql
-- Source: supabase/migrations/0010_rpc_and_privileges.sql
-- =============================================================================
-- Migration 0010 — Audited RPC entry points and final privilege hardening.
-- Depends on: 0009_rls_policies.sql
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Invitations and membership
-- -----------------------------------------------------------------------------
create or replace function app.create_invitation(
  p_email text, p_name text, p_role text, p_institution_id uuid
)
returns table(invitation_id uuid, token text, expires_at timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  v_role public.app_role := app_private.normalize_role_text(p_role);
  v_token text;
  v_id uuid;
  v_expires timestamptz := now() + interval '7 days';
begin
  if not app_private.can_invite_role(v_role, p_institution_id) then
    raise exception 'not authorized to invite this role into this institution' using errcode = '42501';
  end if;
  if p_email is null or p_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid email' using errcode = '22023';
  end if;
  if p_name is null or btrim(p_name) = '' then
    raise exception 'name is required' using errcode = '22023';
  end if;
  if exists (
    select 1
    from public.institution_memberships m
    join public.profiles pr on pr.id = m.user_id
    where pr.email = lower(btrim(p_email))
      and m.institution_id = p_institution_id
      and m.status in ('active', 'pending')
  ) then
    raise exception 'this account already has an active or pending membership in the institution' using errcode = '23505';
  end if;
  if exists (
    select 1 from public.invitations i
    where i.email = lower(btrim(p_email))
      and i.institution_id = p_institution_id
      and i.status = 'sent'
      and i.expires_at > now()
  ) then
    raise exception 'a live invitation already exists for this email and institution' using errcode = '23505';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.invitations (
    token_hash, email, name, role, institution_id, invited_by, invited_by_name, expires_at, last_sent_at
  ) values (
    encode(extensions.digest(v_token, 'sha256'), 'hex'),
    lower(btrim(p_email)), btrim(p_name), v_role, p_institution_id, auth.uid(),
    coalesce(app_private.audit_actor_name(), ''), v_expires, now()
  ) returning id into v_id;

  insert into public.invitation_events (invitation_id, event_type, actor_id, detail)
  values (v_id, 'created', auth.uid(), jsonb_build_object('role', v_role::text));

  return query select v_id, v_token, v_expires;
end;
$$;

create or replace function app.accept_invitation(p_token text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_inv public.invitations;
  v_user auth.users;
  v_profile_id uuid;
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_token is null or btrim(p_token) = '' then
    raise exception 'invitation token required' using errcode = '22023';
  end if;

  select * into v_inv
  from public.invitations
  where token_hash = encode(extensions.digest(p_token, 'sha256'), 'hex')
    and status = 'sent'
    and expires_at > now();

  if not found then
    raise exception 'invalid, expired or already used invitation' using errcode = '42501';
  end if;

  select * into v_user from auth.users where id = auth.uid();
  if not found or v_user.email is null or lower(v_user.email) <> v_inv.email then
    raise exception 'authenticated email does not match the invitation' using errcode = '42501';
  end if;
  if v_user.email_confirmed_at is null then
    raise exception 'email identity must be verified before accepting' using errcode = '42501';
  end if;

  if exists (select 1 from public.profiles pr where pr.email = v_inv.email and pr.id <> auth.uid()) then
    raise exception 'email already belongs to another account' using errcode = '23505';
  end if;

  select id into v_profile_id from public.profiles where id = auth.uid();
  if v_profile_id is null then
    insert into public.profiles (id, email, full_name)
    values (auth.uid(), v_inv.email, v_inv.name)
    returning id into v_profile_id;
  elsif (select email from public.profiles where id = auth.uid()) <> v_inv.email then
    raise exception 'profile email does not match the invitation' using errcode = '42501';
  end if;

  insert into public.institution_memberships (
    user_id, institution_id, role, status, email_verified_at
  ) values (
    auth.uid(), v_inv.institution_id, v_inv.role, 'pending', v_user.email_confirmed_at
  )
  on conflict (user_id, institution_id) do update
    set role = excluded.role,
        status = 'pending',
        rejected_by = null,
        rejected_at = null,
        rejection_reason = null
    where public.institution_memberships.status = 'rejected';

  update public.invitations set status = 'accepted', accepted_at = now() where id = v_inv.id;
  insert into public.invitation_events (invitation_id, event_type, actor_id, detail)
  values (v_inv.id, 'accepted', auth.uid(), jsonb_build_object('institution_id', v_inv.institution_id));

  -- Acceptance NEVER activates membership. Supervisor approval is mandatory.
  return v_inv.institution_id;
end;
$$;

create or replace function app.resend_invitation(p_invitation_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v_inv public.invitations; v_token text;
begin
  select * into v_inv from public.invitations where id = p_invitation_id;
  if not found or v_inv.status <> 'sent'
     or not app_private.has_permission('invitations.write', v_inv.institution_id) then
    raise exception 'only a live invitation can be resent' using errcode = '42501';
  end if;
  if v_inv.institution_id is not null and not app_private.can_access_institution(v_inv.institution_id) then
    raise exception 'institution scope violation' using errcode = '42501';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  update public.invitations
  set token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
      expires_at = now() + interval '7 days',
      last_sent_at = now(),
      resend_count = resend_count + 1
  where id = p_invitation_id;
  insert into public.invitation_events (invitation_id, event_type, actor_id)
  values (p_invitation_id, 'resent', auth.uid());
  return v_token;
end;
$$;

create or replace function app.cancel_invitation(p_invitation_id uuid, p_reason text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare v_inv public.invitations;
begin
  select * into v_inv from public.invitations where id = p_invitation_id;
  if not found or v_inv.status <> 'sent'
     or not app_private.has_permission('invitations.write', v_inv.institution_id) then
    raise exception 'only a live invitation can be cancelled' using errcode = '42501';
  end if;
  if v_inv.institution_id is not null and not app_private.can_access_institution(v_inv.institution_id) then
    raise exception 'institution scope violation' using errcode = '42501';
  end if;
  update public.invitations
  set status = 'cancelled', cancelled_at = now(), token_hash = encode(extensions.digest(encode(extensions.gen_random_bytes(32),'hex'),'sha256'),'hex')
  where id = p_invitation_id;
  insert into public.invitation_events (invitation_id, event_type, actor_id, detail)
  values (p_invitation_id, 'cancelled', auth.uid(), jsonb_build_object('reason', p_reason));
end;
$$;

create or replace function app.approve_membership(p_membership_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_mem public.institution_memberships;
begin
  if app_private.current_role() <> 'supervisor' or not app_private.has_permission('platform.users.write') then
    raise exception 'only a supervisor may approve membership' using errcode = '42501';
  end if;
  select * into v_mem from public.institution_memberships where id = p_membership_id;
  if not found or v_mem.status <> 'pending' then
    raise exception 'membership is not pending' using errcode = '42501';
  end if;
  if v_mem.email_verified_at is null then
    raise exception 'email identity is not verified' using errcode = '42501';
  end if;
  update public.institution_memberships
  set status = 'active', approved_by = auth.uid(), approved_at = now()
  where id = p_membership_id;
  insert into public.invitation_events (invitation_id, event_type, actor_id, detail)
  select i.id, 'approval_granted', auth.uid(), jsonb_build_object('membership_id', p_membership_id)
  from public.invitations i
  where i.email = (select email from public.profiles where id = v_mem.user_id)
    and i.institution_id = v_mem.institution_id
    and i.status = 'accepted';
end;
$$;

create or replace function app.reject_membership(p_membership_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_mem public.institution_memberships;
begin
  if app_private.current_role() <> 'supervisor' or not app_private.has_permission('platform.users.write') then
    raise exception 'only a supervisor may reject membership' using errcode = '42501';
  end if;
  select * into v_mem from public.institution_memberships where id = p_membership_id;
  if not found or v_mem.status <> 'pending' then
    raise exception 'membership is not pending' using errcode = '42501';
  end if;
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'rejection reason is required' using errcode = '22023';
  end if;
  update public.institution_memberships
  set status = 'rejected', rejected_by = auth.uid(), rejected_at = now(), rejection_reason = btrim(p_reason)
  where id = p_membership_id;
  insert into public.invitation_events (invitation_id, event_type, actor_id, detail)
  select i.id, 'approval_rejected', auth.uid(), jsonb_build_object('membership_id', p_membership_id, 'reason', p_reason)
  from public.invitations i
  where i.email = (select email from public.profiles where id = v_mem.user_id)
    and i.institution_id = v_mem.institution_id
    and i.status = 'accepted';
end;
$$;

create or replace function app.grant_supervisor_access(p_user_id uuid, p_institution_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if app_private.current_role() <> 'supervisor' or not app_private.has_permission('platform.users.write') then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  insert into public.supervisor_institution_access (user_id, institution_id, granted_by)
  values (p_user_id, p_institution_id, auth.uid())
  on conflict do nothing;
end;
$$;

create or replace function app.revoke_supervisor_access(p_user_id uuid, p_institution_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if app_private.current_role() <> 'supervisor' or not app_private.has_permission('platform.users.write') then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  delete from public.supervisor_institution_access
  where user_id = p_user_id and institution_id = p_institution_id;
end;
$$;

create or replace function app.update_my_profile(p_full_name text, p_phone text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'authentication required' using errcode = '42501'; end if;
  update public.profiles
  set full_name = coalesce(btrim(p_full_name), full_name), phone = p_phone
  where id = auth.uid();
end;
$$;

create or replace function app.expire_invitations()
returns integer language plpgsql security definer set search_path = '' as $$
declare v_count integer;
begin
  insert into public.invitation_events (invitation_id, event_type, detail)
  select i.id, 'expired', jsonb_build_object('expires_at', i.expires_at)
  from public.invitations i
  where i.status = 'sent' and i.expires_at <= now();
  update public.invitations set status = 'expired'
  where status = 'sent' and expires_at <= now();
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- -----------------------------------------------------------------------------
-- Domain RPCs with atomic history/archiving
-- -----------------------------------------------------------------------------
create or replace function app.set_result_status(p_result_id uuid, p_status public.result_status, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_res public.results;
begin
  select * into v_res from public.results where id = p_result_id;
  if not found or not app_private.has_permission('results.write', v_res.institution_id) then
    raise exception 'result not found or out of scope' using errcode = '42501';
  end if;
  perform set_config('app.status_reason', coalesce(p_reason, ''), true);
  update public.results
  set status = p_status,
      excluded = case p_status when 'exempt' then true when 'performed' then false else excluded end,
      status_updated_by = auth.uid(),
      status_updated_at = now()
  where id = p_result_id;
  perform set_config('app.status_reason', '', true);
end;
$$;

create or replace function app.mark_rehab_handled(p_student_id uuid, p_triggered_at date)
returns void language plpgsql security definer set search_path = '' as $$
declare v_student public.students;
begin
  select * into v_student from public.students where id = p_student_id;
  if not found or not app_private.has_permission('attendance.write', v_student.institution_id) then
    raise exception 'student not found or out of scope' using errcode = '42501';
  end if;
  insert into public.rehab_handled (institution_id, student_id, triggered_at, marked_by)
  values (v_student.institution_id, p_student_id, p_triggered_at, auth.uid())
  on conflict (student_id, triggered_at) do nothing;
end;
$$;

create or replace function app.activate_sur20_barme(p_barme_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_b public.sur20_barmes;
begin
  select * into v_b from public.sur20_barmes where id = p_barme_id;
  if not found or not app_private.has_permission('barme.write', v_b.institution_id) then
    raise exception 'BAREME not found or out of scope' using errcode = '42501';
  end if;
  if v_b.archived or jsonb_array_length(coalesce(v_b.warnings, '[]'::jsonb)) > 0 then
    raise exception 'BAREME has warnings or is archived and cannot be activated' using errcode = '23514';
  end if;
  update public.sur20_barmes set active = false
  where institution_id = v_b.institution_id and gender = v_b.gender and active;
  update public.sur20_barmes set active = true where id = p_barme_id;
end;
$$;

create or replace function app.request_year_deletion(p_year_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_year public.training_years;
begin
  select * into v_year from public.training_years where id = p_year_id;
  if not found or not app_private.has_permission('years.write', v_year.institution_id) then
    raise exception 'year not found or out of scope' using errcode = '42501';
  end if;
  if v_year.status = 'active' and not v_year.archived then
    raise exception 'an active year cannot be requested for deletion' using errcode = '23514';
  end if;
  update public.training_years
  set deletion_pending = true, deletion_requested_by = auth.uid(), deletion_requested_at = now()
  where id = p_year_id;
end;
$$;

create or replace function app.permanently_delete_year(p_year_id uuid, p_confirmation text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_year public.training_years;
  v_counts jsonb;
begin
  if p_confirmation is distinct from 'PERMANENT_DELETE' then
    raise exception 'permanent year deletion requires exact confirmation' using errcode = '42501';
  end if;
  select * into v_year from public.training_years where id = p_year_id;
  if not found
     or app_private.role_for_institution(v_year.institution_id) <> 'director'::public.app_role
     or not app_private.has_permission('years.write', v_year.institution_id) then
    raise exception 'year not found or out of scope' using errcode = '42501';
  end if;
  if v_year.status = 'active' or not v_year.archived or not v_year.deletion_pending then
    raise exception 'year must be archived with a pending deletion request' using errcode = '23514';
  end if;

  select jsonb_build_object(
    'students', (select count(*) from public.students where training_year_id = p_year_id),
    'results', (select count(*) from public.results where training_year_id = p_year_id),
    'attendance', (select count(*) from public.attendance where training_year_id = p_year_id),
    'hooper', (select count(*) from public.hooper where training_year_id = p_year_id),
    'measurements', (select count(*) from public.measurements where training_year_id = p_year_id),
    'sessions', (select count(*) from public.sessions where training_year_id = p_year_id)
  ) into v_counts;

  insert into public.year_deletion_archive (
    institution_id, original_year_id, label, start_date, end_date, status, linked_counts,
    deletion_requested_by, deletion_requested_at, deleted_by, original_row
  ) values (
    v_year.institution_id, v_year.id, v_year.label, v_year.start_date, v_year.end_date,
    v_year.status::text, v_counts, v_year.deletion_requested_by, v_year.deletion_requested_at,
    auth.uid(), to_jsonb(v_year)
  );
  delete from public.training_years where id = p_year_id;
end;
$$;

create or replace function app.permanently_delete_program(p_program_id uuid, p_confirmation text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_prog public.programs;
begin
  if p_confirmation is distinct from 'PERMANENT_DELETE' then
    raise exception 'permanent program deletion requires exact confirmation' using errcode = '42501';
  end if;
  select * into v_prog from public.programs where id = p_program_id;
  if not found
     or app_private.role_for_institution(v_prog.institution_id) not in ('director', 'admin')
     or not app_private.has_permission('programs.write', v_prog.institution_id) then
    raise exception 'program not found or out of scope' using errcode = '42501';
  end if;
  if not v_prog.archived then
    raise exception 'program must be archived before permanent deletion' using errcode = '23514';
  end if;

  insert into public.program_deletion_archive (
    institution_id, original_program_id, title, file_name, mime_type, size_bytes,
    storage_path, version, lineage, supersedes_id, archived_at, deleted_by, original_row
  ) values (
    v_prog.institution_id, v_prog.id, v_prog.title, v_prog.file_name, v_prog.mime_type,
    v_prog.size_bytes, v_prog.storage_path, v_prog.version,
    jsonb_build_object('supersedes_id', v_prog.supersedes_id, 'uploaded_by', v_prog.uploaded_by),
    v_prog.supersedes_id, v_prog.archived_at, auth.uid(), to_jsonb(v_prog)
  );
  delete from public.programs where id = p_program_id;
  -- Storage objects are retained by policy; byte removal remains an unresolved decision.
end;
$$;

create or replace function app.supervisor_audit(p_institution_id uuid)
returns table(occurred_at timestamptz, action text, entity_type text, entity_id uuid)
language plpgsql security definer set search_path = '' as $$
begin
  if app_private.current_role() is distinct from 'supervisor'::public.app_role
     or not app_private.has_permission('platform.audit.read') then
    raise exception 'platform audit permission required' using errcode = '42501';
  end if;
  if p_institution_id is not null and not app_private.can_access_institution(p_institution_id) then
    raise exception 'explicit institution access required' using errcode = '42501';
  end if;
  return query
  select a.occurred_at, a.action, a.entity_type, a.entity_id
  from public.audit_log a
  where (
    (p_institution_id is null
      and a.institution_id is null
      and a.entity_type in ('database', 'institution'))
    or
    (p_institution_id is not null
      and a.institution_id = p_institution_id
      and a.entity_type in ('institution', 'training_year', 'sur20_barme', 'barme', 'section', 'test_definition', 'training_program'))
  )
  order by a.occurred_at desc;
end;
$$;

-- -----------------------------------------------------------------------------
-- Privileges: revoke broad defaults, grant the exact minimum.
-- -----------------------------------------------------------------------------
revoke all on all tables in schema public from anon, authenticated;
revoke all on all functions in schema public from anon, authenticated;
revoke all on schema app from anon;
revoke all on schema app_private from anon, authenticated, service_role;

grant usage on schema public to authenticated;
grant usage on schema app to authenticated;
-- RLS policies call named app_private helpers as the querying role. They need
-- schema USAGE plus EXECUTE on those helpers; they receive NO table privileges
-- in app_private, and all helpers are SECURITY DEFINER with a pinned search_path.
grant usage on schema app_private to authenticated;

grant select on public.institutions, public.institution_logo_history, public.profiles,
  public.institution_memberships, public.supervisor_institution_access,
  public.invitations, public.invitation_events, public.legacy_barmes,
  public.result_status_history, public.audit_log, public.year_deletion_archive,
  public.program_deletion_archive, public.barme_cleanup_log to authenticated;

grant select, insert, update on public.institutions, public.sections, public.training_years,
  public.test_definitions, public.sur20_barmes, public.students, public.results,
  public.attendance, public.hooper, public.measurements, public.programs to authenticated;

grant select, insert, update on public.sections, public.student_notes,
  public.coach_notebook to authenticated;
grant delete on public.sections, public.student_notes, public.coach_notebook to authenticated;

grant select, insert on public.sessions, public.rehab_handled, public.conversations,
  public.conversation_participants, public.messages, public.message_reads to authenticated;
grant select, insert, delete on public.test_cancellations to authenticated;

-- The stored token hash is never exposed through table SELECT. RPCs still use
-- it internally for redemption; clients receive no hash column.
revoke select (token_hash) on public.invitations from authenticated;

-- Policy helper functions must remain executable for RLS evaluation.
grant execute on function app_private.current_role(), app_private.is_active_user(),
  app_private.has_permission(text), app_private.has_permission(text, uuid),
  app_private.accessible_institution_ids(), app_private.role_for_institution(uuid),
  app_private.can_access_institution(uuid), app_private.can_invite_role(public.app_role, uuid),
  app_private.is_conversation_participant(uuid) to authenticated;

grant execute on all functions in schema app to authenticated;

comment on schema app is
  'Audited RPC entry points. No direct table write is required for invitation, approval or deletion workflows.';
-- END MIGRATION 0010_rpc_and_privileges.sql

-- BEGIN MIGRATION 0011_storage_and_seeds.sql
-- Source: supabase/migrations/0011_storage_and_seeds.sql
-- =============================================================================
-- Migration 0011 — Private Storage, permission catalog seed, institution
-- bootstrap helper and client context RPC. Depends on: 0010_rpc_and_privileges.sql
-- =============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('institution-logos', 'institution-logos', false, 2097152,
   array['image/png', 'image/jpeg', 'image/webp']),
  ('training-programs', 'training-programs', false, 8388608,
   array['application/pdf', 'application/msword',
         'application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create or replace function app_private.storage_institution_id(p_object_name text)
returns uuid language plpgsql immutable set search_path = '' as $$
begin
  return nullif(split_part(p_object_name, '/', 1), '')::uuid;
exception when invalid_text_representation then return null;
end;
$$;

-- -----------------------------------------------------------------------------
-- Storage policies. All buckets are private. Object names MUST start with the
-- institution UUID. No DELETE policy is granted for training programs.
-- -----------------------------------------------------------------------------
drop policy if exists logo_select on storage.objects;
create policy logo_select on storage.objects for select to authenticated
using (
  bucket_id = 'institution-logos'
  and app_private.can_access_institution(app_private.storage_institution_id(name))
);

drop policy if exists logo_insert on storage.objects;
create policy logo_insert on storage.objects for insert to authenticated
with check (
  bucket_id = 'institution-logos'
  and app_private.has_permission('institutions.write', app_private.storage_institution_id(name))
  and app_private.can_access_institution(app_private.storage_institution_id(name))
);

drop policy if exists logo_update on storage.objects;
create policy logo_update on storage.objects for update to authenticated
using (
  bucket_id = 'institution-logos'
  and app_private.has_permission('institutions.write', app_private.storage_institution_id(name))
  and app_private.can_access_institution(app_private.storage_institution_id(name))
)
with check (
  bucket_id = 'institution-logos'
  and app_private.has_permission('institutions.write', app_private.storage_institution_id(name))
  and app_private.can_access_institution(app_private.storage_institution_id(name))
);

drop policy if exists logo_delete on storage.objects;
create policy logo_delete on storage.objects for delete to authenticated
using (
  bucket_id = 'institution-logos'
  and app_private.has_permission('institutions.write', app_private.storage_institution_id(name))
  and app_private.can_access_institution(app_private.storage_institution_id(name))
);

drop policy if exists program_select on storage.objects;
create policy program_select on storage.objects for select to authenticated
using (
  bucket_id = 'training-programs'
  and app_private.can_access_institution(app_private.storage_institution_id(name))
);

drop policy if exists program_insert on storage.objects;
create policy program_insert on storage.objects for insert to authenticated
with check (
  bucket_id = 'training-programs'
  and app_private.has_permission('programs.write', app_private.storage_institution_id(name))
  and app_private.can_access_institution(app_private.storage_institution_id(name))
);

drop policy if exists program_update on storage.objects;
create policy program_update on storage.objects for update to authenticated
using (
  bucket_id = 'training-programs'
  and app_private.has_permission('programs.write', app_private.storage_institution_id(name))
  and app_private.can_access_institution(app_private.storage_institution_id(name))
)
with check (
  bucket_id = 'training-programs'
  and app_private.has_permission('programs.write', app_private.storage_institution_id(name))
  and app_private.can_access_institution(app_private.storage_institution_id(name))
);
-- Intentionally no DELETE policy for training-programs. Byte removal requires
-- an explicitly approved retention decision and a privileged operation.

-- -----------------------------------------------------------------------------
-- Authoritative permission catalog (translated from permissions.js).
-- -----------------------------------------------------------------------------
insert into app_private.role_permissions (role, permissions) values
  ('supervisor', array[
    'platform.institutions.write', 'platform.users.write', 'platform.invitations.write',
    'platform.audit.read', 'reports.view', 'years.view', 'programs.write'
  ]),
  ('director', array[
    'students.write', 'students.delete', 'sections.write', 'attendance.write',
    'sessions.write', 'tests.write', 'barme.write', 'results.write',
    'hooper.write', 'measurements.write', 'programs.write', 'notes.write',
    'reports.export', 'conversations.write', 'audit.read', 'reports.view', 'years.view',
    'bulk.write', 'users.write', 'invitations.write', 'years.write',
    'tests.cancel', 'institutions.write'
  ]),
  ('admin', array[
    'students.write', 'students.delete', 'sections.write', 'attendance.write',
    'sessions.write', 'tests.write', 'barme.write', 'results.write',
    'hooper.write', 'measurements.write', 'programs.write', 'notes.write',
    'reports.export', 'conversations.write', 'audit.read', 'reports.view', 'years.view',
    'bulk.write', 'users.write', 'invitations.write'
  ]),
  ('coach', array[
    'reports.view', 'years.view', 'audit.read', 'sessions.write', 'hooper.write', 'attendance.write', 'notebook.write'
  ])
on conflict (role) do update set permissions = excluded.permissions, updated_at = now();

-- -----------------------------------------------------------------------------
-- Institution bootstrap. Creates only the four real test definitions and two
-- empty SUR20 drafts. It is idempotent and audited by table triggers.
-- -----------------------------------------------------------------------------
create or replace function app.seed_institution_defaults(p_institution_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_key text;
begin
  if not app_private.can_access_institution(p_institution_id)
     or not (
       app_private.has_permission('institutions.write', p_institution_id)
       or (
         app_private.current_role() = 'supervisor'
         and app_private.has_permission('platform.institutions.write')
       )
     ) then
    raise exception 'not authorized to seed this institution' using errcode = '42501';
  end if;

  foreach v_key in array array['hold', 'forearm', 'abs', 'navette']
  loop
    insert into public.test_definitions (institution_id, key, enabled, seconds)
    values (p_institution_id, v_key, true, v_key = 'hold')
    on conflict (institution_id, key) do nothing;
  end loop;

  insert into public.sur20_barmes (institution_id, gender, version, label, levels, warnings, active, archived)
  values
    (p_institution_id, 'male', 1, 'SUR20 homme — brouillon', '{}'::jsonb, '[]'::jsonb, false, false),
    (p_institution_id, 'female', 1, 'SUR20 femme — brouillon', '{}'::jsonb, '[]'::jsonb, false, false)
  on conflict (institution_id, gender, version) do nothing;
end;
$$;

create or replace function app.my_context()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_role public.app_role := app_private.current_role();
begin
  return jsonb_build_object(
    'user_id', auth.uid(),
    'role', v_role,
    'active', app_private.is_active_user(),
    'institution_ids', coalesce(
      (select jsonb_agg(x) from app_private.accessible_institution_ids() x), '[]'::jsonb
    ),
    'permissions', coalesce(
      (select to_jsonb(rp.permissions) from app_private.role_permissions rp where rp.role = v_role),
      '[]'::jsonb
    )
  );
end;
$$;

grant execute on function app.seed_institution_defaults(uuid), app.my_context() to authenticated;
-- Storage object policies call this helper as the querying role.
grant execute on function app_private.storage_institution_id(text) to authenticated;

comment on function app.seed_institution_defaults(uuid) is
  'Idempotent bootstrap of the four real tests and two empty SUR20 drafts. No BAREME values are invented.';
-- END MIGRATION 0011_storage_and_seeds.sql

-- BEGIN MIGRATION 0012_atomic_institution_creation.sql
-- Source: supabase/migrations/0012_atomic_institution_creation.sql
-- =============================================================================
-- Migration 0012 — Atomic institution creation and creator-derived access.
-- Depends on: 0011_storage_and_seeds.sql
--
-- APPLIED TO HOSTED PROJECT 2026-11-24 (migration 20261124195454).
-- This file does not modify earlier migrations, does not drop a table/column/
-- policy/constraint, and performs no migration-time deletion of application data.
-- The runtime revoke_supervisor_access RPC deletes only the specific access grant
-- requested by an authorised supervisor.
--
-- Verified by read-only hosted catalog inspection on 2026-11-24:
--   * profiles.platform_role exists; profiles.role does not.
--   * app_private.current_role() reads profiles.platform_role only.
--   * app_private.role_for_institution(uuid) determines institution roles.
--   * app_private.accessible_institution_ids()/can_access_institution(uuid) exist.
--   * institutions.created_by exists and references profiles.id.
--   * supervisor_institution_access has CHECK (granted_by IS NULL OR granted_by <> user_id).
--   * trg_institution_creator_access on institutions calls
--     app_private.grant_creator_access_to_new_institution() and currently attempts
--     a self-grant (user_id = auth.uid(), granted_by = auth.uid()).
--   * trg_institution_seed_defaults on institutions calls
--     app_private.seed_new_institution_defaults().
--   * app.seed_institution_defaults(uuid) is already scoped and idempotent.
--   * institutions_update allows institutions.write scoped to institution OR
--     platform.institutions.write; director has institutions.write.
--   * supervisor has platform.institutions.write/users.write/invitations.write/audit.read.
--   * Hosted migration history has only three timestamp-based records.
--
-- This correction keeps the atomic create_institution architecture but aligns it
-- to the hosted authorization model. It does not replace current_role(), does
-- not rewrite unrelated membership/invitation/audit policies, and does not
-- remove director institution-update permission.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Neutralize the broken creator self-grant trigger function.
--    The existing trigger trg_institution_creator_access remains in place.
--    Its function must not insert a supervisor_institution_access row for the
--    authenticated creator, because that violates the self-grant CHECK.
-- -----------------------------------------------------------------------------
create or replace function app_private.grant_creator_access_to_new_institution()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Creator access is derived from institutions.created_by. No self-grant row.
  return NEW;
end;
$$;

comment on function app_private.grant_creator_access_to_new_institution() is
  'Neutralized: creator access is derived from institutions.created_by; no supervisor_institution_access self-grant row is inserted.';

-- -----------------------------------------------------------------------------
-- 2. Creator-derived access helpers. current_role() remains platform-only.
-- -----------------------------------------------------------------------------
create or replace function app_private.accessible_institution_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  -- Institution roles are pinned to their own active membership.
  select m.institution_id
  from public.institution_memberships m
  where m.user_id = auth.uid()
    and m.status = 'active'
    and app_private.current_role() is distinct from 'supervisor'::public.app_role
  union
  -- Supervisors receive explicitly granted institutions.
  select s.institution_id
  from public.supervisor_institution_access s
  where s.user_id = auth.uid()
    and app_private.current_role() = 'supervisor'::public.app_role
  union
  -- Supervisors also receive institutions they created. This is derived from
  -- created_by, never from a self-granted supervisor_institution_access row.
  select i.id
  from public.institutions i
  where i.created_by = auth.uid()
    and app_private.current_role() = 'supervisor'::public.app_role
$$;

comment on function app_private.accessible_institution_ids() is
  'Supervisor access: explicit supervisor_institution_access rows plus institutions.created_by. Non-supervisors: active memberships only.';

create or replace function app_private.can_access_institution(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_institution_id is not null
    and app_private.is_active_user()
    and exists (
      select 1
      from app_private.accessible_institution_ids() as accessible(value)
      where accessible.value = p_institution_id
    )
$$;

comment on function app_private.can_access_institution(uuid) is
  'Institution access check uses accessible_institution_ids(), including creator-derived supervisor access.';

create or replace function app_private.role_for_institution(p_institution_id uuid)
returns public.app_role
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when app_private.current_role() = 'supervisor'::public.app_role
      and (
        exists (
          select 1
          from public.supervisor_institution_access s
          where s.user_id = auth.uid()
            and s.institution_id = p_institution_id
        )
        or exists (
          select 1
          from public.institutions i
          where i.id = p_institution_id
            and i.created_by = auth.uid()
        )
      )
    then 'supervisor'::public.app_role
    else (
      select m.role
      from public.institution_memberships m
      where m.user_id = auth.uid()
        and m.institution_id = p_institution_id
        and m.status = 'active'
      limit 1
    )
  end
$$;

comment on function app_private.role_for_institution(uuid) is
  'Supervisor role for explicitly granted or creator-derived institutions; otherwise active membership role for the requested institution.';

-- -----------------------------------------------------------------------------
-- 3. Protect created_by and support creator lookup.
-- -----------------------------------------------------------------------------
create or replace function app_private.protect_institution_created_by()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if TG_OP = 'UPDATE' and OLD.created_by is distinct from NEW.created_by then
    raise exception 'institution creator is immutable' using errcode = '42501';
  end if;
  return NEW;
end;
$$;

create or replace trigger trg_protect_institution_created_by
before update on public.institutions
for each row execute function app_private.protect_institution_created_by();

create index if not exists institutions_created_by_idx
  on public.institutions (created_by);

-- -----------------------------------------------------------------------------
-- 4. Institution RLS: close direct insert; preserve director update permission.
-- -----------------------------------------------------------------------------
alter policy institutions_insert on public.institutions
  to authenticated
  with check (false);

alter policy institutions_update on public.institutions
  to authenticated
  using (
    app_private.is_active_user()
    and app_private.can_access_institution(id)
    and (
      app_private.has_permission('institutions.write', id)
      or app_private.has_permission('platform.institutions.write')
    )
  )
  with check (
    app_private.is_active_user()
    and app_private.can_access_institution(id)
    and (
      app_private.has_permission('institutions.write', id)
      or app_private.has_permission('platform.institutions.write')
    )
  );

revoke insert on public.institutions from authenticated, anon;

-- -----------------------------------------------------------------------------
-- 5. Preserve scoped seed authorization. The existing INSERT trigger
--    trg_institution_seed_defaults also initializes defaults; explicit calls
--    remain idempotent and safe.
-- -----------------------------------------------------------------------------
create or replace function app.seed_institution_defaults(p_institution_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare v_key text;
begin
  if not app_private.can_access_institution(p_institution_id)
     or not (
       app_private.has_permission('institutions.write', p_institution_id)
       or (
         app_private.current_role() = 'supervisor'::public.app_role
         and app_private.has_permission('platform.institutions.write')
       )
     ) then
    raise exception 'not authorized to seed this institution' using errcode = '42501';
  end if;

  foreach v_key in array array['hold', 'forearm', 'abs', 'navette']
  loop
    insert into public.test_definitions (institution_id, key, enabled, seconds)
    values (p_institution_id, v_key, true, v_key = 'hold')
    on conflict (institution_id, key) do nothing;
  end loop;

  insert into public.sur20_barmes (institution_id, gender, version, label, levels, warnings, active, archived)
  values
    (p_institution_id, 'male', 1, 'SUR20 homme — brouillon', '{}'::jsonb, '[]'::jsonb, false, false),
    (p_institution_id, 'female', 1, 'SUR20 femme — brouillon', '{}'::jsonb, '[]'::jsonb, false, false)
  on conflict (institution_id, gender, version) do nothing;
end;
$$;

comment on function app.seed_institution_defaults(uuid) is
  'Idempotent institution bootstrap. Requires can_access_institution and institution-scoped institutions.write or supervisor platform.institutions.write.';

-- -----------------------------------------------------------------------------
-- 6. Atomic institution creation RPC.
--    The INSERT fires existing institution triggers in the same transaction,
--    including trg_institution_seed_defaults when present on the hosted DB.
-- -----------------------------------------------------------------------------
create or replace function app.create_institution(
  p_code text,
  p_name_ar text,
  p_name_fr text default '',
  p_name_en text default ''
)
returns public.institutions
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_code text := upper(btrim(coalesce(p_code, '')));
  v_name_ar text := btrim(coalesce(p_name_ar, ''));
  v_name_fr text := btrim(coalesce(p_name_fr, ''));
  v_name_en text := btrim(coalesce(p_name_en, ''));
  v_institution public.institutions;
begin
  if v_actor is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  if app_private.current_role() is distinct from 'supervisor'::public.app_role
     or not app_private.is_active_user()
     or not app_private.has_permission('platform.institutions.write') then
    raise exception 'platform institution creation permission required' using errcode = '42501';
  end if;

  if v_code = '' or v_name_ar = '' then
    raise exception 'institution code and Arabic name are required' using errcode = '22023';
  end if;
  if v_code !~ '^[A-Z0-9][A-Z0-9._-]{1,39}$' then
    raise exception 'institution code format is invalid' using errcode = '22023';
  end if;
  if char_length(v_name_ar) > 120
     or char_length(v_name_fr) > 120
     or char_length(v_name_en) > 120 then
    raise exception 'institution name is too long' using errcode = '22001';
  end if;

  begin
    insert into public.institutions (code, name_ar, name_fr, name_en, created_by)
    values (v_code, v_name_ar, v_name_fr, v_name_en, v_actor)
    returning * into v_institution;
  exception
    when unique_violation then
      raise exception 'institution code already exists' using errcode = '23505';
  end;

  -- The hosted DB also has trg_institution_seed_defaults; this explicit call is
  -- idempotent and keeps the RPC self-sufficient when that trigger is absent.
  perform app.seed_institution_defaults(v_institution.id);

  return v_institution;
end;
$$;

comment on function app.create_institution(text, text, text, text) is
  'Atomic platform-supervisor institution creation. Creator access is derived from created_by; defaults are seeded idempotently in the same transaction.';

revoke all on function app.create_institution(text, text, text, text)
  from public, anon, authenticated;
grant execute on function app.create_institution(text, text, text, text)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 7. Supervisor grant/revoke hardening: institution scope required.
-- -----------------------------------------------------------------------------
create or replace function app.grant_supervisor_access(p_user_id uuid, p_institution_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if app_private.current_role() <> 'supervisor'::public.app_role
     or not app_private.has_permission('platform.users.write') then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if p_user_id is null or p_institution_id is null then
    raise exception 'user and institution are required' using errcode = '22023';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'self-grant is not allowed' using errcode = '42501';
  end if;
  if not app_private.can_access_institution(p_institution_id) then
    raise exception 'institution not found or out of scope' using errcode = '42501';
  end if;

  insert into public.supervisor_institution_access (user_id, institution_id, granted_by)
  values (p_user_id, p_institution_id, auth.uid())
  on conflict do nothing;
end;
$$;

create or replace function app.revoke_supervisor_access(p_user_id uuid, p_institution_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if app_private.current_role() <> 'supervisor'::public.app_role
     or not app_private.has_permission('platform.users.write') then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if p_user_id is null or p_institution_id is null then
    raise exception 'user and institution are required' using errcode = '22023';
  end if;
  if not app_private.can_access_institution(p_institution_id) then
    raise exception 'institution not found or out of scope' using errcode = '42501';
  end if;

  delete from public.supervisor_institution_access
  where user_id = p_user_id and institution_id = p_institution_id;
end;
$$;
-- END MIGRATION 0012_atomic_institution_creation.sql

-- BEGIN MIGRATION 0013_add_platform_owner_role.sql
-- Source: supabase/migrations/0013_add_platform_owner_role.sql
-- =============================================================================
-- Migration 0013 — Add the single Platform Owner role value.
-- Additive only. Run as its own migration so PostgreSQL commits the enum value
-- before migration 0014 references it.
-- =============================================================================

alter type public.app_role add value if not exists 'platform_owner';
-- END MIGRATION 0013_add_platform_owner_role.sql

-- BEGIN MIGRATION 0014_platform_owner_identity.sql
-- Source: supabase/migrations/0014_platform_owner_identity.sql
-- =============================================================================
-- Migration 0014 — Replace the user-facing Supervisor role with Platform Owner.
--
-- Owner identity is fixed to ayoubmalleh772@gmail.com. Existing supervisor
-- platform-role rows are cleared except for that account, which is migrated to
-- platform_owner. No institution, membership, student, result, attendance,
-- invitation, audit, notebook, or storage data is deleted.
--
-- The old enum value and internal authorization sentinel remain only as a
-- compatibility implementation detail for existing audited RPC/RLS functions.
-- app.my_context() exposes platform_owner to the application. No other account
-- can acquire platform-owner authority by changing a client-side role field.
-- =============================================================================

do $$
begin
  if not exists (
    select 1 from public.profiles
    where id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
      and lower(btrim(email)) = 'ayoubmalleh772@gmail.com'
  ) then
    raise exception 'Platform Owner profile ayoubmalleh772@gmail.com was not found; aborting without changes';
  end if;
end;
$$;

alter table public.profiles
  drop constraint if exists profiles_platform_role_check;

update public.profiles
set platform_role = null,
    updated_at = now()
where platform_role = 'supervisor'::public.app_role
  and not (id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
           and lower(btrim(email)) = 'ayoubmalleh772@gmail.com');

update public.profiles
set platform_role = 'platform_owner'::public.app_role,
    updated_at = now()
where id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
  and lower(btrim(email)) = 'ayoubmalleh772@gmail.com';

alter table public.profiles
  add constraint profiles_platform_role_check
  check (
    platform_role is null
    or (
      platform_role = 'platform_owner'::public.app_role
      and id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
      and lower(btrim(email)) = 'ayoubmalleh772@gmail.com'
    )
  );

alter table public.institution_memberships
  drop constraint if exists institution_memberships_no_supervisor_role;
alter table public.institution_memberships
  add constraint institution_memberships_no_platform_role
  check (role not in ('supervisor'::public.app_role, 'platform_owner'::public.app_role));

alter table public.invitations
  drop constraint if exists invitations_role_check;
alter table public.invitations
  add constraint invitations_role_check
  check (role not in ('supervisor'::public.app_role, 'platform_owner'::public.app_role));

-- Existing RLS and RPC functions use the historical enum sentinel internally.
-- Only the exact owner profile can resolve to that sentinel.
create or replace function app_private.current_role()
returns public.app_role
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p.platform_role = 'platform_owner'::public.app_role
      and p.id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
      and lower(btrim(p.email)) = 'ayoubmalleh772@gmail.com'
      then 'supervisor'::public.app_role
    else null::public.app_role
  end
  from public.profiles p
  where p.id = auth.uid()
$$;

-- Present the new role to clients while resolving permissions through the
-- existing, already-audited platform permission catalog.
create or replace function app.my_context()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_internal_role public.app_role := app_private.current_role();
  v_public_role public.app_role := case
    when v_internal_role = 'supervisor'::public.app_role
      then 'platform_owner'::public.app_role
    else v_internal_role
  end;
begin
  return jsonb_build_object(
    'user_id', auth.uid(),
    'role', v_public_role,
    'active', app_private.is_active_user(),
    'institution_ids', coalesce(
      (select jsonb_agg(x) from app_private.accessible_institution_ids() x), '[]'::jsonb
    ),
    'permissions', coalesce(
      (select to_jsonb(rp.permissions)
       from app_private.role_permissions rp
       where rp.role = v_internal_role),
      '[]'::jsonb
    )
  );
end;
$$;

grant execute on function app.my_context() to authenticated;

comment on column public.profiles.platform_role is
  'Only ayoubmalleh772@gmail.com may hold platform_owner. The former supervisor role is no longer assignable; legacy SQL authorization maps the owner to its internal compatibility sentinel.';


-- Explicit, auditable self-service scope for the single Platform Owner.
-- This does not grant access automatically: each institution must be selected.
-- granted_by is NULL because the access-table constraint intentionally forbids
-- a user from appearing as their own grantor.
create or replace function app.platform_owner_set_institution_access(
  p_institution_id uuid,
  p_granted boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if app_private.current_role() is distinct from 'supervisor'::public.app_role
     or not app_private.has_permission('platform.users.write') then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if p_institution_id is null or not exists (
    select 1 from public.institutions where id = p_institution_id
  ) then
    raise exception 'institution not found' using errcode = 'P0002';
  end if;

  if coalesce(p_granted, false) then
    insert into public.supervisor_institution_access (user_id, institution_id, granted_by)
    values (auth.uid(), p_institution_id, null)
    on conflict (user_id, institution_id) do nothing;
  else
    delete from public.supervisor_institution_access
    where user_id = auth.uid() and institution_id = p_institution_id;
  end if;
end;
$$;

revoke all on function app.platform_owner_set_institution_access(uuid, boolean) from public, anon;
grant execute on function app.platform_owner_set_institution_access(uuid, boolean) to authenticated;
comment on function app.platform_owner_set_institution_access(uuid, boolean) is
  'The single Platform Owner explicitly grants or revokes their own access to one institution; no institution-wide access is implicit.';
-- END MIGRATION 0014_platform_owner_identity.sql

-- BEGIN MIGRATION 0015_platform_owner_runtime_compatibility.sql
-- Source: supabase/migrations/0015_platform_owner_runtime_compatibility.sql
-- Migration 0015 — Complete Platform Owner runtime compatibility.
-- Additive upgrade for the already-existing hosted project. No table or user data
-- is deleted. Only the single Platform Owner identity may approve/reject members
-- or receive explicit institution-access grants.

create or replace function app_private.validate_membership_transition()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_is_platform_owner boolean;
begin
  if NEW.status = 'active' then
    if NEW.email_verified_at is null then
      raise exception 'membership cannot be activated without verified email identity' using errcode = '23514';
    end if;
    select exists (
      select 1 from public.profiles p
      where p.id = NEW.approved_by
        and p.platform_role = 'platform_owner'::public.app_role
        and p.id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
        and lower(btrim(p.email)) = 'ayoubmalleh772@gmail.com'
    ) into v_is_platform_owner;
    if not v_is_platform_owner then
      raise exception 'only the Platform Owner may approve a membership' using errcode = '42501';
    end if;
  end if;

  if NEW.status = 'rejected' then
    select exists (
      select 1 from public.profiles p
      where p.id = NEW.rejected_by
        and p.platform_role = 'platform_owner'::public.app_role
        and p.id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
        and lower(btrim(p.email)) = 'ayoubmalleh772@gmail.com'
    ) into v_is_platform_owner;
    if not v_is_platform_owner then
      raise exception 'only the Platform Owner may reject a membership' using errcode = '42501';
    end if;
  end if;
  return NEW;
end;
$$;

create or replace function app_private.validate_supervisor_access_role()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.profiles p
    where p.id = NEW.user_id
      and p.platform_role = 'platform_owner'::public.app_role
      and p.id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
      and lower(btrim(p.email)) = 'ayoubmalleh772@gmail.com'
  ) then
    raise exception 'institution access grants are reserved for the Platform Owner' using errcode = '23514';
  end if;
  return NEW;
end;
$$;

create or replace function app.cancel_invitation(p_invitation_id uuid, p_reason text default ''::text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inv public.invitations;
begin
  select * into v_inv from public.invitations where id = p_invitation_id;
  if not found or v_inv.status <> 'sent' then
    raise exception 'only a live invitation can be cancelled' using errcode = '42501';
  end if;
  if v_inv.institution_id is null
     or not app_private.can_access_institution(v_inv.institution_id)
     or not (
       (
         app_private.current_role() = 'supervisor'::public.app_role
         and app_private.has_permission('platform.invitations.write')
       )
       or app_private.has_permission('invitations.write', v_inv.institution_id)
     ) then
    raise exception 'not authorized to cancel invitations' using errcode = '42501';
  end if;
  update public.invitations
  set status = 'cancelled',
      cancelled_at = now(),
      token_hash = encode(extensions.digest(encode(extensions.gen_random_bytes(32),'hex'),'sha256'),'hex')
  where id = p_invitation_id;
  insert into public.invitation_events (invitation_id, event_type, actor_id, detail)
  values (p_invitation_id, 'cancelled', auth.uid(), jsonb_build_object('reason', p_reason));
end;
$$;

create or replace function app.resend_invitation(p_invitation_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inv public.invitations;
  v_token text;
begin
  select * into v_inv from public.invitations where id = p_invitation_id;
  if not found or v_inv.status <> 'sent' then
    raise exception 'only a live invitation can be resent' using errcode = '42501';
  end if;
  if v_inv.institution_id is null
     or not app_private.can_access_institution(v_inv.institution_id)
     or not (
       (
         app_private.current_role() = 'supervisor'::public.app_role
         and app_private.has_permission('platform.invitations.write')
       )
       or app_private.has_permission('invitations.write', v_inv.institution_id)
     ) then
    raise exception 'not authorized to resend invitations' using errcode = '42501';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  update public.invitations
  set token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
      expires_at = now() + interval '7 days',
      last_sent_at = now(),
      resend_count = resend_count + 1
  where id = p_invitation_id;
  insert into public.invitation_events (invitation_id, event_type, actor_id)
  values (p_invitation_id, 'resent', auth.uid());
  return v_token;
end;
$$;

comment on function app_private.validate_membership_transition() is
  'Only the single Platform Owner identity may approve or reject a membership; invited memberships remain pending until this decision.';
comment on function app_private.validate_supervisor_access_role() is
  'Only the single Platform Owner identity may receive explicit institution access grants.';
-- END MIGRATION 0015_platform_owner_runtime_compatibility.sql

-- BEGIN MIGRATION 0016_platform_owner_account_lifecycle.sql
-- Source: supabase/migrations/0016_platform_owner_account_lifecycle.sql
-- Migration 0016 — Platform Owner account lifecycle.
-- Additive only: preserves profile UUIDs and every historical FK reference.
-- A final deletion is an irreversible tombstone, not a destructive row delete.

alter table public.profiles
  add column if not exists account_status text not null default 'active',
  add column if not exists suspended_at timestamptz,
  add column if not exists suspended_by uuid references public.profiles(id) on delete set null,
  add column if not exists suspension_reason text,
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid references public.profiles(id) on delete set null,
  add column if not exists deletion_reason text;

do $constraint$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.profiles'::regclass
      and conname = 'profiles_account_status_check'
  ) then
    alter table public.profiles
      add constraint profiles_account_status_check
      check (account_status in ('active', 'suspended', 'deleted'));
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.profiles'::regclass
      and conname = 'profiles_account_lifecycle_consistency_check'
  ) then
    alter table public.profiles
      add constraint profiles_account_lifecycle_consistency_check
      check (
        (account_status = 'active' and suspended_at is null and deleted_at is null)
        or (account_status = 'suspended' and suspended_at is not null and deleted_at is null)
        or (account_status = 'deleted' and deleted_at is not null)
      );
  end if;
end;
$constraint$;

create index if not exists profiles_account_status_idx
  on public.profiles (account_status);

-- Redact profile PII from future audit snapshots. Historical audit rows remain
-- untouched; the account lifecycle event still records status/reason metadata.
create or replace function app_private.audit_payload(p_table text, p_data jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $function$
begin
  if p_data is null then return null; end if;
  case p_table
    when 'messages' then return p_data - 'body';
    when 'invitations' then return p_data - 'token_hash';
    when 'profiles' then return p_data - 'email' - 'phone' - 'full_name';
    else return p_data;
  end case;
end;
$function$;

-- Account status is part of the same central gate used by RLS and RPCs.
create or replace function app_private.is_active_user()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.account_status = 'active'
  )
  and (
    app_private.current_role() = 'supervisor'
    or exists (
      select 1 from public.institution_memberships m
      where m.user_id = auth.uid() and m.status = 'active'
    )
  )
$function$;

-- Only the fixed Platform Owner may suspend, restore or tombstone an account.
-- The profile row and UUID are deliberately retained to preserve all FK history,
-- audit references, results, attendance, sessions, messages and private notebooks.
create or replace function app.set_account_status(
  p_user_id uuid,
  p_status text,
  p_reason text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_target public.profiles;
  v_reason text := left(btrim(coalesce(p_reason, '')), 500);
begin
  if auth.uid() <> 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
     or app_private.current_role() is distinct from 'supervisor'::public.app_role
     or not exists (
       select 1 from public.profiles owner_profile
       where owner_profile.id = auth.uid()
         and owner_profile.platform_role = 'platform_owner'::public.app_role
         and lower(btrim(owner_profile.email)) = 'ayoubmalleh772@gmail.com'
     ) then
    raise exception 'only the Platform Owner may manage accounts' using errcode = '42501';
  end if;

  if p_user_id is null or p_user_id = auth.uid() then
    raise exception 'invalid target account' using errcode = '22023';
  end if;
  if p_status not in ('active', 'suspended', 'deleted') then
    raise exception 'invalid account status' using errcode = '22023';
  end if;

  select * into v_target
  from public.profiles
  where id = p_user_id
  for update;
  if not found then
    raise exception 'account not found' using errcode = 'P0002';
  end if;
  if v_target.id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
     or v_target.platform_role = 'platform_owner'::public.app_role then
    raise exception 'the Platform Owner account is protected' using errcode = '42501';
  end if;
  if v_target.account_status = 'deleted' and p_status <> 'deleted' then
    raise exception 'a deleted account cannot be restored' using errcode = '23514';
  end if;
  if p_status = 'active' and v_target.account_status <> 'suspended' then
    raise exception 'only a suspended account can be restored' using errcode = '23514';
  end if;
  if p_status = 'suspended' and v_target.account_status <> 'active' then
    raise exception 'only an active account can be suspended' using errcode = '23514';
  end if;

  update public.profiles
  set account_status = p_status,
      suspended_at = case when p_status = 'suspended' then now() else null end,
      suspended_by = case when p_status = 'suspended' then auth.uid() else null end,
      suspension_reason = case when p_status = 'suspended' then nullif(v_reason, '') else null end,
      deleted_at = case when p_status = 'deleted' then now() else deleted_at end,
      deleted_by = case when p_status = 'deleted' then auth.uid() else deleted_by end,
      deletion_reason = case when p_status = 'deleted' then nullif(v_reason, '') else deletion_reason end,
      email = case when p_status = 'deleted' then null else email end,
      full_name = case when p_status = 'deleted' then 'Deleted account' else full_name end,
      phone = case when p_status = 'deleted' then null else phone end,
      updated_at = now()
  where id = p_user_id;

  return jsonb_build_object(
    'user_id', p_user_id,
    'account_status', p_status,
    'changed_at', now(),
    'deleted_identity_retained', p_status = 'deleted'
  );
end;
$function$;

revoke all on function app.set_account_status(uuid, text, text) from public, anon;
grant execute on function app.set_account_status(uuid, text, text) to authenticated;

comment on column public.profiles.account_status is
  'Global account lifecycle gate: active, suspended or deleted. Deleted rows are tombstones retained for historical FK integrity.';
comment on function app.set_account_status(uuid, text, text) is
  'Platform Owner only. Suspends/restores or tombstones accounts without deleting profile UUIDs or historical institutional records.';
-- END MIGRATION 0016_platform_owner_account_lifecycle.sql

-- BEGIN MIGRATION 0017_platform_owner_institution_scope_repair.sql
-- Source: supabase/migrations/0017_platform_owner_institution_scope_repair.sql
-- Migration 0017 — Platform Owner institution scope repair (ADDITIVE, idempotent).
--
-- Purpose:
--   Ensure the fixed Platform Owner has explicit institution scope for legacy
--   institutions that are readable by RLS but missing from the owner-visible
--   access set because created_by is NULL and no explicit supervisor access row
--   exists. This fixes the reported empty institution selector without creating
--   memberships, without creating fake users, and without changing existing
--   institution ownership attribution.
--
-- Safety:
--   - Additive only: INSERTs only, no DELETE/UPDATE of business data.
--   - Idempotent: ON CONFLICT DO NOTHING.
--   - No table/column/policy/constraint deletion or recreation.
--   - Does not change the Platform Owner identity or role model.
--   - Does not grant access to non-owner identities.
--
-- IMPORTANT: Do not apply to the live Supabase project without explicit human
-- approval after preflight evidence review.

do $repair$
declare
  v_owner_id uuid := 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid;
  v_owner_email text := 'ayoubmalleh772@gmail.com';
begin
  -- Abort loudly if the fixed Platform Owner identity is not present/consistent.
  if not exists (
    select 1
    from public.profiles p
    where p.id = v_owner_id
      and lower(btrim(p.email)) = v_owner_email
      and p.platform_role = 'platform_owner'::public.app_role
  ) then
    raise exception 'Platform Owner identity is missing or inconsistent; aborting 0017 without changes';
  end if;

  -- Grant explicit access only for institutions that are currently unscoped for
  -- the Platform Owner by creator attribution. created_by IS NULL is the known
  -- legacy gap; created_by = owner is included as a harmless explicit-scope
  -- reinforcement for idempotent repair.
  insert into public.supervisor_institution_access (user_id, institution_id, granted_by)
  select v_owner_id, i.id, null
  from public.institutions i
  where (i.created_by is null or i.created_by = v_owner_id)
    and not exists (
      select 1
      from public.supervisor_institution_access s
      where s.user_id = v_owner_id
        and s.institution_id = i.id
    )
  on conflict (user_id, institution_id) do nothing;
end;
$repair$;
-- END MIGRATION 0017_platform_owner_institution_scope_repair.sql

-- BEGIN MIGRATION 0018_platform_owner_visibility_invitations.sql
-- Source: supabase/migrations/0018_platform_owner_visibility_invitations.sql
-- Migration 0018 — Platform Owner all-institution visibility and platform-wide invitations (ADDITIVE, idempotent).
--
-- Purpose:
--   1. Give the fixed Platform Owner read visibility over every institution in
--      the platform snapshot, without requiring explicit supervisor_institution_access
--      rows and without granting institutional write permissions.
--   2. Ensure platform-wide invitation listing remains available to the Platform Owner.
--   3. Reinforce owner-only approval/rejection RPC checks.
--
-- Safety:
--   - Additive only: CREATE OR REPLACE functions/policies; no DROP TABLE/COLUMN,
--     no DELETE/UPDATE of business data, no role/identity changes.
--   - Idempotent.
--   - Preserves the server-side split between can_access_institution (read scope)
--     and role_for_institution/has_permission (institutional mutation scope).
--   - Private coach notebook remains owner-only through existing RLS.

create or replace function app_private.accessible_institution_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  -- Institution roles are pinned to their own active membership.
  select m.institution_id
  from public.institution_memberships m
  where m.user_id = auth.uid()
    and m.status = 'active'
    and app_private.current_role() is distinct from 'supervisor'::public.app_role
  union
  -- Supervisors receive explicitly granted institutions.
  select s.institution_id
  from public.supervisor_institution_access s
  where s.user_id = auth.uid()
    and app_private.current_role() = 'supervisor'::public.app_role
  union
  -- The fixed Platform Owner has platform-wide READ visibility over all
  -- institutions. This does not grant role_for_institution/has_permission for
  -- institutions without an explicit supervisor_institution_access row.
  select i.id
  from public.institutions i
  where app_private.current_role() = 'supervisor'::public.app_role
    and exists (
      select 1
      from public.profiles p
      where p.id = auth.uid()
        and p.platform_role = 'platform_owner'::public.app_role
        and p.id = 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
        and lower(btrim(p.email)) = 'ayoubmalleh772@gmail.com'
    )
$$;

comment on function app_private.accessible_institution_ids() is
  'Institution roles: active membership institutions. Platform Owner: all institutions for read visibility, plus explicit grants for institutional mutation scope. Other supervisors: explicit grants only.';

-- Invitations: Platform Owner can read all invitations across all institutions.
drop policy if exists invitations_select on public.invitations;
create policy invitations_select on public.invitations for select to authenticated
using (
  app_private.is_active_user()
  and (
    app_private.current_role() = 'supervisor'
    or invited_by = auth.uid()
    or (app_private.can_access_institution(institution_id)
        and app_private.has_permission('invitations.write', institution_id))
  )
);

drop policy if exists invitation_events_select on public.invitation_events;
create policy invitation_events_select on public.invitation_events for select to authenticated
using (
  exists (
    select 1 from public.invitations i
    where i.id = public.invitation_events.invitation_id
      and (
        app_private.current_role() = 'supervisor'
        or i.invited_by = auth.uid()
        or (app_private.can_access_institution(i.institution_id)
            and app_private.has_permission('invitations.write', i.institution_id))
      )
  )
);

-- Reinforce owner-only approval/rejection. The trigger in 0015 already enforces
-- the exact Platform Owner identity; these RPCs remain explicit and idempotent.
create or replace function app.approve_membership(p_membership_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_mem public.institution_memberships;
begin
  if auth.uid() is distinct from 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
     or app_private.current_role() is distinct from 'supervisor'::public.app_role
     or not app_private.has_permission('platform.users.write')
     or not exists (
       select 1 from public.profiles p
       where p.id = auth.uid()
         and p.platform_role = 'platform_owner'::public.app_role
         and lower(btrim(p.email)) = 'ayoubmalleh772@gmail.com'
     ) then
    raise exception 'only the Platform Owner may approve membership' using errcode = '42501';
  end if;
  select * into v_mem from public.institution_memberships where id = p_membership_id;
  if not found or v_mem.status <> 'pending' then
    raise exception 'membership is not pending' using errcode = '42501';
  end if;
  if v_mem.email_verified_at is null then
    raise exception 'email identity is not verified' using errcode = '42501';
  end if;
  update public.institution_memberships
  set status = 'active', approved_by = auth.uid(), approved_at = now()
  where id = p_membership_id;
  insert into public.invitation_events (invitation_id, event_type, actor_id, detail)
  select i.id, 'approval_granted', auth.uid(), jsonb_build_object('membership_id', p_membership_id)
  from public.invitations i
  where i.email = (select email from public.profiles where id = v_mem.user_id)
    and i.institution_id = v_mem.institution_id
    and i.status = 'accepted';
end;
$$;

create or replace function app.reject_membership(p_membership_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_mem public.institution_memberships;
begin
  if auth.uid() is distinct from 'beb2a281-9927-4de3-a791-5d734efe84c4'::uuid
     or app_private.current_role() is distinct from 'supervisor'::public.app_role
     or not app_private.has_permission('platform.users.write')
     or not exists (
       select 1 from public.profiles p
       where p.id = auth.uid()
         and p.platform_role = 'platform_owner'::public.app_role
         and lower(btrim(p.email)) = 'ayoubmalleh772@gmail.com'
     ) then
    raise exception 'only the Platform Owner may reject membership' using errcode = '42501';
  end if;
  select * into v_mem from public.institution_memberships where id = p_membership_id;
  if not found or v_mem.status <> 'pending' then
    raise exception 'membership is not pending' using errcode = '42501';
  end if;
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'rejection reason is required' using errcode = '22023';
  end if;
  update public.institution_memberships
  set status = 'rejected', rejected_by = auth.uid(), rejected_at = now(), rejection_reason = btrim(p_reason)
  where id = p_membership_id;
  insert into public.invitation_events (invitation_id, event_type, actor_id, detail)
  select i.id, 'approval_rejected', auth.uid(), jsonb_build_object('membership_id', p_membership_id, 'reason', p_reason)
  from public.invitations i
  where i.email = (select email from public.profiles where id = v_mem.user_id)
    and i.institution_id = v_mem.institution_id
    and i.status = 'accepted';
end;
$$;

revoke all on function app.approve_membership(uuid) from public, anon;
grant execute on function app.approve_membership(uuid) to authenticated;
revoke all on function app.reject_membership(uuid, text) from public, anon;
grant execute on function app.reject_membership(uuid, text) to authenticated;
-- END MIGRATION 0018_platform_owner_visibility_invitations.sql

-- BEGIN MIGRATION 0019_add_maladie_absence_reason.sql
-- Source: supabase/migrations/0019_add_maladie_absence_reason.sql
-- 0019_add_maladie_absence_reason.sql
-- Migration 0019 — Add maladie absence reason (additive, local-only)
-- Additive migration (LOCAL ONLY — NOT EXECUTED on Supabase remote).
-- Purpose: add the new "maladie" absence reason required by owner decision 2026-11-27.
-- Safety:
--   - ADD VALUE IF NOT EXISTS is additive; no existing data is modified or deleted.
--   - Existing values (ordinary, permission, exempt, duty) remain valid.
--   - Legacy "ordinary" records remain readable and are NOT converted.
--   - No destructive SQL (no DROP/TRUNCATE/DELETE/RESET).
--   - This file was created locally and MUST NOT be executed on production/remote
--     without explicit owner authorization and a reviewed rollout plan.

BEGIN;

ALTER TYPE public.absence_reason ADD VALUE IF NOT EXISTS 'maladie';

COMMIT;
-- END MIGRATION 0019_add_maladie_absence_reason.sql

-- BEGIN MIGRATION 0020_platform_owner_hardening.sql
-- Source: supabase/migrations/0020_platform_owner_hardening.sql
-- Migration 0020: Platform Owner hardening and clean-install compatibility fixes
-- Forward-only, non-destructive. Preserves historical migrations and data.
--
-- PURPOSE
-- 1. Keep Platform Owner as the sole active platform-level identity.
-- 2. Harden direct RPC execution for invitation expiry.
-- 3. Provide a platform-owner-named audit RPC while preserving supervisor_audit.
-- 4. Enrich app.my_context() so institutional roles receive correct role/permissions
--    for Edge Function permission checks, without weakening RLS.

begin;

-- ---------------------------------------------------------------------------
-- expire_invitations: direct RPC must enforce platform authorization internally.
-- ---------------------------------------------------------------------------
create or replace function app.expire_invitations()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  if app_private.current_role() is distinct from 'supervisor'::public.app_role
     or not app_private.has_permission('platform.invitations.write') then
    raise exception 'platform invitation permission required' using errcode = '42501';
  end if;

  insert into public.invitation_events (invitation_id, event_type, detail)
  select i.id, 'expired', jsonb_build_object('expires_at', i.expires_at)
  from public.invitations i
  where i.status = 'sent' and i.expires_at <= now();

  update public.invitations set status = 'expired'
  where status = 'sent' and expires_at <= now();
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- ---------------------------------------------------------------------------
-- Platform Owner audit RPC. supervisor_audit is preserved for compatibility.
-- ---------------------------------------------------------------------------
create or replace function app.platform_owner_audit(p_institution_id uuid)
returns table(occurred_at timestamptz, action text, entity_type text, entity_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
begin
  return query select * from app.supervisor_audit(p_institution_id);
end;
$$;

grant execute on function app.platform_owner_audit(uuid) to authenticated;

comment on function app.platform_owner_audit(uuid) is
  'Platform-owner named compatibility wrapper. Delegates to app.supervisor_audit, which retains the historical internal sentinel name.';

-- ---------------------------------------------------------------------------
-- my_context: preserve platform owner behavior and expose institutional role/
-- permissions for active single/multi-institution members. RLS/RPCs remain the
-- authoritative per-institution enforcement.
-- ---------------------------------------------------------------------------
create or replace function app.my_context()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_internal_role public.app_role := app_private.current_role();
  v_public_role public.app_role := case
    when v_internal_role = 'supervisor'::public.app_role
      then 'platform_owner'::public.app_role
    else v_internal_role
  end;
  v_active boolean := app_private.is_active_user();
  v_memberships jsonb := '[]'::jsonb;
  v_role public.app_role := v_public_role;
  v_permissions jsonb := '[]'::jsonb;
begin
  if v_internal_role = 'supervisor'::public.app_role then
    v_permissions := coalesce(
      (select to_jsonb(rp.permissions)
       from app_private.role_permissions rp
       where rp.role = v_internal_role),
      '[]'::jsonb
    );
  elsif v_uid is not null then
    select coalesce(jsonb_agg(jsonb_build_object(
      'institution_id', m.institution_id,
      'role', m.role,
      'status', m.status
    )), '[]'::jsonb)
    into v_memberships
    from public.institution_memberships m
    where m.user_id = v_uid
      and m.status = 'active';

    if jsonb_array_length(v_memberships) = 1 then
      v_role := ((v_memberships->0)->>'role')::public.app_role;
    elsif jsonb_array_length(v_memberships) > 1 then
      v_role := null;
    end if;

    select coalesce(jsonb_agg(distinct perm), '[]'::jsonb)
    into v_permissions
    from (
      select jsonb_array_elements_text(to_jsonb(rp.permissions)) as perm
      from public.institution_memberships m
      join app_private.role_permissions rp on rp.role = m.role
      where m.user_id = v_uid
        and m.status = 'active'
    ) p;
  end if;

  return jsonb_build_object(
    'user_id', v_uid,
    'role', v_role,
    'active', v_active,
    'institution_ids', coalesce(
      (select jsonb_agg(x) from app_private.accessible_institution_ids() x), '[]'::jsonb
    ),
    'permissions', coalesce(v_permissions, '[]'::jsonb),
    'institution_roles', coalesce(v_memberships, '[]'::jsonb)
  );
end;
$$;

grant execute on function app.my_context() to authenticated;

commit;
-- END MIGRATION 0020_platform_owner_hardening.sql

-- =============================================================================
-- BEGIN MIGRATION 0021_remove_platform_owner_programs_write.sql
-- Source: supabase/migrations/0021_remove_platform_owner_programs_write.sql
-- =============================================================================
-- Migration 0021: Remove programs.write from Platform Owner (supervisor) role
-- Forward-only, non-destructive. Requires separate approval before applying to any hosted Supabase.
--
-- Decision: programs.write is exclusive to director and admin. Platform Owner retains
-- platform visibility/administration permissions but must not create/update/delete programs.
--
-- Safe to run multiple times.

begin;

update app_private.role_permissions
set permissions = array_remove(permissions, 'programs.write')
where role = 'supervisor'::public.app_role
  and permissions @> array['programs.write'];

commit;
-- END MIGRATION 0021_remove_platform_owner_programs_write.sql
-- =============================================================================
-- END OF MASTER_SETUP.sql
-- Generated locally for https://dnauaplmyccplqxfjzur.supabase.co
-- No remote Supabase operation has been performed.
-- =============================================================================
