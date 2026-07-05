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
- Reads only posted `public.inv_movements`.
- Resolves lot identity from `inv_movement_lines.lot_id` first, then `inv_movement_lines.meta.lot_id`.
- Derives `business_date` with `(movement_at AT TIME ZONE 'Asia/Tokyo')::date`.
- Date filters use JST day bounds with an exclusive upper bound.
- Computes `receipt_qty`, `issue_qty`, `signed_qty`, and material/UOM-level `balance_after`.
- For global ledgers, site-to-site transfers net to zero. With `site_id`, transfers are shown as receipt or issue for that site.

## Returns
- JSON object with `rows`.
- Each row includes movement, line, lot, material, source/destination site, quantity, UOM, metadata, and balance fields.

## Version
- `{"version":2}`
