# MES Execution and Inventory Grand Design

## Goal
- Refine the MES recipe and batch execution workflows so users can:
  - create and edit recipes
  - create batches from recipes and keep durable recipe links/snapshots
  - execute batch steps with a server-enforced state machine
  - assign and update equipment during step execution
  - record execution results and link them to assigned equipment
  - run HACCP checks during step execution
  - view a batch execution summary
  - manage raw-material and intermediate-product inventory and link inventory movements to batch execution

## Existing System Snapshot
- Frontend already has production-style Vue pages for:
  - `RecipeList.vue`
  - `RecipeEdit.vue`
  - `RecipeMaterialOutputEditor.vue`
  - `RecipeStepEditor.vue`
  - `BatchList.vue`
  - `BatchEdit.vue`
  - `BatchStepExecution.vue`
  - `BatchYieldSummary.vue`
  - `RawMaterialInventory.vue`
  - `RawMaterialInventoryEdit.vue`
  - `ProducedBeerInventory.vue`
- Current routes keep recipe and batch-step execution pages behind `requiresDevelopmentMode`.
- Database already has core MES execution tables:
  - `mes.mst_recipe`
  - `mes.mst_recipe_version`
  - `public.mes_batches`
  - `mes.batch_step`
  - `mes.batch_material_plan`
  - `mes.batch_material_actual`
  - `mes.batch_equipment_assignment`
  - `mes.equipment_reservation`
  - `mes.batch_execution_log`
  - `mes.batch_deviation`
- Existing RPCs already cover part of the target behavior:
  - `public.create_batch_from_recipe`
  - `public.batch_get_detail`
  - `public.batch_step_save_equipment_assignments`
  - `public.batch_step_complete_backflush`
  - raw-material inventory transactional commands in `db/function/94_public.raw_material_transactional_commands.sql`
- Current recipe body v1 uses flat `flow.steps[]`.
- Nested recipe body v2 should use canonical `flow.process_tree[]` plus a generated flat `flow.steps[]` compatibility view during migration.
- Inventory source of truth is movement-led:
  - `public.inv_movements`
  - `public.inv_movement_lines`
  - `public.lot`
  - `public.inv_inventory` is a projection only.

## Design Principles
- Reuse existing tables and pages wherever possible.
- Treat current production SQL functions/RPCs as compatibility contracts. Do not edit their signatures, validation, side effects, return payloads, volatility, security mode, or version comments for this implementation.
- Put new workflow behavior behind new additive RPCs or wrapper RPCs.
- Keep unfinished/new features hidden from normal users. New recipe, batch-step execution, HACCP, summary, and intermediate-inventory capabilities must remain behind development/admin/release gates until explicitly promoted.
- Existing production workflows must remain visible and behave as they do today unless a release task explicitly changes them.
- Keep client input untrusted for tenant, authorization, status transitions, inventory deduction, and equipment overlap checks.
- Use server-side RPCs for security-sensitive workflow changes.
- Keep recipe snapshots immutable after batch creation.
- Preserve existing filling, packing, produced-beer inventory, tax report, and batch actual-yield behavior.
- Use JST rules from `docs/domain/date-and-time.md` for business dates and operational timestamps.
- Follow durable quantity rules from `docs/domain/quantity-and-money.md`; do not introduce floating display shortcuts that hide units.
- Increment stored-function version comments only for newly added functions or functions explicitly approved for modification in a later task.

## Review Decision: Do Not Touch Current Functions
- Current functions must remain unchanged:
  - `public.create_batch_from_recipe`
  - `public.batch_get_detail`
  - `public.batch_step_save_equipment_assignments`
  - `public.batch_step_complete_backflush`
  - existing raw-material transactional commands
- New features should use additive functions:
  - wrapper functions that call existing functions and then apply new behavior, when safe
  - independent read-model functions for richer page payloads
  - independent write-model functions for state-machine, HACCP, material actuals, and inventory posting
- Existing pages and workflows should continue to use current functions unless a new feature flag or release decision moves a specific UI action to a new additive endpoint.

## Feature Visibility and Release Gating
- New feature visibility must be controlled at both route/menu level and action level.
- Normal users:
  - continue using existing production pages and actions only
  - must not see unfinished recipe editor, batch-step execution, HACCP controls, execution summary, or intermediate-product inventory features
  - must not be able to call hidden actions by guessing a URL or crafting client requests
- Development/admin users:
  - may access gated pages and actions for validation
  - should see clear UI labels when a feature is gated, experimental, or not yet released
- Route/menu gating:
  - keep `requiresDevelopmentMode` or equivalent release flag on pages that are not ready for normal users
  - keep sidebar entries hidden from normal users until release
  - direct URL access must return 404 or equivalent guarded response for normal users
- Action gating:
  - hide or disable buttons for unreleased flows, including recipe release, step execution, HACCP completion, intermediate output posting, and execution summary navigation
  - backend RPCs for new features must still enforce tenant and authorization rules even when the UI hides the action
