-- =============================================================================
-- LOCAL PREPARATION ONLY — NOT EXECUTED
-- =============================================================================
-- PERFORMANCE SPORTIVE — additive migration 002: canonical role model,
-- training years, BARÈME SUR20, test cancellation, bulk entry and RLS tightening.
--
-- STATUS: LOCAL PREPARATION ONLY — NOT EXECUTED.
--   * This file has NOT been run against Supabase, staging or production.
--   * It is a reviewable artifact only. It requires staging review, a passing
--     two-institution test suite, and EXPLICIT OWNER APPROVAL before any
--     production use. No production action is authorised by this document.
--
-- RELATIONSHIP TO 001:
--   This migration EXTENDS `001_performance_sportive_additive.sql`. It does not
--   supersede, delete or rewrite that file. Where 001 created role policies
--   that are now too broad (manager/admin FOR ALL, coach writes outside Hooper
--   and attendance, implicit supervisor access), this file uses
--   DROP POLICY IF EXISTS + CREATE POLICY to replace those policy definitions
--   with canonical ones. No table, column or data row from 001 is removed.
--
-- DELIBERATELY NOT APPLIED:
--   `database/SUPABASE_MIGRATION.sql` (its barmes / barme_thresholds /
--   coach_identities / institution_test_program / facility tables, its bare
--   `role = 'admin'` policies, its DELETE-friendly rehab history and its
--   "existing tables untouched" rule) conflicts with the SUR20, exact-version
--   binding and append-only history requirements. See 002_STAGING_NOTES.md.
--
-- SAFETY PROPERTIES OF THIS FILE:
--   * Additive and idempotent: CREATE TABLE IF NOT EXISTS, ADD COLUMN IF NOT
--     EXISTS, guarded DO blocks, DROP POLICY/TRIGGER IF EXISTS before CREATE.
--   * RLS is NEVER disabled. No service-role key or grant is exposed.
--   * TRUSTED helpers are SECURITY DEFINER with SET search_path = public, pg_temp,
--     and have explicit REVOKE ... FROM public, anon / GRANT ... TO authenticated.
--   * A platform supervisor has NULL institution_id and receives NO implicit
--     institutional access: only explicit rows in supervisor_institution_access
--     count, and only for the narrow read policies defined below.
--   * Audit rows are append-only; official results are never deleted by policy;
--     test cancellation is director-only and preserves historical results.
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- 0. CANONICAL ROLE MODEL + TRUSTED HELPERS
-- -----------------------------------------------------------------------------
-- Canonical role keys (mirrors application/src/lib/permissions.js):
--   supervisor  : platform-only; institution_id IS NULL; explicit grants only.
--   director    : institution management, years, SUR20, programs, cancellation.
--   admin       : institutional data + bulk entry; NO years and NO cancellation.
--   manager     : legacy role, retained unchanged in scope (owner decision pending).
--   coach       : read-only except Hooper entry and absence management.
-- The legacy `manager` is NOT silently collapsed into director/admin. It keeps
-- ordinary data-write scope here but is deliberately NOT granted the new
-- director-only powers (years.write, tests.cancel) pending owner confirmation.

-- 0.1 Profiles: allow the canonical keys and let platform supervisors have no
-- institution. NOT VALID keeps legacy supervisor rows readable in staging while
-- preventing new ones from gaining implicit institutional access.
alter table public.profiles alter column institution_id drop not null;

alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles
  add constraint profiles_role_check
  check (role in ('supervisor', 'director', 'admin', 'manager', 'coach'));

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

-- 0.2 Explicit supervisor -> institution access (application user.institutionAccess).
create table if not exists public.supervisor_institution_access (
  user_id uuid not null references public.profiles(id) on delete cascade,
  institution_id uuid not null references public.institutions(id) on delete cascade,
  granted_by uuid references auth.users(id),
  granted_at timestamptz not null default now(),
  primary key (user_id, institution_id)
);

create index if not exists supervisor_institution_access_institution_idx
  on public.supervisor_institution_access (institution_id);

-- 0.3 Trusted helpers. All are SECURITY DEFINER with a pinned search_path;
-- every one is explicitly revoked from PUBLIC/anon and granted to authenticated.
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
as $$ select coalesce(public.ps_current_role() in ('director', 'admin', 'manager', 'coach'), false) $$;

-- Ordinary institutional data writes: director, admin and legacy manager.
-- Coach is intentionally excluded; supervisor is platform-only.
create or replace function public.ps_is_data_admin_role()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() in ('director', 'admin', 'manager'), false) $$;

create or replace function public.ps_can_manage_institutions()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() = 'director', false) $$;

-- Director-only powers. Admin and legacy manager are intentionally excluded.
create or replace function public.ps_can_write_years()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() = 'director', false) $$;

create or replace function public.ps_can_cancel_tests()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() = 'director', false) $$;

create or replace function public.ps_can_bulk_write()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps_current_role() in ('director', 'admin', 'manager'), false) $$;

