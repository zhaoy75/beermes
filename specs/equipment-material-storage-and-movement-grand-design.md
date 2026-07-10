# Equipment Material Storage And Movement Grand Design

## 1. Purpose

Define a production-safe design for these workflows:

- Store process-step intermediate outputs in tanks or other equipment.
- Split material currently stored in equipment across downstream process steps.
- Reserve equipment material for another batch without changing the producing lot identity.
- Transfer material between equipment.
- Move material from equipment to site stock, an external destination, or disposal through the correct inventory command.
- Show every material and lot currently stored in equipment.
- Show dedicated equipment-material movement history and movement-entry workflows.

The design must remain clean without replacing the existing inventory ledger. The recommended first implementation adds one table and no columns to existing inventory, movement, lot, or MES execution tables.

## 2. Relationship To Existing Designs

This document extends these existing contracts:

- `specs/process-step-material-inventory-grand-design.md`
  - equipment is already a real inventory balance dimension
  - step inputs already support `source_equipment_id`
  - intermediate outputs already support `dest_equipment_id`
- `specs/mes-execution-inventory-grand-design.md`
  - inventory is movement-led
  - UI code must not write inventory tables directly
  - new behavior should use additive gated RPCs
- `docs/UI/batch_step_execution.md`
  - process-step actual inputs and intermediate output posting remain on `工程実行`
- `docs/domain/quantity-and-money.md`
  - volume calculation and display must use the durable mL/L rules
- `docs/domain/date-and-time.md`
  - movement timestamps and date filters must use JST rules

If this document conflicts with older equipment-allocation suggestions, this document owns the balanced one-table design for equipment material storage and movement.

Allocation safety is an explicit exception to older guidance that existing inventory-consuming function behavior should remain untouched. Signatures should remain compatible, but any callable function that can decrease equipment stock must be made allocation-aware or made inaccessible to application roles in favor of a guarded wrapper.

### 2.1 Protected Current Production `移入出登録` Surface

The existing produced-beer `移入出登録` workflow is not an equipment-material workflow. It is a protected site-level product-movement surface consisting of:

- `/producedBeer`, `/producedBeerMovement`, and `/producedBeerMovementFast`
- `ProducedBeer.vue`, `ProducedBeerMovementEdit.vue`, and `ProductMoveFast.vue`
- `public.product_move(jsonb)`, `public.product_move_fast_post(jsonb)`, and `public.product_move_rollback(jsonb)`
- the existing beer movement rule, tax-decision, destination-lot, genealogy, idempotency, fast-post atomicity, and rollback contracts

The first equipment-material implementation must preserve the current routes, labels, payloads, return values, function signatures, grants, movement intents, tax outcomes, lot behavior, and rollback behavior.

The compatibility boundary is the inventory position dimension:

- current `移入出登録` owns only site-level inventory rows where `inv_inventory.equipment_id is null`
- its movement lines continue to have `src_equipment_id is null` and `dst_equipment_id is null`
- equipment-material pages and RPCs own positions where equipment is present
- positive equipment-held rows must not appear as selectable stock in either existing `移入出登録` entry page
- movements containing a source or destination equipment ID must not appear in the existing `移入出登録` history, export, row reversal, or bulk reversal candidates
- `product_move`, fast post, and rollback must not select, decrement, restore, or merge an equipment-held projection row

Current UI and RPC queries do not consistently state this boundary. Before any equipment-material write feature is enabled, add only the required `equipment_id is null` predicates to their source/destination inventory reads and mutations. Version changed stored functions, but do not otherwise redesign them. Existing production site-level rows already satisfy this predicate, so this isolation requires no data migration and must be behaviorally neutral for current data.

Do not route equipment moveout directly through `product_move` in the first implementation. When equipment-held produced beer must enter the current `移入出登録` workflow, first post an explicit equipment-to-site-stock transfer through the equipment command, then let `product_move` consume only that site-level balance. Do not make those two posts one implicit chained operation in v1. Any future direct integration requires a separate reviewed adapter contract and full product/tax regression evidence.

V1 physical transfers are same-site only. A cross-site partial transfer cannot preserve one lot cleanly while `public.lot.site_id` remains single-valued, so cross-site movement requires a later child-lot split design and is not part of this implementation.

## 3. Current System Fit

The current database already provides the physical inventory foundation:

- `public.inv_movements`
  - immutable movement header
  - status, movement timestamp, source site, destination site, reason, and metadata
- `public.inv_movement_lines`
  - material, lot, quantity, UOM, batch context
  - `src_equipment_id` and `dst_equipment_id`
- `public.inv_inventory`
  - projection by tenant, lot, site, equipment, and UOM
  - not the authoritative ledger
- `public.lot`
  - durable material lot identity and producing batch
- `public.lot_edge`
  - genealogy through `PRODUCE`, `MOVE`, `CONSUME`, `SPLIT`, and `MERGE`; blend behavior uses explicit merge semantics
- `public.mst_equipment`
  - equipment identity, site, lifecycle status, and active flag
- `public.mst_equipment_tank`
  - tank capacity, maximum working volume, volume UOM, and calibration data
- `mes.batch_material_plan`
  - planned process-step material requirement
- `mes.batch_material_actual`
  - actual process-step consumption and source-equipment snapshot context
- `mes.batch_equipment_assignment` and `mes.equipment_reservation`
  - operational equipment assignment and time reservation

Existing APIs already cover important parts of the target behavior:

- `public.inventory_lot_balance_search(jsonb)`
  - equipment-filtered lot balances
- `public.inventory_movement_ledger_get(jsonb)`
  - movement ledger with source and destination equipment
- `public.batch_step_save_material_actuals(uuid, jsonb)`
  - actual input rows with source equipment
- `public.batch_step_complete_backflush(uuid, jsonb)`
  - inventory issue from site or equipment stock
- `public.batch_step_post_inventory_outputs(uuid, jsonb)`
  - intermediate lot receipt into site or equipment stock
- `public.raw_material_inventory_move(uuid, jsonb)`
  - existing lot movement behavior, currently centered on generic inventory workflows

The missing domain object is not physical tank stock. The missing object is a durable planned claim against equipment stock.

## 4. Goals

- Preserve one physical inventory ledger.
- Preserve lot-level traceability during partial allocation and transfer.
- Prevent over-allocation and negative inventory under concurrent requests.
- Keep producing-batch identity on the original lot.
- Represent a receiving batch and process step without modifying existing movement columns.
- Keep existing site-level inventory behavior compatible when `equipment_id` is null.
- Provide operator-focused pages for equipment balances and equipment movements.
- Make every posting idempotent, reversible, tenant-safe, and auditable.
- Roll out behind development and permission gates without changing current production routes.
- Keep current production `移入出登録` behavior unchanged and prevent it from seeing or mutating equipment-held positions.

### Requirement Coverage

| User requirement | Design response |
|---|---|
| Process-step output is stored in a tank | Equipment-required output policy, destination capacity/content validation, existing posted output receipt |
| Tank material is split to next steps | Multiple allocations against one lot/equipment position plus multiple actual rows |
| Tank material moves to another batch | Typed cross-batch allocation; physical transfer only when location changes |
| Tank material moves out | Approved moveout routing with preview, permission, and reversal rules |
| Certain movements have a dedicated page | Equipment Material Movements history/register page |
| Users can inspect all equipment contents | Equipment Material Inventory lot-level page and equipment detail drawer |
| Database changes remain low risk | One additive allocation table, no existing table columns in first version |

## 5. Non-Goals