- Release promotion:
  - promote one workflow at a time after validation
  - remove gates only for the specific route/menu/action that is approved
  - keep later-phase features gated even if foundational pages become visible
- Recommended release flags:
  - `recipeManagement`
  - `batchStepExecution`
  - `haccpExecution`
  - `batchExecutionSummary`
  - `intermediateInventory`
- If the app keeps using the current `DEVELOPMENT_MODE_ENABLED` gate, do not replace it during the first implementation. Add narrower feature flags only when release needs differ by feature.
- Page specs that list `Tenant User` access describe the post-promotion target behavior.
- During hidden validation, development-mode visibility remains in place. Authenticated tenant users may preview/release approved recipes, read execution summaries, and perform step execution; recipe authoring, draft release, manual step definition, and administrative rollback retain their separate authorization rules.

## Usability Review
- Recipe editor:
  - Good: existing dedicated pages for material/output and step editing reduce one-page complexity.
  - Risk: exposing all recipe/HACCP/equipment fields at once can overwhelm operators.
  - Design refinement: keep default recipe editing progressive. Show HACCP and equipment requirement controls only inside step detail editing, and group HACCP fields under a compact "CCP/HACCP" subsection.
- Batch creation:
  - Good: recipe selection in the existing batch create dialog is familiar.
  - Risk: users may not understand which recipe version is being released into a batch.
  - Design refinement: show version number, status, and "released snapshot will not change if the recipe is edited later" text in the dialog.
- Batch edit:
  - Good: keep batch actual-yield, filling, packing, relation, and lot DAG flows unchanged.
  - Risk: adding too much execution detail to Batch Edit would make the page hard to scan.
  - Design refinement: show only a compact read-only step status table and link users to the step execution page or summary page for details.
- Batch step execution:
  - Good: current page already separates materials, equipment, parameters, QA, logs, and deviations.
  - Risk: users may save equipment, material, and step status independently without realizing completion depends on all required data.
  - Design refinement: add a completion readiness panel showing missing required actuals, HACCP checks, equipment assignment issues, and open critical deviations before the Complete action.
- Equipment assignment:
  - Good: existing warnings for reservation and requirement mismatches are useful.
  - Risk: result rows linked only by IDs can be opaque to users.
  - Design refinement: display equipment labels and assignment time windows next to selectors, and keep historical labels in snapshots.
- HACCP:
  - Good: treating HACCP as specialized quality checks keeps the UI familiar.
  - Risk: users may not notice failed critical limits if they look like ordinary quality rows.
  - Design refinement: use a distinct CCP badge, critical-limit display, and failure state; show a blocking/warning banner according to the approved policy.
- Inventory:
  - Good: movement-led inventory is already consistent with the current raw-material design.
  - Risk: combining raw material and intermediate product maintenance in one page can confuse stock classes.
  - Design refinement: use a clear segmented control and default to the current raw-material view so existing users are not displaced.

## Security Review
- Tenant boundary:
  - New RPCs must derive tenant from `public._assert_tenant()` or equivalent server context, not from client payload.
  - Any client-supplied `tenant_id`, `batch_id`, `step_id`, `lot_id`, `equipment_id`, or `reservation_id` must be rechecked server-side.
- State transitions:
  - Direct client status updates are unsafe for new execution behavior.
  - New state-machine writes must lock the step row, validate previous status, validate next status, and update the next step in the same transaction.
- Inventory:
  - Inventory quantity must not be trusted from the client or from `inv_inventory` alone.
  - Posting RPCs must lock lots, validate movement chronology, validate UOM/material/site consistency, and prevent negative balances.
- Equipment:
  - Assignment writes must validate tenant ownership for equipment and reservation rows.
  - Overlap validation must remain server-side.
- HACCP:
  - Completion rules must be enforced server-side, because users can bypass UI validation.
  - Failed critical-limit handling must create or require a deviation according to the approved business rule.
- Function safety:
  - New `security definer` functions must use narrow `search_path`.
  - Prefer `security invoker` for read-only summary functions when RLS gives correct coverage.
  - Do not broaden grants on underlying tables to make the UI work; expose narrow RPCs instead.

## Proposed Data Model Changes

### Recipe
- No new recipe tables required for the first implementation.
- Continue storing editable recipe design in:
  - `mes.mst_recipe`
  - `mes.mst_recipe_version.recipe_body_json`
- For flat `recipe_body_v1`, extend the recipe JSON schema by convention rather than table columns:
  - `flow.steps[].quality_checks[].haccp`
  - `flow.steps[].quality_checks[].haccp_ccp_id`
  - `flow.steps[].quality_checks[].critical_limit_min`
  - `flow.steps[].quality_checks[].critical_limit_max`
  - `flow.steps[].equipment_requirements[]`
  - `flow.steps[].material_inputs[].consumption_mode`
  - `flow.steps[].material_outputs[]`
