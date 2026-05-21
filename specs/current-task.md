# Current Task

## Goal
- Implement the amended alcohol tax report (`修正酒税申告書`) design from `specs/tax-report-amendment-grand-design.md`.

## Scope
- Add audited cancellation (`取消済み` / `voided`) for submitted and approved tax reports.
- Keep hard delete only for draft/stale tax reports through a dedicated RPC.
- Add amendment reason codes and pass them from the UI into report generation.
- Allow amended draft generation for negative tax deltas while keeping submit/approve blocked.
- Integrate the existing batch tax correction workflow into the amended report creation flow.
- Archive tax-referenced batches instead of physically deleting their history.
- Ignore voided reports for active tax locks, active uniqueness, and normal generation lookup.
- Allow explicit controlled movement rollback to bypass the normal submitted/approved tax lock.
- Refine the amendment chain so a new amended report can be created only from the latest active confirmed report in the period chain.
- Repair legacy amended reports that do not yet have `amendment_reason_code`.
- Preserve official free-text `declaration_reason` through the `tax_info_correction` flow.
- Make regeneration of amended drafts based on explicitly selected `voided` comparison reports stable after reopening the draft.

## Non-Goals
- Do not implement the future correction-claim (`更正の請求`) submission workflow.
- Do not physically delete submitted/approved tax reports.
- Do not change official XML calculation formulas.
- Do not refactor unrelated batch, inventory, or report editor behavior.

## Affected Files
- `specs/current-task.md`
- `specs/tax-report-amendment-grand-design.md`
- `DB/ddl/taxreport.sql`
- `DB/ddl/mes_batches.sql`
- `DB/function/74_public.tax_report_generate.sql`
- `DB/function/75_public.tax_report_set_status.sql`
- `DB/function/76_public.tax_report_mark_stale_for_movement.sql`
- `DB/function/48_public.product_move_rollback.sql`
- `DB/function/12_public.batch_search.sql`
- new tax report/batch RPC files
- `beeradmin_tail/src/lib/taxReport.ts`
- `beeradmin_tail/src/views/Pages/TaxReport.vue`
- `beeradmin_tail/src/views/Pages/TaxReportEditor.vue`
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `beeradmin_tail/src/views/Pages/components/BatchDeleteDialog.vue`
- locale files

## Data Model / API Changes
- Add `tax_reports.status = 'voided'` plus void audit fields.
- Add `tax_reports.amendment_reason_code`.
- Change tax report active unique indexes to exclude `voided`.
- Add `tax_report_void(p_tax_report_id uuid, p_reason text)`.
- Add `tax_report_delete_draft(p_tax_report_id uuid)`.
- Extend `tax_report_generate(p_doc jsonb)` with amendment reason code and voided comparison controls.
- Enforce one active child per amendment chain parent in `tax_report_generate`.
- Extend `tax_report_mark_stale_for_movement` with an explicit controlled rollback flag.
- Add `mes_batches` archive metadata and a batch archive RPC.
- Backfill or default legacy amended reports to a valid `amendment_reason_code`.

## Validation Plan
- Run `git diff --check`.
- Run frontend type-check.
- Run focused lint for edited frontend files where possible.
- SQL validation is limited to static review unless a local database is available.

## Final Decisions
- Implement in backend-first order: schema/RPCs, tax generation/status rules, then frontend UI.
- Preserve audit history instead of deleting confirmed tax records.
- Use dedicated RPCs for confirmed tax report cancellation and draft/stale physical delete.
- Integrate the tax-info correction flow by routing `tax_info_correction` amendment creation into the existing correction panel on the confirmed comparison report.
- Use batch archive metadata for referenced batches and hide archived batches by default.
- Only the latest active confirmed report in a period chain may be offered or accepted as the default amendment comparison source.
- Draft/stale amended reports may retain and edit amendment reason metadata before submission.
- The selected free-text amendment reason must survive the tax-info correction path.
- Once a draft amended report is created from a voided comparison source, the draft itself must carry enough metadata for future regeneration without relying on route-only flags.

## Validation Results
- `node -e "JSON.parse(...ja.json); JSON.parse(...en.json)"` passed.
- `git diff --check -- <changed implementation files>` passed.
- Whole-repo `git diff --check` is blocked by an unrelated existing `todo.txt` blank line at EOF.
- `npm run type-check` passed in `beeradmin_tail`.
- Focused `npx eslint` passed for edited frontend files.
- `npm run build` passed in `beeradmin_tail`; existing CSS minification warnings remain unrelated.
- No unit test script is defined in `beeradmin_tail/package.json`.
- Refinement validation passed for the follow-up scope: amendment source branching guard, legacy amendment reason repair/default, tax-info correction reason preservation, and persisted voided comparison metadata.
