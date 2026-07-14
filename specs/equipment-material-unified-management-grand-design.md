# Equipment Material Unified Management And Step Stock Selection Grand Design

## 1. Purpose

Define an implementation-ready design for two connected operator workflows:

1. Merge `設備内原材料` and `設備原材料移動` into one equipment-material management page where users can:
   - inspect material currently stored in equipment
   - inspect equipment-relative movement history
   - register a supported material transfer
   - create or release a material allocation
   - dispose of part or all of an equipment-held stock position
2. Improve `工程実行` → `材料計画 / 実績` so an operator can select an exact material source from:
   - site-level inventory
   - equipment-held inventory
   - an allocation already targeting the current batch/step

The design preserves the existing inventory ledger and lot model. It unifies the user experience without collapsing different business commands into one unsafe generic database write.

## 2. Design Ownership And Related Specifications

This document owns:

- the merged equipment-material page information architecture
- the exact stock-position picker used by `工程実行`
- equipment-held material disposal behavior
- compatibility routing from the two current pages
- the phased delivery plan for this combined workflow

The following existing documents remain authoritative for their established areas:

- `specs/equipment-material-storage-and-movement-grand-design.md`
  - equipment-position inventory
  - allocations
  - same-site equipment transfer
  - movement reversal
- `specs/process-step-material-inventory-grand-design.md`
  - material plans and actuals
  - site/equipment inventory dimensions
  - backflush and output posting
- `specs/equipment-lifecycle-and-operations-grand-design.md`
  - equipment operation locks
  - lifecycle and condition eligibility
  - failed-equipment evacuation rules
- `docs/UI/equipment-material-inventory-and-movements.md`
  - current first-release UI behavior
- `docs/UI/batch_step_execution.md`
  - current step-execution ownership and save behavior
- `docs/db/function/public.equipment-material-management.md`
  - current equipment-material RPC contracts
- `docs/domain/quantity-and-money.md`
  - durable quantity and volume presentation rules
- `docs/domain/date-and-time.md`
  - JST movement-time and filtering rules
- `docs/db/stored-function-versioning.md`
  - stored-function version comments

If this document conflicts with the current two-page UI description, this document owns the consolidated UI. It does not replace the existing physical-inventory or allocation architecture.

## 3. Terminology

### 3.1 Material

Use `材料` rather than `原材料` for the merged feature because equipment may contain:

- raw material
- intermediate material
- yeast starter
- work in progress
- finished or semi-finished product

Recommended Japanese page name:

```text
設備内材料管理
```

Recommended English page name:

```text
Equipment Material Management
```

### 3.2 Inventory Position

One physical stock position is identified by:

```text
tenant_id + lot_id + site_id + equipment_id + uom_id
```

For the `工程実行` source picker, a site-level position uses the same identity with:

```text
equipment_id = null
```

### 3.3 Physical Quantity And Planned Claim

- `on_hand_qty`: physical quantity derived from posted movement lines
- `reserved_qty`: unconsumed effective allocation quantity
- `available_qty`: `on_hand_qty - reserved_qty`
- allocation: a planned claim; it is not a physical movement

## 4. Goals

- Give operators one place to understand what is in equipment and what happened to it.
- Make transfer and disposal actions start from the exact selected stock position.
- Make `工程実行` source selection fast and unambiguous.
- Preserve exact lot, site, equipment, and UOM traceability.
- Prevent users from consuming or disposing of material reserved for another target.
- Preserve tenant isolation, equipment eligibility, capacity validation, and lot chronology.
- Make posting idempotent and safe under concurrent requests.
- Keep old routes and current callers compatible during rollout.
- Avoid introducing a second inventory ledger or UI-owned balance.

## 5. Non-Goals

- Do not create an equipment-stock table separate from `inv_inventory`.
- Do not let browser code write `lot`, `inv_movements`, `inv_movement_lines`, or `inv_inventory` directly.
- Do not replace the site-level produced-beer `移入出登録` workflow.
- Do not silently perform equipment disposal as two hidden movements through site stock.
- Do not support cross-site equipment transfer in the first release.
- Do not implicitly merge different lots in one equipment position.
- Do not implement blending as an ordinary transfer.
- Do not change `lot.batch_id` when another batch reserves or consumes the lot.
- Do not combine multiple stock positions into one material-actual row.
- Do not make equipment assignment equivalent to equipment stock ownership.
- Do not promote equipment-material administrative write permissions as part of the UI merge unless separately approved.
- Do not add site-stock-to-equipment manual loading in the first consolidated release; see section 23.

## 6. Current System Assessment

### 6.1 Existing Pages

The current UI is split across:

- `/equipment-material-inventory`
  - positive equipment-held positions
  - on-hand, reserved, available, capacity
  - allocation create/release
  - transfer shortcut
- `/equipment-material-movements`
  - equipment-relative movement history
  - transfer registration
  - movement reversal

The split makes users change pages to understand one physical position and its history.

### 6.2 Existing Read APIs

- `public.equipment_material_inventory_get(jsonb)`
  - equipment-held positive positions
  - on-hand, reserved, available and capacity context
- `public.equipment_material_allocation_get(jsonb)`
  - source and target allocation context
