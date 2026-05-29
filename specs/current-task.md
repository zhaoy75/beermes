# Current Task

## Goal
- Fix the ProducedBeer movement register so a ProductMoveFast movement entered as local `2026-05-28T00:00` is shown and filtered as local date `2026-05-28`, not the UTC storage date `2026-05-27`.

## Scope
- Review ProductMoveFast movement timestamp submission.
- Harden ProductMoveFast timestamp conversion so date-only manual input is treated as local midnight.
- Update the ProducedBeer movement register date display and date filters to respect local calendar-day semantics for operational timestamps.
- Keep the stored `movement_at` value as a full timestamp.

## Non-Goals
- Do not change `public.product_move`, `public.product_move_fast_post`, or the database storage type.
- Do not change the shared `AppDateTimePicker` emitted format.
- Do not rewrite unrelated date handling on other pages.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/views/Pages/ProductMoveFast.vue`
- `beeradmin_tail/src/views/Pages/ProducedBeer.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No schema or RPC contract changes.
- `inv_movements.movement_at` remains a `timestamptz` operational timestamp.
- The register UI will convert date-only filters to local-day timestamp bounds before querying.

## Validation Plan
- Run frontend type-check if feasible.
- Run ESLint on `ProducedBeer.vue` if available.
- Run `git diff --check` for touched files.

## Planned File Changes
- `beeradmin_tail/src/views/Pages/ProducedBeer.vue`
  - Format movement dates from parsed timestamps using local date parts instead of the raw ISO date prefix.
  - Query date filters with local-day start and next-day start bounds.
- `beeradmin_tail/src/views/Pages/ProductMoveFast.vue`
  - Convert `YYYY-MM-DD` movement-date input as local midnight before creating the RPC timestamp.
  - Validate invalid movement-date input before posting.

## Final Decisions
- ProductMoveFast continues to submit `movement_at` as an operational timestamp, but normalizes manual date-only input as local midnight.
- The ProducedBeer movement register now formats movement dates from parsed local date parts instead of using the raw timestamp prefix.
- The register date filters now query local-day ranges with an exclusive next-day upper bound.

## Validation Results
- `npm run type-check` passed in `beeradmin_tail`.
- `npx eslint src/views/Pages/ProductMoveFast.vue src/views/Pages/ProducedBeer.vue` passed in `beeradmin_tail`.
- `git diff --check -- specs/current-task.md beeradmin_tail/src/views/Pages/ProductMoveFast.vue beeradmin_tail/src/views/Pages/ProducedBeer.vue beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json` passed.
- Node sanity check confirmed ProductMoveFast normalization maps both local `2026-05-28` and `2026-05-28T00:00` to the same UTC instant in Asia/Tokyo.
- Node sanity check confirmed local `2026-05-28T00:00` stores as `2026-05-27T15:00:00.000Z` in Asia/Tokyo but formats back to local date `2026-05-28`.
- No unit test script is defined in `beeradmin_tail/package.json`.