- Do not create another inventory balance table.
- Do not replace `inv_movements` or `inv_movement_lines`.
- Do not write directly to `inv_inventory` from the browser.
- Do not update or delete posted movements as a correction mechanism.
- Do not change `lot.batch_id` when material is reserved for or consumed by another batch.
- Do not create a new lot for an ordinary tank-to-tank transfer.
- Do not combine different lots implicitly.
- Do not make blending a side effect of transfer.
- Do not bypass product, tax, disposal, or chronology rules through a generic moveout command.
- Do not add columns to existing tables in the recommended first implementation.
- Do not reuse or replace current `移入出登録` pages or `product_move` RPCs for tank transfer, allocation, or equipment moveout in v1.
- Do not change the beer movement rule, tax decision behavior, product lot-split/reuse behavior, or product rollback semantics as part of this feature.
- Do not add generated summary tables before read-model performance evidence requires them.

## 6. Core Architecture Decision

Use four separate ownership layers:

| Layer | Owner | Meaning |
|---|---|---|
| Physical movement | `inv_movements`, `inv_movement_lines` | What physically entered or left a site/equipment location |
| Current physical position | movement-derived read model and `inv_inventory` projection | Current lot quantity at site/equipment/UOM |
| Material identity | `lot`, `lot_edge` | Where material came from and whether identity changed |
| Planned claim | new `mes.equipment_material_allocation` | Which future batch/step/moveout may use part of a current position |

Core rules:

- A physical movement changes on-hand quantity.
- An allocation does not change on-hand quantity.
- An allocation reduces available quantity.
- A posted issue linked to an allocation reduces on-hand and the allocation's remaining quantity.
- Available quantity is never stored as a separate authoritative value.

```mermaid
flowchart LR
  StepOutput[Process-step output] --> Receipt[Posted production receipt]
  Receipt --> Ledger[Inventory movement ledger]
  Receipt --> Lot[Lot and genealogy]
  Ledger --> Position[Equipment lot position]
  Position --> Allocation[Equipment material allocation]
  Allocation --> Target[Target batch / step / moveout]
  Target --> Issue[Posted issue or approved moveout]
  Issue --> Ledger
  Issue --> Actual[Batch material actual]
```

The movement ledger owns physical quantity. The allocation table owns only the planned claim between a current position and a future target.

## 7. Quantity Model

For one inventory position identified by:

```text
tenant_id + lot_id + site_id + equipment_id + uom_id
```

calculate:

```text
on_hand_qty = sum(posted movement deltas)

consumed_qty(allocation) =
  net sum of posted movement-line quantity linked to allocation_id,
  using allocation_effect = consume or reverse_consume

remaining_allocated_qty(allocation) =
  max(allocated_qty - consumed_qty, 0)

reserved_qty =
  sum(remaining_allocated_qty for effective active allocations)

available_qty =
  on_hand_qty - reserved_qty

available_for_new_request =
  max(available_qty, 0)

availability_deficit =
  max(-available_qty, 0)
```

An allocation is effective when:

- `status = 'active'`
- `expires_at is null or expires_at > now()`

Do not subtract the original full allocation after partial consumption. On-hand quantity has already decreased, so only the remaining allocation is reserved.

Do not clamp the authoritative `available_qty`. A negative value is an allocation/inventory integrity violation that must be returned and alerted. Only `available_for_new_request` is clamped for input controls.

### UOM Rule

- Store allocation quantity in the exact UOM of the source inventory position.
- Convert a user-entered compatible UOM before acquiring the allocation lock and before inserting the row.
- Do not sum allocation quantities across incompatible UOM dimensions.
- For volume capacity calculations, convert through integer mL at calculation boundaries and display aggregate values in L.
- Persist the resolved source `uom_id` as the allocation UOM.

## 8. Recommended New Table

### 8.1 Table Name

```text
mes.equipment_material_allocation
```

The table belongs in `mes` because it represents production planning/execution intent, not a posted physical inventory transaction.

### 8.2 Proposed Definition

```sql
create table mes.equipment_material_allocation (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),

  allocation_code text not null,
  request_key text not null,
  allocation_kind text not null,

  source_lot_id uuid not null references public.lot(id) on delete restrict,
  source_site_id uuid not null references public.mst_sites(id) on delete restrict,
  source_equipment_id uuid not null references public.mst_equipment(id) on delete restrict,
  uom_id uuid not null references public.mst_uom(id) on delete restrict,
  allocated_qty numeric not null,

  target_batch_id uuid null references public.mes_batches(id) on delete restrict,
  target_batch_step_id uuid null references mes.batch_step(id) on delete restrict,
  target_material_plan_id uuid null references mes.batch_material_plan(id) on delete restrict,

  status text not null default 'active',
  expires_at timestamptz null,
  fulfilled_at timestamptz null,
  released_at timestamptz null,
  cancelled_at timestamptz null,

  notes text null,
  meta jsonb not null default '{}'::jsonb,

  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,

  constraint equipment_material_allocation_code_uq
    unique (tenant_id, allocation_code),
  constraint equipment_material_allocation_request_uq
    unique (tenant_id, request_key),
  constraint equipment_material_allocation_qty_ck
    check (allocated_qty > 0),
  constraint equipment_material_allocation_kind_ck
    check (allocation_kind in ('next_step', 'cross_batch', 'moveout')),
  constraint equipment_material_allocation_status_ck
    check (status in ('active', 'fulfilled', 'released', 'cancelled', 'expired')),
  constraint equipment_material_allocation_meta_ck
    check (jsonb_typeof(meta) = 'object'),
  constraint equipment_material_allocation_target_step_ck
    check (target_batch_step_id is null or target_batch_id is not null),
  constraint equipment_material_allocation_target_plan_ck
    check (target_material_plan_id is null or target_batch_step_id is not null),
  constraint equipment_material_allocation_kind_target_ck
    check (
      (allocation_kind = 'next_step'
        and target_batch_id is not null
        and target_batch_step_id is not null)
      or (allocation_kind = 'cross_batch'
        and target_batch_id is not null)
      or (allocation_kind = 'moveout'
        and target_batch_id is null
        and target_batch_step_id is null
        and target_material_plan_id is null)
    ),
  constraint equipment_material_allocation_lifecycle_ck
    check (
      (status = 'active'
        and fulfilled_at is null
        and released_at is null
        and cancelled_at is null)
      or (status = 'fulfilled'
        and fulfilled_at is not null
        and released_at is null
        and cancelled_at is null)
      or (status = 'released'
        and fulfilled_at is null
        and released_at is not null
        and cancelled_at is null)
      or (status = 'cancelled'
        and fulfilled_at is null
        and released_at is null
        and cancelled_at is not null)
      or (status = 'expired'
        and expires_at is not null
        and fulfilled_at is null
        and released_at is null
        and cancelled_at is null)
    )
);
```

### 8.3 Column Semantics

- `allocation_code`
  - human-readable stable code generated server-side
  - example: `EMA-20260710-000123`
- `request_key`
  - caller-provided or server-derived idempotency key
  - repeating the same request returns the existing result
- `allocation_kind`
  - `next_step`: same or another batch step will consume the material
  - `cross_batch`: another batch owns the planned claim
  - `moveout`: quantity is reserved for a later moveout operation
- `source_*`
  - immutable position snapshot for the allocation
  - an allocation does not follow stock automatically when stock moves
- `target_*`
  - typed target references where the target is known
  - target batch step and material plan remain optional for batch-level allocation
- `allocated_qty`
  - original reserved quantity
  - do not decrement this value after consumption
- lifecycle timestamps
  - record terminal transition time
  - do not reuse one timestamp for multiple meanings
- `meta`
  - labels and forward-compatible context only
  - must not replace required typed IDs or quantity columns

### 8.4 Indexes

```sql
create index equipment_material_allocation_source_active_idx
  on mes.equipment_material_allocation (
    tenant_id,
    source_lot_id,
    source_site_id,
    source_equipment_id,
    uom_id
  )
  where status = 'active';

create index equipment_material_allocation_target_active_idx
  on mes.equipment_material_allocation (
    tenant_id,
    target_batch_id,
    target_batch_step_id,
    target_material_plan_id
  )
  where status = 'active';

create index equipment_material_allocation_expiry_idx
  on mes.equipment_material_allocation (tenant_id, expires_at)
  where status = 'active' and expires_at is not null;

create index equipment_material_allocation_status_created_idx
  on mes.equipment_material_allocation (tenant_id, status, created_at desc);
```

