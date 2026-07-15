# public.raw_material_inventory_dispose

## Purpose
- Dispose raw-material inventory for a lot through a posted `waste` movement.
- Keep lot quantity, movement line, lot edge, and inventory projection updates inside one backend transaction.

## Signature
```sql
public.raw_material_inventory_dispose(
  p_lot_id uuid,
  p_doc jsonb default '{}'::jsonb
) returns jsonb
```

## Inputs
- `p_lot_id`: lot to dispose.
- `p_doc.uom_id`: optional UOM value; defaults to the lot UOM and must match the lot UOM when supplied.
- `p_doc.qty`: optional disposal quantity.
- `p_doc.movement_at`: optional movement timestamp.
- `p_doc.doc_no`: optional document number.
- `p_doc.notes`: optional movement notes.

## Behavior
- Requires an authenticated tenant context via `public._assert_tenant()`.
- Locks the target lot.
- Takes the shared inventory-site transaction lock and rejects disposal while the source site has an active stocktake.
- Computes current lot/site balance from posted movement lines in the lot UOM.
- Rejects `p_doc.uom_id` values that differ from the lot UOM. This function does not perform UOM conversion.
- If `p_doc.qty` is absent, disposes the full current balance.
- If `p_doc.qty` is present, rejects non-positive quantities and quantities greater than the current balance.
- Inserts a posted `waste` movement, one movement line, and a `CONSUME` lot edge.
- Leaves the lot `active` when a positive quantity remains.
- Marks the lot `consumed` when the remaining quantity is zero.
- Refreshes the inventory projection from posted movements before returning.

## Returns
- `lot_id`
- `movement_id`
- `qty`
- `remaining_qty`

## Version
- `{"version":5}`; version 5 adds site stocktake serialization/freeze enforcement.
