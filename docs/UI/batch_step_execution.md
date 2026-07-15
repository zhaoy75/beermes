## Purpose
- Use one dedicated page for one batch step execution workspace.
- Keep batch-wide operations on `BatchEdit` and move step-wide execution input here.
- Material scaling, inventory check, generic equipment/tank storage, and output destination design is defined in:
  - `specs/process-step-material-inventory-grand-design.md`

## Entry Points
- バッチ管理 -> 工程実行一覧 -> row click
- バッチ管理 -> 工程実行一覧 -> 詳細

## Route
- `/batches/:batchId/step/:stepId`
- Route remains release-gated / development-gated until explicitly promoted.
- Authenticated tenant users may use the page when development-mode routing makes it available.

## Users and Permissions
- Authenticated tenant users can input and maintain batch-step execution data.
- Existing development-mode route visibility remains unchanged.
- Administrative rollback, cancellation, and manual step-definition operations retain their separate tenant-admin rules.

## Page Layout
- batch / step context
- step execution control
- parameters
- quality checks
- planned materials
- actual materials
- equipment assignments
- execution logs
- deviations
- section headers and action rows do not render explanatory helper-note copy; business note/comment inputs remain available where defined below

## Ownership Boundary
- this page owns:
  - step status
  - step started / ended timestamps
  - step notes
  - actual parameter input
  - QA result input
  - actual material rows
  - equipment assignment rows
  - execution logs
  - deviations
- this page does not own:
  - batch header edit
  - actual yield
  - filling / packing
  - lot dag
  - batch relation

## Header Summary
- back button
  - move to batch edit page `/batches/:batchId`
- save step inputs button
- batch code
- product name
- released recipe link summary
- hierarchy path when available
  - source:
    - `mes.batch_step.planned_params.hierarchy.path_names`
    - fallback `mes.batch_step.snapshot_json.hierarchy.path_names`
  - example display:
    - `Brewing / Mashing / Mash In`
- step no
- step code
- step name
- step template
- step type
- planned duration
- instructions

## Step Execution Control
- editable:
  - status
  - started at with shared Flatpickr date-time picker
  - ended at with shared Flatpickr date-time picker
  - material source site when material actual rows can be saved
  - notes
- save target:
  - `public.batch_step_save_execution(p_batch_step_id uuid, p_patch jsonb)`
  - backflush completion uses additive wrapper `public.batch_step_complete_backflush_release`
- backflush source-site behavior:
  - default from `mes_batches.manufacturing_site_id`, then compatible batch meta site keys, or a single unambiguous equipment assignment/reservation site
  - if no default can be resolved, user selects an active `mst_sites` row on the step page
  - completion passes the selected value as `p_patch.source_site_id`
  - do not use embedded `mst_sites.site_type_id` PostgREST relationships for this selector
- material actual source-site behavior:
  - the same source-site selector is used for material actual save and backflush completion
  - inventory check and material actual save are blocked in the UI when rows consume site stock and no source site can be resolved
  - source equipment may still derive the source site when a single active equipment site is selected
- state machine:
  - enforced by server for non-backflush save
  - lock current step before transition
  - reject transition out of terminal statuses
  - reject `open -> completed`
  - auto-set current `started_at` when moving into `in_progress` and blank
  - auto-set current `ended_at` when moving into `completed` / `skipped` and blank
  - find next step by `step_no`
  - if next step status is `open`, set it to `ready`
  - update batch status to `in_progress`, `hold`, or `finished` when the transition clearly implies it
- nested recipe behavior:
  - this page still owns exactly one executable `mes.batch_step`
  - group nodes from `flow.process_tree[]` do not get their own execution page
  - previous/next behavior follows generated flat `step_no`, not tree display sequence
  - hierarchy path is display context only

## Parameters
- planned source:
  - `mes.batch_step.planned_params.parameters`
  - fallback `mes.batch_step.snapshot_json.parameters`
- for tree-released recipes, these arrays come from the executable process-tree node selected during release
- actual result input:
  - actual value
  - comment
  - assigned equipment selector when equipment assignments exist
- save target:
  - `public.batch_step_save_execution`
  - stored in `mes.batch_step.actual_params`

## Quality Checks
- planned source:
  - `mes.batch_step.quality_checks_json`
  - fallback `mes.batch_step.snapshot_json.quality_checks`
- for tree-released recipes, planned quality checks come from the executable process-tree node selected during release
- editable:
  - result status
  - result value
  - checked at with shared Flatpickr date-time picker
  - checked by
  - result note
  - assigned equipment selector when equipment assignments exist
  - HACCP / CCP badge and critical-limit context when the recipe snapshot has HACCP fields
- save target:
  - `public.batch_step_save_execution`
  - stored in `mes.batch_step.quality_checks_json`
- HACCP completion behavior in this slice:
  - required HACCP / CCP rows must have a result status before completion
  - failed critical-limit policy remains a business-rule ambiguity and is not auto-posted until approved

