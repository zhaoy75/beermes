# public.shubo_receive

## Purpose
- Receive manual/opening `SHUBO` stock in L.
- Reuse the generic raw-material inventory create function for lot/movement insertion and projection refresh.
- Add starter-specific metadata needed by `酒母受払管理表`.

## Signature
```sql
public.shubo_receive(
  p_doc jsonb
) returns jsonb
```

## Inputs
- `p_doc.material_id`: required `mes.mst_material.id`; material type must be under `SHUBO`.
- `p_doc.site_id`: required destination inventory site.
- `p_doc.uom_id`: required; UOM code must be `L`.
- `p_doc.qty`: required positive numeric quantity in L.
- `p_doc.movement_at`: required receipt timestamp.
- `p_doc.reason`: required receipt reason.
- `p_doc.doc_no`: optional document number.
- `p_doc.lot_no`: optional lot number.
- `p_doc.notes`: optional note.
- `p_doc.lot_meta`: optional object; merged into `lot.meta`.
- Starter metadata fields may also be supplied at the top level or inside `lot_meta`:
  - `shubo_generation`: required
  - `source_kind`
  - `source_text`
  - `source_batch_id`
  - `source_batch_code`
  - `source_equipment_id`
  - `source_equipment_code`
  - `container_text`
  - `quality_status`
  - seed/source-row fields

## Behavior
- Requires tenant-admin authority via `public._assert_tenant_admin()`.
- Validates the material belongs to the active `SHUBO` material-type subtree.
- Validates the UOM code is `L`.
- Validates `movement_at`, `shubo_generation`, and `reason` are present.
- Validates the destination site type has `inventory_count_flg = true`.
- Calls `public.raw_material_inventory_create(jsonb)` for stock creation.
- Persists the required receipt reason to `public.inv_movements.reason` after the delegated create call.
- In the same transaction, enriches:
  - `public.lot.meta`
  - `public.inv_movements.meta`
  - `public.inv_movement_lines.meta`
- Movement metadata must include:
  - `source = shubo_receive`
  - `movement_intent = SHUBO_RECEIVE`
- Movement-line metadata should include receipt ledger fields such as:
  - `ledger_receipt_source`
  - `ledger_receipt_generation`
  - `ledger_receipt_container`
  - `ledger_note`

## Returns
- `lot_id`
- `movement_id`

## Version
- `{"version":1}`
