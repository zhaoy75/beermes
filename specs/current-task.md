# Current Task

## Goal
- Make actual-yield production use an explicit visible date-only `実績入力日` instead of silently falling back to `now()` or hidden timestamps.
- Prevent `LOT_TIME004` chronology surprises caused by hidden/default production dates.

## Scope
- Add `実績入力日` / `Actual input date` to the actual-yield dialog on both batch entry pages.
- Persist the actual-yield input date in batch metadata for display.
- Convert `実績入力日` to JST start-of-day only when building the required `product_produce.movement_at` and `produced_at` timestamptz payloads.
- When `mes_batches.actual_start` is blank, set it to `実績入力日`.
- Show the saved `実績入力日` near actual-yield information on the batch page.

## Non-Goals
- Do not change database table definitions.
- Do not change stored function signatures.
- Do not change date-only semantics of `mes_batches.actual_start`.
- Do not relax lot chronology validation.
- Do not redesign unrelated batch or packing workflows.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchPacking.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No schema changes.
- `mes_batches.meta.actual_yield_input_date` stores the visible actual-yield input date as `YYYY-MM-DD`.
- `mes_batches.actual_start` remains a date-only business field and is only filled from `実績入力日` when it was blank.

## Validation Plan
- Run frontend type-check.
- Run scoped lint for changed Vue files.
- Validate locale JSON parses.
- Run `git diff --check`.

## Planned File Changes
- Add actual input date field to the actual-yield dialogs.
- Add actual input date state, validation, defaults, and persistence.
- Display saved actual input date near the actual-yield summary.
- Add English/Japanese locale strings.

## Final Decisions
- `実績入力日` is a visible required date-only field in the actual-yield dialogs.
- New actual-yield input defaults to the current JST date only as an editable visible value.
- Saved `mes_batches.meta.actual_yield_input_date` is used to display and prefill `実績入力日`.
- Backward-compatible reads accept old `meta.actual_yield_input_at` by normalizing it to a JST date, and saves remove that old timestamp key.
- `product_produce.movement_at` and `produced_at` are still required timestamptz payloads, so the date-only `実績入力日` is converted to JST start-of-day only at the RPC payload boundary.
- If `mes_batches.actual_start` is blank, actual-yield save fills it with `実績入力日`; the field remains date-only.
- Existing actual-yield produce movement matching includes `movement_at` minute equality, so changing only `実績入力日` recreates the production movement timestamp.

## Validation Results
- Frontend type-check (`npm run type-check` in `beeradmin_tail`): passed.
- Scoped frontend lint (`npx eslint src/views/Pages/BatchEdit.vue src/views/Pages/BatchPacking.vue`): passed.
- Locale JSON parse for `src/locales/en.json` and `src/locales/ja.json`: passed.
- `git diff --check`: passed.
- Full frontend lint (`npx eslint .` in `beeradmin_tail`): failed on pre-existing unrelated errors outside the changed files, including missing `<script lang>`, unused variables, `no-explicit-any`, and multi-word component-name violations.
- Unit tests were not run because `beeradmin_tail/package.json` has no `test` script.
