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
- The create flow is a wizard. Step 1 asks for amendment reason:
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
- If the reason is not `tax_info_correction`, the wizard skips the correction step and proceeds directly to regeneration.
- Step 2 regenerates current tax data for the same period and compares it with the selected confirmed report snapshot.
- For `tax_info_correction`, regeneration applies the approved tax correction overlay before building the comparison.
- Step 3 shows comparison:
  - previous volume/tax
  - current volume/tax
  - delta volume/tax
  - changed rows only option
- User creates a draft amended report from the comparison.
- User reviews preview/XML and submits or approves the amended report through the existing status flow.
- If the comparison has no difference, the UI must not create an amended report.
- If the delta tax amount is negative, the draft comparison can be saved and exported for review, but submit/approve actions must be disabled with a clear `更正の請求が必要です` message until a correction-claim workflow exists.
- If the delta tax amount is zero but volume/category/ABV rows changed, the draft amended report can be created for evidence; submit rules should be confirmed with tax-domain requirements before implementation.

### Batch Added / Deleted
- Batch creation stays in the batch UI.
- If the added batch creates reportable movements in a period with a confirmed tax report, show a notice that an amended report is required and provide a direct `修正申告書を作成` action for the affected period.
- Batch deletion must not physically remove tax-referenced history.
- Proposed behavior:
  - no related movements and no tax corrections: physical delete may remain allowed
  - related movements or confirmed report refs: use archive/void status instead of physical delete
- Batch archive uses explicit archive metadata on `mes_batches`, not the production `status` enum:
  - `archived_at timestamptz`
  - `archived_by uuid`
  - `archive_reason text`
- Normal batch lists hide archived batches by default and expose an `アーカイブ済みを表示` toggle.
- After the batch/movement change, user opens the confirmed tax report and creates an amended report with reason `batch_added_deleted`.
- Batch-only changes without reportable movements or approved tax correction overlays do not affect tax reports and should not create amended reports.
- If deleting/archiving a batch removes reportable live movements from the current calculation, the amended report will show reduced or removed rows. If that creates a negative tax delta, submission is blocked as correction-claim-required.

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
- Existing tax correction panels in the tax report editor may remain as an advanced/editing entry point, but the primary user path is inside `修正申告書を作成`.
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
- Add batch archive behavior for tax-referenced batches.
- Physical batch deletion should remain allowed only when there are no reportable movements, no confirmed report refs, and no tax corrections requiring the batch row.
- Existing hard delete in the batch list should route to archive when tax history exists.
- Add a helper query/RPC for batch screens to detect whether the batch has reportable movements in active submitted/approved reports.
- Add archive metadata to `mes_batches`: `archived_at`, `archived_by`, `archive_reason`.
- Archived batches remain available for historical report display and comparison labels.
- Batch search/list APIs hide archived batches by default and can include them explicitly for historical/reporting screens.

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
- Batch-only changes affect tax reports only when they change reportable movements or approved tax correction overlays.
- Tax-referenced batches are archived with `archived_at`, `archived_by`, and `archive_reason`; they are not physically deleted.
- Negative-delta amended reports can be generated as drafts for comparison evidence, but cannot be submitted/approved until a correction-claim workflow is designed.

## Open Questions
- Should zero-tax-delta amendments with changed volume/category rows be submittable, or only retained as internal evidence?
- What UI or export should be built for the future correction-claim (`更正の請求`) workflow?
