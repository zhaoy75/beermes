# public.shubo_ledger_get

## Purpose
- Return `酒母受払管理表` ledger rows from posted movement-led inventory.
- Keep the starter ledger as a read model over generic inventory movements, not a separate authoritative table.
- Support both live wrapper-created rows and historical seed rows that follow the same metadata contract.

## Signature
```sql
public.shubo_ledger_get(
  p_filter jsonb default '{}'::jsonb
) returns jsonb
```

## Filters
- `material_id`: optional starter material UUID.
- `lot_id`: optional lot UUID.
- `site_id`: optional site UUID.
- `start_date`: optional JST business date, inclusive, `YYYY-MM-DD`.
- `end_date`: optional JST business date, inclusive, `YYYY-MM-DD`.

## Behavior
- Requires an authenticated tenant context via `public._assert_tenant()`.
- Calls `public.inventory_movement_ledger_get(jsonb)` with `material_type_root_code = SHUBO`.
- Derives `shubo_intent` from `movement_meta.movement_intent` when present.
- When `movement_intent` is absent, derives starter intent from generic movement context:
  - `production_issue` + `source = batch_step_backflush` => `SHUBO_PITCH`
  - `production_receipt` + `source = batch_step_intermediate_receipt` => `SHUBO_CREATE` or `SHUBO_HARVEST` when metadata specifies output intent
  - `waste` => `SHUBO_DISPOSE`
  - `adjustment` receipt => `SHUBO_RECEIVE`
- Uses `inv_movement_lines.lot_id` through the generic ledger function; legacy `meta.lot_id` fallback is handled there.
- Returns receipt and issue ledger fields from line metadata when present.
- `balance_after_l` is derived from posted movement rows and should not trust imported `ledger_balance_after_l` except for seed comparison fields.

## Returns
- JSON object with `rows`.
- Each row includes generic movement fields plus:
  - `shubo_intent`
  - `receipt_source`
  - `receipt_generation`
  - `receipt_container`
  - `issue_destination`
  - `issue_batch_code`
  - `balance_after_l`
  - `ledger_note`

## Version
- `{"version":1}`
