# `public.batch_archive_or_delete(p_batch_id uuid, p_reason text default null) returns jsonb`

## Purpose
- Safe physical-delete RPC for batches with no history.
- Reject history-bearing batches so they must go through controlled batch cancellation.

## Current Behavior
- If the batch has no movement lines, no lots, no submitted/approved tax report refs, no active tax batch corrections, and no MES execution/business history:
  - physically deletes `public.mes_batches`
  - returns `action = deleted`
- If the batch has lots, movement lines, submitted/approved tax report refs, active tax batch corrections, or MES execution/business history:
  - non-admin callers receive `BAD004`
  - tenant-admin callers receive `BAD005`
  - no archive or rollback is performed by this function
- History-bearing cancellation is handled by:
  - `public.batch_delete_rollback_preview(p_batch_id uuid)`
  - `public.batch_delete_rollback_execute(p_batch_id uuid, p_reason text, p_expected_plan_hash text)`

## Input Contract
- `p_batch_id uuid`
  - required
  - must reference a tenant-visible batch
- `p_reason text`
  - accepted for API compatibility
  - not required for no-history physical delete
  - not used for history-bearing batches because those are rejected

## Validation
- Tenant must resolve through `public._assert_tenant()`.
- Batch must exist for the tenant.
- History-bearing batches are rejected. The tenant-admin check is performed only to return the correct privilege error for non-admin direct calls.

## Data Access
- Read:
  - `public.mes_batches`
  - `public.inv_movement_lines`
  - `public.lot`
  - `public.tax_report_movement_refs`
  - `public.tax_reports`
  - `public.tax_batch_corrections`
  - `mes.batch_step`
  - `mes.batch_material_actual`
  - `mes.batch_equipment_assignment`
  - `mes.equipment_reservation`
  - `mes.batch_execution_log`
  - `mes.batch_deviation`
- Write:
  - `public.mes_batches`

## Data Integrity Rules
- Physical delete is allowed only for no-history batches.
- No-history means no movement refs, no lot refs, no submitted/approved tax report refs, no active tax corrections, and no MES execution/business records such as material actuals, equipment assignments/reservations, execution logs, deviations, or started/non-open batch steps.
- Referenced/history-bearing batches must not be physically deleted by this function.
- This function intentionally does not archive or reverse inventory/lot state.

## Target Compatibility / Replacement
- Keep this RPC only as the safe no-history physical delete path.
- History-bearing batch deletion must move to controlled batch cancellation:
  - `batch_delete_rollback_preview(p_batch_id uuid)`
  - `batch_delete_rollback_execute(p_batch_id uuid, p_reason text, p_expected_plan_hash text)`
- Non-admin users may use only the no-history physical delete path.
- Tenant admins may use the controlled cancellation flow for history-bearing batches.
- If a non-admin attempts to delete a history-bearing batch, return a business error suitable for UI warning:
  - `BAD004: tenant admin role is required`
- If a no-history batch gains movement/tax/correction history before execution, physical delete must be rejected and must not silently become cancellation.

## Controlled Cancellation Requirements
- Preview must classify every non-void related movement as:
  - rollback target
  - already safely reversed
  - unsupported blocker
  - unsafe downstream blocker
- Related movement detection must include both:
  - physical lot graph references from `lot_edge`
  - legacy/meta-only lot references from `inv_movement_lines.meta.src_lot_id`, `source_lot_id`, or `lot_id`
- Rollback targets must be ordered by lot dependency graph so downstream movements are rolled back before the movements that produced or filled their source lots.
- `戻入` / `RETURN_TO_FACTORY` movements that consume a batch lot are downstream movements and must be rolled back before the original movement that created the returned lot.
- When no graph dependency exists between targets, fallback ordering remains product movements first, filling movements next, and produce movements last.
- Execute must require the preview `plan_hash`.
- Execute must return `plan_changed` without mutation if the recomputed plan differs from the preview.
- Execute must mark draft reports that reference rollback targets as `stale`.
- Execute must write structured cancellation audit, preferably:
  - `batch_cancellation_events`
  - `batch_cancellation_event_movements`
- Unsupported related live movements, including `PACKAGE_UNPACK` until a rollback path exists, block cancellation.

## Output
- JSON object with:
  - `action`: `deleted`
  - `batch_id`
  - `movement_ref_count`
  - `lot_ref_count`
  - `tax_ref_count`
  - `correction_count`
  - `mes_history_count`

## Errors
- `BAD001`: `p_batch_id` is required
- `BAD002`: batch not found
- `BAD004`: tenant admin role is required
- `BAD005`: history-bearing batches must be cancelled with `batch_delete_rollback_execute`
