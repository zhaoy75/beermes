# Shubo Management Grand Design

## Goal
- Manage `酒母` as durable inventory stock, not as free-form batch notes.
- Add canonical material type code `SHUBO` under the existing `YEAST` material type family, with English label `Yeast Starter`.
- Seed historical starter ledger data from `酒母受払管理表.xlsx.pdf` into the same movement-led inventory model.
- Add a Vue page under `在庫管理` to view, add, dispose, and export `酒母`.
- Use process-step editing and batch-step execution features to register normal `酒母` production and consumption movements.
- Generate the `酒母受払管理表` Excel from posted system movements.

## Existing System Fit
- Current inventory source of truth is movement-led:
  - `public.inv_movements`
  - `public.inv_movement_lines`
  - `public.lot`
  - `public.inv_inventory` is only a projection.
- Generic inventory read models are now available and should be reused first:
  - `public.inventory_lot_balance_search(jsonb)` for current lot/site stock.
  - `public.inventory_movement_ledger_get(jsonb)` for posted movement ledger rows and running balances.
- Generic raw-material write functions now cover important starter use cases:
  - `public.raw_material_inventory_create(jsonb)` can create manual/opening stock.
  - `public.raw_material_inventory_dispose(uuid, jsonb)` supports full and partial disposal.
  - raw-material adjust/move/dispose commands reject submitted UOMs that differ from the lot UOM.
- Batch backflush now writes canonical `inv_movement_lines.lot_id`; `inv_movement_lines.meta.lot_id` is only a legacy fallback for older rows.
- Existing MES execution already has:
  - `mes.batch_material_plan`
  - `mes.batch_material_actual`
  - `public.batch_step_complete_backflush_release`
  - `public.batch_step_post_inventory_outputs`
- Existing material type seed already has:
  - `YEAST`
  - `DRY_YEAST`
  - `LIQUID_YEAST`
  - `SLURRY_YEAST`
- Existing equipment type seed already has:
  - `YEAST_HANDLING`
  - `YEAST_PROPAGATION_TANK`
  - `YEAST_BRINK`
- The new design should extend these concepts instead of creating a separate ledger-only subsystem.

## Stored Function Reuse Policy
- Prefer existing stored functions for inventory posting whenever their validation and side effects are already correct.
- Do not introduce a starter-specific replacement for an existing function only to change labels or report wording.
- Use `酒母` read models to derive starter ledger semantics from existing generic movement records when possible.
- Add new stored functions only for gaps that existing functions do not cover.
- For Phase 1, starter-specific write functions should be thin wrappers:
  - `public.shubo_receive(p_doc jsonb)` validates starter-specific fields and delegates stock creation to `public.raw_material_inventory_create(jsonb)`.
  - `public.shubo_dispose(p_doc jsonb)` validates the target lot is `SHUBO` and delegates stock disposal to `public.raw_material_inventory_dispose(uuid, jsonb)`.
  - `public.shubo_ledger_get(p_filter jsonb)` derives the PDF-style ledger from `public.inventory_movement_ledger_get(jsonb)`.
- Thin wrappers must enrich the movement, movement line, and lot metadata returned by the delegated generic RPC in the same database transaction.
- Do not duplicate lot locking, UOM checks, negative-stock checks, projection refresh, idempotency, or movement insertion logic already implemented by existing RPCs.
- Treat starter transfer/split as a real gap: existing `raw_material_inventory_move` moves the full lot between sites and does not support partial split, same-site container transfer, or child-lot creation.

## Source Ledger Shape
- Source file: `/Users/zhao/Downloads/酒母受払管理表.xlsx.pdf`.
- The PDF is a Google Sheets export with one template page and one or more pages per `酒母名`.
- Observed columns:
  - `酒母名`
  - `年月日`
  - `受入元`
  - `受入時世代`
  - `受入先(or受入時容器)`
  - `受入量 (L)`
  - `払出先`
  - `払出Batch(該当の場合)`
  - `払出量 (L)`
  - `払出後在庫`
  - notes outside the table, such as `残20L廃棄`
