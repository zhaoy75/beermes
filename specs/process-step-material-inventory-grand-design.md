# Process Step Material Inventory Grand Design

## Related Design
- Equipment stock allocation, tank transfer, cross-batch reservation, moveout, dedicated equipment inventory/movement pages, and the balanced one-table extension are defined in `specs/equipment-material-storage-and-movement-grand-design.md`.
- This document continues to own batch scaling, process-step material actuals, inventory checks, and process-step input/output integration.

## Goal
- Scale recipe material plans when creating a batch.
- Let operators adjust step material input quantities while validating against recipe rules and inventory.
- Provide an inventory-check shortcut for planned and added inputs.
- Support 酒母 and tank/container handling through a generic site/equipment inventory dimension model.
- Let material outputs be stored either in site inventory or in equipment such as tanks.

## Existing Fit
- Batch header already has `public.mes_batches.scale_factor`.
- Recipe release already creates:
  - `mes.batch_step`
  - `mes.batch_material_plan`
  - recipe snapshots in `public.mes_batches.recipe_json`
- Step execution already saves material actuals through:
  - `public.batch_step_save_material_actuals(p_batch_step_id, p_rows)`
- Current stock read model:
  - `public.inventory_lot_balance_search(jsonb)`
- Intermediate output posting already exists:
  - `public.batch_step_post_inventory_outputs(p_batch_step_id, p_rows)`
- 酒母 should remain normal inventory material under material type `SHUBO`; no separate step-execution feature is needed.

## Design Principles
- Recipe defines allowed material types and base quantities.
- Batch creation scales execution plans, not recipe snapshots.
- Step execution records actual usage and validates it server-side.
- Inventory movements remain server-owned; UI never updates `lot`, `inv_movements`, `inv_movement_lines`, or `inv_inventory` directly.
- Equipment/tank is a generic inventory balance dimension, not a 酒母-specific concept.

## Batch Scale Factor
- Batch Create modal adds `scale_factor`.
- Default: `1`.
- Required validation: numeric and `> 0`.
- Persist to `public.mes_batches.scale_factor`.
- For recipe-backed batch creation:
  - `mes.batch_material_plan.planned_qty = recipe_input_qty * scale_factor`
  - `mes.batch_step.snapshot_json.material_outputs[].planned_qty = recipe_output_qty * scale_factor`
- Keep `public.mes_batches.recipe_json` unchanged as the immutable recipe snapshot.
- Store scaling metadata in generated plan/snapshot rows:
  - `scale_factor`
  - `recipe_qty`
  - `scaled_qty`

## Material Input Actuals
- On step execution load, generate one actual input row per `mes.batch_material_plan` row.
- Default actual quantity:
  - `actual_qty = planned_qty`
- Operators may override actual quantity.
- Save is blocked when validation fails.
- Required validations:
  - quantity is numeric and `> 0`
  - UOM matches the plan or selected lot
  - selected material belongs to the planned material type
  - extra material actual rows belong to a material type defined by this step or by the recipe-level material fallback
  - selected lot belongs to selected material and source site
  - available stock is enough when the row consumes inventory
  - override is within recipe quantity policy or has required reason

Recommended recipe policy:
```json
{
  "quantity_policy": {
    "tolerance_pct": 5,
    "override_requires_reason": true
  }
}
```

## Inventory Check Action
- Each input row has a `在庫確認` / `Check inventory` action.
- Phase 1 uses the action as a compact availability check and section message.
- A later selector dialog can reuse the same read model and row context.
- The action/dialog calls `public.inventory_lot_balance_search(jsonb)`.
- Query priority:
  - selected `material_id`
  - otherwise planned `material_type_id`
  - source site from batch manufacturing/source site
  - selected source `equipment_id` when the input row consumes from a tank/container
- Dialog columns:
  - material
  - material type
  - lot
  - site
  - equipment/container
  - available quantity
  - UOM
- Selecting a row fills:
  - `lot_id`
  - `material_id`
  - `uom_id`

## UI/UX Guidance
- Keep the main step page dense and scannable:
  - show planned qty, actual qty, UOM, material, lot, and validation status in the row
  - keep advanced fields such as consumed timestamp, equipment assignment, reason, and notes in an expandable detail row
  - avoid forcing users into a separate page for ordinary material correction
- Use clear row status indicators:
  - normal: actual qty equals plan and stock is sufficient
  - warning: actual qty differs from plan but is within allowed tolerance
  - error: invalid material type, insufficient stock, invalid UOM, missing required reason, or out-of-policy quantity
- Validate progressively:
  - show field-level errors immediately for numeric/UOM/material mistakes
  - show row-level errors for stock and recipe-policy failures
  - show a section-level save blocker summary when any row prevents save
  - backend error messages must map to user-readable localized text
- Inventory check should feel like a selector, not just a report:
  - open from the row being edited
  - pre-filter by planned material type, selected material, and source site
  - show only positive stock by default
  - allow keyword filtering by material code/name and lot number
  - selecting a stock row closes the dialog and fills material, lot, UOM, and optionally equipment/container
