# public.batch_step_save_execution

## Purpose
- Add an additive server-side save path for batch step execution state and result payloads.
- Preserve existing production functions by not modifying `public.batch_get_detail` or `public.batch_step_complete_backflush`.

## Signature
```sql
public.batch_step_save_execution(
  p_batch_step_id uuid,
  p_patch jsonb default '{}'::jsonb
) returns jsonb
```

## Inputs
- `p_batch_step_id`: target `mes.batch_step.id`.
- `p_patch.status`: optional target step status.
- `p_patch.started_at`: optional timestamp.
- `p_patch.ended_at`: optional timestamp.
- `p_patch.notes`: optional notes.
- `p_patch.actual_params`: optional object saved to `mes.batch_step.actual_params`.
- `p_patch.quality_checks_json`: optional array saved to `mes.batch_step.quality_checks_json`.
- `p_patch.auto_ready_next_step`: optional boolean, default `true`.

## Security / Validation
- Require tenant-admin authority with `public._assert_tenant_admin()` and derive tenant server-side.
- Reject normal authenticated tenant users before reading or writing execution data.
- Assert target step belongs to tenant.
- Assert parent batch is live with `public._assert_live_batch_for_write`.
- Lock the current step row during transition.
- Reject invalid JSON shapes.
- Reject invalid state transitions.
- Reject transitions out of terminal statuses.
- Reject missing required HACCP / CCP result statuses when completing.
- Reject missing completion-gated trace captures, missing required trace fields, and numeric trace constraint violations when completing.

## Side Effects
- Updates `mes.batch_step`.
- May update the next `open` step to `ready` when current step reaches `completed` or `skipped`.
- May update `public.mes_batches.status` to `in_progress`, `hold`, or `finished`.
- Inserts one `mes.batch_execution_log` row for meaningful status changes.

## Compatibility
- Additive function. Does not replace or modify current production functions.