- For nested `recipe_body_v2`, store the same executable-step fields on process tree nodes where `execution_mode = executable`:
  - `flow.process_tree[].children[]...node_id`
  - `flow.process_tree[].children[]...quality_checks[]`
  - `flow.process_tree[].children[]...equipment_requirements[]`
  - `flow.process_tree[].children[]...material_inputs[]`
  - `flow.process_tree[].children[]...material_outputs[]`
- During migration, maintain generated `flow.steps[]` as a compatibility projection of executable tree leaves.
- `recipe_body_v2` must be seeded into `public.registry_def` before it is offered by schema selection:
  - `kind = 'recipe_schema'`
  - `def_key = 'recipe_body_v2'`
  - `spec` matches the accepted `docs/data/recipe_schema_v2.json`
- Reasoning:
  - existing `recipe_schema.json` and `batch_schema.json` already include HACCP-compatible fields
  - `create_batch_from_recipe` already snapshots flat step quality checks, material inputs, and equipment requirements into batch-step rows
  - tree-aware release can write the same batch-step fields while adding hierarchy metadata.

### Batch Header
- Reuse `public.mes_batches`:
  - `mes_recipe_id`
  - `recipe_version_id`
  - `recipe_json`
  - `released_reference_json`
- Proposed optional extension:
  - add `meta.execution_summary_version` only if a future cached summary is needed.
- Do not add duplicate batch-to-recipe relation tables.

### Batch Step
- Reuse `mes.batch_step`:
  - `status`
  - `started_at`
  - `ended_at`
  - `actual_params`
  - `quality_checks_json`
  - `snapshot_json`
  - `notes`
- For tree-released recipes, `mes.batch_step` remains flat and represents executable leaf nodes only.
- Store hierarchy metadata in JSON first:
  - `planned_params.hierarchy.node_id`
  - `planned_params.hierarchy.path`
  - `planned_params.hierarchy.path_names`
  - `planned_params.hierarchy.display_sequence`
  - `snapshot_json.hierarchy`
- Do not store group nodes as executable `mes.batch_step` rows in the first implementation.
- Optional later columns, only when reporting/filtering needs require them:
  - `hierarchy_path`
  - `display_sequence`
  - `depth`
  - `parent_step_code`
- Proposed JSON convention inside `quality_checks_json`:
  - planned fields stay from recipe snapshot
  - result fields:
    - `result_status`
    - `result_value`
    - `checked_at`
    - `checked_by`
    - `result_note`
    - `equipment_assignment_id`
    - `equipment_id`
    - `haccp_result`
    - `haccp_deviation_required`
- Proposed JSON convention inside `actual_params.parameters[]`:
  - `param_code`
  - `actual_value`
  - `comment`
  - `captured_at`
  - `equipment_assignment_id`
  - `equipment_id`

### Batch Material Actual
- Reuse `mes.batch_material_actual`.
- Add no new columns for first pass.
- Store linkage details in `snapshot_json`:
  - `plan_id`
  - `planned_material_type`
  - `material_code`
  - `material_name`
  - `lot_no`
  - `equipment_assignment_id`
  - `equipment_id`
- If strong relational reporting becomes required later, add nullable `equipment_assignment_id uuid` with FK to `mes.batch_equipment_assignment`.

### Equipment Assignment
- Reuse `mes.batch_equipment_assignment`.
- Existing RPC `public.batch_step_save_equipment_assignments` already validates:
  - tenant
  - live batch
  - equipment required
  - assignment timestamps
  - enum values
  - duplicate assignment/reservation IDs
  - assignment ownership
  - overlapping windows
- Proposed minimal extension:
  - include assignment rows in step detail and summary RPC output.
  - optionally add `usage_result_json jsonb not null default '{}'::jsonb` later only if the business needs structured equipment-specific measurements outside step params / QC / actual materials.

### HACCP
- Do not add separate HACCP tables in first pass.
- Use `mes.mst_quality_check.check_type` and `parameter_json` plus recipe `quality_checks[].haccp` fields.
- Persist execution result in `mes.batch_step.quality_checks_json`.
- Raise deviations in `mes.batch_deviation` when HACCP critical limits fail or a required HACCP check is missing at completion.
- Future extension if HACCP audit requirements become stricter:
  - `mes.haccp_plan`
  - `mes.haccp_ccp`
  - `mes.batch_haccp_result`
- That future extension is out of scope for the minimal production-safe implementation.

### Batch Execution Summary
- Prefer a read-only RPC over a new materialized table:
  - `public.batch_execution_summary_get(p_batch_id uuid) returns jsonb`
- Summary should aggregate:
  - batch header
  - recipe link/snapshot summary
  - step status counts
  - current/next step
  - planned vs actual materials
  - inventory issue movements linked through movement metadata
  - equipment assignments and usage windows
  - quality/HACCP pass/fail/missing counts
  - deviations by severity/status
  - execution logs
- Add cached summary only if performance requires it after measurement.