### 8.5 Tenant And Relationship Validation

A trigger and every write RPC must verify:

- source lot belongs to tenant
- source site belongs to tenant
- source equipment belongs to tenant and source site
- source equipment is active and not retired
- source inventory contains the lot at the specified equipment/UOM
- target batch belongs to tenant
- target step belongs to target batch
- target material plan belongs to target step and batch
- allocation UOM matches the source position UOM
- `cross_batch` target batch differs from the producing batch on the source lot

The trigger is defense in depth. The transactional RPC remains responsible for authorization, locking, balance calculation, and business errors.

### 8.6 RLS And Grants

- Enable and force RLS.
- Authenticated tenant users may read rows belonging to the selected tenant when the feature permission allows it.
- Revoke direct insert, update, and delete from `authenticated` and `anon`.
- Write only through security-definer RPCs.
- Do not hard-delete allocation history.

## 9. Allocation Lifecycle

Allowed transitions:

```text
active -> fulfilled
active -> released
active -> cancelled
active -> expired
```

Terminal states must not return to `active`.

Definitions:

- `fulfilled`
  - posted linked consumption is greater than or equal to allocated quantity
- `released`
  - operator intentionally returned the unused claim to available stock
- `cancelled`
  - allocation was invalidated before use, with a required reason
- `expired`
  - expiration passed and the allocation was closed by maintenance or an on-demand cleanup path

Partial consumption keeps status `active` and exposes derived consumed and remaining quantities.

Allocation quantity corrections should release/cancel the old allocation and create a replacement. Do not silently rewrite allocation history after downstream use.

## 10. Versioned Movement Metadata

No existing movement columns are added in the first implementation. New commands must write one stable metadata contract.

### 10.1 Movement Header Metadata

Store in `inv_movements.meta`:

```json
{
  "schema_code": "equipment_material_movement_v1",
  "intent": "tank_transfer",
  "request_key": "client-or-server-idempotency-key",
  "source": "equipment_material_transfer_post",
  "allocation_ids": ["allocation-uuid"],
  "source_context": {
    "batch_id": "producing-or-issuing-batch-uuid",
    "batch_step_id": "issuing-step-uuid"
  },
  "target_context": {
    "batch_id": "receiving-batch-uuid",
    "batch_step_id": "receiving-step-uuid"
  }
}
```

### 10.2 Movement Line Metadata

Store in `inv_movement_lines.meta`:

```json
{
  "schema_code": "equipment_material_movement_line_v1",
  "allocation_id": "allocation-uuid",
  "source_batch_id": "uuid",
  "source_batch_step_id": "uuid",
  "target_batch_id": "uuid",
  "target_batch_step_id": "uuid",
  "allocation_effect": "consume",
  "reversal_of_movement_line_id": null
}
```

### 10.3 Material Actual Snapshot

When a process step consumes an allocation, persist in `mes.batch_material_actual.snapshot_json`:

```json
{
  "allocation_id": "allocation-uuid",
  "source_site_id": "uuid",
  "source_equipment_id": "uuid",
  "source_lot_id": "uuid"
}
```

### 10.4 Metadata Rules

- Metadata schema codes are mandatory for new equipment-material commands.
- RPCs validate metadata values and derive tenant/batch ownership server-side.
- Clients do not submit trusted tenant IDs or authoritative labels.
- Existing historical movements without these keys remain valid and readable.
- JSON IDs are not treated as FK enforcement. Write RPCs must validate them before posting.
- Read RPCs centralize JSON extraction so Vue pages do not duplicate metadata parsing.
- `allocation_effect` is `consume`, `reverse_consume`, or `none`; it makes partial-consumption and reversal totals deterministic while movement-line `qty` remains positive.

### 10.5 Posting Idempotency

- Every movement-writing equipment command requires a caller-generated `request_key`.
- The command stores a normalized request payload hash in header metadata.
- The server derives a deterministic tenant-unique `doc_no` from command type and request key so the existing `(tenant_id, doc_no)` unique constraint serializes concurrent retries.
- Reusing a request key with the same normalized payload returns the existing posted result.
- Reusing a request key with a different normalized payload is rejected as an idempotency conflict.
- Transfer reversal uses its own request key and payload hash and cannot reverse one target movement more than once.

## 11. Movement Intent Contract

Initial intents:

| Intent | Physical effect | Existing `doc_type` direction | Lot behavior |
|---|---|---|---|
| `tank_transfer` | equipment -> equipment | `transfer` | preserve lot |
| `step_issue` | equipment/site -> process step | `production_issue` | consume existing lot |
| `batch_transfer` | optional equipment transfer plus receiving-batch context | `transfer` when physical location changes | preserve lot |
| `move_to_site_stock` | equipment -> same/other site with no destination equipment | `transfer` | preserve lot |
| `moveout` | leave equipment inventory through approved domain route | depends on destination/rules | preserve or consume per route |
| `waste` | equipment -> disposal | `waste` | consume lot quantity |
| `blend` | multiple source lots -> new output lot | dedicated future command | create new lot and genealogy |
| `reversal` | compensating opposite movement | command-specific | preserve trace to original |

`blend` is reserved but not part of the first transfer implementation. Different lots must not be merged by a normal tank transfer.

External `moveout` must route through the applicable product/raw-material/tax command. A generic equipment transfer RPC may not create a sale, taxable removal, or disposal side effect by itself.

## 12. Tank Content Policy

Recommended default for `equipment_kind = 'tank'`:

```text
single active lot per tank
```

Compatible receipt into an occupied tank is allowed only when:

- destination contains the same `lot_id`
- material and UOM match
- projected working volume remains within limit

Different lots require an explicit blend/merge workflow that creates a new lot and `lot_edge` genealogy. Do not infer blending from a shared destination tank.

If a tenant later needs another policy, use a validated field in existing `mst_equipment_tank.tank_attr_doc`, for example:

```json
{
  "inventory_policy": "single_lot"
}
```

Potential future values are `same_material_multi_lot` and `multi_material`, but they must not be enabled before blend and trace behavior is designed.

## 13. Capacity And Equipment Availability

For destination tank validation:

1. Confirm active tenant equipment and owning site.
2. Confirm equipment status permits storage.
3. Load `mst_equipment_tank` capacity and maximum working volume.
4. Resolve current positive tank contents from posted movement balances.
5. Convert compatible volume quantities through canonical mL.
6. Calculate projected total volume.
7. Reject projected volume above `max_work_volume` when present, otherwise above `capacity_volume`.
8. Check equipment reservations and assignments for conflicting exclusive use.
9. Check tank content policy.

Capacity display:

- unit/package volume: mL where applicable
- tank aggregate volume: L
- always include UOM
- never compare unrelated UOM dimensions

Equipment under cleaning, maintenance, retired, inactive, or conflicting exclusive reservation must not be selectable. The UI may show disabled candidates with a concise reason when that helps the operator choose another tank.

## 14. Transaction And Concurrency Design

### 14.1 Inventory Position Lock Key

Serialize operations by a deterministic key containing:

```text
tenant_id + lot_id + site_id + equipment_id + uom_id
```

Use the existing inventory projection lock convention or an advisory transaction lock with a stable hash. Multi-position transfers lock keys in deterministic sorted order to prevent deadlocks.

Every operation that may decrease an equipment position must use this same lock namespace. Lot-only locking is not sufficient because allocation identity includes site, equipment, and UOM.

### 14.2 Mandatory Shared Availability Guard

Add internal functions before allocation creation is enabled:

```text
public._equipment_material_position_lock(
  p_tenant_id,
  p_lot_id,
  p_site_id,
  p_equipment_id,
  p_uom_id
)

public._equipment_material_position_availability(
  p_tenant_id,
  p_lot_id,
  p_site_id,
  p_equipment_id,
  p_uom_id
)

public._assert_equipment_material_decrease(
  p_tenant_id,
  p_lot_id,
  p_site_id,
  p_equipment_id,
  p_uom_id,
  p_qty,
  p_allocation_id,
  p_target_batch_id,
  p_target_batch_step_id,
  p_target_material_plan_id
)
```

Exact PostgreSQL signatures may use a JSON input/return contract, but all callers must share one implementation of these rules.

Guard behavior:

- Acquire the canonical position lock before reading on-hand or allocations.
- Recalculate posted on-hand and effective remaining allocations inside the transaction.
- Reject any pre-existing negative on-hand or negative authoritative availability as an integrity error.
- For an unallocated request:
  - require `requested_qty <= available_qty`
  - active allocations remain protected
- For an allocation-linked request:
  - lock the allocation row
  - require active, unexpired status
  - require exact source lot/site/equipment/UOM match
  - require target batch/step/plan match when those targets are configured
  - require `requested_qty <= remaining_allocated_qty`
  - require `requested_qty <= on_hand_qty`
  - do not borrow unreserved stock or another allocation to exceed the linked allocation
- Return on-hand, total remaining allocation, own remaining allocation, unreserved available, and post-operation values for audit and response payloads.
- Use stable business error codes for position mismatch, allocation mismatch, insufficient unreserved quantity, insufficient own allocation, expiry, and integrity deficit.

This guard is a database invariant, not a convenience helper. UI checks and preview results are advisory only.

Existing function enforcement options:

- Preferred: update the existing function body to call the shared guard, preserve its signature, increment its stored-function version, and add regression tests.
- Alternative: add a guarded wrapper, revoke `authenticated`/ordinary application execution from the unguarded function, and let only the wrapper or trusted internal owner invoke it after the guard under the same transaction lock.
- Invalid: add a guarded wrapper while leaving the unguarded RPC callable by the same application role.

Permission tests must query function ACLs and prove that no application-callable unguarded path remains.

### 14.3 Allocation Create Transaction

1. Assert authenticated tenant and required permission.
2. Validate input JSON shape and request key.
3. Resolve and validate source and target references.
4. Acquire source position lock.
5. Recalculate on-hand from posted movements or the canonical locked projection helper.
6. Calculate effective remaining allocations.
7. Convert requested compatible UOM into source UOM.
8. Reject quantity above available quantity.
9. Insert the allocation.
10. Write audit context.
11. Return allocation, on-hand, reserved, and available quantities.

### 14.4 Internal Transfer Transaction

1. Validate source and destination context and intent; v1 requires source and destination to use the same site.
2. Lock source and destination positions in deterministic order.
3. Recalculate source on-hand and active remaining allocations.
4. Reject transfer above unallocated available quantity.
5. Validate destination site/equipment, capacity, reservation, and content policy.
6. Insert one posted movement header and movement line with versioned metadata.
7. Preserve the same lot for ordinary transfer.
8. Refresh source and destination projection rows.
9. Write audit context.
10. Return movement and updated source/destination balances.

First-version rule:

- Reserved material cannot be moved implicitly.
- Operator releases the allocation and recreates it at the destination, or a future explicit allocation-migration command performs both atomically.

### 14.5 Process-Step Consumption Transaction

1. Validate actual row and optional allocation.
2. Lock source inventory position and allocation row.
3. Ensure allocation target matches consuming batch/step/plan.
4. Ensure actual quantity does not exceed source stock.
5. Ensure allocation-linked quantity does not exceed its own remaining allocation; v1 has no overrun override.
6. Persist actual material snapshot context.
7. Post the existing production-issue/backflush movement with allocation metadata.
8. Refresh projection.
9. Mark allocation `fulfilled` when linked posted consumption reaches allocated quantity.

### 14.6 Reversal

- Never edit or delete a posted movement.
- Create a compensating movement linked to the original movement and lines.
- Recheck downstream lot chronology and inventory availability.
- Reversal may reopen available stock, but it must not automatically reactivate a terminal allocation.
- Operator creates a new allocation when the returned stock should be reserved again.

### 14.7 Existing Stock-Decrease Coverage Matrix

Allocation safety is incomplete until every path that can reduce an equipment position uses the shared guard or is proven unable to address equipment stock.

| Existing/future path | Required allocation behavior before rollout |
|---|---|
| `batch_step_save_material_actuals` | Validate linked allocation ownership/remaining quantity; an unallocated row may reference only currently unreserved quantity, but save alone does not reserve it |
| `batch_step_complete_backflush` and release wrapper | Call decrease guard before each equipment-sourced issue and post allocation metadata |
| Any non-backflush process-step issue command | Same guard and allocation linkage as backflush |
| `raw_material_inventory_adjust` negative adjustment | Require exact equipment position or reject equipment-held lots; protect active allocations |
| `raw_material_inventory_move` | Require exact source equipment or reject equipment-held lots; transfer only unreserved quantity |
| `raw_material_inventory_dispose` and Shubo disposal wrappers | Require exact source equipment and guard unreserved/linked allocation quantity |
| `inventory_lot_void` | Block when any effective allocation exists; never zero an allocated equipment position |
| Equipment output-receipt reversal | Treat destination equipment as reversal source; block active allocations unless released/cancelled in the same approved transaction |
| `product_move`, `product_move_fast_post`, and `product_move_rollback` used by current `移入出登録` | Preserve as site-level-only commands: every inventory projection read/write must require `equipment_id is null`; movement-line equipment IDs remain null; do not add equipment support or call the equipment guard in v1 |
| Batch rollback/cancellation | Include allocation release/cancel and equipment-position decrease checks in preview/execute plan |
| Administrative correction/cleanup | No bypass; use the same guard or a separately approved transaction that resolves allocations atomically |
| New tank transfer/moveout/reversal RPCs | Call the shared guard directly |

For a legacy command that cannot identify an exact source equipment position, the safe first-version behavior is to reject a lot that has positive equipment-held stock. It must not aggregate equipment and site-level stock and then post a line with `src_equipment_id = null`.

Coverage requirements:

- Maintain a checked implementation matrix listing every RPC that inserts a posted negative equipment delta.
- Search movement-writing functions during each release for new `src_equipment_id` support or lot-wide decrease behavior.
- Classify the protected `product_move` family as proven unable to address equipment stock only after its UI queries and all create/rollback projection mutations explicitly require `equipment_id is null`.
- Do not enable allocation creation while any uncovered equipment-stock decrease remains callable.
- Direct mutation grants remain revoked; service-role maintenance procedures are not exempt from the invariant.

## 15. Cross-Batch Semantics

- `lot.batch_id` remains the producing batch.
- Allocating the lot to another batch does not change lot ownership or origin.
- Receiving batch and step are typed columns on the allocation.
- Physical movement metadata records source and target batch context.
- If material remains in the same tank, cross-batch allocation creates no physical inventory movement.
- When the receiving step consumes the material, the production-issue movement and actual row identify the receiving batch/step.
- When processing creates a materially new output, create a new lot and connect source/output lots through `lot_edge`.

This preserves both production origin and receiving execution context.

## 16. Proposed RPC Surface

All new functions are additive, security definer, tenant-derived, and versioned according to `docs/db/stored-function-versioning.md`.

The internal position lock, availability read, and decrease assertion defined in Section 14 are mandatory dependencies. They are not granted to browser roles and must be used by both new commands and every covered existing equipment-stock decrease path.

### 16.1 `public.equipment_material_allocation_save(jsonb)`

Purpose:

- Create one idempotent allocation.
- No browser-side table writes.

Required input:

```json
{
  "request_key": "uuid-or-client-command-key",
  "allocation_kind": "next_step",
  "source_lot_id": "uuid",
  "source_site_id": "uuid",
  "source_equipment_id": "uuid",
  "qty": 250,
  "uom_id": "uuid",
  "target_batch_id": "uuid",
  "target_batch_step_id": "uuid",
  "target_material_plan_id": "uuid",
  "expires_at": null,
  "notes": null
}
```