- Add-material shortcut should minimize clicks:
  - one modal for material type, material/lot, quantity, UOM, and reason
  - default material type from the selected planned row when opened from row action
  - default quantity can be blank or copied from remaining planned quantity
  - show available stock beside each candidate lot
- Output destination should be explicit:
  - use a segmented control: `Inventory site` / `Equipment`
  - when `Equipment` is selected, site is displayed as derived read-only context
  - prevent save when selected equipment has no valid site
  - show container/tank label in posted output history
- For 酒母:
  - label it normally as material type/material/lot
  - show tank/equipment only through the generic equipment selector
  - do not add 酒母-only buttons or dialogs to the step page
- Keep operator confidence high:
  - show scaled plan context near the material table, such as `Scale factor: 1.5`
  - show original recipe qty only in tooltip/detail, not as a competing primary value
  - after save/post, show which rows were saved and which inventory movement or lot was created

## Shared Material Picker
- Use the shared material picker dialog defined in `docs/UI/material_picker_dialog.md` whenever a process-step workflow needs to select a material type or material.
- The picker browses material types as a tree from `public.type_def` and lists active `mes.mst_material` rows under the selected type subtree.
- The picker may optionally allow lightweight creation of:
  - material type under the selected tree node
  - material under the selected material type
- Creation must be permission-controlled by the caller and backend rules.
- The picker intentionally does not choose lots, stock, or equipment. Lot/source inventory selection and output destination selection remain separate controls.
- Process-step input usage:
  - restrict selectable material types to the recipe step or recipe-level fallback material types
  - use picker result to fill material type/material on the actual input row
  - use the inventory selector/check for lot and source equipment
- Process-step output usage:
  - use picker result to fill output material type/material
  - planned outputs open with the released snapshot material type/material preselected
  - use the destination selector for site/equipment storage after material selection

## Add Material Input Shortcut
- Add action: `材料追加` / `Add material`.
- User chooses in one dialog:
  - recipe-defined material type
  - material or lot
  - quantity
  - UOM
  - reason when required
- New input rows must be based on a material type already defined by the recipe step or recipe-level material fallback.
- Extra rows are stored as material actuals; they do not change the recipe.
- Multiple actual rows may link to one planned row to support partial lot consumption.

## Generic Site / Equipment Inventory Dimension
- Treat equipment/tank as a real inventory balance dimension, not metadata.
- Site remains required as the owning inventory location.
- Equipment is optional and represents a container/sub-location inside the site.
- Target inventory balance identity:
  - `tenant_id`
  - `lot_id`
  - `site_id`
  - `equipment_id`
  - `uom_id`
- `equipment_id = null` means stock is at the site but not assigned to a specific container.
- `equipment_id != null` means stock is in that equipment/tank/container at that site.
- Backend must validate:
  - equipment belongs to tenant
  - equipment is active
  - equipment has a site
  - equipment site matches submitted or resolved `site_id`
- Recommended schema direction:
  - add `src_equipment_id` and `dst_equipment_id` to `public.inv_movement_lines`
  - add nullable `equipment_id` to `public.inv_inventory`
  - update inventory projection uniqueness to include `equipment_id`
  - update `public.inventory_lot_balance_search(jsonb)` to group and filter by equipment
  - update `public.inventory_movement_ledger_get(jsonb)` to expose source/destination equipment
- Use one common payload shape for material input/output storage context:
```json
{
  "storage_target_kind": "site",
  "site_id": "..."
}
```
or:
```json
{
  "storage_target_kind": "equipment",
  "site_id": "...",
  "equipment_id": "..."
}
```
- If `equipment_id` is selected, backend resolves and validates `site_id` from equipment master.
- For material inputs, if source site is not otherwise submitted/resolved and a single active source equipment is selected, backend derives the source site from that equipment.
- Inventory quantity is tracked by both site and equipment when equipment is present.
- This model covers 酒母 in tanks without adding 酒母-specific process-step logic.

## Material Outputs
- Output rows allow destination choice:
  - site inventory
  - equipment/tank
- Output rows choose material from master data:
  - `material_type_id` is selected first
  - `material_id` is selected from active materials under that material type
  - selection should use the shared material picker dialog
  - planned recipe outputs default these values from the released step snapshot when available
  - extra output rows must still resolve to an active material master row
- One output row represents one posted destination. If one produced output is stored across multiple equipment/tanks, the UI creates multiple output rows instead of storing an equipment-id array on one row.
- Example:
```text
Output material A  100 L  Tank-1
Output material A   80 L  Tank-2
```
- Output payload includes:
```json
{
  "material_type_id": "...",
  "material_id": "...",
  "output_material_type": "...",
  "actual_qty": 100,
  "uom_code": "L",
  "storage_target_kind": "equipment",
  "dest_site_id": "...",
  "dest_equipment_id": "..."
}
```
- `public.batch_step_post_inventory_outputs` should validate destination and create output lots through server-side inventory movement logic.
- For site inventory destinations:
  - `dest_site_id` is required or resolved from batch metadata
  - `dest_equipment_id` is null