- `public.equipment_material_movement_get(jsonb)`
  - movement lines having a source or destination equipment
- `public.inventory_lot_balance_search(jsonb)`
  - site/equipment inventory search used by execution and inventory pages

### 6.3 Existing Write APIs

- `public.equipment_material_allocation_save(jsonb)`
- `public.equipment_material_allocation_release(uuid, jsonb)`
- `public.equipment_material_transfer_preview(jsonb)`
- `public.equipment_material_transfer_post(jsonb)`
- `public.equipment_material_movement_reverse(uuid, jsonb)`
- `public.batch_step_save_material_actuals(uuid, jsonb)`
- `public.batch_step_complete_backflush_release(uuid, jsonb)`

### 6.4 Existing Process-Step Support

`工程実行` already supports:

- `material_id`
- `lot_id`
- `uom_id`
- `source_equipment_id`
- optional equipment-material `allocation_id`
- source-site derivation from equipment
- equipment-aware inventory validation
- equipment-aware backflush

The main execution gap is the fragmented UI: material, lot, source equipment, and allocation are selected independently, and source location is hidden in expanded details.

### 6.5 Missing Capability

There is no equipment-position-specific disposal command. The generic raw-material disposal command intentionally rejects lots with positive equipment-held stock. A dedicated equipment disposal workflow is therefore required.

## 7. Core Architecture Decisions

### 7.1 Merge The Page, Not The Domain Commands

Use one page shell, but retain separate commands for:

- allocation
- transfer
- transfer reversal
- disposal
- process consumption

Each action has different validation, audit, and correction semantics. A generic `save equipment inventory` endpoint is prohibited.

### 7.2 Preserve Inventory Ownership

| Concern | Authoritative owner |
|---|---|
| Posted physical movement | `public.inv_movements`, `public.inv_movement_lines` |
| Current balance projection | `public.inv_inventory` |
| Material/lot identity | `public.lot`, `public.lot_edge` |
| Planned claim | `mes.equipment_material_allocation` |
| Step material intent | `mes.batch_material_plan` |
| Step material consumption context | `mes.batch_material_actual` and its snapshot |
| Equipment identity and eligibility | `public.mst_equipment` and lifecycle commands |

### 7.3 Exact Source Selection

A process material actual must resolve to one exact position:

```text
material + lot + site + optional equipment + UOM
```

If 100 L is consumed from two tanks, store two actual rows:

```text
Tank A / Lot 001 / 60 L
Tank B / Lot 001 / 40 L
```

Do not store multiple equipment or lot IDs in one actual row.

The first release also preserves the current one-source-site-per-step invariant:

- every material-actual row saved for one batch step carries the same `source_site_id`
- site-level and equipment-held positions may be combined only when they belong to that same site
- selecting the first source establishes the step source site when it was not already resolved
- selecting a source from another site requires the operator to clear or replace all incompatible material-actual rows first
- multi-site consumption in one step requires a separately reviewed movement/write-contract change because backflush currently posts one movement header with one `src_site_id`

### 7.4 Source Picker Is Advisory

The picker reports a snapshot of current availability. Save and backflush must lock and revalidate the selected position. A value displayed as available must never be treated as a durable reservation unless an allocation exists.

## 8. Unified Page Information Architecture

### 8.1 Route

Canonical route:

```text
/equipment-materials
```

Query state:

```text
?tab=stock
?tab=history
?site=<uuid>
?equipment=<uuid>
?lot=<uuid>
```

### 8.2 Compatibility Routes

Preserve the current routes as redirects or thin compatibility entry points:

```text
/equipment-material-inventory
  -> /equipment-materials?tab=stock

/equipment-material-movements
  -> /equipment-materials?tab=history
```

When a current transfer link includes lot/site/equipment/UOM query parameters, redirect to the canonical page and open the transfer dialog with that exact source position.

### 8.3 Navigation

Show one sidebar entry:

```text
設備内材料管理
```

Remove the duplicate visible entry only after compatibility redirects are deployed.

### 8.4 Page Shell

Recommended component structure:

```text
EquipmentMaterialManagement.vue
├── EquipmentMaterialStockTab.vue
├── EquipmentMaterialHistoryTab.vue
├── EquipmentMaterialPositionSummary.vue
├── EquipmentMaterialTransferDialog.vue
├── EquipmentMaterialAllocationDialog.vue
├── EquipmentMaterialDisposeDialog.vue
└── EquipmentMaterialMovementReverseDialog.vue
```

Do not combine all behavior into one monolithic Vue component.

### 8.5 Tabs

#### Current Stock (`現在庫`)

Show positive equipment positions grouped or sortable by site and equipment.

Columns:

- site
- equipment code/name
- material code/name
- lot number
- producing batch when present
- on-hand quantity
- allocated quantity
- available quantity
- UOM
- working-capacity usage/warning
- equipment status
- actions

Filters:

- site
- equipment
- material/lot/batch keyword
- allocated only
- availability deficit only

#### Movement History (`移動履歴`)

Columns:

- movement timestamp in JST
- document number
- material
- lot
- source location
- destination location
- quantity and UOM
- intent
- reason
- actor when available
- correction/reversal state
- actions