- The ledger is grouped by starter name. Each group should map to one `mes.mst_material` row for `SHUBO` where practical.
- The seed must normalize inconsistent quantities such as `7L`, `7.0 L`, and `100.0 L` into numeric L values.
- Dates with omitted year, such as `11/14` or `7/1`, must inherit the most recent year within the same starter ledger section during seed preparation.

## Scope
- Add a new material type under `YEAST`:
  - code: `SHUBO`
  - English label: `Yeast Starter`
  - Japanese label: `酒母`
  - recommended attr sets: `material_common`, `material_yeast`
- Extend yeast material attributes to allow starter-specific form values:
  - add `shubo` or `starter` to `yeast_form`
  - retain `dry`, `liquid`, and `slurry`
- Seed historical materials and movements from the PDF:
  - material rows for each `酒母名`
  - receipt movements for `受入`
  - issue/dispose movements for `払出` and residual disposal notes
  - lot metadata for generation, source, and container
- Add the `酒母管理` page:
  - route: `/shuboInventory`
  - menu group: `在庫管理`
  - functions: view, add, dispose, export Excel
- Reuse generic inventory read/write RPCs for page operations where possible.
- Add thin `酒母` RPCs only for starter-specific validation, metadata enrichment, and ledger/report shaping.
- Add Excel export for `酒母受払管理表`.
- Update process-step editing so recipe/batch steps can declare `酒母` inputs and outputs.
- Update batch-step execution so authorized users can register actual `酒母` production, pitching, harvest, and disposal through server-side inventory RPCs.

## Non-Goals
- Do not create a separate authoritative `酒母` ledger table if movement tables can produce the ledger.
- Do not bypass `inv_movements`, `inv_movement_lines`, and `lot` for stock changes.
- Do not treat `inv_inventory` as authoritative.
- Do not change existing beer product production, filling, packing, tax report, or raw-material inventory behavior.
- Do not parse PDF files at runtime in the app.
- Do not edit existing `public.batch_step_complete_backflush` behavior directly.
- Do not expose unfinished process-step execution features to normal users without release gating.
- Do not require `CONSUME` `lot_edge` rows from existing backflush movements for the first ledger release.
- Do not implement partial transfer/split in Phase 1 unless the generic inventory layer first receives a reusable partial move/split capability.

## Material Model

### Material Type Tree
- Add:
  - `YEAST > SHUBO`
- Keep:
  - `YEAST > DRY_YEAST`
  - `YEAST > LIQUID_YEAST`
  - `YEAST > SLURRY_YEAST`
- Use these meanings:
  - `DRY_YEAST`: purchased dry yeast package.
  - `LIQUID_YEAST`: purchased liquid yeast package.
  - `SLURRY_YEAST`: harvested yeast slurry, usually not yet formalized as a starter batch.
  - `SHUBO`: usable starter stock managed in L and shown in the `酒母受払管理表`.
  - `SPENT_YEAST`: byproduct/waste classification, not active starter stock.

### Material Master
- Create one `mes.mst_material` row per starter name:
  - `White Labs WLP802`
  - `SafAle US-05`
  - `FermoAle AY4`
  - `Imperial Yeast A38 Juice`
  - `SafLager W-34/70`
  - `KOLN` or `KÖLN` according to existing naming policy
  - `Belle Saison`
  - `New England`
  - `Star Party`
  - `BRY-97`
  - `Nova Lager`
  - `Farmhouse`
  - `SafAle K-97`
- `base_uom_id` should resolve to L.
- `material_category` should remain `raw_material` unless the app introduces a separate `intermediate_material` category.
- Recommended `attrs`:
  - `material_key`
  - `yeast_form = shubo`
  - `strain_code`
  - `source_ledger_name`
  - `starter_family`
  - optional `fermentation_temp_min_c`, `fermentation_temp_max_c`, `attenuation_pct`

### Lot Metadata
- Store starter-lifecycle attributes on `lot.meta`:
  - `shubo_generation`
  - `source_kind`: `dry_yeast`, `liquid_yeast`, `harvested_tank`, `propagated_starter`, `manual_seed`
  - `source_text`: original ledger text such as `リキッドイースト`, `T104`, or `T302(B0314)`
  - `source_batch_id`
  - `source_batch_code`
  - `source_equipment_id`
  - `source_equipment_code`
  - `container_text`: original ledger container such as `L047`, `20Lkeg`, `コーネリアスケグ`
  - `quality_status`: `available`, `held`, `disposed`, `unknown`
  - `seed_source = shubo_ledger_pdf`
