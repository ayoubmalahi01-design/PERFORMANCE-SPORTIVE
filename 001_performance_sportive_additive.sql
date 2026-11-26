-- =============================================================================
-- PERFORMANCE SPORTIVE — additive migration (LOCAL PREPARATION ONLY)
-- =============================================================================
-- This file is NOT executed by the application. It is a reviewable, idempotent
-- migration intended to bring the existing schema in
--   database/supabase/schema.sql
-- in line with the model implemented in application/src/lib/db.js.
--
-- Rules honoured here:
--   * Additive only: no table or column is dropped, no data is deleted.
--   * Idempotent: every statement can be re-run safely.
--   * Blanks are preserved as NULL (BARÈME, Hooper, measurements).
--   * Historical results are bound to a BARÈME version id + version number.
--   * Institution isolation is enforced with RLS on every new table.
--   * Audit log is append-only (trigger blocks UPDATE/DELETE).
--
-- Run this only against a disposable/staging Supabase project after review.
-- Do not run it against production without a security review and a backup.
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- 0. Helper functions (institution scope + role checks)
-- -----------------------------------------------------------------------------

create or replace function public.current_institution_id()
returns uuid language sql stable security definer set search_path = public
as $$ select institution_id from public.profiles where id = auth.uid() $$;

create or replace function public.current_role()
returns text language sql stable security definer set search_path = public
as $$ select role from public.profiles where id = auth.uid() $$;

