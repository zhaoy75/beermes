# `public.product_filling_rollback(p_doc jsonb) returns uuid`

## Purpose
Rollback a previously posted filling movement by posting a compensating adjustment movement, merging filled child lots back into the source lot, reversing lot/inventory balances, and voiding the original filling movement.

## Business Meaning
- Rollback is compensation, not physical delete.
- The original filling movement becomes `status = 'void'`.
- Filled child lot quantities are decremented and voided when fully reversed.
- Source lot quantity and inventory are restored.

## Input Contract (`p_doc`)
Required fields:
- `doc_no` text
- `filling_movement_id` uuid

Optional fields:
- `movement_at` timestamptz, defaults to `now()`
- `reason` text
- `notes` text
- `meta` jsonb

Optional idempotency:
- `meta.idempotency_key` text

## Validation
- Tenant exists via `public._assert_tenant()`.
- Target movement exists, is tenant-visible, and `status = posted`.
- Target movement has `meta.movement_intent = 'PACKAGE_FILL'`.
- Target movement is not already reversed.
- Target movement must have exactly one source lot in its split edges.
- Filled child lots must have no downstream non-void usage.
- Filled child lots and inventory must have enough quantity to subtract.
- `tax_report_mark_stale_for_movement(filling_movement_id, true)` runs before mutation:
  - draft report refs become `stale`
  - submitted/approved report refs are allowed only through this explicit rollback path
  - confirmed report snapshots remain immutable

## Transaction Behavior
1. Resolve tenant and normalize payload.
2. Lock target movement.
3. Normalize rollback `movement_at` so it is not before the target movement timestamp.
4. Run controlled tax-report stale handling for the target movement.
5. Resolve source lot and filled child lots.
6. Reject rollback when any filled child lot has downstream non-void usage.
7. Insert rollback adjustment movement with `movement_intent = PACKAGE_FILL_ROLLBACK`.
8. Insert rollback lines and merge edges from filled child lots back to source lot.
9. Decrement filled child lots and inventory.
10. Restore source lot and inventory.
11. Mark original filling movement `void` and set `meta.reversed_by_movement_id`.
12. Return rollback movement id.

## Batch Cancellation Integration
- Batch-level cancellation may call this RPC after downstream product movements are rolled back and before produce rollback.
- The batch orchestrator must:
  - pass deterministic idempotency keys
  - block if downstream live usage remains
  - write structured batch cancellation audit linking target movement id to rollback movement id

## Error Codes
- `PFR001`: missing rollback input
- `PFR002`: target filling movement not found
- `PFR003`: target movement is not eligible for rollback
- `PFR004`: required lot graph data is missing or inconsistent
- `PFR005`: rollback blocked by downstream movements
- `PFR006`: lot or inventory quantity is insufficient
- `PFR007`: duplicate rollback `doc_no`