- Store movement-specific display fields on `inv_movement_lines.meta` where they differ from the lot:
  - `ledger_receipt_source`
  - `ledger_receipt_generation`
  - `ledger_receipt_container`
  - `ledger_issue_destination`
  - `ledger_issue_batch_code`
  - `ledger_balance_after_l`
  - `ledger_note`

## Movement Model

### Movement Intents
- Add movement intent labels in movement-rule data or equivalent registry:
  - `SHUBO_RECEIVE`: manual receipt/opening starter stock
  - `SHUBO_CREATE`: starter produced from a process step
  - `SHUBO_HARVEST`: starter/slurry harvested from fermentation
  - `SHUBO_TRANSFER`: starter moved or split between tanks/containers
  - `SHUBO_PITCH`: starter issued to a batch
  - `SHUBO_DISPOSE`: starter disposed
- Use existing `inv_doc_type` values. Do not add enum values for the first implementation:
  - `SHUBO_RECEIVE`: `adjustment`
  - `SHUBO_CREATE`: `production_receipt`
  - `SHUBO_HARVEST`: `production_receipt`
  - `SHUBO_TRANSFER`: `transfer`
  - `SHUBO_PITCH`: `production_issue`
  - `SHUBO_DISPOSE`: `waste`
- For new standalone starter RPCs, store the specific intent in `inv_movements.meta.movement_intent`.
- For movements created by existing generic batch-step RPCs, do not require those RPCs to change only to stamp `movement_intent`.
- The starter ledger read model must derive the display intent when `movement_intent` is absent:
  - `doc_type = production_issue`, `meta.source = batch_step_backflush`, and line material type `SHUBO` => `SHUBO_PITCH`
  - `doc_type = production_receipt`, `meta.source = batch_step_intermediate_receipt`, and line material type `SHUBO` => `SHUBO_CREATE` or `SHUBO_HARVEST` according to step/action metadata
  - `doc_type = waste` and line material type `SHUBO` => `SHUBO_DISPOSE`

### Lot Edges
- Starter creation:
  - `PRODUCE` edge to the new `SHUBO` lot.
- Starter transfer or split:
  - `MOVE` when only location changes and the lot identity remains appropriate.
  - `SPLIT` when one starter lot is divided into separate containers/lots.
- Starter pitch:
  - Prefer existing backflush consumption through `public.batch_step_complete_backflush_release`.
  - Backflush rows write canonical `inv_movement_lines.lot_id`; the ledger should read consumed lot identity from that column first.
  - For legacy rows created before canonical lot linkage, fall back to `inv_movement_lines.meta.lot_id`.
  - Adding `CONSUME` lot edges for backflush can be a hardening task, but it is not required for the first starter ledger.
- Starter disposal:
  - `CONSUME` or no new output lot; movement line should still deplete source lot and write `waste`.
- Starter harvest:
  - `PRODUCE` from the fermentation batch context to a new `SHUBO` or `SLURRY_YEAST` lot.

### Quantity Rules
- Canonical starter stock unit is L for current schema compatibility.
- Display and Excel output must always include `L`.
- When future storage supports mL, convert through integer mL at calculation/output boundaries according to `docs/domain/quantity-and-money.md`.
- Reject negative quantities.
- Reject issue/dispose quantities greater than current lot balance.
- Partial consumption is supported when the issued or disposed quantity is less than the current lot balance; the source lot remains active with the reduced balance, and the ledger derives the remaining balance from posted movement rows.
- Ledger `払出後在庫` is derived from posted movements, not manually trusted, except for seed verification.

## Process-Step Integration

### Recipe Step Editing
- `RecipeStepEditor` and recipe material action editing should allow material requirements where:
  - `material_type_code = SHUBO`
  - `material_role = shubo`
  - `uom_code = L`
- Supported material action types:
  - `consume`: pitch starter into a fermentation or propagation step.
  - `produce`: create or harvest starter output from a step.
  - `dispose`: dispose remaining starter as part of a step.
