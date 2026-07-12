# Batch Delete / Cancellation RPCs

## Functions
- `public._batch_delete_rollback_plan(p_batch_id uuid) returns jsonb`
- `public.batch_delete_rollback_preview(p_batch_id uuid) returns jsonb`
- `public.batch_delete_rollback_execute(p_batch_id uuid, p_reason text, p_expected_plan_hash text) returns jsonb`

## Purpose
- Implement controlled batch cancellation for history-bearing batches.
- Keep physical delete limited to no-history batches.
- Roll back supported related movements in one PostgreSQL function-call transaction, then mark the batch cancelled/archived.

## Authorization
- Preview and execute require `public._assert_tenant_admin()`.
- Tenant-admin authority comes from trusted `tenant_members` owner/admin role or trusted JWT `app_metadata`.
- `user_metadata` is not trusted by backend RPCs.

## Preview
- Locks the target batch row long enough to build a consistent plan.
- Discovers related movements from:
  - `inv_movement_lines.batch_id`
  - `lot.batch_id` through `lot_edge`
  - movement metadata `batch_id`, `related_batch_id`, and `batch_cancellation_batch_id`
- Classifies each movement as:
  - rollback target
  - already reversed/voided
  - preserved posted movement
  - unsupported blocker
- `PACKAGE_UNPACK` is an unsupported blocker until an unpack rollback RPC exists.
- Posted `production_issue` movements from `meta.source = batch_step_backflush` are preserved posted material issues:
  - they are not rollback targets
  - they are not blockers
  - the original raw-material inventory consumption remains posted
  - the batch can still be cancelled/archived
- Ordinary movements are rollback targets only when they satisfy `product_move_rollback`'s source lot-edge contract.
- Intermediate-output receipts created by `batch_step_post_inventory_outputs` are rollback targets when they retain their `PRODUCE` lot edges. They use `batch_step_inventory_outputs_rollback`, which reverses every output lot in the receipt and preserves its site/equipment position on rollback lines.
- Intermediate-output rollback is blocked if any produced lot has a live downstream movement or no longer has the full posted quantity in the original site/equipment inventory position.
- Ordinary movements must also have an explicit supported product movement intent:
  - `INTERNAL_TRANSFER`
  - `SHIP_DOMESTIC`
  - `SHIP_EXPORT`
  - `RETURN_FROM_CUSTOMER`
  - `LOSS`
  - `DISPOSE`
- Related live movements without a supported rollback RPC or without required rollback graph data are returned as unsupported blockers instead of being passed to a rollback RPC.
- Returns:
  - `action`: `delete`, `rollback_and_void`, `archive_only`, or `already_archived`
  - `plan_hash`
  - `rollback_plan`
  - `preserved_movements`
  - `affected_tax_reports`
  - `blockers`
  - history counts

## Execute
- Requires non-empty `p_reason` for history-bearing cancellation. No-history physical delete may omit it.
- Locks the batch row.
- Recomputes the plan in the same transaction.
- For history-bearing batches, requires and compares `p_expected_plan_hash`.
- Returns `action = plan_changed` without mutation if the recomputed hash differs.
- Returns `action = blocked` without mutation when blockers exist.
- Calls rollback RPCs in dependency-safe order:
  - ordinary product movements first via `product_move_rollback`
  - filling movements via `product_filling_rollback`
  - produce and intermediate-output movements last via `product_produce_rollback` and `batch_step_inventory_outputs_rollback`
- Preserved posted material issue movements are not passed to any rollback RPC and are left live.
- After successful rollback, sets:
  - `mes_batches.archived_at`
  - `mes_batches.archived_by`
  - `mes_batches.archive_reason`
  - `mes_batches.meta.batch_cancellation`
- `meta.batch_cancellation` stores the plan hash, reason, rollback movement ids, affected tax reports, and tax-report notification payload.
- `meta.batch_cancellation` also stores preserved movement details so the cancellation audit shows which inventory impacts were intentionally kept.

## Transaction Scope
- A single RPC call runs in one PostgreSQL transaction.
- Rollback RPC failures abort the whole cancellation, so partial batch cancellation is not committed.
- Batch-linked writer RPCs call `_assert_live_batch_for_write(p_batch_id)` before adding new history. That helper locks the batch row and rejects archived batches, preventing cancellation from racing with new batch-linked writes.
- Writers that touch more than one batch lock those batch rows before lot/step rows and in deterministic UUID order where applicable.

## Current Notification Decision
- No real persisted header-notification table exists yet.
- This implementation stores `tax_report_notifications` in `mes_batches.meta.batch_cancellation`.
- A future notification service can consume the same affected-tax-report payload.

## Errors / Return Actions
- `BAD001`: `p_batch_id` is required.
- `BAD002`: batch not found.
- `BAD003`: cancellation reason is required.
- `BAD004`: tenant admin role is required.
- `BAD006`: expected plan hash is required for history-bearing cancellation.
- `plan_changed`: preview must be refreshed.
- `blocked`: unsupported or unsafe related movement prevents cancellation.
- `preserved_movements`: non-blocking posted movements kept as-is during cancellation.