-- Explicit grant check; a NULL target never matches.
create or replace function public.ps_has_explicit_institution_access(target uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select target is not null and exists (
    select 1 from public.supervisor_institution_access a
    where a.user_id = auth.uid() and a.institution_id = target
  )
$$;

create or replace function public.ps_can_access_institution(target uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select (public.ps_is_institution_role() and target is not null and target = public.ps_institution_id())
      or (public.ps_is_platform_supervisor() and public.ps_has_explicit_institution_access(target))
$$;

-- Conversation helpers (replace 001's recursive-policy helpers with canonical
-- pinned-search_path variants; the 001 functions themselves remain untouched).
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

-- Safe numeric parse for bulk rows: never let one malformed cell abort the batch.
create or replace function public.ps_try_numeric(value text)
returns numeric language plpgsql immutable security definer set search_path = public, pg_temp
as $$
begin
  if value is null then return null; end if;
  return value::numeric;
exception when others then
  return null;
end $$;

revoke all on function public.ps_current_role() from public, anon;
revoke all on function public.ps_institution_id() from public, anon;
revoke all on function public.ps_is_platform_supervisor() from public, anon;
revoke all on function public.ps_is_institution_role() from public, anon;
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

grant execute on function public.ps_current_role() to authenticated;
grant execute on function public.ps_institution_id() to authenticated;
grant execute on function public.ps_is_platform_supervisor() to authenticated;
grant execute on function public.ps_is_institution_role() to authenticated;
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

-- 0.4 Supervisor access grants: only an institution's own director/admin/legacy
-- manager may grant or revoke; supervisors may only read their own grants.
alter table public.supervisor_institution_access enable row level security;

drop policy if exists "ps supervisor reads own grants" on public.supervisor_institution_access;
create policy "ps supervisor reads own grants" on public.supervisor_institution_access
for select using (user_id = auth.uid());

drop policy if exists "ps institution admin grants supervisor access" on public.supervisor_institution_access;
create policy "ps institution admin grants supervisor access" on public.supervisor_institution_access
for insert with check (
  exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.institution_id = supervisor_institution_access.institution_id
      and p.role in ('director', 'admin', 'manager')
  )
);

drop policy if exists "ps institution admin revokes supervisor access" on public.supervisor_institution_access;
create policy "ps institution admin revokes supervisor access" on public.supervisor_institution_access
for delete using (
  exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.institution_id = supervisor_institution_access.institution_id
      and p.role in ('director', 'admin', 'manager')
  )
);

-- Only NULL-institution supervisors may be granted explicit access.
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

revoke all on function public.ps_validate_supervisor_grant() from public, anon;
grant execute on function public.ps_validate_supervisor_grant() to authenticated;

drop trigger if exists ps_supervisor_grant_scope on public.supervisor_institution_access;
create trigger ps_supervisor_grant_scope
  before insert or update on public.supervisor_institution_access
  for each row execute function public.ps_validate_supervisor_grant();

-- -----------------------------------------------------------------------------
-- 1. TRAINING YEARS — director-only lifecycle, one active per institution
-- -----------------------------------------------------------------------------

create table if not exists public.training_years (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  label text not null,
  start_date date,
  end_date date,
  status text not null default 'draft'
    check (status in ('draft', 'active', 'closed', 'archived')),
  archived boolean not null default false,
  archived_at timestamptz,
  archived_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id),
  unique (institution_id, label)
);

-- Case-insensitive label uniqueness and exactly one active, non-archived year.
create unique index if not exists training_years_label_ci_unique
  on public.training_years (institution_id, lower(label));
create unique index if not exists training_years_one_active_per_institution
  on public.training_years (institution_id) where status = 'active' and not archived;

create index if not exists training_years_institution_status_idx
  on public.training_years (institution_id, status);

-- Archive metadata and lifecycle consistency. Archived years remain readable
-- for historical access; nothing here deletes a year or its results.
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
  else
    if new.status = 'archived' then
      raise exception 'status archived requires archived = true';
    end if;
  end if;

  if tg_op = 'UPDATE' then
    if old.archived and not new.archived then
      raise exception 'archived training years cannot be re-opened; create a new year';
    end if;
  end if;
  return new;
end $$;

revoke all on function public.ps_training_year_lifecycle() from public, anon;
grant execute on function public.ps_training_year_lifecycle() to authenticated;

drop trigger if exists ps_training_year_lifecycle_trg on public.training_years;
create trigger ps_training_year_lifecycle_trg
  before insert or update on public.training_years
  for each row execute function public.ps_training_year_lifecycle();

-- 1.1 Training-year binding on the tables that carry dated institutional data.
-- Existing rows keep NULL (additive); new writes are validated below.
alter table public.students        add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.test_results    add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.attendance      add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.sessions        add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.hooper_entries  add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.measurements    add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.student_notes   add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.rehab_handled   add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;
alter table public.training_programs add column if not exists training_year_id uuid references public.training_years(id) on delete restrict;

create index if not exists students_training_year_idx on public.students (institution_id, training_year_id);
create index if not exists test_results_training_year_idx on public.test_results (institution_id, training_year_id);
create index if not exists attendance_training_year_idx on public.attendance (institution_id, training_year_id);
create index if not exists sessions_training_year_idx on public.sessions (institution_id, training_year_id);
create index if not exists hooper_training_year_idx on public.hooper_entries (institution_id, training_year_id);
create index if not exists measurements_training_year_idx on public.measurements (institution_id, training_year_id);
create index if not exists student_notes_training_year_idx on public.student_notes (institution_id, training_year_id);
create index if not exists rehab_handled_training_year_idx on public.rehab_handled (institution_id, training_year_id);
create index if not exists training_programs_training_year_idx on public.training_programs (institution_id, training_year_id);

