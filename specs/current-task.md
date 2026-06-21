# Current Task

## Goal
- Continue implementing production-safe slices of `specs/mes-execution-inventory-grand-design.md`.
- Wire existing gated recipe-based batch creation to the additive release wrapper.
- Wire Batch Edit execution status display to the additive execution detail read model.
- Add a gated read-only batch execution summary page.
- Add a gated intermediate inventory route pair and batch-step intermediate output posting.
- Preserve current production functions and normal-user feature visibility.

## Scope
- Update specs/docs for the changed page and every new stored function.
- Reuse new additive SQL files from the previous slice:
  - `public.create_batch_from_recipe_release(jsonb)`
  - `public.batch_execution_detail_get(uuid)`
  - `public.batch_step_save_execution(uuid, jsonb)`
  - `public.batch_step_save_material_actuals(uuid, jsonb)`
  - `public.batch_step_post_inventory_outputs(uuid, jsonb)`
  - `public.batch_step_complete_backflush_release(uuid, jsonb)`
- All additive SQL functions:
  - derive tenant server-side and enforce hidden-feature authorization with `public._assert_tenant_admin()`
  - use explicit `security definer`
  - set a constrained `search_path`
  - revoke execution from `public` / `anon`
  - grant execution to `authenticated` / `service_role`, with tenant-admin authority checked inside the function
- Update `BatchList.vue` gated recipe-based creation path to call `public.create_batch_from_recipe_release`.
- Update `BatchEdit.vue` execution status loading to call `public.batch_execution_detail_get`.
- Add gated `BatchExecutionSummary.vue` and route `/batches/:batchId/execution-summary`.
- Add gated intermediate inventory routes that reuse existing movement-led inventory pages with the `INTERMEDIATE_PRODUCT` type root.
- Add `public.batch_step_post_inventory_outputs(uuid, jsonb)` and a step output-tab posting action.
- Keep `BatchStepExecution.vue` changes from the previous slice.
- Keep current feature gating; do not expose new pages/actions to normal users.

## Non-Goals
- Do not refactor existing pages.
- Do not change authorization or RLS policy behavior.
- Do not change released production routes without explicit implementation approval.
- Do not modify existing production SQL functions/RPCs as part of the proposed implementation path; new behavior must be additive through new functions or wrappers.
- Do not expose unfinished recipe, batch execution, HACCP, summary, or intermediate-inventory features to normal users.
- Do not replace the existing `public.batch_step_complete_backflush` inventory flow in this slice.
- Do not promote recipe, step execution, summary, or intermediate inventory routes to normal users.
- Do not invent correction/void behavior for posted batch-step intermediate receipts.
- Do not create material master records from batch output names.

