-- =============================================================================
-- PERFORMANCE SPORTIVE -- ROLE / INVITATION / STATUS / RETENTION ADDENDUM (004)
-- =============================================================================
--
-- STATUS: LOCAL PREPARATION ONLY -- NOT EXECUTED.
--   * This file has NOT been run against Supabase, staging or production.
--   * No SQL, RPC, migration or DDL from this file was executed by the
--     preparation agent. No external service was contacted.
--   * It is a reviewable deliverable for FUTURE MANUAL OWNER STAGING EXECUTION
--     only. A disposable-staging run, a diff report and EXPLICIT OWNER APPROVAL
--     are required before any production action. Nothing here authorises a
--     production deployment.
--
-- TARGET REFERENCE (preparation only): dnauaplmyccplqxfjzur
-- TARGET URL (preparation only): https://dnauaplmyccplqxfjzur.supabase.co
-- Configuration values are references only; no key of any kind is embedded in
-- this file. No service_role key, service-role client or privileged bypass is
-- created, granted or enabled here.
--
-- RELATIONSHIP TO 003:
--   migrations/003_consolidated_supabase_preparation.sql remains a HISTORICAL,
--   self-contained preparation artifact. This file is ADDITIVE: it never edits,
--   replaces or deletes 003 or any earlier SQL file. Objects use the `ps4_`
--   prefix. The gated bootstrap control from 003 is NOT enabled here; the
--   bootstrap RPC remains disabled by default and this addendum creates no
--   bootstrap path of its own.
--
-- DOCUMENTED CONSTRAINTS CARRIED FORWARD:
--   * Four official roles: supervisor, director, admin, coach. Legacy
--     `manager` is retained as historical metadata and normalised to director.
--   * Invitation tokens are stored ONLY as SHA-256 hashes; the plaintext token
--     is returned once by the issuing/rotating RPC. No email delivery exists.
--   * Membership is pending until a PLATFORM SUPERVISOR approves it; pending
--     and rejected members fail closed.
--   * Coach is read-only on institutional data; the only institutional writes
--     are Hooper and attendance. The private notebook stays owner-only.
--   * Result status is pending/performed/exempt with immutable history;
--     pending and exempt rows never enter averages or denominators.
--   * Program and year deletion are archived requests with audit preservation;
--     no hard-delete policy is introduced.
--   * Adult BMI classification only; minors keep the numeric BMI without a
--     category. Hooper muscle-pain level 7 is "very severe".
--
-- IMPORTANT RLS HONESTY NOTE:
--   PostgreSQL policies combine with OR. This additive file therefore does NOT
--   pretend to narrow the existing 003 SELECT policies. It adds fail-closed
--   DML triggers, active-member-gated policies on NEW tables, and an explicit
--   (NOT INSTALLED) replacement-policy template at the end for a future,
--   separately reviewed migration. Until that review happens, no SELECT
--   behaviour of 003 is claimed to be changed by this file.
-- =============================================================================

begin;

create extension if not exists pgcrypto;

-- =============================================================================
-- 1. FOUR OFFICIAL ROLES AND LEGACY MANAGER NORMALISATION METADATA
-- =============================================================================

create table if not exists public.ps4_role_normalization (
  legacy_role text primary key,
  canonical_role text not null check (canonical_role in ('supervisor','director','admin','coach')),
  is_legacy boolean not null default false,
  note text
);

insert into public.ps4_role_normalization (legacy_role, canonical_role, is_legacy, note)
values
  ('supervisor', 'supervisor', false, 'Official role'),
  ('director',   'director',   false, 'Official role'),
  ('admin',      'admin',      false, 'Official role'),
  ('coach',      'coach',      false, 'Official role'),
  ('manager',    'director',   true,  'Legacy value retained as metadata only; normalised to director')
on conflict (legacy_role) do nothing;

create or replace function public.ps4_normalize_role(p_role text)
returns text language sql stable security definer set search_path = public, pg_temp
as $$
  select coalesce(
    (select n.canonical_role from public.ps4_role_normalization n where n.legacy_role = p_role),
    p_role
  )
$$;

-- Additive profile metadata. Existing rows keep their historical role value;
-- membership_status defaults to 'active' for legacy rows only. Rows created by
-- ps4_accept_invitation are explicitly inserted as 'pending'.
alter table public.profiles add column if not exists legacy_role text;
alter table public.profiles add column if not exists normalized_role text;
alter table public.profiles add column if not exists membership_status text not null default 'active';

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'ps4_profiles_membership_status_check'
      and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles add constraint ps4_profiles_membership_status_check
      check (membership_status in ('pending','active','rejected'));
  end if;
end $$;