### Inventory
- Raw material:
  - reuse `RawMaterialInventory.vue`
  - reuse `RawMaterialInventoryEdit.vue`
  - reuse raw-material transactional RPCs
- Intermediate product:
  - use the same movement-led model:
    - `public.lot`
    - `public.inv_movements`
    - `public.inv_movement_lines`
    - `public.inv_inventory`
  - classify lots/materials through `mes.mst_material.material_type_id` under an `INTERMEDIATE_PRODUCT` type tree.
- Proposed inventory movement links:
  - `inv_movements.meta.source`
    - `batch_step_exact_issue`
    - `batch_step_backflush`
    - `batch_step_intermediate_receipt`
  - `inv_movements.meta.batch_id`
  - `inv_movements.meta.batch_step_id`
  - `inv_movement_lines.batch_id`
  - `inv_movement_lines.lot_id`
  - `inv_movement_lines.meta.batch_material_actual_id`
  - `inv_movement_lines.meta.batch_material_output_id` if/when output rows are normalized.
- For first pass, do not store inventory quantity directly in MES tables.

## Additive API / RPC Plan

### Existing `public.create_batch_from_recipe`
- No change.
- Keep as current compatibility path.

### New `public.create_batch_from_recipe_release`
- Purpose:
  - additive batch creation path for released recipe execution without changing `public.create_batch_from_recipe`.
- Signature:
  - `public.create_batch_from_recipe_release(p_doc jsonb) returns jsonb`
- Responsibilities:
  - validate tenant server-side
  - select and validate the recipe/version
  - call `public.create_batch_from_recipe` only if its existing behavior is acceptable for the requested mode, or independently perform the same inserts inside the new function
  - apply new release-specific behavior after creation in the same transaction where possible
- Proposed behavior:
  - require selected recipe version to be `approved` or current version unless user chooses a draft explicitly in a dev/admin-only workflow
  - set first step to `ready` and all later steps to `open`
  - continue storing `mes_recipe_id`, `recipe_version_id`, `recipe_json`, `released_reference_json`
  - copy HACCP fields in `quality_checks_json`
  - copy `equipment_requirements` into `planned_params`
  - generate `mes.batch_material_plan` for step-level inputs first, then recipe-level fallback materials
- Edge handling:
  - duplicate batch codes remain allowed because `mes_batches.id` is canonical
  - recipe-less batch creation remains supported for compatibility
  - missing material type or UOM in recipe should fail early with a specific error.

### New `public.recipe_process_tree_preview`
- Purpose:
  - validate nested `recipe_body_v2.flow.process_tree[]` before release.
- Signature:
  - `public.recipe_process_tree_preview(p_recipe_version_id uuid) returns jsonb`
- Responsibilities:
  - derive tenant server-side
  - require tenant-admin or release-gated authorization while hidden
  - validate recipe version ownership
  - validate node shape, duplicate executable codes, circular dependencies, empty groups, and missing executable leaves
  - return a flattened executable preview without writing batch rows
  - return warnings separately from release-blocking errors.

### New `public.create_batch_from_recipe_tree_release`
- Purpose:
  - release nested process-tree recipes without changing existing flat recipe release functions.
- Signature:
  - `public.create_batch_from_recipe_tree_release(p_doc jsonb) returns jsonb`
- Responsibilities:
  - require gated tenant-admin/release authorization while hidden
  - select the approved recipe version by default
  - traverse `flow.process_tree[]` depth-first by `sequence`
  - insert only executable leaf nodes into `mes.batch_step`
  - preserve source executable `node_id` in step snapshot/hierarchy metadata
  - write hierarchy metadata into `planned_params` and `snapshot_json`
  - generate `mes.batch_material_plan` rows from executable-node `material_inputs`
  - set the first executable step to `ready`.
- Compatibility:
  - if `flow.process_tree[]` is absent, callers should use the current flat release path
  - do not silently reinterpret flat recipes as trees inside the existing production function.

### Existing `public.batch_get_detail`
- No change.
- Keep current return payload unchanged so existing callers remain stable.

### New `public.batch_execution_detail_get`
- Purpose:
  - richer batch edit / execution read model without changing `public.batch_get_detail`.
- Signature:
  - `public.batch_execution_detail_get(p_batch_id uuid) returns jsonb`
- Return payload:
  - `batch`
  - `steps`
  - `relations`
  - `execution_summary`
  - optional `step_counts`
- Reasoning:
  - `BatchEdit.vue` already calls this RPC and currently receives empty `steps`.
  - A new read-model RPC lets new UI display execution status without changing the current `batch_get_detail` compatibility contract.

### New `public.batch_step_save_execution`
- Purpose:
  - central server-side state machine and execution-result save for non-backflush steps.
- Signature:
  - `public.batch_step_save_execution(p_batch_step_id uuid, p_patch jsonb default '{}'::jsonb) returns jsonb`