Filters:

- JST date range
- site
- equipment
- material/lot/document keyword
- movement intent
- reversed/corrected state

### 8.6 Selection Behavior

Selecting a stock row establishes a position context. Actions operate on that exact context:

- `移動登録`
- `廃棄`
- `引当管理`
- `履歴を見る`

`履歴を見る` changes to the history tab with equipment and lot filters applied.

### 8.7 Stock Position Detail

On desktop, use a side panel or expandable detail. On mobile, use a full-screen sheet.

Show:

- exact position identity
- on hand / reserved / available
- current allocations
- equipment status and capacity
- latest movements
- producing batch and lot ancestry link
- blockers that disable an action

## 9. Transfer Workflow

### 9.1 First-Release Directions

Retain the current supported transfer directions:

- equipment -> equipment at the same site
- equipment -> site-level stock at the same site

The unified page must not imply that site -> equipment is supported when it is not.

### 9.2 Entry

Transfer should normally start from a selected stock row. The source fields are displayed read-only:

- source equipment
- material
- lot
- on hand
- reserved
- available
- UOM

The operator enters:

- destination equipment or site inventory
- quantity
- movement datetime
- required reason
- optional notes

### 9.3 Preview And Post

Continue using:

- `equipment_material_transfer_preview(jsonb)`
- `equipment_material_transfer_post(jsonb)`

Changing any business input invalidates the preview and generates a new request key only before a post attempt. Retrying an unchanged submission reuses the same request key.

Preview shows:

- source balance before/after
- destination balance before/after
- destination capacity/working limit
- allocation availability
- equipment eligibility
- blockers

### 9.4 Reversal

Continue using `equipment_material_movement_reverse(uuid, jsonb)` for movements created by the equipment transfer schema. Reversal is a compensating posted movement; it does not edit or delete the original movement.

## 10. Allocation Workflow

Allocation remains a planned claim and does not move material.

From a selected stock row, allow:

- create `next_step` allocation
- create `cross_batch` allocation
- inspect active and logically expired allocations
- release an allocation with a required reason

The dialog must show `available_for_new_request`, not only on-hand quantity.

Selecting a target batch should list only live batches. `next_step` requires a valid target step. When a material plan can be identified, save `target_material_plan_id` so `工程実行` can prioritize the allocation for the correct row.

## 11. Equipment Material Disposal

### 11.1 Business Meaning

Disposal is a terminal physical issue from one equipment-held position to no destination. It is not a transfer and must not be implemented as a direct inventory update.

### 11.2 New Public RPCs

Proposed additive functions:

```sql
public.equipment_material_dispose_preview(jsonb) returns jsonb
public.equipment_material_dispose_post(jsonb) returns jsonb
```

Both functions:

- are `security definer`
- derive tenant server-side
- use explicit search paths
- deny anonymous access
- start at stored-function version 1
- preserve the current equipment-material administrative permission boundary in the first release

### 11.3 Request Contract

```json
{
  "request_key": "stable-client-command-key",
  "source_lot_id": "uuid",
  "source_site_id": "uuid",
  "source_equipment_id": "uuid",
  "qty": 25,
  "uom_id": "uuid",
  "movement_at": "2026-07-14T10:30:00+09:00",
  "reason_code": "quality_failure",
  "reason": "Off-spec material",
  "notes": null
}
```

Post additionally requires:

```json
{
  "expected_plan_hash": "preview-plan-hash"
}
```

Required fields:

- request key for post
- exact source identity
- positive quantity
- matching UOM
- movement timestamp
- reason code
- human-readable reason

### 11.4 Preview Response

```json
{
  "can_post": true,
  "plan_hash": "...",
  "request_payload_hash": "...",
  "source": {
    "lot_id": "...",
    "site_id": "...",
    "equipment_id": "...",
    "uom_id": "...",
    "on_hand_qty": 100,
    "reserved_qty": 20,
    "available_qty": 80,
    "dispose_qty": 25,
    "after_qty": 75,
    "lot_qty_before": 100,
    "lot_qty_after": 75
  },
  "blockers": []
}
```

### 11.5 Validation

Preview and post validate:

- tenant owns the lot, site, equipment, and position
- lot is active and usable
- equipment belongs to the source site
- UOM matches the exact position UOM
- quantity is positive
- quantity has at most six fractional digits
- quantity does not exceed unreserved available quantity
- lot-wide `lot.qty` is not less than the disposal quantity
- movement timestamp satisfies lot chronology
- reason code is from the supported disposal vocabulary
- equipment state permits the requested command
- the selected position still exists and is positive

Full disposal is represented by `qty = available_qty` only when no reserved quantity remains. A stock row with reservations cannot be fully disposed until the reservations are consumed or released.

### 11.6 Concurrency And Locks

Post uses the same coordinated lock order as equipment-material transfer and consumption:

1. shared equipment operation lock
2. lot lock
3. exact equipment-position lock
4. allocation rows as required by the availability check

After locking, recompute the plan and reject a stale `expected_plan_hash`.

### 11.7 Posted Records

Post creates:

- one `inv_movements` header
  - `doc_type = 'waste'`
  - `status = 'posted'`
  - `src_site_id = source site`
  - no destination site
- one `inv_movement_lines` row
  - exact material and lot
  - `batch_id = null` so equipment disposal remains outside the produced-beer liquor-tax report source
  - the producing batch UUID, when present, is retained as `meta.source_batch_id`
  - `src_equipment_id = source equipment`
  - `dst_equipment_id = null`
  - disposed quantity and UOM
- one `lot_edge`
  - `edge_type = 'CONSUME'`
  - `from_lot_id = source lot`
  - `to_lot_id = null`

Within the same transaction and while the lot row is locked, post then updates the lot-wide remaining quantity exactly once:

```text
new_lot_qty = round(current_lot_qty - dispose_qty, 6)
```

The command must reject the request before posting when `current_lot_qty < dispose_qty`. After the movement and `CONSUME` edge are inserted:

- set `lot.qty = new_lot_qty`
- keep `lot.status = 'active'` when `new_lot_qty > 0`
- set `lot.status = 'consumed'` when `new_lot_qty = 0`
- set `lot.updated_at = now()`
- run the existing non-negative lot assertion

Recommended movement metadata:

```json
{
  "schema_code": "equipment_material_disposal_v1",
  "intent": "dispose",
  "request_key": "...",
  "request_payload_hash": "...",
  "reason_code": "quality_failure",
  "source": "equipment_material_dispose_post"
}
```

Recommended line metadata:

```json
{
  "schema_code": "equipment_material_disposal_line_v1",
  "allocation_effect": "none",
  "source_equipment_id": "..."
}
```

After the lot update, refresh the normal inventory projection. The projection refresh derives every remaining site/equipment position from posted movement lines; it does not replace the required `lot.qty` update. Do not create a disposal balance table.

### 11.8 Lot Status

`lot.qty` is the lot-wide remaining-quantity mirror. Disposal subtracts only the posted disposal quantity from that lot-wide value; it must never replace `lot.qty` with the selected equipment-position remainder.

- partial disposal: `lot.qty` remains positive and `lot.status` remains `active`
- final disposal of the last lot-wide quantity: `lot.qty = 0` and `lot.status = 'consumed'`
- `disposed` is not a canonical `lot.status` value and must not be written there
- disposal classification remains on the movement metadata; a domain-specific quality marker may use `lot.meta` only when separately required
- post-command validation must reconcile the movement delta, lot-wide decrement, and refreshed equipment-position balance

### 11.9 Idempotency

Generate a deterministic document number from tenant, command type, and request key. A repeated request key:

- returns the original result for an identical normalized payload
- fails when reused with a different payload

### 11.10 Correction Policy

Do not allow a normal user to edit or delete a posted disposal.

The first release does not expose one-click disposal reversal. A future audited `equipment_material_disposal_correct` command may create a compensating receipt only after validating:

- explicit elevated permission
- original disposal is not already corrected
- lot and equipment are still valid
- chronology remains valid
- destination capacity and different-lot occupancy permit return
- required correction reason is supplied

Until that command exists, the UI labels disposal as final and requires confirmation.

### 11.11 Failed Equipment

Ordinary disposal follows normal serviceable-equipment rules. Material stranded in `out_of_service` equipment must use the separately designed elevated outbound-only evacuation/disposal path. Do not temporarily mark failed equipment serviceable merely to remove stock.

## 12. 工程実行 Unified Stock-Source Picker

### 12.1 User Entry

Each material-actual row has one primary action:

```text
在庫から選択
```

The current independent source selectors may remain temporarily for compatibility, but the picker becomes the normal workflow.

### 12.2 Picker Tabs

- `すべて`
- `拠点在庫`
- `設備内在庫`
- `この工程に引当済み`, shown when matching allocations exist

### 12.3 Filters

Pre-filter from the material plan and row context:

- current batch step
- current material plan
- concrete `material_id` when defined
- otherwise planned `material_type_id`
- resolved source/manufacturing site
- compatible UOM
- positive stock

User filters:

- site
- equipment
- material/lot keyword
- available-only

### 12.4 Columns

- source kind: site inventory or equipment
- site
- equipment code/name when present
- material code/name
- lot number
- producing batch when present
- on hand
- allocated
- candidate kind: unallocated or allocation
- maximum selectable quantity for this candidate
- UOM
- matching allocation
- eligibility/status

### 12.5 Selection Result

Selecting one row returns an atomic selection object:

```json
{
  "candidate_key": "allocation:uuid",
  "candidate_kind": "allocation",
  "source_kind": "equipment",
  "material_id": "uuid",
  "lot_id": "uuid",
  "source_site_id": "uuid",
  "source_equipment_id": "uuid",
  "uom_id": "uuid",
  "allocation_id": "uuid",
  "unallocated_available_qty": 80,
  "allocation_remaining_qty": 20,
  "max_selectable_qty": 20,
  "suggested_qty": 20
}
```

For site inventory:

```json
{
  "candidate_key": "unallocated:lot:site:uom",
  "candidate_kind": "unallocated",
  "source_kind": "site",
  "material_id": "uuid",
  "lot_id": "uuid",
  "source_site_id": "uuid",
  "source_equipment_id": null,
  "uom_id": "uuid",
  "allocation_id": null,
  "max_selectable_qty": 250
}
```

