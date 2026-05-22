# Tax Report Amendment Grand Design

## Goal
- Define the grand design for amended alcohol tax reports (`修正酒税申告書`) after a tax report has been submitted or approved.
- Preserve confirmed tax reports as immutable audit snapshots while allowing users to handle later business changes through controlled cancellation and amended-report workflows.

## Scope
- Design the user actions and system behavior for:
  - deleting/cancelling a confirmed tax report
  - creating an amended report after batch addition or batch deletion/archive
  - creating an amended report after movement rollback/cancellation or new movement entry
  - creating an amended report after tax-related batch information changes, especially alcohol category and ABV
- Define how existing confirmed report snapshots, current live movement data, and tax correction overlays should interact.
- Define proposed database status/API/UI changes needed for implementation.
- Keep the design compatible with current monthly tax report generation and e-Tax XML generation.

## Non-Goals
- Do not implement code in this design spec.
- Do not change the tax calculation formula in this design.
- Do not implement a correction-claim (`更正の請求`) workflow in this design. Negative-delta amended reports must still be generatable as draft comparison evidence, but submission/approval remains blocked until a correction-claim workflow is specified.
- Do not physically remove submitted or approved tax report audit records.
- Do not allow direct mutation of confirmed tax report snapshots.

## Current System Summary
- `tax_reports` already supports `declaration_type = 'amended'`, `original_report_id`, `previous_report_id`, `amendment_no`, `comparison_breakdown`, and correction delta fields.
- `tax_report_generate` already compares a submitted/approved comparison report snapshot with a fresh current-period calculation for amended reports.
- `tax_report_movement_refs` records source movement references for generated reports.
- `tax_report_mark_stale_for_movement` currently blocks mutation of movements that are included in submitted/approved tax reports.
- Batch tax attributes (`beer_category`, `actual_abv`, `target_abv`) are locked in the batch edit UI when related to submitted/approved reports.
- `tax_batch_corrections` already provides a correction overlay for category/ABV changes used by amended report generation.
- Tax report list UI currently allows hard delete only for `draft` or `stale` reports.

## Grand Design Principles
- Submitted and approved tax reports are immutable snapshots.
- Any later business change is represented by current live data plus an amended tax report, not by editing the confirmed report.
- Deleting a confirmed report is an audited cancellation action, not physical deletion.
- Use `取消済み` as the Japanese UI label and `voided` as the internal status.
- Physical delete remains allowed only for unconfirmed `draft` and `stale` reports.
- `voided` reports are historical records: they are hidden by default, do not block new active reports for the same period, and do not lock movement or batch edits.
- `voided` reports can be selected as amendment comparison sources only when the user explicitly enables `取消済みを表示` / `voided comparison source`.
- Tax reports for the same period form an amendment chain. The base report is followed by amended reports through `previous_report_id`; only the latest active confirmed report in that chain can be cancelled directly.
- New amended reports must also be created from the latest active confirmed report in the chain. The backend must reject creating a new active amended report from a submitted/approved comparison report that already has an active child amended report.
- The UI should offer `修正申告書を作成` only on the latest active submitted/approved report for a period chain. Older active ancestors may still be opened for audit, but should explain that the latest active amendment is the current comparison source.
- Cancelling an older confirmed report is blocked while active descendant amended reports exist. To cancel a chain, users must cancel descendants from newest to oldest.
- A voided report can be used as a comparison source only through an explicit user path. If a draft amended report is created from a voided comparison source, the draft must persist that permission/lineage metadata so regeneration still works after reopening the draft.
- Batch and movement operations must preserve enough history for tax report comparison.
- A new amended report is generated from:
  - the selected confirmed comparison report
  - current live reportable movements for the same period
  - approved tax correction overlays, where direct source edits are locked
- UI actions should guide users from the business change to amended-report creation.

## Proposed User Actions / UI Flow

### Confirmed Tax Report Delete / Cancel
- On the tax report list, `draft` and `stale` reports show normal `削除`.
- `submitted` and `approved` reports show `取消`.
- Clicking `取消` opens a confirmation dialog with:
  - report period and declaration type
  - warning that the confirmed report is kept for audit
  - required reason text