- Responsibilities:
  - assert tenant with `public._assert_tenant()`
  - assert live batch with `_assert_live_batch_for_write`
  - lock current step and relevant next step
  - validate status transition
  - validate timestamp range
  - validate parameter JSON object
  - validate quality checks JSON array
  - enforce required HACCP checks before `completed`
  - auto-set `started_at` when moving to `in_progress` and blank
  - auto-set `ended_at` when moving to `completed` or `skipped` and blank
  - move next `open` step to `ready` when current step reaches terminal status
  - insert `mes.batch_execution_log` events for start/complete/skip/hold/resume/QA capture
  - optionally create `mes.batch_deviation` rows for failed critical HACCP checks
- Allowed state transitions:
  - `open -> ready`
  - `ready -> in_progress`
  - `ready -> skipped`
  - `in_progress -> hold`
  - `hold -> in_progress`
  - `in_progress -> completed`
  - `in_progress -> skipped`
  - `ready|in_progress|hold -> cancelled` only if business permits cancellation
- Disallowed:
  - any transition out of `completed`, `skipped`, or `cancelled` without a future correction workflow
  - `open -> completed`
  - client-driven next-step update outside RPC.

### Existing `public.batch_step_complete_backflush`
- No change.
- Keep current backflush behavior unchanged for existing callers.

### New `public.batch_step_complete_backflush_release`
- Keep this RPC for backflush consumption.
- Purpose:
  - additive backflush completion path with state-machine and HACCP validation.
- Signature:
  - `public.batch_step_complete_backflush_release(p_batch_step_id uuid, p_patch jsonb default '{}'::jsonb) returns jsonb`
- Behavior:
  - may call existing `public.batch_step_complete_backflush` only when the new preconditions have already passed and the current behavior is acceptable
  - otherwise performs the complete operation independently inside the new function
  - mirrors the same state-machine/HACCP validation rules as `batch_step_save_execution`
- Preserve inventory safety:
  - lock lots
  - use posted movement lines
  - prevent negative lot/inventory quantities
  - enforce lot chronology.

### Existing `public.batch_step_save_equipment_assignments`
- No change.
- Keep current RPC for current equipment-assignment UI behavior.

### New `public.batch_step_save_equipment_assignments_release`
- Purpose:
  - additive equipment assignment path with stricter validation and richer return payload.
- Signature:
  - `public.batch_step_save_equipment_assignments_release(p_batch_step_id uuid, p_rows jsonb default '[]'::jsonb) returns jsonb`
- Proposed behavior:
  - validate equipment belongs to current tenant through `mst_equipment`
  - validate reservation belongs to same batch/step or current batch
  - return saved rows, not only count, so UI can refresh less aggressively
  - optionally log `equipment_assign` events in `mes.batch_execution_log`.

### New `public.batch_step_save_material_actuals`
- Purpose:
  - replace direct client inserts/updates/deletes to `mes.batch_material_actual`.
- Signature:
  - `public.batch_step_save_material_actuals(p_batch_step_id uuid, p_rows jsonb default '[]'::jsonb) returns jsonb`
- Responsibilities:
  - assert tenant and live batch
  - validate row ownership
  - validate non-negative quantities
  - validate UOM/material/lot consistency
  - validate lot effective timestamp is not after consumed timestamp
  - save rows transactionally
  - optionally link `equipment_assignment_id` through `snapshot_json`.
- Reasoning:
  - authorization/security logic should not trust client input.

### New `public.batch_step_post_inventory_outputs`
- Purpose:
  - create intermediate-product receipt movements from step output rows.
- Signature:
  - `public.batch_step_post_inventory_outputs(p_batch_step_id uuid, p_rows jsonb default '[]'::jsonb) returns jsonb`
- Responsibilities:
  - create or update lots for intermediate outputs
  - create posted `production_receipt` movement
  - create movement lines with `batch_id`, `lot_id`, and batch-step metadata
  - refresh inventory projection with raw-material projection helper pattern
  - prevent double posting unless explicit correction/void is implemented.

### New `public.batch_execution_summary_get`
- Purpose:
  - read-only summary page payload.
- Signature:
  - `public.batch_execution_summary_get(p_batch_id uuid) returns jsonb`
- Security:
  - `security invoker` is acceptable if RLS covers all reads
  - otherwise use `security definer` with explicit tenant checks and a narrow search path.

## UI Changes

### Recipe List / Recipe Editor
- Keep recipe pages hidden from normal users until recipe create/edit validation is hardened and the release flag is approved.
- `RecipeList.vue` schema selection must validate `recipe_body_v2` through `public.recipe_schema_get`; if the registry seed is absent, the option must not be offered as a valid create/copy choice.
- Keep existing editor sections:
  - header/version
  - materials
  - outputs
  - flow steps
  - quality
  - documents