create or replace function public.ps4_current_membership_status()
returns text language sql stable security definer set search_path = public, pg_temp
as $$ select membership_status from public.profiles where id = auth.uid() $$;

/** No profile, pending or rejected membership returns false (fail closed). */
create or replace function public.ps4_is_active_member()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select coalesce(public.ps4_current_membership_status() = 'active', false) $$;

-- =============================================================================
-- 2. FOUR-ROLE INVITATION MATRIX
-- =============================================================================

create table if not exists public.ps4_invitation_matrix (
  inviter_role text not null check (inviter_role in ('supervisor','director','admin','coach')),
  invited_role text not null check (invited_role in ('supervisor','director','admin','coach')),
  allowed boolean not null,
  note text,
  primary key (inviter_role, invited_role)
);

insert into public.ps4_invitation_matrix (inviter_role, invited_role, allowed, note)
values
  ('supervisor','supervisor', false, 'Supervisor escalation is not self-service'),
  ('supervisor','director',   true,  'Supervisor may invite a director'),
  ('supervisor','admin',      true,  'Supervisor may invite an admin'),
  ('supervisor','coach',      true,  'Supervisor may invite a coach'),
  ('director','supervisor',   false, 'Institution roles cannot invite a platform supervisor'),
  ('director','director',     false, 'No peer escalation'),
  ('director','admin',        true,  'Director may invite an admin'),
  ('director','coach',        true,  'Director may invite a coach'),
  ('admin','supervisor',      false, 'Institution roles cannot invite a platform supervisor'),
  ('admin','director',        false, 'Admin cannot invite above own role'),
  ('admin','admin',           false, 'No peer escalation'),
  ('admin','coach',           true,  'Admin may invite a coach'),
  ('coach','supervisor',      false, 'Coach cannot invite'),
  ('coach','director',        false, 'Coach cannot invite'),
  ('coach','admin',           false, 'Coach cannot invite'),
  ('coach','coach',           false, 'Coach cannot invite')
on conflict (inviter_role, invited_role) do nothing;

create or replace function public.ps4_can_invite(p_inviter_role text, p_invited_role text)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select coalesce(
    (select m.allowed
       from public.ps4_invitation_matrix m
      where m.inviter_role = public.ps4_normalize_role(p_inviter_role)
        and m.invited_role = public.ps4_normalize_role(p_invited_role)),
    false
  )
$$;

-- =============================================================================
-- 3. INVITATIONS: HASHED TOKENS, TTL, RESEND / CANCEL / SINGLE USE
-- =============================================================================

create table if not exists public.ps4_invitations (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  invited_by uuid not null references auth.users(id) on delete restrict,
  invited_role text not null check (invited_role in ('supervisor','director','admin','coach')),
  legacy_role text,
  email text not null,
  full_name text,
  token_hash text not null unique check (char_length(token_hash) = 64),
  issued_at timestamptz not null default now(),
  expires_at timestamptz not null,
  resend_count integer not null default 0 check (resend_count >= 0),
  max_resends integer not null default 3 check (max_resends between 0 and 10),
  last_resent_at timestamptz,
  use_count integer not null default 0 check (use_count in (0,1)),
  status text not null default 'pending'
    check (status in ('pending','accepted','cancelled','expired')),
  accepted_at timestamptz,
  cancelled_at timestamptz,
  cancelled_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  check (expires_at > issued_at)
);
create index if not exists ps4_invitations_institution_status_idx
  on public.ps4_invitations (institution_id, status);
create index if not exists ps4_invitations_issued_idx
  on public.ps4_invitations (issued_at desc);

/** SHA-256 hex of a token. The plaintext token is never stored. */
create or replace function public.ps4_hash_token(p_token text)
returns text language sql immutable security definer set search_path = public, pg_temp
as $$ select encode(digest(coalesce(p_token, ''), 'sha256'), 'hex') $$;

create or replace function public.ps4_invitation_expire()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if new.status = 'pending' and new.expires_at <= now() then
    new.status := 'expired';
  end if;
  return new;
end $$;

drop trigger if exists ps4_invitation_expire_trg on public.ps4_invitations;
create trigger ps4_invitation_expire_trg
  before insert or update on public.ps4_invitations
  for each row execute function public.ps4_invitation_expire();