- Confirming calls a dedicated backend RPC and changes status to `voided`.
- Normal report list hides `voided` reports by default.
- Add a list toggle such as `取消済みを表示`.
- The list should show `取消済み` rows with disabled submit/approve/regenerate actions.
- A `voided` report row may expose `この申告を比較元にして修正申告を作成` only when the user explicitly includes cancelled reports.
- If the report has active descendant amended reports, the `取消` action is disabled with a message such as `先に最新の修正申告を取消してください`.

### Create Amended Tax Report
- From a submitted/approved report detail page or list row, user clicks `修正申告書を作成`.
- The create flow is hosted inside the `申告書作成` modal dialog as a wizard. Step 1 asks for amendment reason:
  - `batch_added_deleted`
  - `movement_rollback`
  - `movement_added`
  - `tax_info_correction`
  - `other`
- User enters or confirms the reason text. The selected reason code is stored on the amended report as `amendment_reason_code`; the free-text official reason remains in `declaration_reason`.
- Existing amended reports created before `amendment_reason_code` was introduced must be repaired by backfill or by allowing draft/stale amended reports to set the reason code before submission.
- The create flow must preserve both values independently:
  - `amendment_reason_code` controls the system workflow reason
  - `declaration_reason` remains the official/free-text reason carried into the amended report and XML
- The selected comparison source must be explicit:
  - save/pass it as `previous_report_id`
  - keep `original_report_id` as the chain root
  - for the first amendment, `previous_report_id` and `original_report_id` may point to the same base report
  - for later amendments, `previous_report_id` points to the selected latest confirmed amendment and `original_report_id` remains the original base report
  - `voided` comparison sources require an explicit user path and `allow_voided_comparison = true`
- If the reason is `tax_info_correction`, the wizard inserts a required `税務訂正` step before report generation:
  - show existing draft/approved/used corrections for the selected comparison report
  - show batch options sourced from that comparison report's movement refs
  - let the user select a batch
  - show the confirmed report snapshot values for category, actual ABV, and target ABV
  - let the user enter corrected category and/or ABV
  - require correction reason
  - preview affected movements, affected volume, and tax delta
  - save the correction draft
  - approve the correction
- The `tax_info_correction` path cannot continue to amended report generation until at least one correction for the selected comparison report is approved.
- The `tax_info_correction` path must not discard the official free-text `declaration_reason` entered in the create flow. Correction reasons may supplement details, but they do not replace the official amended-report reason.
- When the selected comparison report is `voided`, the `tax_info_correction` path must carry the same explicit voided-comparison permission through correction preview/save and amended draft generation.
- If the reason is not `tax_info_correction`, the wizard skips the correction step and proceeds directly to regeneration.
- Amendment reason and actual comparison data do not need to match perfectly for every reason code, but the UI must enforce the integrity boundary:
  - `tax_info_correction` is strict: at least one approved category/ABV correction must exist for the selected comparison report.
  - `batch_added_deleted`, `movement_rollback`, and `movement_added` are advisory: if the comparison does not show matching evidence, warn the user and require the official reason text to explain the mismatch, but allow draft creation when there is still a real report difference.
  - `other` is allowed for real report differences with a clear official reason.
  - no-difference comparisons are blocked regardless of reason code.
- The generation step regenerates current tax data for the same period and compares it with the selected confirmed report snapshot.
- For `tax_info_correction`, regeneration applies the approved tax correction overlay before building the comparison.
- The generated amended draft opens in `申告書編集`, which shows comparison:
  - previous volume/tax
  - current volume/tax
  - delta volume/tax
  - changed rows only option
- User reviews preview/XML and submits or approves the amended report through the existing status flow.
- If the comparison has no difference, the UI must not create an amended report.
- If the delta tax amount is negative, the draft comparison can be saved and exported for review, but submit/approve actions must be disabled with a clear `更正の請求が必要です` message until a correction-claim workflow exists.
- If the delta tax amount is zero but volume/category/ABV rows changed, the draft amended report can be created for evidence; submit rules should be confirmed with tax-domain requirements before implementation.

