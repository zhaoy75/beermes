# `public.product_move_rollback(p_doc jsonb) returns uuid`

## Purpose
Rollback a previously posted `product_move` transaction by posting a compensating adjustment movement, reversing lot/inventory balances, and voiding the original movement.

## Business Meaning
- Rollback is compensation, not physical delete.
- `movement_save(status='void')` must not be used for `移入出登録` cancellation because it only changes the movement header.
- After successful rollback:
  - source lot quantity is restored
  - source inventory is restored except for `RETURN_FROM_CUSTOMER`
  - destination lot/inventory is reduced when the original move created a destination lot
  - original movement is marked `void`

## Tables Affected
- Write: `public.inv_movements` rollback adjustment header
- Write: `public.inv_movement_lines` rollback lines
- Update/insert: `public.inv_inventory`
- Update: `public.lot`
- Update: `public.inv_movements` original movement status/meta

## Input Contract (`p_doc`)
Required fields:
- `doc_no` text: rollback business document number
- `product_movement_id` uuid: target movement id created by `product_move`

Optional fields:
- `movement_at` timestamptz: requested rollback effective timestamp, defaults to `now()`
- `reason` text
- `notes` text
- `meta` jsonb
- `movement_id` uuid: accepted as a backward-compatible alias for `product_movement_id`

Optional idempotency:
- `meta.idempotency_key` text

## Validation
- Tenant exists via `public._assert_tenant()`.
- `doc_no` and target movement id are present.
- `inv_doc_type` supports `adjustment`.
- Target movement exists, is tenant-visible, and `status = posted`.
- Target movement is not already reversed.
- Rollback effective timestamp must not be before the target movement timestamp:
  - if the requested/default timestamp is earlier than the target movement timestamp, use the target movement timestamp.
  - do not use `9999/12/31` or another sentinel date.
  - the real cancellation operation time remains available from the rollback movement `created_at` and original movement `meta.voided_at`.
- Target movement must be a `product_move` movement, not produce, filling, unpacking, or rollback.
- Target movement must have at least one source `lot_edge`.
- `tax_report_mark_stale_for_movement(target, true)` must run before mutation for controlled rollback:
  - draft report refs become `stale`
  - submitted/approved report refs are allowed only through this explicit rollback path
  - confirmed report snapshots remain immutable and later amended-report generation compares against current live state
- Destination lots must not have downstream non-void movement usage.
- Destination lot must have enough quantity to subtract.
- Destination inventory handling follows the destination site's inventory policy:
  - when the destination site type maintains `inv_inventory`, an inventory row must exist with enough quantity and is decremented.
  - when the destination site type suppresses `inv_inventory`, rollback ignores destination inventory rows and only reverses the destination lot balance.

## Transaction Behavior
1. Lock the target movement.
2. Validate target movement status/type and run controlled tax-report stale handling.
3. Normalize rollback `movement_at` so it is not before the target movement timestamp.
4. Lock and validate source and destination lots/inventory.
5. Reject rollback when destination lots have downstream non-void use.
6. Insert a posted adjustment movement with `movement_intent = PRODUCT_MOVE_ROLLBACK`.
7. Insert rollback movement lines.
   - destination identity is the original source lot (`lot_id` / `meta.dst_lot_id`).
   - source identity is the original destination lot (`meta.src_lot_id`) when one exists.
   - consume-style reversals are destination-only receipts.
8. Do not insert rollback `lot_edge` rows:
   - rollback audit is stored on the adjustment movement lines.
   - adding incoming rollback edges to existing source lots would change `lot_effective_created_at` and break chronology checks.
9. Reverse inventory:
   - decrement destination inventory only when the destination site type maintains `inv_inventory`
   - ignore destination inventory for site types where the inventory trigger suppresses `inv_inventory`
   - restore source inventory except for `RETURN_FROM_CUSTOMER`
10. Reverse lot balances:
   - decrement destination lot
   - increment source lot and reactivate it when it was consumed
11. Mark the original movement `void` and set `meta.reversed_by_movement_id`.
   - movement-led readers retain this original because the named posted reversal exists; original and inverse therefore net to the same current balance as the projection updates.
12. Return rollback movement id.

## Batch Cancellation Integration
- Batch-level cancellation may call this RPC for rollback-supported product movements.
- The batch orchestrator must:
  - preview related movements first
  - pass deterministic idempotency keys
  - rely on this RPC's internal tax-report stale handling before target movement voiding
  - block unsupported related movement intents
  - write structured batch cancellation audit linking target movement id to rollback movement id

## Error Codes
- `PMR001`: missing rollback input
- `PMR002`: target product movement not found
- `PMR003`: target movement is not eligible for rollback
- `PMR004`: required lot graph data is missing or inconsistent
- `PMR005`: rollback blocked by downstream movements
- `PMR006`: destination/source lot or inventory quantity is insufficient
- `PMR007`: duplicate rollback `doc_no`
