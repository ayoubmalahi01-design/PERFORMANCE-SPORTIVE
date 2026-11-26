-- =============================================================================
-- PERFORMANCE SPORTIVE -- CONSOLIDATED SUPABASE PREPARATION (003)
-- =============================================================================
--
-- STATUS: LOCAL PREPARATION ONLY -- NOT EXECUTED.
--   * This file has NOT been run against Supabase, staging or production.
--   * No SQL, RPC, migration or DDL from this file has been executed by the
--     preparation agent. No external service was contacted.
--   * It is a reviewable deliverable for FUTURE MANUAL OWNER STAGING EXECUTION
--     only. A passing disposable-staging run, a diff report and EXPLICIT OWNER
--     APPROVAL are required before any production action. Nothing here
--     authorises a production deployment.
--
-- WHAT THIS FILE IS
--   A single, internally consistent consolidation of the local model
--   (database/supabase/schema.sql + migrations/001 + migrations/002), with the
--   audit findings remediated. It is ADDITIVE WITH RESPECT TO HISTORICAL SQL
--   FILES: no existing file is edited, replaced or deleted. Runtime objects
--   created by 001/002 that are known to be insecure or stacked are replaced
--   by name (DROP ... IF EXISTS first), never by editing the old files.
--
-- RELATIONSHIP TO PRIOR ARTIFACTS
--   * supabase/schema.sql                         historical baseline vocabulary.
--   * migrations/001_performance_sportive_additive.sql
--                                                 historical; insecure policies.
--   * migrations/002_role_model_sur20_features.sql historical; superseded by 003.
--   * migrations/002_STAGING_NOTES.md              still relevant as a test catalogue.
--   * sql-reviews/V5_*, V6_*                       different vocabulary; not applied.
--
-- SECURITY INVARIANTS ENFORCED HERE
--   1. RLS is enabled on every table; every policy is TO authenticated only.
--   2. All helpers are SECURITY DEFINER with search_path = public, pg_temp and
--      explicit REVOKE ... FROM public, anon / GRANT ... TO authenticated.
--   3. No implicit supervisor access: only supervisor_institution_access grants.
--   4. Coach may WRITE only hooper_entries and attendance; never coach_notes or
--      any other table. Coach UPDATE requires recorded_by = auth.uid().
--   5. No DELETE policies on history; CASCADE FKs are converted to RESTRICT.
--   6. One final audit immutability trigger (legacy stacked triggers dropped).
--   7. Exact BARÃˆME identity/version binding is immutable; no recomputation.
--   8. No public INSERT policy on institutions or profiles; bootstrap is gated.
--   9. Storage buckets are private; storage.objects policies are institution
--      scoped and TO authenticated only.
-- =============================================================================

begin;

create extension if not exists pgcrypto;

-- =============================================================================
-- 1. TABLES AND COLUMNS (idempotent; safe on base / 001 / 002 schemas)
-- =============================================================================

-- 1.1 institutions -------------------------------------------------------------
create table if not exists public.institutions (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  logo_url text,
  created_at timestamptz not null default now()
);
alter table public.institutions add column if not exists name_ar text;
alter table public.institutions add column if not exists name_fr text;
alter table public.institutions add column if not exists name_en text;
alter table public.institutions add column if not exists code text;
create unique index if not exists institutions_code_unique
  on public.institutions (code) where code is not null;

-- 1.2 profiles / accounts and explicit supervisor grants ----------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete restrict,
  institution_id uuid references public.institutions(id) on delete restrict,
  full_name text not null,
  role text not null check (role in ('supervisor','director','admin','manager','coach')),
  created_at timestamptz not null default now()
);
alter table public.profiles add column if not exists is_active boolean not null default true;

alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles
  add constraint profiles_role_check
  check (role in ('supervisor','director','admin','manager','coach'));

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'profiles_supervisor_no_implicit_institution'
      and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_supervisor_no_implicit_institution
      check (role <> 'supervisor' or institution_id is null) not valid;
  end if;
end $$;

create table if not exists public.supervisor_institution_access (
  user_id uuid not null references public.profiles(id) on delete restrict,
  institution_id uuid not null references public.institutions(id) on delete restrict,
  granted_by uuid references auth.users(id),
  granted_at timestamptz not null default now(),
  primary key (user_id, institution_id)
);
create index if not exists supervisor_institution_access_institution_idx
  on public.supervisor_institution_access (institution_id);

-- Gated bootstrap control: no policies; only SECURITY DEFINER / table owner.
create table if not exists public.ps_bootstrap_control (
  singleton boolean primary key default true check (singleton),
  bootstrap_enabled boolean not null default false,
  note text,
  updated_at timestamptz not null default now()
);
insert into public.ps_bootstrap_control (singleton, bootstrap_enabled, note)
values (true, false, 'Local staging only. Enable temporarily, bootstrap once, then disable.')
on conflict (singleton) do nothing;

-- 1.3 sections / classes ------------------------------------------------------
create table if not exists public.sections (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  name_ar text not null,
  name_fr text,
  name_en text,
  created_at timestamptz not null default now(),
  unique (institution_id, name_ar)
);
alter table public.sections add column if not exists archived boolean not null default false;
create index if not exists sections_institution_idx on public.sections (institution_id);

-- 1.4 training years ----------------------------------------------------------
create table if not exists public.training_years (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  label text not null,
  start_date date,
  end_date date,
  status text not null default 'draft'
    check (status in ('draft','active','closed','archived')),
  archived boolean not null default false,
  archived_at timestamptz,
  archived_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id),
  unique (institution_id, label)
);
create unique index if not exists training_years_label_ci_unique
  on public.training_years (institution_id, lower(label));
create unique index if not exists training_years_one_active_per_institution
  on public.training_years (institution_id) where status = 'active' and not archived;
create index if not exists training_years_institution_status_idx
  on public.training_years (institution_id, status);

-- 1.5 students ----------------------------------------------------------------
create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_code text not null,
  full_name text,
  birth_date date,
  group_name text,
  status text not null default 'active',
  created_at timestamptz not null default now(),
  unique (institution_id, student_code)
);
alter table public.students add column if not exists first_name_ar text;
alter table public.students add column if not exists last_name_ar text;
alter table public.students add column if not exists first_name_fr text;
alter table public.students add column if not exists last_name_fr text;
alter table public.students add column if not exists gender text;
alter table public.students add column if not exists section_id uuid references public.sections(id);
alter table public.students add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'students_gender_check') then
    alter table public.students add constraint students_gender_check
      check (gender in ('male','female') or gender is null);
  end if;
end $$;
create index if not exists students_section_idx on public.students (section_id);
create index if not exists students_training_year_idx on public.students (institution_id, training_year_id);

-- 1.6 physical test definitions ------------------------------------------------
create table if not exists public.tests (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  name text not null,
  unit text not null,
  protocol jsonb not null default '{}'::jsonb,
  scoring_table jsonb not null default '[]'::jsonb,
  active boolean not null default true
);
alter table public.tests add column if not exists test_key text;
alter table public.tests add column if not exists name_ar text;
alter table public.tests add column if not exists name_fr text;
alter table public.tests add column if not exists name_en text;
alter table public.tests add column if not exists duration_seconds integer;
alter table public.tests add column if not exists enabled boolean not null default true;
create unique index if not exists tests_institution_key_unique
  on public.tests (institution_id, test_key) where test_key is not null;

-- 1.7 BARÃˆME versions and legacy rows -----------------------------------------
create table if not exists public.barme_versions (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  gender text not null check (gender in ('male','female')),
  version integer not null,
  label text,
  active boolean not null default false,
  archived boolean not null default false,
  warnings jsonb not null default '[]'::jsonb,
  created_by uuid references auth.users(id),
  created_by_name text,
  created_at timestamptz not null default now(),
  activated_at timestamptz,
  unique (institution_id, gender, version)
);
alter table public.barme_versions add column if not exists system text;
alter table public.barme_versions add column if not exists replaced_version_id uuid references public.barme_versions(id) on delete set null;
alter table public.barme_versions add column if not exists validation_state text not null default 'pending';
alter table public.barme_versions add column if not exists validation_warnings jsonb not null default '[]'::jsonb;
alter table public.barme_versions add column if not exists validated_at timestamptz;
alter table public.barme_versions add column if not exists validated_by uuid references auth.users(id);
alter table public.barme_versions add column if not exists activated_by uuid references auth.users(id);
alter table public.barme_versions add column if not exists archived_at timestamptz;
alter table public.barme_versions add column if not exists archived_by uuid references auth.users(id);
create unique index if not exists barme_one_active_nonarchived_per_gender
  on public.barme_versions (institution_id, gender) where active and not archived;
create unique index if not exists sur20_barme_one_active_per_gender
  on public.barme_versions (institution_id, gender)
  where system = 'sur20' and active and not archived;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'barme_versions_system_check') then
    alter table public.barme_versions add constraint barme_versions_system_check
      check (system is null or system = 'sur20');
  end if;
  if not exists (select 1 from pg_constraint where conname = 'barme_versions_validation_state_check') then
    alter table public.barme_versions add constraint barme_versions_validation_state_check
      check (validation_state in ('pending','valid','invalid'));
  end if;
end $$;

create table if not exists public.barme_rows (
  id uuid primary key default gen_random_uuid(),
  barme_id uuid not null references public.barme_versions(id) on delete restrict,
  row_index integer not null,
  forearm numeric,
  navette numeric,
  hold numeric,
  abs numeric,
  assigned numeric,
  unique (barme_id, row_index)
);
create index if not exists barme_rows_barme_idx on public.barme_rows (barme_id);

-- 1.8 SUR20 0..20 levels (administrator-defined endpoints only) ---------------
create table if not exists public.sur20_barme_levels (
  id uuid primary key default gen_random_uuid(),
  barme_id uuid not null references public.barme_versions(id) on delete restrict,
  institution_id uuid not null references public.institutions(id) on delete restrict,
  gender text not null check (gender in ('male','female')),
  test_key text not null check (test_key in ('hold','forearm','abs','navette')),
  mark smallint not null check (mark between 0 and 20),
  expected_value numeric(10,3),
  unit text not null check (unit in ('reps60','seconds','paliers')),
  direction text not null check (direction in ('higher','lower')),
  is_endpoint_defined boolean not null default false,
  validation_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz,
  unique (barme_id, test_key, mark)
);
create index if not exists sur20_levels_barme_idx on public.sur20_barme_levels (barme_id);
create index if not exists sur20_levels_institution_gender_idx
  on public.sur20_barme_levels (institution_id, gender, test_key);