## Affected Files
- `specs/current-task.md`
- `specs/mes-execution-inventory-grand-design.md`
- `docs/UI/batch_step_execution.md`
- `docs/UI/batchlist.md`
- `docs/UI/batchedit.md`
- `docs/UI/batch_execution_summary.md`
- `docs/UI/intermediate_inventory.md`
- `docs/db/function/public.create_batch_from_recipe_release.md`
- `docs/db/function/public.batch_execution_detail_get.md`
- `docs/db/function/public.batch_step_save_execution.md`
- `docs/db/function/public.batch_step_save_material_actuals.md`
- `docs/db/function/public.batch_step_post_inventory_outputs.md`
- `docs/db/function/public.batch_step_complete_backflush_release.md`
- `DB/function/97_public.batch_step_save_execution.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/101_public.create_batch_from_recipe_release.sql`
- `DB/function/102_public.batch_execution_detail_get.sql`
- `DB/function/100_public.batch_step_post_inventory_outputs.sql`
- `DB/function/103_public.batch_step_complete_backflush_release.sql`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchExecutionSummary.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventory.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventoryEdit.vue`
- `beeradmin_tail/src/router/tenant-routes.ts`

## Data Model / API Changes
- Existing production RPCs are treated as compatibility contracts and should remain untouched in the implementation plan.
- No table definition change in this slice.
- New additive RPCs reuse:
  - `mes.mst_recipe`, `mes.mst_recipe_version`
  - `public.mes_batches`
  - `mes.batch_step`
  - `mes.batch_material_plan`, `mes.batch_material_actual`
  - `mes.batch_equipment_assignment`, `mes.equipment_reservation`
  - `mes.batch_execution_log`, `mes.batch_deviation`
  - `public.lot`
- `BatchStepExecution.vue` switches non-backflush step save to `public.batch_step_save_execution`.
- `BatchStepExecution.vue` switches material actual row save to `public.batch_step_save_material_actuals`.
- `BatchList.vue` uses `public.create_batch_from_recipe_release` only when gated recipe selection is enabled and a recipe is selected; existing non-recipe batch creation behavior remains unchanged.
- `BatchEdit.vue` uses `public.batch_execution_detail_get` for execution detail read model instead of direct scatter reads.
- `BatchExecutionSummary.vue` uses `public.batch_execution_detail_get` for read-only summary.
- `BatchExecutionSummary.vue` shows linked posted inventory movement count from `public.batch_execution_detail_get`.
- `BatchStepExecution.vue` can call `public.batch_step_post_inventory_outputs` for positive intermediate output rows.
- `BatchStepExecution.vue` uses `public.batch_step_complete_backflush_release` for backflush completion so required HACCP validation applies before delegating to the existing backflush function.
- Intermediate inventory list/edit routes reuse the existing movement-led raw-material inventory components with `INTERMEDIATE_PRODUCT` as the type root.
- Equipment assignment remains on the existing server RPC.
- Existing `public.batch_step_complete_backflush` remains untouched; the gated UI calls additive wrapper `public.batch_step_complete_backflush_release`.

## Validation Plan
- Review specs/docs before implementation.
- Run:
  - `npm run type-check`
  - focused `npx eslint` for changed Vue/route files
  - `npm run build`, if type-check and lint pass
  - `git diff --check`
- Security review:
  - verify new SQL functions derive tenant server-side through tenant-admin authorization
  - verify direct client-supplied ownership fields are rechecked server-side
  - verify existing production functions are not modified

## Final Decisions
- Implementation slice chosen:
  - additive stored functions
  - gated batch step execution page write hardening
  - gated batch creation wrapper use
  - gated execution detail and summary read model use
  - no changes to current production RPC files
  - no normal-user route/menu promotion
- Added additive SQL functions:
  - `public.create_batch_from_recipe_release(jsonb)`
  - `public.batch_execution_detail_get(uuid)`
  - `public.batch_step_save_execution(uuid, jsonb)`
  - `public.batch_step_save_material_actuals(uuid, jsonb)`
  - `public.batch_step_post_inventory_outputs(uuid, jsonb)`
  - `public.batch_step_complete_backflush_release(uuid, jsonb)`
- Updated gated `BatchStepExecution.vue`:
  - non-backflush step save now calls `public.batch_step_save_execution`
  - material actual save now calls `public.batch_step_save_material_actuals`
  - parameter, quality, and material result rows can carry equipment assignment links in JSON payloads/snapshots
  - positive intermediate output rows can be posted to inventory through `public.batch_step_post_inventory_outputs`
  - backflush completion now calls additive `public.batch_step_complete_backflush_release`
- Kept existing production RPC files untouched:
  - `public.create_batch_from_recipe`
  - `public.batch_get_detail`
  - `public.batch_step_complete_backflush`
  - `public.batch_step_save_equipment_assignments`
- Backflush completion remains on existing `public.batch_step_complete_backflush` for this slice.
- Completed validation:
  - `npm run type-check`
  - `npx eslint src/views/Pages/BatchList.vue src/views/Pages/BatchEdit.vue src/views/Pages/BatchExecutionSummary.vue src/views/Pages/BatchStepExecution.vue src/router/tenant-routes.ts`
  - `npx eslint src/views/Pages/RawMaterialInventory.vue src/views/Pages/RawMaterialInventoryEdit.vue`
  - `npm run build`
  - local DB apply check with `psql -v ON_ERROR_STOP=1` for additive SQL files 97, 98, 100, 101, 102, and 103
  - static security review with grep for tenant derivation / tenant predicates
  - `git diff --check`
- Added gated `BatchExecutionSummary.vue`:
  - route `/batches/:batchId/execution-summary`
  - `requiresDevelopmentMode: true`
  - read-only source is `public.batch_execution_detail_get`
  - shows linked posted inventory movement count
- Updated `BatchList.vue`:
  - development-mode recipe creation calls `public.create_batch_from_recipe_release`
  - non-recipe/normal creation keeps the existing `public.create_batch_from_recipe` path
- Updated `BatchEdit.vue`:
  - compact execution section now reads through `public.batch_execution_detail_get`
  - execution summary navigation remains development-mode gated
- Updated `BatchStepExecution.vue` HACCP handling:
  - quality-check rows preserve HACCP/CCP metadata in the save payload
  - QA table shows HACCP/CCP badge and critical-limit context
  - required HACCP missing-result blocking remains enforced server-side by `public.batch_step_save_execution`
- Added gated intermediate inventory routes:
  - `/intermediateInventory`
  - `/intermediateInventory/edit/:lotId?`
  - both use `requiresDevelopmentMode: true`
  - existing raw-material routes remain unchanged
- Added `public.batch_step_post_inventory_outputs`:
  - posts append-only `production_receipt` movements for intermediate outputs
  - creates lots, movement lines, lot edges, and inventory projection rows
  - links movement metadata to batch and batch step
  - returns existing posted movement for idempotency
- Security check note:
  - `npm audit --audit-level=high` could not be completed in this environment because registry access is blocked; escalation was rejected because it would send dependency metadata to npm.
- Security hardening follow-up:
  - Hidden release RPCs now use `public._assert_tenant_admin()` so normal authenticated tenant users cannot call them directly while the features remain unreleased.

## Remaining Issues
- Open review items remain for the next slice:
  - remove intermediate-inventory query-param bypass on existing raw-material routes
  - align `public.batch_step_complete_backflush_release` with the full execution state machine
  - expand execution summary detail if the grand-design summary scope is still required

## Remaining Non-Goals For This Slice
- Do not expose intermediate inventory routes to normal users; they must use `requiresDevelopmentMode`.
- Do not invent correction/void behavior for posted batch-step intermediate receipts.
- Do not create material master records from batch output names; output posting must resolve an existing active `mes.mst_material` or fail clearly.

## Ambiguities
- HACCP failed critical-limit policy is still open:
  - block completion
  - allow completion only with deviation
  - auto-create deviation
- Intermediate inventory policy is still open:
  - exact correction/void rules for posted batch-step receipts