One physical equipment position may produce several selectable candidates:

- at most one unallocated candidate using unreserved availability
- one candidate for each effective allocation that validly targets the current batch/step/material plan

The UI applies all returned identity fields together. It must not preserve a lot, equipment, site, or allocation from a previous selection when that field is absent from the new result.

After selection, the UI sets or verifies the step source site. All existing material-actual rows must use the same `source_site_id`; candidates from another site are disabled until incompatible rows are cleared.

### 12.6 Allocation Priority

Matching allocations are ordered first when they target:

1. current material plan
2. current batch step
3. current batch

Selecting an allocation fills the exact lot, site, equipment and UOM recorded by that allocation. The suggested quantity may default to the smaller of:

- remaining planned quantity
- allocation remaining quantity

The operator may edit quantity subject to backend validation.

An allocation candidate may consume no more than its own `allocation_remaining_qty`. An unallocated candidate may consume no more than the position's unreserved availability. Do not add those two limits in one actual row. If the operation needs both, create two actual rows: one linked to the allocation and one with `allocation_id = null`.

### 12.7 Row Presentation After Selection

Keep the main table compact. Show a one-line source summary such as:

```text
設備: FV-01 · Lot: WORT-20260714-01 · 引当 EMA-20260714-000001 · 使用可能: 20 L
```

or:

```text
拠点在庫: Tokyo Brewery · Lot: MALT-20260701-03 · 未引当 · 使用可能: 250 kg
```

Advanced details retain:

- consumed timestamp
- allocation detail
- equipment assignment context
- notes/reason

Do not require the operator to select source equipment separately after choosing a stock row.

## 13. Proposed Process-Step Source Read API

### 13.1 Function

Proposed additive read function:

```sql
public.batch_step_material_source_get(
  p_batch_step_id uuid,
  p_filter jsonb default '{}'::jsonb
) returns jsonb
```

Start at stored-function version 1.

### 13.2 Why A Task-Specific Read Model

The picker needs to combine:

- plan material/type eligibility
- exact site and equipment balances
- equipment allocation availability
- allocations targeting the current step/plan
- equipment lifecycle eligibility
- UOM compatibility
- user-readable disabled reasons

Keeping this logic only in Vue risks divergence from save and backflush validation.

### 13.3 Filter Contract

```json
{
  "material_plan_id": "uuid-or-null",
  "material_id": "uuid-or-null",
  "material_type_id": "uuid-or-null",
  "site_id": "uuid-or-null",
  "equipment_id": "uuid-or-null",
  "source_kind": "all|site|equipment|allocated",
  "keyword": "text-or-null",
  "include_ineligible": false,
  "limit": 100,
  "offset": 0
}
```

The backend derives batch and tenant from `p_batch_step_id`; the client does not submit tenant or target batch as authority. `material_plan_id`, material/type, and site filters may only narrow server-derived eligible sources:

- `material_plan_id` must belong to `p_batch_step_id`
- material and material-type filters cannot widen the released step requirements
- `site_id` must match the already established step source site when saved actual rows exist
- when no source site is established, the first selected candidate establishes it for the submitted row set

### 13.4 Response Contract

```json
{
  "rows": [
    {
      "candidate_key": "allocation:uuid",
      "candidate_kind": "allocation",
      "source_kind": "equipment",
      "material_id": "uuid",
      "material_code": "WORT",
      "material_name": "Wort",
      "material_type_id": "uuid",
      "lot_id": "uuid",
      "lot_no": "WORT-20260714-01",
      "site_id": "uuid",
      "site_name": "Tokyo Brewery",
      "equipment_id": "uuid",
      "equipment_code": "FV-01",
      "equipment_name_i18n": {},
      "uom_id": "uuid",
      "uom_code": "L",
      "on_hand_qty": 100,
      "reserved_qty": 20,
      "unallocated_available_qty": 80,
      "allocation_id": "uuid",
      "allocation_code": "EMA-20260714-000001",
      "allocation_remaining_qty": 20,
      "max_selectable_qty": 20,
      "eligible": true,
      "disabled_reasons": []
    }
  ],
  "total": 1,
  "limit": 100,
  "offset": 0
}
```

### 13.5 Availability Semantics

For site inventory:

- `reserved_qty = 0` unless a future site-allocation model explicitly adds reservations
- emit one `unallocated` candidate
- `unallocated_available_qty = on_hand_qty`
- `max_selectable_qty = on_hand_qty`

For equipment inventory:

- calculate `unallocated_available_qty = on_hand_qty - all effective allocation remaining quantities`
- emit an `unallocated` candidate only when `unallocated_available_qty > 0`; its `allocation_id` is null and `max_selectable_qty = unallocated_available_qty`
- emit one `allocation` candidate for every effective allocation that targets the current batch/step/material plan; its `max_selectable_qty = allocation_remaining_qty`
- do not aggregate multiple matching allocations into one candidate
- do not add unallocated availability to an allocation candidate's maximum
- candidates with different allocation IDs remain separate even when they share the same physical position

