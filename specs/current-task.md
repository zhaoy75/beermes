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
- Implemented `scripts/deploy_remote.sh` as the operator entrypoint.
- Implemented `scripts/deploy_remote_settings.sh` as the place for hostnames, PEM/key file paths, remote paths, DB container settings, and optional `RUN_NPM_CI`.
- Kept private key contents out of the repo; settings store only key paths such as `../production.pem`.
- Added blank JSONL-compatible local history files at `scripts/test_version` and `scripts/prod_version`.
- The deploy script resolves the current version from `--current` first, then from the latest successful remote `/var/www/vue/version` row.
- The deploy script validates `current` and `target` with `git rev-parse` and rejects identical versions.
- The deploy script builds from the repository checkout, not a temporary checkout, so dry-run and real deploy show the expected `beeradmin_tail` path.
- The deploy script requires `--target` to match local `HEAD`; operators must check out the target commit before deploying.
- SQL diff is computed as `current..target`; changed SQL files are applied with `psql -v ON_ERROR_STOP=1`.
- Vue build command is environment-specific:
  - test: `npm run build:test`
  - prod: `npm run build:prod`
- Vue deploy remains compatible with the current direct `scp -r dist/* ubuntu@host:/var/www/vue/` model.
- Version rows are appended only after backup, SQL apply, and Vue deploy complete successfully.

## Validation Results
- Searched existing docs/specs for deploy/version/Vue context with `rg`.
- `bash -n scripts/deploy_remote.sh`: passed.
- `scripts/deploy_remote.sh --help`: passed.
- `scripts/deploy_remote.sh --dry-run --env test --host 203.0.113.10 --pem-file ./dummy.pem --current HEAD~1 --target HEAD`: passed and selected `npm run build:test`.
- `scripts/deploy_remote.sh --dry-run --env prod --current HEAD~1 --target HEAD`: passed and selected `npm run build:prod`.
- Scoped `git diff --check`: passed.
- `beeradmin_tail` has no `test` script in `package.json`.
- `npm run type-check` in `beeradmin_tail`: passed.
- `./node_modules/.bin/eslint .` in `beeradmin_tail`: failed on existing project-wide Vue/TypeScript lint errors outside this task scope, including `vue/block-lang`, `@typescript-eslint/no-unused-vars`, `@typescript-eslint/no-explicit-any`, and `vue/multi-word-component-names`.
- Updated after dry-run path review: remove temporary checkout behavior and validate that local `HEAD` equals `--target`.
- Re-ran test dry-run after the path correction and confirmed it prints `/Users/zhao/dev/other/beer/beeradmin_tail`.
- Verified a non-checked-out target fails with `target commit must be checked out locally before deploy`.
