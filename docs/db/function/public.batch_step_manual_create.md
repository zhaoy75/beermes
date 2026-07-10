# public.batch_step_manual_create

## Purpose
- Create one append-only manual process step from the shared Recipe/Batch process-step definition page.
- Persist the complete definition before navigating to `工程実行` for actual-result entry.

## Signature
```sql
public.batch_step_manual_create(p_doc jsonb) returns jsonb
```

## Input
- `batch_id`: required live batch UUID.
- `step`: required process-step definition object.
- Supported step definition fields include main information, materials, equipment requirements, parameters, quality checks, and concrete trace templates.

## Behavior
- Requires tenant-admin/release-gated authority while batch execution maintenance remains development-gated.
- Locks and validates the target batch with `public._assert_live_batch_for_write`.
- Appends `step_no` after the current maximum; no reorder or resequence occurs.
- Uses `ready` only when the batch has no existing steps; otherwise uses `open`.
- Stores the complete definition in `mes.batch_step.planned_params` and `snapshot_json`.
- Stores quality checks in `quality_checks_json`.
- Creates `mes.batch_material_plan` rows for non-`produce` material requirements, resolving material type and UOM under the current tenant.
- Rejects every malformed material requirement before filtering `produce` rows or creating the step.
- Performs all inserts in one transaction through the function call.

## Output
- `batch_id`
- `batch_step_id`
- `step_no`
- `status`

## Error Contract
- `BSMC001`: input document is not an object.
- `BSMC002`: batch ID is missing or invalid.
- `BSMC003`-`BSMC008`: process-step definition is missing or invalid.
- `BSMC009`-`BSMC014`: material quantity, identity, type, or UOM is invalid or unresolved.

## Version
- Version 2.
