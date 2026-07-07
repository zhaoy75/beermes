# Batch Delete Rollback Grand Design

## Goal
- Define the grand design for batch deletion/cancellation when a batch has production, filling, movement, or tax-report history.
- Make batch deletion mean a controlled business cancellation:
  - the batch is voided/hidden from normal work lists
  - all rollback-supported related production/filling/product movements are rolled back
  - any unsupported related live movement blocks cancellation instead of being skipped
  - audit history is preserved
  - affected tax-report periods raise a user-visible notification that an amended report may be required

## Scope
- Batch delete action from `バッチ管理`.
- Batch cancellation state and audit metadata.
- Tenant-admin-only authorization for previewing and executing history-bearing batch cancellation.
- Backend rollback orchestration for:
  - `BREW_PRODUCE`
  - `PACKAGE_FILL`
  - ordinary product movements such as transfer, shipment, loss, disposal, return
- Explicit blocker handling for related movement types without a rollback RPC, such as `PACKAGE_UNPACK` until an unpack rollback design exists.
- Tax-report change detection after rollback.
- Notification design for tax-report impact.
- UI flow for previewing, confirming, and reviewing the cancellation result.

## Non-Goals
- Do not physically delete batches that have business history.
- Do not bypass existing lot/inventory rollback rules.
- Do not mutate submitted/approved tax report snapshots.
- Do not implement a correction-claim (`更正の請求`) workflow.
- Do not make rollback audit movements separately reportable unless a future tax rule explicitly requires it.
- Do not replace the existing tax-info correction overlay for category/ABV changes.

## Current System Summary
- `BatchList.vue` calls `public.batch_archive_or_delete(p_batch_id, p_reason)` when the user confirms delete.
- `public.batch_archive_or_delete` currently:
  - physically deletes only when no movement refs, confirmed tax refs, active tax corrections, or MES execution/business history exist
  - archives the batch when related history exists
  - does not rollback related movements
- Existing movement rollback RPCs already perform the correct lot/inventory reversal and audit creation:
  - `public.product_produce_rollback(p_doc)` for `BREW_PRODUCE`
  - `public.product_filling_rollback(p_doc)` for `PACKAGE_FILL`
  - `public.product_move_rollback(p_doc)` for ordinary product movements
- Existing rollback RPCs intentionally block unsafe rollback when downstream non-void usage exists.
- `public.product_move_rollback` does not support `PACKAGE_UNPACK`; batch cancellation must block if related unpacking movements exist until a dedicated rollback path is designed.
- Current header notification UI is mostly static/sample. A real persisted notification source is needed before tax-change notifications can be reliable.
- The current safe physical delete path must treat MES execution/business records as history, not only inventory/tax references.

## Design Principles
- Batch deletion with history is compensation, not physical removal.
- The backend is the integrity boundary. The frontend must not loop over individual rollback RPCs.
- Controlled batch cancellation is a tenant-admin operation. UI hiding is required for usability, but backend authorization is mandatory.
- Rollback must be transactional: if any required rollback fails, the batch cancellation fails and no partial cancellation is committed.
- Existing rollback RPCs remain the authority for lot and inventory math.
- The batch-level flow only discovers, orders, and calls those rollback functions.
- Every non-void related movement must be classified as rollback-supported, already safely reversed, or blocking. The flow must never silently skip a related live movement.
- Submitted/approved tax reports remain immutable historical snapshots.
- Current live tax calculation excludes original movements that have become `status = 'void'`.
- Rollback audit movements are audit evidence by default and should not be double-counted in tax reports.
- Users must see tax impact after the business cancellation, not discover it only during month-end report creation.

## User Action / UI Flow

