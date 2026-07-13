## Purpose
- Enter and update batch actual results and additional industry attributes (stored in `entity_attr_set`)
- Manage batch relation and navigate to filling / packing workflow
- Show released recipe information and batch execution status without breaking current operational flows


## Entry Points
- 製造管理 -> バッチ管理　→　編集
- 製造管理 -> バッチ管理　→　追加 -> 作成

## Users and Permissions
- Normal tenant users keep the existing production Batch Edit behavior.
- While execution-detail features are hidden:
  - step execution status, execution summary navigation, and tree hierarchy display remain development-mode gated
  - authenticated tenant users may call the tenant-scoped execution read/write RPCs when the route is available
  - administrative cancellation, rollback, and manual step-definition actions retain tenant-admin authorization

## Page Layout
### Header: バッチ管理
- Title: バッチ実績入力
- Primary actions include `仕込簿プレビュー`, which opens an in-browser brewing ledger preview for the current batch.

### Body: 
- There are 4 sections
  1. basic information
  2. step execution
  3. filling
  4. batch relation


  
### Modal Dialog
-  material input dialog
-  beer_tax_move dialog
-  batch relation dialog
-  batch actual yield dialog (new)

### Navigation
- Batch Packing button (移送詰口管理): navigate to Batch Packing page for current batch
  - before navigation, saved `mes_batches.actual_start` must exist
  - if `実績開始日` is entered in the form but not saved yet, block navigation and ask the user to save it first


## Field Definitions
### basic information section 
    バッチコード
      editable
      required
      saved to `mes_batches.batch_code`
      duplicate values are allowed; `mes_batches.id` remains the canonical identifier
    ステータス
      changing status should show a confirmation dialog before the selected value is accepted
      if the user cancels the confirmation dialog, restore the previous status value
    product_name 
	製造拠点 / 移動元拠点
      optional active tenant-site selector
      saved to `mes_batches.manufacturing_site_id`
      mirrored to batch meta compatibility keys
      active site choices must load independently from the `BREWERY_MANUFACTUR` registry lookup
      the brewery-type lookup is used only to filter the actual-yield site selector and resolves tenant override before system fallback
	　actual_yield 
      can only be input when batch status is 製造中 or 完了
      must be greater than 0 and must not exceed 1000000
	  actual_yield_uom dropdown list from uom with domain volume
      actual_yield site dropdown list from mst_sites
        only sites with site_type = BREWERY_MANUFACTUR can be shown and selected
    計画開始日  with shared Flatpickr calendar picker
    計画終了日  with shared Flatpickr calendar picker
    実績開始日　with shared Flatpickr calendar picker
      if no actual_start is saved, this field must stay blank; do not default from 計画開始日
      this value must be saved before the user can open 移送詰口管理 from this page
