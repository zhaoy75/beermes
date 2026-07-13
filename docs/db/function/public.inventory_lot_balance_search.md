# public.inventory_lot_balance_search

## Purpose
- Return current lot/site inventory balances from ledger-effective movement lines.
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
- `equipment_id`: optional source/destination equipment UUID.
- `keyword`: optional material code/name, current lot number, or root lot number search text.
- `include_zero`: optional boolean; defaults to `false`.

## Behavior
- Requires an authenticated tenant context via `public._assert_tenant()`.
- Resolves destination identity from `meta.dst_lot_id`, then `inv_movement_lines.lot_id`, then legacy `meta.lot_id`.
- Resolves source identity from `meta.src_lot_id`, then `inv_movement_lines.lot_id`, then legacy `meta.lot_id`.
- Honors `meta.inventory_direction = source_only|destination_only` for one-sided adjustments and losses.
- Falls back to `lot_edge` and legacy loss/rollback metadata when older lines predate canonical side fields.
- Includes a `void` original only when `meta.reversed_by_movement_id` identifies an existing posted reversal, so the original and compensating movement net correctly. Other void movements remain excluded.
- Sums posted receipt deltas by destination site and issue deltas by source site.
- Groups balances by lot, site, and movement-line UOM.
- Returns only sites whose site type has `inventory_count_flg = true`, matching the `inv_inventory` projection rule.
- Returns positive balances by default.

## Returns
- JSON object with `rows`.
- Each row includes lot, material, material type, site, movement-line UOM, quantity, and lot metadata fields.
- `root_lot_id` is nullable. `root_lot_no` is the referenced ultimate root lot number, or the current lot number when the row itself is a root/legacy-unassigned lot.

## Version
- `{"version":5}`

## Cutover Reconciliation
- `public.inventory_reconciliation_get(jsonb)` is tenant-admin-only and reports every quantity difference between `inv_inventory` projection positions and movement-derived positions.
- `public.inventory_cutover_assert_reconciled()` raises `INVRC409` while any mismatch remains.
- Preview/report functions are read-only. `inventory_reconciliation_execute(jsonb)` posts explicit audited adjustment movements after an exact hash review; it never rewrites historical movements or projection quantities.