Return:

- allocation row contract
- derived consumed/remaining quantity
- source on-hand/reserved/available after allocation
- `reused_existing_request`

### 16.2 `public.equipment_material_allocation_release(uuid, jsonb)`

Purpose:

- Release or cancel unused remaining quantity.

Input includes reason, timestamp, and request key. Terminal allocations cannot be released again.

An internal or scheduled `public.equipment_material_allocation_expire(integer)` maintenance function may close bounded batches of expired active rows. Read and write functions must still ignore past-due active rows immediately, so correctness does not depend on scheduler timing.

### 16.3 `public.equipment_material_transfer_post(jsonb)`

Purpose:

- Post internal tank transfer or equipment-to-site-stock transfer.

Required input:

- request key
- intent
- lot
- source site/equipment
- destination site and optional equipment
- quantity/UOM
- movement timestamp
- optional source/target batch and step context
- note/reason
- expected plan hash returned by preview

This RPC must not post external sale, taxable removal, or waste when those require specialized existing commands.

### 16.3A `public.equipment_material_transfer_preview(jsonb)`

Purpose:

- Resolve the same-site source and destination positions.
- Return source on-hand/reserved/available, destination contents/capacity, projected balances, blockers, and a deterministic plan hash.
- Perform no persistent write.

`equipment_material_transfer_post` recomputes the preview under the canonical position locks and rejects a missing or stale expected plan hash.

### 16.4 `public.equipment_material_moveout_post(jsonb)`

Purpose:

- Validate the requested moveout category and delegate to the correct existing domain command.

The implementation may remain a routing wrapper rather than a second movement implementation. Generic external/tax/waste moveout is deferred from v1; the first implementation supports only same-site equipment-to-site-stock transfer.

### 16.5 `public.equipment_material_movement_reverse(uuid, jsonb)`

Purpose:

- Preview and execute a permitted compensating movement.
- Reject reversals with downstream blockers.

Reversal requires a preview/plan hash when implemented. V1 implements reversal only for the new same-site equipment-transfer movement and never delegates it to `product_move_rollback`.

### 16.6 `public.equipment_material_inventory_get(jsonb)`

Purpose:

- Return equipment-grouped current positions and allocation aggregates.
- Avoid changing current generic inventory read-model semantics.

Filters:

- site
- equipment/equipment type
- equipment status
- material/material type
- lot
- producing batch
- target batch/step
- positive only
- allocated only
- keyword

Return position fields:

- site/equipment identity and labels
- tank capacity/working limit
- equipment status and reservation summary
- material, type, lot, producing batch/step context
- on-hand, active remaining allocation, and available quantity
- `available_for_new_request`, `availability_deficit`, and integrity state
- UOM
- content-policy/capacity warnings

### 16.7 `public.equipment_material_movement_get(jsonb)`

Purpose:

- Return equipment-relative movement history.
- With an equipment filter, source is negative and destination is positive even when source/destination sites are the same.
- Parse versioned metadata centrally.

Filters:

- JST start/end business date
- source/destination/any equipment
- site
- intent
- material/lot
- source/target batch and step
- movement status
- document number/keyword

### 16.8 `public.equipment_material_allocation_get(jsonb)`

Purpose:

- Return allocation list and derived consumed/remaining quantities.
- Support process-step and equipment-detail views.

## 17. UI Information Architecture

### 17.1 Navigation

Under `在庫管理` add:

- `設備内原材料` / Equipment Material Inventory
- `設備原材料移動` / Equipment Material Movements

Proposed routes:

```text
/equipment-material-inventory
/equipment-material-movements
```

Both routes remain development-gated and tenant-admin/release-gated until promoted.

### 17.2 Page Ownership

| Page | Owns | Does not own |
|---|---|---|
| `工程実行` | process-step actual input/output and allocation to the current step | general warehouse movement history |
| `設備内原材料` | current equipment positions, capacity, available quantity, contextual actions | direct balance editing |
| `設備原材料移動` | equipment movement history, internal transfer, moveout entry, reversal entry | process-step definition |
| Batch Edit | compact batch-wide tank context and links | movement posting |
| Equipment Master | capacity, status, tank configuration | stock correction or movement posting |

## 18. UI/UX: Process Step Execution

### 18.1 Output Materials

For intermediate outputs configured as equipment-required:

- Rename destination equipment context to `保管タンク` / Storage Tank.
- Require one destination equipment per output row.
- Keep one row per material/lot/destination.
- Show destination site as derived read-only context.
- Show:
  - current tank quantity
  - current material/lot
  - working-volume limit
  - quantity being posted
  - projected tank quantity and utilization
  - reservation/assignment state
- Disable invalid tanks with a concise reason.
- Block posting on capacity, content-policy, site, status, or reservation conflict.

Compatibility:

- Historical and existing recipe outputs that allow site inventory remain valid.
- New recipe/output definitions may use a storage policy such as `equipment_required`.
- Do not globally require equipment for all old output rows without a migration and release decision.

Suggested row layout:

```text
Material / Lot | Actual Qty | UOM | Output Type | Storage Tank | Capacity After | Actions
```

### 18.2 Input Materials

Extend the source inventory selector with allocation context:

- source kind: site stock or equipment/tank
- source equipment
- lot
- on-hand
- allocated to this step
- allocated elsewhere
- available
- actual quantity
- allocation status

Allow multiple actual rows linked to one material plan so different lots/tanks or partial quantities can satisfy one planned requirement.

Actions:

- `在庫確認` / Check inventory
- `引当` / Allocate
- `引当解除` / Release allocation
- `実績に適用` / Apply allocation to actual row

The normal material picker remains responsible for material identity. The inventory selector remains responsible for lot, equipment, and allocation.

## 19. UI/UX: Equipment Material Inventory Page

### 19.1 Design Intent

This is a dense operational workspace, not a card dashboard. Operators must scan equipment, lots, capacity, and available quantity quickly.

Use the current `AdminLayout`, breadcrumb, restrained colors, compact table spacing, and existing icon library.

### 19.2 Header And Toolbar

```text
設備内原材料

[Site] [Equipment type] [Equipment status] [Material type] [Batch]
[Keyword................................] [Positive only] [Allocated only] [Refresh]
```

Primary header actions:

- refresh icon
- open movement page

Do not put instructional feature descriptions in the page body.

Desktop wireframe:

```text
+--------------------------------------------------------------------------------------+
| Equipment Material Inventory                                      [History] [Refresh] |
+--------------------------------------------------------------------------------------+
| [Site v] [Equipment type v] [Status v] [Material type v] [Batch v] [Search.........] |
| [x] Positive only   [ ] Allocated only                                                |
+--------------------------------------------------------------------------------------+
| Equipment | Status | Capacity | Material / Lot | Batch | On Hand | Allocated | Avail. |
| TK-FER-02 | In use | 600/1000 | Young beer     | B104  | 600 L   | 200 L     | 400 L  |
|           |        |          | IM-B104-20-A1  |       |         |           |        |
| TK-BRT-01 | Avail. | 300/800  | Bright beer    | B103  | 300 L   |   0 L     | 300 L  |
+--------------------------------------------------------------------------------------+
| Selected equipment detail drawer: contents | allocations | reservations | movements  |
+--------------------------------------------------------------------------------------+
```

### 19.3 Main Table

One row represents one equipment inventory position at lot/UOM level.

Columns:

| Column | Content |
|---|---|
| Equipment | code, localized name, site |
| Status | available/in use/cleaning/maintenance badge |
| Capacity | current total / working limit and compact utilization bar |
| Material / Lot | material code/name and lot number |
| Producing Batch | linked batch code |
| On Hand | quantity with UOM |
| Allocated | effective remaining allocation |
| Available | on hand minus remaining allocations |
| Target | compact next batch/step summary when allocated |
| Updated | latest posted movement timestamp in JST |
| Actions | detail, transfer, allocate, moveout |

