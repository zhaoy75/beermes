# Transactional Workflows Hardening Spec

## Goal
- Make batch, lot, movement, inventory, and tax-report business mutations transactional.
- Replace browser-side multi-step mutation orchestration with backend RPC boundaries.
- Prevent direct app-role writes from bypassing transaction, lock, idempotency, audit, and tax-report stale/lock logic.
- Define staged handling for workflows with external side effects such as generated files and Supabase Storage uploads.

## Core Principle
- One business command must be one short backend transaction.
- The frontend may collect input, preview data, request confirmation, and render results.
- The frontend must not directly create or update authoritative business rows for batch/lot/movement/inventory/tax workflows.
- A browser workflow may span multiple user interactions, but each final command must commit or fail atomically at the backend boundary.

## Existing Good Transaction Boundaries
The following RPCs are broadly aligned with the target design because each business mutation runs inside one PostgreSQL function call:

- `public.product_move(p_doc jsonb)`
- `public.product_produce(p_doc jsonb)`
- `public.product_filling(p_doc jsonb)`
- `public.product_unpacking(p_doc jsonb)`
- `public.product_move_fast_post(p_docs jsonb)`
- `public.product_move_rollback(p_doc jsonb)`
- `public.product_filling_rollback(p_doc jsonb)`
- `public.product_produce_rollback(p_doc jsonb)`
- `public.batch_delete_rollback_execute(p_batch_id uuid, p_reason text, p_expected_plan_hash text)`
- `public.batch_step_complete_backflush(p_batch_step_id uuid, p_patch jsonb)`
- `public.tax_report_generate(p_doc jsonb)`
- `public.tax_report_set_status(p_tax_report_id uuid, p_status text, p_reason text)`
- `public.tax_report_void(p_tax_report_id uuid, p_reason text)`

These functions still need targeted hardening during implementation:

- add or verify idempotency uniqueness
- verify row locks are deterministic
- verify tax report stale/lock logic is always called before mutation
- verify audit behavior is correct for critical events
- verify normal clients cannot call internal helpers directly

## Current Degradation Points

### 1. Raw Material Receipts
Current source:

- `beeradmin_tail/src/views/Pages/RawMaterialReceipts.vue`

Observed behavior:

- Browser inserts or updates `inv_movements`.
- Browser deletes and reinserts `inv_movement_lines`.
- Browser updates or inserts `inv_inventory`.
- Browser finally updates movement status to `posted`.

Risk:

- Header can exist without lines.
- Lines can exist while inventory projection fails.
- Inventory can be incremented while status update fails.
- Tax stale/lock rules can be skipped.
- Concurrent posts can race and double-count inventory.

Required future boundary:

- `public.raw_material_receipt_save(p_doc jsonb) returns uuid`
- `public.raw_material_receipt_post(p_movement_id uuid, p_expected_version text default null) returns jsonb`
- `public.raw_material_receipt_delete(p_movement_id uuid) returns uuid`

The post RPC must validate lines, lock impacted lots/inventory rows, write or update movement state, update projection, and return final movement/projection summary in one transaction.

Raw-material receipt lot rule:

- A posted receipt must create or resolve one raw-material `lot` row per posted receipt line.
- The receipt input must either:
  - accept an explicit `lot_no` per line, or
  - generate a backend lot number per line using a deterministic tenant-scoped sequence/prefix rule.
- The movement line must store the canonical lot reference in `inv_movement_lines.lot_id` when the column is available.
- If older code paths still read line metadata, the RPC may also mirror the lot id into `inv_movement_lines.meta.lot_id`, but `lot_id` is the canonical reference.
- The RPC must update the created/resolved `lot.qty`, `lot.site_id`, `lot.uom_id`, and `inv_inventory` projection in the same transaction.
- The browser must not post material-only receipt lines that create inventory without lot linkage.

### 2. Raw Material Inventory Create/Edit/Move/Dispose
Current source:

- `beeradmin_tail/src/views/Pages/RawMaterialInventory.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventoryEdit.vue`