### Batch Added / Deleted / Cancelled
- Batch creation stays in the batch UI.
- If the added batch creates reportable movements in a period with a confirmed tax report, show a notice that an amended report is required and provide a direct `修正申告書を作成` action for the affected period.
- Batch deletion must not physically remove tax-referenced history.
- Proposed behavior:
  - no related movements and no tax corrections: physical delete may remain allowed
  - related movements or confirmed report refs: use controlled batch cancellation instead of physical delete
- Controlled batch cancellation must rollback all rollback-supported related movements before the batch is hidden from normal work lists.
- If any related live movement cannot be safely rolled back, including unsupported movement types such as `PACKAGE_UNPACK`, the cancellation is blocked and the batch remains active.
- Controlled batch cancellation is tenant-admin-only:
  - non-admin users may still physically delete batches with no movement history, no tax refs, and no active tax corrections
  - hide the cancellation preview/execute action from non-admin users
  - show an admin-required warning when a non-admin attempts to delete a batch with movements or other business history
  - enforce tenant-admin authorization in the backend preview/execute RPCs
  - reject direct API calls from non-admin users
- The cancellation flow must use backend orchestration, not frontend loops:
  - preview related movements and blockers
  - rollback downstream product movements first
  - rollback filling movements next
  - rollback produce movements last
  - mark draft reports that reference rollback target movements as `stale`
  - detect plan changes between preview and execution and require a fresh preview
  - mark the batch cancelled/archived only after all required rollback succeeds
- Existing rollback RPCs should remain the authority for lot/inventory changes:
  - `product_move_rollback`
  - `product_filling_rollback`
  - `product_produce_rollback`
- If any related movement cannot be rolled back because of downstream non-void usage, the batch cancellation is blocked and the batch remains active.
- Structured cancellation audit is mandatory, either through dedicated cancellation event/ref tables or equivalent immutable `mes_batches.meta.batch_cancellation` data.
- Batch archive uses explicit archive metadata on `mes_batches`, not the production `status` enum:
  - `archived_at timestamptz`
  - `archived_by uuid`
  - `archive_reason text`
- UI copy may label delete-with-rollback rows as `取消済み` even if the first implementation stores the state in the archive metadata.
- Normal batch lists hide archived batches by default and expose an `アーカイブ済みを表示` toggle.
- After the batch/movement change, user opens the confirmed tax report and creates an amended report with reason `batch_added_deleted`.
- Batch-only changes without reportable movements or approved tax correction overlays do not affect tax reports and should not create amended reports.
- If cancelling a batch removes reportable live movements from the current calculation, the amended report will show reduced or removed rows. If that creates a negative tax delta, submission is blocked as correction-claim-required.
- If the cancellation affects submitted/approved tax-report periods, the system should create a persisted notification that amended reporting may be required. The header notification menu should display this notice when a real notification store is available.

### Movement Rollback / New Movement
- New movement creation remains in the movement UI.
- If the movement date falls in a period with a confirmed tax report, show a notice that amended reporting is required and provide a direct `修正申告書を作成` action for the affected period.
- Movement rollback of a confirmed-report source should be allowed only through a controlled rollback action.
- Controlled rollback UI shows:
  - the confirmed report(s) containing the movement
  - warning that a `修正申告書` is required
  - required rollback reason
- Rollback updates live inventory/movement state but does not change the old confirmed tax report snapshot.
- After rollback, UI offers `修正申告書を作成`.
- Normal movement edits remain blocked when the movement is referenced by an active submitted/approved report.
- Controlled rollback should be allowed only from explicit rollback UI/RPC paths and should be recorded with:
  - target movement id
  - rollback movement id, when created
  - rollback reason
  - user and timestamp
  - affected confirmed report ids
- Tax report generation should treat the current live state as authoritative:
  - original movements with live status `void` are excluded from current amended calculation
  - rollback/audit movements are included only if they carry an explicit reportable tax event
  - by default, rollback audit movements are not separately reportable to avoid double-counting; the tax delta comes from excluding the voided original movement
- If rollback reduces tax, the amended draft can be generated but submission is blocked as correction-claim-required.