- For equipment destinations:
  - equipment must belong to tenant
  - equipment must be active
  - equipment must have a site
  - destination site is resolved from equipment and persisted with `dst_equipment_id`
  - tank-specific checks are capability checks, not special material checks
- Backend validation must prefer `material_id` when provided and still verify:
  - selected material belongs to selected material type
  - selected material is active
  - UOM is compatible with the output quantity
  - selected destination equipment/site is valid

## Output Equipment Availability and Assignment
- When output destination is `equipment`, the UI should show an equipment selector/dialog filtered by:
  - active equipment only
  - equipment status usable for production/storage
  - equipment site compatible with the destination/source site context
  - equipment type/capability matching the step's equipment requirements when requirements exist
  - no conflicting active assignment or reservation from another batch/step
- The selector should show enough operator context:
  - equipment code/name
  - equipment type
  - site
  - status
  - current inventory balance when available
  - capacity when available
  - reservation/assignment state
- Disabled candidates should remain visible only when that helps explain why they cannot be selected; otherwise hide unusable equipment by default.
- Selecting an output destination equipment should also ensure the equipment is assigned to the current process step execution:
  - if already assigned to this step, reuse it
  - if reserved for this step/batch but not assigned, offer/perform assignment during save
  - if unassigned but available, create a step equipment assignment during save or before posting output
  - if conflicting, block save/post with a clear reason
- The output row remains the inventory posting source of truth. Equipment assignment is supporting execution context, not a substitute for `dst_equipment_id` on the movement line.
- A later bulk allocation helper may let the user enter one total quantity and select multiple equipment, but it should generate one output row per destination before posting.

## Server API Direction
- Extend or wrap existing functions rather than adding browser-side direct table writes.
- Likely changes:
  - `create_batch_from_recipe_release`: accept and persist `scale_factor`, scale flat material plans.
  - `create_batch_from_recipe_tree_release`: accept and persist `scale_factor`, scale tree material plans and outputs.
  - `batch_step_save_material_actuals`: enforce material type, quantity policy, lot/UOM/site compatibility, and available stock.
  - new read helper if needed: `batch_step_material_inventory_check(p_batch_step_id, p_filter jsonb)`.
  - `batch_step_post_inventory_outputs`: accept generic storage target fields.
  - inventory read/write models: carry source/destination equipment ids as first-class balance dimensions.

## Rollout
1. Batch create `scale_factor` and scaled material plans.
2. Default actual input qty from scaled plan.
3. Inventory check action and save-time availability blocking.
4. Inventory schema/read-model support for equipment as a balance dimension.
5. Generic storage target for output and equipment/tank destinations.
6. Full inventory selector dialog and lot-fill workflow.
7. Add material input shortcut.
8. Recipe quantity-policy tolerance and required-reason enforcement.

## Phase 1 Implementation Notes
- `create_batch_from_recipe_release` accepts `scale_factor`, persists it, and scales copied flat material plans after calling the existing legacy batch creation function.
- `create_batch_from_recipe_tree_release` accepts `scale_factor`, persists it, scales copied step material inputs/requirements/outputs, and stores `recipe_qty` / `scaled_qty` metadata.
- `BatchCreateDialog` exposes a positive numeric scale factor and `BatchList` sends it to both recipe-release RPCs.
- `BatchStepExecution` defaults actual material quantities from scaled `mes.batch_material_plan.planned_qty`.
- `BatchStepExecution` checks inventory with `inventory_lot_balance_search` on demand and before saving actual material rows.
- Material input rows can choose a source equipment/tank. Blank source equipment means ordinary site stock (`equipment_id = null`).
- `batch_step_save_material_actuals` also validates positive quantities, planned material type compatibility for planned and extra rows, source-site/equipment compatibility, active lot status, and matching inventory stock before writing actuals.
- `batch_step_save_material_actuals` and `batch_step_complete_backflush` derive source site from a selected active source equipment when the source site is not otherwise resolved.
- Backflush consumes from the selected `source_equipment_id` when present; otherwise it consumes site-level stock (`equipment_id = null`).
- `inv_movement_lines` has `src_equipment_id` / `dst_equipment_id`; `inv_inventory` has nullable `equipment_id`; inventory read models expose and filter equipment.
- `batch_step_post_inventory_outputs` accepts `dest_equipment_id`, validates the equipment/site relationship, writes `dst_equipment_id`, and refreshes the projection.
- Existing inventory commands that do not provide equipment remain site-only and write `equipment_id = null`.

## Open Decisions
- Exact tolerance defaults when recipe has no `quantity_policy`.
- Whether stock check should also run during completion for non-backflush/manual-consumption paths.
- Migration path for existing stock rows whose equipment is unknown and should remain `equipment_id = null`.
- Full selector-dialog UX for choosing a lot from inventory check results.