Observed behavior:

- Browser writes `lot`.
- Browser writes `entity_attr`.
- Browser writes `inv_movements` and `inv_movement_lines`.
- Browser updates `lot` again for edits/moves/dispose.
- Browser refreshes `inv_inventory` projection by recalculating from movement rows and directly writing projection rows.

Risk:

- Lot can be created without the audit movement.
- Lot quantity can change without a matching movement.
- Movement can be written without lot/projection update.
- Attribute changes can persist while movement changes fail.
- Inventory projection can drift.

Required future boundary:

- `public.raw_material_inventory_create(p_doc jsonb) returns jsonb`
- `public.raw_material_inventory_adjust(p_lot_id uuid, p_doc jsonb) returns jsonb`
- `public.raw_material_inventory_move(p_lot_id uuid, p_doc jsonb) returns jsonb`
- `public.raw_material_inventory_dispose(p_lot_id uuid, p_doc jsonb) returns jsonb`
- `public.inv_inventory_refresh_projection(p_lot_ids uuid[]) returns jsonb`

The create/adjust/move/dispose RPCs should call the projection refresh internally before returning.

Raw-material inventory lot rule:

- Raw-material inventory create/edit/move/dispose operates on `lot` as the authoritative stock identity.
- `inv_inventory` is only a projection of lot/site availability and must be rebuilt by backend code from authoritative movement/lot state.
- Direct quantity edits must post an adjustment movement and update the lot in the same transaction.
- Direct location moves must post a transfer movement and update lot site/projection in the same transaction.

### 3. Site Movement
Current source:

- `beeradmin_tail/src/views/Pages/SiteMovement.vue`

Observed behavior:

- Browser inserts or updates `inv_movements`.
- Browser deletes existing lines.
- Browser inserts replacement `inv_movement_lines`.
- Browser deletes movements directly.

Risk:

- Header/line split state.
- Tax report stale/lock bypass.
- Deleting movement headers bypasses rollback semantics and lot/inventory reversal.

Required future boundary:

- Replace direct table writes with `public.movement_save(...)` for non-lot-affecting draft/open edits only.
- Add `public.site_movement_post(p_doc jsonb) returns uuid` if site movement must alter stock/lot state.
- Add `public.movement_delete_open(p_movement_id uuid) returns uuid` for open non-posted rows only.
- Do not use direct delete for posted rows.

### 4. Batch Creation
Current source:

- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `DB/function/14_public.create_batch_from_recipe.sql`

Observed behavior:

- `create_batch_from_recipe` creates the batch, steps, material plans, and default attr-set assignments.
- Browser then updates `mes_batches`.
- Browser separately upserts `entity_attr_set`.
- Browser separately upserts `entity_attr`.

Risk:

- Batch can exist without label/end date/initial attributes.
- Attribute initialization can partially fail.
- Generated batch code can race because code generation happens in browser.

Required future boundary:

- Extend or replace with `public.batch_create_from_recipe_command(p_doc jsonb) returns uuid`.
- The RPC must create the batch, apply label/end/date fields, assign attr sets, save initial attr values, and write audit in one transaction.
- Batch code generation should move to the backend or be guarded by a unique constraint and retry loop.

### 5. Batch Save and Batch Attributes
Current source:

- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchPacking.vue`
- `DB/function/11_public.batch_save.sql`

Observed behavior:

- Browser calls `batch_save`.
- Browser separately deletes/upserts `entity_attr`.

Risk:

- Batch fields can update while tax-relevant attrs fail.
- Tax-relevant batch attrs such as category/ABV can drift from saved movement calculations.

Required future boundary:

- `public.batch_save_command(p_batch_id uuid, p_doc jsonb) returns uuid`
- The RPC must update `mes_batches` and entity attributes together.
- Tax-locked attrs must be validated server-side.

### 6. Actual Yield / Produce Correction
Current source:

- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchPacking.vue`

Observed behavior:

- Browser saves batch attributes.
- Browser finds old produce movements.
- Browser loops rollback RPC calls.
- Browser calls `product_produce`.
- Browser calls `batch_save`.