　　 実績終了日  with shared Flatpickr calendar picker
    
    a horizontal line 
      fields in entity_attr_set in domain "batch". 
        field name should be choose according to system language setting
        field text and input method should follow the attr_def rule
        save-time validation for entered values must follow attr_def conditions:
          - num_min / num_max
          - text_regex
          - allowed_values
        if any entered batch attribute is invalid, batch save must be blocked and the field error must be shown inline
        required / non-null batch attributes are not forced on ordinary batch save, but must be completed before actual yield entry

    a horizontal line 
      released recipe information
        read-only
        use `mes_batches.released_reference_json`, `mes_batches.recipe_json`, `mes_batches.mes_recipe_id`, `mes_batches.recipe_version_id`
        place this as a simple inline row inside basic information section, not as a block or dedicated page section
        show only current recipe link and version summary
        if `mes_recipe_id` and `recipe_version_id` exist, clicking the link should move to `/recipeEdit/:recipeId/:versionId`
        do not show recipe description, base quantity, output summary, or recipe version id
        if no recipe is attached, show explicit empty state
        do not show a target table on Batch Edit; target metrics remain managed in Recipe Edit and recipe release data

    仕込簿 preview
      button label: `仕込簿プレビュー`
      source data:
        - current `mes_batches` batch header fields already loaded on the page
        - released recipe snapshot from `mes_batches.recipe_json`
        - released recipe reference from `mes_batches.released_reference_json`
        - execution step summary rows from `public.batch_execution_detail_get` when available
        - filling / packing rows already loaded on the page
        - actual material detail rows only when the Batch Edit read model exposes them
      preview sheets:
        - `Brewing Sheet`
        - `Fermentation Sheet`
      behavior:
        - open a modal dialog on the Batch Edit page
        - render paper-like sheets in the browser with tabs for `Brewing Sheet` and `Fermentation Sheet`
        - follow Recipe Preview's presentation pattern: gray scroll canvas, centered white sheet, compact document toolbar
        - mimic the supplied `仕込み帳簿.xlsx` structure with dense bordered cells, gray section headers, and workbook-style labels
        - visible labels, unit rows, and section blocks should match the workbook template where practical
        - `Brewing Sheet` should show the numbered process sections: Target, Checker/Malt/Water Adjustment, Milling, Mashing, Lautering, Boiling, Whirlpool, Cooling, and Memo
        - `Fermentation Sheet` should show the fermentation day ledger, yeast/additions/disposal blocks, transfer/sample-check blocks, and filling block
        - provide compact zoom out, zoom in, and reset-to-100% controls; default zoom should fit more of the sheet in the modal than 100%
        - do not populate material/addition rows from recipe planned material definitions such as `material_requirements[]`
        - keep material/addition rows blank when actual material detail rows are not available on Batch Edit
        - reuse the existing brewing ledger data extraction rules where possible for non-material fields
        - do not download an Excel file from this preview button
        - keep the existing Excel template/export helper available for a separate export action if one is added later
      first implementation does not query step-detail actual trace rows from Batch Edit; those remain on the dedicated 工程実行 page until the Batch Edit read model exposes them.

    a horizontal line
      step execution section header should contain compact execution summary
        batch status
        progress
        current step
        open deviation count
      section design should borrow the Recipe Edit Materials section:
        - compact white section with border, shadow, and rounded corner
        - border-bottom header with compact title/action layout
        - compact table header and row cell padding
        - action column uses compact icon buttons
      do not show a dedicated large execution summary block
      source should be additive read model RPC `public.batch_execution_detail_get`
      this RPC allows authenticated tenant users and derives tenant identity server-side
      if steps were released from a nested process tree, show hierarchy context from:
        - `mes.batch_step.planned_params.hierarchy`
        - `mes.batch_step.snapshot_json.hierarchy`
      display step path as compact text such as `Brewing / Mashing / Mash In`
      state machine is not executed on this page
      when a step is completed or skipped on 工程実行 page, this page only reflects the updated step statuses
      show a compact link to the dedicated execution summary page only when development mode is on
      Batch Edit may add a new process step and delete an existing process step through command RPCs. Deletion requires tenant-admin authorization plus the current step row version and rejects steps with execution, material, equipment, reservation, deviation, log, or inventory history.
      Adding a process step is a two-phase workflow:
        - only tenant admins can see or open the manual-step definition action while the feature is development-gated
        - `工程を追加` navigates to the same full process-step definition page source used by Recipe Edit's `工程ステップを編集`
        - the definition page captures main information, input/output materials, equipment requirements, parameters, QA, and trace definitions
        - save calls `public.batch_step_manual_create` so the step and material plans are created atomically
        - successful creation navigates to `工程実行` for actual-result entry
        - definition data is stored in the new step's planned/snapshot fields; actual data remains in execution tables and `actual_params`
        - released recipe-generated step definitions are not edited by this flow
      Batch Edit must not allow changing process-step order:
        - no drag/drop
        - no editable `step_no`
        - new process steps append after the current maximum `step_no`
        - the definition page displays the next number derived from current batch steps; the create RPC remains authoritative at save time
        - to change order, the user must delete the process step and add it again

    compatibility note
      actual_yield dialog and save flow must remain unchanged while the new sections are added
  　 
### batch relation list 
    purpose: manage lineage between batches (mes_batch_relation)
    layout:
      - table list of relations for current batch
      - toolbar: Add Relation, Edit, Delete
    table columns:
      - relation_type (enum: split / merge / blend / rework / repackage / dilution / transfer)
      - src_batch (batch code)
      - dst_batch (batch code)
      - quantity
      - uom
      - ratio
      - effective_at (datetime)
    rules:
      - src_batch_id and dst_batch_id cannot be the same
      - if current batch is the edited batch:
          - show relations where current batch is src or dst
      - if there is no relation record, hide this section on batch edit page
      - quantity optional, ratio optional (both can be null)
      - uom required when quantity is set
      - effective_at default now

