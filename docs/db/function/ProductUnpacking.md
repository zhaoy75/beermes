# `public.product_unpacking(p_doc jsonb) returns uuid`

## Purpose

Convert a packaged source lot into a recovered bulk lot, optionally recording process loss, while preserving inventory and lot traceability.

## Required Input

- `src_site_id`, `dest_site_id`, `src_lot_id`, `target_batch_id`, and `uom_id` UUIDs.
- `qty > 0` and `loss_qty >= 0` with `qty > loss_qty`.
- Optional `doc_no`, `movement_at`, `tank_id`, `reason`, `notes`, and `meta.idempotency_key`.

## Lot Lineage

- The recovered lot stores `root_lot_id = coalesce(source.root_lot_id, source.id)` so it directly identifies the ultimate original lot.
- The immediate unpacking relationship remains a `lot_edge` from the packaged source lot to the recovered lot.
- Root identity does not replace `lot_edge` and does not change generated `lot_no` behavior.

## Transaction Behavior

1. Validate tenant, live source/target batches, sites, UOM, tank, quantities, and source inventory.
2. Lock the source lot and source inventory position.
3. Post a transfer movement and recovered movement line.
4. Create the recovered active lot at the destination with no package, the target batch, and the ultimate `root_lot_id`.
5. Write the split edge, decrement source inventory/lot quantity, and increment destination inventory.
6. Write a source-only loss line when `loss_qty > 0`.
7. Return the movement UUID; a repeated idempotency key returns its existing movement.

## Version

- `{"version":4}`