Rules:

- Never aggregate different lots into an unidentified quantity.
- Equipment may be grouped with expandable lot rows, but each lot remains visible and actionable.
- Zero balances are hidden by default.
- Negative derived balances are shown as blocking data-integrity errors, not hidden.
- Capacity utilization uses all compatible positive positions in the equipment, not only the selected row.

### 19.4 Equipment Detail Drawer

Selecting a row opens a right-side drawer on desktop and a full-screen dialog on mobile.

Sections:

- equipment identity/status/site/capacity
- current lot positions
- active allocations
- current equipment reservation/assignment
- recent movements
- lot and batch trace links

Actions use icons with tooltips:

- transfer
- allocate
- moveout
- open lot trace
- open movement history filtered by equipment/lot

Do not nest decorative cards. Use section dividers, compact tables, and one action toolbar.

## 20. UI/UX: Equipment Material Movements Page

### 20.1 Tabs

```text
[移動履歴 / Movement History] [移動登録 / Register Movement]
```

The default tab is history.

### 20.2 History Filters

- JST business date range
- source/destination/any equipment
- site
- intent
- material and lot
- source/target batch
- movement status
- keyword/document number

### 20.3 History Table

Columns:

| Column | Content |
|---|---|
| Movement Time | full JST timestamp |
| Document | document number and posted/void status |
| Intent | localized stable intent label |
| Material / Lot | linked material and lot |
| Source | site and equipment |
| Destination | site and equipment or external category |
| Quantity | quantity and UOM |
| Source Batch | producing/issuing batch context |
| Target Batch / Step | receiving context |
| Operator | actor label |
| Actions | detail, trace, reversal preview |

Use equipment-relative signed quantity in detail views. The generic global ledger may still net same-site transfers to zero; this dedicated page must show both physical sides.

### 20.4 Movement Entry

Use a full-width unframed form area or right-side drawer, not a small modal for complex movement entry.

Use a segmented mode control:

```text
[Tank Transfer] [Next Step Allocation] [Cross-Batch] [Moveout]
```

Common context:

- source site/equipment
- material/lot
- on-hand, allocated elsewhere, and available
- quantity/UOM
- movement/allocation timestamp
- reason and notes

Dynamic destination fields:

- Tank Transfer
  - destination equipment
  - derived site
  - projected capacity/content
- Next Step Allocation
  - target batch, step, and material plan
  - optional expiration
- Cross-Batch
  - target batch and optional step/plan
  - physical destination only when material also moves
- Moveout
  - moveout category
  - destination/site/customer/disposal context required by delegated command

Footer actions:

- cancel
- preview
- post/allocate

Preview must show:

- source before/after
- destination before/after when physical
- allocation before/after
- batch/step context
- warnings and blockers

Desktop wireframe:

```text
+--------------------------------------------------------------------------------------+
| Equipment Material Movements                                                         |
| [Movement History] [Register Movement]                                                |
+--------------------------------------------------------------------------------------+
| [Tank Transfer] [Next Step Allocation] [Cross-Batch] [Moveout]                       |
+--------------------------------------------------------------------------------------+
| Source equipment  [TK-FER-02 v]    Material / lot [Young beer / IM-B104-20-A1 v]     |
| On hand 600 L   Allocated 200 L   Available 400 L                                    |
| Quantity [150.000] [L]            Movement time [2026-07-10 14:30]                   |
| Destination tank [TK-BRT-01 v]    Site [Tokyo Brewery - derived]                    |
| Destination after transfer 450 / 800 L                                               |
| Reason [.................................................................]             |
+--------------------------------------------------------------------------------------+
| Source after 250 L | Destination after 450 L | No blockers          [Cancel] [Preview]|
+--------------------------------------------------------------------------------------+
```

The final post command is enabled only after a successful current preview. A changed source balance invalidates the preview and requires refresh.

## 21. UI/UX: Batch And Equipment Context

### 21.1 Batch Edit

Add compact, read-only context to the execution table or detail drawer:

- input source tank summary
- output destination tank summary
- pending/active allocation count
- unposted output warning
- link to Equipment Material Inventory filtered by batch
- link to Equipment Material Movements filtered by batch

Batch Edit does not post movements.

### 21.2 Equipment Master

Add read-only shortcuts from selected equipment:

- current contents
- active allocations
- movement history

Equipment Master remains responsible for capacity, lifecycle, and tank configuration. It must not expose direct quantity editing.

## 22. Interaction And Validation UX

- Validate numeric/UOM fields inline before preview.
- Recheck all inventory/capacity/allocation rules server-side on post.
- Show stale-preview errors when the source balance changed after preview.
- Keep disabled equipment visible only when the reason helps operator correction.
- Use a confirmation dialog for posting and reversal, not for ordinary filter changes.
- Show the generated movement/allocation code after success.
- Keep entered values after a recoverable server validation failure.
- Prevent duplicate submit while request is pending.
- Use localized business errors, never raw SQL or JavaScript object output.
- Empty states keep relevant create/register actions visible.
- Tables use stable column widths and horizontal scrolling on narrow screens.
- Drawers become full-screen dialogs on mobile.
- Icon-only actions require accessible labels and tooltips.

## 23. Permissions

Recommended capability model:

| Capability | Viewer | Operator | Supervisor | Tenant Admin |
|---|---:|---:|---:|---:|
| View equipment inventory | yes | yes | yes | yes |
| View movement history | yes | yes | yes | yes |
| Create next-step allocation | no | yes | yes | yes |
| Internal tank transfer | no | yes | yes | yes |
| Cross-batch allocation | no | configurable | yes | yes |
| Moveout/waste | no | no | yes | yes |
| Release own unused allocation | no | yes | yes | yes |
| Cancel another allocation | no | no | yes | yes |
| Reverse posted movement | no | no | yes | yes |

Until promoted, routes and write RPCs remain development-gated and tenant-admin/release-gated, matching current MES execution behavior.

Authorization must be enforced by RPCs. UI visibility is not a security boundary.

## 24. Audit And Observability

Record for every write:

- tenant and actor derived server-side
- request key
- allocation/movement code
- action and intent
- source and target position
- source/target batch and step
- before/after on-hand, reserved, and available quantity
- movement/allocation IDs
- reason and reversal relationship
- server timestamp

Use existing audit facilities where applicable. Do not put secrets or unnecessary personal data in movement metadata.

Operational metrics:

- allocation conflict count
- insufficient available quantity errors
- capacity rejection count
- stale preview count
- idempotent request reuse count
- equipment positions with negative derived balance
- allocation rows past expiry but still active
- projection versus movement-led reconciliation differences

## 25. Read Performance Strategy

First implementation:

- use indexes already present for lot and source/destination equipment movement lines
- use new allocation-table indexes for active source/target lookups
- require bounded filters and pagination for movement history
- calculate allocation consumption by first narrowing movement lines by tenant, lot, equipment, and relevant time/context before reading metadata
- avoid a tenant-wide unbounded JSON metadata scan
- keep equipment inventory results lot-level and paginated/grouped in the UI

Do not add expression indexes or generated columns to existing movement tables initially. If production evidence shows metadata filtering is a bottleneck, propose a separate migration with measured query plans.

## 26. Compatibility And Degradation Prevention