## Planned Materials
- readonly reference only
- source:
  - `mes.batch_material_plan`

## Actual Materials
- editable rows:
  - material
  - lot
  - actual qty
  - uom
  - consumed at with shared Flatpickr date-time picker
  - source equipment/tank selector; blank means ordinary site stock
  - assigned equipment selector when equipment assignments exist
  - outcome: `使用` or planned `使用なし`
  - mandatory no-use reason when the planned actual quantity is zero
  - note
- default actual qty should come from scaled `mes.batch_material_plan.planned_qty`
- users may override actual qty; save is blocked by inventory validation now, and by recipe quantity policy after that policy is implemented
  - each row provides an `在庫から選択` action backed by `public.batch_step_material_source_get(uuid, jsonb)`
  - the picker returns separate candidates for site stock, unallocated equipment stock, and every matching allocation
  - selecting a candidate fills the exact material, lot, source site/equipment, UOM, and optional allocation; split consumption uses multiple actual rows
  - compatible plan/source UOMs are matched through their multiplicative base factors; the picker suggests the plan quantity converted into the exact source-position UOM
  - when saved actuals already exist, restore their one common `source_site_id` before using batch/equipment fallback so reopening does not change the source context
  - saving actual material rows requires a resolved source site from batch metadata, the page selector, or selected source equipment
- users may add extra material actual rows only for material types allowed by the recipe step or recipe-level material fallback
- material type/material selection should use the shared material picker dialog:
  - see `docs/UI/material_picker_dialog.md`
  - restrict selectable material types to recipe-allowed material types for this step unless a caller-specific override is explicitly enabled
  - the picker may create a lightweight material type/material only when the user has permission and the caller enables it
  - lot/source inventory selection remains separate from this material-master picker and uses the stock-source picker described above
- material action metadata:
  - read from `mes.batch_material_plan.requirement_json.execution`
  - fallback to `mes.batch_material_plan.snapshot_json.execution`
  - show action type, timing, condition, confirmation requirement, and reason requirement when present
- material action confirmation:
  - editable in the expanded actual-material row
  - fields:
    - confirmed
    - confirmed at
    - confirmed by
    - reason
    - note
  - persisted in `mes.batch_material_actual.snapshot_json.material_action_confirmation`
- save target:
  - `public.batch_step_save_material_actuals(p_batch_step_id uuid, p_rows jsonb)`
  - stored in `mes.batch_material_actual`
- inventory status and actions:
  - saving an actual displays `未反映` and changes no lot or inventory quantity
  - positive `exact`/`estimate` rows expose `使用確定`; the operator previews the server allocation before posting
  - `backflush` rows are posted only by the backflush completion action
  - an effective durable issue claim displays `在庫反映済`; the row is then read-only for inventory identity fields
  - a reversed claim displays the reversal state; completed/backflush corrections use the administrative atomic correction functions rather than editing the row
  - `使用確定` requires current batch and step row versions, a preview hash, and a stable request key
  - an active stocktake at the source site blocks posting without discarding saved actual input
  - add/save/`使用確定` controls are disabled when the step is `completed`, `skipped`, or `cancelled`, or the batch is `finished`; the server independently rejects the same ordinary write paths
  - completed-step/backflush correction is not unlocked by a client flag; it uses the separate tenant-admin atomic correction workflow
- server validation:
  - derive tenant from JWT
  - assert selected step belongs to tenant
  - assert batch is live
  - recheck material, lot, and UOM ownership/compatibility
  - reject extra actual rows whose material type is not defined by this step or recipe-level material fallback
  - derive source site from selected source equipment when the source site is otherwise unresolved
  - reject material actual IDs that do not belong to the selected step
  - reject lot timestamps after consumed timestamp
  - reject source candidates or saved actual rows that introduce a second source site for the same step
  - when `allocation_id` is set, revalidate its exact source and target batch/step/material-plan relationship
  - under the equipment-position/allocation locks, reject unallocated quantity above unreserved availability and allocated quantity above the linked allocation's remaining quantity
  - require every terminal step to resolve each active plan through effective posted use or an explicit planned no-use outcome with reason
  - reject deletion or inventory-identity editing after an issue, reversal, or correction claim exists
  - reject duplicate selected actual IDs, and require the posted movement-line sum for each claim to equal that actual's quantity
  - derive plan-linked correction material/UOM from the plan and reject an inconsistent lot or supplied identity

## Intermediate Output Posting
- Output rows with `output_type = intermediate` can be posted to inventory from the output tab.
- Output row editing:
  - user selects material type/material through the shared material picker dialog
  - the picker browses material types by tree and lists active materials under the selected type subtree
  - the picker may create a lightweight material type/material only when the user has permission and the caller enables it
  - planned output rows default from the released recipe/batch step snapshot
  - extra output rows must resolve to an active material master row; if creation is enabled, the shared picker creates the master row before selection
  - user enters actual quantity and UOM
  - output material, destination kind, destination site/equipment, and actual quantity remain on one compact visual row; horizontal scrolling is preferred to stacked controls