### Batch List Delete Action
- The controlled cancellation action is exposed only to tenant admin users.
- Non-admin users may delete batches only when the batch has no movement history, no tax refs, and no active tax corrections.
- Non-admin users must not enter the history-bearing batch cancellation preview/execute flow.
- If a non-admin attempts to delete a batch with movements or other business history, the UI shows a warning such as `移動履歴があるバッチの取消はテナント管理者のみ実行できます。`.
- If a non-admin reaches the RPC by direct API call, the backend must reject it.
- Existing row action label may remain `削除`, but the confirmation dialog should make the actual behavior explicit:
  - no history: physical delete
  - has history: `バッチ取消` with rollback
- For batches with related history, the dialog title should use `バッチ取消` or `削除 / 取消`.
- The dialog requires a reason.
- Before final confirmation, the UI calls a preview RPC and shows:
  - batch code/name
  - movements that will be rolled back, grouped by type
  - unsupported related movements that block cancellation
  - affected submitted/approved tax reports
  - whether the final batch state is physical delete or void/archive
  - blockers, if rollback is not possible
- The final confirm button is disabled when blockers exist.
- If the backend reports confirmed-tax impact, show text such as:
  - `この取消は確認済み酒税申告に影響します。取消後に修正申告書の作成が必要です。`

### Successful Cancellation Result
- The batch disappears from the normal batch list.
- The archived/voided batch remains visible when the user enables `アーカイブ済みを表示` / `取消済みを表示`.
- A success message should summarize:
  - batch cancelled
  - rollback movement count
  - tax-report notification count, if any
- If tax periods were affected, offer a direct action to open the relevant tax report list or create an amended report.

### Blocked Cancellation
- If any related movement cannot be rolled back because of downstream usage, the user sees:
  - the blocking movement
  - the blocking lot or dependent movement when available
  - guidance to rollback downstream movement first
- The batch must not be marked cancelled when rollback is blocked.

## Backend API Design

### Authorization
- `batch_delete_rollback_preview` and `batch_delete_rollback_execute` are tenant-admin-only RPCs.
- Simple physical delete of a no-history batch may remain available to non-admin users through a separate safe path.
- "No-history" means no movement refs, no tax refs, no active tax corrections, and no MES execution/business records such as material actuals, equipment assignments/reservations, execution logs, deviations, or non-open/started batch steps.
- The backend must verify tenant-admin authority from trusted auth claims or a trusted membership table, not from frontend state.
- Tenant-admin recognition should use one of these trusted server-side sources:
  - a tenant membership/role table owned by the backend
  - trusted JWT `app_metadata.is_admin = true`
  - trusted JWT `app_metadata.role = 'admin'`
- `user_metadata` must not be accepted by backend RPCs for tenant-admin authorization. It may be used only as a non-authoritative UI hint if existing frontend code needs it.
- If a stronger tenant membership/role table exists or is introduced, it should become the source of truth and JWT `app_metadata` should be treated as a cache.
- Non-admin callers receive a business error such as `BAD004: tenant admin role is required`.
- System-admin authority is separate from tenant-admin authority. A system-admin path may be designed later, but this tenant batch cancellation flow should not implicitly grant access based only on system-admin UI access.

### Preview RPC
Add:

```sql
public.batch_delete_rollback_preview(p_batch_id uuid) returns jsonb
```

Responsibilities:
- Assert tenant, verify tenant-admin authority, and lock/read the batch enough to create a consistent plan.
- Discover related live movements.
- Classify movements:
  - produce movements
  - filling movements
  - ordinary product movements
  - already voided or already reversed movements
- Discover affected submitted/approved tax reports.
- Detect blockers without changing data where practical.
- Detect posted material backflush issue movements and report them as preserved movements.
- Preserved movements are non-blocking: cancellation archives the batch but keeps the posted inventory/tax movement live.
- Return a deterministic rollback order and summary.

Returned JSON shape should be stable enough for UI:

```json
{
  "batch_id": "...",
  "batch_code": "...",
  "action": "rollback_and_void",
  "can_execute": true,
  "plan_hash": "sha256:...",
  "rollback_plan": [
    {
      "movement_id": "...",
      "movement_intent": "SHIP_DOMESTIC",
      "rollback_rpc": "product_move_rollback",
      "order": 10
    }
  ],
  "affected_tax_reports": [
    {
      "tax_report_id": "...",
      "tax_year": 2026,
      "tax_month": 4,
      "status": "approved"
    }
  ],
  "preserved_movements": [
    {
      "movement_id": "uuid",
      "doc_no": "RMISS-BR-xxxx",
      "doc_type": "production_issue",
      "movement_intent": "",
      "preserve_reason": "posted_backflush_material_issue",
      "movement_at": "timestamp"
    }
  ],
  "blockers": [],
  "unsupported_movements": []
}
```

### Execute RPC
Add:

```sql
public.batch_delete_rollback_execute(
  p_batch_id uuid,
  p_reason text,
  p_expected_plan_hash text
) returns jsonb
```

Responsibilities:
- Require a non-empty reason for history-bearing cancellation.
- Verify tenant-admin authority.
- Lock the batch row.
- Recompute the rollback plan inside the same transaction.
- Require `p_expected_plan_hash` for history-bearing cancellation.
- Compare the recomputed plan hash with `p_expected_plan_hash`.
- Return `plan_changed` and make no mutation if the plan changed since preview.
- Reject execution if the plan has blockers.
- Rollback movements in dependency-safe order.
- Mark the batch as cancelled/archived.
- Create tax-impact notifications for affected submitted/approved tax reports.
- Return execution summary.

Returned JSON should include:
- action: `deleted`, `rollback_and_voided`, `blocked`, or `plan_changed`
- current plan hash
- rollback movement ids created
- original movement ids voided
- affected tax report ids
- notification ids

## Related Movement Discovery
- Include movements related by `inv_movement_lines.batch_id = p_batch_id`.
- Include movements whose metadata explicitly references the batch:
  - `inv_movements.meta->>'batch_id'`
  - `inv_movements.meta->>'related_batch_id'`
- Include movements connected through lot graph when the source or destination lot belongs to the batch.
- Exclude movements already `status = 'void'`.
- Exclude rollback audit movements from target rollback list.
- Treat movement lines and lot graph as the authoritative source when metadata is incomplete.
- Every discovered non-void related movement must appear in exactly one output category:
  - rollback target
  - already safely reversed
  - unsupported blocker
  - unsafe downstream blocker
- Related movement intents without a supported rollback RPC, including `PACKAGE_UNPACK` in the current system, are blockers except posted `production_issue` movements with `meta.source = batch_step_backflush`.
- Posted `batch_step_backflush` material issue movements are preserved as-is. They do not create rollback movements and do not block cancellation because the chosen operational rule is to cancel/archive the batch while keeping already-posted raw-material consumption.

## Rollback Order
- Rollback downstream ordinary product movements first:
  - shipment
  - transfer
  - loss
  - disposal
  - return
  - other product movement intents accepted by `product_move_rollback`
- Rollback filling movements after downstream product movements.
- Rollback produce movements last.
- When multiple movements are connected through lot graph, sort by reverse dependency:
  - consumers before producers
  - later lot-edge users before earlier lot-edge creators
- If a related movement type has no rollback RPC, block the cancellation and show the unsupported movement in preview.
- If order cannot be proven safely, block and show a preview error.

## Audit Design
- Do not delete original movements.
- Original movements are marked `status = 'void'` by the existing rollback RPCs.
- Rollback RPCs create compensating adjustment movements with metadata:
  - rollback target movement id
  - rollback reason
  - rollback timestamp
  - idempotency key
- Batch cancellation should store:
  - cancelled/archived timestamp
  - cancelling user
  - required reason
  - summary of rollback movement ids
- Existing `mes_batches.archived_at`, `archived_by`, and `archive_reason` may be used as the batch cancellation marker for the first implementation.
- UI copy should call this state `取消済み` when the archive came from delete-with-rollback.
- Structured cancellation audit is mandatory. Use either dedicated tables or a mandatory immutable `mes_batches.meta.batch_cancellation` object; dedicated tables are preferred for querying.
- Preferred audit tables:
  - `batch_cancellation_events`
  - `batch_cancellation_event_movements`
