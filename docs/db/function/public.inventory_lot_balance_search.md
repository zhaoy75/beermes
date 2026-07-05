# public.inventory_lot_balance_search

## Purpose
- Return current lot/site inventory balances from posted movement lines.
- Provide a server-side read model for inventory pages and future Excel exports.
- Keep `public.inv_inventory` as a projection, not the authoritative read source.

## Signature
```sql
public.inventory_lot_balance_search(
  p_filter jsonb default '{}'::jsonb
) returns jsonb
```

## Filters
- `material_type_root_code`: optional material type root code, such as `RAW_MATERIAL`.
- `material_type_id`: optional material type subtree root UUID.
- `material_id`: optional material UUID.
- `lot_id`: optional lot UUID.
- `site_id`: optional site UUID.
- `keyword`: optional material code/name or lot number search text.
- `include_zero`: optional boolean; defaults to `false`.

## Behavior
- Requires an authenticated tenant context via `public._assert_tenant()`.
- Resolves lot identity from `inv_movement_lines.lot_id` first.
- Falls back to `inv_movement_lines.meta.lot_id` for legacy/batch-step movement lines.
- Sums posted receipt deltas by destination site and issue deltas by source site.
- Groups balances by lot, site, and movement-line UOM.
- Returns only sites whose site type has `inventory_count_flg = true`, matching the `inv_inventory` projection rule.
- Returns positive balances by default.

## Returns
- JSON object with `rows`.
- Each row includes lot, material, material type, site, movement-line UOM, quantity, and lot metadata fields.

## Version
- `{"version":2}`
