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
- Refine follow-up source review findings:
  - enforce one active amended child per comparison report with database-level protection
  - reuse existing draft/stale amended reports even when callers provide only `original_report_id`
  - carry voided-comparison permission through the `tax_info_correction` path
  - keep the list action consistent with draft/stale amended report reuse
- Fix the batch management list regression after archive support:
  - do not hide all older batches with an implicit default start-date filter
  - keep the list usable if the database archive columns have not been migrated yet
- Make `DB/ddl/mes_batches.sql` migration-safe/idempotent for existing databases.
- Align `DB/ddl/mes_batches.sql` with MES schema ownership:
  - keep `public.mes_batches` as the compatibility anchor used by existing functions/UI
  - use `mes.mst_recipe` / `mes.mst_recipe_version` metadata when available
  - stop recreating removed legacy `public.mes_batch_steps`
- Move category/ABV `税務訂正` entry for amended reports from the `申告書編集` page into the `申告書作成` modal flow.
- Show `理由`, `修正理由`, `修正回数`, and `税額差` as one compact amended-report metadata table on the `申告書編集` page.
- Refine batch deletion grand design so history-bearing batch deletion means controlled batch cancellation:
  - rollback all rollback-supported related produce/fill/product movements
  - block cancellation when a related live movement cannot be safely rolled back
  - keep auditable batch and movement history
  - notify users when confirmed tax-report periods may need amended reports
  - expose preview/execute controls only to tenant admin users and enforce that in backend RPCs
  - allow non-admin physical delete only for batches with no movements/history and warn otherwise

## Non-Goals
- Do not implement the future correction-claim (`更正の請求`) submission workflow.
- Do not physically delete submitted/approved tax reports.
- Do not change official XML calculation formulas.
- Do not refactor unrelated batch, inventory, or report editor behavior.
- Do not implement batch rollback orchestration in this documentation-only refinement.

## Affected Files
- `specs/current-task.md`
- `specs/tax-report-amendment-grand-design.md`
- `specs/batch-delete-rollback-grand-design.md`
- `DB/ddl/taxreport.sql`
- `DB/ddl/mes_batches.sql`
- `DB/function/74_public.tax_report_generate.sql`
- `DB/function/77_public._tax_batch_correction_preview_payload.sql`
- `DB/function/78_public.tax_batch_correction_preview.sql`
- `DB/function/79_public.tax_batch_correction_save.sql`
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
- Add active child uniqueness for amended report chains by `previous_report_id`.
- Allow tax batch correction preview/save against explicitly selected `voided` comparison reports so the tax-info amendment path can complete.
- Make `mes_batches` DDL rerunnable by using `if not exists`, dropping/recreating named constraints once, and adding missing columns idempotently.
- Make legacy public recipe/step dependencies optional because active recipe/step tables now live under `mes`.
- No new backend RPC is required for moving category/ABV `税務訂正` into the create modal; reuse existing tax batch correction RPCs.
- Add future batch delete/cancellation RPC design:
  - `batch_delete_rollback_preview(p_batch_id uuid)`
  - `batch_delete_rollback_execute(p_batch_id uuid, p_reason text, p_expected_plan_hash text)`
- Both future batch delete/cancellation RPCs are tenant-admin-only.
- Backend tenant-admin checks must not trust `user_metadata`; use trusted `app_metadata` or tenant membership/role tables.
- Add mandatory future batch cancellation audit storage, preferably `batch_cancellation_events` and `batch_cancellation_event_movements`.
- Add mandatory plan-hash comparison so execute returns `plan_changed` when movement state changes after preview.
- Add explicit stale marking for draft tax reports that reference any rollback target movement.
- Add blocker handling for unsupported related movement types such as unpacking.
- Add future persisted notification design for `tax_report_change_required` messages, unless an existing real notification table is available.

## Validation Plan
- Run `git diff --check`.
- Run frontend type-check.
- Run focused lint for edited frontend files where possible.
- SQL validation is limited to static review unless a local database is available.