create or replace function public.is_member_of(target uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select exists (
  select 1 from public.profiles
  where id = auth.uid() and institution_id = target
) $$;

create or replace function public.has_role(roles text[])
returns boolean language sql stable security definer set search_path = public
as $$ select exists (
  select 1 from public.profiles
  where id = auth.uid() and role = any(roles)
) $$;

-- Conversation helpers are SECURITY DEFINER to avoid RLS recursion between
-- conversations, participants and messages.
create or replace function public.is_conversation_participant(target uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select exists (
  select 1 from public.conversation_participants
  where conversation_id = target and user_id = auth.uid()
) $$;

create or replace function public.can_manage_conversation(target uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select exists (
  select 1 from public.conversations
  where id = target
    and created_by = auth.uid()
    and institution_id = public.current_institution_id()
) $$;

create or replace function public.is_message_participant(target uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select exists (
  select 1
  from public.conversation_messages m
  join public.conversation_participants p on p.conversation_id = m.conversation_id
  where m.id = target and p.user_id = auth.uid()
) $$;

-- -----------------------------------------------------------------------------
-- 1. Institutions: trilingual names + short code
-- -----------------------------------------------------------------------------

alter table public.institutions add column if not exists name_ar text;
alter table public.institutions add column if not exists name_fr text;
alter table public.institutions add column if not exists name_en text;
alter table public.institutions add column if not exists code text;

update public.institutions
set name_ar = coalesce(name_ar, name)
where name_ar is null;

create unique index if not exists institutions_code_unique
  on public.institutions (code) where code is not null;

-- -----------------------------------------------------------------------------
-- 2. Profiles: allow supervisor / manager / admin / coach
-- -----------------------------------------------------------------------------

alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles
  add constraint profiles_role_check
  check (role in ('supervisor', 'manager', 'admin', 'coach'));

alter table public.profiles add column if not exists is_active boolean not null default true;

-- -----------------------------------------------------------------------------
-- 3. Sections (classes / groups inside an institution)
-- -----------------------------------------------------------------------------

create table if not exists public.sections (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  name_ar text not null,
  name_fr text,
  name_en text,
  created_at timestamptz not null default now(),
  unique (institution_id, name_ar)
);

create index if not exists sections_institution_idx on public.sections (institution_id);

-- -----------------------------------------------------------------------------
-- 4. Students: bilingual names, gender, section link
-- -----------------------------------------------------------------------------

alter table public.students add column if not exists first_name_ar text;
alter table public.students add column if not exists last_name_ar text;
alter table public.students add column if not exists first_name_fr text;
alter table public.students add column if not exists last_name_fr text;
alter table public.students add column if not exists gender text;
alter table public.students add column if not exists section_id uuid references public.sections(id);

-- `full_name` was mandatory in the initial schema; the application composes the
-- display name from the four name columns, so the legacy column is relaxed
-- (not dropped) for additive compatibility.
alter table public.students alter column full_name drop not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'students_gender_check'
  ) then
    alter table public.students
      add constraint students_gender_check
      check (gender in ('male', 'female') or gender is null);
  end if;
end $$;

create index if not exists students_section_idx on public.students (section_id);

-- -----------------------------------------------------------------------------
-- 5. Tests: stable key, trilingual names, duration
-- -----------------------------------------------------------------------------

alter table public.tests add column if not exists test_key text;
alter table public.tests add column if not exists name_ar text;
alter table public.tests add column if not exists name_fr text;
alter table public.tests add column if not exists name_en text;
alter table public.tests add column if not exists duration_seconds integer;
alter table public.tests add column if not exists enabled boolean not null default true;

create unique index if not exists tests_institution_key_unique
  on public.tests (institution_id, test_key) where test_key is not null;

-- -----------------------------------------------------------------------------
-- 6. BARÈME: versioned, gender-separated, blanks preserved as NULL
-- -----------------------------------------------------------------------------

create table if not exists public.barme_versions (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  gender text not null check (gender in ('male', 'female')),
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

-- At most one active table per institution and gender.
create unique index if not exists barme_one_active_per_gender
  on public.barme_versions (institution_id, gender) where active;

create table if not exists public.barme_rows (
  id uuid primary key default gen_random_uuid(),
  barme_id uuid not null references public.barme_versions(id) on delete cascade,
  row_index integer not null,
  forearm numeric,
  navette numeric,
  hold numeric,
  abs numeric,
  assigned numeric,
  unique (barme_id, row_index)
);

create index if not exists barme_rows_barme_idx on public.barme_rows (barme_id);

-- -----------------------------------------------------------------------------
-- 7. Test results: exact BARÈME binding + exclusion flag
-- -----------------------------------------------------------------------------

alter table public.test_results add column if not exists result_date date;
alter table public.test_results add column if not exists test_key text;
alter table public.test_results add column if not exists raw_value_num numeric;
alter table public.test_results add column if not exists match_method text;
alter table public.test_results add column if not exists warning text;
alter table public.test_results add column if not exists barme_id uuid references public.barme_versions(id);
alter table public.test_results add column if not exists barme_version integer;
alter table public.test_results add column if not exists barme_gender text;
alter table public.test_results add column if not exists excluded boolean not null default false;
alter table public.test_results add column if not exists navette jsonb;
alter table public.test_results add column if not exists recorded_by_name text;

-- The application stores a scalar raw value in raw_value_num; the legacy jsonb
-- column is relaxed (not dropped) so inserts remain additive.
alter table public.test_results alter column raw_value drop not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'test_results_barme_gender_check'
  ) then
    alter table public.test_results
      add constraint test_results_barme_gender_check
      check (barme_gender in ('male', 'female') or barme_gender is null);
  end if;
end $$;

create unique index if not exists test_results_student_test_date_unique
  on public.test_results (student_id, test_key, result_date)
  where test_key is not null and result_date is not null;

create index if not exists test_results_student_idx on public.test_results (student_id);
create index if not exists test_results_barme_idx on public.test_results (barme_id);

-- -----------------------------------------------------------------------------
-- 8. Attendance: late status, section, coach snapshot, lateness minutes
-- -----------------------------------------------------------------------------

alter table public.attendance add column if not exists section_id uuid references public.sections(id);
alter table public.attendance add column if not exists coach_name text;
alter table public.attendance add column if not exists minutes_late integer not null default 0;
alter table public.attendance add column if not exists updated_at timestamptz;

alter table public.attendance drop constraint if exists attendance_status_check;
alter table public.attendance
  add constraint attendance_status_check
  check (status in ('present', 'absent', 'late'));

create index if not exists attendance_student_date_idx
  on public.attendance (student_id, attendance_date);

-- -----------------------------------------------------------------------------
-- 9. Sessions: section, coach-name snapshot, date/start/end
-- -----------------------------------------------------------------------------

alter table public.sessions add column if not exists section_id uuid references public.sections(id);
alter table public.sessions add column if not exists coach_name text;
alter table public.sessions add column if not exists session_date date;
alter table public.sessions add column if not exists start_time time;
alter table public.sessions add column if not exists end_time time;
-- The application stores the computed duration snapshot (start/end difference).
-- The legacy generated `duration_minutes` column is left untouched.
alter table public.sessions add column if not exists duration_min integer;

create index if not exists sessions_institution_date_idx
  on public.sessions (institution_id, session_date);

-- -----------------------------------------------------------------------------
-- 10. Daily Hooper index (separate from tests)
-- -----------------------------------------------------------------------------

create table if not exists public.hooper_entries (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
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

create index if not exists hooper_student_date_idx
  on public.hooper_entries (student_id, entry_date);

-- -----------------------------------------------------------------------------
-- 11. Measurements / BMI (no invented weight-appropriateness categories)
-- -----------------------------------------------------------------------------

create table if not exists public.measurements (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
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

create index if not exists measurements_student_date_idx
  on public.measurements (student_id, measured_on);

-- -----------------------------------------------------------------------------
-- 12. Internal conversations (strict institution + participant isolation)
-- -----------------------------------------------------------------------------

create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  title text not null,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.conversation_participants (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  added_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

create table if not exists public.conversation_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  institution_id uuid not null references public.institutions(id) on delete cascade,
  sender_id uuid not null references auth.users(id),
  sender_name text not null,
  body text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.conversation_message_reads (
  message_id uuid not null references public.conversation_messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key (message_id, user_id)
);

create index if not exists conversation_messages_conversation_idx
  on public.conversation_messages (conversation_id, created_at);
create index if not exists conversation_participants_user_idx
  on public.conversation_participants (user_id);

-- -----------------------------------------------------------------------------
-- 13. Training program documents
-- -----------------------------------------------------------------------------

create table if not exists public.training_programs (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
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

create index if not exists training_programs_institution_idx
  on public.training_programs (institution_id, uploaded_at desc);

-- -----------------------------------------------------------------------------
-- 14. Student notes + rehabilitation handling
-- -----------------------------------------------------------------------------

create table if not exists public.student_notes (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  body text not null,
  author_id uuid not null references auth.users(id),
  author_name text,
  created_at timestamptz not null default now()
);

create index if not exists student_notes_student_idx
  on public.student_notes (student_id, created_at desc);

create table if not exists public.rehab_handled (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  triggered_at date not null,
  handled_by uuid not null references auth.users(id),
  handled_at timestamptz not null default now(),
  unique (student_id, triggered_at)
);

-- -----------------------------------------------------------------------------
-- 15. Row Level Security on all new tables
-- -----------------------------------------------------------------------------

alter table public.sections enable row level security;
alter table public.barme_versions enable row level security;
alter table public.barme_rows enable row level security;
alter table public.hooper_entries enable row level security;
alter table public.measurements enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_participants enable row level security;
alter table public.conversation_messages enable row level security;
alter table public.conversation_message_reads enable row level security;
alter table public.training_programs enable row level security;
alter table public.student_notes enable row level security;
alter table public.rehab_handled enable row level security;

-- --- Existing tables: broaden write roles to manager/admin -------------------

drop policy if exists "admin updates own institution" on public.institutions;
create policy "managers update own institution" on public.institutions
for update using (id = public.current_institution_id() and public.has_role(array['manager','admin']))
with check (id = public.current_institution_id());

drop policy if exists "admin manages profiles in own institution" on public.profiles;
create policy "managers manage profiles in own institution" on public.profiles
for all using (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']))
with check (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']));

drop policy if exists "admin manages students" on public.students;
create policy "managers manage students" on public.students
for all using (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']))
with check (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']));

drop policy if exists "admin manages tests" on public.tests;
create policy "managers manage tests" on public.tests
for all using (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']))
with check (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']));

drop policy if exists "admin manages results" on public.test_results;
create policy "managers manage results" on public.test_results
for all using (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']))
with check (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']));

-- Attendance: coaches may record and correct attendance in their institution.
drop policy if exists "members update attendance in own institution" on public.attendance;
create policy "members update attendance in own institution" on public.attendance
for update using (institution_id = public.current_institution_id())
with check (institution_id = public.current_institution_id() and recorded_by = auth.uid());

-- Sessions: managers may also schedule sessions.
drop policy if exists "managers insert sessions" on public.sessions;
create policy "managers insert sessions" on public.sessions
for insert with check (
  institution_id = public.current_institution_id()
  and public.has_role(array['manager','admin'])
);

-- --- Sections ---------------------------------------------------------------

drop policy if exists "members read sections" on public.sections;
create policy "members read sections" on public.sections
for select using (institution_id = public.current_institution_id());

drop policy if exists "managers manage sections" on public.sections;
create policy "managers manage sections" on public.sections
for all using (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']))
with check (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']));

-- --- BARÈME: read for members, write for managers only ----------------------

drop policy if exists "members read barme versions" on public.barme_versions;
create policy "members read barme versions" on public.barme_versions
for select using (institution_id = public.current_institution_id());

drop policy if exists "managers manage barme versions" on public.barme_versions;
create policy "managers manage barme versions" on public.barme_versions
for all using (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']))
with check (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']));

drop policy if exists "members read barme rows" on public.barme_rows;
create policy "members read barme rows" on public.barme_rows
for select using (
  exists (
    select 1 from public.barme_versions v
    where v.id = barme_id and v.institution_id = public.current_institution_id()
  )
);

drop policy if exists "managers manage barme rows" on public.barme_rows;
create policy "managers manage barme rows" on public.barme_rows
for all using (
  public.has_role(array['manager','admin'])
  and exists (
    select 1 from public.barme_versions v
    where v.id = barme_id and v.institution_id = public.current_institution_id()
  )
)
with check (
  public.has_role(array['manager','admin'])
  and exists (
    select 1 from public.barme_versions v
    where v.id = barme_id and v.institution_id = public.current_institution_id()
  )
);

-- --- Hooper / measurements: coaches may write, managers may correct ---------

drop policy if exists "members read hooper" on public.hooper_entries;
create policy "members read hooper" on public.hooper_entries
for select using (institution_id = public.current_institution_id());

drop policy if exists "members write hooper" on public.hooper_entries;
create policy "members write hooper" on public.hooper_entries
for insert with check (
  institution_id = public.current_institution_id() and recorded_by = auth.uid()
);

drop policy if exists "members update hooper" on public.hooper_entries;
create policy "members update hooper" on public.hooper_entries
for update using (institution_id = public.current_institution_id())
with check (institution_id = public.current_institution_id() and recorded_by = auth.uid());

drop policy if exists "members read measurements" on public.measurements;
create policy "members read measurements" on public.measurements
for select using (institution_id = public.current_institution_id());

drop policy if exists "members write measurements" on public.measurements;
create policy "members write measurements" on public.measurements
for insert with check (
  institution_id = public.current_institution_id() and recorded_by = auth.uid()
);

drop policy if exists "members update measurements" on public.measurements;
create policy "members update measurements" on public.measurements
for update using (institution_id = public.current_institution_id())
with check (institution_id = public.current_institution_id() and recorded_by = auth.uid());

-- --- Conversations: participants only, same institution ---------------------

drop policy if exists "participants read conversations" on public.conversations;
create policy "participants read conversations" on public.conversations
for select using (
  institution_id = public.current_institution_id()
  and public.is_conversation_participant(id)
);

drop policy if exists "members create conversations" on public.conversations;
create policy "members create conversations" on public.conversations
for insert with check (
  institution_id = public.current_institution_id()
  and created_by = auth.uid()
);

drop policy if exists "participants read conversation members" on public.conversation_participants;
create policy "participants read conversation members" on public.conversation_participants
for select using (
  user_id = auth.uid() or public.is_conversation_participant(conversation_id)
);

drop policy if exists "participants add conversation members" on public.conversation_participants;
create policy "participants add conversation members" on public.conversation_participants
for insert with check (
  public.can_manage_conversation(conversation_id)
  and exists (
    select 1 from public.profiles p
    where p.id = user_id and p.institution_id = public.current_institution_id()
  )
);

drop policy if exists "participants read messages" on public.conversation_messages;
create policy "participants read messages" on public.conversation_messages
for select using (
  institution_id = public.current_institution_id()
  and public.is_conversation_participant(conversation_id)
);

drop policy if exists "participants send messages" on public.conversation_messages;
create policy "participants send messages" on public.conversation_messages
for insert with check (
  institution_id = public.current_institution_id()
  and sender_id = auth.uid()
  and public.is_conversation_participant(conversation_id)
);

drop policy if exists "users read own message receipts" on public.conversation_message_reads;
create policy "users read own message receipts" on public.conversation_message_reads
for select using (user_id = auth.uid() or public.is_message_participant(message_id));

drop policy if exists "users mark own messages read" on public.conversation_message_reads;
create policy "users mark own messages read" on public.conversation_message_reads
for insert with check (
  user_id = auth.uid() and public.is_message_participant(message_id)
);

-- --- Training programs: members read, managers manage -----------------------

drop policy if exists "members read training programs" on public.training_programs;
create policy "members read training programs" on public.training_programs
for select using (institution_id = public.current_institution_id());

drop policy if exists "managers manage training programs" on public.training_programs;
create policy "managers manage training programs" on public.training_programs
for all using (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']))
with check (institution_id = public.current_institution_id() and public.has_role(array['manager','admin']));

-- --- Student notes: members read and append ---------------------------------

drop policy if exists "members read student notes" on public.student_notes;
create policy "members read student notes" on public.student_notes
for select using (institution_id = public.current_institution_id());

drop policy if exists "members append student notes" on public.student_notes;
create policy "members append student notes" on public.student_notes
for insert with check (
  institution_id = public.current_institution_id() and author_id = auth.uid()
);

-- --- Rehabilitation handling ------------------------------------------------

drop policy if exists "members read rehab handled" on public.rehab_handled;
create policy "members read rehab handled" on public.rehab_handled
for select using (institution_id = public.current_institution_id());

drop policy if exists "members mark rehab handled" on public.rehab_handled;
create policy "members mark rehab handled" on public.rehab_handled
for insert with check (
  institution_id = public.current_institution_id() and handled_by = auth.uid()
);

-- -----------------------------------------------------------------------------
-- 16. Audit log: append-only (block UPDATE / DELETE)
-- -----------------------------------------------------------------------------

create or replace function public.audit_log_append_only()
returns trigger language plpgsql as $$
begin
  raise exception 'audit_log is append-only: % is not allowed', tg_op;
end $$;

drop trigger if exists audit_log_no_update on public.audit_log;
create trigger audit_log_no_update
  before update or delete on public.audit_log
  for each row execute function public.audit_log_append_only();

create index if not exists audit_log_institution_created_idx
  on public.audit_log (institution_id, created_at desc);

commit;

-- =============================================================================
-- PENDING OWNER DECISIONS (deliberately not encoded as rules here)
-- =============================================================================
-- 1. BMI thresholds / weight-appropriateness categories: none invented; the
--    schema stores only kg, cm and the computed BMI.
-- 2. Hooper level-7 muscle-pain wording: not invented; the UI keeps it pending.
-- 3. Training-document replacement/deletion permissions: not invented; only
--    read + insert are modelled, `archived` is available for a future decision.
-- 4. Incomplete-result rules: not invented; results and averages stay nullable.
-- 5. Ambiguous BARÈME cells: preserved as NULL, warnings stored on the version.
-- 6. Manager vs admin distinction: both currently share manager permissions.
-- =============================================================================