### Batch Tax Information Change
- If a batch is referenced by a confirmed report, direct edits to tax-related fields stay locked:
  - alcohol category
  - actual ABV
  - target ABV where used for tax output
- User starts from the confirmed tax report and clicks `修正申告書を作成`.
- User selects reason `tax_info_correction`.
- The create-amended wizard shows the integrated `税務訂正` step described above.
- The category/ABV `税務訂正` form belongs in the `申告書作成` modal wizard, not as the primary workflow on the `申告書編集` page.
- The `申告書編集` page may show approved/used tax corrections as read-only history and may expose limited draft/stale maintenance only when needed, but it should not be the normal place to define category/ABV corrections.
- After at least one correction is approved in the wizard, the user continues directly to amended report regeneration and comparison.
- The original batch data remains unchanged; the approved correction is applied only during amended tax report generation.

## Proposed Data Model / API Changes

### `tax_reports`
- Add or allow status `voided`.
- Define status classes:
  - active editable: `draft`, `stale`
  - active confirmed: `submitted`, `approved`
  - historical cancelled: `voided`
- Add audit fields:
  - `voided_at timestamptz`
  - `voided_by uuid`
  - `void_reason text`
  - optional `void_source text`
- Add amendment reason fields:
  - `amendment_reason_code text`
  - continue using `declaration_reason text` for official/free-text reason
  - require `amendment_reason_code` when `declaration_type = 'amended'`
  - for existing amended reports, backfill a safe default such as `other` when no specific legacy reason can be inferred, or provide a draft/stale edit path before validation becomes mandatory
- Add optional lineage metadata for explicitly voided comparison use:
  - either `allow_voided_comparison boolean` on the draft amended report, or equivalent metadata in a structured column, so regeneration does not depend only on route query parameters
- Update uniqueness:
  - base declarations are unique only among active reports, e.g. `where declaration_type in ('on_time', 'late') and status <> 'voided'`
  - amended declarations are unique only among active reports, e.g. `where declaration_type = 'amended' and status <> 'voided'`
  - historical `voided` rows remain queryable but do not block replacement active reports for the same period/amendment number.
- Update active report lookups:
  - report list filters hide `voided` by default
  - base report generation ignores `voided` reports when locating an existing report for the same period
  - amendment comparison source lookup uses submitted/approved by default and includes `voided` only when explicitly requested.
- Add indexes to support chain checks:
  - `(tenant_id, previous_report_id)` for direct descendant lookup
  - `(tenant_id, original_report_id)` for full chain lookup
- Add a partial unique index for active amended children by `(tenant_id, previous_report_id)` so one comparison report cannot have parallel active amended reports even under concurrent RPC calls.

### Tax Report RPCs
- Add `tax_report_void(p_tax_report_id uuid, p_reason text)`:
  - only submitted/approved reports can be voided
  - reason is required
  - keeps `tax_report_movement_refs`
  - keeps files and snapshots
  - updates audit fields
  - never deletes storage files automatically; files remain evidence attached to the historical report
  - removes the report from active uniqueness and tax locks by changing status to `voided`
  - refuses to void a report while active descendant amended reports exist
  - when voiding an amended report, approved corrections that were marked `used` by that report are restored to `approved` and cleared of `used_report_id` / `used_at`, so a replacement amended report can reuse or revise them
- Add or formalize `tax_report_delete_draft(p_tax_report_id uuid)`:
  - only draft/stale reports can be physically deleted
  - deletes report and dependent refs/files as needed
- Update `tax_report_generate(p_doc jsonb)`:
  - accept `amendment_reason_code`
  - require `amendment_reason_code` for amended reports
  - amended reports continue to compare selected confirmed snapshot against current live calculation
  - reject creating a new amended report from a comparison report that already has an active child amended report, unless regenerating that existing draft/stale child
  - ignore `voided` reports when finding or regenerating active base reports
  - allow `voided` comparison sources only with an explicit request field, such as `allow_voided_comparison: true`
  - persist the explicit voided-comparison permission on the draft amended report so later regeneration works without a transient UI flag
  - reuse an existing draft/stale amended child after resolving the comparison source, even when callers provide only `original_report_id`
  - allow draft amended report creation for negative deltas, but mark the result as correction-claim-required for submission
  - calculate the next `amendment_no` from active non-voided amended reports unless the user is explicitly regenerating an existing draft/stale report