/** Issue an invitation. Returns the plaintext token ONCE; no email is sent. */
create or replace function public.ps4_issue_invitation(
  p_institution_id uuid,
  p_invited_role text,
  p_email text,
  p_full_name text default null,
  p_ttl_minutes integer default 1440
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_role text;
  v_token text;
  v_id uuid;
  v_expiry timestamptz;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if not public.ps4_is_active_member() then
    raise exception 'pending or rejected memberships cannot issue invitations';
  end if;
  v_role := public.ps4_normalize_role(p_invited_role);
  if not public.ps4_can_invite(public.ps_current_role(), v_role) then
    raise exception 'invitation role is not permitted for this inviter';
  end if;
  if not public.ps_can_access_institution(p_institution_id) then
    raise exception 'institution scope required for invitation';
  end if;
  if nullif(btrim(coalesce(p_email, '')), '') is null then
    raise exception 'invitation email is required';
  end if;
  if p_ttl_minutes is null or p_ttl_minutes < 1 or p_ttl_minutes > 10080 then
    raise exception 'invitation TTL must be between 1 and 10080 minutes';
  end if;

  v_token := encode(gen_random_bytes(24), 'hex');
  v_expiry := now() + make_interval(mins => p_ttl_minutes);

  insert into public.ps4_invitations (
    institution_id, invited_by, invited_role, legacy_role, email, full_name,
    token_hash, issued_at, expires_at
  ) values (
    p_institution_id, auth.uid(), v_role,
    case when p_invited_role is distinct from v_role then p_invited_role else null end,
    btrim(p_email), nullif(btrim(coalesce(p_full_name, '')), ''),
    public.ps4_hash_token(v_token), now(), v_expiry
  ) returning id into v_id;

  insert into public.audit_log
    (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
  values
    (p_institution_id, auth.uid(), 'invitation_issued', 'ps4_invitation', v_id,
     jsonb_build_object('invitedRole', v_role, 'email', btrim(p_email),
                        'tokenHash', public.ps4_hash_token(v_token),
                        'expiresAt', v_expiry),
     'hash only; no email delivery performed');

  return jsonb_build_object(
    'invitationId', v_id,
    'token', v_token,
    'expiresAt', v_expiry,
    'emailDelivered', false,
    'tokenStored', 'hash_only'
  );
end $$;

/** Resend rotates the token hash, resets TTL and increments the resend count. */
create or replace function public.ps4_resend_invitation(p_invitation_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_inv public.ps4_invitations%rowtype;
  v_token text;
  v_expiry timestamptz;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if not public.ps4_is_active_member() then
    raise exception 'pending or rejected memberships cannot resend invitations';
  end if;
  select * into v_inv from public.ps4_invitations where id = p_invitation_id for update;
  if not found then
    raise exception 'invitation not found';
  end if;
  if not public.ps_can_access_institution(v_inv.institution_id) then
    raise exception 'institution scope required';
  end if;
  if public.ps_current_role() <> 'supervisor' and v_inv.invited_by <> auth.uid() then
    raise exception 'only the original inviter or a supervisor may resend';
  end if;
  if v_inv.status = 'expired' or v_inv.expires_at <= now() then
    raise exception 'expired invitations cannot be resent; issue a new one';
  end if;
  if v_inv.status <> 'pending' or v_inv.use_count <> 0 then
    raise exception 'only an unused pending invitation can be resent';
  end if;
  if v_inv.resend_count >= v_inv.max_resends then
    raise exception 'resend limit reached';
  end if;

  v_token := encode(gen_random_bytes(24), 'hex');
  v_expiry := now() + make_interval(mins => 1440);
  update public.ps4_invitations
     set token_hash = public.ps4_hash_token(v_token),
         issued_at = now(),
         expires_at = v_expiry,
         last_resent_at = now(),
         resend_count = v_inv.resend_count + 1
   where id = v_inv.id;

  insert into public.audit_log
    (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
  values
    (v_inv.institution_id, auth.uid(), 'invitation_resent', 'ps4_invitation', v_inv.id,
     jsonb_build_object('resendCount', v_inv.resend_count + 1, 'expiresAt', v_expiry),
     'hashed token rotated; no email delivery performed');

  return jsonb_build_object('token', v_token, 'expiresAt', v_expiry,
                            'resendCount', v_inv.resend_count + 1,
                            'emailDelivered', false);
end $$;

/** Cancel a pending invitation. No token can be used afterwards. */
create or replace function public.ps4_cancel_invitation(
  p_invitation_id uuid,
  p_reason text default null
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_inv public.ps4_invitations%rowtype;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if not public.ps4_is_active_member() then
    raise exception 'pending or rejected memberships cannot cancel invitations';
  end if;
  select * into v_inv from public.ps4_invitations where id = p_invitation_id for update;
  if not found then
    raise exception 'invitation not found';
  end if;
  if not public.ps_can_access_institution(v_inv.institution_id) then
    raise exception 'institution scope required';
  end if;
  if public.ps_current_role() <> 'supervisor' and v_inv.invited_by <> auth.uid() then
    raise exception 'only the original inviter or a supervisor may cancel';
  end if;
  if v_inv.status <> 'pending' then
    raise exception 'only a pending invitation can be cancelled';
  end if;

  update public.ps4_invitations
     set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid()
   where id = v_inv.id;

  insert into public.audit_log
    (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
  values
    (v_inv.institution_id, auth.uid(), 'invitation_cancelled', 'ps4_invitation', v_inv.id,
     jsonb_build_object('email', v_inv.email, 'invitedRole', v_inv.invited_role),
     coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'invitation cancelled'));

  return jsonb_build_object('invitationId', v_inv.id, 'status', 'cancelled');
end $$;

-- =============================================================================
-- 4. MEMBERSHIP: PENDING / ACTIVE / REJECTED, SUPERVISOR-ONLY REVIEW
-- =============================================================================

create table if not exists public.ps4_memberships (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  role text not null check (role in ('supervisor','director','admin','coach')),
  legacy_role text,
  status text not null default 'pending' check (status in ('pending','active','rejected')),
  invitation_id uuid references public.ps4_invitations(id) on delete restrict,
  decided_by uuid references auth.users(id),
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  unique (institution_id, user_id)
);
create index if not exists ps4_memberships_status_idx
  on public.ps4_memberships (institution_id, status);

/** Accept a hashed token once. Access stays pending until supervisor review. */
create or replace function public.ps4_accept_invitation(p_token text)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_hash text;
  v_inv public.ps4_invitations%rowtype;
  v_membership_id uuid;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  v_hash := public.ps4_hash_token(p_token);
  select * into v_inv from public.ps4_invitations where token_hash = v_hash for update;
  if not found then
    raise exception 'invalid or already used invitation token';
  end if;
  if v_inv.status <> 'pending' or v_inv.use_count <> 0 or v_inv.expires_at <= now() then
    raise exception 'invitation is no longer usable';
  end if;
  if exists (
    select 1 from public.ps4_memberships
    where institution_id = v_inv.institution_id and user_id = auth.uid()
  ) then
    raise exception 'membership already exists for this institution';
  end if;

  insert into public.profiles (id, institution_id, full_name, role)
  values (auth.uid(), v_inv.institution_id,
          coalesce(nullif(btrim(coalesce(v_inv.full_name, '')), ''), 'Invited member'),
          v_inv.invited_role)
  on conflict (id) do nothing;

  update public.profiles
     set legacy_role = v_inv.legacy_role,
         normalized_role = public.ps4_normalize_role(v_inv.invited_role),
         membership_status = 'pending'
   where id = auth.uid();

  insert into public.ps4_memberships
    (institution_id, user_id, role, legacy_role, status, invitation_id)
  values
    (v_inv.institution_id, auth.uid(), v_inv.invited_role, v_inv.legacy_role,
     'pending', v_inv.id)
  returning id into v_membership_id;

  update public.ps4_invitations
     set use_count = 1, status = 'accepted', accepted_at = now()
   where id = v_inv.id;

  insert into public.audit_log
    (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
  values
    (v_inv.institution_id, auth.uid(), 'invitation_accepted_pending_approval',
     'ps4_membership', v_membership_id,
     jsonb_build_object('role', v_inv.invited_role, 'status', 'pending'),
     'no institutional access before supervisor approval');

  return jsonb_build_object('membershipId', v_membership_id,
                            'membershipStatus', 'pending', 'accessGranted', false);
end $$;

/** Supervisor-only decision: p_decision is 'approve' or 'reject'. */
create or replace function public.ps4_review_membership(
  p_membership_id uuid,
  p_decision text,
  p_reason text default null
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_mem public.ps4_memberships%rowtype;
  v_new_status text;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if not public.ps_is_platform_supervisor() then
    raise exception 'membership review is supervisor-only';
  end if;
  if not public.ps4_is_active_member() then
    raise exception 'inactive supervisors cannot review memberships';
  end if;
  if p_decision not in ('approve','reject') then
    raise exception 'decision must be approve or reject';
  end if;
  v_new_status := case when p_decision = 'approve' then 'active' else 'rejected' end;

  select * into v_mem from public.ps4_memberships where id = p_membership_id for update;
  if not found then
    raise exception 'membership not found';
  end if;
  if v_mem.status <> 'pending' then
    raise exception 'only pending memberships can be reviewed';
  end if;

  update public.ps4_memberships
     set status = v_new_status, decided_by = auth.uid(), decided_at = now()
   where id = v_mem.id;
  update public.profiles
     set membership_status = v_new_status
   where id = v_mem.user_id;

  insert into public.audit_log
    (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
  values
    (v_mem.institution_id, auth.uid(), 'membership_' || p_decision,
     'ps4_membership', v_mem.id,
     jsonb_build_object('userId', v_mem.user_id, 'role', v_mem.role,
                        'status', v_new_status),
     coalesce(nullif(btrim(coalesce(p_reason, '')), ''),
              'supervisor membership review'));

  return jsonb_build_object('membershipId', v_mem.id, 'membershipStatus', v_new_status);
end $$;

-- =============================================================================
-- 5. RESULT STATUS, STATUS HISTORY AND ELIGIBLE DENOMINATORS
-- =============================================================================

-- Existing rows are treated as performed; new rows may be pending or exempt.
alter table public.test_results add column if not exists result_status text not null default 'performed';

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'ps4_test_results_status_check'
      and conrelid = 'public.test_results'::regclass
  ) then
    alter table public.test_results add constraint ps4_test_results_status_check
      check (result_status in ('pending','performed','exempt'));
  end if;
end $$;

create table if not exists public.ps4_result_status_history (
  id uuid primary key default gen_random_uuid(),
  result_id uuid not null references public.test_results(id) on delete restrict,
  institution_id uuid not null references public.institutions(id) on delete restrict,
  from_status text check (from_status in ('pending','performed','exempt')),
  to_status text not null check (to_status in ('pending','performed','exempt')),
  changed_by uuid not null references auth.users(id),
  reason text,
  created_at timestamptz not null default now()
);
create index if not exists ps4_result_status_history_result_idx
  on public.ps4_result_status_history (result_id, created_at);
create index if not exists ps4_result_status_history_institution_idx
  on public.ps4_result_status_history (institution_id, created_at desc);

create or replace function public.ps4_record_result_status()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.ps4_result_status_history
      (result_id, institution_id, from_status, to_status, changed_by, reason)
    values
      (new.id, new.institution_id, null,
       coalesce(new.result_status, 'performed'),
       coalesce(new.recorded_by, auth.uid()), 'initial result status');
  elsif new.result_status is distinct from old.result_status then
    insert into public.ps4_result_status_history
      (result_id, institution_id, from_status, to_status, changed_by, reason)
    values
      (new.id, new.institution_id, old.result_status, new.result_status,
       auth.uid(), 'status transition recorded by addendum 004');
  end if;
  return new;
end $$;

drop trigger if exists ps4_result_status_history_trg on public.test_results;
create trigger ps4_result_status_history_trg
  after insert or update of result_status on public.test_results
  for each row execute function public.ps4_record_result_status();

-- Averages and denominators must read this view only. Pending and exempt rows
-- (and 003's excluded flag) are never counted as zero or as attempted marks.
create or replace view public.ps4_eligible_results with (security_barrier = true) as
  select r.*
    from public.test_results r
   where r.result_status = 'performed'
     and coalesce(r.excluded, false) = false
     and public.ps4_is_active_member()
     and public.ps_can_access_institution(r.institution_id);

-- =============================================================================
-- 6. PROGRAM AND YEAR DELETION ARCHIVES WITH AUDIT PRESERVATION
-- =============================================================================

alter table public.training_years add column if not exists deletion_requested_at timestamptz;
alter table public.training_years add column if not exists deletion_requested_by uuid references auth.users(id);
alter table public.training_programs add column if not exists deletion_requested_at timestamptz;
alter table public.training_programs add column if not exists deletion_requested_by uuid references auth.users(id);

create table if not exists public.ps4_year_deletion_archive (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  year_id uuid not null references public.training_years(id) on delete restrict,
  label text not null,
  request_status text not null default 'pending'
    check (request_status in ('pending','approved','rejected')),
  requested_by uuid not null references auth.users(id),
  requested_at timestamptz not null default now(),
  decided_by uuid references auth.users(id),
  decided_at timestamptz,
  linked_record_counts jsonb not null default '{}'::jsonb,
  audit_preserved boolean not null default true,
  snapshot jsonb not null default '{}'::jsonb,
  reason text,
  unique (year_id)
);

create table if not exists public.ps4_program_deletion_archive (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete restrict,
  program_id uuid not null references public.training_programs(id) on delete restrict,
  title text not null,
  file_name text not null,
  storage_path text,
  request_status text not null default 'pending'
    check (request_status in ('pending','approved','rejected')),
  requested_by uuid not null references auth.users(id),
  requested_at timestamptz not null default now(),
  decided_by uuid references auth.users(id),
  decided_at timestamptz,
  audit_preserved boolean not null default true,
  snapshot jsonb not null default '{}'::jsonb,
  reason text
);
create index if not exists ps4_program_deletion_archive_institution_idx
  on public.ps4_program_deletion_archive (institution_id, requested_at desc);

/** Record a non-destructive year deletion request; history and audit survive. */
create or replace function public.ps4_request_year_deletion(
  p_year_id uuid,
  p_reason text default null
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_year public.training_years%rowtype;
  v_counts jsonb;
  v_archive_id uuid;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if not public.ps4_is_active_member() or not public.ps_can_write_years() then
    raise exception 'director-only year deletion request';
  end if;
  select * into v_year from public.training_years where id = p_year_id for update;
  if not found or not public.ps_can_access_institution(v_year.institution_id) then
    raise exception 'training year not found in scope';
  end if;
  if v_year.status = 'active' and not v_year.archived then
    raise exception 'archive the year before requesting deletion';
  end if;

  select jsonb_build_object(
    'students', (select count(*) from public.students s where s.training_year_id = v_year.id),
    'results', (select count(*) from public.test_results r where r.training_year_id = v_year.id),
    'attendance', (select count(*) from public.attendance a where a.training_year_id = v_year.id),
    'programs', (select count(*) from public.training_programs p where p.training_year_id = v_year.id)
  ) into v_counts;

  insert into public.ps4_year_deletion_archive
    (institution_id, year_id, label, requested_by, linked_record_counts, snapshot, reason)
  values
    (v_year.institution_id, v_year.id, v_year.label, auth.uid(), v_counts,
     to_jsonb(v_year), nullif(btrim(coalesce(p_reason, '')), ''))
  returning id into v_archive_id;

  update public.training_years
     set deletion_requested_at = coalesce(deletion_requested_at, now()),
         deletion_requested_by = coalesce(deletion_requested_by, auth.uid())
   where id = v_year.id;

  insert into public.audit_log
    (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
  values
    (v_year.institution_id, auth.uid(), 'year_deletion_requested',
     'ps4_year_deletion_archive', v_archive_id,
     jsonb_build_object('yearId', v_year.id, 'label', v_year.label,
                        'linkedRecordCounts', v_counts),
     'archive request only; no linked history deleted');

  return jsonb_build_object('archiveId', v_archive_id, 'status', 'pending',
                            'linkedRecordCounts', v_counts, 'historyDeleted', false);
end $$;

/** Record a non-destructive program deletion request (retain old metadata). */
create or replace function public.ps4_request_program_deletion(
  p_program_id uuid,
  p_reason text default null
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_program public.training_programs%rowtype;
  v_archive_id uuid;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if not public.ps4_is_active_member() or not public.ps_is_data_admin_role() then
    raise exception 'institution data-admin role required for program deletion request';
  end if;
  select * into v_program from public.training_programs where id = p_program_id for update;
  if not found or not public.ps_can_access_institution(v_program.institution_id) then
    raise exception 'training program not found in scope';
  end if;

  insert into public.ps4_program_deletion_archive
    (institution_id, program_id, title, file_name, storage_path, requested_by,
     snapshot, reason)
  values
    (v_program.institution_id, v_program.id, v_program.title, v_program.file_name,
     v_program.storage_path, auth.uid(), to_jsonb(v_program),
     nullif(btrim(coalesce(p_reason, '')), ''))
  returning id into v_archive_id;

  update public.training_programs
     set deletion_requested_at = coalesce(deletion_requested_at, now()),
         deletion_requested_by = coalesce(deletion_requested_by, auth.uid())
   where id = v_program.id;

  insert into public.audit_log
    (institution_id, actor_id, action, entity_type, entity_id, new_value, reason)
  values
    (v_program.institution_id, auth.uid(), 'program_deletion_requested',
     'ps4_program_deletion_archive', v_archive_id,
     jsonb_build_object('programId', v_program.id, 'title', v_program.title,
                        'fileName', v_program.file_name),
     'archive request only; storage object and audit history preserved');

  return jsonb_build_object('archiveId', v_archive_id, 'status', 'pending',
                            'historyDeleted', false);
end $$;

-- =============================================================================
-- 7. DOCUMENTED BMI AND HOOPER CONSTRAINTS (NO INVENTED VALUES ON MINORS)
-- =============================================================================

create table if not exists public.ps4_bmi_policy (
  policy_key text primary key check (policy_key = 'adult_only_classification'),
  minimum_age integer not null default 18 check (minimum_age = 18),
  adult_classification_enabled boolean not null default true,
  minor_classification_enabled boolean not null default false,
  note text not null,
  check (minor_classification_enabled = false)
);
insert into public.ps4_bmi_policy
  (policy_key, minimum_age, adult_classification_enabled, minor_classification_enabled, note)
values
  ('adult_only_classification', 18, true, false,
   'Adult BMI categories only from age 18; minors retain the numeric BMI with no category.')
on conflict (policy_key) do nothing;

alter table public.measurements add column if not exists age_at_measurement integer;
alter table public.measurements add column if not exists is_adult boolean;
alter table public.measurements add column if not exists bmi_classification text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'ps4_measurements_minor_no_classification'
      and conrelid = 'public.measurements'::regclass
  ) then
    alter table public.measurements add constraint ps4_measurements_minor_no_classification
      check (is_adult is not false or bmi_classification is null);
  end if;
end $$;

create table if not exists public.ps4_hooper_pain_labels (
  level smallint primary key check (level between 1 and 7),
  label text not null,
  owner_approved boolean not null default false,
  note text
);
insert into public.ps4_hooper_pain_labels (level, label, owner_approved, note)
values
  (7, 'very severe', true,
   'Documented constraint: Hooper muscle-pain level 7 means "very severe"; other labels are not invented here.')
on conflict (level) do update
  set label = excluded.label, owner_approved = true, note = excluded.note;

create or replace function public.ps4_hooper_pain_label(p_level smallint)
returns text language sql stable security definer set search_path = public, pg_temp
as $$
  select l.label from public.ps4_hooper_pain_labels l
   where l.level = p_level and l.owner_approved
$$;

-- =============================================================================
-- 8. FAIL-CLOSED DML GUARD (ADDITIVE; DOES NOT REWRITE 003 POLICIES)
-- =============================================================================

create or replace function public.ps4_fail_closed_membership()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if not public.ps4_is_active_member() then
    raise exception 'membership status % has no institutional write access',
      coalesce(public.ps4_current_membership_status(), 'missing');
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end $$;

do $$
declare
  v_table text;
begin
  -- ps4_invitations and ps4_memberships are intentionally excluded: a pending
  -- invitee must be able to accept an invitation and become pending. Those two
  -- tables have no direct write policies; writes go through the SECURITY
  -- DEFINER functions only.
  foreach v_table in array array[
    'ps4_result_status_history',
    'ps4_year_deletion_archive','ps4_program_deletion_archive',
    'test_results','attendance','hooper_entries','measurements',
    'training_programs','training_years','sections','students'
  ] loop
    if to_regclass('public.' || v_table) is not null then
      execute format('drop trigger if exists %I on public.%I',
                     'ps4_fail_closed_' || v_table, v_table);
      execute format(
        'create trigger %I before insert or update or delete on public.%I '
        || 'for each row execute function public.ps4_fail_closed_membership()',
        'ps4_fail_closed_' || v_table, v_table
      );
    end if;
  end loop;
end $$;

-- =============================================================================
-- 9. RLS AND POLICIES ON NEW TABLES (AUTHENTICATED ONLY; NO ANON/PUBLIC)
-- =============================================================================

alter table public.ps4_role_normalization        enable row level security;
alter table public.ps4_invitation_matrix         enable row level security;
alter table public.ps4_invitations               enable row level security;
alter table public.ps4_memberships               enable row level security;
alter table public.ps4_result_status_history     enable row level security;
alter table public.ps4_year_deletion_archive     enable row level security;
alter table public.ps4_program_deletion_archive  enable row level security;
alter table public.ps4_bmi_policy                enable row level security;
alter table public.ps4_hooper_pain_labels        enable row level security;

-- Reference/config tables: read-only to authenticated users; no write policy.
drop policy if exists "ps4 role normalization read" on public.ps4_role_normalization;
create policy "ps4 role normalization read" on public.ps4_role_normalization
  for select to authenticated using (true);
drop policy if exists "ps4 invitation matrix read" on public.ps4_invitation_matrix;
create policy "ps4 invitation matrix read" on public.ps4_invitation_matrix
  for select to authenticated using (true);
drop policy if exists "ps4 bmi policy read" on public.ps4_bmi_policy;
create policy "ps4 bmi policy read" on public.ps4_bmi_policy
  for select to authenticated using (true);
drop policy if exists "ps4 hooper pain labels read" on public.ps4_hooper_pain_labels;
create policy "ps4 hooper pain labels read" on public.ps4_hooper_pain_labels
  for select to authenticated using (true);

-- All invitation writes go through the SECURITY DEFINER functions above.
drop policy if exists "ps4 invitations read scoped" on public.ps4_invitations;
create policy "ps4 invitations read scoped" on public.ps4_invitations
  for select to authenticated
  using (
    public.ps4_is_active_member()
    and (
      invited_by = auth.uid()
      or public.ps_is_platform_supervisor()
      or public.ps_can_access_institution(institution_id)
    )
  );

drop policy if exists "ps4 memberships read scoped" on public.ps4_memberships;
create policy "ps4 memberships read scoped" on public.ps4_memberships
  for select to authenticated
  using (
    user_id = auth.uid()
    or (
      public.ps4_is_active_member()
      and public.ps_can_access_institution(institution_id)
    )
  );

drop policy if exists "ps4 result status history read scoped" on public.ps4_result_status_history;
create policy "ps4 result status history read scoped" on public.ps4_result_status_history
  for select to authenticated
  using (
    public.ps4_is_active_member()
    and public.ps_can_access_institution(institution_id)
  );

drop policy if exists "ps4 year deletion archive read scoped" on public.ps4_year_deletion_archive;
create policy "ps4 year deletion archive read scoped" on public.ps4_year_deletion_archive
  for select to authenticated
  using (
    public.ps4_is_active_member()
    and public.ps_can_access_institution(institution_id)
  );

drop policy if exists "ps4 program deletion archive read scoped" on public.ps4_program_deletion_archive;
create policy "ps4 program deletion archive read scoped" on public.ps4_program_deletion_archive
  for select to authenticated
  using (
    public.ps4_is_active_member()
    and public.ps_can_access_institution(institution_id)
  );

-- Existing 003 coach_notes SELECT-owner policy is unchanged here: the private
-- notebook remains owner-only with no INSERT/UPDATE/DELETE policy in 003 or 004.

revoke all on function public.ps4_normalize_role(text) from public, anon;
revoke all on function public.ps4_current_membership_status() from public, anon;
revoke all on function public.ps4_is_active_member() from public, anon;
revoke all on function public.ps4_can_invite(text, text) from public, anon;
revoke all on function public.ps4_hash_token(text) from public, anon;
revoke all on function public.ps4_invitation_expire() from public, anon;
revoke all on function public.ps4_issue_invitation(uuid, text, text, text, integer) from public, anon;
revoke all on function public.ps4_resend_invitation(uuid) from public, anon;
revoke all on function public.ps4_cancel_invitation(uuid, text) from public, anon;
revoke all on function public.ps4_accept_invitation(text) from public, anon;
revoke all on function public.ps4_review_membership(uuid, text, text) from public, anon;
revoke all on function public.ps4_record_result_status() from public, anon;
revoke all on function public.ps4_request_year_deletion(uuid, text) from public, anon;
revoke all on function public.ps4_request_program_deletion(uuid, text) from public, anon;
revoke all on function public.ps4_hooper_pain_label(smallint) from public, anon;
revoke all on function public.ps4_fail_closed_membership() from public, anon;

grant execute on function public.ps4_normalize_role(text) to authenticated;
grant execute on function public.ps4_current_membership_status() to authenticated;
grant execute on function public.ps4_is_active_member() to authenticated;
grant execute on function public.ps4_can_invite(text, text) to authenticated;
grant execute on function public.ps4_hash_token(text) to authenticated;
grant execute on function public.ps4_invitation_expire() to authenticated;
grant execute on function public.ps4_issue_invitation(uuid, text, text, text, integer) to authenticated;
grant execute on function public.ps4_resend_invitation(uuid) to authenticated;
grant execute on function public.ps4_cancel_invitation(uuid, text) to authenticated;
grant execute on function public.ps4_accept_invitation(text) to authenticated;
grant execute on function public.ps4_review_membership(uuid, text, text) to authenticated;
grant execute on function public.ps4_record_result_status() to authenticated;
grant execute on function public.ps4_request_year_deletion(uuid, text) to authenticated;
grant execute on function public.ps4_request_program_deletion(uuid, text) to authenticated;
grant execute on function public.ps4_hooper_pain_label(smallint) to authenticated;
grant execute on function public.ps4_fail_closed_membership() to authenticated;

revoke all on public.ps4_eligible_results from public, anon;
grant select on public.ps4_eligible_results to authenticated;

commit;

-- =============================================================================
-- NOT INSTALLED: POLICY REPLACEMENT TEMPLATE FOR A FUTURE REVIEWED MIGRATION
-- =============================================================================
-- 003 SELECT policies still combine with OR and are NOT narrowed by this file.
-- A future owner-approved migration must replace them by name with variants
-- that add `and public.ps4_is_active_member()` to every USING clause. Example
-- (commented out, deliberately NOT executed here):
--
--   drop policy if exists "ps3 students read" on public.students;
--   create policy "ps4 students read" on public.students
--     for select to authenticated
--     using (
--       public.ps4_is_active_member()
--       and public.ps_is_institution_role()
--       and institution_id = public.ps_institution_id()
--     );
--
-- The same review must cover coach read-only access, supervisor explicit
-- access, and the owner-only coach_notes policy. No SQL in this addendum has
-- been executed and no production action is authorised.
-- =============================================================================