- The new allocation table is additive and requires no data backfill.
- Existing stock remains unallocated and fully available unless a new allocation is created.
- Existing unallocated equipment consumption remains valid only against unreserved quantity; active allocations can no longer be bypassed by legacy issue commands.
- Existing site-level inventory with `equipment_id = null` remains unchanged.
- Existing movement rows without equipment metadata remain readable.
- Existing function signatures remain unchanged.
- Existing equipment-stock decrease functions may receive versioned allocation-aware behavior without changing signatures.
- A wrapper is acceptable only when application execution on the unguarded function is revoked.
- New workflow behavior otherwise uses additive RPCs.
- Existing intermediate outputs that allow site storage remain compatible.
- New equipment-required behavior is activated by a released definition/policy or a gated workflow, not by silently changing all historical steps.
- Existing Raw Material Inventory and Intermediate Inventory routes remain available.
- Existing `移入出登録` routes, movement rules, RPC signatures, grants, and site-level behavior remain unchanged.
- Existing `移入出登録` candidate queries and the `product_move` create/rollback inventory mutations are isolated to `equipment_id is null` before equipment writes are enabled.
- New equipment-held rows are never selectable from `ProducedBeerMovementEdit` or `ProductMoveFast`, and equipment movements are excluded from the existing movement list, export, and reversal actions; operators use the dedicated equipment-material pages for those rows and movements.
- Feature routes are gated until reconciliation and concurrency tests pass.
- Allocation write RPCs remain disabled until the stock-decrease coverage matrix is complete and tested.
- Rollback disables routes/RPC access; do not drop the allocation table after production data exists.

### 26.1 Current Production `移入出登録` Compatibility Gate

This gate is mandatory before the first equipment-material write is enabled in production.

Protected behavior:

- The sidebar entry, route names, page components, field behavior, and current user permissions remain unchanged.
- `product_move`, `product_move_fast_post`, and `product_move_rollback` retain their existing signatures and response contracts.
- All current movement intents, movement-rule resolution, tax-event derivation, tax-rate lookup, required metadata, package-unit validation, destination-lot reuse, genealogy, audit events, and rollback blockers remain unchanged.
- Existing site-level movements continue to post movement lines without source or destination equipment IDs.
- No new equipment allocation, capacity, reservation, preview, or tank-content validation is injected into the current product-movement transaction.

Required isolation hardening:

- Add `equipment_id is null` to both existing `移入出登録` inventory candidate queries.
- Add `equipment_id is null` to every `inv_inventory` source/destination select, update, and rollback restore lookup in the protected RPC family; inserts must explicitly remain site-level.
- Exclude a movement from the existing `移入出登録` history, export, and row/bulk reversal candidate sets when any movement line has `src_equipment_id` or `dst_equipment_id`, or when the header uses the equipment-material metadata schema.
- Make `product_move_rollback` reject a target containing any source/destination equipment ID or the equipment-material metadata schema, even when called directly.
- Do not silently choose the first projection row when the same lot/site/UOM has both site-level and equipment-level balances.
- Do not modify the existing product movement rule document as part of equipment-material deployment.
- Do not revoke or widen execute grants on the protected RPC family.

Deployment evidence:

- Capture pre-deployment function signatures, `pg_get_functiondef` baselines, ACLs, and beer movement-rule content hash.
- Run a production-like fixture matrix before and after the isolation change and compare returned IDs/contracts, movement headers/lines, lot edges, source/destination lot quantities, site-level inventory deltas, tax metadata, and audit outcomes.
- Verify candidate lists are unchanged for a dataset containing only current site-level rows.
- Add an equipment-held row for the same site/lot/UOM and verify it is excluded without changing the site-level candidate or posted quantity.
- Add an equipment movement sharing a produced batch/material and verify it is absent from the existing list/export and cannot be passed through row, bulk, or direct `product_move_rollback` execution.
- Exercise normal entry, fast entry, retry/idempotency, partial and full movement, every enabled movement intent/tax outcome, destination-lot reuse, row rollback, and bulk/dependency-ordered rollback.
- Block promotion on any unexplained behavioral diff. The new feature flag must not be used to waive this gate.

If production already contains positive equipment-held rows for lots visible to `移入出登録`, do not enable equipment-material writes until those rows are reconciled and the isolation predicates are deployed. Disabling the new feature after rollout must not remove the isolation predicates.

### 26.2 Batch, Step, Lot, And Equipment Lifecycle Integration

The new table uses restrictive FKs intentionally. Operational history must not disappear through cascading deletes.

Batch and step behavior:

- Active allocations targeting a batch/step must block physical step or batch deletion until released/cancelled or handled by an approved cancellation plan.
- Fulfilled allocations and linked movements are execution history. A batch with this history must follow archive/cancellation behavior rather than simple physical deletion.
- Batch delete/rollback preview must report source and target allocations, linked equipment movements, supported reversals, and blockers.
- Batch cancellation must not silently leave active allocations reserving stock.
- Manual process-step deletion must reject a step with active target allocations or linked actual consumption.

Lot behavior:

- Active allocations block lot void/delete.
- A lot with linked fulfilled allocations or posted equipment movements has history and cannot be physically deleted.
- Lot chronology includes linked issue, transfer, moveout, and reversal timestamps.

Equipment behavior:

- Equipment with current positive stock cannot be retired or physically deleted.
- Equipment with active allocations cannot be retired until allocations are released, cancelled, or recreated at another valid position.
- Existing historical allocations and movements continue to reference inactive equipment for audit display.

Inventory correction behavior:

- Administrative lot adjustment/void commands must check active allocations before reducing available quantity.
- A correction that would make `available_qty < 0` is blocked unless allocations are explicitly released/cancelled in the same approved transaction.
- Reversal of linked consumption does not reactivate a terminal allocation automatically.

Backup/restore behavior:

- The allocation table is included in normal PostgreSQL backup/restore with the rest of MES data.
- No separate allocation archive format is introduced.

## 27. Rollout Plan

### Phase 0: Reconciliation And Readiness

- Reconcile movement-derived balances with `inv_inventory` by lot/site/equipment/UOM.
- Inventory current `移入出登録` candidate rows and identify any positive equipment-held rows visible through its current site/lot queries.
- Capture the protected RPC signatures, definitions, ACLs, movement-rule hash, and production-like behavioral baseline.
- Confirm active equipment has valid site ownership.
- Confirm tank capacity/UOM data for tanks intended for storage.
- Define localized movement-intent labels and error catalog families.

### Phase 1: Read-Only Equipment Inventory

- Add `equipment_material_inventory_get`.
- Add Equipment Material Inventory page and equipment detail drawer.
- No new write workflow.

### Phase 2A: Allocation Safety Foundation

- Create the allocation table but keep allocation write RPCs inaccessible.
- Add the shared position lock, availability, and decrease-assertion helpers.
- Deploy and validate the site-level inventory and equipment-movement history/reversal isolation for the protected `移入出登録` UI and RPC family without changing its public contracts.
- Update or wrap every covered existing equipment-stock decrease path.
- Reject legacy lot-wide commands that cannot identify an exact equipment position.
- Run bypass and allocation-versus-consumption concurrency tests.
- Produce and approve the completed stock-decrease coverage matrix.
- Verify function ACLs show no application-callable unguarded decrease path.

### Phase 2B: Allocation

- Add allocation save/release/read RPCs.
- Show allocated and available quantities.
- Integrate next-step allocation into Process Step Execution.

### Phase 3: Internal Transfer

- Add transfer preview/post RPC.
- Add tank-transfer UI and dedicated movement history.
- Enforce capacity, content policy, allocation, and concurrency rules.

### Phase 4: Cross-Batch

- Add typed target batch/step allocation UI.
- Link receiving process-step actuals to allocations.
- Preserve producing lot identity.

### Phase 5: Moveout And Reversal

- Define approved moveout categories and routing to existing domain commands.
- Add reversal preview/execute with downstream blockers.
- Complete supervisor permissions and audit views.

### Phase 6: Promotion

- Run reconciliation, concurrency, regression, and operator acceptance tests.
- Remove development gate only after backend permissions and support procedures are approved.

## 28. Migration And Deployment Plan

Recommended SQL deployment order:

1. Allocation table, constraints, indexes, RLS, and validation trigger.
2. Site-level isolation predicates for protected `移入出登録` inventory queries and create/rollback functions, with version increments where required.
3. Internal position lock, availability, and decrease-assertion functions.
4. Allocation-aware updates/wrappers for every existing equipment-stock decrease path.
5. Equipment inventory, movement, and allocation read functions.
6. Allocation write functions, still permission/feature disabled.
7. Transfer and reversal functions.
8. Frontend routes/components/locales behind feature gate.
9. Allocation write enablement only after `移入出登録` equivalence and coverage/concurrency approval.