- Update `tax_report_set_status`:
  - include `voided` in status validation if status-based voiding is reused, or keep voiding exclusively in `tax_report_void`
  - keep submitted/approved immutable except for explicit void operation
  - require `amendment_reason_code` on amended submit/approve after legacy repair/backfill is available
  - block submit/approve when an amended report has a negative `correction_delta_tax_amount`
  - keep the existing no-difference submit block; no-difference amended drafts should not be created.

### Tax Batch Correction APIs
- Keep tax correction rows scoped to the selected comparison report through `comparison_report_id`.
- Reuse the correction RPCs from the integrated wizard:
  - list batch options and existing corrections for the selected comparison report
  - preview correction impact
  - save correction draft
  - approve correction
  - void correction before use
- Correction preview/save RPCs must require the explicit voided-comparison flag before accepting a `voided` comparison report.
- `tax_report_generate` must apply only approved corrections for the selected `previous_report_id` / comparison report.
- Once an amended report is submitted or approved, the approved corrections used by that report become `used` and cannot be changed.
- If that amended report is later voided, its used corrections return to `approved` so the user can create a replacement amended report without duplicating correction rows.
- The integrated wizard should refresh the comparison after correction approval so users see the actual amended report impact before creating the draft.

### Movement / Rollback APIs
- Update tax-lock logic so normal edits of confirmed-report movements remain blocked.
- Add an explicit controlled rollback path that can proceed for submitted/approved report sources.
- Rollback should:
  - preserve old report refs
  - mark original movement as void in live state where appropriate
  - create rollback/audit movement as current live data requires
  - mark affected period as requiring amended report notification, without mutating confirmed snapshots
- `tax_report_mark_stale_for_movement` should:
  - mark draft/stale reports stale when their source movements change
  - block normal mutation for active submitted/approved reports
  - ignore `voided` reports for lock purposes
  - allow controlled rollback calls through a separate explicit function or parameter, not through generic movement edit paths
- Add a helper query/RPC for movement screens to detect whether a movement date or movement id belongs to an active confirmed tax period and return the affected report ids.

### Batch APIs
- Add controlled batch cancellation behavior for history-bearing batches.
- Physical batch deletion should remain allowed only when there are no reportable movements, no confirmed report refs, no tax corrections requiring the batch row, and no MES execution/business history.
- Existing hard delete in the batch list should route to a preview/execute cancellation flow when business history exists.
- Non-admin hard delete is allowed only for batches with no movement history, no tax refs, and no active tax corrections.
- If a non-admin attempts to delete a history-bearing batch, the UI should show a warning and the backend should reject direct calls.
- Add `batch_delete_rollback_preview(p_batch_id uuid)`:
  - tenant-admin-only
  - returns related movement rollback plan
  - returns affected submitted/approved tax reports
  - returns blockers
  - does not mutate data
- Add `batch_delete_rollback_execute(p_batch_id uuid, p_reason text, p_expected_plan_hash text)`:
  - tenant-admin-only
  - requires reason for history-bearing cancellation
  - requires the preview `plan_hash`
  - recomputes the plan inside the transaction
  - rejects with `plan_changed` when the execution plan differs from the user's preview
  - rolls back rollback-supported related product/filling/produce movements in dependency-safe order
  - marks draft reports that reference rollback targets as `stale`
  - marks the batch cancelled/archived only after rollback succeeds
  - records tax-report-change notification payload when confirmed periods are affected
- Add mandatory cancellation audit storage:
  - preferred: `batch_cancellation_events` and `batch_cancellation_event_movements`
  - implemented first step: immutable structured `mes_batches.meta.batch_cancellation`