-- Composite validation: a row may never point at another institution's year,
-- and new data may not be attached to an archived year. Corrections of an
-- existing row that keeps the same year remain allowed (historical access).
create or replace function public.ps_validate_training_year_scope()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_institution uuid;
  v_archived boolean;
begin
  if new.training_year_id is null then
    return new;
  end if;

  select y.institution_id, y.archived
    into v_institution, v_archived
    from public.training_years y where y.id = new.training_year_id;

  if not found then
    raise exception 'training_year_id does not exist';
  end if;
  if v_institution is distinct from new.institution_id then
    raise exception 'training year belongs to a different institution';
  end if;
  if v_archived and tg_op = 'INSERT' then
    raise exception 'cannot attach new rows to an archived training year';
  end if;
  if tg_op = 'UPDATE' then
    if v_archived and old.training_year_id is distinct from new.training_year_id then
      raise exception 'cannot move a row to an archived training year';
    end if;
  end if;
  return new;
end $$;

revoke all on function public.ps_validate_training_year_scope() from public, anon;
grant execute on function public.ps_validate_training_year_scope() to authenticated;

drop trigger if exists ps_ty_scope_students on public.students;
create trigger ps_ty_scope_students before insert or update on public.students
  for each row execute function public.ps_validate_training_year_scope();

drop trigger if exists ps_ty_scope_test_results on public.test_results;
create trigger ps_ty_scope_test_results before insert or update on public.test_results
  for each row execute function public.ps_validate_training_year_scope();

drop trigger if exists ps_ty_scope_attendance on public.attendance;
create trigger ps_ty_scope_attendance before insert or update on public.attendance
  for each row execute function public.ps_validate_training_year_scope();

drop trigger if exists ps_ty_scope_sessions on public.sessions;
create trigger ps_ty_scope_sessions before insert or update on public.sessions
  for each row execute function public.ps_validate_training_year_scope();

drop trigger if exists ps_ty_scope_hooper on public.hooper_entries;
create trigger ps_ty_scope_hooper before insert or update on public.hooper_entries
  for each row execute function public.ps_validate_training_year_scope();

drop trigger if exists ps_ty_scope_measurements on public.measurements;
create trigger ps_ty_scope_measurements before insert or update on public.measurements
  for each row execute function public.ps_validate_training_year_scope();

drop trigger if exists ps_ty_scope_student_notes on public.student_notes;
create trigger ps_ty_scope_student_notes before insert or update on public.student_notes
  for each row execute function public.ps_validate_training_year_scope();

drop trigger if exists ps_ty_scope_rehab_handled on public.rehab_handled;
create trigger ps_ty_scope_rehab_handled before insert or update on public.rehab_handled
  for each row execute function public.ps_validate_training_year_scope();

drop trigger if exists ps_ty_scope_training_programs on public.training_programs;
create trigger ps_ty_scope_training_programs before insert or update on public.training_programs
  for each row execute function public.ps_validate_training_year_scope();

-- -----------------------------------------------------------------------------
-- 2. BARÈME SUR20 — 21 marks (0..20) per active test and gender
-- -----------------------------------------------------------------------------
-- Domain rules encoded here, never invented here:
--   hold (العمود القار): male = reps in 60s (higher is better);
--                         female = time in seconds (lower is better).
--   forearm / abs (including Pompe & Abdominaux): reps in 60s, higher is better.
--   navette (20m): completed Paliers, higher is better; scored independently.
-- Endpoints (expected performance values) are administrator-defined only. Blank
-- cells stay NULL. Scores are assigned only from the administrator's 0..20
-- marks; a value beyond an endpoint receives that endpoint's mark, never a new
-- number. Strength average = mean of completed active strength tests only;
-- cancelled tests are excluded, and there is no division by three when fewer
-- than three valid results exist. General average = (strength avg + Navette mark)/2.
-- Averages are computed by the application; the DB stores the exact inputs.

-- 2.1 Extend 001's barme_versions rather than replacing it. Legacy rows keep
-- system = NULL and remain untouched (pre-SUR20 history).
alter table public.barme_versions add column if not exists system text;
alter table public.barme_versions add column if not exists replaced_version_id uuid references public.barme_versions(id) on delete set null;
alter table public.barme_versions add column if not exists validation_state text not null default 'pending';
alter table public.barme_versions add column if not exists validation_warnings jsonb not null default '[]'::jsonb;
alter table public.barme_versions add column if not exists validated_at timestamptz;
alter table public.barme_versions add column if not exists validated_by uuid references auth.users(id);
alter table public.barme_versions add column if not exists activated_by uuid references auth.users(id);
alter table public.barme_versions add column if not exists archived_at timestamptz;
alter table public.barme_versions add column if not exists archived_by uuid references auth.users(id);

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'barme_versions_system_check' and conrelid = 'public.barme_versions'::regclass
  ) then
    alter table public.barme_versions
      add constraint barme_versions_system_check check (system is null or system = 'sur20');
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname = 'barme_versions_validation_state_check' and conrelid = 'public.barme_versions'::regclass
  ) then
    alter table public.barme_versions
      add constraint barme_versions_validation_state_check
      check (validation_state in ('pending', 'valid', 'invalid'));
  end if;
end $$;

-- 2.2 One active, non-archived SUR20 version per institution and gender.
create unique index if not exists sur20_barme_one_active_per_gender
  on public.barme_versions (institution_id, gender)
  where system = 'sur20' and active and not archived;