Migration properties:

- no rewrite of existing movement or inventory tables
- no backfill required
- no default allocation creation for historical stock
- no destructive DDL
- every new/changed stored function has a version comment immediately after its body
- every changed function increments its version

## 29. Test Strategy

### 29.1 Database Contract Tests

- create allocation within available quantity
- reject zero/negative allocation
- reject incompatible UOM
- reject cross-tenant lot/site/equipment/batch/step/plan
- reject equipment/site mismatch
- reject allocation above available quantity
- idempotent repeat returns existing allocation
- two concurrent allocations cannot over-allocate
- concurrent allocation and legacy/unallocated backflush cannot consume the same reserved quantity
- concurrent allocation and tank transfer serialize on the same position lock
- unallocated equipment issue can consume only unreserved available quantity
- allocation-linked issue can consume only its own remaining allocation
- allocation-linked issue cannot borrow free stock to exceed its allocation
- target batch/step/plan mismatch is rejected
- expired or terminal allocation cannot authorize consumption
- partial consumption derives correct remaining allocation and available quantity
- fulfillment closes remaining allocation
- expiration stops reserving quantity
- terminal allocation cannot reactivate
- internal transfer preserves lot
- transfer rejects reserved quantity
- transfer rejects capacity overflow
- transfer rejects incompatible tank contents
- same-lot transfer into same-lot tank is accepted when capacity permits
- cross-batch allocation preserves `lot.batch_id`
- receiving step/plan must belong to target batch
- posted movement reversal creates compensating movement
- downstream chronology blocker prevents unsafe reversal
- site-level `equipment_id = null` inventory remains unaffected
- negative authoritative availability is returned as an integrity error and is not hidden by clamping
- legacy lot-wide move/dispose/adjust/void rejects equipment-held or allocated stock until it supplies exact equipment context
- reversing a tank receipt cannot remove stock protected by active allocations

### 29.2 Reconciliation Tests

For every affected position:

```text
movement-derived on hand = inv_inventory projected quantity
available = on hand - effective remaining allocations
available >= 0
```

Test before and after allocation, partial issue, transfer, fulfillment, release, expiry, and reversal.

### 29.3 Frontend Tests

- inventory page filters and lot-level rows
- equipment grouping does not merge lot identity
- capacity display and warning states
- allocation form dynamic target fields
- stale preview recovery preserves input
- movement history equipment-relative direction
- disabled tank reason and accessibility label
- process-step input allocation and release
- process-step output equipment-required validation
- permission-based action visibility
- desktop table/drawer and mobile full-screen dialog
- Japanese and English labels

### 29.4 Regression Tests

- current `移入出登録` movement list/export, normal entry, fast entry, edit/retry, row reversal, and bulk/dependency-ordered reversal
- `product_move` behavior for every enabled movement intent, tax decision/outcome, partial/full-lot rule, package-unit rule, destination-lot reuse, and idempotent retry
- `product_move_fast_post` all-or-nothing behavior and `product_move_rollback` genealogy, inventory, tax-report lock, and downstream-use blockers
- current site-level candidate/result equivalence before and after isolation hardening
- equipment-held rows are excluded from current `移入出登録` candidates and cannot be selected or mutated by its RPC family
- equipment movements are excluded from current `移入出登録` history/export and are rejected by its row, bulk, and direct rollback paths
- protected RPC signatures, result contracts, ACLs, movement-rule hash, and null movement-line equipment IDs remain unchanged
- raw-material receipt/edit/move/dispose
- intermediate inventory list/edit
- site-only inventory movements
- batch-step material actual save without allocation
- backflush from site stock
- backflush from equipment stock
- intermediate output posting to site stock where still allowed
- intermediate output posting to equipment
- produced-beer filling/packing and tax-related movement flows
- batch rollback/cancellation classification of preserved movements
- every RPC in the stock-decrease coverage matrix with and without active allocations
- function ACL regression proving guarded wrappers cannot be bypassed through older RPC grants

## 30. Acceptance Criteria

### Output Storage

- A configured intermediate output cannot post without a valid storage tank.
- Posting creates a lot, movement line with destination equipment, and equipment balance.
- Capacity and content-policy violations are blocked server-side.

### Split To Next Steps

- One source lot/equipment position can have multiple allocations to different downstream steps.
- Total remaining allocation never exceeds current on-hand quantity.
- Partial consumption updates derived remaining allocation correctly.
- Multiple actual rows can consume separate portions without changing lot origin.

### Cross-Batch And Moveout

- Another batch can hold a typed allocation against the source lot.
- Original `lot.batch_id` remains unchanged.
- Physical transfer uses the existing movement ledger and versioned context metadata.
- Moveout delegates to an approved domain command and cannot bypass tax/disposal rules.

### Dedicated Movement Page

- Users can filter by equipment, date, intent, material, lot, and batch.
- Same-site tank transfer shows source and destination equipment clearly.
- Movement detail links to lot, batch, step, allocation, and reversal context.

### Equipment Inventory Page

- Every positive equipment position is visible at lot/UOM level.
- On-hand, remaining allocated, and available quantities are shown.
- Capacity utilization includes all compatible contents in the equipment.
- Operators can open transfer/allocation/moveout actions from the selected position.

### Safety

- No UI directly writes inventory or allocation tables.
- Concurrent requests cannot create negative availability.
- Posted movements are corrected only by reversal.
- Existing site-only inventory and released historical batches remain compatible.
- Every equipment-position decrease uses the shared lock and allocation-aware guard.
- An unallocated request cannot consume quantity reserved by another allocation.
- An allocation-linked request cannot exceed or mismatch its own allocation.
- Allocation creation remains disabled until the stock-decrease coverage matrix has no uncovered callable path.
- Current production `移入出登録` continues to operate only on site-level inventory with unchanged product, tax, lot, genealogy, fast-post, and rollback behavior.
- Equipment-held inventory and equipment movements are invisible and inaccessible to the protected `移入出登録` UI and RPC family.
- Equipment-material write promotion is blocked until the production-like `移入出登録` equivalence matrix passes with no unexplained difference.

## 31. Recommended Defaults And Open Decisions

Recommended first-version defaults:

- tank policy: single active lot
- allocation transfer policy: block movement of reserved quantity
- allocation consumption policy: allocation-linked consumption cannot exceed its own remaining allocation in v1
- allocation expiry: optional, no automatic default until operations approve one
- cross-batch reservation: target batch required, target step optional
- equipment-required output: enabled by released output policy, not retroactively global
- moveout: preview required when destination is external, waste, or tax relevant
- blending: separate future command

Open business decisions before Phase 5:

- Exact meaning and categories of `moveout` for intermediate material.
- Which moveout categories have liquor-tax implications.
- Whether operators may create cross-batch allocations or only supervisors.
- Whether a future version should support an explicit allocation-overrun workflow; v1 always requires release/replacement or an additional allocation.
- Whether allocation expiration is manual, scheduled, or both.
- Whether any tenant may allow multiple lots in one tank before explicit blending support.

## 32. Final Recommendation

Implement the balanced architecture:

- one new `mes.equipment_material_allocation` table
- no new columns on existing inventory/movement/MES tables in the first version
- existing movement ledger remains physical source of truth
- existing inventory projection remains projection only
- versioned JSON metadata carries cross-batch and allocation links on movements
- additive transactional and read RPCs own all validation
- one shared position lock/availability/decrease guard is mandatory for all existing and new equipment-stock decrease paths
- allocation writes are rollout-gated on complete bypass coverage and concurrency tests
- two dedicated operational pages plus focused changes to Process Step Execution
- phased, gated rollout with reconciliation and concurrency tests

This design adds the missing planning layer without creating a second inventory system or destabilizing current movement workflows.
