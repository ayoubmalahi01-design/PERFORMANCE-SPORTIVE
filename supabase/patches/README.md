# Hosted-project additive patches

These files are separate from the clean-install migration chain. They are
prepared for the existing Performance Sportive project. Migrations 0012, 0013 and 0014 have been applied and verified.

## Required order

1. `../migrations/0012_atomic_institution_creation.sql` was applied to the
   existing project after preflight. It supplies the missing
   `app.create_institution` RPC and repairs creator-derived supervisor scope.
2. `0013_coach_sessions_audit_notebook.sql` was applied after confirming the
   hosted coach permission catalog and policies. The coach permission catalog
   lacked `sessions.write` and `audit.read`, and the sessions insert policy did
   not constrain coach attribution. The hosted notebook table already has
   `institution_id NOT NULL` and owner-only policies, so those policies were
   left unchanged.

`0013` also narrows the supervisor audit RPC to metadata-only entity types.
3. `0014_sessions_rls_initplan_fix.sql` was applied after the Performance
   Advisor showed that 0013 introduced one extra initplan warning. It wraps
   `auth.uid()` in a scalar SELECT; the initplan count returned to 16.

Do not run `MASTER_SETUP.sql` against the populated hosted project. Do not replay
migrations `0001`–`0012` there.