-- 1.9 results (exact version binding; identity immutable) ---------------------
create table if not exists public.test_results (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id uuid not null references public.students(id) on delete restrict,
  test_id uuid not null references public.tests(id),
  raw_value jsonb,
  converted_score numeric(5,2),
  scale_version_id uuid,
  recorded_by uuid not null references auth.users(id),
  recorded_at timestamptz not null default now()
);
alter table public.test_results add column if not exists result_date date;
alter table public.test_results add column if not exists test_key text;
alter table public.test_results add column if not exists raw_value_num numeric;
alter table public.test_results add column if not exists match_method text;
alter table public.test_results add column if not exists warning text;
alter table public.test_results add column if not exists barme_id uuid references public.barme_versions(id) on delete restrict;
alter table public.test_results add column if not exists barme_version integer;
alter table public.test_results add column if not exists barme_gender text;
alter table public.test_results add column if not exists excluded boolean not null default false;
alter table public.test_results add column if not exists navette jsonb;
alter table public.test_results add column if not exists recorded_by_name text;
alter table public.test_results add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.test_results add column if not exists barme_system text;
alter table public.test_results add column if not exists sur20_barme_id uuid references public.barme_versions(id) on delete restrict;
alter table public.test_results add column if not exists barme_unit text;
alter table public.test_results add column if not exists barme_direction text;
alter table public.test_results add column if not exists mark smallint;
alter table public.test_results add column if not exists shuttles numeric;
alter table public.test_results add column if not exists source text;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'test_results_barme_gender_check') then
    alter table public.test_results add constraint test_results_barme_gender_check
      check (barme_gender in ('male','female') or barme_gender is null);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'test_results_mark_check') then
    alter table public.test_results add constraint test_results_mark_check
      check (mark between 0 and 20 or mark is null);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'test_results_barme_system_check') then
    alter table public.test_results add constraint test_results_barme_system_check
      check (barme_system is null or barme_system = 'sur20');
  end if;
  if not exists (select 1 from pg_constraint where conname = 'test_results_sur20_binding_check') then
    alter table public.test_results add constraint test_results_sur20_binding_check
      check (
        barme_system is distinct from 'sur20'
        or (sur20_barme_id is not null and barme_version is not null
            and barme_gender in ('male','female'))
      );
  end if;
end $$;
create unique index if not exists test_results_student_test_date_unique
  on public.test_results (student_id, test_key, result_date)
  where test_key is not null and result_date is not null;
create index if not exists test_results_student_idx on public.test_results (student_id);
create index if not exists test_results_barme_idx on public.test_results (barme_id);
create index if not exists test_results_training_year_idx on public.test_results (institution_id, training_year_id);

-- 1.10 attendance / absences --------------------------------------------------
create table if not exists public.attendance (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id uuid not null references public.students(id) on delete restrict,
  attendance_date date not null,
  status text not null check (status in ('present','absent')),
  absence_reason text check (absence_reason in ('ordinary','permission','exempt','duty') or absence_reason is null),
  recorded_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  unique (student_id, attendance_date)
);
alter table public.attendance add column if not exists section_id uuid references public.sections(id);
alter table public.attendance add column if not exists coach_name text;
alter table public.attendance add column if not exists minutes_late integer not null default 0;
alter table public.attendance add column if not exists updated_at timestamptz;
alter table public.attendance add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.attendance drop constraint if exists attendance_status_check;
alter table public.attendance add constraint attendance_status_check
  check (status in ('present','absent','late'));
create index if not exists attendance_student_date_idx
  on public.attendance (student_id, attendance_date);
create index if not exists attendance_training_year_idx
  on public.attendance (institution_id, training_year_id);

-- 1.11 sessions ---------------------------------------------------------------
create table if not exists public.sessions (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  coach_id uuid not null references auth.users(id),
  started_at timestamptz not null,
  ended_at timestamptz,
  duration_minutes integer generated always as (
    case when ended_at is null then null
         else greatest(0, floor(extract(epoch from (ended_at - started_at))/60)::int) end
  ) stored
);
alter table public.sessions add column if not exists section_id uuid references public.sections(id);
alter table public.sessions add column if not exists coach_name text;
alter table public.sessions add column if not exists session_date date;
alter table public.sessions add column if not exists start_time time;
alter table public.sessions add column if not exists end_time time;
alter table public.sessions add column if not exists duration_min integer;
alter table public.sessions add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
create index if not exists sessions_institution_date_idx
  on public.sessions (institution_id, session_date);
create index if not exists sessions_training_year_idx
  on public.sessions (institution_id, training_year_id);

-- 1.12 Hooper -----------------------------------------------------------------
create table if not exists public.hooper_entries (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id uuid not null references public.students(id) on delete restrict,
  entry_date date not null,
  sleep smallint not null check (sleep between 1 and 7),
  fatigue smallint not null check (fatigue between 1 and 7),
  pain smallint not null check (pain between 1 and 7),
  stress smallint not null check (stress between 1 and 7),
  total smallint generated always as (sleep + fatigue + pain + stress) stored,
  classification text generated always as (
    case
      when (sleep + fatigue + pain + stress) between 4 and 7 then 'excellent'
      when (sleep + fatigue + pain + stress) between 8 and 15 then 'good'
      when (sleep + fatigue + pain + stress) between 16 and 19 then 'moderate'
      when (sleep + fatigue + pain + stress) between 20 and 23 then 'poor'
      else 'very_poor'
    end
  ) stored,
  recorded_by uuid references auth.users(id),
  recorded_at timestamptz not null default now(),
  unique (student_id, entry_date)
);
alter table public.hooper_entries add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
create index if not exists hooper_student_date_idx
  on public.hooper_entries (student_id, entry_date);
create index if not exists hooper_training_year_idx
  on public.hooper_entries (institution_id, training_year_id);

-- 1.13 measurements / BMI (no invented thresholds) ----------------------------
create table if not exists public.measurements (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id uuid not null references public.students(id) on delete restrict,
  measured_on date not null,
  weight_kg numeric(6,2) not null check (weight_kg > 0),
  height_cm numeric(6,2) not null check (height_cm > 0),
  bmi numeric(6,2) generated always as (
    round(weight_kg / power(height_cm / 100.0, 2), 2)
  ) stored,
  recorded_by uuid references auth.users(id),
  recorded_at timestamptz not null default now(),
  unique (student_id, measured_on)
);
alter table public.measurements add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
create index if not exists measurements_student_date_idx
  on public.measurements (student_id, measured_on);
create index if not exists measurements_training_year_idx
  on public.measurements (institution_id, training_year_id);

-- 1.14 conversations / messages / read state ---------------------------------
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  title text not null,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);
create table if not exists public.conversation_participants (
  conversation_id uuid not null references public.conversations(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  added_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);
create table if not exists public.conversation_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete restrict,
  institution_id uuid not null references public.institutions(id) on delete restrict,
  sender_id uuid not null references auth.users(id),
  sender_name text not null,
  body text not null,
  created_at timestamptz not null default now()
);
create table if not exists public.conversation_message_reads (
  message_id uuid not null references public.conversation_messages(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  read_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
create index if not exists conversation_messages_conversation_idx
  on public.conversation_messages (conversation_id, created_at);
create index if not exists conversation_participants_user_idx
  on public.conversation_participants (user_id);

-- 1.15 training programs (versioned + soft archive) ---------------------------
create table if not exists public.training_programs (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  section_id uuid references public.sections(id),
  title text not null,
  description text,
  file_name text not null,
  mime_type text not null check (mime_type in (
    'application/pdf',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
  )),
  size_bytes integer not null default 0 check (size_bytes >= 0 and size_bytes <= 8388608),
  storage_path text,
  data_url text,
  uploaded_by uuid not null references auth.users(id),
  uploaded_by_name text,
  uploaded_at timestamptz not null default now(),
  archived boolean not null default false
);
alter table public.training_programs add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.training_programs add column if not exists version integer not null default 1;
alter table public.training_programs add column if not exists previous_version_id uuid references public.training_programs(id) on delete set null;
alter table public.training_programs add column if not exists archived_at timestamptz;
alter table public.training_programs add column if not exists archived_by uuid references auth.users(id);
create index if not exists training_programs_institution_idx
  on public.training_programs (institution_id, uploaded_at desc);
create index if not exists training_programs_training_year_idx
  on public.training_programs (institution_id, training_year_id);
create unique index if not exists training_programs_title_version_unique
  on public.training_programs (institution_id, title, version);

-- 1.16 student notes, rehab notifications and preserved rehab history --------
create table if not exists public.student_notes (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id uuid not null references public.students(id) on delete restrict,
  body text not null,
  author_id uuid not null references auth.users(id),
  author_name text,
  created_at timestamptz not null default now()
);
alter table public.student_notes add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
create index if not exists student_notes_student_idx
  on public.student_notes (student_id, created_at desc);
create index if not exists student_notes_training_year_idx
  on public.student_notes (institution_id, training_year_id);

create table if not exists public.rehab_handled (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id uuid not null references public.students(id) on delete restrict,
  triggered_at date not null,
  handled_by uuid not null references auth.users(id),
  handled_at timestamptz not null default now(),
  unique (student_id, triggered_at)
);
alter table public.rehab_handled add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
create index if not exists rehab_handled_training_year_idx
  on public.rehab_handled (institution_id, training_year_id);

create table if not exists public.rehab_notifications (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id uuid not null references public.students(id) on delete restrict,
  trigger_attendance_id uuid references public.attendance(id) on delete restrict,
  status text not null default 'active' check (status in ('active','handled','expired')),
  remaining_sessions integer not null default 2 check (remaining_sessions between 0 and 2),
  handled_by uuid references auth.users(id),
  handled_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists rehab_notifications_student_idx
  on public.rehab_notifications (student_id, status);
create index if not exists rehab_notifications_institution_idx
  on public.rehab_notifications (institution_id, status);

create table if not exists public.rehab_history (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  student_id uuid not null references public.students(id) on delete restrict,
  notification_id uuid not null references public.rehab_notifications(id) on delete restrict,
  trigger_attendance_id uuid references public.attendance(id) on delete restrict,
  triggered_at date not null,
  final_session_count integer not null default 0 check (final_session_count between 0 and 2),
  handled_by uuid references auth.users(id),
  handled_at timestamptz,
  archived_at timestamptz not null default now(),
  unique (notification_id)
);
create index if not exists rehab_history_institution_idx
  on public.rehab_history (institution_id, archived_at desc);

-- 1.17 cancellations (immutable audit record) ---------------------------------
create table if not exists public.test_cancellations (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  training_year_id uuid not null references public.training_years(id) on delete restrict,
  test_key text not null check (test_key in ('hold','forearm','abs','navette')),
  reason text,
  cancelled_by uuid not null references auth.users(id),
  cancelled_by_name text,
  cancelled_at timestamptz not null default now(),
  unique (institution_id, training_year_id, test_key)
);
create index if not exists test_cancellations_institution_year_idx
  on public.test_cancellations (institution_id, training_year_id);

-- 1.18 coach_notes (private; owner may READ only in this consolidated model) --
create table if not exists public.coach_notes (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete restrict,
  title text,
  body text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 1.19 audit log (append-only) -------------------------------------------------
create table if not exists public.audit_log (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  actor_id uuid not null references auth.users(id),
  action text not null,
  entity_type text not null,
  entity_id uuid,
  old_value jsonb,
  new_value jsonb,
  reason text,
  created_at timestamptz not null default now()
);
create index if not exists audit_log_institution_created_idx
  on public.audit_log (institution_id, created_at desc);

-- 1.20 Convert every legacy ON DELETE CASCADE in public to RESTRICT -----------
-- Historical rows must never disappear because a parent was deleted. This
-- repairs FK definitions introduced by the base schema and by 001/002 without
-- editing or deleting those files.
do $$
declare
  r record;
begin
  for r in
    select c.conrelid::regclass as tbl, c.conname as con, pg_get_constraintdef(c.oid) as def
    from pg_constraint c
    join pg_class t on t.oid = c.conrelid
    join pg_namespace n on n.oid = t.relnamespace
    where c.contype = 'f'
      and c.confdeltype = 'c'
      and n.nspname = 'public'
      and t.relname = any (array[
        'institutions','profiles','supervisor_institution_access','sections',
        'training_years','students','tests','barme_versions','barme_rows',
        'sur20_barme_levels','test_results','attendance','sessions',
        'hooper_entries','measurements','conversations','conversation_participants',
        'conversation_messages','conversation_message_reads','training_programs',
        'student_notes','rehab_handled','rehab_notifications','rehab_history',
        'test_cancellations','coach_notes','audit_log'
      ])
  loop
    execute format('alter table %s drop constraint %I', r.tbl, r.con);
    execute format(
      'alter table %s add constraint %I %s on delete restrict',
      r.tbl, r.con, replace(r.def, ' ON DELETE CASCADE', '')
    );
  end loop;
end $$;

-- =============================================================================
-- 2. TRUSTED HELPERS (auth.uid() based, pinned search_path, explicit grants)
-- =============================================================================

create or replace function public.ps_current_role()
returns text language sql stable security definer set search_path = public, pg_temp
as $$ select role from public.profiles where id = auth.uid() $$;

create or replace function public.ps_institution_id()
returns uuid language sql stable security definer set search_path = public, pg_temp
as $$ select institution_id from public.profiles where id = auth.uid() $$;

create or replace function public.ps_is_platform_supervisor()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() = 'supervisor', false) $$;

create or replace function public.ps_is_institution_role()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() in ('director','admin','manager','coach'), false) $$;

create or replace function public.ps_is_coach()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() = 'coach', false) $$;

-- Ordinary institutional data writes. Coach and supervisor are excluded.
create or replace function public.ps_is_data_admin_role()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() in ('director','admin','manager'), false) $$;

