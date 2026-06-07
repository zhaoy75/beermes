# Current Task

## Goal
- Move the batch Lot DAG experience from page navigation to a modal dialog.

## Scope
- Batch Edit and Batch Packing `移動履歴` actions open a Lot DAG modal instead of navigating away.
- 移入出登録 movement-table batch-code entries open the same Lot DAG modal.
- ビール在庫管理 lot-code entries open the same Lot DAG modal.
- The modal reuses the existing Lot DAG rendering behavior: localized title/labels, batch summary, loading/error/empty states, gray consumed/void lots, small block edges, create-date label, draggable nodes, and responsive edge recalculation.
- Keep the existing route component as a compatibility fallback for direct links, but the primary entry points should no longer navigate to the route.

## Non-Goals
- Do not change the Lot DAG RPC, data model, or route path.
- Do not change Batch Edit, Batch Packing, movement, or inventory data loading rules outside the dialog launch behavior.
- Do not redesign the DAG graph.
- Do not change Batch Edit links for other columns/actions.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchlotdag.md`
- `docs/UI/batchedit.md`
- `docs/UI/batchpacking.md`
- `docs/UI/product_beer.md`
- `docs/UI/produced-beer-inventory-management-spec.md`
- `beeradmin_tail/src/components/batch/BatchLotDagDialog.vue`
- `beeradmin_tail/src/views/Pages/BatchLotDag.vue`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchPacking.vue`
- `beeradmin_tail/src/views/Pages/ProducedBeer.vue`
- `beeradmin_tail/src/views/Pages/ProducedBeerInventory.vue`

## Data Model / API Changes
- No data model changes.
- No API payload changes.
- The dialog continues to call `batch_get_detail` and `lot_dag_get_by_batch` with the selected batch id.

## Validation Plan
- Run `npm run type-check` in `beeradmin_tail`.
- Run lint for changed frontend files.
- Run `npm run build-only -- --mode test` in `beeradmin_tail`.
- Run `git diff --check`.
- Browser-check modal opening and basic graph rendering if a local browser/dev server is available.

## Planned File Changes
- Update UI docs to state that Lot DAG opens in a modal dialog from primary entry points.
- Extract Lot DAG page content/logic into a reusable dialog component.
- Replace navigation-based Lot DAG entry points with local dialog state.
- Keep the existing `BatchLotDag.vue` route as a wrapper that opens the dialog for direct route compatibility.

## Final Decisions
- Lot DAG rendering and loading logic was extracted into `BatchLotDagDialog.vue`.
- Batch Edit and Batch Packing `移動履歴` buttons now open the dialog in place instead of pushing to `batchLotDag`.
- 移入出登録 movement-table batch-code entries now open the dialog in place when a batch id exists.
- ビール在庫管理 main-table lot-code entries now open the dialog in place when both lot code and batch id exist.
- The existing `BatchLotDag.vue` route remains as a compatibility wrapper that immediately shows the same dialog and returns to Batch Edit or Batch Packing on close.
- The existing Batch Edit link from inventory `Batch code` to Batch Edit remains a normal route link.

## Validation Results
- Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- `npm run type-check` in `beeradmin_tail`: passed.
- `npx eslint src/components/batch/BatchLotDagDialog.vue src/views/Pages/BatchLotDag.vue src/views/Pages/BatchEdit.vue src/views/Pages/BatchPacking.vue src/views/Pages/ProducedBeer.vue src/views/Pages/ProducedBeerInventory.vue` in `beeradmin_tail`: passed.
- `npm run build-only -- --mode test` in `beeradmin_tail`: passed.
- `git diff --check`: passed.
- Browser visual verification was attempted, but the in-app browser backend was unavailable (`iab` not available). A local Vite dev server was started successfully and then stopped.