- Minimal refinements:
  - make create recipe flow explicit from `RecipeList.vue`
  - prevent save without `recipe_code`, `recipe_name`, and `schema_code`
  - show schema validation errors near the affected section
  - expose HACCP fields inside step quality-check editor:
    - HACCP enabled
    - CCP ID
    - critical min/max
    - required flag
  - expose equipment requirement editor consistently in `RecipeStepEditor.vue`
  - keep detail editing in existing dedicated item/step editor pages.

### Batch Creation From Recipe
- `BatchCreateDialog.vue` should keep recipe selection hidden from normal users until recipe management is released.
- When hidden, normal users keep the current batch creation behavior.
- When enabled for development/admin users, show recipe selection with version status and version number.
- Show recipe version status and version number.
- Default to current approved version.
- The recipe selector must carry or refetch the selected current version before confirm:
  - `mst_recipe.current_version_id`
  - `mst_recipe_version.status`
  - `mst_recipe_version.schema_code`
  - enough `mst_recipe_version.recipe_body_json` shape to distinguish `flow.process_tree[]` from flat `flow.steps[]`
- Confirm behavior:
  - flat v1 or missing `flow.process_tree[]`: call `public.create_batch_from_recipe_release`
  - nested v2 with `flow.process_tree[]`: call `public.recipe_process_tree_preview` first, then `public.create_batch_from_recipe_tree_release` if `can_release = true`
  - if the UI cannot determine shape from loaded data, refetch the selected version instead of defaulting to the flat wrapper
- After creation:
  - navigate to `/batches/:batchId`
  - show released recipe link in `BatchEdit.vue`
  - show step execution rows from `batch_get_detail`.

### Batch Edit
- Keep basic info, actual-yield, filling, packing, lot DAG, and relation behavior unchanged.
- Show the new read-only step execution state only when `batchStepExecution` or equivalent release gate is enabled:
  - status
  - started/ended timestamps
  - assigned equipment summary
  - HACCP status summary
  - deviations count
- Row click or detail button navigates to `/batches/:batchId/step/:stepId` only when the step-execution gate is enabled.
- Add link/button to summary page only when the summary gate is enabled:
  - `/batches/:batchId/execution-summary`

### Batch Step Execution
- Keep route hidden from normal users until the step-execution release gate is approved.
- Keep current page and section layout.
- Replace direct `mes.batch_step` update with `batch_step_save_execution`.
- Replace direct `mes.batch_material_actual` writes with `batch_step_save_material_actuals`.
- Keep `batch_step_save_equipment_assignments` for equipment section.
- Complete equipment assignment UI:
  - show planned requirements
  - show reservations
  - show actual assignments
  - allow add/update/delete assignment rows
  - show mismatch warnings for reservation/equipment/requirement mismatches
  - allow linking result rows to assignment/equipment.
- Complete result recording:
  - parameter rows include assigned equipment selector when equipment assignments exist
  - quality/HACCP rows include assigned equipment selector
  - actual material rows optionally include assigned equipment selector
  - execution logs keep free-form events.
- HACCP:
  - keep HACCP controls hidden unless `haccpExecution` or equivalent release gate is enabled
  - visually distinguish HACCP/CCP checks in quality tab
  - show critical limit
  - show pass/fail/missing
  - block step completion when required HACCP checks are missing
  - require deviation record or auto-create deviation for critical failures, pending user input on exact rule.

### Batch Execution Summary Page
- Add route:
  - `/batches/:batchId/execution-summary`
- Keep route/menu/action hidden from normal users until the summary release gate is approved.
- Page can be new `BatchExecutionSummary.vue` or a focused evolution of `BatchYieldSummary.vue`.
- Recommended new page to avoid mixing batch-yield analytics with single-batch execution traceability.
- Sections:
  - batch / recipe header
  - progress and current status
  - step timeline
  - material issue/receipt summary
  - equipment usage summary
  - parameter and quality/HACCP result summary
  - deviations and execution logs
  - linked inventory movements / lots
- Read-only in first pass.

### Inventory Management
- Keep existing raw-material inventory list/edit pages.
- Keep existing raw-material inventory behavior visible according to current production rules.
- Keep intermediate-product inventory hidden from normal users until `intermediateInventory` or equivalent release gate is approved.
- Extend filters to support:
  - raw material
  - intermediate product
  - location
  - lot
  - linked batch
  - linked batch step
- Add tab or segmented control:
  - `Raw Materials`
  - `Intermediate Products`
- For raw material:
  - existing create/edit/move/waste actions remain.
- For intermediate product:
  - first pass should be read + move + adjust only
  - creation should normally come from batch-step output posting.
- Link from batch step execution to inventory:
  - material consumption rows show linked lot and movement after posting
  - output rows show created/intermediate lots after posting.
- Link from inventory detail back to batch:
  - if movement metadata has `batch_id` / `batch_step_id`, show batch code and step link.

## Possible File Changes

