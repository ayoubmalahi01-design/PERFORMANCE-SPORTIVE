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