- `batch_cancellation_events` should record:
  - tenant id
  - batch id
  - reason
  - requested/executed user
  - requested/executed timestamp
  - preview/execution plan hash
  - final action/status
- `batch_cancellation_event_movements` should record:
  - cancellation event id
  - target movement id
  - target movement intent
  - rollback RPC
  - rollback movement id, when created
  - result or blocker reason
- If the first implementation stores audit in `mes_batches.meta.batch_cancellation`, it must still contain equivalent structured data and must not be overwritten by later unrelated batch edits.

## Tax Report Impact
- Before voiding each target movement, the controlled cancellation path must mark any draft report that references the movement as `stale`.
- This stale-marking rule applies to produce, filling, and ordinary product movement rollbacks.
- Produce, filling, and ordinary product rollback RPCs must run `tax_report_mark_stale_for_movement(target_movement_id, true)` internally before voiding the target movement, so direct rollback RPC calls cannot skip draft stale marking.
- For each rolled-back target movement, find active submitted/approved tax reports through `tax_report_movement_refs`.
- Confirmed tax report rows remain unchanged.
- The old report refs remain evidence of what the confirmed snapshot used.
- Current amended report generation uses current live movements:
  - voided original movements are excluded
  - rollback audit movements are not separately reportable by default
- If current live data differs from the confirmed snapshot, the amended report flow should show a delta.
- If tax decreases, the amended draft may be generated as evidence, but submit/approve remains blocked until correction-claim workflow exists.

## Notification Design

### Purpose
- Notify users that a batch cancellation changed current live data for a period that already has a confirmed tax report.

### Persistence
Target design: add a persisted notification table or reuse an existing real notification table if introduced elsewhere:

```sql
public.app_notifications (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  notification_type text not null,
  severity text not null default 'info',
  title text not null,
  body text,
  entity_type text,
  entity_id uuid,
  action_route text,
  payload jsonb not null default '{}'::jsonb,
  read_at timestamptz,
  created_at timestamptz not null default now()
)
```

For batch delete rollback, use:
- `notification_type = 'tax_report_change_required'`
- `entity_type = 'tax_report'`
- `entity_id = affected tax_report_id`
- payload includes:
  - batch id/code
  - original movement ids
  - rollback movement ids
  - tax year/month
  - suggested amendment reason: `batch_added_deleted`

### Header UI
- Replace the static/sample `NotificationMenu.vue` content with real notifications.
- Show unread count.
- Show latest tax-report-change notifications.
- For the first implementation, show batch-cancellation tax-impact notifications to tenant admin users only.
- If tax-report operator roles are introduced later, notification visibility may be broadened through an explicit permission rule.
- Notification click should route to:
  - tax report list filtered by affected year/month, or
  - create amended report flow when a safe target report can be resolved.

### First Implementation Decision
- No real persisted notification table exists in the current system.
- The first implementation stores the tax-report-impact notification payload in `mes_batches.meta.batch_cancellation.tax_report_notifications`.
- Header notification integration is deferred until a durable notification table/source is introduced.

## Data Model / API Changes
- Add or formalize a lightweight delete eligibility check for the batch list:
  - returns whether the batch has movement history, tax refs, active tax corrections, or MES execution/business history
  - returns whether non-admin physical delete is allowed
  - does not expose rollback plan details to non-admin users
- Add preview RPC:
  - `batch_delete_rollback_preview(p_batch_id uuid)`
- Add execute RPC:
  - `batch_delete_rollback_execute(p_batch_id uuid, p_reason text, p_expected_plan_hash text)`
- Add mandatory cancellation audit storage:
  - preferred: `batch_cancellation_events` and `batch_cancellation_event_movements`
  - acceptable first step: immutable structured `mes_batches.meta.batch_cancellation` with equivalent data