- Future material action types, not Phase 1:
  - `transfer`: move starter between containers/tanks as part of a step after generic partial move/split support exists.
- Step-level metadata should allow:
  - `shubo_generation_mode`: `manual`, `source_plus_one`, `same_as_source`
  - `shubo_output_intent`: `create` or `harvest` for `produce` actions whose material type is `SHUBO`
  - `source_lot_required`
  - `target_container_required`
  - `target_batch_required`
  - `operator_confirmation_required`
- The recipe step editor records the plan only. It must not post inventory.

### Batch Step Execution
- Actual inventory posting happens in `BatchStepExecution`.
- The first release should follow the existing authorization model of the reused batch-step RPCs.
- `public.batch_step_complete_backflush_release` and `public.batch_step_post_inventory_outputs` currently require tenant-admin authority; normal-operator promotion requires an explicit later release decision or a thin authorized wrapper that still delegates inventory posting to the existing function.
- For `consume` actions:
  - user selects a `SHUBO` lot
  - user enters actual L quantity
  - UI saves actual rows through existing `public.batch_step_save_material_actuals`
  - `public.batch_step_save_material_actuals` currently requires tenant-admin authority; normal-operator promotion requires an explicit later release decision or a thin authorized wrapper
  - completion calls existing `public.batch_step_complete_backflush_release`
  - posted movement keeps existing `doc_type = production_issue` and `meta.source = batch_step_backflush`
  - `public.shubo_ledger_get` displays that movement as `SHUBO_PITCH` when the consumed material type is `SHUBO`
- For `produce` actions:
  - user enters produced starter quantity, generation, target tank/container, and material
  - prefer calling existing `public.batch_step_post_inventory_outputs`
  - output row must use `output_type = intermediate`, a `SHUBO` material, positive `actual_qty`, L UOM, and `shubo_output_intent = create | harvest`
  - posted movement keeps existing `doc_type = production_receipt` and `meta.source = batch_step_intermediate_receipt`
  - `public.shubo_ledger_get` displays that movement as `SHUBO_CREATE` or `SHUBO_HARVEST` using `shubo_output_intent`
  - existing `public.batch_step_post_inventory_outputs` is idempotent per `batch_step_id`; all `SHUBO` output rows for that step must be finalized before the first post
  - if an already-posted step needs additional starter outputs or correction rows, use a future correction workflow or a thin `public.batch_step_post_shubo_outputs` wrapper
  - if generation, container, or `shubo_output_intent` metadata cannot be preserved through the existing output RPC, add a thin `public.batch_step_post_shubo_outputs` wrapper that calls `public.batch_step_post_inventory_outputs` and then enriches the returned `lot_ids`
- For `transfer` actions:
  - transfer is future-only and must not be exposed in Phase 1 batch execution
  - user selects source lot and target location/container
  - execution should call a generic partial move/split RPC or a thin starter wrapper around that generic capability
  - posted movement uses `SHUBO_TRANSFER`
- For `dispose` actions:
  - user selects source lot, quantity, and reason
  - execution calls the same disposal RPC as the standalone `酒母管理` page
  - posted movement uses `SHUBO_DISPOSE`
- Step-posted starter movements should include or allow the read model to resolve:
  - `batch_id`
  - `batch_step_id`
  - `batch_material_actual_id` or output row reference where available
  - derived or explicit starter intent
  - `shubo_output_intent` for starter output rows
  - operator user from movement `created_by`

## Shubo Inventory Page

### Route and Navigation
- Route: `/shuboInventory`.
- Menu group: `在庫管理`.
- Menu label: `酒母管理`.
- Initial release should follow the same feature-gating policy as other MES/inventory pages.

### Page Purpose
- Show active `SHUBO` stock and historical ledger rows.
- Add manual/opening starter stock.
- Dispose active starter stock.
- Export `酒母受払管理表` Excel.
- Let operators inspect how a starter lot was received, pitched, transferred, harvested, or disposed.

### Layout
- Use a dense operational layout, not a landing-page layout.
- Header actions:
  - `追加`
  - `廃棄`
  - `Excel出力`
  - `更新`
