# public.shubo_dispose

## Purpose
- Dispose full or partial `SHUBO` stock in L.
- Reuse the generic raw-material inventory disposal function for stock integrity.
- Add starter-specific metadata needed by `酒母受払管理表`.

## Signature
```sql
public.shubo_dispose(
  p_doc jsonb
) returns jsonb
```

## Inputs
- `p_doc.lot_id`: required source lot.
- `p_doc.uom_id`: optional; defaults to lot UOM and must be code `L`.
- `p_doc.qty`: required disposal quantity.
- `p_doc.movement_at`: required disposal timestamp.
- `p_doc.doc_no`: optional document number.
- `p_doc.notes`: optional note.
- `p_doc.reason`: required disposal reason.
- Ledger metadata:
  - `ledger_issue_destination`
  - `ledger_issue_batch_code`
  - `ledger_note`

## Behavior
- Requires tenant-admin authority via `public._assert_tenant_admin()`.
- Validates the lot material belongs to the active `SHUBO` material-type subtree.
- Validates the effective UOM code is `L`.
- Validates `movement_at`, `qty`, and `reason` are present.
- Calls `public.raw_material_inventory_dispose(uuid, jsonb)` for full or partial disposal.
- In the same transaction, enriches:
  - `public.lot.meta`
  - `public.inv_movements.meta`
  - `public.inv_movement_lines.meta`
- Movement metadata must include:
  - `source = shubo_dispose`
  - `movement_intent = SHUBO_DISPOSE`
- Movement-line metadata should include issue ledger fields such as:
  - `ledger_issue_destination`
  - `ledger_issue_batch_code`
  - `ledger_balance_after_l`
  - `ledger_note`
- If the delegated disposal consumes the full remaining balance, `lot.meta.quality_status` should become `disposed`.
- If the delegated disposal is partial, the lot remains active and `quality_status` is preserved unless explicitly supplied.

## Returns
- `lot_id`
- `movement_id`
- `qty`
- `remaining_qty`

## Version
- `{"version":1}`
