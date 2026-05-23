# Current Task

## Goal
- Add two local database scripts that can back up and restore tenant-scoped table rows by `tenant_id`.
- Fix tenant backup/restore script SQL so the tenant UUID works in `psql -c` commands.
- Limit backup/restore to transaction tables instead of all tenant-scoped master/configuration tables.

## Scope
- Create a backup script that accepts a tenant UUID input parameter.
- Create a restore script that accepts a tenant UUID input parameter and a backup directory.
- Use the repository's existing local Docker database conventions:
  - `DB_CONTAINER`, default `supabase_db_beer`
  - `DB_USER`, default `postgres`
  - `DB_NAME`, default `postgres`
- Include transaction tables based on `DB/dml/delete_transaction_data_by_tenant.sql` and stored-function docs.
- Store backup data outside source-controlled DB DDL/DML paths under `backups/tenant`.
- Preserve column order with a manifest so restore does not depend on later introspection order.
- Keep scripts self-contained Bash with `psql` running inside the DB container.
- Avoid `psql` variable interpolation syntax in SQL executed through `psql -c`, because it can be sent to PostgreSQL literally.
- Keep `public.entity_attr` and `public.entity_attr_set` scoped to transaction entity types `batch` and `lot`.

## Non-Goals
- Do not change database schema, stored functions, RLS policies, or frontend code.
- Do not include tables that do not have a `tenant_id` column, such as the root `tenants` row.
- Do not back up or restore Supabase Storage object files.
- Do not provide remote EC2 backup/restore automation.
- Do not refactor existing dump/deploy scripts.

## Affected Files
- `specs/current-task.md`
- `scripts/tenant_backup_local.sh`
- `scripts/tenant_restore_local.sh`

## Data Model / API Changes
- None.
- The scripts inspect table columns at runtime and copy rows from an explicit transaction table list.
- No database changes.
- Tenant UUID input is regex-validated before it is interpolated into SQL literals.

## Validation Plan
- Run both scripts with `--help`.
- Run backup script with `--dry-run` against a sample UUID.
- Run restore script with `--dry-run` against a sample UUID and a minimal temporary backup manifest.
- Run restore script with `--dry-run` against a real generated transaction backup manifest.
- Run backup script against local Docker PostgreSQL into `/tmp` to verify transaction table coverage.
- Run `bash -n` on both scripts.
- Run a static search to confirm no `:'tenant_id'` SQL remains in the tenant scripts.
- Run frontend type-check because the repo requires it before finishing.
- Run non-fixing frontend ESLint because the repo requires lint before finishing.
- Run `git diff --check` for changed files.

## Final Decisions
- Added `scripts/tenant_backup_local.sh`.
- Added `scripts/tenant_restore_local.sh`.
- Backup uses an explicit transaction table list rather than discovering every tenant-scoped table.
- Transaction backup includes tax reports/corrections/audit rows, MES batch execution rows, movement/inventory/lot rows, batch/lot entity attributes, and parent batch/lot rows.
- Backup writes:
  - `backup.env` with the source tenant and DB metadata.
  - `manifest.tsv` with schema/table/data-file/column metadata.
  - one PostgreSQL text-format TSV data file per tenant-scoped table.
- Restore requires the input tenant UUID to match `backup.env`.
- Restore requires the root `public.tenants` row to already exist because that table has `id`, not `tenant_id`, and is intentionally not part of this tenant-scoped backup.
- Restore deletes and reloads manifest tables in one transaction using `session_replication_role=replica`, so it must run as a DB role allowed to set that value.
- Replaced `:'tenant_id'` SQL fragments with a single-quoted UUID literal assembled only after UUID validation.
- Manifest rows now include `row_filter`; restore uses that filter for deletion so mixed-use tables are not fully tenant-deleted.
- No database schema, stored function, RLS, or frontend changes were made.

## Validation Results
- `bash -n scripts/tenant_backup_local.sh` passed.
- `bash -n scripts/tenant_restore_local.sh` passed.
- `scripts/tenant_backup_local.sh --help` passed.
- `scripts/tenant_restore_local.sh --help` passed.
- `scripts/tenant_backup_local.sh --dry-run 2a231822-aa8d-452a-aa5f-9f5e4293cdaa` passed.
- `scripts/tenant_restore_local.sh --dry-run 2a231822-aa8d-452a-aa5f-9f5e4293cdaa <temporary-backup-dir>` passed.
- `scripts/tenant_restore_local.sh --dry-run 2a231822-aa8d-452a-aa5f-9f5e4293cdaa /tmp/tenant-transaction-backup-verify` passed and showed transaction-table delete/copy actions.
- `rg -n ":'tenant_id'|tenant_id=\"\$tenant_id\"" scripts/tenant_backup_local.sh scripts/tenant_restore_local.sh` found no matches.
- `scripts/tenant_backup_local.sh --output-dir /tmp/tenant-backup-verify-2a231822 --force 2a231822-aa8d-452a-aa5f-9f5e4293cdaa` passed against local Docker PostgreSQL and backed up `mes.batch_deviation` without the previous `syntax error at or near ":"`.
- `scripts/tenant_backup_local.sh --output-dir /tmp/tenant-transaction-backup-verify --force 2a231822-aa8d-452a-aa5f-9f5e4293cdaa` passed against local Docker PostgreSQL.
  - Configured transaction tables: 21.
  - Existing local tables backed up: 20.
  - Missing local table skipped: `public.mes_batch_steps`.
  - Rows backed up: 51.
  - `public.entity_attr` backed up 34 `batch`/`lot` rows.
  - `public.entity_attr_set` backed up 17 `batch`/`lot` rows.
- No unit test script was present in `beeradmin_tail/package.json` or `supabase/package.json`.
- `npm run type-check` passed in `beeradmin_tail`.
- `npx eslint .` failed in `beeradmin_tail` with 93 existing unrelated lint errors in Vue/frontend files.
- `git diff --check -- specs/current-task.md scripts/tenant_backup_local.sh scripts/tenant_restore_local.sh` passed.
- `git diff --check --no-index /dev/null scripts/tenant_backup_local.sh` produced no whitespace errors; exit status was `1` because the file is new.
- `git diff --check --no-index /dev/null scripts/tenant_restore_local.sh` produced no whitespace errors; exit status was `1` because the file is new.
- `shellcheck` was not installed.
- DB-connected restore was not run because it would modify data.
