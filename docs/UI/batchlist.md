## Purpose
- Search batch, Show list of batch important information
- Please Entry Points for add, edit, delete batch


## Entry Points
- 製造管理 -> バッチ管理

## Users and Permissions
- Admin / tenant admin: can edit batches and can run controlled cancellation for batches with movement/business history.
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
      a horizontal line 
      fields in entity_attr_set in domain "batch". 
        field name should be choose according to system language setting
        field text and input method should follow the attr_def rule
        date fields should use entity_attr.value_date as YYYY-MM-DD
  　
### バッチリスト
    a list columns include the same fields in search section and a 操作 column with edit & delete button 

### Batch Add Dialog
    Modal dialog to let user input 
      レシピ (optional, only shown when development mode is on)
      バッチ名 (should not to be blank)
	      開始日  with Flatpickr calendar picker, saved as YYYY-MM-DD or null when blank
	        blank dates must render blank in Safari and Chrome
	      終了日  with Flatpickr calendar picker, saved as YYYY-MM-DD or null when blank
	        blank dates must render blank in Safari and Chrome
      fields from entity_attr_set in domain "batch" (all optional at create time)
    A cancel and confirm button 
    

## Action
- Search

- Add
  A Batch Add dialog will shown to let user input related field.
  recipe selection is optional and should read from `mes.mst_recipe`
  recipe selection is hidden when `VITE_DEVELOPMENT_MODE` is off because recipe functions are still under development
  when selected, current released version should be derived from `mes.mst_recipe.current_version_id`
  when not selected, batch header only is created
  after user fill the form and click confirm button, call create_batch_from_recipe
  active batch attribute fields should be shown and saved to `entity_attr` after the batch is created
  at create time, do not force any batch attribute as required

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
     block when unsupported related live movements exist
     mark the batch cancelled/archived only after rollback succeeds
     show affected tax-report periods and next action
   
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

## Data Handling
- batch basic information stored in mes_batches
- selected recipe source:
  - `mes.mst_recipe`
  - `mes.mst_recipe_version`
- batch release function expands `mes.mst_recipe_version.recipe_body_json` into:
  - `mes.batch_step`
  - `mes.batch_material_plan`
- other attribute stored in entity_attr
- batch create attribute fields:
  - read active `attr_set`, `attr_set_rule`, and `attr_def` rows for domain `batch`
  - assign batch attr sets to `entity_attr_set`
  - save non-empty values to `entity_attr`
- batch deletion/cancellation:
  - no-history delete uses a safe physical delete path
  - history-bearing cancellation uses backend preview/execute RPCs
  - cancellation audit is stored in `mes_batches.meta.batch_cancellation` in the first implementation
  - confirmed tax report snapshots remain immutable
  - draft reports referencing rollback targets are marked `stale`

## other
- this page should be multilanguage (english and japanese)