- Keep or deprecate `batch_archive_or_delete`:
  - physical delete only for batches with no business history
  - delegate history-bearing batches to the new cancellation flow, or reject with guidance
- First implementation uses `mes_batches.meta.batch_cancellation` for structured cancellation audit and tax-impact notification payload.
- Add notification persistence later when the real header notification source is introduced.
- Add unsupported movement blocker handling for any related live movement that cannot be rolled back by a supported RPC.

## System Integrity Rules
- Authorization must be enforced in the execute RPC even if the UI already hides the action.
- Preview should also be tenant-admin-only because it exposes rollback and tax-impact details.
- Non-admin physical delete must recheck that the batch still has no movements, no tax refs, no active tax corrections, and no MES execution/business history at execution time.
- If a no-history batch gains movement history between UI eligibility check and delete execution, the delete must be rejected with an admin-required warning instead of falling through to cancellation.
- The execute RPC must run in one transaction.
- The plan used for execution must be recomputed inside execution, not trusted from the frontend.
- If the recomputed execution plan differs from the preview plan hash provided by the UI, execution must stop with `plan_changed` and require a fresh preview.
- Every target movement must be marked stale for draft tax reports before it is voided, regardless of rollback type.
- Every rollback call must use deterministic idempotency keys, for example:
  - `batch-delete:<batch_id>:<movement_id>`
- If a rollback RPC reports "already rolled back" but the target movement is void and references the expected rollback id, treat it as idempotent success.
- If any rollback target is locked by unsafe downstream use, block the whole cancellation.
- If any related live movement is unsupported by rollback logic, block the whole cancellation.
- Do not mark the batch cancelled until all required rollbacks have succeeded.
- Normal movement edit paths must still block submitted/approved tax-report refs; only controlled rollback paths may proceed.
- Batch-linked writer RPCs must call `_assert_live_batch_for_write` before adding `inv_movement_lines.batch_id`, `lot.batch_id`, or MES execution/business history. This serializes new history writes with batch cancellation through the batch row lock.

## UI Experience Requirements
- Non-admin users should not see the controlled cancellation controls.
- If existing simple delete remains visible for non-admin users, it must not silently enter the rollback/cancellation flow.
- Non-admin users attempting to delete a history-bearing batch should receive a warning that tenant admin privileges are required.
- The user must understand whether they are deleting a draft-like empty batch or cancelling a history-bearing batch.
- The confirmation dialog should be a review step, not a blind destructive button.
- The UI should not expose technical RPC names.
- The UI should show affected tax period and direct next action.
- The batch list should visually distinguish cancelled rows when included.
- Error messages should explain the first actionable blocker.

## Validation Plan
- Static SQL review for transaction scope, tenant checks, and idempotency.
- Unit or integration tests for:
  - non-admin preview rejected
  - non-admin execute rejected
  - non-admin no-history batch physical delete allowed
  - non-admin history-bearing batch delete shows admin-required warning
  - empty batch physical delete
  - produce-only batch rollback then batch cancellation
  - produce + filling rollback order
  - produce + filling + shipment rollback order
  - unsupported related movement, such as unpacking, blocks cancellation
  - blocked rollback due to external downstream movement
  - submitted/approved tax-report impact notification
  - draft/stale report stale marking where applicable
  - execute returns `plan_changed` when movement state changes after preview
  - idempotent retry after a client timeout
- Frontend validation:
  - preview dialog renders plan and blockers
  - confirm disabled when blockers exist
  - success message and notification link appear for tax-impact cases
  - cancelled batch is hidden by default and visible with archive/cancelled toggle

## Final Design Decision
- Batch deletion with related movements must not be archive-only.
- The required behavior is controlled batch cancellation:
  - rollback all rollback-supported related movements
  - block when a related live movement cannot be safely rolled back
  - mark the batch cancelled/archived
  - preserve audit evidence
  - notify users when an amended tax report may be required
- Existing movement rollback RPCs should be reused, not reimplemented.
