# public.batch_step_save_material_actuals

## Purpose
- Add an additive server-side save path for material actual rows on a batch step.
- Replace direct client insert/update/delete for the gated batch-step execution page.

## Signature
```sql
public.batch_step_save_material_actuals(
  p_batch_step_id uuid,
  p_rows jsonb default '[]'::jsonb
) returns jsonb
```

## Inputs
- `p_batch_step_id`: target `mes.batch_step.id`.
- `p_rows`: array of material actual row objects.

## Row Fields
- `id`
- `material_id`
- `lot_id`
- `actual_qty`
- `uom_id`
- `consumed_at`
- `snapshot_json`
- `note`

## Security / Validation
- Require tenant-admin authority with `public._assert_tenant_admin()` and derive tenant server-side.
- Reject normal authenticated tenant users before reading or writing material actuals.
- Assert target step belongs to tenant.
- Assert parent batch is live with `public._assert_live_batch_for_write`.
- Reject material actual IDs that do not belong to the selected step.
- Validate material, lot, and UOM ownership.
- Validate lot/material/UOM consistency when a lot is selected.
- Validate consumed timestamp is not before lot effective creation timestamp.
- Validate `snapshot_json` is an object.

## Side Effects
- Deletes existing material actual rows omitted from `p_rows`.
- Updates existing rows that belong to the selected step.
- Inserts new rows for the selected step.
- Does not post inventory movements in this slice.

## Compatibility
- Additive function. Does not modify existing production inventory or backflush functions.
