# Current Task

## Goal
- Keep the tenant transaction-data delete SQL operator-only.
- Move it out of deploy-picked `DB/dml` paths so `scripts/deploy_remote.sh` does not apply it during normal SQL deploy.
- Update the desktop-callable wrapper to use the new script location.

## Scope
- Treat `scripts/delete_transaction_data_by_tenant.sql` as the canonical operator SQL file.
- Update references from `DB/dml/delete_transaction_data_by_tenant.sql` to `scripts/delete_transaction_data_by_tenant.sql`.
- Keep `scripts/delete_transaction_data_remote.sh` as the only intended wrapper for remote execution.
- Explicitly exclude `scripts/delete_transaction_data_by_tenant.sql` from normal deploy SQL discovery.

## Non-Goals
- Do not change tenant deletion semantics.
- Do not expose the delete operation through Supabase REST/RPC or frontend code.
- Do not execute the destructive SQL.
- Do not change unrelated deploy behavior.

## Affected Files
- `specs/current-task.md`
- `scripts/delete_transaction_data_by_tenant.sql`
- `scripts/delete_transaction_data_remote.sh`
- `scripts/deploy_remote.sh`
- `scripts/export_sql_deploy_commands.sh`
- `DB/dml/delete_transaction_data_by_tenant.sql` removed from the deploy SQL tree

## Data Model / API Changes
- None.

## Validation Plan
- Run `bash -n scripts/delete_transaction_data_remote.sh`.
- Run wrapper dry-run with a sample UUID.
- Run `git diff --check`.
- Confirm deploy SQL discovery skips the operator-only script.

## Planned File Changes
- Update wrapper `sql_file` path.
- Update SQL usage comment.
- Add deploy-script exclusion for `scripts/delete_transaction_data_by_tenant.sql`.
- Update documentation/spec references.

## Final Decisions
- `scripts/delete_transaction_data_by_tenant.sql` is the canonical operator-only SQL location.
- `scripts/delete_transaction_data_remote.sh` now uploads and executes `scripts/delete_transaction_data_by_tenant.sql`.
- `scripts/deploy_remote.sh` explicitly excludes `scripts/delete_transaction_data_by_tenant.sql` from normal deploy SQL discovery.
- `scripts/export_sql_deploy_commands.sh` also excludes `scripts/delete_transaction_data_by_tenant.sql` from SQL command preview/export.
- The old `DB/dml/delete_transaction_data_by_tenant.sql` path is removed from the deploy SQL tree.
- Validation completed:
  - `bash -n scripts/deploy_remote.sh` passed
  - `bash -n scripts/export_sql_deploy_commands.sh` passed
  - `bash -n scripts/delete_transaction_data_remote.sh` passed
  - wrapper dry-run passed with sample tenant id
  - `git diff --check` passed
- The delete SQL was not executed.