-- Director-only powers. Manager is deliberately NOT granted these powers.
create or replace function public.ps_can_manage_institutions()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() = 'director', false) $$;

create or replace function public.ps_can_write_years()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() = 'director', false) $$;

create or replace function public.ps_can_cancel_tests()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() = 'director', false) $$;

create or replace function public.ps_can_bulk_write()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() in ('director','admin','manager'), false) $$;

create or replace function public.ps_has_explicit_institution_access(target uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select target is not null and exists (
    select 1 from public.supervisor_institution_access a
    where a.user_id = auth.uid() and a.institution_id = target
  )
$$;

-- No implicit supervisor access: a supervisor needs an explicit grant row.
create or replace function public.ps_can_access_institution(target uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select (public.ps_is_institution_role() and target is not null and target = public.ps_institution_id())
      or (public.ps_is_platform_supervisor() and public.ps_has_explicit_institution_access(target))
$$;

create or replace function public.ps_is_conversation_participant(target uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.conversation_participants p
    where p.conversation_id = target and p.user_id = auth.uid()
  )
$$;

create or replace function public.ps_can_manage_conversation(target uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.conversations c
    where c.id = target and c.created_by = auth.uid()
      and c.institution_id = public.ps_institution_id()
  )
$$;

create or replace function public.ps_is_message_participant(target uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.conversation_messages m
    join public.conversation_participants p on p.conversation_id = m.conversation_id
    where m.id = target and p.user_id = auth.uid()
  )
$$;

create or replace function public.ps_try_numeric(value text)
returns numeric language plpgsql immutable security definer set search_path = public, pg_temp
as $$
begin
  if value is null then return null; end if;
  return value::numeric;
exception when others then
  return null;
end $$;

-- Safe extraction of the institution id from a storage object path of the form
-- <institution_uuid>/<filename>. Invalid paths return NULL and match no policy.
create or replace function public.ps_path_institution_id(p_name text)
returns uuid language plpgsql immutable security definer set search_path = public, pg_temp
as $$
declare
  v uuid;
begin
  begin
    v := nullif(split_part(coalesce(p_name, ''), '/', 1), '')::uuid;
  exception when others then
    return null;
  end;
  return v;
end $$;

revoke all on function public.ps_current_role() from public, anon;
revoke all on function public.ps_institution_id() from public, anon;
revoke all on function public.ps_is_platform_supervisor() from public, anon;
revoke all on function public.ps_is_institution_role() from public, anon;
revoke all on function public.ps_is_coach() from public, anon;
revoke all on function public.ps_is_data_admin_role() from public, anon;
revoke all on function public.ps_can_manage_institutions() from public, anon;
revoke all on function public.ps_can_write_years() from public, anon;
revoke all on function public.ps_can_cancel_tests() from public, anon;
revoke all on function public.ps_can_bulk_write() from public, anon;
revoke all on function public.ps_has_explicit_institution_access(uuid) from public, anon;
revoke all on function public.ps_can_access_institution(uuid) from public, anon;
revoke all on function public.ps_is_conversation_participant(uuid) from public, anon;
revoke all on function public.ps_can_manage_conversation(uuid) from public, anon;
revoke all on function public.ps_is_message_participant(uuid) from public, anon;
revoke all on function public.ps_try_numeric(text) from public, anon;
revoke all on function public.ps_path_institution_id(text) from public, anon;

grant execute on function public.ps_current_role() to authenticated;
grant execute on function public.ps_institution_id() to authenticated;
grant execute on function public.ps_is_platform_supervisor() to authenticated;
grant execute on function public.ps_is_institution_role() to authenticated;
grant execute on function public.ps_is_coach() to authenticated;
grant execute on function public.ps_is_data_admin_role() to authenticated;
grant execute on function public.ps_can_manage_institutions() to authenticated;
grant execute on function public.ps_can_write_years() to authenticated;
grant execute on function public.ps_can_cancel_tests() to authenticated;
grant execute on function public.ps_can_bulk_write() to authenticated;
grant execute on function public.ps_has_explicit_institution_access(uuid) to authenticated;
grant execute on function public.ps_can_access_institution(uuid) to authenticated;
grant execute on function public.ps_is_conversation_participant(uuid) to authenticated;
grant execute on function public.ps_can_manage_conversation(uuid) to authenticated;
grant execute on function public.ps_is_message_participant(uuid) to authenticated;
grant execute on function public.ps_try_numeric(text) to authenticated;
grant execute on function public.ps_path_institution_id(text) to authenticated;

-- =============================================================================
-- 3. SERVER-SIDE VALIDATION FUNCTIONS AND TRIGGERS
-- =============================================================================

-- 3.1 training-year lifecycle: archive/close, never delete --------------------
create or replace function public.ps_training_year_lifecycle()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if new.start_date is not null and new.end_date is not null and new.end_date < new.start_date then
    raise exception 'training year end_date precedes start_date';
  end if;
  if new.archived then
    new.status := 'archived';
    new.archived_at := coalesce(new.archived_at, now());
    new.archived_by := coalesce(new.archived_by, auth.uid());
  elsif new.status = 'archived' then
    raise exception 'status archived requires archived = true';
  end if;
  if tg_op = 'UPDATE' and old.archived and not new.archived then
    raise exception 'archived training years cannot be re-opened; create a new year';
  end if;
  return new;
end $$;

-- 3.2 institution AND training-year ownership validation ----------------------
-- Attached to every dated institutional table. RLS alone does not prove that a
-- supplied training_year_id belongs to the same institution, so this SECURITY
-- DEFINER trigger is the enforcement layer.
create or replace function public.ps_validate_institution_year_scope()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_institution uuid;
  v_archived boolean;
  v_status text;
begin
  if not public.ps_is_institution_role() then
    raise exception 'only institution roles may write institutional records';
  end if;
  if new.institution_id is distinct from public.ps_institution_id() then
    raise exception 'institution mismatch on institutional write';
  end if;

  if new.training_year_id is not null then
    select y.institution_id, y.archived, y.status
      into v_institution, v_archived, v_status
      from public.training_years y where y.id = new.training_year_id;
    if not found then
      raise exception 'training_year_id does not exist';
    end if;
    if v_institution is distinct from new.institution_id then
      raise exception 'training year belongs to a different institution';
    end if;
    if tg_op = 'INSERT' and v_archived then
      raise exception 'cannot attach new rows to an archived training year';
    end if;
    if tg_op = 'UPDATE' and v_archived
       and old.training_year_id is distinct from new.training_year_id then
      raise exception 'cannot move a row to an archived training year';
    end if;
    if tg_op = 'INSERT' and coalesce(v_status, '') = 'closed' then
      raise exception 'cannot attach new rows to a closed training year';
    end if;
  end if;
  return new;
end $$;

-- 3.3 coach write exceptions: ownership + student scope + recorded_by --------
create or replace function public.ps_validate_owned_student_write()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if not public.ps_is_institution_role() then
    raise exception 'only institution roles may write student-scoped records';
  end if;
  if new.institution_id is distinct from public.ps_institution_id() then
    raise exception 'institution mismatch on student-scoped write';
  end if;
  if not exists (
    select 1 from public.students s
    where s.id = new.student_id and s.institution_id = new.institution_id
  ) then
    raise exception 'student does not belong to the record institution';
  end if;

  if tg_op = 'INSERT' then
    if new.recorded_by is distinct from auth.uid() then
      raise exception 'recorded_by must be the authenticated user';
    end if;
  else
    if new.recorded_by is distinct from old.recorded_by then
      raise exception 'recorded_by is immutable; original recorder must be preserved';
    end if;
    if new.student_id is distinct from old.student_id then
      raise exception 'student_id is immutable on attendance and Hooper rows';
    end if;
  end if;
  return new;
end $$;

-- 3.4 SUR20 endpoint and activation guards ------------------------------------
create or replace function public.ps_validate_sur20_level()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_gender text;
  v_institution uuid;
begin
  new.unit := case
    when new.test_key = 'hold' and new.gender = 'female' then 'seconds'
    when new.test_key = 'hold' then 'reps60'
    when new.test_key in ('forearm','abs') then 'reps60'
    when new.test_key = 'navette' then 'paliers'
  end;
  new.direction := case
    when new.test_key = 'hold' and new.gender = 'female' then 'lower'
    else 'higher'
  end;
  new.is_endpoint_defined := new.expected_value is not null;
  new.updated_at := now();

  if new.expected_value is not null then
    if new.expected_value < 0 then
      raise exception 'SUR20 endpoint cannot be negative';
    end if;
    if new.unit = 'seconds' and new.expected_value = 0 then
      raise exception 'time-based SUR20 endpoint must be greater than zero';
    end if;
    if new.unit in ('reps60','paliers') and new.expected_value <> trunc(new.expected_value) then
      raise exception 'repetition/Palier SUR20 endpoints must be whole numbers';
    end if;
  end if;

  select v.gender, v.institution_id into v_gender, v_institution
  from public.barme_versions v where v.id = new.barme_id;
  if not found then
    raise exception 'SUR20 level parent version not found';
  end if;
  if v_gender is distinct from new.gender then
    raise exception 'SUR20 level gender differs from parent version';
  end if;
  if v_institution is distinct from new.institution_id then
    raise exception 'SUR20 level institution differs from parent version';
  end if;
  return new;
end $$;

create or replace function public.ps_sur20_activation_guard()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_rows integer;
  v_blank integer;
begin
  if new.system is distinct from 'sur20' then
    return new;
  end if;
  if new.active and new.archived then
    raise exception 'an active SUR20 version cannot be archived';
  end if;
  select count(*), count(*) filter (where expected_value is null)
    into v_rows, v_blank
    from public.sur20_barme_levels l where l.barme_id = new.id;
  if v_rows = 84 and v_blank = 0 then
    new.validation_state := 'valid';
    new.validation_warnings := '[]'::jsonb;
    new.validated_at := coalesce(new.validated_at, now());
    new.activated_by := coalesce(new.activated_by, case when new.active then auth.uid() else null end);
  else
    new.validation_warnings := jsonb_build_array(
      'incomplete_sur20_endpoints', jsonb_build_object('rows', v_rows, 'blank', v_blank)
    );
    if new.active then
      raise exception 'SUR20 version is incomplete: % rows, % blank endpoints', v_rows, v_blank;
    end if;
    new.validation_state := 'invalid';
  end if;
  return new;
end $$;

-- 3.5 results: identity/version binding is immutable; no recomputation --------
create or replace function public.ps_results_binding_immutable()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if new.student_id is distinct from old.student_id
     or new.test_key is distinct from old.test_key
     or new.result_date is distinct from old.result_date
     or new.barme_id is distinct from old.barme_id
     or new.sur20_barme_id is distinct from old.sur20_barme_id
     or new.barme_version is distinct from old.barme_version
     or new.barme_gender is distinct from old.barme_gender
     or new.barme_system is distinct from old.barme_system
     or new.training_year_id is distinct from old.training_year_id then
    raise exception 'result identity/version binding is immutable; add a new dated result instead';
  end if;
  return new;
end $$;

-- 3.6 cancellations: director-only and year-owned -----------------------------
create or replace function public.ps_validate_cancellation_scope()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_institution uuid;
begin
  select y.institution_id into v_institution
  from public.training_years y where y.id = new.training_year_id;
  if not found or v_institution is distinct from new.institution_id then
    raise exception 'cancellation training year is invalid for this institution';
  end if;
  if new.institution_id is distinct from public.ps_institution_id() then
    raise exception 'cancellation institution mismatch';
  end if;
  if not public.ps_can_cancel_tests() then
    raise exception 'only a director may cancel an official test';
  end if;
  new.cancelled_by := auth.uid();
  return new;
end $$;

create or replace function public.ps_audit_cancellation()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  insert into public.audit_log
    (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
  values
    (new.institution_id, auth.uid(), 'cancel_test', 'test_cancellation', new.id,
     to_jsonb(new), coalesce(new.reason, 'director test cancellation'));
  return new;
end $$;

-- 3.7 supervisor grants must target a NULL-institution supervisor -------------
create or replace function public.ps_validate_supervisor_grant()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_role text;
  v_institution uuid;
begin
  select p.role, p.institution_id into v_role, v_institution
  from public.profiles p where p.id = new.user_id;
  if coalesce(v_role, '') <> 'supervisor' then
    raise exception 'explicit institution access may only be granted to a supervisor';
  end if;
  if v_institution is not null then
    raise exception 'supervisor must have NULL institution_id before an explicit grant';
  end if;
  return new;
end $$;

-- 3.8 rehab archive preserves a real historical session count -----------------
create or replace function public.ps_archive_rehab_notification()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if tg_op <> 'UPDATE' or new.status = old.status
     or new.status not in ('handled','expired') then
    return new;
  end if;
  insert into public.rehab_history (
    institution_id, student_id, notification_id, trigger_attendance_id,
    triggered_at, final_session_count, handled_by, handled_at
  ) values (
    new.institution_id, new.student_id, new.id, new.trigger_attendance_id,
    new.created_at::date,
    greatest(0, least(2, 2 - coalesce(new.remaining_sessions, 0))),
    new.handled_by, new.handled_at
  )
  on conflict (notification_id) do nothing;
  return new;
end $$;

-- 3.9 soft archive metadata for training programs -----------------------------
create or replace function public.ps_program_archive_metadata()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if new.archived and old.archived is distinct from true then
    new.archived_at := coalesce(new.archived_at, now());
    new.archived_by := coalesce(new.archived_by, auth.uid());
  end if;
  if tg_op = 'UPDATE' and old.archived and not new.archived then
    raise exception 'archived training programs cannot be re-activated; create a new version';
  end if;
  return new;
end $$;

-- 3.10 generic history deletion guard ----------------------------------------
create or replace function public.ps_history_no_delete()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  raise exception '% is historical and cannot be deleted', tg_table_name;
end $$;

revoke all on function public.ps_training_year_lifecycle() from public, anon;
revoke all on function public.ps_validate_institution_year_scope() from public, anon;
revoke all on function public.ps_validate_owned_student_write() from public, anon;
revoke all on function public.ps_validate_sur20_level() from public, anon;
revoke all on function public.ps_sur20_activation_guard() from public, anon;
revoke all on function public.ps_results_binding_immutable() from public, anon;
revoke all on function public.ps_validate_cancellation_scope() from public, anon;
revoke all on function public.ps_audit_cancellation() from public, anon;
revoke all on function public.ps_validate_supervisor_grant() from public, anon;
revoke all on function public.ps_archive_rehab_notification() from public, anon;
revoke all on function public.ps_program_archive_metadata() from public, anon;
revoke all on function public.ps_history_no_delete() from public, anon;

grant execute on function public.ps_training_year_lifecycle() to authenticated;
grant execute on function public.ps_validate_institution_year_scope() to authenticated;
grant execute on function public.ps_validate_owned_student_write() to authenticated;
grant execute on function public.ps_validate_sur20_level() to authenticated;
grant execute on function public.ps_sur20_activation_guard() to authenticated;
grant execute on function public.ps_results_binding_immutable() to authenticated;
grant execute on function public.ps_validate_cancellation_scope() to authenticated;
grant execute on function public.ps_audit_cancellation() to authenticated;
grant execute on function public.ps_validate_supervisor_grant() to authenticated;
grant execute on function public.ps_archive_rehab_notification() to authenticated;
grant execute on function public.ps_program_archive_metadata() to authenticated;
grant execute on function public.ps_history_no_delete() to authenticated;

-- 3.11 trigger installation (DROP first in every case: never stack) -----------
drop trigger if exists ps_ty_lifecycle_trg on public.training_years;
create trigger ps_ty_lifecycle_trg
  before insert or update on public.training_years
  for each row execute function public.ps_training_year_lifecycle();

drop trigger if exists ps_ty_scope_students on public.students;
create trigger ps_ty_scope_students before insert or update on public.students
  for each row execute function public.ps_validate_institution_year_scope();
drop trigger if exists ps_ty_scope_test_results on public.test_results;
create trigger ps_ty_scope_test_results before insert or update on public.test_results
  for each row execute function public.ps_validate_institution_year_scope();
drop trigger if exists ps_ty_scope_attendance on public.attendance;
create trigger ps_ty_scope_attendance before insert or update on public.attendance
  for each row execute function public.ps_validate_institution_year_scope();
drop trigger if exists ps_ty_scope_sessions on public.sessions;
create trigger ps_ty_scope_sessions before insert or update on public.sessions
  for each row execute function public.ps_validate_institution_year_scope();
drop trigger if exists ps_ty_scope_hooper on public.hooper_entries;
create trigger ps_ty_scope_hooper before insert or update on public.hooper_entries
  for each row execute function public.ps_validate_institution_year_scope();
drop trigger if exists ps_ty_scope_measurements on public.measurements;
create trigger ps_ty_scope_measurements before insert or update on public.measurements
  for each row execute function public.ps_validate_institution_year_scope();
drop trigger if exists ps_ty_scope_student_notes on public.student_notes;
create trigger ps_ty_scope_student_notes before insert or update on public.student_notes
  for each row execute function public.ps_validate_institution_year_scope();
drop trigger if exists ps_ty_scope_rehab_handled on public.rehab_handled;
create trigger ps_ty_scope_rehab_handled before insert or update on public.rehab_handled
  for each row execute function public.ps_validate_institution_year_scope();
drop trigger if exists ps_ty_scope_training_programs on public.training_programs;
create trigger ps_ty_scope_training_programs before insert or update on public.training_programs
  for each row execute function public.ps_validate_institution_year_scope();

drop trigger if exists ps_owned_write_hooper on public.hooper_entries;
create trigger ps_owned_write_hooper before insert or update on public.hooper_entries
  for each row execute function public.ps_validate_owned_student_write();
drop trigger if exists ps_owned_write_attendance on public.attendance;
create trigger ps_owned_write_attendance before insert or update on public.attendance
  for each row execute function public.ps_validate_owned_student_write();

drop trigger if exists ps_sur20_level_validate_trg on public.sur20_barme_levels;
create trigger ps_sur20_level_validate_trg
  before insert or update on public.sur20_barme_levels
  for each row execute function public.ps_validate_sur20_level();

drop trigger if exists ps_sur20_activation_guard_trg on public.barme_versions;
create trigger ps_sur20_activation_guard_trg
  before insert or update on public.barme_versions
  for each row execute function public.ps_sur20_activation_guard();

drop trigger if exists ps_results_binding_immutable_trg on public.test_results;
create trigger ps_results_binding_immutable_trg
  before update on public.test_results
  for each row execute function public.ps_results_binding_immutable();

drop trigger if exists ps_cancellation_scope_trg on public.test_cancellations;
create trigger ps_cancellation_scope_trg
  before insert or update on public.test_cancellations
  for each row execute function public.ps_validate_cancellation_scope();
drop trigger if exists ps_cancellation_audit_trg on public.test_cancellations;
create trigger ps_cancellation_audit_trg
  after insert on public.test_cancellations
  for each row execute function public.ps_audit_cancellation();

drop trigger if exists ps_supervisor_grant_scope on public.supervisor_institution_access;
create trigger ps_supervisor_grant_scope
  before insert or update on public.supervisor_institution_access
  for each row execute function public.ps_validate_supervisor_grant();

drop trigger if exists ps_rehab_archive_trg on public.rehab_notifications;
create trigger ps_rehab_archive_trg
  after update on public.rehab_notifications
  for each row execute function public.ps_archive_rehab_notification();

drop trigger if exists ps_program_archive_trg on public.training_programs;
create trigger ps_program_archive_trg
  before insert or update on public.training_programs
  for each row execute function public.ps_program_archive_metadata();

-- No-delete guards on historical tables (soft archive / cancellation instead).
drop trigger if exists ps_no_delete_test_results on public.test_results;
create trigger ps_no_delete_test_results before delete on public.test_results
  for each row execute function public.ps_history_no_delete();
drop trigger if exists ps_no_delete_barme_versions on public.barme_versions;
create trigger ps_no_delete_barme_versions before delete on public.barme_versions
  for each row execute function public.ps_history_no_delete();
drop trigger if exists ps_no_delete_barme_rows on public.barme_rows;
create trigger ps_no_delete_barme_rows before delete on public.barme_rows
  for each row execute function public.ps_history_no_delete();
drop trigger if exists ps_no_delete_sur20_levels on public.sur20_barme_levels;
create trigger ps_no_delete_sur20_levels before delete on public.sur20_barme_levels
  for each row execute function public.ps_history_no_delete();
drop trigger if exists ps_no_delete_cancellations on public.test_cancellations;
create trigger ps_no_delete_cancellations before delete on public.test_cancellations
  for each row execute function public.ps_history_no_delete();
drop trigger if exists ps_no_delete_training_years on public.training_years;
create trigger ps_no_delete_training_years before delete on public.training_years
  for each row execute function public.ps_history_no_delete();
drop trigger if exists ps_no_delete_rehab_history on public.rehab_history;
create trigger ps_no_delete_rehab_history before delete on public.rehab_history
  for each row execute function public.ps_history_no_delete();
drop trigger if exists ps_no_delete_training_programs on public.training_programs;
create trigger ps_no_delete_training_programs before delete on public.training_programs
  for each row execute function public.ps_history_no_delete();
drop trigger if exists ps_no_delete_attendance on public.attendance;
create trigger ps_no_delete_attendance before delete on public.attendance
  for each row execute function public.ps_history_no_delete();
drop trigger if exists ps_no_delete_hooper on public.hooper_entries;
create trigger ps_no_delete_hooper before delete on public.hooper_entries
  for each row execute function public.ps_history_no_delete();

-- =============================================================================
-- 4. ROW LEVEL SECURITY -- every table, authenticated only, no DELETE policies
-- =============================================================================

alter table public.institutions                  enable row level security;
alter table public.profiles                      enable row level security;
alter table public.supervisor_institution_access enable row level security;
alter table public.ps_bootstrap_control          enable row level security;
alter table public.sections                      enable row level security;
alter table public.training_years                enable row level security;
alter table public.students                      enable row level security;
alter table public.tests                         enable row level security;
alter table public.barme_versions                enable row level security;
alter table public.barme_rows                    enable row level security;
alter table public.sur20_barme_levels            enable row level security;
alter table public.test_results                  enable row level security;
alter table public.attendance                    enable row level security;
alter table public.sessions                      enable row level security;
alter table public.hooper_entries                enable row level security;
alter table public.measurements                  enable row level security;
alter table public.conversations                 enable row level security;
alter table public.conversation_participants     enable row level security;
alter table public.conversation_messages         enable row level security;
alter table public.conversation_message_reads    enable row level security;
alter table public.training_programs             enable row level security;
alter table public.student_notes                 enable row level security;
alter table public.rehab_handled                 enable row level security;
alter table public.rehab_notifications           enable row level security;
alter table public.rehab_history                 enable row level security;
alter table public.test_cancellations            enable row level security;
alter table public.coach_notes                   enable row level security;
alter table public.audit_log                     enable row level security;

-- 4.1 Remove every legacy policy name from the base schema, 001 and 002 so that
-- permissive policies cannot combine via OR with the canonical definitions.
drop policy if exists "institution members read own institution" on public.institutions;
drop policy if exists "admin updates own institution" on public.institutions;
drop policy if exists "managers update own institution" on public.institutions;
drop policy if exists "ps institutions read own" on public.institutions;
drop policy if exists "ps institutions supervisor read granted" on public.institutions;
drop policy if exists "ps institutions director update" on public.institutions;
drop policy if exists "ps3 institutions read own" on public.institutions;
drop policy if exists "ps3 institutions read supervisor granted" on public.institutions;
drop policy if exists "ps3 institutions director update" on public.institutions;

drop policy if exists "members read profiles in own institution" on public.profiles;
drop policy if exists "admin manages profiles in own institution" on public.profiles;
drop policy if exists "managers manage profiles in own institution" on public.profiles;
drop policy if exists "ps profiles read own institution" on public.profiles;
drop policy if exists "ps profiles supervisor self" on public.profiles;
drop policy if exists "ps profiles manage institution" on public.profiles;
drop policy if exists "ps3 profiles read own institution" on public.profiles;
drop policy if exists "ps3 profiles supervisor self" on public.profiles;
drop policy if exists "ps3 profiles director admin update" on public.profiles;

drop policy if exists "members read students in own institution" on public.students;
drop policy if exists "admin manages students" on public.students;
drop policy if exists "managers manage students" on public.students;
drop policy if exists "ps students read" on public.students;
drop policy if exists "ps students write" on public.students;
drop policy if exists "ps3 students read" on public.students;
drop policy if exists "ps3 students insert" on public.students;
drop policy if exists "ps3 students update" on public.students;

drop policy if exists "members read sections" on public.sections;
drop policy if exists "managers manage sections" on public.sections;
drop policy if exists "ps sections read" on public.sections;
drop policy if exists "ps sections write" on public.sections;
drop policy if exists "ps3 sections read" on public.sections;
drop policy if exists "ps3 sections insert" on public.sections;
drop policy if exists "ps3 sections update" on public.sections;

drop policy if exists "ps years read institution" on public.training_years;
drop policy if exists "ps years read supervisor granted" on public.training_years;
drop policy if exists "ps years director insert" on public.training_years;
drop policy if exists "ps years director update" on public.training_years;
drop policy if exists "ps3 years read institution" on public.training_years;
drop policy if exists "ps3 years read supervisor granted" on public.training_years;
drop policy if exists "ps3 years director insert" on public.training_years;
drop policy if exists "ps3 years director update" on public.training_years;

drop policy if exists "members read tests" on public.tests;
drop policy if exists "admin manages tests" on public.tests;
drop policy if exists "managers manage tests" on public.tests;
drop policy if exists "ps tests read" on public.tests;
drop policy if exists "ps tests write" on public.tests;
drop policy if exists "ps3 tests read" on public.tests;
drop policy if exists "ps3 tests insert" on public.tests;
drop policy if exists "ps3 tests update" on public.tests;

drop policy if exists "members read results" on public.test_results;
drop policy if exists "admin manages results" on public.test_results;
drop policy if exists "managers manage results" on public.test_results;
drop policy if exists "ps results read" on public.test_results;
drop policy if exists "ps results insert" on public.test_results;
drop policy if exists "ps results update" on public.test_results;
drop policy if exists "ps3 results read" on public.test_results;
drop policy if exists "ps3 results insert" on public.test_results;
drop policy if exists "ps3 results update" on public.test_results;

drop policy if exists "members read attendance in own institution" on public.attendance;
drop policy if exists "members record attendance in own institution" on public.attendance;
drop policy if exists "members update attendance in own institution" on public.attendance;
drop policy if exists "ps attendance read" on public.attendance;
drop policy if exists "ps attendance insert" on public.attendance;
drop policy if exists "ps attendance update" on public.attendance;
drop policy if exists "ps3 attendance read" on public.attendance;
drop policy if exists "ps3 attendance insert" on public.attendance;
drop policy if exists "ps3 attendance update own" on public.attendance;
drop policy if exists "ps3 attendance update data admin" on public.attendance;

drop policy if exists "members read sessions" on public.sessions;
drop policy if exists "coach inserts own sessions" on public.sessions;
drop policy if exists "coach updates own sessions" on public.sessions;
drop policy if exists "managers insert sessions" on public.sessions;
drop policy if exists "ps sessions read" on public.sessions;
drop policy if exists "ps sessions insert" on public.sessions;
drop policy if exists "ps sessions update" on public.sessions;
drop policy if exists "ps3 sessions read" on public.sessions;
drop policy if exists "ps3 sessions insert" on public.sessions;
drop policy if exists "ps3 sessions update" on public.sessions;

drop policy if exists "members read hooper" on public.hooper_entries;
drop policy if exists "members write hooper" on public.hooper_entries;
drop policy if exists "members update hooper" on public.hooper_entries;
drop policy if exists "ps hooper read" on public.hooper_entries;
drop policy if exists "ps hooper insert" on public.hooper_entries;
drop policy if exists "ps hooper update" on public.hooper_entries;
drop policy if exists "ps3 hooper read" on public.hooper_entries;
drop policy if exists "ps3 hooper insert" on public.hooper_entries;
drop policy if exists "ps3 hooper update own" on public.hooper_entries;
drop policy if exists "ps3 hooper update data admin" on public.hooper_entries;

drop policy if exists "members read measurements" on public.measurements;
drop policy if exists "members write measurements" on public.measurements;
drop policy if exists "members update measurements" on public.measurements;
drop policy if exists "ps measurements read" on public.measurements;
drop policy if exists "ps measurements insert" on public.measurements;
drop policy if exists "ps measurements update" on public.measurements;
drop policy if exists "ps3 measurements read" on public.measurements;
drop policy if exists "ps3 measurements insert" on public.measurements;
drop policy if exists "ps3 measurements update" on public.measurements;

drop policy if exists "participants read conversations" on public.conversations;
drop policy if exists "members create conversations" on public.conversations;
drop policy if exists "ps conversations read" on public.conversations;
drop policy if exists "ps conversations create" on public.conversations;
drop policy if exists "ps3 conversations read" on public.conversations;
drop policy if exists "ps3 conversations create" on public.conversations;

drop policy if exists "participants read conversation members" on public.conversation_participants;
drop policy if exists "participants add conversation members" on public.conversation_participants;
drop policy if exists "ps conversation members read" on public.conversation_participants;
drop policy if exists "ps conversation members insert" on public.conversation_participants;
drop policy if exists "ps3 conversation members read" on public.conversation_participants;
drop policy if exists "ps3 conversation members insert" on public.conversation_participants;

drop policy if exists "participants read messages" on public.conversation_messages;
drop policy if exists "participants send messages" on public.conversation_messages;
drop policy if exists "ps messages read" on public.conversation_messages;
drop policy if exists "ps messages insert" on public.conversation_messages;
drop policy if exists "ps3 messages read" on public.conversation_messages;
drop policy if exists "ps3 messages insert" on public.conversation_messages;

drop policy if exists "users read own message receipts" on public.conversation_message_reads;
drop policy if exists "users mark own messages read" on public.conversation_message_reads;
drop policy if exists "ps receipts read" on public.conversation_message_reads;
drop policy if exists "ps receipts insert" on public.conversation_message_reads;
drop policy if exists "ps3 receipts read" on public.conversation_message_reads;
drop policy if exists "ps3 receipts insert" on public.conversation_message_reads;

drop policy if exists "members read training programs" on public.training_programs;
drop policy if exists "managers manage training programs" on public.training_programs;
drop policy if exists "ps programs read" on public.training_programs;
drop policy if exists "ps programs write" on public.training_programs;
drop policy if exists "ps3 programs read" on public.training_programs;
drop policy if exists "ps3 programs insert" on public.training_programs;
drop policy if exists "ps3 programs update" on public.training_programs;

drop policy if exists "members read student notes" on public.student_notes;
drop policy if exists "members append student notes" on public.student_notes;
drop policy if exists "ps notes read" on public.student_notes;
drop policy if exists "ps notes append" on public.student_notes;
drop policy if exists "ps3 notes read" on public.student_notes;
drop policy if exists "ps3 notes insert" on public.student_notes;

drop policy if exists "members read rehab handled" on public.rehab_handled;
drop policy if exists "members mark rehab handled" on public.rehab_handled;
drop policy if exists "ps rehab read" on public.rehab_handled;
drop policy if exists "ps rehab append" on public.rehab_handled;
drop policy if exists "ps3 rehab read" on public.rehab_handled;
drop policy if exists "ps3 rehab append" on public.rehab_handled;

drop policy if exists "members read barme versions" on public.barme_versions;
drop policy if exists "managers manage barme versions" on public.barme_versions;
drop policy if exists "ps barme versions read" on public.barme_versions;
drop policy if exists "ps barme versions write" on public.barme_versions;
drop policy if exists "ps3 barme versions read" on public.barme_versions;
drop policy if exists "ps3 barme versions insert" on public.barme_versions;
drop policy if exists "ps3 barme versions update" on public.barme_versions;

drop policy if exists "members read barme rows" on public.barme_rows;
drop policy if exists "managers manage barme rows" on public.barme_rows;
drop policy if exists "ps barme rows read" on public.barme_rows;
drop policy if exists "ps barme rows write" on public.barme_rows;
drop policy if exists "ps3 barme rows read" on public.barme_rows;
drop policy if exists "ps3 barme rows insert" on public.barme_rows;
drop policy if exists "ps3 barme rows update" on public.barme_rows;

drop policy if exists "ps sur20 levels read" on public.sur20_barme_levels;
drop policy if exists "ps sur20 levels write" on public.sur20_barme_levels;
drop policy if exists "ps3 sur20 levels read" on public.sur20_barme_levels;
drop policy if exists "ps3 sur20 levels insert" on public.sur20_barme_levels;
drop policy if exists "ps3 sur20 levels update" on public.sur20_barme_levels;

drop policy if exists "ps cancellations read" on public.test_cancellations;
drop policy if exists "ps cancellations director insert" on public.test_cancellations;
drop policy if exists "ps3 cancellations read" on public.test_cancellations;
drop policy if exists "ps3 cancellations director insert" on public.test_cancellations;

drop policy if exists "members read audit log" on public.audit_log;
drop policy if exists "members append audit log" on public.audit_log;
drop policy if exists "ps audit read" on public.audit_log;
drop policy if exists "ps audit append" on public.audit_log;
drop policy if exists "ps3 audit read data admins" on public.audit_log;
drop policy if exists "ps3 audit append data admins" on public.audit_log;

drop policy if exists "coach notes owner only" on public.coach_notes;
drop policy if exists "ps3 coach notes owner read" on public.coach_notes;

drop policy if exists "ps supervisor reads own grants" on public.supervisor_institution_access;
drop policy if exists "ps institution admin grants supervisor access" on public.supervisor_institution_access;
drop policy if exists "ps institution admin revokes supervisor access" on public.supervisor_institution_access;
drop policy if exists "ps3 supervisor reads own grants" on public.supervisor_institution_access;
drop policy if exists "ps3 director admin grants access" on public.supervisor_institution_access;
drop policy if exists "ps3 director admin revokes access" on public.supervisor_institution_access;

drop policy if exists "ps3 rehab notifications read" on public.rehab_notifications;
drop policy if exists "ps3 rehab notifications insert" on public.rehab_notifications;
drop policy if exists "ps3 rehab notifications update" on public.rehab_notifications;
drop policy if exists "ps3 rehab history read" on public.rehab_history;

-- 4.2 Canonical policies. Every policy is TO authenticated; supervisor never
-- receives a broad institutional policy; coach writes only two tables below.

drop policy if exists "ps3 institutions read own" on public.institutions;
create policy "ps3 institutions read own" on public.institutions
  for select to authenticated
  using (public.ps_is_institution_role() and id = public.ps_institution_id());

drop policy if exists "ps3 institutions read supervisor granted" on public.institutions;
create policy "ps3 institutions read supervisor granted" on public.institutions
  for select to authenticated
  using (public.ps_is_platform_supervisor() and public.ps_has_explicit_institution_access(id));

drop policy if exists "ps3 institutions director update" on public.institutions;
create policy "ps3 institutions director update" on public.institutions
  for update to authenticated
  using (public.ps_can_manage_institutions() and id = public.ps_institution_id())
  with check (public.ps_can_manage_institutions() and id = public.ps_institution_id());

drop policy if exists "ps3 profiles read own institution" on public.profiles;
create policy "ps3 profiles read own institution" on public.profiles
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 profiles supervisor self" on public.profiles;
create policy "ps3 profiles supervisor self" on public.profiles
  for select to authenticated
  using (public.ps_is_platform_supervisor() and id = auth.uid());

drop policy if exists "ps3 profiles director admin update" on public.profiles;
create policy "ps3 profiles director admin update" on public.profiles
  for update to authenticated
  using (
    public.ps_current_role() in ('director','admin')
    and institution_id = public.ps_institution_id()
  )
  with check (
    public.ps_current_role() in ('director','admin')
    and institution_id = public.ps_institution_id()
  );

drop policy if exists "ps3 students read" on public.students;
create policy "ps3 students read" on public.students
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 students insert" on public.students;
create policy "ps3 students insert" on public.students
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 students update" on public.students;
create policy "ps3 students update" on public.students
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 sections read" on public.sections;
create policy "ps3 sections read" on public.sections
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 sections insert" on public.sections;
create policy "ps3 sections insert" on public.sections
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 sections update" on public.sections;
create policy "ps3 sections update" on public.sections
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 years read institution" on public.training_years;
create policy "ps3 years read institution" on public.training_years
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 years read supervisor granted" on public.training_years;
create policy "ps3 years read supervisor granted" on public.training_years
  for select to authenticated
  using (public.ps_is_platform_supervisor() and public.ps_has_explicit_institution_access(institution_id));
drop policy if exists "ps3 years director insert" on public.training_years;
create policy "ps3 years director insert" on public.training_years
  for insert to authenticated
  with check (public.ps_can_write_years() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 years director update" on public.training_years;
create policy "ps3 years director update" on public.training_years
  for update to authenticated
  using (public.ps_can_write_years() and institution_id = public.ps_institution_id())
  with check (public.ps_can_write_years() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 tests read" on public.tests;
create policy "ps3 tests read" on public.tests
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 tests insert" on public.tests;
create policy "ps3 tests insert" on public.tests
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 tests update" on public.tests;
create policy "ps3 tests update" on public.tests
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 barme versions read" on public.barme_versions;
create policy "ps3 barme versions read" on public.barme_versions
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 barme versions insert" on public.barme_versions;
create policy "ps3 barme versions insert" on public.barme_versions
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 barme versions update" on public.barme_versions;
create policy "ps3 barme versions update" on public.barme_versions
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 barme rows read" on public.barme_rows;
create policy "ps3 barme rows read" on public.barme_rows
  for select to authenticated
  using (
    public.ps_is_institution_role()
    and exists (
      select 1 from public.barme_versions v
      where v.id = barme_rows.barme_id and v.institution_id = public.ps_institution_id()
    )
  );
drop policy if exists "ps3 barme rows insert" on public.barme_rows;
create policy "ps3 barme rows insert" on public.barme_rows
  for insert to authenticated
  with check (
    public.ps_is_data_admin_role()
    and exists (
      select 1 from public.barme_versions v
      where v.id = barme_rows.barme_id and v.institution_id = public.ps_institution_id()
    )
  );
drop policy if exists "ps3 barme rows update" on public.barme_rows;
create policy "ps3 barme rows update" on public.barme_rows
  for update to authenticated
  using (
    public.ps_is_data_admin_role()
    and exists (
      select 1 from public.barme_versions v
      where v.id = barme_rows.barme_id and v.institution_id = public.ps_institution_id()
    )
  )
  with check (
    public.ps_is_data_admin_role()
    and exists (
      select 1 from public.barme_versions v
      where v.id = barme_rows.barme_id and v.institution_id = public.ps_institution_id()
    )
  );

drop policy if exists "ps3 sur20 levels read" on public.sur20_barme_levels;
create policy "ps3 sur20 levels read" on public.sur20_barme_levels
  for select to authenticated
  using (
    public.ps_is_institution_role()
    and exists (
      select 1 from public.barme_versions v
      where v.id = sur20_barme_levels.barme_id and v.institution_id = public.ps_institution_id()
    )
  );
drop policy if exists "ps3 sur20 levels insert" on public.sur20_barme_levels;
create policy "ps3 sur20 levels insert" on public.sur20_barme_levels
  for insert to authenticated
  with check (
    public.ps_is_data_admin_role()
    and exists (
      select 1 from public.barme_versions v
      where v.id = sur20_barme_levels.barme_id and v.institution_id = public.ps_institution_id()
    )
  );
drop policy if exists "ps3 sur20 levels update" on public.sur20_barme_levels;
create policy "ps3 sur20 levels update" on public.sur20_barme_levels
  for update to authenticated
  using (
    public.ps_is_data_admin_role()
    and exists (
      select 1 from public.barme_versions v
      where v.id = sur20_barme_levels.barme_id and v.institution_id = public.ps_institution_id()
    )
  )
  with check (
    public.ps_is_data_admin_role()
    and exists (
      select 1 from public.barme_versions v
      where v.id = sur20_barme_levels.barme_id and v.institution_id = public.ps_institution_id()
    )
  );

drop policy if exists "ps3 results read" on public.test_results;
create policy "ps3 results read" on public.test_results
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 results insert" on public.test_results;
create policy "ps3 results insert" on public.test_results
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 results update" on public.test_results;
create policy "ps3 results update" on public.test_results
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- Coach write exception #1. recorded_by = auth.uid() appears in BOTH clauses so
-- a coach can never update another user's attendance row.
drop policy if exists "ps3 attendance read" on public.attendance;
create policy "ps3 attendance read" on public.attendance
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 attendance insert" on public.attendance;
create policy "ps3 attendance insert" on public.attendance
  for insert to authenticated
  with check (
    public.ps_is_institution_role() and institution_id = public.ps_institution_id()
    and recorded_by = auth.uid()
  );
drop policy if exists "ps3 attendance update own" on public.attendance;
create policy "ps3 attendance update own" on public.attendance
  for update to authenticated
  using (
    public.ps_is_institution_role() and institution_id = public.ps_institution_id()
    and recorded_by = auth.uid()
  )
  with check (
    public.ps_is_institution_role() and institution_id = public.ps_institution_id()
    and recorded_by = auth.uid()
  );
drop policy if exists "ps3 attendance update data admin" on public.attendance;
create policy "ps3 attendance update data admin" on public.attendance
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- Coach write exception #2, with the same recorded_by restriction.
drop policy if exists "ps3 hooper read" on public.hooper_entries;
create policy "ps3 hooper read" on public.hooper_entries
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 hooper insert" on public.hooper_entries;
create policy "ps3 hooper insert" on public.hooper_entries
  for insert to authenticated
  with check (
    public.ps_is_institution_role() and institution_id = public.ps_institution_id()
    and recorded_by = auth.uid()
  );
drop policy if exists "ps3 hooper update own" on public.hooper_entries;
create policy "ps3 hooper update own" on public.hooper_entries
  for update to authenticated
  using (
    public.ps_is_institution_role() and institution_id = public.ps_institution_id()
    and recorded_by = auth.uid()
  )
  with check (
    public.ps_is_institution_role() and institution_id = public.ps_institution_id()
    and recorded_by = auth.uid()
  );
drop policy if exists "ps3 hooper update data admin" on public.hooper_entries;
create policy "ps3 hooper update data admin" on public.hooper_entries
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 measurements read" on public.measurements;
create policy "ps3 measurements read" on public.measurements
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 measurements insert" on public.measurements;
create policy "ps3 measurements insert" on public.measurements
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 measurements update" on public.measurements;
create policy "ps3 measurements update" on public.measurements
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 sessions read" on public.sessions;
create policy "ps3 sessions read" on public.sessions
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 sessions insert" on public.sessions;
create policy "ps3 sessions insert" on public.sessions
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 sessions update" on public.sessions;
create policy "ps3 sessions update" on public.sessions
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 programs read" on public.training_programs;
create policy "ps3 programs read" on public.training_programs
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 programs insert" on public.training_programs;
create policy "ps3 programs insert" on public.training_programs
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 programs update" on public.training_programs;
create policy "ps3 programs update" on public.training_programs
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 notes read" on public.student_notes;
create policy "ps3 notes read" on public.student_notes
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 notes insert" on public.student_notes;
create policy "ps3 notes insert" on public.student_notes
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 rehab handled read" on public.rehab_handled;
create policy "ps3 rehab handled read" on public.rehab_handled
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 rehab handled append" on public.rehab_handled;
create policy "ps3 rehab handled append" on public.rehab_handled
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 rehab notifications read" on public.rehab_notifications;
create policy "ps3 rehab notifications read" on public.rehab_notifications
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 rehab notifications insert" on public.rehab_notifications;
create policy "ps3 rehab notifications insert" on public.rehab_notifications
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 rehab notifications update" on public.rehab_notifications;
create policy "ps3 rehab notifications update" on public.rehab_notifications
  for update to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 rehab history read" on public.rehab_history;
create policy "ps3 rehab history read" on public.rehab_history
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

drop policy if exists "ps3 cancellations read" on public.test_cancellations;
create policy "ps3 cancellations read" on public.test_cancellations
  for select to authenticated
  using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 cancellations director insert" on public.test_cancellations;
create policy "ps3 cancellations director insert" on public.test_cancellations
  for insert to authenticated
  with check (public.ps_can_cancel_tests() and institution_id = public.ps_institution_id());

-- Full audit payloads are for data admins only; supervisors use the redacted
-- function defined later; coaches have no audit access at all.
drop policy if exists "ps3 audit read data admins" on public.audit_log;
create policy "ps3 audit read data admins" on public.audit_log
  for select to authenticated
  using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());
drop policy if exists "ps3 audit append data admins" on public.audit_log;
create policy "ps3 audit append data admins" on public.audit_log
  for insert to authenticated
  with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- coach_notes: READ of own notes only. No INSERT/UPDATE/DELETE policy exists,
-- so a coach has no write access to coach_notes in this consolidated model.
drop policy if exists "ps3 coach notes owner read" on public.coach_notes;
create policy "ps3 coach notes owner read" on public.coach_notes
  for select to authenticated
  using (owner_id = auth.uid());

drop policy if exists "ps3 supervisor reads own grants" on public.supervisor_institution_access;
create policy "ps3 supervisor reads own grants" on public.supervisor_institution_access
  for select to authenticated
  using (user_id = auth.uid());
drop policy if exists "ps3 director admin grants access" on public.supervisor_institution_access;
create policy "ps3 director admin grants access" on public.supervisor_institution_access
  for insert to authenticated
  with check (
    public.ps_current_role() in ('director','admin')
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid()
        and p.institution_id = supervisor_institution_access.institution_id
    )
  );
drop policy if exists "ps3 director admin revokes access" on public.supervisor_institution_access;
create policy "ps3 director admin revokes access" on public.supervisor_institution_access
  for delete to authenticated
  using (
    public.ps_current_role() in ('director','admin')
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid()
        and p.institution_id = supervisor_institution_access.institution_id
    )
  );

drop policy if exists "ps3 conversations read" on public.conversations;
create policy "ps3 conversations read" on public.conversations
  for select to authenticated
  using (
    public.ps_is_institution_role()
    and institution_id = public.ps_institution_id()
    and public.ps_is_conversation_participant(id)
  );
drop policy if exists "ps3 conversations create" on public.conversations;
create policy "ps3 conversations create" on public.conversations
  for insert to authenticated
  with check (
    public.ps_is_data_admin_role()
    and institution_id = public.ps_institution_id()
    and created_by = auth.uid()
  );

drop policy if exists "ps3 conversation members read" on public.conversation_participants;
create policy "ps3 conversation members read" on public.conversation_participants
  for select to authenticated
  using (user_id = auth.uid() or public.ps_is_conversation_participant(conversation_id));
drop policy if exists "ps3 conversation members insert" on public.conversation_participants;
create policy "ps3 conversation members insert" on public.conversation_participants
  for insert to authenticated
  with check (
    public.ps_is_data_admin_role()
    and public.ps_can_manage_conversation(conversation_id)
    and exists (
      select 1 from public.profiles p
      where p.id = conversation_participants.user_id
        and p.institution_id = public.ps_institution_id()
    )
  );

drop policy if exists "ps3 messages read" on public.conversation_messages;
create policy "ps3 messages read" on public.conversation_messages
  for select to authenticated
  using (
    public.ps_is_institution_role()
    and institution_id = public.ps_institution_id()
    and public.ps_is_conversation_participant(conversation_id)
  );
drop policy if exists "ps3 messages insert" on public.conversation_messages;
create policy "ps3 messages insert" on public.conversation_messages
  for insert to authenticated
  with check (
    public.ps_is_data_admin_role()
    and institution_id = public.ps_institution_id()
    and sender_id = auth.uid()
    and public.ps_is_conversation_participant(conversation_id)
  );

drop policy if exists "ps3 receipts read" on public.conversation_message_reads;
create policy "ps3 receipts read" on public.conversation_message_reads
  for select to authenticated
  using (user_id = auth.uid() or public.ps_is_message_participant(message_id));
drop policy if exists "ps3 receipts insert" on public.conversation_message_reads;
create policy "ps3 receipts insert" on public.conversation_message_reads
  for insert to authenticated
  with check (
    public.ps_is_data_admin_role()
    and user_id = auth.uid()
    and public.ps_is_message_participant(message_id)
  );

-- ps_bootstrap_control intentionally has NO policy: only SECURITY DEFINER code
-- and the table owner can read or change the bootstrap flag.

-- =============================================================================
-- 5. STORAGE: PRIVATE BUCKETS AND INSTITUTION-SCOPED storage.objects POLICIES
-- =============================================================================

do $$
begin
  if to_regclass('storage.buckets') is null then
    raise notice 'storage schema not present; bucket definition skipped (Supabase target expected)';
    return;
  end if;
  insert into storage.buckets (id, name, public)
  values
    ('institution-logos', 'institution-logos', false),
    ('training-programs', 'training-programs', false)
  on conflict (id) do nothing;
end $$;

do $storage$
begin
  if to_regclass('storage.objects') is null then
    raise notice 'storage.objects not present; storage policies skipped (Supabase target expected)';
    return;
  end if;

  execute $pol$alter table storage.objects enable row level security$pol$;

  -- Remove the permissive V6-era public-read policies and any earlier names.
  execute $pol$drop policy if exists "institution_assets_public_read" on storage.objects$pol$;
  execute $pol$drop policy if exists "institution_assets_authenticated_upload" on storage.objects$pol$;
  execute $pol$drop policy if exists "institution_assets_authenticated_update" on storage.objects$pol$;
  execute $pol$drop policy if exists "ps3 logos read scoped" on storage.objects$pol$;
  execute $pol$drop policy if exists "ps3 logos insert scoped" on storage.objects$pol$;
  execute $pol$drop policy if exists "ps3 logos update scoped" on storage.objects$pol$;
  execute $pol$drop policy if exists "ps3 logos delete scoped" on storage.objects$pol$;
  execute $pol$drop policy if exists "ps3 programs objects read scoped" on storage.objects$pol$;
  execute $pol$drop policy if exists "ps3 programs objects insert scoped" on storage.objects$pol$;
  execute $pol$drop policy if exists "ps3 programs objects update scoped" on storage.objects$pol$;

  -- Logos: object path must be <institution_uuid>/<file>. No anon role is
  -- targeted by any policy, so unauthenticated access is denied.
  execute $pol$
    create policy "ps3 logos read scoped" on storage.objects
    for select to authenticated
    using (
      bucket_id = 'institution-logos'
      and public.ps_can_access_institution(public.ps_path_institution_id(name))
    )
  $pol$;
  execute $pol$
    create policy "ps3 logos insert scoped" on storage.objects
    for insert to authenticated
    with check (
      bucket_id = 'institution-logos'
      and public.ps_is_data_admin_role()
      and public.ps_path_institution_id(name) = public.ps_institution_id()
    )
  $pol$;
  execute $pol$
    create policy "ps3 logos update scoped" on storage.objects
    for update to authenticated
    using (
      bucket_id = 'institution-logos'
      and public.ps_is_data_admin_role()
      and public.ps_path_institution_id(name) = public.ps_institution_id()
    )
    with check (
      bucket_id = 'institution-logos'
      and public.ps_is_data_admin_role()
      and public.ps_path_institution_id(name) = public.ps_institution_id()
    )
  $pol$;
  execute $pol$
    create policy "ps3 logos delete scoped" on storage.objects
    for delete to authenticated
    using (
      bucket_id = 'institution-logos'
      and public.ps_is_data_admin_role()
      and public.ps_path_institution_id(name) = public.ps_institution_id()
    )
  $pol$;

  -- Training-program objects: reads follow the same institution rule; writes
  -- are data-admin only. No DELETE policy: program retention is a soft archive
  -- in public.training_programs until the owner decides the final policy.
  execute $pol$
    create policy "ps3 programs objects read scoped" on storage.objects
    for select to authenticated
    using (
      bucket_id = 'training-programs'
      and public.ps_can_access_institution(public.ps_path_institution_id(name))
    )
  $pol$;
  execute $pol$
    create policy "ps3 programs objects insert scoped" on storage.objects
    for insert to authenticated
    with check (
      bucket_id = 'training-programs'
      and public.ps_is_data_admin_role()
      and public.ps_path_institution_id(name) = public.ps_institution_id()
    )
  $pol$;
  execute $pol$
    create policy "ps3 programs objects update scoped" on storage.objects
    for update to authenticated
    using (
      bucket_id = 'training-programs'
      and public.ps_is_data_admin_role()
      and public.ps_path_institution_id(name) = public.ps_institution_id()
    )
    with check (
      bucket_id = 'training-programs'
      and public.ps_is_data_admin_role()
      and public.ps_path_institution_id(name) = public.ps_institution_id()
    )
  $pol$;
end $storage$;

-- =============================================================================
-- 6. SAFE GATED BOOTSTRAP (no public INSERT policy on institutions/profiles)
-- =============================================================================
-- Recommended owner path is the documented MANUAL bootstrap (see 003_NOTES).
-- This RPC is an additional gated convenience: it is disabled by default via
-- public.ps_bootstrap_control.bootstrap_enabled = false, it may only create a
-- profile for the caller, and it refuses to run for a caller who already has a
-- profile. Owner must toggle the flag with SQL in staging, call once, then set
-- it back to false. No anon or public grant is given to the flag table.

create or replace function public.ps_bootstrap_institution(
  p_name text,
  p_code text,
  p_director_user_id uuid,
  p_director_full_name text
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_enabled boolean;
  v_institution_id uuid;
  v_existing integer;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if p_director_user_id is distinct from auth.uid() then
    raise exception 'bootstrap may only create the caller as director';
  end if;
  if nullif(btrim(coalesce(p_name, '')), '') is null then
    raise exception 'institution name is required';
  end if;

  select bootstrap_enabled into v_enabled
  from public.ps_bootstrap_control where singleton;
  if coalesce(v_enabled, false) is not true then
    raise exception 'bootstrap is disabled; owner must enable public.ps_bootstrap_control temporarily';
  end if;

  select count(*) into v_existing from public.profiles where id = auth.uid();
  if v_existing > 0 then
    raise exception 'caller already has a profile; bootstrap is for the first institution only';
  end if;

  insert into public.institutions (name, name_ar, name_fr, name_en, code)
  values (
    p_name, p_name, p_name, p_name,
    nullif(btrim(coalesce(p_code, '')), '')
  )
  returning id into v_institution_id;

  insert into public.profiles (id, institution_id, full_name, role)
  values (p_director_user_id, v_institution_id,
          coalesce(nullif(btrim(coalesce(p_director_full_name, '')), ''), 'Director'),
          'director');

  insert into public.audit_log
    (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
  values
    (v_institution_id, auth.uid(), 'bootstrap_institution', 'institution', v_institution_id,
     jsonb_build_object('code', p_code, 'directorId', p_director_user_id, 'name', p_name),
     'gated first-institution bootstrap');

  return jsonb_build_object(
    'ok', true,
    'institutionId', v_institution_id,
    'directorId', p_director_user_id
  );
end $$;

revoke all on function public.ps_bootstrap_institution(text, text, uuid, text) from public, anon;
grant execute on function public.ps_bootstrap_institution(text, text, uuid, text) to authenticated;

-- The 002-era RPC is deprecated but not dropped (no historical SQL is
-- destroyed). It is revoked so it cannot be used by any client role.
do $$
begin
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'bulk_upsert_results'
      and p.pronargs = 6
  ) then
    execute 'revoke all on function public.bulk_upsert_results(uuid, uuid, uuid, text, date, jsonb) from public, anon, authenticated';
  end if;
end $$;

-- =============================================================================
-- 7. BULK RESULT ENTRY -- per-row outcome, immutable version, one audit per row
-- =============================================================================
create or replace function public.ps_bulk_upsert_results(
  p_institution_id uuid,
  p_training_year_id uuid,
  p_section_id uuid,
  p_test_key text,
  p_date date,
  p_rows jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_batch_id text := gen_random_uuid()::text;
  v_count integer;
  v_i integer;
  v_row jsonb;
  v_student_id uuid;
  v_student record;
  v_test_id uuid;
  v_actor_name text;
  v_raw_text text;
  v_raw numeric;
  v_shuttles numeric;
  v_barme_id uuid;
  v_barme_version integer;
  v_barme_gender text;
  v_mark smallint;
  v_result_id uuid;
  v_navette jsonb;
  v_unit text;
  v_direction text;
  v_successes jsonb := '[]'::jsonb;
  v_failures jsonb := '[]'::jsonb;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if not public.ps_can_bulk_write() then
    raise exception 'forbidden: bulk.write requires director, admin or legacy manager';
  end if;
  if p_institution_id is null or not public.ps_can_access_institution(p_institution_id) then
    raise exception 'forbidden: institution scope';
  end if;
  if p_test_key is null or p_test_key not in ('hold','forearm','abs','navette') then
    raise exception 'invalid test key';
  end if;
  if p_date is null then
    raise exception 'result date is required';
  end if;

  select t.id into v_test_id
  from public.tests t
  where t.institution_id = p_institution_id and t.test_key = p_test_key and t.enabled;
  if v_test_id is null then
    raise exception 'test is missing or disabled for this institution';
  end if;

  if not exists (
    select 1 from public.training_years y
    where y.id = p_training_year_id
      and y.institution_id = p_institution_id
      and y.status = 'active'
      and not y.archived
  ) then
    raise exception 'training year must be active and belong to the institution';
  end if;

  if exists (
    select 1 from public.test_cancellations c
    where c.institution_id = p_institution_id
      and c.training_year_id = p_training_year_id
      and c.test_key = p_test_key
  ) then
    raise exception 'test is cancelled for this training year';
  end if;

  if p_section_id is not null and not exists (
    select 1 from public.sections s
    where s.id = p_section_id and s.institution_id = p_institution_id
  ) then
    raise exception 'section does not belong to the institution';
  end if;

  if jsonb_typeof(p_rows) is distinct from 'array' then
    raise exception 'rows must be a jsonb array';
  end if;
  v_count := jsonb_array_length(p_rows);
  if v_count < 1 or v_count > 500 then
    raise exception 'batch size must be between 1 and 500 rows';
  end if;

  select coalesce(p.full_name, '') into v_actor_name
  from public.profiles p where p.id = auth.uid();

  for v_i in 0..v_count - 1 loop
    v_row := p_rows -> v_i;

    begin
      v_student_id := nullif(btrim(coalesce(v_row ->> 'student_id', '')), '')::uuid;
    exception when others then
      v_failures := v_failures || jsonb_build_object(
        'index', v_i, 'error', 'invalid_student_id', 'studentId', v_row -> 'student_id'
      );
      continue;
    end;

    select s.* into v_student
    from public.students s
    where s.id = v_student_id
      and s.institution_id = p_institution_id
      and coalesce(s.status, 'active') <> 'archived'
      and (p_section_id is null or s.section_id = p_section_id)
      and (s.training_year_id is null or s.training_year_id = p_training_year_id);
    if not found then
      v_failures := v_failures || jsonb_build_object(
        'index', v_i, 'error', 'student_not_eligible', 'studentId', v_student_id
      );
      continue;
    end if;

    v_raw_text := btrim(coalesce(v_row ->> 'raw', ''));
    if v_raw_text = '' then
      -- Blank cell: skipped, never stored as a zero result.
      v_failures := v_failures || jsonb_build_object(
        'index', v_i, 'error', 'blank_raw', 'studentId', v_student_id
      );
      continue;
    end if;
    v_raw := public.ps_try_numeric(v_raw_text);
    if v_raw is null or v_raw < 0 then
      v_failures := v_failures || jsonb_build_object(
        'index', v_i, 'error', 'invalid_raw', 'studentId', v_student_id, 'raw', v_row -> 'raw'
      );
      continue;
    end if;

    if coalesce(v_student.gender, '') not in ('male','female') then
      v_failures := v_failures || jsonb_build_object(
        'index', v_i, 'error', 'gender_missing', 'studentId', v_student_id
      );
      continue;
    end if;

    select b.id, b.version, b.gender
      into v_barme_id, v_barme_version, v_barme_gender
      from public.barme_versions b
      where b.institution_id = p_institution_id
        and b.gender = v_student.gender
        and b.system = 'sur20'
        and b.active
        and not b.archived
        and b.validation_state = 'valid'
      order by b.version desc
      limit 1;
    if not found then
      v_failures := v_failures || jsonb_build_object(
        'index', v_i, 'error', 'barme_missing', 'studentId', v_student_id
      );
      continue;
    end if;
    if exists (
      select 1 from public.sur20_barme_levels l
      where l.barme_id = v_barme_id and l.expected_value is null
    ) then
      v_failures := v_failures || jsonb_build_object(
        'index', v_i, 'error', 'barme_incomplete', 'studentId', v_student_id
      );
      continue;
    end if;

    -- Administrator-defined endpoints only: the highest earned mark 0..20.
    -- Below the first endpoint the defined 0 mark applies; above the last the
    -- defined 20 mark applies. No extrapolation and no recomputation by the DB.
    select l.mark into v_mark
    from public.sur20_barme_levels l
    where l.barme_id = v_barme_id
      and l.test_key = p_test_key
      and l.expected_value is not null
      and (case when l.direction = 'lower'
                then v_raw <= l.expected_value
                else v_raw >= l.expected_value end)
    order by l.mark desc
    limit 1;
    v_mark := coalesce(v_mark, 0)::smallint;

    v_shuttles := public.ps_try_numeric(nullif(btrim(coalesce(v_row ->> 'shuttles', '')), ''));
    -- Raw Navette metrics are always preserved verbatim in navette, including
    -- the raw strings supplied by the client.
    v_navette := jsonb_build_object(
      'level', v_raw,
      'raw', v_row -> 'raw',
      'shuttles', v_shuttles,
      'raw_shuttles', v_row -> 'shuttles'
    );
    v_unit := case when p_test_key = 'hold' and v_barme_gender = 'female' then 'seconds'
                   when p_test_key = 'navette' then 'paliers'
                   else 'reps60' end;
    v_direction := case when p_test_key = 'hold' and v_barme_gender = 'female' then 'lower'
                        else 'higher' end;

    insert into public.test_results (
      institution_id, student_id, test_id, test_key, training_year_id,
      result_date, raw_value, raw_value_num, converted_score, mark,
      barme_system, barme_id, sur20_barme_id, barme_version, barme_gender,
      barme_unit, barme_direction, match_method, navette, shuttles,
      excluded, recorded_by, recorded_by_name, recorded_at, source
    ) values (
      p_institution_id, v_student_id, v_test_id, p_test_key, p_training_year_id,
      p_date, to_jsonb(v_raw), v_raw, v_mark::numeric, v_mark,
      'sur20', v_barme_id, v_barme_id, v_barme_version, v_barme_gender,
      v_unit, v_direction, 'sur20_endpoint', v_navette, v_shuttles,
      false, auth.uid(), v_actor_name, now(), 'bulk_entry'
    )
    on conflict (student_id, test_key, result_date)
      where test_key is not null and result_date is not null
    do update set
      raw_value = excluded.raw_value,
      raw_value_num = excluded.raw_value_num,
      converted_score = excluded.converted_score,
      mark = excluded.mark,
      barme_unit = excluded.barme_unit,
      barme_direction = excluded.barme_direction,
      match_method = excluded.match_method,
      navette = excluded.navette,
      shuttles = excluded.shuttles,
      recorded_by_name = excluded.recorded_by_name,
      recorded_at = excluded.recorded_at,
      source = excluded.source
      -- deliberately NOT updated (immutable / preserved):
      -- student_id, test_key, result_date, barme_id, sur20_barme_id,
      -- barme_version, barme_gender, barme_system, training_year_id,
      -- recorded_by, and the excluded flag.
    returning id into v_result_id;

    -- Exactly one audit record per successfully written row.
    insert into public.audit_log
      (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
    values
      (p_institution_id, auth.uid(), 'bulk_results_upsert', 'test_result', v_result_id,
       jsonb_build_object(
         'batchId', v_batch_id,
         'studentId', v_student_id,
         'testKey', p_test_key,
         'trainingYearId', p_training_year_id,
         'resultDate', p_date,
         'raw', v_raw,
         'mark', v_mark,
         'barmeId', v_barme_id,
         'barmeVersion', v_barme_version,
         'excluded', false,
         'navette', v_navette,
         'source', 'bulk_entry'
       ),
       'ps_bulk_upsert_results:' || v_batch_id || ':' || p_test_key || ':' || p_date::text);

    v_successes := v_successes || jsonb_build_object(
      'index', v_i, 'studentId', v_student_id, 'resultId', v_result_id,
      'raw', v_raw, 'mark', v_mark, 'barmeVersion', v_barme_version
    );
  end loop;

  return jsonb_build_object(
    'ok', true,
    'batchId', v_batch_id,
    'attempted', v_count,
    'saved', jsonb_array_length(v_successes),
    'failed', jsonb_array_length(v_failures),
    'successes', v_successes,
    'failures', v_failures
  );
end $$;

revoke all on function public.ps_bulk_upsert_results(uuid, uuid, uuid, text, date, jsonb) from public, anon;
grant execute on function public.ps_bulk_upsert_results(uuid, uuid, uuid, text, date, jsonb) to authenticated;

-- =============================================================================
-- 8. FINAL AUDIT PROTECTION AND REDACTED SUPERVISOR VIEW
-- =============================================================================

create or replace function public.ps_audit_append_only()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  raise exception 'audit_log is append-only: % is not allowed', tg_op;
end $$;

revoke all on function public.ps_audit_append_only() from public, anon;
grant execute on function public.ps_audit_append_only() to authenticated;

-- Remove every legacy audit trigger name so exactly ONE final guard remains.
-- A single statement-level trigger covers UPDATE, DELETE and TRUNCATE.
drop trigger if exists audit_log_no_update on public.audit_log;
drop trigger if exists ps_audit_no_update_delete on public.audit_log;
drop trigger if exists ps_audit_no_truncate on public.audit_log;
drop trigger if exists ps_audit_append_only_trg on public.audit_log;
drop trigger if exists ps3_audit_append_only_trg on public.audit_log;

create trigger ps3_audit_append_only_trg
  before update or delete or truncate on public.audit_log
  for each statement execute function public.ps_audit_append_only();

-- Redacted supervisor view: no actor identity, no reason, no old/new payloads.
create or replace function public.ps_supervisor_audit_view(p_institution_id uuid)
returns table (created_at timestamptz, action text, entity_type text, entity_id uuid)
language sql stable security definer set search_path = public, pg_temp
as $$
  select a.created_at, a.action, a.entity_type, a.entity_id
  from public.audit_log a
  where auth.uid() is not null
    and public.ps_is_platform_supervisor()
    and public.ps_has_explicit_institution_access(p_institution_id)
    and a.institution_id = p_institution_id
$$;

revoke all on function public.ps_supervisor_audit_view(uuid) from public, anon;
grant execute on function public.ps_supervisor_audit_view(uuid) to authenticated;

commit;

-- =============================================================================
-- PENDING OWNER DECISIONS (deliberately NOT encoded here)
-- =============================================================================
-- See migrations/003_CONSOLIDATED_NOTES.md for the full list. In summary:
-- manager mapping; BMI thresholds; Hooper level-7 wording; incomplete results;
-- ambiguous BARÃˆME cells; training-program retention; training-year deletion;
-- absence-reason rule; supervisor bootstrap enablement policy.
-- No SQL in this file has been executed. No production action is authorised.
-- =============================================================================

