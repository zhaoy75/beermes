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
- `p_patch.expected_row_version`: required optimistic version from `mes.batch_step.row_version`.

## Security / Validation
- Allow authenticated tenant users and derive tenant server-side with `public._assert_tenant()`.
- Never accept a client-provided tenant id.
- Assert target step belongs to tenant.
- Assert parent batch is live with `public._assert_live_batch_for_write`.
- Lock the current step row during transition.
- Reject stale or missing `expected_row_version` values.
- Reject invalid JSON shapes.
- Reject invalid state transitions.
- Reject transitions out of terminal statuses.
- Reject missing required HACCP / CCP result statuses when completing.
- Reject missing completion-gated trace captures, missing required trace fields, and numeric trace constraint violations when completing.
- Before `completed`, `skipped`, or `cancelled`, enforce the shared material-consumption completion gate: every active plan needs effective posted use or a reasoned planned no-use outcome, and unresolved/reversed actuals cannot satisfy completion.

## Side Effects
- Updates `mes.batch_step`.
- May update the next `open` step to `ready` when current step reaches `completed`, `skipped`, or `cancelled`.
- May update `public.mes_batches.status` to `in_progress`, `hold`, or `finished`.
- Inserts one `mes.batch_execution_log` row for meaningful status changes.
- Returns the authoritative incremented `row_version`.

## Compatibility
- Additive function. Does not replace or modify current production functions.
- Stored-function version 6 adds the terminal material-consumption gate.

## Supporting Record Saves
- `public.batch_step_save_execution_logs(uuid,jsonb)` and `public.batch_step_save_deviations(uuid,jsonb)` use `{ expected_row_version, rows }` replacement payloads.
- Both commands enforce tenant/live-batch ownership, reject stale versions, derive actor fields server-side, and return the incremented parent-step `row_version`.
- Authenticated clients have read-only table privileges for execution logs and deviations.
