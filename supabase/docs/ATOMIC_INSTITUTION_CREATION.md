# Atomic institution creation (Mission 3 correction)

Status: **APPLIED 2026-11-24 — HOSTED MIGRATION RECORD 20261124195454; CATALOG VERIFIED.**

This document describes the corrected `supabase/migrations/0012_atomic_institution_creation.sql`.
It supersedes the Mission 2 draft description where they differ. The hosted project was inspected read-only before application, then the migration was applied and its resulting catalog state verified.

## 1. What 0012 now does (minimal scope)

1. Neutralizes `app_private.grant_creator_access_to_new_institution()` so it returns `NEW` and does not insert a self-grant row. The existing `trg_institution_creator_access` trigger remains in place.
2. Extends `app_private.accessible_institution_ids()` so supervisors get explicit `supervisor_institution_access` rows plus institutions where `created_by = auth.uid()`. Non-supervisors keep active membership access only.
3. Replaces `app_private.role_for_institution(uuid)` so supervisors resolve to `supervisor` for explicit or creator-derived institutions; non-supervisors resolve through active membership for the requested institution.
4. Keeps `app_private.can_access_institution(uuid)` aligned with `accessible_institution_ids()`.
5. Protects `institutions.created_by` with `trg_protect_institution_created_by` (`42501` on reassignment).
6. Closes direct client institution insert (`institutions_insert WITH CHECK (false)` + `REVOKE INSERT`).
7. Preserves `institutions_update` authorization branches: `has_permission('institutions.write', id)` OR `has_permission('platform.institutions.write')`, both scoped by `can_access_institution(id)`.
8. Preserves `app.seed_institution_defaults(uuid)` institution-scoped authorization: `can_access_institution` + (`institutions.write` scoped to institution OR supervisor `platform.institutions.write`).
9. Keeps `app.create_institution(...)` as the single atomic SECURITY DEFINER RPC. It validates auth/role/permission, derives `created_by` from `auth.uid()`, inserts, seeds idempotently, and returns the row.
10. Hardens `app.grant_supervisor_access` and `app.revoke_supervisor_access` with supervisor role, `platform.users.write`, non-null args, self-grant rejection (grant), and `can_access_institution(p_institution_id)`.

## 2. What 0012 intentionally does not do

- Does **not** replace `app_private.current_role()`. Hosted/current semantics remain platform-only (`profiles.platform_role`).
- Does **not** rewrite unrelated membership transition triggers.
- Does **not** rewrite unrelated invitation, invitation-event, membership, approval, rejection, or audit policies/RPCs.
- Does **not** remove director institution update permission.
- Is included as migration 0012 in the clean 0001–0012 bootstrap. For the already populated hosted project, treat it as a separately reviewed additive patch only.
- Does **not** drop the self-grant CHECK constraint.

## 3. Creator self-grant trigger neutralization

Hosted read-only inspection (2026-11-24): `trg_institution_creator_access` invokes `app_private.grant_creator_access_to_new_institution()` and currently attempts a self-grant (`user_id = auth.uid()`, `granted_by = auth.uid()`), conflicting with the self-grant CHECK.

Correction: 0012 replaces the function in place with a trigger-safe no-op that returns `NEW`. The trigger contract is preserved; no trigger is dropped. Creator access is derived from `institutions.created_by` through `accessible_institution_ids()` and `role_for_institution()`.

## 4. Authorization helper agreement

`accessible_institution_ids()` and `role_for_institution(uuid)` agree:

- Supervisor: access/role for an institution if explicit `supervisor_institution_access` row exists **or** `institutions.created_by = auth.uid()`.
- Non-supervisor: active membership for the requested institution; no cross-institution access.

`can_access_institution(uuid)` uses `accessible_institution_ids()` and `is_active_user()`. `current_role()` remains platform-only and is not used to infer institution role from arbitrary memberships.

## 5. Seed behavior

The hosted `trg_institution_seed_defaults` / `app_private.seed_new_institution_defaults()` path is preserved by compatibility (0012 does not replace/remove it). `app.create_institution` also performs `app.seed_institution_defaults(v_institution.id)` explicitly; the seed function is idempotent (`ON CONFLICT DO NOTHING`), so duplicate execution is harmless. Seed authorization remains institution-scoped and does not use global `has_permission('institutions.write')` without institution id.

## 6. Remote assumptions and verification boundary

1. Read-only inspection found the creator-access trigger function and its trigger attachment; migration 0012 neutralized the self-grant function and preserved the trigger.
2. Read-only inspection found `app_private.role_for_institution(uuid)` and the two-argument `has_permission(text, uuid)` helper.
3. Existing trigger names/attachments were inspected before applying; post-apply catalog verification confirmed the new trigger and helper definitions.
4. The existing `institutions_update` policy was inspected and updated to preserve scoped director access and platform supervisor access.
5. `app_private.has_permission(text, uuid)` exists on the hosted project.
6. `platform.institutions.write`, `platform.users.write` are present in supervisor permissions.
7. `institutions.created_by` nullability/FK/index behavior is as assumed; existing rows with NULL created_by will not gain creator-derived access.
8. Hosted migration history now records migration 0012 as version 20261124195454.
9. `MASTER_SETUP.sql` includes 0012 for clean bootstrap projects; it must never be run against the existing populated project.
10. Coach audit/session policy changes were handled separately in hosted patches 0013 and 0014; invitation delivery remains a separate un-deployed Edge Function workflow.