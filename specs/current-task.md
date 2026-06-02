# Current Task

## Goal
- Make actual-yield production use an explicit visible `実績入力日` timestamp instead of silently falling back to `now()` or date-only `actual_start`.
- Prevent `LOT_TIME004` chronology surprises caused by hidden/default production timestamps.

## Scope
- Add `実績入力日` / `Actual input date` to the actual-yield dialog on both batch entry pages.
- Persist the actual-yield input timestamp in batch metadata for display.
- Use the actual-yield input timestamp as `product_produce.movement_at` and `produced_at`.
- When `mes_batches.actual_start` is blank, set its date-only value from the JST date of `実績入力日`.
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
- `mes_batches.meta.actual_yield_input_at` stores the visible actual-yield input timestamp as an ISO timestamptz string.
- `mes_batches.actual_start` remains a date-only business field and is only filled from `実績入力日` when it was blank.

## Validation Plan
- Run frontend type-check.
- Run scoped lint for changed Vue files.
- Validate locale JSON parses.
- Run `git diff --check`.

## Planned File Changes
- Add actual input datetime field to the actual-yield dialogs.
- Add actual input timestamp state, validation, defaults, and persistence.
- Display saved actual input timestamp near the actual-yield summary.
- Add English/Japanese locale strings.

## Final Decisions
- `実績入力日` is a visible required datetime field in the actual-yield dialogs.
- New actual-yield input defaults to the current JST datetime only as an editable visible value.
- Saved `mes_batches.meta.actual_yield_input_at` is used to display and prefill `実績入力日`.
- `product_produce.movement_at` and `produced_at` use the explicit `実績入力日` timestamp.
- If `mes_batches.actual_start` is blank, actual-yield save fills it with the JST date from `実績入力日`; the field remains date-only.
- Existing actual-yield produce movement matching includes `movement_at` minute equality, so changing only `実績入力日` recreates the produce movement timestamp.

## Validation Results
- Frontend type-check (`npm run type-check` in `beeradmin_tail`): passed.
- Scoped frontend lint (`npx eslint src/views/Pages/BatchEdit.vue src/views/Pages/BatchPacking.vue`): passed.
- Locale JSON parse for `src/locales/en.json` and `src/locales/ja.json`: passed.
- `git diff --check`: passed.
- Full frontend lint (`npx eslint .` in `beeradmin_tail`): failed on pre-existing unrelated errors outside the changed files, including missing `<script lang>`, unused variables, `no-explicit-any`, and multi-word component-name violations.
- Unit tests were not run because `beeradmin_tail/package.json` has no `test` script.
