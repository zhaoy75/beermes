# public.batch_step_save_material_actuals

## Purpose
- Add an additive server-side save path for material actual rows on a batch step.
- Replace direct client insert/update/delete for the gated batch-step execution page.

## Signature
```sql
public.batch_step_save_material_actuals(
  p_batch_step_id uuid,
  p_rows jsonb default '{}'::jsonb
) returns jsonb
```

## Inputs
- `p_batch_step_id`: target `mes.batch_step.id`.
- `p_rows.expected_row_version`: required optimistic version from `mes.batch_step.row_version`.
- `p_rows.rows`: array of material actual row objects.

## Row Fields
- `id`
- `material_id`
- `lot_id`
- `actual_qty`
- `uom_id`
- `consumed_at`
- `source_site_id`
- `source_equipment_id`
- `allocation_id`
- `planned_plan_id` (or `snapshot_json.plan_id` compatibility input)
- `consumption_outcome`: `used` for positive quantity or `no_use` for a planned zero result
- `no_use_reason`: required and nonblank for `no_use`
- `snapshot_json`
- `note`

## Security / Validation
- Allow authenticated tenant users and derive tenant server-side with `public._assert_tenant()`.
- Never accept a client-provided tenant id.
- Assert target step belongs to tenant.
- Resolve the parent batch, acquire its row lock through `public._assert_live_batch_for_write`, and then lock the step row in that fixed order.
- Read batch/step statuses only from the locked rows, so a concurrent finish/completion either commits first and is rejected here or waits until this save commits.
- Reject ordinary saves when the step is `completed`, `skipped`, or `cancelled`, or when the batch is `finished`; those changes require the atomic correction command.
- Reject stale or missing `expected_row_version` values before replacing rows.
- Reject material actual IDs that do not belong to the selected step.
- Validate material, lot, and UOM ownership.
- Validate lot/material/UOM consistency when a lot is selected.
- Validate consumed timestamp is not before lot effective creation timestamp.
- Validate `snapshot_json` is an object.
- Require all submitted actual rows to resolve to one common source site and preserve that site in each saved snapshot.
- For exact equipment positions, aggregate rows by lot/equipment/UOM/allocation and lock/revalidate the request through `_assert_equipment_material_decrease`.
- Unallocated equipment requests cannot exceed unreserved availability; allocation-linked requests cannot exceed that allocation's remaining quantity.
- Legacy equipment rows without an explicit lot are validated across active matching positions using unreserved availability before the replacement write is accepted.
- A resolved plan is stored in `batch_material_plan_id` and must match the same tenant, batch, compatible step/material, and UOM.
- A row without a plan is stored as explicitly unplanned, using its note or the command's durable default reason; planned and unplanned classifications are mutually exclusive.
- Positive actual quantity requires `consumption_outcome = 'used'` and no no-use reason.
- Zero is valid only for a typed planned row with `consumption_outcome = 'no_use'` and a nonblank reason.
- Material actuals with issue, reversal, or correction claims cannot be deleted or have inventory identity, quantity, UOM, material, plan, source, timestamp, outcome, or reason rewritten.

## Side Effects
- Deletes existing material actual rows omitted from `p_rows`.
- Updates existing rows that belong to the selected step.
- Inserts new rows for the selected step.
- Persists `snapshot_json.consumption_class` as `planned` or `unplanned` and mirrors the durable plan ID in `snapshot_json.plan_id` for compatibility readers.
- Persists the explicit consumption outcome and no-use reason in typed columns.
- Does not post inventory movements in this slice.
- Bumps and returns the parent step's authoritative `row_version`.

## Compatibility
- Additive function. Does not modify existing production inventory or backflush functions.
- Stored-function version 17 evaluates terminal status only after acquiring batch-then-step row locks. Version 16 rejects ordinary material-actual replacement on terminal steps and finished batches. Version 15 adds explicit used/no-use validation and durable outcome persistence. Version 14 added posted-actual immutability; version 13 introduced durable plan linkage/unplanned classification required by estimating inventory.