This candidate model matches the existing decrease contract: one material-actual row consumes either unallocated stock or one named allocation.

### 13.6 Disabled Reasons

When `include_ineligible = true`, return candidates with stable reason codes, for example:

- `material_mismatch`
- `material_type_mismatch`
- `uom_mismatch`
- `equipment_unavailable`
- `equipment_wrong_site`
- `lot_inactive`
- `no_available_qty`
- `reserved_for_other_target`
- `allocation_target_mismatch`

The UI localizes these codes. The backend remains authoritative.

## 14. Existing Process Write Contracts

Keep existing writes where feasible:

- `batch_step_save_material_actuals`
- `batch_step_complete_backflush_release`

The selected actual row continues to carry:

```json
{
  "material_id": "uuid",
  "lot_id": "uuid",
  "uom_id": "uuid",
  "source_site_id": "uuid",
  "source_equipment_id": "uuid-or-null",
  "allocation_id": "uuid-or-null",
  "planned_plan_id": "uuid-or-null",
  "actual_qty": 25
}
```

`source_site_id` is explicit on every submitted actual row and is copied into the saved snapshot. All rows in one save must contain the same source site. The backend may still derive the value from batch/equipment context for compatible legacy callers, but the new picker always submits the selected site.

Backflush retains one header-level source site. It must equal the common `source_site_id` saved on the material actuals. Multi-site rows remain invalid in the first release.

Save and completion revalidate:

- row version
- batch/step state
- material and plan compatibility
- exact lot/material ownership
- exact site/equipment position
- UOM
- equipment eligibility
- available unreserved quantity
- selected allocation source and target match
- quantity linked to an allocation does not exceed that allocation's own remaining quantity
- unallocated quantity does not exceed unreserved availability
- timestamp chronology

If validation behavior changes, increment stored-function versions according to the durable versioning rules.

## 15. Quantity And UOM Rules

- Never sum incompatible UOMs.
- The selected row uses the exact source-position UOM.
- A material plan or picker request may match a different source-position UOM only when both UOM rows have the same non-null dimension and base code and both have positive multiplicative `base_factor` values. Affine or incomplete conversions remain incompatible.
- Suggested planned quantity is converted into the source-position UOM as `planned_qty * planned_base_factor / source_base_factor` and rounded to six decimals; the saved actual continues to use the exact source-position UOM.
- Disposal accepts at most six fractional digits. The validated canonical quantity is used unchanged by request hashing, preview, movement line, lot edge, lot mirror, and inventory projection.
- No implicit conversion is performed during disposal or first-release transfer.
- Equipment tank capacity is evaluated through the existing canonical mL conversion boundary.
- Unit/package volume is displayed in mL where appropriate.
- Aggregate equipment volume is displayed in L with the unit label.
- Persist numeric quantities without formatting separators.
- Display values may be rounded for readability, but validation and posting use server numeric values.

## 16. Date And Timestamp Rules

- Movement and disposal time are operational `timestamptz` instants.
- User-entered datetime is interpreted as `Asia/Tokyo`.
- UI uses the shared JST date-time helpers.
- History displays movement timestamps in JST.
- Date-only history filters are converted to JST start instants and exclusive next-day end instants.
- Backend filters use `movement_at >= start_at` and `movement_at < end_at`.
- Browser timezone must not change disposal or transfer chronology.

## 17. Permissions

### 17.1 Read

Authenticated tenant users may read:

- equipment-material stock
- equipment-material movement history
- eligible process material sources
- allocations visible to their tenant

### 17.2 Write

First release preserves current boundaries:

- normal step actual save and backflush: authenticated tenant user
- equipment allocation create/release: tenant admin
- equipment transfer/reversal: tenant admin
- equipment disposal: tenant admin

The UI hides or disables actions based on current permission for usability, but backend RPC authorization is authoritative.

### 17.3 Future Capability Model

A later role/capability design may introduce:

- `equipment.material.move`
- `equipment.material.allocate`
- `equipment.material.dispose`
- `equipment.material.correct`

Do not replace tenant-admin checks with UI-only controls.

## 18. Audit And Observability

Every write command records:

- tenant derived server-side
- authenticated actor
- movement timestamp
- server creation timestamp
- reason and optional notes
- command source
- request key
- normalized request payload hash
- schema code and intent
- original movement linkage for reversal/correction

Recommended operational metrics:

- equipment positions with negative availability
- failed transfer/disposal preview blockers by code
- stale preview rejection count
- duplicate request reuse count
- material actual save rejected after picker selection
- equipment positions with incompatible multiple positive lots
- equipment lifecycle changes blocked by positive material

## 19. Error Contract

New disposal errors use a dedicated stable prefix, for example `EMD`:

- `EMD001`: payload must be an object
- `EMD002`: source identity is required
- `EMD003`: quantity must be positive
- `EMD004`: movement time and reason are required
- `EMD005`: source position not found
- `EMD006`: source equipment/site mismatch
- `EMD007`: UOM mismatch
- `EMD008`: quantity exceeds available unreserved stock
- `EMD009`: equipment state blocks ordinary disposal
- `EMD010`: lot chronology violation
- `EMD011`: request key already used with another payload
- `EMD012`: preview is stale
- `EMD013`: preview contains blockers