- Unsupported related movement types must block cancellation unless a supported rollback path exists.
- Add a helper query/RPC for batch screens to detect whether the batch has reportable movements in active submitted/approved reports.
- Add or reuse archive/cancellation metadata on `mes_batches`: `archived_at`, `archived_by`, `archive_reason`, plus mandatory structured cancellation audit data in dedicated tables or immutable `meta.batch_cancellation`.
- Archived batches remain available for historical report display and comparison labels.
- Batch search/list APIs hide archived/cancelled batches by default and can include them explicitly for historical/reporting screens.
- See `specs/batch-delete-rollback-grand-design.md` for the full batch cancellation design.

## Proposed Affected Files For Implementation
- `DB/ddl/taxreport.sql`
- `DB/function/74_public.tax_report_generate.sql`
- `DB/function/75_public.tax_report_set_status.sql`
- `DB/function/76_public.tax_report_mark_stale_for_movement.sql`
- `DB/ddl/mes_batches.sql`
- rollback functions such as `DB/function/48_public.product_move_rollback.sql`
- batch delete/save functions or new batch archive RPC
- `beeradmin_tail/src/views/Pages/TaxReport.vue`
- `beeradmin_tail/src/views/Pages/TaxReportEditor.vue`
- movement rollback/create UI files
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- locale files for new labels/messages
- related tests once implementation begins

## Implementation Validation Plan
- Run database function checks/migration smoke tests for changed SQL.
- Run unit tests where available.
- Run frontend lint.
- Run frontend type-check.
- Manually verify UI flows for:
  - draft/stale delete
  - confirmed report void/cancel
  - confirmed report void blocked by active descendant amended report
  - voiding latest amended report restores used corrections for replacement
  - replacement active report after voiding a confirmed report for the same period
  - amended report creation
  - amended draft generation with negative tax delta and submit blocking
  - integrated `tax_info_correction` wizard path: correction preview, approval, regeneration, and draft creation
  - movement rollback notice and controlled rollback
  - new movement notice in confirmed period
  - batch archive/delete notice in confirmed period

## Final Design Decisions
- Confirmed tax reports must not be hard-deleted; user-facing delete becomes audited cancellation with UI label `取消` and status label `取消済み`.
- `voided` tax reports are historical only: hidden by default, ignored by active uniqueness, ignored by normal generation lookup, and ignored by tax locks.
- `voided` tax reports can be amendment comparison sources only when explicitly included by the user.
- Active amendment chains can only be cancelled from newest to oldest.
- Active amendment chains can only be extended from the latest active confirmed report; branch amendments from older active ancestors are invalid.
- Amended reports are generated by comparing current live calculation with a confirmed immutable snapshot.
- `tax_reports.amendment_reason_code` is required for amended reports and stores the wizard reason.
- Legacy amended reports without `amendment_reason_code` must be backfilled or repaired before they are submitted/approved under the new validation rule.
- The tax-info correction workflow must preserve the official `declaration_reason` entered by the user instead of replacing it with correction-row reasons.
- Voided comparison permission must be persisted on amended drafts, not only passed as a transient route/query flag.
- New movements after confirmation are handled by amended report generation.
- Rollbacks of confirmed-report movements require a controlled explicit path; normal mutation remains blocked.
- Controlled rollback excludes the voided original movement from current amended calculation; rollback audit movements are not reportable unless explicitly marked with a reportable tax event.
- Tax-related batch category/ABV changes are handled inside the `修正申告書を作成` wizard when reason `tax_info_correction` is selected.
- Batch tax category/ABV changes should use the existing correction-overlay pattern instead of direct source edits.
- The `申告書編集` page displays amended report metadata (`理由`, `修正理由`, `修正回数`, `税額差`) as one compact table row, with warning styling for negative `税額差`.
- Batch-only changes affect tax reports only when they change reportable movements or approved tax correction overlays.
- Tax-referenced batches are archived with `archived_at`, `archived_by`, and `archive_reason`; they are not physically deleted.
- Negative-delta amended reports can be generated as drafts for comparison evidence, but cannot be submitted/approved until a correction-claim workflow is designed.

## Open Questions
- Should zero-tax-delta amendments with changed volume/category rows be submittable, or only retained as internal evidence?
- What UI or export should be built for the future correction-claim (`更正の請求`) workflow?