- Filters:
  - starter name
  - status
  - container/tank
  - generation
  - date range
  - batch code
- Main tabs:
  - `現在在庫`
  - `受払履歴`
  - `酒母別台帳`

### Current Stock Table
- One row per active lot or container-level stock item.
- Only positive-balance `SHUBO` lots appear in `現在在庫`.
- Zero-balance historical lots remain available from `受払履歴` and `酒母別台帳`.
- Load current stock directly from `public.inventory_lot_balance_search(jsonb)` with `material_type_root_code = 'SHUBO'`.
- Flatten starter-specific display fields such as generation, container, and quality status from `lot_meta` in the frontend or a thin read wrapper only if needed.
- Columns:
  - `酒母名`
  - `世代`
  - `在庫量`
  - `単位`
  - `保管先/容器`
  - `由来`
  - `作成日`
  - `最終移動日`
  - `状態`
  - actions
- Row actions:
  - `詳細`
  - `廃棄`
  - optional future `移動`

### Add Dialog
- Intended for:
  - seed corrections
  - opening balance
  - external/manual starter receipt
  - emergency manual adjustment
- Required fields:
  - `酒母名`
  - `年月日`
  - `世代`
  - `受入先/容器`
  - `受入量 (L)`
  - `理由`
- Optional fields:
  - `受入元`
  - `関連Batch`
  - `メモ`
- The dialog posts `SHUBO_RECEIVE`.
- Phase 1 should call `public.shubo_receive(p_doc jsonb)`, which validates `SHUBO` and L, then delegates stock creation to `public.raw_material_inventory_create(jsonb)`.
- Manual `追加` is tenant-admin-only in the first release because it creates stock outside process execution.
- The dialog should clearly distinguish manual receipt from process-step production.

### Dispose Dialog
- Required fields:
  - source lot
  - disposal date
  - quantity L
  - reason
- Optional fields:
  - note
  - quality status
- The dialog posts `SHUBO_DISPOSE`.
- Phase 1 should call `public.shubo_dispose(p_doc jsonb)`, which validates `SHUBO` and L, then delegates full or partial disposal to `public.raw_material_inventory_dispose(uuid, jsonb)`.
- If quantity equals remaining balance, mark lot as consumed/disposed.
- If quantity is partial, leave the lot active with reduced balance.

### Detail Dialog
- Show:
  - starter master data
  - lot metadata
  - current balance
  - source movement
  - downstream movements
  - related batches and steps
  - original seed row if seeded from the PDF

## APIs and RPCs

### Read APIs
- Use `public.inventory_lot_balance_search(p_filter jsonb default '{}'::jsonb)` directly for current stock in Phase 1:
  - call with `material_type_root_code = 'SHUBO'`
  - use default `include_zero = false` for current stock
  - use `include_zero = true` only for explicit historical/detail views
- Add `public.shubo_ledger_get(p_filter jsonb default '{}'::jsonb) returns jsonb`.
- Add `public.shubo_lot_detail_get(p_lot_id uuid) returns jsonb` only if the page needs more than generic balance and ledger rows can provide.
- Do not add `public.shubo_inventory_search` in Phase 1 unless a concrete UI/report gap remains after using `inventory_lot_balance_search`.
- Read functions should:
  - derive tenant server-side
  - filter to `SHUBO` material type
  - compute current stock from posted movement history through `inventory_lot_balance_search`, not from `inv_inventory` alone
  - resolve consumed lot identity from `inv_movement_lines.lot_id` or fallback `inv_movement_lines.meta.lot_id`
  - derive starter intents from existing generic batch-step movement metadata when `movement_intent` is absent
  - include enough display fields for the PDF-style ledger

### Write APIs
- Add `public.shubo_receive(p_doc jsonb) returns jsonb` as a thin wrapper over `public.raw_material_inventory_create(jsonb)`.
- Add `public.shubo_dispose(p_doc jsonb) returns jsonb` as a thin wrapper over `public.raw_material_inventory_dispose(uuid, jsonb)`.
- `public.shubo_receive(p_doc jsonb)` must enrich the delegated result before returning:
  - update `public.lot.meta` with `shubo_generation`, `source_kind`, `source_text`, source batch/equipment fields, `container_text`, `quality_status`, and seed/source-row fields when supplied
  - update `public.inv_movements.meta` with `movement_intent = SHUBO_RECEIVE`, `source = shubo_receive`, and report/audit source fields
  - update `public.inv_movement_lines.meta` with receipt ledger fields such as `ledger_receipt_source`, `ledger_receipt_generation`, `ledger_receipt_container`, and `ledger_note`
