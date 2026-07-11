# Remote SQL and Vue Deploy Tool Spec

## Goal
- Provide one operator-facing deploy script for pushing SQL changes and the Vue static application to stage, local test, or production environments.
- Track deployed git versions in both the remote environment and the local development repository.
- Make stage, local test, and production builds explicit and environment-specific.

## Proposed Script
- Path: `scripts/deploy_remote.sh`
- The script should orchestrate deployment. It should not hide each high-risk stage; logs must show version resolution, SQL files, backup paths, build command, upload path, and version update.
- Environment-specific defaults should live in a settings script:
  - Path: `scripts/deploy_remote_settings.sh`
  - This file stores hostnames and PEM/key file paths.
  - It must store key paths only, never private key contents.

Implementation status:
- `scripts/deploy_remote.sh` is implemented.
- The script runs SQL planning and Vue build from the repository checkout.
- `--target` must match local `HEAD`; checkout the target commit before running the deploy script.
- The first implementation uses direct `scp` into `/var/www/vue/`, matching the current manual production deploy style.
- `REMOTE_DEPLOY_ROOT`, `REMOTE_CURRENT_LINK`, and `REMOTE_RELEASE_DIR` are configured for future staged releases, but the first implementation does not switch a remote symlink.

## CLI Contract
Required:
- `--target <git-commit>`
  - Target commit to deploy.
- `--env stage|localtest|prod`
  - Deployment environment.

Optional:
- `--current <git-commit>`
  - Current deployed version. If omitted, read from the remote version file.
- `--pem-file <path>` / `--ssh-key <path>` / `-i <path>`
  - SSH PEM/key file override. Normal keyed operation should read this from `scripts/deploy_remote_settings.sh`.
  - If `localtest` has no key configured, the script uses default SSH authentication without `-i`.
- `--host <hostname>`
  - Override host for the selected environment.
- `--dry-run`
  - Print planned commands and files without changing remote state.
- `--yes`
  - Skip confirmation prompts.

Example:

```bash
scripts/deploy_remote.sh \
  --env stage \
  --target 6967546d2925acaafcbbde34ee6b52778064b5b3
```

```bash
scripts/deploy_remote.sh \
  --env prod \
  --current 1111111111111111111111111111111111111111 \
  --target 2222222222222222222222222222222222222222
```

## Environment Settings
The deploy script should source `scripts/deploy_remote_settings.sh` before parsing defaults.

Example settings file:

```bash
SSH_USER="ubuntu"

STAGE_HOST="test.example.com"
STAGE_SSH_KEY="../test.pem"

PROD_HOST="craftbeer.aierp.jp"
PROD_SSH_KEY="../production.pem"

LOCALTEST_HOST="192.168.11.101"
LOCALTEST_SSH_KEY=""

REMOTE_APP_ROOT="/var/www/vue"
REMOTE_VERSION_FILE="/var/www/vue/version"

REMOTE_DEPLOY_ROOT="/home/ubuntu/vue_deploy"
REMOTE_CURRENT_LINK="/home/ubuntu/vue_deploy/current"
REMOTE_RELEASE_DIR="/home/ubuntu/vue_deploy/releases"
REMOTE_SQL_DIR="/home/ubuntu/sql_deploy"
REMOTE_BACKUP_DIR="/home/ubuntu/deploy_backups"

DB_CONTAINER="supabase-db"
DB_USER="postgres"
DB_NAME="postgres"

RUN_NPM_CI="1"
```

Notes:
- `REMOTE_APP_ROOT` remains `/var/www/vue` to match the existing nginx configuration.
- `REMOTE_CURRENT_LINK` and `REMOTE_RELEASE_DIR` live under `/home/ubuntu`; they are deployment/staging references, not the web root served by nginx.
- Do not require nginx to serve `/var/www/vue/current`.
- Do not commit private key material. Committing key paths such as `../production.pem` is acceptable only if those paths are developer-local and contain no secrets.
- `RUN_NPM_CI="1"` runs `npm ci` before the Vue build. Set it to `0` only if dependencies are already prepared in the repository checkout.

Host resolution:
- `--host` wins.
- Otherwise use `STAGE_HOST` when `--env stage`.
- Otherwise use `LOCALTEST_HOST` when `--env localtest`.
- Otherwise use `PROD_HOST` when `--env prod`.
- If no host is resolved, fail.

PEM/key resolution:
- CLI `--pem-file` / `--ssh-key` / `-i` wins.
- Otherwise use `STAGE_SSH_KEY` when `--env stage`.
- Otherwise use `LOCALTEST_SSH_KEY` when `--env localtest`; if it is empty or unset, use default SSH authentication and do not fall back to global `SSH_KEY`.
- Otherwise use `PROD_SSH_KEY` when `--env prod`.
- Otherwise use `SSH_KEY` for `stage` and `prod`.
- Otherwise fail for `stage` and `prod`. Do not default production deploys to a hard-coded key.

