# Current Task

## Goal
- Extend `scripts/deploy_remote.sh` so remote deploys include Supabase Edge Function source changes.

## Scope
- Detect diffs under `supabase/supabase/functions` between the current and target commits.
- If Edge Function files changed, back up the full remote Edge Functions directory before deploying.
- Copy changed Edge Function source files to the remote Supabase Docker functions volume.
- Restart the remote Docker Compose `functions` service with:
  - `cd ~/supabase/docker`
  - `docker compose up -d --force-recreate --no-deps functions`
- Include Edge Function backup path in deployment logs and version row.
- Keep Edge Function backup/copy/delete/restart behavior no-op when there are no Edge Function diffs.
- Keep the local Edge Function source directory in one script variable instead of repeating the path literal.

## Non-Goals
- Do not change Edge Function source code.
- Do not change Docker Compose files.
- Do not introduce Supabase CLI deploy behavior.
- Do not delete unrelated remote function files outside explicit git delete diffs.

## Affected Files
- `specs/current-task.md`
- `scripts/deploy_remote.sh`
- `scripts/deploy_remote_settings.sh`

## Data Model / API Changes
- No data model changes.
- Version JSON rows include `functions_backup`, empty when there is no Edge Function diff.
- New settings:
  - `EDGE_FUNCTION_SOURCE_DIR`, default `supabase/supabase/functions`
  - `REMOTE_SUPABASE_DOCKER_DIR`, default `/home/<ssh_user>/supabase/docker`
  - `REMOTE_FUNCTIONS_DIR`, default `/home/<ssh_user>/supabase/docker/volumes/functions`

## Validation Plan
- Run `bash -n scripts/deploy_remote.sh`.
- Run `scripts/deploy_remote.sh --help`.
- Run dry-run deploy with a known current/target pair when possible.
- Run `git diff --check`.

## Planned File Changes
- Add Edge Function diff detection.
- Add diff-gated remote functions backup/deploy/restart stage.
- Add settings defaults and help text.
- Add version row field for functions backup.
- Replace repeated local Edge Function source path literals with one variable.

## Final Decisions
- `scripts/deploy_remote.sh` detects added, copied, modified, renamed, and deleted files under `supabase/supabase/functions`.
- The local Edge Function source directory is centralized as `EDGE_FUNCTION_SOURCE_DIR`, defaulting to `supabase/supabase/functions`.
- Any Edge Function diff creates a tar backup of the full remote functions volume before file deployment.
- Added, copied, modified, and renamed files are copied to the remote path relative to the functions root.
- Deleted files and renamed-away old paths are removed from the remote functions volume after the backup.
- When Edge Function files changed, the script restarts Docker Compose from `REMOTE_SUPABASE_DOCKER_DIR` with `docker compose up -d --force-recreate --no-deps functions`.
- The deploy version JSON always includes `functions_backup`; the value is empty when there was no Edge Function diff.

## Validation Results
- `bash -n scripts/deploy_remote.sh`: passed.
- `scripts/deploy_remote.sh --help`: passed; help lists `EDGE_FUNCTION_SOURCE_DIR`.
- `scripts/deploy_remote.sh --dry-run --env test --current HEAD~1 --target HEAD`: passed; this commit range had no Edge Function diffs, so the Edge Function backup/deploy stage reported no files to deploy and `functions_backup` was empty.
- `git diff --check`: passed.
- `shellcheck scripts/deploy_remote.sh`: not run because `shellcheck` is not installed in this environment.
- Full app unit tests, lint, and type-check were not run because this change is limited to the deploy shell script and settings.