Risk:

- Old produce can be rolled back while new produce fails.
- New produce can post while batch actual yield update fails.
- Attribute save can persist while production movement fails.
- Multiple browser calls cannot be rolled back together.

Required future boundary:

- `public.batch_actual_yield_save(p_batch_id uuid, p_doc jsonb) returns jsonb`
- The RPC must:
  - lock the batch
  - validate status and attributes
  - find existing actual-yield produce movements
  - rollback nonmatching existing produce movements
  - create the new produce movement if needed
  - update batch actual-yield fields and attrs
  - write audit
  - return produce/rollback movement ids

### 7. Batch Packing Loss/Dispose
Current source:

- `beeradmin_tail/src/views/Pages/BatchPacking.vue`

Observed behavior:

- Filling, transfer, and ship use product RPCs.
- Some loss/dispose style movement rows still insert/update `inv_movements` and `inv_movement_lines` directly.

Risk:

- Movement header/lines can split.
- Lot and inventory balances are not guaranteed to match movement state.
- Tax stale/lock logic can be skipped.

Required future boundary:

- Route all packing stock-affecting saves through:
  - `public.product_filling(...)`
  - `public.product_move(...)`
  - `public.product_move_rollback(...)`
  - a new `public.batch_packing_loss_save(p_doc jsonb) returns uuid`
  - a new `public.batch_packing_event_delete(p_movement_id uuid, p_reason text) returns uuid`

### 8. Produced Beer Rollback Cascade / Bulk Reverse
Current source:

- `beeradmin_tail/src/views/Pages/ProducedBeer.vue`

Observed behavior:

- Browser resolves downstream movement graph.
- Browser loops `product_move_rollback` calls one by one.

Risk:

- Earlier rollback commits while a later rollback fails.
- Frontend dependency ordering can be stale by the time execution starts.
- Tax report lock/stale state can change between looped calls.

Required future boundary:

- `public.product_movement_rollback_cascade(p_doc jsonb) returns jsonb`
- `public.product_movement_bulk_rollback(p_doc jsonb) returns jsonb`

The backend must recompute dependency order inside the transaction, lock target movements/lots, block unsupported movement types, and rollback all or none.

### 9. Tax Report File Finalization
Current source:

- `beeradmin_tail/src/views/Pages/TaxReportEditor.vue`

Observed behavior:

- Browser calls `tax_report_generate`.
- Browser builds XML/XLSX files.
- Browser uploads files to Supabase Storage.
- Browser calls `tax_report_generate` again with file metadata.
- Browser calls `tax_report_set_status`.

Risk:

- Database transaction cannot roll back Storage uploads.
- Report metadata can reference files after partial cleanup failure.
- Report can be submitted after stale or mismatched file metadata if not revalidated.

Required future boundary:

- Keep file generation/upload outside the database transaction.
- Add staged DB states or metadata checks:
  - `draft`
  - `file_pending` or equivalent metadata flag
  - `submitted`
- Add `public.tax_report_finalize_files(p_tax_report_id uuid, p_doc jsonb) returns uuid`.
- `tax_report_finalize_files` must lock the report, validate status, validate expected file list/hash metadata, save file metadata, and optionally submit in the same transaction.
- If upload fails, the report remains draft/file-pending and can be retried.

## Permission and RLS Scope

Transactional behavior cannot be guaranteed while normal app roles can directly mutate core tables.

Permission lockdown must be paired with an explicit approved-RPC execution model. Most existing business RPCs are `security invoker`; if app-role table write grants are removed before those RPCs are converted, the RPCs will fail at runtime.

Approved mutation RPC rule:

- Approved business mutation RPCs that write locked-down tables must use `security definer`.
- Approved RPCs must be owned by a trusted database owner role, not by `anon` or `authenticated`.
- Approved RPCs must set a fixed `search_path`, for example `set search_path = public, mes, audit_internal, pg_temp`, with only the schemas required by the function.
- Approved RPCs must call `_assert_tenant()` or `_assert_tenant_admin()` at the top and must apply tenant predicates to every tenant-scoped read/write.
- Approved RPCs must not trust tenant ids supplied by the browser except where explicitly validated against the current tenant.
- Internal helper functions must remain non-executable by `anon` and `authenticated` unless they are intentionally part of the frontend API.
- Permission lockdown must be phased so each table write grant is removed only after all UI mutations for that table have an approved RPC path.

Future implementation must review and tighten these tables:

- `public.inv_movements`
- `public.inv_movement_lines`
- `public.inv_inventory`
- `public.lot`
- `public.lot_edge`
- `public.tax_reports`
- `public.tax_report_movement_refs`
- `public.tax_batch_corrections`
- `public.mes_batches`
- `public.mes_batch_steps` or `mes.batch_step`, depending active schema use
- `public.entity_attr`
- `public.entity_attr_set`

Target model:

- App roles may `select` where the UI needs read access.
- App roles may not directly `insert`, `update`, or `delete` authoritative transactional tables.
- Approved business RPCs perform mutations.
- Internal helpers are not executable by `anon` or `authenticated`.
- Service role retains administrative access.

Exception:

- Low-risk master CRUD may remain direct table CRUD if it does not affect batch/lot/movement/tax state. This spec does not cover broad master-data redesign.

## Data Model Changes To Consider

### Inventory Projection Key
Use one canonical projection row per tenant, lot, and site:

```sql
unique (tenant_id, lot_id, site_id)
```

`uom_id` remains an attribute of the projection row and must match the lot's canonical UOM for that site projection. Multiple UOM rows for the same lot/site are out of scope for this hardening pass because they make projection upsert and concurrency behavior ambiguous.

### Movement Idempotency
Add a generated column or expression unique index for active idempotency keys:

```sql
create unique index ... on public.inv_movements
  (tenant_id, (meta ->> 'idempotency_key'))
where meta ? 'idempotency_key';
```

The implementation must decide whether voided/reversed movements keep the same uniqueness window or whether only non-void rows are protected.

### Optimistic Versioning
Add or formalize version columns where users edit long-lived drafts:

- `inv_movements.updated_at`
- `mes_batches.updated_at`
- `tax_reports.updated_at`

RPCs that save user edits should accept expected version when stale overwrite risk matters.

### Projection Rebuild
Add a backend projection refresh helper for raw-material inventory. It must compute from authoritative movement/lot state and update `inv_inventory` inside the same transaction that changes the source state.

## Locking and Concurrency Rules

- Lock lots in deterministic ID order using `public._lock_lots(...)` or equivalent.
- Lock movement headers with `for update` before changing posted/void status.
- Lock tax reports with `for update` before generating, finalizing, submitting, approving, or voiding.
- Lock batches with `for update` before changing status, actual yield, archive/cancel state, or tax-relevant attributes.
- Avoid holding transactions open while:
  - waiting for user confirmation
  - generating files in the browser
  - uploading files
  - running long report previews
- Prefer short transactions that validate all preconditions again after acquiring locks.

## Tax Report Integrity Rules

- Any mutation to a movement referenced by a submitted or approved report must be blocked unless it is a controlled rollback/correction path.
- Any mutation to a movement referenced by a draft report must mark that draft stale in the same transaction.
- Direct `movement_save(status='void')` must not be used to reverse posted movement effects.
- Rollback RPCs must call `tax_report_mark_stale_for_movement(target_movement_id, true)` before mutation.
- Transactional wrappers that call rollback RPCs must not skip those checks.

## Audit Rules

- Critical business event audit should be written in the same transaction as the business mutation where compliance requires it.
- Best-effort audit is acceptable only for non-critical telemetry.
- If audit is legal proof for a workflow, audit failure must fail the command or produce a clearly flagged durable failure state.

## Implementation Phases

