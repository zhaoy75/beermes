## Purpose
- Use one dedicated page for one batch step execution workspace.
- Keep batch-wide operations on `BatchEdit` and move step-wide execution input here.

## Entry Points
- バッチ管理 -> 工程実行一覧 -> row click
- バッチ管理 -> 工程実行一覧 -> 詳細

## Route
- `/batches/:batchId/step/:stepId`
- Route remains release-gated / development-gated until explicitly promoted.
- Normal users must not see this page or related navigation while the feature is hidden.

## Users and Permissions
- Tenant User: input and maintain step execution data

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
  - notes
- save target:
  - `public.batch_step_save_execution(p_batch_step_id uuid, p_patch jsonb)`
  - backflush completion uses additive wrapper `public.batch_step_complete_backflush_release`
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

## Parameters
- planned source:
  - `mes.batch_step.planned_params.parameters`
  - fallback `mes.batch_step.snapshot_json.parameters`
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
  - assigned equipment selector when equipment assignments exist
  - note
- save target:
  - `public.batch_step_save_material_actuals(p_batch_step_id uuid, p_rows jsonb)`
  - stored in `mes.batch_material_actual`
- server validation:
  - derive tenant from JWT
  - assert selected step belongs to tenant
  - assert batch is live
  - recheck material, lot, and UOM ownership/compatibility
  - reject material actual IDs that do not belong to the selected step
  - reject lot timestamps after consumed timestamp

## Intermediate Output Posting
- Output rows with `output_type = intermediate` can be posted to inventory from the output tab.
- Posting target:
  - `public.batch_step_post_inventory_outputs(p_batch_step_id uuid, p_rows jsonb)`
- Posting behavior:
  - creates posted `production_receipt` movement
  - creates intermediate lots linked to batch and batch step
  - refreshes inventory projection
  - returns existing posted movement if the step was already posted
- Material master creation is not done from this page; output material must resolve to an existing active material.
- Correction / void of posted intermediate receipts is not implemented in this slice.

## Equipment Assignments
- editable rows:
  - equipment
  - assignment role
  - assigned at with shared Flatpickr date-time picker
  - released at with shared Flatpickr date-time picker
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
