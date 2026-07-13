## Purpose
- Search batch, Show list of batch important information
- Please Entry Points for add, edit, delete batch


## Entry Points
- 製造管理 -> バッチ管理

## Users and Permissions
- Admin / tenant admin: can edit batches and can run controlled cancellation for batches with movement/business history.
- Authenticated tenant users may create batches from approved recipes when recipe selection is available.
- Draft recipe release remains tenant-admin-only even if a client crafts `allow_draft = true`.
- Existing development-mode visibility for recipe selection remains unchanged.
- Tenant User:
  - can physically delete only batches with no movement history, no tax report refs, no active tax corrections, and no MES execution/business history
  - cannot delete/cancel a batch with movements or other business history
  - receives a warning message when trying to delete a history-bearing batch without enough privilege

## Page Layout
### Header: バッチ管理
- Title: バッチ管理
- Button: バッチ作成、検索

### Body: 
- There are two section
  1. search section
  2. バッチリスト
  
### Modal Dialog
-  Batch Add Dialog

## Field Definitions
### search section
    search field should include:
      バッチ名
      ステータス
	      開始日  with shared Flatpickr calendar picker, date-only YYYY-MM-DD
	      終了日  with shared Flatpickr calendar picker, date-only YYYY-MM-DD
      アーカイブ済みを表示 checkbox
      all non-attribute search controls should be shown in one desktop row
      バッチ名／メモ search should be shorter than before so status, dates, reset, and アーカイブ済みを表示 fit in the same row
      a horizontal line 
      fields in entity_attr_set in domain "batch". 
        field name should be choose according to system language setting
        field text and input method should follow the attr_def rule
        date fields should use entity_attr.value_date as YYYY-MM-DD
  　
### バッチリスト
    a list columns include the same fields in search section and a 操作 column with edit & delete button
    the table has row checkboxes and a header checkbox for selecting visible rows
    when one or more rows are selected, show selected count, clear selection, and selected delete action

### Batch Add Dialog
    Modal dialog to let user input 
      レシピ (optional, only shown when development mode is on)
      スケール係数
        shown directly under レシピ when recipe selection is visible
        default 1
        must be greater than 0
        saved to `public.mes_batches.scale_factor`
        recipe-backed batch creation uses it to scale material input/output planned quantities
      バッチ名 (should not to be blank)
	      開始日  with Flatpickr calendar picker, saved as YYYY-MM-DD or null when blank
	        blank dates must render blank in Safari and Chrome
	      終了日  with Flatpickr calendar picker, saved as YYYY-MM-DD or null when blank
	        blank dates must render blank in Safari and Chrome
      製造拠点 / 移動元拠点 (optional site selector; required before backflush completion can consume material inventory)
      fields from entity_attr_set in domain "batch" (all optional at create time)
    A cancel and confirm button 
    

## Action
- Search

- Add
  A Batch Add dialog will shown to let user input related field.
  recipe selection is optional and should read from `mes.mst_recipe`
  only active recipes whose `current_version_id` resolves to an `approved` version may be listed or accepted at confirmation time
  recipe selection is hidden when `VITE_DEVELOPMENT_MODE` is off because recipe functions are still under development
  when selected, current released version should be derived from `mes.mst_recipe.current_version_id`
  when not selected, batch header only is created
  recipe option loading must include or refetch:
    - `mes.mst_recipe.current_version_id`
    - `mes.mst_recipe_version.status`
    - `mes.mst_recipe_version.schema_code`
    - enough `mes.mst_recipe_version.recipe_body_json` shape to detect `flow.process_tree[]`
  selected recipe version should be inspected for recipe body shape:
    - flat v1 / no `flow.process_tree[]`: use flat release path
    - nested v2 / has `flow.process_tree[]`: use tree-aware release path after preview validation
  after user fill the form and click confirm button:
    - if development mode is on and a flat recipe is selected, call additive wrapper `create_batch_from_recipe_release`
    - if development mode is on and a nested process-tree recipe is selected, call `create_batch_from_recipe_tree_release`
    - if no recipe is selected, keep the existing batch-header creation path unchanged
    - pass `scale_factor` to recipe-backed creation so `mes.batch_material_plan.planned_qty` and planned output snapshots are scaled while the recipe snapshot remains unchanged
  before tree release:
    - call `recipe_process_tree_preview`
    - block release if preview returns release-blocking errors
    - show flattened executable step order and hierarchy path when validation warnings exist
  confirm must always refetch the active recipe header and exact current version, require that version to remain approved, and use the refreshed schema/body shape before choosing a release RPC
  active batch attribute fields should be shown and saved to `entity_attr` after the batch is created
  at create time, do not force any batch attribute as required
  when a manufacturing/source site is selected, store it canonically in `mes_batches.manufacturing_site_id`
  mirror the value to `mes_batches.meta.manufacturing_site_id` and `meta.source_site_id` for compatibility with older consumers

- Edit
  move to batchedit page