- Output rows should support a generic destination choice:
  - site inventory
  - equipment/tank, resolved to an owning site by backend validation and stored as an inventory balance dimension
- Destination UX:
  - use an explicit choice such as `拠点在庫` / `設備・タンク`
  - when `拠点在庫` is selected, show destination site and save with `dest_equipment_id = null`
  - when `設備・タンク` is selected, show equipment selector and derive/display the destination site from equipment
  - prevent save/post when selected equipment has no valid site or does not match the resolved site
- Multiple equipment destinations:
  - one output row represents one material and one destination
  - if the same output is split into multiple equipment/tanks, create one row per equipment/tank
  - do not store multiple destination equipment ids on one output row
- Equipment selection for output destination:
  - show available equipment based on active equipment status, usable production/storage state, current site context, and this step's equipment requirements
  - show equipment type, site, status, current inventory/capacity when available, and reservation/assignment state
  - block conflicting or unavailable equipment with a clear reason
  - selecting destination equipment should also assign or confirm assignment of that equipment to the current process step execution
  - if already assigned to this step, reuse the assignment
  - if reserved for this batch/step, assign during save/post
- Posting target:
  - `public.batch_step_post_inventory_outputs(p_batch_step_id uuid, p_rows jsonb)`
- Posting behavior:
  - creates posted `production_receipt` movement
  - creates intermediate lots linked to batch and batch step
  - refreshes inventory projection
  - returns existing posted movement if the step was already posted
- Material master creation is not done inline on this page; output material must resolve to an existing active material, optionally created through the shared picker when enabled.
- Correction / void of posted intermediate receipts is not implemented in this slice.

## Trace / Data Capture
- planned source:
  - `mes.batch_step.snapshot_json.data_capture_templates`
  - fallback `mes.batch_step.planned_params.data_capture_templates` when available
- trace rows are rendered from released template fields.
- `DAILY_PROCESS_OBSERVATION` is rendered as a compact editable table, with one saved `data_capture[]` row per table row.
- Material-action confirmation is edited only on the corresponding actual-material row and persisted in `mes.batch_material_actual.snapshot_json.material_action_confirmation`.
- Legacy `MATERIAL_ACTION_CONFIRMATION` trace rows are hidden but preserved when other execution details are saved.
- Other trace templates keep the generic card-style field layout.
- A template marked `required_for_completion` must have a captured row before status can change to `completed`.
- Required trace fields and numeric `min`, `max`, and `precision` constraints are enforced by the page and both server completion paths.
- supported first-pass field editing:
  - number
  - integer
  - text / string
  - date
  - time
  - timestamp / datetime
  - boolean
  - select / enum
- save target:
  - `public.batch_step_save_execution`
  - stored in `mes.batch_step.actual_params.data_capture`
- persisted shape:
  - `template_code`
  - `template_name`
  - `captured_at`
  - `captured_by`
  - `fields`
  - `note`
- no new trace table is introduced in this slice; normalized trace storage remains a future reporting/audit enhancement.

## Equipment Assignments
- editable rows:
  - equipment
  - assigned at with shared Flatpickr date-time picker
  - released at with shared Flatpickr date-time picker
- assignment role remains an internal compatibility value (`main` for the first assignment and `aux` thereafter) and is not shown as an editable field
- new rows default `released_at` to 24 hours after `assigned_at`; existing persisted timestamps are not rewritten
- assignment cards use a compact desktop grid; assignment note is a single-line field limited to 120 characters
- planned equipment requirements are not rendered as a separate panel; requirement data remains internal to validation, ranking, and mismatch feedback
- reservations that cover multiple consecutive steps are visible only on the steps listed in `equipment_reservation.meta_json.batch_step_ids`
- provide a one-click action to prepare assignment rows from all unlinked reservations before saving
- save target:
  - `mes.batch_equipment_assignment`
  - existing `public.batch_step_save_equipment_assignments` RPC remains the server-side save path in this slice

## Execution Logs
- editable rows:
  - event type
  - event at with shared Flatpickr date-time picker
  - comment
- save target:
  - `mes.batch_execution_log`

## Deviations
- editable rows:
  - deviation code
  - summary
  - severity
  - status
  - opened at with shared Flatpickr date-time picker
  - closed at with shared Flatpickr date-time picker
  - note
- save target:
  - `mes.batch_deviation`

## Compatibility Note
- this page must not affect:
  - batch header save
  - actual yield dialog
  - `product_produce`
  - filling / packing
  - `product_filling`
  - lot dag
  - batch relation
- this page is the owner of step auto-progression in the current UI phase
- existing production RPC files are not modified by this implementation slice
- normal-user visibility remains unchanged because this route is still gated
- nested recipe support must not change the execution table contract:
  - one route for one executable `mes.batch_step`
  - one status per executable step
  - group status is derived by summary pages, not saved here
