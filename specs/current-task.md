# Current Task

## Goal
- Prevent production remote deploys from transferring Vue source-map files to the server.
- Keep non-production deploy behavior unchanged.
- Preserve production hidden source-map build behavior.

## Scope
- Modify `scripts/deploy_remote.sh`.
- Apply the `.map` removal only when `--env prod`.
- Remove source maps from the local `beeradmin_tail/dist` deploy artifact before the existing `scp` app transfer.
- Remove any existing `.map` files from the remote production app root after the app transfer.
- Keep test deploys able to transfer source maps for debugging.
- Update the production diagnostics spec to record the deploy behavior.

## Non-Goals
- Do not add Sentry, Rollbar, or private source-map upload yet.
- Do not change Vite source-map generation.
- Do not change SQL or Edge Function deploy behavior.
- Do not change remote app backup/version logic.
- Do not delete source maps in non-production deploys.

## Affected Files
- `specs/current-task.md`
- `specs/frontend-production-diagnostics.md`
- `scripts/deploy_remote.sh`

## Data Model / API Changes
- None.

## Validation Plan
- Run `bash -n scripts/deploy_remote.sh`.
- Run a production dry-run deploy command and confirm it prints the production source-map removal step.
- Run a test dry-run deploy command and confirm it does not print the production source-map removal step.
- Run `git diff --check`.

## Planned File Changes
- Add a production-only source-map removal step before app transfer.
- Add a production-only remote cleanup step for previously deployed `.map` files.
- Keep existing `scp` transfer behavior after maps are removed from the prod artifact.
- Update diagnostics spec with the implemented deploy exclusion.

## Final Decisions
- `scripts/deploy_remote.sh --env prod` now removes local `beeradmin_tail/dist/**/*.map` files before the existing Vue app transfer.
- `scripts/deploy_remote.sh --env prod` now removes any existing remote `*.map` files under `REMOTE_APP_ROOT` after the app transfer.
- `scripts/deploy_remote.sh --env test` keeps the existing behavior and does not remove source maps.
- Existing `scp` app transfer remains in place after production maps are removed from the local deploy artifact.
- `specs/frontend-production-diagnostics.md` now records the production deploy map removal and remote cleanup behavior.
- Validation completed:
  - `bash -n scripts/deploy_remote.sh` passed
  - production dry-run printed local `.map` removal before transfer
  - production dry-run printed remote `.map` cleanup after transfer
  - test dry-run did not print either production source-map removal step
  - `git diff --check` passed
- No real deploy was run.