- Delete
  check the batch history and user authority
   if batch has no movement history, no tax report refs, no active tax corrections, and no MES execution/business history, physical delete is allowed
   if the user is non-admin and the batch has movements or other business history, show warning:
     `移動履歴があるバッチの取消はテナント管理者のみ実行できます。`
   if the batch has business history and the user is tenant admin, use controlled cancellation:
     call `batch_delete_rollback_preview` and preview rollback plan
     require cancellation reason
     pass preview `plan_hash` to `batch_delete_rollback_execute`
     rollback supported related movements in backend transaction
     show preserved posted material issues when the backend reports `preserved_movements`
     preserved `RMISS-*` / `batch_step_backflush` material issue movements remain posted and are not inventory rollback targets
     block when unsupported related live movements exist
     mark the batch cancelled/archived only after rollback succeeds
     show affected tax-report periods and next action

- Multi-select Delete
  user can select multiple batches with row checkboxes
  header checkbox selects or clears the currently visible filtered/sorted rows only
  selected delete asks for one confirmation before processing
  selected delete does not use a backend bulk RPC; process selected batches sequentially with the normal per-batch delete rules
  for tenant admin:
    call `batch_delete_rollback_preview` for each selected batch
    call `batch_delete_rollback_execute` with preview `plan_hash`
  for non-admin:
    call `batch_archive_or_delete` for each selected batch
  if one selected batch returns `plan_changed` or `blocked`, stop processing and show the normal batch delete dialog for that batch with returned preview/blocker data
  after successful processing, remove deleted/cancelled batches from selection and refresh the list
  while selected delete is running, disable row actions, row checkboxes, and bulk controls
   
## Business Rules
- default value of search section
  開始日 should be two months previous when no remembered 開始日 exists
- 開始日 and 終了日 search values should be remembered in the browser immediately after either value changes and restored when the user returns to バッチ管理
- Reset restores 開始日 to the two-month default and clears 終了日, and the reset values become the remembered values
- 開始日 and 終了日 are date-only business dates; do not show or save time
- 終了日 filters are inclusive for the whole selected day
- normal users can delete only no-history batches
- normal users can not delete/cancel batches with movement history, tax refs, active tax corrections, or MES execution/business history
- no-history means no inventory movement refs, no tax refs, no active tax corrections, and no MES execution/business records such as material actuals, equipment assignments/reservations, execution logs, deviations, or started/non-open batch steps
- existing status checks may remain as UI guardrails, but backend history/authority checks are final
- history-bearing batch cancellation is tenant-admin-only
- execute must stop with `plan_changed` and require re-preview when movement state changed after preview
- posted material backflush issue movements may be preserved by cancellation; the preview must make this visible because inventory consumption remains posted
- bulk selected delete must preserve the same backend validation and authority rules as single-row delete
- bulk selected delete must stop at the first `plan_changed`, `blocked`, or RPC failure instead of skipping unsafe batches
- bulk selected delete should show a localized processed-count success message and tax-impact message when confirmed tax reports are affected

## Data Handling
- batch basic information stored in mes_batches
- backflush source site for recipe/material consumption batches is stored in `mes_batches.manufacturing_site_id`; compatible meta keys are fallback-only
- selected recipe source:
  - `mes.mst_recipe`
  - `mes.mst_recipe_version`
- recipe selector data contract:
  - recipe id/code/name
  - current version id
  - version number/status
  - `schema_code`
  - `recipe_body_json.flow.process_tree` presence or a backend-computed equivalent shape flag
- never route a selected recipe to the flat wrapper solely because the page did not load `recipe_body_json`
- flat batch release function expands `mes.mst_recipe_version.recipe_body_json.flow.steps[]` into:
  - `mes.batch_step`
  - `mes.batch_material_plan`
- tree batch release function expands executable leaves from `mes.mst_recipe_version.recipe_body_json.flow.process_tree[]` into:
  - `mes.batch_step`
  - `mes.batch_material_plan`
- tree release stores hierarchy metadata in:
  - `mes.batch_step.planned_params.hierarchy`
  - `mes.batch_step.snapshot_json.hierarchy`
  - `mes_batches.released_reference_json.process_tree_summary`
- other attribute stored in entity_attr
- batch create attribute fields:
  - read active `attr_set`, `attr_set_rule`, and `attr_def` rows for domain `batch`
  - assign batch attr sets to `entity_attr_set`
  - save non-empty values to `entity_attr`
- batch deletion/cancellation:
  - no-history delete uses a safe physical delete path
  - history-bearing cancellation uses backend preview/execute RPCs
  - selected delete loops over selected batch ids and uses the same safe physical delete or controlled cancellation RPCs per batch
  - cancellation audit is stored in `mes_batches.meta.batch_cancellation` in the first implementation
  - confirmed tax report snapshots remain immutable
  - draft reports referencing rollback targets are marked `stale`

## other
- this page should be multilanguage (english and japanese)
