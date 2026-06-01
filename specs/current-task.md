# Current Task

## Goal
- Add a SQL script that grants system-admin access to an existing Supabase Auth user.

## Scope
- Create a psql-compatible script under `scripts/`.
- Use the existing v1 system-admin authority model:
  - `auth.users.raw_app_meta_data.is_system_admin = true`
  - `auth.users.raw_app_meta_data.system_role = "system_admin"` by default
- Target an existing Auth user by email.
- Preserve existing app metadata.

## Non-Goals
- Do not create a Supabase Auth password user directly with SQL.
- Do not change tenant memberships.
- Do not add a `system_user_roles` table.
- Do not implement operation logs.

## Affected Files
- `specs/current-task.md`
- `scripts/add_system_admin.sql`

## Data Model / API Changes
- No schema changes.
- Updates existing `auth.users.raw_app_meta_data` only.

## Validation Plan
- Review existing system-admin specs/docs.
- Run a SQL text sanity check where feasible.
- Run `git diff --check`.

## Planned File Changes
- Add `scripts/add_system_admin.sql` with:
  - required `admin_email` psql variable
  - optional `system_role` psql variable
  - validation for missing target user
  - final verification select

## Final Decisions
- Use SQL to grant system-admin app metadata to an existing Auth user.
- Keep actual Auth user creation/password setup in Supabase Auth/Admin API because direct SQL creation depends on Supabase Auth internals.

## Validation Results
- Reviewed existing system-admin specs/docs and confirmed v1 authority uses Supabase Auth app metadata.
- Added `scripts/add_system_admin.sql`.
- `psql --version`: available (`PostgreSQL 18.4`).
- `git diff --check`: passed.
- Live psql execution was not run because Docker API access is blocked in this environment.