## Final Decisions
- Implement in backend-first order: schema/RPCs, tax generation/status rules, then frontend UI.
- Preserve audit history instead of deleting confirmed tax records.
- Use dedicated RPCs for confirmed tax report cancellation and draft/stale physical delete.
- Integrate the tax-info correction flow into the `申告書作成` modal so category/ABV corrections are saved and approved before amended draft generation.
- Use batch archive metadata for referenced batches and hide archived batches by default.
- Only the latest active confirmed report in a period chain may be offered or accepted as the default amendment comparison source.
- Draft/stale amended reports may retain and edit amendment reason metadata before submission.
- The selected free-text amendment reason must survive the tax-info correction path.
- Once a draft amended report is created from a voided comparison source, the draft itself must carry enough metadata for future regeneration without relying on route-only flags.
- Source-review refinements keep the backend as the final integrity boundary: UI guidance is helpful, but chain branching is blocked by SQL and API rules.
- The `tax_info_correction` path supports explicitly selected `voided` comparison reports by carrying the permission through correction and generation calls.
- Category/ABV `税務訂正` is entered before amended draft creation in the `申告書作成` modal. The editor page should review the resulting amended report and show approved/used correction history, not be the primary correction-entry surface.
- Existing generated amended drafts keep `修正理由` read-only after comparison generation; legacy missing reason codes can be repaired before regeneration.
- Batch deletion with related movements should not be archive-only. The target design is a controlled batch cancellation that rolls back rollback-supported related movements, blocks unsupported live related movements, then marks the batch cancelled/archived and creates tax-impact notifications when confirmed periods are affected.
- Controlled batch cancellation preview/execute must be visible only to tenant admin users, and backend RPCs must reject non-admin direct calls.
- Non-admin users may physically delete no-history batches, but must receive an admin-required warning when trying to delete batches with movement/business history.
- Controlled batch cancellation must block unsupported related live movements, mark draft reports stale for every rollback target, compare preview and execute plan hashes, and write structured cancellation audit.

## Validation Results
- `node -e "JSON.parse(...ja.json); JSON.parse(...en.json)"` passed.
- `git diff --check -- <changed implementation files>` passed.
- Whole-repo `git diff --check` passed after the source-review refinements.
- `npm run type-check` passed in `beeradmin_tail`.
- Focused `npx eslint` passed for edited frontend files.
- `npm run build` passed in `beeradmin_tail`; existing CSS minification warnings remain unrelated.
- No unit test script is defined in `beeradmin_tail/package.json`.
- Refinement validation passed for the follow-up scope: amendment source branching guard, legacy amendment reason repair/default, tax-info correction reason preservation, and persisted voided comparison metadata.
- Source-review refinement validation passed for active child uniqueness, original-only draft reuse, explicit voided tax-info correction permission, and draft/stale child UI reuse.
- Batch list regression validation passed: default date filter no longer hides older batches, archive-column fallback is in place, `BatchList.vue` lint passed, and frontend type-check/build passed.
- `mes_batches.sql` migration-safety validation passed by static review, `git diff --check`, and frontend type-check; it was not applied to a live database in this run.
- `mes_batches.sql` MES-schema alignment validation passed by static review, `git diff --check`, and frontend type-check; old public recipe/step dependencies are now optional while `public.mes_batches` remains the compatibility anchor.
- Amended-report create modal and editor metadata table validation passed: locale JSON parsing, focused `git diff --check`, frontend type-check, and focused ESLint all passed.
- Batch delete rollback grand-design documentation validation passed with `git diff --check` for the edited spec files.
- Follow-up data-integrity/UI-flow refinements passed `git diff --check`: trusted tenant-admin authorization, draft stale marking, unsupported movement blockers, preview plan hashing, and mandatory cancellation audit are now documented.
- Follow-up spec consistency validation passed with `git diff --check`: cancellation execute now requires `p_expected_plan_hash`, and cancellation audit wording no longer describes structured audit as optional.