## Version Management
Remote version file:
- Path: `/var/www/vue/version`
- This is the source of truth for the remote deployed history.
- It is append-only.
- Each successful deploy appends one JSONL row.

Local version files:
- `scripts/stage_version`
- `scripts/localtest_version`
- `scripts/prod_version`
- These mirror successful deploy rows for the corresponding environment.
- They are local operational records, not the authority over the remote server.

Version row format:

```json
{"deployed_at":"2026-06-01T12:34:56+09:00","env":"stage","previous":"abc123","target":"def456","sql_backup":"/home/ubuntu/deploy_backups/stage_20260601/db.dump","app_backup":"/home/ubuntu/deploy_backups/stage_20260601/vue.tgz","status":"success"}
```

Current version resolution:
1. If `--current` is provided, use it.
2. Otherwise SSH to the selected host and read the latest successful `target` from `/var/www/vue/version`.
3. If the remote file is missing, empty, unreadable, or has no successful row, fail.
4. After resolution, validate both `current` and `target` with `git rev-parse --verify`.
5. If `current == target`, fail unless a future `--force` option is intentionally added.

## Deployment Flow
### 1. Preflight
- Validate `--env`.
- Resolve host, PEM file, current version, and target version.
- Validate git commits:

```bash
git rev-parse --verify "${current}^{commit}"
git rev-parse --verify "${target}^{commit}"
```

- Confirm working tree policy. Recommended default:
  - Allow unrelated uncommitted files only if they are not part of the build/deploy input.
  - Fail if `beeradmin_tail`, `DB`, the configured Edge Function source directory, or deploy scripts/settings have tracked or untracked changes.
  - Exclude generated `scripts/stage_version`, `scripts/localtest_version`, and `scripts/prod_version` history from deploy inputs.
  - Print conflicting paths and require the operator to commit or stash them. Do not provide an `--allow-dirty` bypass because SQL is selected from commits while Vue otherwise builds from the working tree.

### 2. SQL Diff Plan
- Retrieve changed SQL files between current and target:

```bash
git diff --name-only --diff-filter=ACMR "$current" "$target" -- '*.sql' '*.SQL'
```

- Apply deployable SQL files in deterministic dependency order:
  1. `DB/ddl/*`
  2. `DB/dml/registry_def/*`
  3. other `DB/dml/*`
  4. `DB/function/*`
  5. all remaining deployable SQL paths
- Preserve path order within each phase.
- This ensures registry definitions such as `recipe_body_schema_v2.sql` are deployed before MES recipe seeds that require them, such as `mes_recipe_highly_lively_ipa_10_b0349.sql`.

- The future script can either:
  - reuse `scripts/export_sql_deploy_commands.sh` to print operator-visible commands, or
  - implement the same SQL copy/apply behavior directly.
- If it calls `export_sql_deploy_commands.sh`, pass:

```bash
scripts/export_sql_deploy_commands.sh \
  --pem-file "$pem_file" \
  "$current" \
  "$host" \
  "$REMOTE_SQL_DIR"
```

Important:
- `export_sql_deploy_commands.sh` currently uses local working tree changes relative to `current`; the deploy script must ensure the checked-out tree or generated file list represents the `target` commit.
- The first implementation requires the repository checkout to be at `target`; this keeps build paths predictable and makes dry-run output match the manual deploy workflow.

### 3. Vue Build
Build command depends on `--env`:

```bash
case "$env" in
  stage)
    build_command="npm run build:stage"
    ;;
  localtest)
    build_command="npm run build:localtest"
    ;;
  prod)
    build_command="npm run build:prod"
    ;;
esac
```

Build steps:

```bash
cd beeradmin_tail
npm ci # optional; only if dependencies are managed during deploy
$build_command
```

Current project scripts:
- Stage build: `npm run build:stage`
- Local test build: `npm run build:localtest`
- Production build: `npm run build:prod`

Build output:
- Source: `beeradmin_tail/dist`
- Existing production deploy style:

```bash
npm run build:prod
scp -i ../production.pem -r dist/* ubuntu@craftbeer.aierp.jp:/var/www/vue/
```

- The first deploy script implementation should remain compatible with this direct-copy model.
- Packaging as a tarball can be added later for safer atomic releases, but is not required for the first version.
- If packaging is used, create the tarball from `beeradmin_tail/dist`:

```bash
tar -czf vue_dist_${env}_${target}.tgz -C beeradmin_tail/dist .
```

## Remote Backup
Backups must happen before applying SQL or replacing the app.

Remote backup directory:

```text
/home/ubuntu/deploy_backups/<env>/<timestamp>_<current>_to_<target>/
```

Database backup:

```bash
docker exec -t "$DB_CONTAINER" pg_dump -U "$DB_USER" -Fc "$DB_NAME" \
  > "$backup_dir/db_${current}.dump"
```

Vue app backup:

```bash
tar -czf "$backup_dir/vue_${current}.tgz" -C "$REMOTE_APP_ROOT" .
```

The script must print backup paths before continuing.

## Apply SQL
For each changed SQL file:
1. Copy it to the remote SQL directory.
2. Execute it with `ON_ERROR_STOP=1`.

Remote command pattern:

```bash
docker exec -i "$DB_CONTAINER" \
  psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" \
  < "$remote_sql_file"
```

If any SQL file fails:
- Stop immediately.
- Do not upload/switch Vue app.
- Append no success row.
- Print rollback guidance using the database backup path.

## Deploy Vue App
Initial deploy behavior should match the current manual production command:

```bash
cd beeradmin_tail
npm run build:prod
scp -i ../production.pem -r dist/* ubuntu@craftbeer.aierp.jp:/var/www/vue/
```

Script equivalent:

```bash
scp ${optional_key_args} -r beeradmin_tail/dist/* "${SSH_USER}@${host}:${REMOTE_APP_ROOT}/"
```

When no PEM/key is configured for `localtest`, `optional_key_args` is empty and SSH/SCP use default authentication.

Version file safety:
- Direct `scp -r dist/* /var/www/vue/` does not delete `/var/www/vue/version`, so it is compatible with the remote version file.
- If a future implementation switches to `rsync --delete`, it must exclude `/var/www/vue/version`.

Optional staging/release layout under `/home/ubuntu`:

```text
/home/ubuntu/vue_deploy/releases/<git-target>/
/home/ubuntu/vue_deploy/current -> /home/ubuntu/vue_deploy/releases/<git-target>
```

This staging layout can support rollback history without changing nginx.
If used, deploy steps are:
1. Upload tarball or copied files to `/home/ubuntu/vue_deploy/releases/<target>`.
2. Update `/home/ubuntu/vue_deploy/current`.
3. Copy files from `/home/ubuntu/vue_deploy/current/` into `/var/www/vue/`.

Example staging commands:

```bash
mkdir -p /home/ubuntu/vue_deploy/releases/<target>
```

```bash
tar -xzf /tmp/vue_dist_<target>.tgz -C /home/ubuntu/vue_deploy/releases/<target>
```

```bash
ln -sfn /home/ubuntu/vue_deploy/releases/<target> /home/ubuntu/vue_deploy/current
```

```bash
cp -R /home/ubuntu/vue_deploy/current/. /var/www/vue/
```

## Version File Update
Only after SQL and Vue deployment both succeed:
1. Append a success JSONL row to remote `/var/www/vue/version`.
2. Append the same row to local `scripts/stage_version`, `scripts/localtest_version`, or `scripts/prod_version`.

The row must include:
- deploy time
- env
- target git version
- previous git version
- database backup path
- Vue backup path
- status

Example row:

```json
{"deployed_at":"2026-06-01T12:34:56+09:00","env":"prod","previous":"abc123","target":"def456","sql_backup":"/home/ubuntu/deploy_backups/prod/20260601T123456/db_abc123.dump","app_backup":"/home/ubuntu/deploy_backups/prod/20260601T123456/vue_abc123.tgz","status":"success"}
```

## Failure And Rollback Guidance
The first version can print rollback commands rather than executing rollback automatically.

SQL failure before Vue switch:
- Restore database from backup if needed.
- No version row is appended.

Vue upload/switch failure after SQL success:
- Print database restore command.
- Print app restore command from the Vue backup tarball.
- No success row is appended.

Post-success rollback:
- Restore DB dump from the recorded backup.
- Restore `/var/www/vue` from the recorded Vue backup, or copy the previous staged release from `/home/ubuntu/vue_deploy/releases/<previous>/`.
- Append a new version row with `status:"rollback"` if rollback automation is later implemented.

## Validation Plan
- `bash -n scripts/deploy_remote.sh`
- `scripts/deploy_remote.sh --help`
- Dry-run stage deploy:

```bash
scripts/deploy_remote.sh --dry-run --env stage --target <target> --current <current>
```

- Dry-run localtest deploy:

```bash
scripts/deploy_remote.sh --dry-run --env localtest --target <target> --current <current>
```

- Dry-run prod deploy:

```bash
scripts/deploy_remote.sh --dry-run --env prod --target <target> --current <current>
```

- Confirm the dry run selects:
  - `npm run build:stage` for `--env stage`
  - `npm run build:localtest` for `--env localtest`
  - `npm run build:prod` for `--env prod`
- Confirm `--env localtest` omits `-i` when no key is configured, while `stage` and `prod` keep configured key paths.
- Confirm SQL diff is based on `current..target`.
- Confirm remote version file update is planned only after SQL and Vue success.
