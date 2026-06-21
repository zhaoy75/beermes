# public.batch_step_post_inventory_outputs

## Purpose
- Post batch-step intermediate output actuals as inventory receipt movements.
- Keep inventory movement creation server-side and tenant-checked.
- Avoid changing existing raw-material/backflush production functions.

## Signature
```sql
public.batch_step_post_inventory_outputs(
  p_batch_step_id uuid,
  p_rows jsonb default '[]'::jsonb
) returns jsonb
```

## Inputs
- `p_batch_step_id`: target `mes.batch_step.id`.
- `p_rows`: array of output rows from the step execution page. If empty, the function reads `mes.batch_step.actual_params.material_outputs`.

## Rules
- Server requires tenant-admin authority with `public._assert_tenant_admin()` and derives tenant server-side.
- Normal authenticated tenant users cannot post hidden intermediate-output inventory receipts directly.
- Batch must be live.
- Only rows with `output_type = 'intermediate'` and positive `actual_qty` are posted.
- Destination site is resolved from row `dest_site_id` or batch metadata site fields.
- Material must resolve to an existing active `mes.mst_material`; the function does not create material master data.
- UOM must resolve from row `uom_id` or `uom_code`.
- Posting is idempotent per batch step: if a posted movement already exists for `meta.source = batch_step_intermediate_receipt` and the same step, the existing movement is returned.

## Writes
- `public.inv_movements`
- `public.inv_movement_lines`
- `public.lot`
- `public.lot_edge`
- `public.inv_inventory` through the existing projection helper

## Non-Goals
- No correction or void behavior for posted intermediate receipts in this first slice.
- No automatic material-master creation.