Final numeric assignments must be checked against the central stored-function error catalog before implementation. Add all production errors to that catalog and localize user-facing messages.

## 20. Frontend State And Request Safety

- Keep one stable request key while retrying an unchanged form.
- Generate a new request key when a business input changes before posting.
- Disable duplicate submit while a request is in flight.
- Invalidate transfer/disposal preview when any relevant input changes.
- Refresh stock and movement history after a successful post.
- Preserve filters and selected tab in URL query parameters.
- Clear selected row only when it no longer exists after refresh.
- Show empty, loading, error, and success states independently per tab/dialog.
- Use full-screen dialogs/sheets on narrow mobile screens.

## 21. Compatibility

### 21.1 Existing Equipment APIs

Do not change current transfer/allocation signatures for the page merge. Existing callers continue to work.

### 21.2 Existing Produced-Beer Movement

The existing `移入出登録` remains site-level only:

- its candidates have `equipment_id is null`
- it must not show equipment movement or disposal records as normal product-movement rows
- equipment stock must first move to site stock before entering that workflow

Equipment disposal never delegates to `product_move`.

### 21.3 Existing Process Actuals

Existing saved rows without source equipment remain valid site-stock actuals. No data migration is required for the picker.

### 21.4 Existing URLs

Old inventory and movement URLs remain navigable through redirects for at least one release cycle.

## 22. Data Model Changes

No new table is required for the requested first release.

Retain:

- movement tables for physical truth
- inventory projection
- lot and genealogy
- equipment allocation table
- current step plan/actual tables

The proposed changes are:

- new disposal preview/post functions
- new process source read function
- optional read-model filter/response additions
- UI consolidation and route compatibility

Do not store `available_qty` as a new authoritative column.

## 23. Site Inventory To Equipment Loading

The current equipment transfer API requires an equipment-held source and supports:

- equipment -> equipment
- equipment -> site

Manual site -> equipment loading is not required to merge the two current pages and is excluded from the first release.

If later required, design it explicitly as another direction where at least one endpoint is equipment. It must add:

- site-position source locking
- destination equipment lifecycle/capacity validation
- different-lot occupancy validation
- allocation semantics for the site source, if site allocation is later introduced
- movement schema/version compatibility
- tests preventing accidental access to current produced-beer movement behavior

Do not make `source_equipment_id` nullable in the current transfer command without this separate review.

## 24. Implementation Phases

### Phase A: UI Consolidation

- add canonical unified route and page shell
- extract/reuse stock, history, transfer, allocation and reversal components
- add old-route redirects
- consolidate sidebar entry
- preserve all current APIs and permissions

Risk: low; no inventory behavior change.

### Phase B: 工程実行 Source Picker

- add `batch_step_material_source_get`
- add the unified picker dialog
- atomically fill source identity fields
- prioritize allocations targeting the current plan/step
- preserve current material-actual save/backflush commands

Risk: medium; read-model and UX change with existing write validation.

### Phase C: Equipment Disposal

- add preview/post disposal functions
- add dispose dialog and history intent
- add audit metadata and projection refresh
- add SQL concurrency/idempotency/tenant tests

Risk: high; new physical inventory command.

### Phase D: Release Promotion

- run production-like fixtures
- review permission boundary
- remove development gates only after acceptance criteria pass
- retain old-route redirects through the compatibility window

### Optional Phase E: Site To Equipment Loading

- separately design and implement site -> equipment transfer
- do not combine it with Phase C unless explicitly approved

## 25. Expected Affected Files During Implementation

Exact names may follow current project conventions, but expected areas are:

### Specifications And Documentation

- `specs/current-task.md`
- this grand design
- `docs/UI/equipment-material-inventory-and-movements.md`
- `docs/UI/batch_step_execution.md`
- `docs/db/function/public.equipment-material-management.md`
- new disposal/source-read function documentation
- stored-function error catalog

### Frontend

- tenant routes
- sidebar navigation
- unified equipment-material page
- extracted stock/history/dialog components
- `BatchStepExecution.vue`
- shared source-picker component
- Japanese and English locale files
- RPC error mappings

### Database

- equipment-material read models
- equipment-material command functions
- optional dedicated source-read SQL file or the existing read-model file
- equipment-material SQL contract test
- tenant-user authorization contract where affected

No table DDL is expected for the first release.

## 26. Validation Strategy

### 26.1 Static And Build Validation

- frontend type-check
- focused ESLint for changed Vue/TypeScript files
- production frontend build
- locale JSON parse and missing-key scan
- SQL deploy safety dry-run
- `git diff --check`

### 26.2 Unified Page UI Tests

- stock and history tabs share filters correctly
- old routes redirect with preserved query context
- selecting a stock row opens transfer/allocation/disposal with the exact position
- successful post refreshes stock and history
- permissions hide or disable unavailable actions
- mobile dialogs remain usable

### 26.3 Source Picker Tests

