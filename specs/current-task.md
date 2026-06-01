# Current Task

## Goal
- Implement the remote deploy tool described in `specs/remote-sql-vue-deploy-tool.md`.

## Scope
- Add `scripts/deploy_remote.sh` to deploy SQL changes and Vue static files to test or production.
- Add `scripts/deploy_remote_settings.sh` for environment hostnames, PEM/key file paths, and remote defaults.
- Add local version history files:
  - `scripts/test_version`
  - `scripts/prod_version`
- Support deploy parameters:
  - `--target <git-commit>`
  - `--env test|prod`
  - optional `--current <git-commit>`
- Resolve current version from remote `/var/www/vue/version` when `--current` is not provided.
- Build Vue with:
  - test: `npm run build:test`
  - prod: `npm run build:prod`
- Back up remote DB and `/var/www/vue` before applying SQL or copying Vue files.
- Apply changed SQL files between current and target.
- Copy `beeradmin_tail/dist/*` to `/var/www/vue/`.
- Append deploy metadata to remote `/var/www/vue/version` and local env version file after success.

## Non-Goals
- Do not run a live deployment during validation.
- Do not change existing Vue build scripts.
- Do not change `export_sql_deploy_commands.sh` behavior.
- Do not implement automatic rollback execution.
- Do not store private key contents in the repository.

## Affected Files
- `specs/current-task.md`
- `specs/remote-sql-vue-deploy-tool.md`
- `scripts/deploy_remote.sh`
- `scripts/deploy_remote_settings.sh`
- `scripts/test_version`
- `scripts/prod_version`

## Data Model / API Changes
- No database schema changes.
- No application API changes.
- New deployment CLI contract only.

## Validation Plan
- Run `bash -n scripts/deploy_remote.sh`.
- Run `scripts/deploy_remote.sh --help`.
- Run dry-run for test with explicit current/target commits.
- Run dry-run for prod with explicit current/target commits.
- Confirm dry-run selects `npm run build:test` for test and `npm run build:prod` for prod.
- Run scoped `git diff --check`.

## Planned File Changes
- Implement option parsing, settings loading, current-version resolution, dry-run logging, SQL deploy, Vue build/deploy, backups, and version updates in `deploy_remote.sh`.
- Create editable deployment settings file with placeholder test settings and production example settings.
- Create blank JSONL-compatible local version files.
- Update spec final decisions and validation results after implementation.

## Final Decisions
- Pending implementation.

## Validation Results
- Pending implementation.
