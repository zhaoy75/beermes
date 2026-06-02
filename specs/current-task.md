# Current Task

## Goal
- Add a Playwright E2E/integration test suite for the brewery operation cycle and liquor-tax amendment scenarios described in `todo.txt`.
- Make the suite runnable against a deterministic Supabase test database restored from a provided DB dump.

## Scope
- Add Playwright configuration for the Vue/Vite frontend in `beeradmin_tail`.
- Add E2E environment documentation and templates for credentials, Supabase API URL/key, and optional DB reset command.
- Add reusable Playwright fixtures/page objects for:
  - authenticated tenant login
  - batch list/edit navigation
  - batch packing
  - product movement
  - tax report list/editor
  - Supabase API assertions
- Add initial scenario specs for:
  - normal monthly/year-end cycle: batch create, batch actual, packing, movement, tax report generation for 2026-06, 2026-07, and 2027-03
  - amended report cycle after missing movement registration
  - batch tax info mistake paths for category/ABV corrections
  - movement mistake rollback paths for package/quantity corrections
  - batch add/delete amendment coverage placeholder
- Keep scenario data declarative so the DB dump can provide stable master-data codes and IDs.

## Non-Goals
- Do not implement the production business workflows themselves.
- Do not mutate production or shared staging data.
- Do not add destructive database reset behavior that runs by default.
- Do not hardcode tenant-specific credentials or service-role secrets in source files.
- Do not attempt to fully cover every movement-rule combination until the restored dump and canonical route matrix are available.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/package.json`
- `beeradmin_tail/playwright.config.ts`
- `beeradmin_tail/e2e/README.md`
- `beeradmin_tail/e2e/.env.example`
- `beeradmin_tail/e2e/global-setup.ts`
- `beeradmin_tail/e2e/fixtures/env.ts`
- `beeradmin_tail/e2e/fixtures/auth.ts`
- `beeradmin_tail/e2e/fixtures/supabase.ts`
- `beeradmin_tail/e2e/fixtures/test.ts`
- `beeradmin_tail/e2e/pages/*.ts`
- `beeradmin_tail/e2e/scenarios/operation-cycle.ts`
- `beeradmin_tail/e2e/specs/*.spec.ts`

## Data Model / API Changes
- No production data model changes.
- E2E tests read and assert existing API/database state through Supabase.
- DB reset/restore is external and opt-in through `E2E_DB_RESET_COMMAND`.

## Validation Plan
- Run `npm run type-check` in `beeradmin_tail`.
- Run `npm run lint` in `beeradmin_tail`.
- Run `npm run e2e -- --list` once Playwright dependencies are installed.
- Run full Playwright specs only after a DB dump is restored and `beeradmin_tail/e2e/.env` is configured.

## Planned File Changes
- Add Playwright dev scripts and config.
- Add environment template and README for DB dump based test setup.
- Add fixtures/page objects with strict runtime checks for required E2E environment variables.
- Add specs as opt-in tests guarded by `E2E_RUN_FULL_OPERATION_CYCLE=1` until the DB dump is available.
- Add final decisions after implementation.

## Final Decisions
- Playwright is installed as a frontend dev dependency and exposed through `npm run e2e`, `npm run e2e:list`, and `npm run e2e:ui`.
- The Playwright web server starts only when `E2E_RUN_FULL_OPERATION_CYCLE=1` is enabled, so normal discovery/disabled runs do not bind localhost or touch a database.
- `beeradmin_tail/e2e/.env` is the local E2E configuration source; `.env.example` documents the required variables.
- Full write tests are guarded by `E2E_RUN_FULL_OPERATION_CYCLE=1`.
- Optional DB reset/restore is guarded separately by both `E2E_DB_RESET_COMMAND` and `E2E_RUN_DB_RESET=1`.
- Scenario data is kept in `e2e/scenarios/operation-cycle.ts` and can be replaced through `E2E_OPERATION_SCENARIO_FILE`.
- The first implementation provides seven Playwright tests:
  - normal cycle for `2026/6`
  - normal cycle for `2026/7`
  - normal/year-end cycle for `2027/3`
  - amended report after missing movement registration
  - batch category/ABV correction amendment
  - movement package/quantity rollback amendment
  - batch add/delete amendment

## Validation Results
- `npm run type-check`: passed.
- `npm run e2e:list`: passed; seven tests discovered.
- `npm run e2e -- --reporter=list`: passed with `E2E_RUN_FULL_OPERATION_CYCLE` disabled; seven tests skipped safely.
- `npm run lint`: failed on pre-existing unrelated app lint errors in Vue components and `src/lib/supabase.ts`; no reported lint errors were in the new E2E files.
- `git diff --check`: passed.