- site inventory returns `source_equipment_id = null`
- equipment inventory returns exact equipment
- planned material/type filtering is correct
- incompatible material, UOM, lot, equipment, and site candidates are blocked
- one unallocated candidate uses only unreserved availability
- every matching current-step allocation is returned as a separate candidate
- an allocation candidate cannot consume more than its own remaining quantity
- allocated and unallocated quantities are consumed through separate material-actual rows
- changing source clears a stale allocation
- every submitted material-actual row carries `source_site_id`
- candidates from a second site are blocked while rows from the first source site remain
- material-actual save and backflush reject mixed source sites
- multiple positions create multiple actual rows
- concurrent stock change is rejected by save/backflush revalidation
- cross-tenant step, lot, equipment and allocation identifiers are hidden/rejected

### 26.4 Disposal SQL Contract

Run inside a rollback-only transaction and cover:

- partial disposal
- disposal of all unreserved stock
- rejection above available quantity
- disposal of unreserved quantity while another quantity remains reserved
- rejection when disposal quantity would encroach on reserved stock
- rejection for wrong UOM
- rejection for wrong tenant/site/equipment/lot combination
- rejection for invalid equipment lifecycle state
- JST movement timestamp preservation
- lot chronology rejection
- movement header/line and `CONSUME` lot edge creation
- lot-wide `lot.qty` is decremented exactly once by the disposed quantity
- partial disposal keeps canonical `lot.status = 'active'`
- final lot-wide disposal sets canonical `lot.status = 'consumed'`
- disposal never writes `lot.status = 'disposed'`
- projection refresh
- lot remains active when other positions remain
- final lot status when all positions are exhausted
- identical request retry returns the original movement
- request-key payload mismatch rejection
- stale preview rejection
- concurrent disposal/transfer/consumption serialization
- anonymous denial and expected authenticated/admin grants

### 26.5 Regression Tests

- current equipment transfer and reversal contracts
- allocation create/release/consume behavior
- batch material actual save and backflush
- process output to equipment
- raw-material disposal continues rejecting equipment-held stock
- site-level produced-beer movement continues excluding equipment positions and equipment disposal records
- equipment lifecycle remains blocked by positive material/allocation where required

## 27. Acceptance Criteria

The design is implemented successfully when:

- users use one canonical page for equipment stock and movement history
- existing inventory and movement URLs remain compatible
- a stock row can start transfer, allocation, history, and disposal actions
- disposal posts a ledger movement and never directly mutates the balance projection
- disposal cannot consume reserved or unavailable quantity
- `工程実行` can select site or equipment stock through one picker
- selecting a source fills material, lot, site/equipment, UOM and allocation consistently
- every actual row explicitly carries the common step `source_site_id`
- unallocated stock and each matching allocation are separate selectable candidates
- one actual row never combines an allocation with unallocated availability
- save/backflush revalidates the source under lock
- multiple sources are represented as multiple actual rows
- no new physical balance table is introduced
- current produced-beer movement behavior remains isolated
- tenant, permission, idempotency, chronology, quantity, and concurrency tests pass

## 28. Final Decisions

- Merge the two equipment-material pages at the UI/navigation layer only.
- Name the consolidated feature `設備内材料管理` because it covers more than raw materials.
- Preserve existing inventory, movement, lot, allocation, transfer and reversal ownership.
- Add dedicated preview/post disposal commands using `waste` movement plus a `CONSUME` lot edge.
- Do not reuse generic raw-material disposal for an equipment position.
- Do not hide a two-step equipment-to-site-to-disposal workflow behind one UI action.
- Add one task-specific process source read model and keep existing material-actual/backflush writes.
- Use one exact source position per actual row.
- Emit one unallocated source candidate plus one candidate per matching allocation; never combine their selectable quantities in one actual row.
- Submit `source_site_id` on every picker-created actual row and preserve one source site per step in the first release.
- Equipment disposal decrements lot-wide `lot.qty` exactly once and uses only canonical `active` / `consumed` lot statuses.
- Equipment disposal uses one canonical six-decimal quantity across its hash and ledger writes and does not populate the tax-report-driving movement-line batch column.
- Source UOM matching permits only exact or multiplicatively compatible UOM definitions and returns the converted planned suggestion in the exact source-position UOM.
- Saved actual-row source site takes precedence when reopening a step; draft saves revalidate unreserved/allocation remaining quantity under the existing locks.
- The canonical workspace owns its common shell, caches tab children, and uses paged source search plus exact deep-link lookup.
- Preserve current administrative permissions for equipment movement/allocation/disposal in the first release.
- Keep site -> equipment manual loading outside the first release.
- Require phased implementation, rollback-only SQL contracts, and compatibility redirects before release promotion.

## 29. Implementation Record (2026-07-14)

- First-release application and SQL source is implemented under the scope recorded in `specs/current-task.md`.
- Canonical navigation, compatibility redirects, stock/history/transfer/allocation/disposal workspace actions, and the 工程実行 stock-source picker are present.
- Disposal preview/post and batch-step source-candidate functions are additive and introduce no table change.
- Frontend type-check, focused lint, locale parsing, and localtest build pass.
- Release promotion remains conditional on executing `DB/test/equipment_material_unified_management_contract.sql` against a database; the development environment used for implementation did not have a local PostgreSQL server running.