### Phase 1: Raw Material Transaction Boundary
- Add raw-material receipt save/post/delete RPCs.
- Add raw-material inventory create/adjust/move/dispose RPCs.
- Add projection refresh helper.
- Update raw-material UI pages to call RPCs.
- Remove raw-material UI direct writes to:
  - `inv_movements`
  - `inv_movement_lines`
  - `inv_inventory`
  - `lot`
  - raw-material `entity_attr` rows tied to lot create/edit commands
- Remove direct app-role writes to `inv_inventory` after the replacement RPCs are deployed.
- Add the `inv_inventory` unique key on `(tenant_id, lot_id, site_id)`.
- Add tests for partial-failure rollback and concurrent stock consumption.

### Phase 2: Core Table Permission Lockdown
- Replace core transactional table `for all` app-role access with read-only app-role policies where feasible.
- Grant mutation only through approved RPCs.
- Revoke execute from internal helpers.
- Verify every UI mutation path still works through RPCs.

### Phase 3: Batch Creation, Save, and Actual Yield
- Add `batch_create_from_recipe_command`.
- Add `batch_save_command`.
- Add `batch_actual_yield_save`.
- Move batch attrs into backend commands.
- Add tests for failure between attr save, produce rollback, produce create, and batch update.

### Phase 4: Packing and Movement Rollback Orchestration
- Add packing loss/dispose RPCs.
- Add backend delete/rollback command for packing events.
- Add produced-beer cascade/bulk rollback RPC.
- Remove frontend rollback loops for rollback execution.
- Keep frontend graph previews as advisory only.

### Phase 5: Tax Report File Finalization
- Add staged file finalization RPC.
- Define expected file metadata/hash fields.
- Ensure final status changes validate current report freshness and file metadata.
- Add retry behavior for failed uploads.

### Phase 6: Backfill, Reconciliation, and Monitoring
- Add reconciliation query/report for:
  - lot qty vs movement-derived qty
  - `inv_inventory` projection vs movement/lot source of truth
  - tax report refs vs movement status
- Add repair/backfill scripts only after reconciliation output is reviewed.

## Validation Plan

### Static Review
- Search frontend source for direct mutations to:
  - `mes_batches`
  - active batch step table(s), including `public.mes_batch_steps` or `mes.batch_step`
  - `entity_attr`
  - `entity_attr_set`
  - `inv_movements`
  - `inv_movement_lines`
  - `inv_inventory`
  - `lot`
  - `lot_edge`
  - `tax_reports`
  - `tax_report_movement_refs`
  - `tax_batch_corrections`
  - batch attrs tied to tax/category/ABV
- Fail implementation review if direct writes remain outside approved exceptions.

### SQL Tests
- For each new RPC:
  - valid command commits expected rows
  - injected mid-command failure leaves no partial rows
  - duplicate idempotency key returns or blocks correctly
  - concurrent stock use cannot make lot or inventory negative
  - submitted/approved tax report refs block normal mutation
  - draft tax report refs become stale in the same transaction

### Frontend Tests
- Verify UI calls only one mutation RPC per final command.
- Verify retry after network timeout does not duplicate movement rows.
- Verify stale overwrite/version conflict messages.

### Reconciliation Tests
- Compare movement-derived lot/site balances to `lot` and `inv_inventory`.
- Verify rollback returns balances to expected state.
- Verify tax report references match saved report snapshots.

## Open Questions

- Should raw-material lots use the same `product_move` model with material lots, or dedicated raw-material RPCs with shared helper logic?
- Which audit events must fail closed if audit write fails?
- Should tax report file finalization use a new status value such as `file_pending`, or only metadata flags on `draft`?
- Should direct writes to `tax_batch_corrections` be fully revoked from app roles immediately, or after all correction UI paths are verified through RPCs?

## Non-Goals

- Do not make long-running UI sessions database transactions.
- Do not attempt to roll back Supabase Storage uploads with PostgreSQL transaction semantics.
- Do not redesign all master-data CRUD.
- Do not change official tax calculation rules in this transactional pass except where required to preserve source-reference integrity.
- Do not backfill production data until reconciliation reports identify concrete drift.
