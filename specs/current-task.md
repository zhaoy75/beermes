# Current Task

## Goal
- Fix the requested hardening items from the full-system review:
  - deploy guardrails for destructive SQL
  - targeted RLS/grant tightening
  - removal of demo Edge Function and weak Supabase auth defaults

## Scope
- Remove destructive `DROP TABLE` statements from checked-in inventory DDL files.
- Add deploy-script checks that block high-risk SQL before execution or command export.
- Harden `public.industry` permissions and RLS so app roles can read but not mutate it.
- Tighten tenant-admin assertion logic to rely on tenant membership, not global/stale metadata.
- Remove direct client execute access to the risky `_upsert_movement_lines` helper while keeping `movement_save` functional.
- Disable/remove the unused `hello-world` Edge Function.
- Harden Supabase auth defaults in local config.
- Fix review findings from the first hardening pass:
  - remove direct authenticated writes to `inv_inventory`
  - make `inv_inventory` DDL tolerate older existing table shapes
  - make SQL guard matching robust to repeated whitespace

## Non-Goals
- Do not rotate leaked secrets in this pass.
- Do not redesign all movement/inventory write flows.
- Do not migrate existing production data.
- Do not refactor unrelated SQL functions.
- Do not change frontend UI behavior unless required by the targeted hardening.

## Affected Files
- `specs/current-task.md`
- `scripts/deploy_remote.sh`
- `scripts/sql_deploy_local.sh`
- `scripts/export_sql_deploy_commands.sh`
- `DB/ddl/lot.sql`
- `DB/ddl/inv_inventory.sql`
- `DB/ddl/taxreport.sql`
- `DB/ddl/industry.sql`
- `DB/ddl/industory.sql`
- `DB/function/04_public._assert_tenant_admin.sql`
- `DB/function/07_public._upsert_movement_lines.sql`
- `DB/function/31_public.movement_save.sql`
- `supabase/supabase/config.toml`
- `supabase/supabase/functions/hello-world/index.ts`
- `supabase/supabase/functions/hello-world/deno.json`

## Data Model / API Changes
- `public.industry` remains readable to `anon` and `authenticated`, but write privileges are revoked from app roles.
- `public._assert_tenant_admin()` no longer treats global JWT `role` / `is_admin` metadata as tenant-admin authority.
- `public._upsert_movement_lines(uuid, jsonb)` is no longer executable by `public`, `anon`, or `authenticated`; `public.movement_save(uuid, jsonb)` performs its line replacement internally.
- Supabase `hello-world` is removed from active function configuration.

## Validation Plan
- Run `bash -n` for changed shell scripts.
- Run deploy-script dry-run/help paths where feasible without remote access.
- Confirm destructive SQL guard detects blocked patterns.
- Run `git diff --check`.
- Run frontend type-check/build if frontend config changes require it.

## Planned File Changes
- Replace this spec with the targeted hardening scope.
- Remove destructive table drops from inventory DDL.
- Add a shared high-risk SQL pattern check to deploy scripts.
- Harden `industry` RLS/grants in both current and typo-named DDL files.
- Patch `_assert_tenant_admin`, `_upsert_movement_lines`, and `movement_save`.
- Disable/remove `hello-world` and harden auth settings.
- Tighten `inv_inventory` app-role grants and RLS to read-only for app users.
- Add `ALTER TABLE ... ADD COLUMN IF NOT EXISTS` compatibility clauses for `inv_inventory`.
- Normalize SQL guard whitespace before high-risk pattern checks.

## Final Decisions
- Removed destructive `DROP TABLE` statements from `lot` and `inv_inventory` DDL.
- Made `inv_inventory` DDL idempotent for existing foreign-key constraints.
- Added SQL deploy guard checks to the remote deploy script, local SQL deploy script, and SQL command exporter.
- The guard blocks non-temp `DROP TABLE`, `DROP ... CASCADE`, `DISABLE ROW LEVEL SECURITY`, and `GRANT ALL` to `anon` / `authenticated`.
- Hardened `public.industry` as read-only for app roles with explicit select RLS.
- Kept `inv_inventory` authenticated write privileges explicit rather than `GRANT ALL`; a full inventory-write RPC migration remains out of scope.
- Removed authenticated write privileges from `inv_inventory`; app roles now have read-only table access.
- Updated both `inv_inventory.sql` and the duplicate `taxreport.sql` inventory policy definition to use select-only RLS.
- Added compatibility columns to `inv_inventory.sql` so an older existing table can gain `lot_id` and other expected columns before constraints are checked.
- Removed global/stale JWT metadata fallback from `public._assert_tenant_admin()`.
- Revoked normal client execute access from `public._upsert_movement_lines(uuid, jsonb)`.
- Inlined movement-line replacement into `public.movement_save(uuid, jsonb)` so that RPC continues to work after helper revoke.
- Removed active `hello-world` Edge Function configuration and deleted the demo function files.
- Hardened Supabase auth defaults to minimum password length 8, mixed lower/upper/digit requirements, email confirmations enabled, secure password change enabled, and slower email resend frequency.
- Removed commented real SMTP credential values from Supabase config.
- Normalized SQL guard whitespace before matching so repeated spaces and tabs do not bypass the high-risk checks.

## Validation Results
- `bash -n scripts/deploy_remote.sh`: passed.
- `bash -n scripts/sql_deploy_local.sh`: passed.
- `bash -n scripts/export_sql_deploy_commands.sh`: passed.
- `scripts/sql_deploy_local.sh --dry-run HEAD`: passed and listed the changed SQL files without executing them.
- Manual guard check for `DROP TABLE public.foo;`: returned `blocked`.
- Manual guard check for `DROP   TABLE public.foo;`: returned `blocked`.
- `supabase/supabase/config.toml` parsed with Python `tomllib`: passed.
- Changed SQL files parsed through local PostgreSQL in rollback-only transactions: passed.
- `npm run type-check` in `beeradmin_tail`: passed.
- `npm run build-only -- --mode test` in `beeradmin_tail`: passed, with existing large chunk warnings.
- `npx eslint .` in `beeradmin_tail`: failed on existing unrelated lint errors.
- `git diff --check`: passed.