### Specs / Docs
- `specs/current-task.md`
- `specs/mes-execution-inventory-grand-design.md`
- `specs/recipe-nested-process-step-grand-design.md`
- `docs/mes_recipe.md`
- `docs/data/recipe_schema_v2.json`
- `docs/data/recipe_sample_v2.json`
- `docs/UI/mes/recipelist.md`
- `docs/UI/mes/recipeedit.md`
- `docs/UI/mes/recipe_step_editor.md`
- `docs/UI/batchlist.md`
- `docs/UI/batchedit.md`
- `docs/UI/batch_step_execution.md`
- `docs/UI/batch_execution_summary.md`
- `docs/db/function/public.recipe_process_tree_preview.md`
- `docs/db/function/public.create_batch_from_recipe_tree_release.md`
- `specs/raw-material-inventory-page.md`
- `specs/raw-material-inventory-edit-page.md`

### SQL / Database
- Existing function files are read-only unless a later task explicitly approves modifying current functions:
  - `DB/function/14_public.create_batch_from_recipe.sql`
  - `DB/function/13_public.batch_get_detail.sql`
  - `DB/function/72_public.batch_step_complete_backflush.sql`
  - `DB/function/73_public.batch_step_save_equipment_assignments.sql`
- new `DB/function/97_public.batch_step_save_execution.sql`
- new `DB/function/98_public.batch_step_save_material_actuals.sql`
- new `DB/function/99_public.batch_execution_summary_get.sql`
- possible new `DB/function/100_public.batch_step_post_inventory_outputs.sql`
- new `DB/function/101_public.create_batch_from_recipe_release.sql`
- new `DB/function/102_public.batch_execution_detail_get.sql`
- possible new `DB/function/103_public.batch_step_complete_backflush_release.sql`
- possible future `batch_step_save_equipment_assignments_release.sql` file, with a new non-conflicting function number if implemented
- new `DB/function/104_public.recipe_process_tree_preview.sql`
- new `DB/function/105_public.create_batch_from_recipe_tree_release.sql`
- new `DB/dml/registry_def/recipe_body_schema_v2.sql`
- optional DDL only if strong relational links are approved:
  - `db/ddl/mes_recipe.sql`