- `public.shubo_dispose(p_doc jsonb)` must enrich the delegated result before returning:
  - update `public.lot.meta.quality_status` to `disposed` only when the delegated disposal consumes the full remaining balance
  - update `public.inv_movements.meta` with `movement_intent = SHUBO_DISPOSE`, `source = shubo_dispose`, and report/audit source fields
  - update `public.inv_movement_lines.meta` with issue ledger fields such as `ledger_issue_destination`, `ledger_issue_batch_code`, `ledger_balance_after_l`, and `ledger_note`
- Do not add `public.shubo_transfer(p_doc jsonb)` in Phase 1 unless transfer/split is explicitly in scope.
- If transfer is required later, first decide whether to add a generic inventory partial move/split function that `酒母` can reuse.
- Prefer existing batch-step functions for process-step movements:
  - `public.batch_step_complete_backflush_release` for `SHUBO_PITCH`
  - `public.batch_step_post_inventory_outputs` for `SHUBO_CREATE` / `SHUBO_HARVEST`
- Add `public.batch_step_post_shubo_outputs(p_batch_step_id uuid, p_rows jsonb default '[]'::jsonb) returns jsonb` only as a thin wrapper when generation/container metadata must be enriched after `batch_step_post_inventory_outputs`.
- Add the thin wrapper or a correction workflow if a step can post additional `SHUBO` outputs after an existing `batch_step_intermediate_receipt` movement has already been posted.
- Do not create starter-specific replacements for existing batch-step posting functions unless existing functions cannot maintain stock integrity for starter rows.
- Keep tenant-admin authority for manual receive/dispose in the first release. Tenant-user operation can be promoted later after audit and rollback behavior are validated.

### RPC Validation
- New starter-specific write RPCs and thin wrappers must:
  - derive tenant server-side
  - validate material type is `SHUBO`
  - validate UOM is L
  - delegate lot locking, UOM consistency, negative-stock checks, movement insertion, and projection refresh to the reused generic inventory RPC when one is available
  - validate batch and step tenant ownership
  - validate movement timestamp is not before source lot creation
  - reuse existing idempotency behavior for step-posted actions where existing functions handle it
  - write or preserve enough metadata for report reconstruction
  - keep authorization behavior consistent with the reused stored function unless a later release explicitly changes it
- Existing generic batch-step RPCs do not need to be modified only to enforce `SHUBO`; recipe/action validation, UI filtering, and `shubo_ledger_get` material-type filtering provide the starter-specific layer for reused calls.

## Historical Seed

### Seed Strategy
- Do not parse the PDF at runtime.
- Create a reviewed SQL seed from a normalized intermediate file derived from the PDF.
- Recommended source artifacts:
  - `docs/data/shubo_ledger_seed.json`
  - `DB/dml/mes/shubo_ledger_seed_from_pdf.sql`
- The seed should be idempotent per tenant and source row key.
- Seed DML may insert movements directly for idempotency and bulk-load control, but it must write metadata compatible with `public.shubo_receive`, `public.shubo_dispose`, and `public.shubo_ledger_get`.
- Seeded receipt/disposal/issue rows must populate the same `lot.meta`, `inv_movements.meta`, and `inv_movement_lines.meta` fields that the thin wrappers use, so the Excel ledger can be generated from seeded and live rows with the same read model.
- Store source row identity:
  - `source_file = 酒母受払管理表.xlsx.pdf`
  - `source_page`
  - `source_row_no`
  - `source_starter_name`
  - `source_hash`

### Seed Normalization Rules
- Normalize starter names exactly enough for display but avoid duplicate materials:
  - preserve Japanese/Latin display name in `material_name`
  - store ASCII-safe `material_code`
  - store original name in `attrs.source_ledger_name`
