# Current Task

## Goal
- Add keyboard and compact batch-code search support to the Lot DAG dialog.

## Scope
- `Escape` closes the Lot DAG dialog from any entry point.
- `Ctrl+L` launches the Lot DAG dialog from the admin layout.
- The global shortcut opens the dialog without a selected batch so the user can search by batch code.
- Add a minimized search section above the DAG diagram where the user enters a batch code and loads that batch's Lot DAG.
- Existing page entry points can still pass a batch id and should preload that batch.
- Keep the existing Lot DAG graph rendering behavior: localized title/labels, batch summary, loading/error/empty states, gray consumed/void lots, small block edges, create-date label, draggable nodes, and responsive edge recalculation.

## Non-Goals
- Do not change the Lot DAG RPC, data model, or route path.
- Do not change Batch Edit, Batch Packing, movement, or inventory data loading rules outside dialog launch/search behavior.
- Do not redesign the DAG graph.
- Do not add fuzzy batch search or search-result selection UI.
- Do not change Batch Edit links for other columns/actions.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchlotdag.md`
- `beeradmin_tail/src/components/batch/BatchLotDagDialog.vue`
- `beeradmin_tail/src/components/layout/AdminLayout.vue`
- `beeradmin_tail/src/composables/useBatchLotDagDialog.ts`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No data model changes.
- No API payload changes.
- The dialog resolves searched batch code to a canonical `mes_batches.id`, then calls `batch_get_detail` and `lot_dag_get_by_batch` with that id.
- No API payload changes.

## Validation Plan
- Run targeted ESLint for changed frontend files.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `npm run build-only -- --mode test` in `beeradmin_tail`.
- Run `git diff --check`.
- Browser-check the shortcut/search flow if a local browser/dev server is available.

## Planned File Changes
- Update the Lot DAG UI doc with Escape, Ctrl/Cmd+L, and compact batch-code search behavior.
- Add shared Lot DAG dialog state for the global shortcut.
- Mount the global Lot DAG dialog in `AdminLayout.vue` and wire `Ctrl/Cmd+L`.
- Update `BatchLotDagDialog.vue` so it can open empty, search by batch code, close on Escape, and still preload a caller-provided batch id.
- Add English/Japanese labels for the search UI.

## Final Decisions
- `BatchLotDagDialog.vue` now has a compact batch-code search section above the graph.
- Dialog callers that pass a batch id still preload that batch and populate the search input with the loaded batch code.
- The dialog can open without a batch id and shows an empty prompt until the user searches.
- Search resolves an exact batch code to `mes_batches.id`, then reloads `batch_get_detail` and `lot_dag_get_by_batch` for that id.
- If an exact batch-code search returns multiple rows, the dialog shows an ambiguity message instead of selecting one.
- `Escape` closes the Lot DAG dialog through component-level keyboard handling.
- A shared Lot DAG dialog composable was added for global modal state.
- `AdminLayout.vue` mounts the global Lot DAG dialog and opens it with `Ctrl/Cmd+L`.
- Existing inventory and type browser global shortcuts continue to avoid stacking when the Lot DAG dialog is open.

## Validation Results
- Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- `npx eslint src/components/batch/BatchLotDagDialog.vue src/components/layout/AdminLayout.vue src/composables/useBatchLotDagDialog.ts` in `beeradmin_tail`: passed.
- `npm run type-check` in `beeradmin_tail`: passed.
- Locale JSON parse for `src/locales/en.json` and `src/locales/ja.json`: passed.
- `npm run build-only -- --mode test` in `beeradmin_tail`: passed.
- `git diff --check`: passed.
- Compact batch-code search update reran the same targeted ESLint, type-check, locale JSON parse, build-only test build, and `git diff --check`: passed.
- Browser verification:
  - In-app browser was unavailable (`iab` not available).
  - Local Vite dev server started at `http://127.0.0.1:5173/` after sandbox approval.
  - Headless Playwright with system Chrome loaded the app, but the app redirected to `/signin?redirect=%2F`; shortcut/search behavior was not exercised because no signed-in session was available.
  - The 127.0.0.1 Vite process started for verification was stopped after validation.
