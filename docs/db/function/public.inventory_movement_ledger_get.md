# public.inventory_movement_ledger_get

## Purpose
- Return posted inventory movement ledger rows from the movement-led inventory model.
- Centralize receipt/issue classification, running balance, and JST business-date derivation.
- Provide the generic ledger base for later material-specific reports such as `酒母受払管理表`.

## Signature
```sql
public.inventory_movement_ledger_get(
  p_filter jsonb default '{}'::jsonb
) returns jsonb
```

## Filters
- `material_type_root_code`: optional material type root code.
- `material_type_id`: optional material type subtree root UUID.
- `material_id`: optional material UUID.
- `lot_id`: optional lot UUID.
- `site_id`: optional site UUID.
- `start_date`: optional JST business date, inclusive, `YYYY-MM-DD`.
- `end_date`: optional JST business date, inclusive, `YYYY-MM-DD`.

## Behavior
- Requires an authenticated tenant context via `public._assert_tenant()`.
- Reads posted movements plus void originals that identify an existing posted reversal. This retains the original/inverse pair; unrelated void movements remain excluded.
- Resolves source and destination lot identity independently from `meta.src_lot_id` / `meta.dst_lot_id`, with canonical line/legacy metadata fallback.
- Emits separate `source` and `destination` rows when one movement line transforms lot identity, including same-site filling and rollback.
- Honors `meta.inventory_direction = source_only|destination_only` for one-sided movements.
- Legacy `LOSS`, `FILLING_LOSS_ROLLBACK`, product rollback IDs, and `lot_edge` lineage are normalized to the same two-sided model.
- Derives `business_date` with `(movement_at AT TIME ZONE 'Asia/Tokyo')::date`.
- Date filters use JST day bounds with an exclusive upper bound.
- Computes `receipt_qty`, `issue_qty`, `signed_qty`, and material/UOM-level `balance_after`.
- `inventory_side` identifies which side produced the row. Source and destination rows net to zero for a same-material global transfer; site/lot/equipment filters retain only the matching side.

## Returns
- JSON object with `rows`.
- Each row includes movement, line, lot, material, source/destination site, quantity, UOM, metadata, and balance fields.

## Version
- `{"version":4}`