- Normalize quantities to numeric L.
- Infer omitted years within each starter section from the previous full date.
- Convert tank/container text to:
  - `equipment_id` when matched to `mst_equipment`
  - otherwise preserve as `container_text`
- Convert batch codes to `batch_id` when matched to `mes_batches.batch_code`.
- Preserve unmatched source text in metadata.
- Create synthetic opening lots when the source row is a historical receipt and no prior source lot exists.
- For rows where a note says `残xxL廃棄`, create an explicit disposal movement for the residual quantity so computed balance reaches the ledger balance.

### Seed Output
- Material rows:
  - one per `酒母名`
- Lots:
  - one per receipt/container instance
- Movements:
  - receipts
  - pitch issues
  - disposals
- Optional edges:
  - `PRODUCE` for receipt/opening stock
  - `CONSUME` for issue/dispose
- Seed should not create production batches or equipment that do not already exist unless a later implementation spec explicitly approves fallback master rows.
- Seeded zero-balance lots must not appear in `現在在庫`; they must remain visible in historical ledger output.

## Excel Export

### Report Source
- The Excel report must be generated from rows returned by `public.shubo_ledger_get`, not independently reconstructed from client-only state.
- The inventory page may export the currently loaded and filtered `public.shubo_ledger_get` rows.
- It must preserve the source ledger fields:
  - show `酒母名`
  - show receipt and issue columns side by side
  - show running `払出後在庫`
  - include disposal notes

### Workbook Requirements
- Output file name:
  - `酒母受払管理表_YYYYMMDD.xlsx`
- Encoding rule:
  - when CSV-like text is produced for Excel, use `ms932`
  - for `.xlsx`, ensure all workbook text renders correctly in Japanese Excel
- Formatting:
  - table borders must be visible
  - header cells must have gray background
  - header font must be bold
  - always add lines to the table
  - quantities display with `L`
- Sheet strategy:
  - Phase 2 uses one sheet with `酒母名` as a column so filtered ledger rows can be exported directly.
  - A later hardening slice may add one section or one sheet per starter if strict PDF visual parity becomes required.
- Use JST business date rules for displayed dates.

## Security and Audit
- Read-only page actions require authenticated tenant user access and should follow release gating until production approval.
- Manual add, dispose, transfer, and seed-correction actions require tenant-admin authority in the first release.
- Process-step starter posting follows the authorization rules of the reused batch-step RPCs; currently that means tenant-admin until those flows are explicitly promoted.
- Write RPCs must not trust client-supplied tenant IDs.
- Manual add and dispose actions should write operation logs:
  - `shubo.receive`
  - `shubo.dispose`
  - `shubo.export_excel`
- Step-generated movements should include batch and step references for audit.
- Rollback or cancellation of a batch step must not silently leave posted starter inventory movements inconsistent. If rollback is unsupported in the first release, block cancellation with a clear error.

## UI Copy
- Japanese labels:
  - page title: `酒母管理`
  - current stock: `現在在庫`
  - ledger history: `受払履歴`
  - grouped ledger: `酒母別台帳`
  - add: `追加`
  - dispose: `廃棄`
  - export: `Excel出力`
- English labels:
  - page title: `Yeast Starter Management`
  - current stock: `Current Stock`
  - ledger history: `Ledger History`
  - grouped ledger: `Starter Ledger`

## Implementation Phases

### Phase 1: Data Foundation
- Add `SHUBO` material type seed.
- Extend yeast form allowed values.
- Add seed artifacts from the PDF.
- Use `public.inventory_lot_balance_search(jsonb)` for current stock.
- Add `public.shubo_ledger_get(jsonb)` as a domain read wrapper over `public.inventory_movement_ledger_get(jsonb)`.
- Add thin `public.shubo_receive(jsonb)` and `public.shubo_dispose(jsonb)` wrappers that delegate inventory posting to existing generic raw-material RPCs.
- Make `public.shubo_ledger_get(jsonb)` derive starter ledger rows from existing `batch_step_backflush` and `batch_step_intermediate_receipt` movements.
- Keep transfer/split out of Phase 1.