create unique index if not exists barme_one_active_nonarchived_per_gender
  on public.barme_versions (institution_id, gender)
  where active and not archived;

-- 2.3 SUR20 endpoint table: 4 active tests x 21 marks = 84 rows per version.
create table if not exists public.sur20_barme_levels (
  id uuid primary key default gen_random_uuid(),
  barme_id uuid not null references public.barme_versions(id) on delete cascade,
  institution_id uuid not null references public.institutions(id) on delete cascade,
  gender text not null check (gender in ('male', 'female')),
  test_key text not null check (test_key in ('hold', 'forearm', 'abs', 'navette')),
  mark smallint not null check (mark between 0 and 20),
  expected_value numeric(10,3),
  unit text not null check (unit in ('reps60', 'seconds', 'paliers')),
  direction text not null check (direction in ('higher', 'lower')),
  is_endpoint_defined boolean not null default false,
  validation_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz,
  unique (barme_id, test_key, mark)
);

create index if not exists sur20_levels_barme_idx on public.sur20_barme_levels (barme_id);
create index if not exists sur20_levels_institution_gender_idx
  on public.sur20_barme_levels (institution_id, gender, test_key);

alter table public.sur20_barme_levels enable row level security;

-- Units/directions are derived from the test + gender, never trusted from the
-- client. Blank endpoints are NULL, never 0.
create or replace function public.ps_sur20_level_validate()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_gender text;
  v_institution uuid;
begin
  new.unit := case
    when new.test_key = 'hold' and new.gender = 'female' then 'seconds'
    when new.test_key = 'hold' then 'reps60'
    when new.test_key in ('forearm', 'abs') then 'reps60'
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
    if new.unit in ('reps60', 'paliers') and new.expected_value <> trunc(new.expected_value) then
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

revoke all on function public.ps_sur20_level_validate() from public, anon;
grant execute on function public.ps_sur20_level_validate() to authenticated;

drop trigger if exists ps_sur20_level_validate_trg on public.sur20_barme_levels;
create trigger ps_sur20_level_validate_trg
  before insert or update on public.sur20_barme_levels
  for each row execute function public.ps_sur20_level_validate();

-- Activation guard: a SUR20 version may be activated only when all 84
-- administrator-defined endpoints exist. This prevents invented or partial scales.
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

revoke all on function public.ps_sur20_activation_guard() from public, anon;
grant execute on function public.ps_sur20_activation_guard() to authenticated;

drop trigger if exists ps_sur20_activation_guard_trg on public.barme_versions;
create trigger ps_sur20_activation_guard_trg
  before insert or update on public.barme_versions
  for each row execute function public.ps_sur20_activation_guard();

-- 2.4 Exact version binding and SUR20 fields on results. 001 already supplies
-- barme_id, barme_version, barme_gender, raw_value_num, excluded and navette.
alter table public.test_results add column if not exists barme_system text;
alter table public.test_results add column if not exists sur20_barme_id uuid references public.barme_versions(id) on delete restrict;
alter table public.test_results add column if not exists barme_unit text;
alter table public.test_results add column if not exists barme_direction text;
alter table public.test_results add column if not exists mark smallint;
alter table public.test_results add column if not exists shuttles numeric;
alter table public.test_results add column if not exists source text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'test_results_mark_check' and conrelid = 'public.test_results'::regclass
  ) then
    alter table public.test_results
      add constraint test_results_mark_check check (mark between 0 and 20 or mark is null);
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname = 'test_results_barme_system_check' and conrelid = 'public.test_results'::regclass
  ) then
    alter table public.test_results
      add constraint test_results_barme_system_check check (barme_system is null or barme_system = 'sur20');
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname = 'test_results_sur20_binding_check' and conrelid = 'public.test_results'::regclass
  ) then
    alter table public.test_results
      add constraint test_results_sur20_binding_check
      check (
        barme_system is distinct from 'sur20'
        or (sur20_barme_id is not null and barme_version is not null
            and barme_gender in ('male', 'female'))
      );
  end if;
end $$;

-- Historical results keep their exact version: identity and binding columns
-- are immutable. Corrections must be new dated rows; cancellation uses the
-- director-only test_cancellations table below.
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
     or new.training_year_id is distinct from old.training_year_id then
    raise exception 'result identity/version binding is immutable; add a new dated result instead';
  end if;
  return new;
end $$;

revoke all on function public.ps_results_binding_immutable() from public, anon;
grant execute on function public.ps_results_binding_immutable() to authenticated;

drop trigger if exists ps_results_binding_immutable_trg on public.test_results;
create trigger ps_results_binding_immutable_trg
  before update on public.test_results
  for each row execute function public.ps_results_binding_immutable();

-- -----------------------------------------------------------------------------
-- 3. TEST CANCELLATION — director only, history preserved
-- -----------------------------------------------------------------------------
-- A cancellation marks a test as cancelled for one training year. Existing
-- test_results rows are NEVER deleted or rewritten by this mechanism.
create table if not exists public.test_cancellations (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  training_year_id uuid not null references public.training_years(id) on delete restrict,
  test_key text not null check (test_key in ('hold', 'forearm', 'abs', 'navette')),
  reason text,
  cancelled_by uuid not null references auth.users(id),
  cancelled_by_name text,
  cancelled_at timestamptz not null default now(),
  unique (institution_id, training_year_id, test_key)
);

create index if not exists test_cancellations_institution_year_idx
  on public.test_cancellations (institution_id, training_year_id);