### Frontend
- `beeradmin_tail/src/router/tenant-routes.ts`
- `beeradmin_tail/src/components/layout/AppSidebar.vue`
- release-gating helper/config if narrower gates are needed beyond current development mode
- `beeradmin_tail/src/views/Pages/RecipeList.vue`
- `beeradmin_tail/src/views/Pages/RecipeEdit.vue`
- `beeradmin_tail/src/views/Pages/RecipeStepEditor.vue`
- `beeradmin_tail/src/views/Pages/components/BatchCreateDialog.vue`
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- new `beeradmin_tail/src/views/Pages/BatchExecutionSummary.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventory.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventoryEdit.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

### Tests
- Add focused tests where the project supports them.
- At minimum:
  - SQL test fixtures for state transitions and inventory posting
  - frontend type-check coverage
  - lint for changed Vue/TS files
  - smoke-test batch creation from recipe, step completion, and inventory linking.

## Design Review and Edge Cases

### State Machine
- Issue:
  - Current UI can update `mes.batch_step.status` directly for non-backflush steps.
- Resolution:
  - introduce `batch_step_save_execution` and make UI use it for all non-backflush step saves.
- No-touch refinement:
  - do not alter existing `batch_step_complete_backflush`; use `batch_step_complete_backflush_release` for the new flow if stricter behavior is needed.
- Edge cases:
  - two users complete the same step concurrently
  - terminal step edited again
  - next step already `in_progress`
  - skipped step with required HACCP checks
  - batch archived/deleted while step page is open.

### Equipment Assignment
- Issue:
  - assignment save is already server-side, but result rows are not strongly linked to assignments.
- Resolution:
  - add assignment selectors to parameter, QC/HACCP, and material result rows using JSON linkage first.
- Edge cases:
  - equipment assignment is deleted after results reference it
  - reservation equipment differs from actual equipment
  - overlapping equipment usage across batches
  - equipment inactive after assignment.

### HACCP
- Issue:
  - recipe and batch schemas include HACCP concepts, but step execution treats quality checks generically.
- Resolution:
  - treat HACCP as a specialized quality-check row in first pass.
- Edge cases:
  - required HACCP check missing
  - result outside critical limits
  - non-numeric result with numeric limit
  - multiple equipment assignments for one CCP
  - whether failed HACCP blocks completion or allows completion with deviation.

### Inventory
- Issue:
  - Direct client writes to actual material rows are not enough to guarantee inventory linkage.
- Resolution:
  - server RPC saves actual material rows and posting RPC creates movement lines with batch metadata.
- Edge cases:
  - lot consumed before step timestamp
  - insufficient stock
  - UOM mismatch
  - partial FIFO allocation across multiple lots
  - retry after partially posted movement
  - void/correction flow for mistaken step consumption.

### Recipe Versioning
- Issue:
  - users may edit a recipe after batches have been created from it.
- Resolution:
  - batch keeps `recipe_json` and `released_reference_json` snapshots; batch execution uses snapshot, not live recipe.
- Edge cases:
  - deleting/archiving recipe version after batch creation
  - current version changes during batch creation
  - draft version selected for production.

### Production Rollout
- Issue:
  - some routes are development-gated while the system is already released.
- Resolution:
  - keep development/release gates in place for normal users until each workflow passes validation and has server-side write protection.
- Edge cases:
  - exposing recipe editor before save validation is complete
  - exposing step execution before state-machine RPC is used.
  - exposing hidden buttons through direct URL access or stale client bundles.

### Current Function Compatibility
- Issue:
  - Modifying existing RPCs can unintentionally break production callers and existing operational behavior.
- Resolution:
  - keep existing RPC files read-only for this implementation and add new wrapper/read/write RPCs.
- Edge cases:
  - duplicate logic between old and new functions
  - wrapper partially succeeds after calling an old function
  - UI accidentally mixes old read payload with new write behavior.
- Mitigation:
  - keep new functions transactional
  - prefer independent implementation over wrapper if wrapper cannot be safely atomic
  - route new UI actions consistently to the new release endpoints.

### Feature Visibility
- Issue:
  - normal users should not see unfinished features even if code exists in the deployed bundle.
- Resolution:
  - use route, sidebar, and action-level gates for all new feature surfaces.
- Edge cases:
  - user opens a gated route directly
  - user has a stale page with a now-hidden button
  - user calls a new RPC from outside the UI
  - system admin can see a page but tenant user cannot.
- Mitigation:
  - route guards return 404 or deny access for normal users
  - buttons are hidden by feature flags, not only disabled
  - new RPCs still enforce tenant and authorization checks
  - release gates are tested for direct route access and hidden menu entries.

## Specification Needing User Input
- Should batch creation allow draft recipe versions, or only approved/current approved versions?
- What is the exact HACCP completion rule?
  - block completion on failed critical limits
  - allow completion only after deviation is recorded
  - allow completion with warning only
- Should `cancelled` be an allowed step status for tenant users, or admin-only?
- Is intermediate-product inventory required as editable inventory, or should it be generated only from batch-step output posting?
- Should execution results be linked to equipment through JSON snapshot fields first, or should we add relational nullable `equipment_assignment_id` columns now?
- What are the required inventory correction/void rules for posted batch-step consumption and intermediate receipts?
- Should recipe and batch-step routes be promoted out of development mode in this implementation, or kept restricted until a later release gate?
- Which gating model should be used for release control:
  - continue using the current development-mode gate only
  - add per-feature release flags for recipe, batch-step execution, HACCP, summary, and intermediate inventory?
- Who should be able to see gated features during validation:
  - system admin only
  - tenant admin
  - selected pilot users?
- Which batch execution summary KPIs are required for v1:
  - duration variance
  - material variance
  - yield variance
  - equipment utilization
  - HACCP pass rate
  - deviation count?

## Recommended Implementation Phases

### Phase 1: Safe Release Foundation
- Add `create_batch_from_recipe_release`; do not modify `create_batch_from_recipe`.
- Add `batch_execution_detail_get`; do not modify `batch_get_detail`.
- Add `batch_step_save_execution`.
- Update `BatchStepExecution.vue` to use server-side state transition.
- Keep all new surfaces behind current development/admin/release gates.
- Keep inventory output posting out of this phase unless needed for go-live.

### Phase 2: Equipment and HACCP Completion
- Refine equipment assignment UI around a new release RPC if stricter validation is needed; do not modify the existing equipment assignment RPC.
- Add equipment assignment selectors to result rows.
- Add HACCP-specific display and completion validation.
- Add deviation creation rule for HACCP failures after user confirms policy.

### Phase 3: Inventory Linkage
- Add `batch_step_save_material_actuals`.
- Add exact issue / backflush inventory movement linkage.
- Add intermediate product receipt posting if required.
- Extend inventory pages with batch/step links and intermediate-product filter.

### Phase 4: Summary Page
- Add `batch_execution_summary_get`.
- Add `BatchExecutionSummary.vue`.
- Link summary from Batch Edit and Step Execution.

## Validation Plan
- SQL:
  - create batch from approved recipe creates linked batch, step rows, material plans, and first ready step
  - invalid recipe material UOM/type fails
  - valid status transitions pass
  - invalid status transitions fail
  - concurrent completion does not double-advance next step
  - equipment overlap validation fails
  - HACCP required missing blocks or creates deviation according to approved rule
  - inventory posting prevents negative stock
- Frontend:
  - `npm run type-check`
  - `npm run lint`
  - focused route/page smoke test for recipe edit, batch create, batch step execution, summary, inventory links
  - direct-route access test for hidden pages as normal user
  - sidebar/menu visibility test for hidden features as normal user
  - action-button visibility test for hidden workflow buttons as normal user
- General:
  - `git diff --check`
  - verify no unrelated files changed.