### Phase 2: Inventory Page
- Add route/menu under `在庫管理`.
- Implement current stock table from `public.inventory_lot_balance_search(jsonb)` filtered to `SHUBO`.
- Implement add and dispose dialogs.
- Implement ledger tab.
- Implement Excel export from loaded `public.shubo_ledger_get` rows.

### Phase 3: Process-Step Integration
- Allow `SHUBO` material requirements/actions in recipe step editing.
- Show starter actuals in batch step execution.
- Use existing backflush for starter consumption.
- Use existing output posting for starter creation/harvest.
- Add a thin output wrapper only if generation/container enrichment cannot be represented through existing output rows and lot metadata.
- Add validation and idempotency for step-posted movements.
- Keep transfer/split actions hidden or disabled until generic partial move/split support is implemented.

### Phase 4: Hardening
- Add generic partial move/split support if starter transfer or same-site container split becomes required.
- Add rollback/cancellation support for starter movements tied to batch steps.
- Add lot lineage view integration.
- Add quality status and optional quality checks.
- Promote route/action gates only after validation.

## Affected Files For Future Implementation
- `specs/shubo-management-grand-design.md`
- `specs/current-task.md`
- `DB/dml/mes/craft_beer_material_equipment_master_seed.sql`
- `DB/dml/mes/shubo_ledger_seed_from_pdf.sql`
- `docs/data/shubo_ledger_seed.json`
- `DB/function/*_public.shubo_ledger_get.sql`
- `DB/function/*_public.shubo_lot_detail_get.sql`
- `DB/function/*_public.shubo_receive.sql`
- `DB/function/*_public.shubo_dispose.sql`
- `DB/function/*_public.shubo_transfer.sql`
- `docs/db/function/public.shubo_ledger_get.md`
- `docs/db/function/public.shubo_receive.md`
- `docs/db/function/public.shubo_dispose.md`
- `docs/db/function/public.shubo_lot_detail_get.md`
- `beeradmin_tail/src/views/Pages/ShuboInventory.vue`
- `beeradmin_tail/src/router`
- `beeradmin_tail/src/navigation`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/views/Pages/RecipeStepEditor.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/lib/shuboLedgerExport.ts`

## Validation Plan
- Unit tests:
  - quantity normalization from seed data
  - ledger running balance calculation
  - dispose validation
  - receipt validation
  - Excel export workbook structure
- Database tests:
  - `SHUBO` material type resolves under `YEAST`
  - seeded rows are idempotent
  - current stock cannot go negative
  - zero-balance seeded lots are excluded from current stock and included in ledger history
  - `shubo_ledger_get` derives starter intents from existing generic batch-step movements
  - `shubo_ledger_get` derives `SHUBO_CREATE` vs `SHUBO_HARVEST` from `shubo_output_intent`
  - repeated `batch_step_post_inventory_outputs` calls for one step reuse the existing movement and do not create additional `SHUBO` lots unexpectedly
  - tenant isolation on read/write RPCs
  - tenant-admin-only write actions reject normal tenant users in the first release
  - step-posted idempotency prevents duplicate movements
- Frontend tests:
  - page filters
  - add dialog validation
  - dispose dialog validation
  - export action
  - process-step material requirement accepts `SHUBO`
- Manual checks:
  - compare generated `酒母受払管理表` against the source PDF for representative starters:
    - `White Labs WLP802`
    - `BRY-97`
    - `Nova Lager`
  - confirm Japanese Excel opens the workbook without repair warnings
  - confirm header cells are gray and bold with table lines
- Required checks for implementation tasks:
  - unit tests
  - lint
  - type-check

## Open Decisions
- Whether `SHUBO_HARVEST` output should create `SHUBO` directly or create `SLURRY_YEAST` first and require a later propagation step to become `SHUBO`.
- Whether tank/container text should be normalized into `mst_equipment` during seed or preserved as free text until master cleanup is complete.
- Whether containers should remain lot metadata or become inventory-counting sites/equipment-backed locations for same-site transfer visibility.
- Whether a generic inventory partial move/split RPC should be added before `public.shubo_transfer`.
- Whether Excel export should use one sheet per starter or one grouped sheet. The source PDF is one section per starter; either shape can preserve the same business meaning.