alter table public.test_cancellations enable row level security;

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

revoke all on function public.ps_validate_cancellation_scope() from public, anon;
grant execute on function public.ps_validate_cancellation_scope() to authenticated;

drop trigger if exists ps_cancellation_scope_trg on public.test_cancellations;
create trigger ps_cancellation_scope_trg
  before insert or update on public.test_cancellations
  for each row execute function public.ps_validate_cancellation_scope();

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

revoke all on function public.ps_audit_cancellation() from public, anon;
grant execute on function public.ps_audit_cancellation() to authenticated;

drop trigger if exists ps_cancellation_audit_trg on public.test_cancellations;
create trigger ps_cancellation_audit_trg
  after insert on public.test_cancellations
  for each row execute function public.ps_audit_cancellation();

-- -----------------------------------------------------------------------------
-- 4. BULK RESULT ENTRY — single atomic SECURITY DEFINER RPC
-- -----------------------------------------------------------------------------
-- public.bulk_upsert_results validates the whole batch (institution, year,
-- section, enabled test, cancellation, student eligibility, active SUR20 barme
-- for the student's gender, and exact endpoint scoring) before writing anything.
-- Per-row validation failures are returned in `failures` and are not written;
-- any unexpected exception aborts the entire function call, so no partial batch
-- can survive. Per successful row, one audit_log row is appended.
-- Batch size is capped at 500 rows. No scores are invented: endpoints come only
-- from sur20_barme_levels and the assigned mark is one of 0..20.
create or replace function public.bulk_upsert_results(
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
  if p_test_key is null or p_test_key not in ('hold', 'forearm', 'abs', 'navette') then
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
      -- Blank cell: preserved as no result, never converted to zero.
      continue;
    end if;
    v_raw := public.ps_try_numeric(v_raw_text);
    if v_raw is null or v_raw < 0 then
      v_failures := v_failures || jsonb_build_object(
        'index', v_i, 'error', 'invalid_raw', 'studentId', v_student_id, 'raw', v_row -> 'raw'
      );
      continue;
    end if;

    if coalesce(v_student.gender, '') not in ('male', 'female') then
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

    -- Administrator-defined endpoints only: highest earned mark 0..20;
    -- below the first endpoint the defined 0 mark applies, above the last
    -- endpoint the defined 20 mark applies. No extrapolation.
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
    if p_test_key = 'navette' then
      v_navette := jsonb_build_object('level', v_raw, 'shuttles', v_shuttles);
    else
      v_navette := null;
    end if;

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
      case when p_test_key = 'hold' and v_barme_gender = 'female' then 'seconds'
           when p_test_key = 'navette' then 'paliers' else 'reps60' end,
      case when p_test_key = 'hold' and v_barme_gender = 'female' then 'lower' else 'higher' end,
      'sur20_endpoint', v_navette, v_shuttles,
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
      excluded = false,
      recorded_by = excluded.recorded_by,
      recorded_by_name = excluded.recorded_by_name,
      recorded_at = excluded.recorded_at,
      source = excluded.source
    returning id into v_result_id;

    insert into public.audit_log
      (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
    values
      (p_institution_id, auth.uid(), 'bulk_results_upsert', 'test_result', v_result_id,
       jsonb_build_object(
         'studentId', v_student_id, 'testKey', p_test_key, 'trainingYearId', p_training_year_id,
         'resultDate', p_date, 'raw', v_raw, 'mark', v_mark,
         'barmeId', v_barme_id, 'barmeVersion', v_barme_version, 'source', 'bulk_entry'
       ),
       'bulk_upsert_results:' || p_test_key || ':' || p_date::text);

    v_successes := v_successes || jsonb_build_object(
      'index', v_i, 'studentId', v_student_id, 'resultId', v_result_id,
      'raw', v_raw, 'mark', v_mark
    );
  end loop;

  return jsonb_build_object(
    'ok', true,
    'attempted', v_count,
    'saved', jsonb_array_length(v_successes),
    'failed', jsonb_array_length(v_failures),
    'successes', v_successes,
    'failures', v_failures
  );
end $$;

revoke all on function public.bulk_upsert_results(uuid, uuid, uuid, text, date, jsonb) from public, anon;
grant execute on function public.bulk_upsert_results(uuid, uuid, uuid, text, date, jsonb) to authenticated;

-- -----------------------------------------------------------------------------
-- 5. ROLE-SPECIFIC RLS — replace stale 001/base policy definitions by name
-- -----------------------------------------------------------------------------
-- RLS is never disabled. Legacy policy names are dropped first so permissive
-- 001 policies cannot combine via OR with the canonical ones below.
-- Supervisor receives ONLY the narrow SELECT policies declared here.
-- Coach receives SELECT on ordinary institution data plus INSERT/UPDATE on
-- Hooper and attendance only. No coach writes to measurements, notes, sessions,
-- conversations, results, BARÈME or audit. coach_notes stays owner-only.

-- --- institutions -----------------------------------------------------------
drop policy if exists "institution members read own institution" on public.institutions;
drop policy if exists "admin updates own institution" on public.institutions;
drop policy if exists "managers update own institution" on public.institutions;
drop policy if exists "ps institutions read own" on public.institutions;
drop policy if exists "ps institutions supervisor read granted" on public.institutions;
drop policy if exists "ps institutions director update" on public.institutions;

create policy "ps institutions read own" on public.institutions
for select using (public.ps_is_institution_role() and id = public.ps_institution_id());

create policy "ps institutions supervisor read granted" on public.institutions
for select using (public.ps_is_platform_supervisor() and public.ps_has_explicit_institution_access(id));

create policy "ps institutions director update" on public.institutions
for update using (public.ps_can_manage_institutions() and id = public.ps_institution_id())
with check (public.ps_can_manage_institutions() and id = public.ps_institution_id());

-- --- profiles ---------------------------------------------------------------
drop policy if exists "members read profiles in own institution" on public.profiles;
drop policy if exists "admin manages profiles in own institution" on public.profiles;
drop policy if exists "managers manage profiles in own institution" on public.profiles;
drop policy if exists "ps profiles read own institution" on public.profiles;
drop policy if exists "ps profiles supervisor self" on public.profiles;
drop policy if exists "ps profiles manage institution" on public.profiles;

create policy "ps profiles read own institution" on public.profiles
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps profiles supervisor self" on public.profiles
for select using (public.ps_is_platform_supervisor() and id = auth.uid());

create policy "ps profiles manage institution" on public.profiles
for update using (
  public.ps_current_role() in ('director', 'admin', 'manager')
  and institution_id = public.ps_institution_id()
)
with check (
  public.ps_current_role() in ('director', 'admin', 'manager')
  and institution_id = public.ps_institution_id()
);

-- --- students ---------------------------------------------------------------
drop policy if exists "members read students in own institution" on public.students;
drop policy if exists "admin manages students" on public.students;
drop policy if exists "managers manage students" on public.students;
drop policy if exists "ps students read" on public.students;
drop policy if exists "ps students write" on public.students;

create policy "ps students read" on public.students
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps students write" on public.students
for all using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- --- sections ---------------------------------------------------------------
drop policy if exists "members read sections" on public.sections;
drop policy if exists "managers manage sections" on public.sections;
drop policy if exists "ps sections read" on public.sections;
drop policy if exists "ps sections write" on public.sections;

create policy "ps sections read" on public.sections
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps sections write" on public.sections
for all using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- --- tests ------------------------------------------------------------------
drop policy if exists "members read tests" on public.tests;
drop policy if exists "admin manages tests" on public.tests;
drop policy if exists "managers manage tests" on public.tests;
drop policy if exists "ps tests read" on public.tests;
drop policy if exists "ps tests write" on public.tests;

create policy "ps tests read" on public.tests
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps tests write" on public.tests
for all using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- --- results: read for institution roles, writes for data admins only -------
-- No DELETE policy: official history is preserved; use director cancellation.
drop policy if exists "members read results" on public.test_results;
drop policy if exists "admin manages results" on public.test_results;
drop policy if exists "managers manage results" on public.test_results;
drop policy if exists "ps results read" on public.test_results;
drop policy if exists "ps results insert" on public.test_results;
drop policy if exists "ps results update" on public.test_results;

create policy "ps results read" on public.test_results
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps results insert" on public.test_results
for insert with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

create policy "ps results update" on public.test_results
for update using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- --- attendance: the coach write exception for absence management ----------
drop policy if exists "members read attendance in own institution" on public.attendance;
drop policy if exists "members record attendance in own institution" on public.attendance;
drop policy if exists "members update attendance in own institution" on public.attendance;
drop policy if exists "ps attendance read" on public.attendance;
drop policy if exists "ps attendance insert" on public.attendance;
drop policy if exists "ps attendance update" on public.attendance;

create policy "ps attendance read" on public.attendance
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps attendance insert" on public.attendance
for insert with check (
  public.ps_is_institution_role() and institution_id = public.ps_institution_id()
  and recorded_by = auth.uid()
);

create policy "ps attendance update" on public.attendance
for update using (public.ps_is_institution_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

-- --- Hooper: the other coach write exception --------------------------------
drop policy if exists "members read hooper" on public.hooper_entries;
drop policy if exists "members write hooper" on public.hooper_entries;
drop policy if exists "members update hooper" on public.hooper_entries;
drop policy if exists "ps hooper read" on public.hooper_entries;
drop policy if exists "ps hooper insert" on public.hooper_entries;
drop policy if exists "ps hooper update" on public.hooper_entries;

create policy "ps hooper read" on public.hooper_entries
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps hooper insert" on public.hooper_entries
for insert with check (
  public.ps_is_institution_role() and institution_id = public.ps_institution_id()
  and recorded_by = auth.uid()
);

create policy "ps hooper update" on public.hooper_entries
for update using (public.ps_is_institution_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

-- --- measurements / notes / rehab handling: no coach writes -----------------
drop policy if exists "members read measurements" on public.measurements;
drop policy if exists "members write measurements" on public.measurements;
drop policy if exists "members update measurements" on public.measurements;
drop policy if exists "ps measurements read" on public.measurements;
drop policy if exists "ps measurements insert" on public.measurements;
drop policy if exists "ps measurements update" on public.measurements;

create policy "ps measurements read" on public.measurements
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps measurements insert" on public.measurements
for insert with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

create policy "ps measurements update" on public.measurements
for update using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "members read student notes" on public.student_notes;
drop policy if exists "members append student notes" on public.student_notes;
drop policy if exists "ps notes read" on public.student_notes;
drop policy if exists "ps notes append" on public.student_notes;

create policy "ps notes read" on public.student_notes
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps notes append" on public.student_notes
for insert with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "members read rehab handled" on public.rehab_handled;
drop policy if exists "members mark rehab handled" on public.rehab_handled;
drop policy if exists "ps rehab read" on public.rehab_handled;
drop policy if exists "ps rehab append" on public.rehab_handled;

create policy "ps rehab read" on public.rehab_handled
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps rehab append" on public.rehab_handled
for insert with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- --- sessions: drop the base-schema coach write policies --------------------
drop policy if exists "members read sessions" on public.sessions;
drop policy if exists "coach inserts own sessions" on public.sessions;
drop policy if exists "coach updates own sessions" on public.sessions;
drop policy if exists "managers insert sessions" on public.sessions;
drop policy if exists "ps sessions read" on public.sessions;
drop policy if exists "ps sessions insert" on public.sessions;
drop policy if exists "ps sessions update" on public.sessions;

create policy "ps sessions read" on public.sessions
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps sessions insert" on public.sessions
for insert with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

create policy "ps sessions update" on public.sessions
for update using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- --- training programs ------------------------------------------------------
drop policy if exists "members read training programs" on public.training_programs;
drop policy if exists "managers manage training programs" on public.training_programs;
drop policy if exists "ps programs read" on public.training_programs;
drop policy if exists "ps programs write" on public.training_programs;

create policy "ps programs read" on public.training_programs
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps programs write" on public.training_programs
for all using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- --- BARÈME 001 tables and SUR20 levels -------------------------------------
drop policy if exists "members read barme versions" on public.barme_versions;
drop policy if exists "managers manage barme versions" on public.barme_versions;
drop policy if exists "ps barme versions read" on public.barme_versions;
drop policy if exists "ps barme versions write" on public.barme_versions;

create policy "ps barme versions read" on public.barme_versions
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps barme versions write" on public.barme_versions
for all using (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id())
with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

drop policy if exists "members read barme rows" on public.barme_rows;
drop policy if exists "managers manage barme rows" on public.barme_rows;
drop policy if exists "ps barme rows read" on public.barme_rows;
drop policy if exists "ps barme rows write" on public.barme_rows;

create policy "ps barme rows read" on public.barme_rows
for select using (
  public.ps_is_institution_role()
  and exists (
    select 1 from public.barme_versions v
    where v.id = barme_rows.barme_id and v.institution_id = public.ps_institution_id()
  )
);

create policy "ps barme rows write" on public.barme_rows
for all using (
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

drop policy if exists "ps sur20 levels read" on public.sur20_barme_levels;
drop policy if exists "ps sur20 levels write" on public.sur20_barme_levels;

create policy "ps sur20 levels read" on public.sur20_barme_levels
for select using (
  public.ps_is_institution_role()
  and exists (
    select 1 from public.barme_versions v
    where v.id = sur20_barme_levels.barme_id and v.institution_id = public.ps_institution_id()
  )
);

create policy "ps sur20 levels write" on public.sur20_barme_levels
for all using (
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

-- --- training years: institutional read, director-only lifecycle -----------
alter table public.training_years enable row level security;

drop policy if exists "ps years read institution" on public.training_years;
drop policy if exists "ps years read supervisor granted" on public.training_years;
drop policy if exists "ps years director insert" on public.training_years;
drop policy if exists "ps years director update" on public.training_years;

create policy "ps years read institution" on public.training_years
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

-- Narrow platform-supervisor read: explicit grant only, no blanket FOR ALL.
create policy "ps years read supervisor granted" on public.training_years
for select using (
  public.ps_is_platform_supervisor() and public.ps_has_explicit_institution_access(institution_id)
);

create policy "ps years director insert" on public.training_years
for insert with check (
  public.ps_can_write_years() and institution_id = public.ps_institution_id()
);

create policy "ps years director update" on public.training_years
for update using (public.ps_can_write_years() and institution_id = public.ps_institution_id())
with check (public.ps_can_write_years() and institution_id = public.ps_institution_id());

-- No DELETE policy on training_years: close/archive instead of deleting.

-- --- cancellations: read for institution roles, director insert only --------
drop policy if exists "ps cancellations read" on public.test_cancellations;
drop policy if exists "ps cancellations director insert" on public.test_cancellations;

create policy "ps cancellations read" on public.test_cancellations
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps cancellations director insert" on public.test_cancellations
for insert with check (public.ps_can_cancel_tests() and institution_id = public.ps_institution_id());

-- No UPDATE/DELETE policy on cancellations: the record is the audit trail.

-- --- audit log: append-only, no supervisor access ---------------------------
drop policy if exists "members read audit log" on public.audit_log;
drop policy if exists "members append audit log" on public.audit_log;
drop policy if exists "ps audit read" on public.audit_log;
drop policy if exists "ps audit append" on public.audit_log;

create policy "ps audit read" on public.audit_log
for select using (public.ps_is_institution_role() and institution_id = public.ps_institution_id());

create policy "ps audit append" on public.audit_log
for insert with check (public.ps_is_data_admin_role() and institution_id = public.ps_institution_id());

-- --- conversations: reads for participants; writes never for coach/supervisor
drop policy if exists "participants read conversations" on public.conversations;
drop policy if exists "members create conversations" on public.conversations;
drop policy if exists "ps conversations read" on public.conversations;
drop policy if exists "ps conversations create" on public.conversations;

create policy "ps conversations read" on public.conversations
for select using (
  public.ps_is_institution_role()
  and institution_id = public.ps_institution_id()
  and public.ps_is_conversation_participant(id)
);

create policy "ps conversations create" on public.conversations
for insert with check (
  public.ps_is_data_admin_role()
  and institution_id = public.ps_institution_id()
  and created_by = auth.uid()
);

drop policy if exists "participants read conversation members" on public.conversation_participants;
drop policy if exists "participants add conversation members" on public.conversation_participants;
drop policy if exists "ps conversation members read" on public.conversation_participants;
drop policy if exists "ps conversation members insert" on public.conversation_participants;

create policy "ps conversation members read" on public.conversation_participants
for select using (
  user_id = auth.uid() or public.ps_is_conversation_participant(conversation_id)
);

create policy "ps conversation members insert" on public.conversation_participants
for insert with check (
  public.ps_is_data_admin_role()
  and public.ps_can_manage_conversation(conversation_id)
  and exists (
    select 1 from public.profiles p
    where p.id = conversation_participants.user_id
      and p.institution_id = public.ps_institution_id()
  )
);

drop policy if exists "participants read messages" on public.conversation_messages;
drop policy if exists "participants send messages" on public.conversation_messages;
drop policy if exists "ps messages read" on public.conversation_messages;
drop policy if exists "ps messages insert" on public.conversation_messages;

create policy "ps messages read" on public.conversation_messages
for select using (
  public.ps_is_institution_role()
  and institution_id = public.ps_institution_id()
  and public.ps_is_conversation_participant(conversation_id)
);

create policy "ps messages insert" on public.conversation_messages
for insert with check (
  public.ps_is_data_admin_role()
  and institution_id = public.ps_institution_id()
  and sender_id = auth.uid()
  and public.ps_is_conversation_participant(conversation_id)
);

drop policy if exists "users read own message receipts" on public.conversation_message_reads;
drop policy if exists "users mark own messages read" on public.conversation_message_reads;
drop policy if exists "ps receipts read" on public.conversation_message_reads;
drop policy if exists "ps receipts insert" on public.conversation_message_reads;

create policy "ps receipts read" on public.conversation_message_reads
for select using (user_id = auth.uid() or public.ps_is_message_participant(message_id));

create policy "ps receipts insert" on public.conversation_message_reads
for insert with check (
  public.ps_is_data_admin_role()
  and user_id = auth.uid()
  and public.ps_is_message_participant(message_id)
);

-- 5.1 Student-institution validation for the two coach write exceptions.
-- RLS alone does not prove that the referenced student belongs to the same
-- institution, so this SECURITY DEFINER guard is the enforcement layer.
create or replace function public.ps_validate_student_scoped_write()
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
  end if;
  return new;
end $$;

revoke all on function public.ps_validate_student_scoped_write() from public, anon;
grant execute on function public.ps_validate_student_scoped_write() to authenticated;

drop trigger if exists ps_student_scope_hooper on public.hooper_entries;
create trigger ps_student_scope_hooper
  before insert or update on public.hooper_entries
  for each row execute function public.ps_validate_student_scoped_write();

drop trigger if exists ps_student_scope_attendance on public.attendance;
create trigger ps_student_scope_attendance
  before insert or update on public.attendance
  for each row execute function public.ps_validate_student_scoped_write();

-- -----------------------------------------------------------------------------
-- 6. AUDIT APPEND-ONLY PROTECTION (kept distinct from 001's trigger)
-- -----------------------------------------------------------------------------
create or replace function public.ps_audit_append_only()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  raise exception 'audit_log is append-only: % is not allowed', tg_op;
end $$;

revoke all on function public.ps_audit_append_only() from public, anon;
grant execute on function public.ps_audit_append_only() to authenticated;

drop trigger if exists ps_audit_no_update_delete on public.audit_log;
create trigger ps_audit_no_update_delete
  before update or delete on public.audit_log
  for each row execute function public.ps_audit_append_only();

drop trigger if exists ps_audit_no_truncate on public.audit_log;
create trigger ps_audit_no_truncate
  before truncate on public.audit_log
  for each statement execute function public.ps_audit_append_only();

-- Append-only verification is empirical: staging must attempt UPDATE, DELETE
-- and TRUNCATE and confirm all three fail. A NOTICE alone proves nothing.

commit;

-- =============================================================================
-- PENDING OWNER DECISIONS — deliberately NOT encoded here
-- =============================================================================
-- 1. Legacy `manager` scope: retained for ordinary data writes and bulk entry,
--    but NOT granted years.write / tests.cancel / institutions.write. If the
--    owner confirms manager == director, add 'manager' to ps_can_write_years(),
--    ps_can_cancel_tests() and ps_can_manage_institutions() only after review.
-- 2. Platform supervisor institution creation and platform user management are
--    not implemented here; no service-role path or anon grant is introduced.
-- 3. Supervisor visibility of private institutional records beyond the two
--    narrow SELECT policies (institutions metadata and training years with an
--    explicit grant) is intentionally absent. Coach notes and conversations
--    remain inaccessible to supervisors.
-- 4. Averages (strength over completed active strength tests, Navette
--    independent, general = (strength + Navette)/2) remain an application
--    calculation; the DB stores exact bindings and inputs, never derived marks.
-- 5. Training-document replacement/deletion and BMI/Hooper interpretation rules
--    remain unresolved as in 001.
-- 6. No service_role grant, no RLS disabled, no data deletion anywhere in 002.
-- =============================================================================