### batch relation dialog (new)
    fields:
      - relation_type (select enum)
      - src_batch (batch selector)
      - dst_batch (batch selector)
      - quantity (numeric)
      - uom (select from mst_uom)
      - ratio (numeric)
      - effective_at (datetime picker)
    actions:
      - Save
      - Cancel

### material information section (not shown no needed in this phase)
    
### step edit section
    this is replaced by execution-side step maintenance and step execution visibility
    batch page does not edit source recipe steps
    batch page shows released execution-side steps
    released execution-side steps are always flat `mes.batch_step` rows, even when the recipe was authored as a tree
    group/process nodes from the recipe tree can appear only as display grouping, not as editable execution rows
    batch page can add/delete released execution-side `mes.batch_step` rows
    batch page cannot reorder released execution-side `mes.batch_step` rows
    step detail should not open in a drawer
    clicking a step row or 詳細 button should move to dedicated page `/batches/:batchId/step/:stepId`

### filling section
    a summary of move and filling information
    a button to edit filling information (a click will move to packing page, not launch a dialog)
    the filling summary table on this page is read-only for editing; do not show a row-level 編集 button
    keep row-level deletion only when deletion is allowed by the current implementation
    add a "Lot DAG" button at the left side of 移送詰口管理 button
    if click "Lot DAG" button, open the Lot DAG modal for current batch
    lot dag page data should be retrieved by rpc:
      - function: public.lot_dag_get_by_batch
      - parameter: p_batch_id = current batch id
    lot dag page should follow the specification defined in batchlotdag.md
    the packing page should follow the specification defined in batchpacking.md
    for filling (詰口) save, UI must call stored function public.product_filling(p_doc jsonb)
    source lot for filling should be resolved by calling rpc:
      - function: public.get_packing_source_lotid
      - parameter: p_batch_id = current batch id
    source site id should be resolved by source lot
    destination site id should be retrieved from destination site id input by user
    use returned source_lot_id as from_lot_id in product_filling payload
    if not found, show error: product_produce must be executed first
    this section must continue to work even when batch has no base recipe
    this section must not be replaced by step execution UI

## Action
    - add a button to input actual yield, when the button is click, show actual yield, uom (select from mst_uom by volume), and site.
    - actual yield site must be selected from `mst_sites`, but only `BREWERY_MANUFACTUR` sites are allowed.
    - if existing batch meta has non-manufacturing site id, do not auto-select it in the dialog.
    - when actual yield is saved, update the total product volume in filling section and call stored function `product_produce`.
    - before opening or saving actual yield, all required batch attributes from `entity_attr_set` / `attr_def` must be entered.
    - actual yield save must persist current batch attributes to `entity_attr` before calling `product_produce`.
    - if a non-`BREWERY_MANUFACTUR` site is submitted, show validation error and do not save.
    - redesign of batch page must keep this actual_yield operation intact

## Business Rules
  - Batch actual yield entry is for manufacturing result entry.
  - Manufacturing site for actual yield must be `BREWERY_MANUFACTUR`.
  - Stored function `product_produce` is the server-side source of truth and must reject non-manufacturing destination sites.
  - Batch attribute values stored in `entity_attr` must be validated against the linked `attr_def` conditions before save when a value is entered.
  - Missing / blank `entity_attr` values on Batch Edit do not block ordinary batch save.
  - Missing / blank required `entity_attr` values block `実績生産量を入力` and actual-yield save.


## Data Handling
- batch basic information stored in mes_batches
- manufacturing/source site is read from `mes_batches.manufacturing_site_id` first, with legacy batch-meta fallback
- other attribute stored in entity_attr
- batch relation stored in mes_batch_relation
- released recipe snapshot stored in `mes_batches.recipe_json` and `mes_batches.released_reference_json`
- execution status stored in `mes.batch_step` and related execution tables
- batch edit execution section reads execution details through `public.batch_execution_detail_get`
- nested recipe hierarchy display reads hierarchy metadata from released step snapshots and does not re-read mutable recipe draft data

## other
- this page should be multilanguage (english and japanese)
