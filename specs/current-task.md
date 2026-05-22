# Current Task

## Goal
- Create `scripts/sql_deploy_local.sh` based on `scripts/export_sql_deploy_commands.sh` so changed SQL files can be deployed directly to a local development database.

## Scope
- Reuse the existing git-diff based SQL file selection behavior.
- Execute changed SQL files locally through `docker exec -i ... psql`.
- Keep the script configurable with environment variables for local DB container, PostgreSQL user, database name, and optional dry-run mode.
- Preserve deterministic deployment order from `git diff --name-only`.
- Add usage/help text and basic input validation.

## Non-Goals
- Do not change SQL files, stored functions, or function version comments.
- Do not add schema migrations or modify Supabase configuration.
- Do not change the remote command export script behavior.
- Do not start, stop, or reset Docker/Supabase services.

## Affected Files
- `specs/current-task.md`
- `scripts/sql_deploy_local.sh`

## Data Model / API Changes
- None.

## Validation Plan
- Run shell syntax validation with `bash -n` for the new script.
- Run the script help path to confirm usage text renders.
- Run a dry-run invocation against `HEAD` or another valid local commit to confirm changed-file discovery behaves without applying SQL.

## Final Decisions
- `scripts/sql_deploy_local.sh` accepts one base git commit/hash, matching the remote export script's diff source.
- The local default database container is `supabase_db_beer`, matching the local Supabase project id and existing local database docs.
- SQL execution uses `docker exec -i "$DB_CONTAINER" psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" < "$sql_file"` so deployment stops at the first SQL error.
- `--dry-run` and `DRY_RUN=1` print the exact local deploy commands without applying SQL.
- The remote `scripts/export_sql_deploy_commands.sh` was left unchanged.

## Validation Results
- `bash -n scripts/sql_deploy_local.sh` passed.
- `scripts/sql_deploy_local.sh --help` passed.
- `scripts/sql_deploy_local.sh --dry-run HEAD` passed with no changed SQL files.
- `scripts/sql_deploy_local.sh --dry-run HEAD~1` passed and printed local `docker exec ... psql` commands for changed SQL files.
- `git diff --check -- specs/current-task.md scripts/sql_deploy_local.sh` passed.
- `npm run type-check` passed in `beeradmin_tail`.
- `shellcheck` is not installed, so shell linting was not run.
- No unit test script applies to this shell-only change.
