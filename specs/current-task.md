# Current Task

## Active Fix: Follow-up Raw-Material Integrity Review

### Goal
- Close the three remaining high-severity findings from the second source review.
- Make material-actual draft saving serialize correctly with batch/step terminal transitions.
- Prevent migrations from creating or retaining semantically invalid durable consumption claims.
- Enforce lot-attribute data types and configured constraints in the database for stocktake-created lots.

### Scope
- Acquire the batch lock before the step lock, then read and validate current batch/step statuses from the locked rows in `batch_step_save_material_actuals`.
- Backfill a legacy issue claim only when exactly one tagged production issue has an exact six-decimal quantity total and every tagged line matches the actual material, UOM, and batch.
- Conservatively clear existing invalid issue/reversal claim pointers while retaining the movement ledger and material actual for explicit business repair; keep such rows unresolved and fail closed.
- Add reusable server-side typed attribute-value validation for text, number, boolean, date, timestamp, JSON, `type_def` references, and `registry_def` references, including UOM, range, regex, allowed-value, domain, and active-reference checks.
- Revalidate new-lot attributes both when an unexpected stocktake line is added and immediately before its lot is created during stocktake posting.
- Add rollback-only SQL contracts for migration backfill/repair semantics, locked-status source structure, and invalid attribute payloads.
- Update function/error/design documentation and stored-function versions for changed behavior.

### Non-Goals
- Do not fix the medium findings for claim-trigger line identity, duplicate UI attribute definitions, cumulative preview allocation, or inactive-tab caching in this pass.
- Do not change the three-table stocktake model, public RPC signatures, procurement lifecycle, projection formula, or inventory quantity semantics.
- Do not infer or fabricate historical consumption quantities. Invalid legacy claims become unresolved; their movements and actual rows remain intact.
- Do not deploy to stage as part of this task.

### Affected Files
- `specs/current-task.md`
- `specs/raw-material-inventory-workspace-grand-design.md`
- `DB/ddl/zz_raw_material_stocktake_consumption.sql`
- `DB/function/94_public.raw_material_transactional_commands.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/118_public.raw_material_stocktake_consumption.sql`
- `DB/test/raw_material_stocktake_consumption_contract.sql`
- `DB/test/equipment_material_unified_management_contract.sql`
- `DB/test/phase2_release_blockers_contract.sql`
- `DB/test/tenant_user_operational_authorization_contract.sql`
- `docs/db/function/public.batch_step_save_material_actuals.md`
- `docs/db/function/public.raw-material-stocktake.md`
- `docs/db/function/public.batch-step-material-consumption.md`
- `docs/db/function/stored-function-error-catalog.md`

### Data Model / API Changes
- No table, column, or public function signature changes are introduced.
- Invalid legacy issue claims are repaired by clearing only `inventory_issue_movement_id`, `inventory_posted_at`, `inventory_reversal_movement_id`, and `inventory_reversed_at`; source movements and actual facts are not deleted or rewritten.
- `batch_step_save_material_actuals(uuid,jsonb)` keeps its request/response shape but evaluates terminal status only after acquiring batch-then-step row locks.
- New-lot `attr_values` keeps its existing JSON shape, but the server now rejects a value column that disagrees with `attr_def.data_type` or violates the definition's configured constraints/reference/UOM contract.

### Validation Plan
- Replay the additive migration twice and assert valid legacy candidates are claimed while wrong-quantity or wrong-identity candidates remain unclaimed; assert no invalid pre-existing claim survives replay.
- Add database contract cases for wrong value column, numeric range, text regex/allowed values, attribute UOM, inactive/wrong-domain `type_def`, and malformed/wrong-kind `registry_def` references.
- Assert stored-function source locks the batch before the step and evaluates statuses from those locked rows; retain runtime terminal-save coverage.
- Run the raw-material stocktake/consumption and estimating-inventory rollback-only SQL contracts.
- Run all relevant SQL contract suites, frontend unit tests where available, lint, type-check, production build, stored-function version checks, and scoped whitespace checks.

### Final Decisions
- `batch_step_save_material_actuals` now resolves the step's batch ID, acquires the batch row lock through `_assert_live_batch_for_write`, then locks the step and evaluates both terminal statuses from those locked rows. The public payload remains unchanged and the function advances to version 17.
- Legacy claim migration uses one semantic predicate for repair/backfill: exactly one effective posted issue chain, exact six-decimal tagged-line total, and matching material/UOM/batch on every tagged line. A posted issue with no inverse or a void issue with exactly one posted adjustment inverse is eligible; other status/reversal shapes remain unresolved.
- Migration replay clears only invalid issue/reversal pointers and timestamps under an exclusive table lock with existing claim triggers restored before lock release. It never deletes or rewrites a movement, material actual, or quantity. Valid candidates are backfilled; invalid candidates remain `要確認`.
- `_raw_material_validate_attr_values(uuid,jsonb)` is the reusable typed definition validator. Stocktake maps its internal `RMATTR` failures to `IST250`, validates on unexpected-line creation, and validates again under stocktake locks immediately before creating a positive-variance lot.
- Attribute validation enforces exact typed value columns, definition UOM, numeric/integer bounds, text regex/non-empty allowed values, `YYYY-MM-DD` dates, timezone-qualified timestamps, JSON presence, and active same-domain/kind references. Stocktake validation/post functions advance to versions 2/3/3 respectively.

### Validation Results
- `DB/test/raw_material_stocktake_consumption_contract.sql`: passed and rolled back after repeated runs. It replays the additive migration twice, proves valid candidate backfill, rejects wrong-quantity/wrong-identity candidates, rejects invalid reversal chains, and verifies no invalid claim survives replay. The existing local wrong-quantity claim was detected and its pointers were cleared inside the transaction before rollback.
- The same contract passed typed value-column, numeric range, text regex/allowed-value, definition-UOM, invalid date, timezone-less timestamp, wrong/inactive type reference, wrong-kind registry reference, valid all-type persistence, and post-time revalidation coverage.
- `DB/test/estimating_inventory_contract.sql`, `DB/test/equipment_material_unified_management_contract.sql`, `DB/test/phase2_release_blockers_contract.sql`, and `DB/test/tenant_user_operational_authorization_contract.sql`: passed and rolled back.
- `npm run type-check`: passed.
- Targeted ESLint for the raw-material workspace, stocktake, batch-step execution, planning/orders, inventory edit, routes, and workspace tabs: passed.
- `npm run build:localtest`: passed; the existing large-chunk advisory remains.
- The package has no unit-test script; rollback-only SQL contracts are the executable unit/contract coverage for these backend changes.
- Repository-wide `npm run lint -- --no-fix` still reports 77 pre-existing errors in unrelated template/demo files. No frontend file was changed by this follow-up fix, and all feature-scoped frontend files pass ESLint.
- Scoped `git diff --check`: passed. The repository-wide check still encounters pre-existing trailing whitespace in `todo.txt`, outside this task.

## Active Fix: Raw-Material Workspace High-Severity Integrity Findings

### Goal
- Close the critical/high findings from the post-implementation source review before deployment.
- Preserve one physical inventory effect per material actual and one completed-step correction event per original production issue.
- Keep completed-step usage, stocktake-created lots, and estimating-inventory completeness aligned with the approved grand design.

### Scope
- Reject duplicate material-actual IDs and enforce that claimed movement-line quantity equals the claimed actual quantity.
- Make completed/finished material actuals writable only through the internal atomic correction path; remove client authority over correction mode.
- Lock and revalidate correction state so an already reversed/corrected issue cannot receive another replacement event.
- Derive correction material/UOM identity from a linked plan and reject inconsistent caller values.
- Validate stocktake UOM compatibility, carry new-lot attribute values into durable lot attributes, and require valid unexpected-new-lot data before posting.
- Make unresolved or ambiguous legacy material usage block projection completeness/suggestions and emit migration diagnostics before constraint validation.
- Add rollback-only regression contracts for the repaired adversarial cases and update affected UI/function documentation.

### Non-Goals
- Do not address the medium findings for cumulative multi-actual preview allocation, inactive-tab caching, site archive coordination, or service-role count-entry immutability in this pass.
- Do not change the three-table stocktake model, procurement tables, projection formula, or tenant-safe relational-integrity decision.
- Do not add the deferred completed-step correction UI.

### Affected Files
- `specs/current-task.md`
- `DB/ddl/zz_raw_material_stocktake_consumption.sql`
- `DB/function/06_public.raw_material_inventory_guards.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/116_public.estimating_inventory.sql`
- `DB/function/118_public.raw_material_stocktake_consumption.sql`
- `DB/test/raw_material_stocktake_consumption_contract.sql`
- `DB/test/estimating_inventory_contract.sql`
- `DB/test/equipment_material_unified_management_contract.sql`
- `DB/test/phase2_release_blockers_contract.sql`
- `DB/test/tenant_user_operational_authorization_contract.sql`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialStocktake.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`
- `docs/UI/batch_step_execution.md`
- `docs/UI/raw-material-inventory-workspace.md`
- `docs/db/estimating-inventory.md`
- `docs/db/function/public.batch-step-material-consumption.md`
- `docs/db/function/public.batch_step_save_material_actuals.md`
- `docs/db/function/public.raw-material-stocktake.md`
- `docs/db/function/stored-function-error-catalog.md`
- `specs/raw-material-inventory-workspace-grand-design.md`

### Data Model / API Changes
- Keep all public function signatures stable. Duplicate `actual_ids`, external `correction_mode`, terminal-step draft saves, repeated correction targets, and plan/material/UOM mismatches become explicit validation failures.
- `new_lot_doc.attr_values` is the canonical stocktake payload for durable `entity_attr` lot values; the stocktake post command persists it with the existing lot-attribute helper.
- Projection completeness additionally treats positive unclaimed actuals with production-issue metadata as unresolved legacy consumption.
- No new table or column is introduced.

### Validation Plan
- Extend SQL contracts for duplicate IDs, terminal-step save/post rejection, one-time correction, plan identity, UOM compatibility, new-lot attribute persistence, and unresolved legacy projection completeness.
- Run the raw-material stocktake/consumption and estimating-inventory rollback-only SQL contracts.
- Run focused frontend lint, project type-check, and production build.
- Run scoped whitespace checks and confirm stored-function version comments match changed behavior.

### Final Decisions
- Material-consumption preview accepts each actual ID exactly once. The durable claim guard requires the matching movement-line total to equal the actual quantity at six-decimal precision.
- Ordinary material-actual save/post is unavailable for terminal steps and finished batches. Completed/backflush correction authority is transaction-local to the tenant-admin correction command; it cannot be enabled by a client flag.
- One original issue can be reversed/corrected once. Correction locks and revalidates its batch, step, and issue, and derives plan-linked material/UOM identity from the plan.
- Unexpected stocktake lines accept only a compatible UOM. New-lot assigned/required attributes are validated, retained in the line snapshot, and persisted to `entity_attr` during the same posting transaction.
- Ambiguous or invalid legacy issue linkage is reported before constraint validation, blocks terminal completion, marks projection incomplete, and disables suggestions for included demand rather than being guessed.

### Validation Results
- `DB/test/raw_material_stocktake_consumption_contract.sql`: passed and rolled back. Coverage includes double migration replay, duplicate actual rejection, client correction-mode rejection, linked-plan identity, exact issue/one-time reversal, terminal save/post blocking, incompatible unexpected UOM, and new-lot attribute persistence.
- `DB/test/estimating_inventory_contract.sql`: passed and rolled back. Coverage includes ambiguous legacy issue metadata forcing `projection_complete = false` and `suggestions_enabled = false` before a durable claim is established.
- `DB/test/equipment_material_contract.sql`, `DB/test/equipment_material_unified_management_contract.sql`, `DB/test/phase2_release_blockers_contract.sql`, and `DB/test/tenant_user_operational_authorization_contract.sql`: passed and rolled back after their stored-function version assertions were aligned with the delivered APIs.
- Focused ESLint for `BatchStepExecution.vue` and `RawMaterialStocktake.vue`: passed.
- Vue/TypeScript type-check: passed.
- English/Japanese locale JSON parsing: passed.
- Production build: passed; the existing chunk-size advisory remains.
- Scoped trailing-whitespace and tracked-diff checks: passed.
- The frontend package has no unit-test script; the rollback-only SQL contracts are the executable unit/contract coverage for these database behaviors.
- The local test database diagnostic found one pre-existing legacy actual (`471a83ce-67ea-430c-948f-a352ae254456`) whose claimed quantity is `2` but whose matching issue-line total is `1`. The fix now fails closed and reports it; correcting that historical business fact requires an explicit data-repair decision and is not guessed by this change.

## Active Implementation: Unified Raw-Material Inventory, Stocktake, and Consumption Workspace

### Goal
- Implement the approved raw-material workspace that connects physical inventory, estimated inventory, purchasing, and PO-linked receiving without mixing their authoritative data models.
- Let users move naturally from shortage review to purchase draft, order confirmation, partial/full receipt, and refreshed physical/projected inventory.
- Add an auditable `棚卸し` workflow and complete the design boundary between batch-step material actual entry and inventory-effective consumption posting.

### Scope
- Deliver one parent workspace with `実在庫`, `見込在庫`, `発注・入荷`, and `棚卸し` tabs while preserving legacy route entry points.
- Define shared filter/context behavior, tab-specific actions, deep links, responsive layouts, loading/error/empty states, permissions, and accessibility policy.
- Define an `入荷登録` workflow for confirmed/partially received purchase orders that prefills immutable order information and requires confirmation of actual receipt information.
- Reuse the existing PO receipt command so successful receipt creates linked movement/lot/inventory history, reduces PO open quantity, advances status, and refreshes actual/projected inventory atomically.
- Define partial-receipt, multi-destination, duplicate-submit, stale-version, validation, and failure-recovery behavior.
- Define route compatibility, rollout sequencing, acceptance criteria, and explicit deferred items.
- Define stocktake scope/snapshot, blind count, recount, review/approval, adjustment posting, movement freeze, audit history, and cross-tab refresh behavior.
- Define material-actual lifecycle states and inventory posting for `exact`, `estimate`, and `backflush` consumption modes, including lot/equipment/allocation traceability and stocktake conflicts.
- Resolve the high-priority design review findings: serialize stocktake start against every movement writer, define a controlled stocktake-post bypass, enforce blind reads server-side, persist deterministic snapshot evidence, separate latest versus accepted counts, add a durable one-time consumption claim, and close reversal/completion state gaps.
- Reuse the already-delivered procurement tables, estimating-inventory RPCs, PO lifecycle, receipt posting/reversal, and standalone page behavior; do not duplicate those implementations.
- Add database contract coverage, UI/API documentation, Japanese/English labels, and deployment-order integration for the new behavior.

### Non-Goals
- Do not replace the existing procurement tables, projection formulas, PO editor, or receipt command with parallel implementations.
- Do not merge real inventory and estimated inventory into one table or one persisted balance.
- Do not add inventory merely by changing an order status or through an unconfirmed one-click action.
- Do not redesign the existing purchase-order lifecycle, movement ledger, lot model, replenishment calculation, authorization model, or batch-demand calculation beyond the explicit stocktake/consumption integration contract.
- Do not add automatic supplier ordering, automatic over-receipt, invoice matching, supplier ASN integration, or a dedicated receipt-reversal UI.
- Do not overwrite inventory or posted material consumption in place; corrections remain compensating movements with durable history.
- Do not include equipment-held material in the first stocktake scope; extend it only through a later position-aware counting design.

### Affected Files
- `specs/current-task.md`
- `specs/raw-material-inventory-workspace-grand-design.md`
- `specs/estimating-inventory-grand-design.md`
- `DB/ddl/zz_raw_material_stocktake_consumption.sql`
- `DB/function/06_public.raw_material_inventory_guards.sql`
- `DB/function/72_public.batch_step_complete_backflush.sql`
- `DB/function/94_public.raw_material_transactional_commands.sql`
- `DB/function/97_public.batch_step_save_execution.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/103_public.batch_step_complete_backflush_release.sql`
- `DB/function/116_public.estimating_inventory.sql`
- `DB/function/118_public.raw_material_stocktake_consumption.sql`
- `DB/test/raw_material_stocktake_consumption_contract.sql`
- `DB/test/estimating_inventory_contract.sql`
- `docs/UI/raw-material-inventory-workspace.md`
- `docs/UI/batch_step_execution.md`
- `docs/db/estimating-inventory.md`
- `docs/db/function/public.raw-material-stocktake.md`
- `docs/db/function/public.raw_material_inventory_dispose.md`
- `docs/db/function/public.batch-step-material-consumption.md`
- `docs/db/function/public.batch_step_complete_backflush.md`
- `docs/db/function/public.batch_step_save_execution.md`
- `docs/db/function/public.batch_step_save_material_actuals.md`
- `docs/db/function/public.batch_step_complete_backflush_release.md`
- `docs/db/function/stored-function-error-catalog.md`
- `beeradmin_tail/src/router/tenant-routes.ts`
- `beeradmin_tail/src/components/inventory/RawMaterialWorkspaceTabs.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventoryWorkspace.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialStocktake.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventory.vue`
- `beeradmin_tail/src/views/Pages/MaterialPlanning.vue`
- `beeradmin_tail/src/views/Pages/PurchaseOrders.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

### Data Model / API Changes
- The workspace shell and purchasing flow continue to compose existing inventory, projection, purchase-order, and receipt APIs.
- `public.purchase_order_receipt_preview` and `public.purchase_order_receipt_post` remain the authoritative receipt boundary.
- Existing PO-line links, UOM conversion snapshots, inventory movements, lots, row versions, and idempotency request keys remain authoritative.
- The design may add UI-only route query parameters for active tab and shared material/site context while retaining old-route redirects.
- Propose durable stocktake header, scoped line, and count-entry records; final differences post ordinary linked `adjustment` movements rather than editing `lot` or `inv_inventory` directly.
- Propose preview/save/submit/recount/post/cancel stocktake commands with row versions, deterministic locking, stable request keys, and inventory-movement blocking for the active counted scope.
- Keep `batch_step_save_material_actuals` as the editable actual-entry boundary. Define a separate inventory-effective consumption confirmation/posting boundary for non-backflush modes while preserving backflush completion behavior.
- Extend the stocktake header with canonical site-held movement-side/projection hashes and each line with an immutable position snapshot plus separate latest/accepted count references; revalidate full affected-lot consistency at start/post without freezing equipment-only positions.
- Extend `mes.batch_material_actual` with durable issue/reversal movement references, correction-of reference, posting timestamps, and explicit `used`/`no_use` outcome fields; keep movement metadata for trace compatibility but do not use metadata alone as the one-time posting claim or no-use reason.
- Define a shared/exclusive site-scoped transaction-lock protocol, database movement-boundary enforcement, and an internal-only `posting` transition that permits only the active stocktake's own adjustments.
- Close future demand for a completed/skipped/cancelled batch step without deleting its material plans; posted consumption remains historical, while completed-step correction does not reopen demand.

### Validation Plan
- Cross-check the design against `specs/raw-material-inventory-page.md`, the estimating-inventory grand design, Material Planning/Purchase Orders UI docs, and durable quantity/date rules.
- Verify every order status and receipt outcome has an explicit UI state and authoritative inventory/projection consequence.
- Walk through full receipt, partial receipt, repeated partial receipt, multiple destinations, duplicate click/retry, stale order, server validation failure, and post-success refresh scenarios.
- Run Markdown/reference consistency checks and scoped whitespace checks.
- Verify zero/unexpected stock, blind count, recount, concurrent movement blocking, adjustment posting, cancellation, idempotent retry, and post-count projection refresh scenarios.
- Verify draft actual save, exact-lot issue, estimated/FIFO issue, backflush completion, mixed-mode rejection or sequencing, correction, and stocktake-conflict scenarios.
- Verify the start-versus-movement race in both commit orders, database-trigger bypass rejection, controlled stocktake adjustment allowance, server-side blind response shape, snapshot-hash drift, latest/accepted count transitions, concurrent posting of one actual, and pre/post-completion correction rules.
- Verify completed/skipped/cancelled step plans stop contributing future demand, step hold preserves demand, and completed-step correction does not reactivate it.

### Final Decisions
- Use one `原材料在庫` parent workspace with `実在庫`, `見込在庫`, `発注・入荷`, and `棚卸し` tabs; shared navigation/context does not merge their authoritative data grains.
- Retain `/rawMaterialInventory` as the first-release canonical route with a `tab` query and preserve Material Planning/Purchase Orders URLs through redirects or aliases.
- Name the order receipt entry action `入荷登録` and the final mutation `受入確定`; never add inventory from a status-only or unconfirmed one-click action.
- Enable receipt only for authorized users on open `confirmed`/`partially_received` orders. Support partial and repeated receipts and exactly one destination per submission.
- Prefill immutable PO context, but require review of actual quantity and JST receipt time. Multi-line receipt uses explicit line selection and per-line split lots; extending the existing preview/post RPCs is sufficient and no new receipt RPC is introduced.
- `purchase_order_receipt_post` remains the atomic mutation boundary. Success increases on-hand, reduces confirmed open incoming, reconciles PO status/open quantity, and refreshes all affected workspace tabs.
- Add exactly three stocktake tables in the `public.inv_*` inventory domain: header, scoped position line, and immutable count entry. Composite tenant-safe foreign keys are not required for this release; commands still derive and validate tenant scope.
- First-release stocktake covers all site-held raw-material positions at one inventory-counting site and excludes equipment-held and material-subset cycle counting.
- `棚卸し開始` captures a reconciled blind snapshot and activates a site-position movement freeze. Count submission changes no inventory; reviewed differences post through zero-to-two linked adjustment movements, and post/cancel alone releases the freeze.
- Stocktake start/post/cancel take an exclusive site transaction lock; ordinary inventory-effective commands take the same lock in shared mode before checking the freeze. Database movement-line/status guards enforce the invariant even if a command forgets the early check.
- Blind counting is a server authorization rule, not only a hidden UI column. Counters never receive expected quantity or variance before review authorization.
- Stocktake stores canonical site-held movement-side/projection hashes plus immutable position identity snapshots and revalidates affected-lot consistency at start/post. Lines distinguish the latest count attempt from the accepted final count.
- Keep material actual entry on the batch-step page. Saving `mes.batch_material_actual` is `未反映`; only explicit exact/estimate `使用確定` or the existing backflush completion path creates effective `production_issue` movements.
- Require current batch and step row versions for every material-consumption posting path. Each actual stores one durable issue-movement claim; posted identity is immutable after posting or reversal.
- Simple reversal is limited to uncompleted exact/estimate steps. Completed-step and backflush corrections use an atomic full-event correction that reverses and records replacement usage or an explicit no-use outcome while preserving completed status.
- A linked step in `completed`, `skipped`, or `cancelled` state contributes no future remaining demand. Effective physical consumption is recognized only through durable actual issue/reversal claims; ambiguous legacy linkage makes the projection incomplete rather than being guessed.
- `batch_step_save_execution` and the backflush completion boundary enforce the same locked completion-state matrix; application roles cannot bypass it through direct step-status updates. `使用なし` is stored explicitly with a linked plan and mandatory reason.
- Independent tab loading, fail-closed freeze checks, legacy-route compatibility, and a retained administrative finish/cancel path define degradation/rollback behavior.

### Validation Results
- Cross-check against current Raw Material Inventory, Material Planning, Purchase Orders, estimating-inventory, reconciliation, stored-function versioning, batch material actual, backflush, quantity/UOM, and JST date/time contracts: passed.
- Unified workspace routes, four-tab navigation, stocktake list/workflow, unexpected existing/new lot input, exact/estimate `使用確定`, durable backflush claims, and terminal-step projection behavior are implemented.
- Serialized stocktake freeze, controlled internal posting, server-blind reads, deterministic snapshot evidence, latest-versus-accepted count state, durable consumption claims/outcomes, and reversal/completion correction functions are implemented and compile in deployment order.
- `DB/test/raw_material_stocktake_consumption_contract.sql` passes against local PostgreSQL, including DDL replay, validated claims/outcomes, permissions/version checks, blind admin read, count-key replay, command and old/new movement-side freeze rejection, reviewed variance posting/final quantity, and an exact-use post with one durable issue claim and expected inventory decrement.
- `DB/test/estimating_inventory_contract.sql` passes with durable issue/reversal claim and terminal-step demand coverage.
- Focused ESLint for every changed workspace/batch-step TypeScript/Vue file: passed.
- Vue/TypeScript type-check: passed.
- English/Japanese locale JSON parsing: passed.
- Production build: passed. The pre-existing `>1200 kB` chunk-size advisory remains; the workspace's duplicate eager/dynamic import warning was removed by lazy-loading tab children.
- Scoped trailing-whitespace and changed implementation/spec checks: passed. Repository-wide `git diff --check` still reports the user's pre-existing trailing space in `todo.txt:1457`; that unrelated dirty file was preserved.
- The frontend package defines no unit-test script; the SQL rollback-only contracts are the executable unit/contract coverage for the database changes.

## Active Bug Fix: Material Planning Purchase-Order Draft Creation

### Goal
- Allow a planner to open an editable purchase-order draft from a safe, positive estimating-inventory suggestion even when optional replenishment-policy defaults are incomplete.
- Explain missing planning defaults in the purchase-order editor instead of silently disabling the draft action.

### Scope
- Keep draft creation disabled when projection completeness makes suggestions unsafe or when the suggested base quantity is not positive.
- Stop requiring supplier, purchase UOM, conversion factor, and currency defaults merely to open a draft.
- When purchase-UOM defaults are incomplete, prefill the line in the material base UOM with conversion factor `1`; default missing currency to `JPY`.
- Leave a missing supplier blank so the user must select it before the existing save validation can succeed.
- Show a warning in the purchase-order editor when one or more planning defaults need review.
- Align the estimating-inventory grand design and the Material Planning and Purchase Orders UI documentation with this workflow.

### Non-Goals
- Do not create, submit, confirm, or receive a purchase order automatically.
- Do not bypass projection completeness safeguards or create a draft from a zero/negative suggestion.
- Do not change database tables, RPC signatures, suggestion calculations, purchase-order authorization, or save-time validation.
- Do not infer or persist a replenishment policy from draft-form fallback values.

### Affected Files
- `specs/current-task.md`
- `specs/estimating-inventory-grand-design.md`
- `beeradmin_tail/src/views/Pages/MaterialPlanning.vue`
- `beeradmin_tail/src/views/Pages/PurchaseOrders.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`
- `docs/UI/material-planning.md`
- `docs/UI/purchase-orders.md`

### Data Model / API Changes
- No database or RPC changes.
- Add one route-query flag indicating that planning defaults were incomplete; it is UI-only and is consumed when the draft editor opens.
- Draft prefill continues to use the existing purchase-order form and server command. Save-time supplier, UOM, factor, quantity, and currency validation remains authoritative.

### Validation Plan
- Add focused frontend tests if an existing page-test harness covers these views; otherwise validate through lint, type-check, production build, and browser interaction where the local app/session permits.
- Verify a positive suggestion with complete defaults keeps its purchase-UOM prefill.
- Verify a positive suggestion with incomplete defaults opens a draft using base UOM/factor `1`, missing supplier remains blank, and the review warning is visible.
- Verify incomplete projection data and non-positive suggestions still disable draft creation.
- Run locale JSON parsing and scoped `git diff --check`.

### Final Decisions
- Draft creation is gated only by globally safe suggestions, a positive base-UOM suggestion, and the material base UOM. Supplier and optional purchasing defaults are no longer prerequisites for opening the editor.
- A complete server-provided purchase conversion keeps its purchase UOM, converted suggested quantity, and factor. An incomplete conversion falls back as a unit to base UOM, base suggested quantity, and factor `1`, so the saved line remains dimensionally valid.
- Missing supplier remains blank and existing required-field validation prevents save until the user chooses one. Missing currency uses the existing `JPY` form default.
- A route-only `planning_defaults_missing` flag opens an amber review warning. It does not alter the database payload or persist policy fallback values.
- Projection data issues and non-positive suggestions remain blocked; this fix does not weaken estimation-integrity safeguards.

### Validation Results
- Focused ESLint for `MaterialPlanning.vue` and `PurchaseOrders.vue`: passed with zero warnings.
- Vue/TypeScript type-check: passed.
- Local-test production build: passed; only the existing large-chunk advisory remains.
- English and Japanese locale JSON parsing: passed.
- The frontend package has no unit-test script. Its existing E2E suite was not substituted for focused browser validation.
- Browser validation could not run because the browser runtime reported no available browser backend; the local Vite app was listening on port 5173.
- Scoped `git diff --check` and trailing-whitespace scan: passed.

## Active Remediation Task: Estimating Inventory Integrity Review Findings

### Goal
- Correct every confirmed database, workflow, UI, documentation, and test finding from the final estimating-inventory implementation review.
- Prevent incorrect purchase quantities, duplicate retry effects, unsafe receipt reversals, false remaining-demand reductions, and inventory/order divergence.

### Scope
- Restrict PO receipt reversal to complete PO-linked receipt movements and block reversal while affected lots have effective equipment allocations.
- Make purchase-UOM conversion server-authoritative, convert base-UOM suggestions before draft creation, and preserve immutable conversion snapshots on receipt lines.
- Count only inventory-effective posted actual consumption, protect actual-linked plan identity/UOM changes, and perform conservative legacy actual-to-plan backfill with a migration report.
- Enforce inventory-counting demand/destination sites, preserve tenant-wide fallback-policy scope, include policy-only zero-stock candidates, and correct shortage/delivery-date semantics.
- Keep request keys stable for a form submission across retries, parse receipt datetimes as JST, enforce JPY integer/truncation behavior, and correct multi-line cancellation status derivation.
- Add Material Planning pagination, role-aware mutation actions, explicit lifecycle confirmations, and the documented retry behavior required for first-release safety.
- Align the grand design and operational documentation with the binding site-specific/archive policies and implemented contracts.
- Add regression coverage for every corrected database behavior.

### Non-Goals
- Do not add procurement tables beyond the approved three `mes.proc_*` tables.
- Do not add composite tenant foreign keys, automated ordering, notifications, material substitution, ATP/CTP, or cached/materialized projections.
- Do not redesign the existing batch status enum, raw-material ledger, or equipment-allocation lifecycle.
- Do not add historical estimating-inventory opening balances.

### Affected Files
- `specs/current-task.md`
- `specs/estimating-inventory-grand-design.md`
- `DB/ddl/zz_estimating_inventory.sql`
- `DB/function/116_public.estimating_inventory.sql`
- `DB/function/117_public.procurement_commands.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/test/estimating_inventory_contract.sql`
- `beeradmin_tail/src/views/Pages/MaterialPlanning.vue`
- `beeradmin_tail/src/views/Pages/PurchaseOrders.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`
- `docs/db/estimating-inventory.md`
- `docs/UI/material-planning.md`
- `docs/UI/purchase-orders.md`

### Data Model / API Changes
- Keep the existing three procurement tables and additive inventory/plan linkage columns; strengthen migration logic and command validation without adding a fourth business table.
- Extend projection rows with the effective policy scope/site and calculate policy-only material/site candidates.
- Treat `suggested_order_qty` as base-UOM quantity and convert it to purchase UOM using the validated snapshot before saving a draft line.
- Derive inventory-effective plan consumption from posted movement lines linked through `batch_material_actual_id`; saved material-actual rows alone do not reduce demand.
- Require PO reversal candidates to contain only PO-linked lines from one order receipt and reject effective allocation/downstream-use conflicts.
- Keep command signatures stable; frontend request-key lifecycle and JST serialization change without an RPC signature change.

### Validation Plan
- Apply the estimating migration/functions twice and run the rollback-only estimating-inventory SQL contract when local PostgreSQL is available.
- Add cases for non-PO reversal rejection, active-allocation reversal rejection, validated UOM factors, inventory-counting sites, posted-only consumption, linked-plan mutation rejection, legacy backfill, stable policy scope, multiple partial receipts, and mixed-line cancellation.
- Run focused no-fix ESLint, full Vue type-check, and local-test production build.
- Run scoped and repository `git diff --check`, stored-function version checks, and SQL deployment dry-run where available.

### Final Remediation Decisions
- Remaining demand is reduced only by posted `production_issue` movement lines linked to a durable material actual/plan; draft actual rows are planning inputs only.
- Actual-linked plan step/material/UOM identity is immutable, and posted actual inventory fields cannot be deleted or rewritten through the actual-save command.
- Purchase and policy conversion factors must match the visible UOM-master ratio. Projection supplies a purchase-UOM suggestion separately from its base-UOM quantity, and receipt lines retain the accepted conversion snapshot.
- Demand, policy, PO destination, and receipt destination sites must be active inventory-counting sites. Supplier sites may remain non-inventory external sites.
- Receipt reversal is limited to one complete PO-linked receipt and rejects mixed/non-PO lines, downstream lot use, effective allocations, and insufficient exact balances.
- The planning API supplies pre-shortage delivery, order-by date, and expedite status. The UI preserves fallback-policy scope and uses server pagination.
- Retry-sensitive forms retain request keys for unchanged payloads across failures/timeouts. Receipt local time is interpreted as JST and sent as an ISO instant.
- Tenant members may maintain draft orders; tenant/app admins alone see submit, confirm, cancel, and receive actions. Lifecycle and receipt actions require confirmation.
- JPY values are truncated toward zero before persistence/display. Cancelling a multi-line order preserves `received` status on fully received lines.
- Batch-specific shortage preview/acknowledgement remains deferred; committed batch deletion/modification still changes the next derived projection read atomically.

### Remediation Validation Results
- Locale JSON parse: passed.
- Focused ESLint for `MaterialPlanning.vue` and `PurchaseOrders.vue`: passed with zero warnings.
- Vue type-check: passed.
- Local-test production build: passed; only the existing large-chunk advisory remains.
- Scoped whitespace/diff checks: passed. Repository-wide `git diff --check` is blocked only by pre-existing trailing whitespace in `todo.txt:1457`, outside this task.
- Repository-wide no-fix ESLint was run and reports 77 pre-existing errors in unrelated template/demo files; neither changed planning page is among them.
- SQL contract execution/double-deploy dry-run is pending because no PostgreSQL server responds on local ports 54322 or 5432. The rollback-only contract and stored-function version assertions were updated for execution in the normal database test environment.

### Final Remediation Decisions
- The projection subtracts only posted `production_issue` quantities durably linked to a material actual; draft actual rows never change estimated demand.
- Actual-linked plan step/material/UOM identity is immutable. Posted actual rows cannot be deleted or have inventory identity/quantity/plan linkage rewritten, and planned quantity cannot fall below posted linked consumption.
- Legacy actual migration validates unambiguous snapshot/movement plan identities, validates the new foreign key, explicitly classifies remaining rows as unplanned, and reports linked/backfilled/unresolved counts. The migration is replay-safe.
- Base-UOM suggestion and purchase-UOM suggestion are separate API fields. Policy/order conversion factors are derived from and revalidated against the compatible UOM master; receipt metadata preserves the immutable snapshot.
- Demand, policy, projection, PO destination, and receipt sites must be active inventory-counting sites. Supplier sites remain the existing external supplier-type sites.
- Suggested receipt occurs before same-day demand where possible. The projection returns delivery/order-by dates plus an expedite flag derived from lead time.
- Receipt reversal accepts only a complete, single-order PO receipt matching its header metadata. It locks lots and rejects downstream use, effective allocations, or insufficient inventory/lot quantity before posting an exact `adjustment` compensation.
- Purchase request keys remain stable for unchanged retries and rotate only after success/reset or payload change. JST receipt input is serialized to an offset-bearing ISO instant.
- Tenant members may save drafts; tenant-admin/system-admin users alone see submit, confirm, cancel, and receive actions. Lifecycle and receipt actions require confirmation.
- Tenant-wide fallback-policy edits keep `site_id = null`; Material Planning is server-paginated at 50 rows; JPY price fractions are truncated rather than rounded.
- Batch-specific shortage impact preview/acknowledgement is explicitly deferred and no longer described as delivered phase-1 UI.

### Final Validation
- `DB/test/estimating_inventory_contract.sql`: passed against local Supabase, including two consecutive migration applications inside one rollback transaction.
- `DB/test/equipment_material_unified_management_contract.sql`: passed; optional disposal runtime fixture was unavailable and reported as skipped by the contract.
- `DB/test/phase2_release_blockers_contract.sql`: passed.
- `DB/test/tenant_user_operational_authorization_contract.sql`: passed.
- `npx eslint src/views/Pages/MaterialPlanning.vue src/views/Pages/PurchaseOrders.vue --max-warnings=0`: passed.
- `npm run type-check`: passed.
- `npm run build:localtest`: passed with the existing large-chunk advisory only.
- Scoped `git diff --check` for all remediation files: passed.
- Repository-wide `git diff --check`: only the pre-existing trailing whitespace in `todo.txt:1457` remains outside this task.

## Active Implementation Task: Estimating Inventory and Procurement

## Goal
- Implement the approved estimating-inventory design as a derived, dated material/site projection backed by physical inventory, batch material plans, and conservative expected purchase receipts.
- Make batch-plan changes, cancellation, and deletion immediately visible to the next projection read while preserving history and enforcing optimistic concurrency.
- Provide usable planning and purchase-order screens for the first operational release.

## Scope
- Add the three approved `mes.proc_*` procurement tables, procurement enums, row-version triggers, read-only authenticated RLS, and receipt/reversal linkage on existing inventory movement tables.
- Add `public.mes_batches.row_version`, typed/lifecycle/version fields on `mes.batch_material_plan`, and durable planned/unplanned linkage on `mes.batch_material_actual`.
- Add server-side projection summary/timeline RPCs, batch-plan save, replenishment-policy save, purchase-order save/transition, and PO-aware receipt preview/post/reverse commands.
- Add version-aware batch delete/cancellation wrappers and migrate the Batch List delete flow to them.
- Add Material Planning and Purchase Orders pages with responsive tables/cards, timeline/details, filters, status text, loading/error/empty states, and explicit command confirmation.
- Document the deployed schema, formulas, commands, workflows, permissions, limitations, and UI behavior.

## Non-Goals
- Do not add automatic ordering, notifications, material substitution, lot allocation optimization, or a cached/materialized projection.
- Do not change the existing batch status enum or legacy public batch-delete signatures.
- Do not add composite tenant foreign keys in this release.
- Do not support historical `as_of_date`; phase 1 accepts only the current JST business date.
- Do not count submitted purchase orders in the conservative projection; the optimistic scenario remains deferred.

## Affected Files
- `specs/current-task.md`
- `specs/estimating-inventory-grand-design.md`
- `DB/ddl/zz_estimating_inventory.sql`
- `DB/function/116_public.estimating_inventory.sql`
- `DB/function/117_public.procurement_commands.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/test/estimating_inventory_contract.sql`
- `DB/test/phase2_release_blockers_contract.sql`
- `DB/test/equipment_material_unified_management_contract.sql`
- `DB/test/tenant_user_operational_authorization_contract.sql`
- `beeradmin_tail/src/router/tenant-routes.ts`
- `beeradmin_tail/src/components/layout/AppSidebar.vue`
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `beeradmin_tail/src/views/Pages/MaterialPlanning.vue`
- `beeradmin_tail/src/views/Pages/PurchaseOrders.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`
- `docs/db/estimating-inventory.md`
- `docs/db/function/public.batch_step_save_material_actuals.md`
- `docs/UI/material-planning.md`
- `docs/UI/purchase-orders.md`

## Data Model / API Changes
- Introduce exactly `mes.proc_material_replenishment_policy`, `mes.proc_purchase_order`, and `mes.proc_purchase_order_line`; supplier identity continues to use active supplier-type `public.mst_sites` rows.
- Add trigger-maintained positive row versions to batches, material plans, replenishment policies, order headers, and order lines.
- Add typed material/site/date and soft-retirement fields to material plans. Compatibility triggers resolve typed fields for existing recipe-release writers; new plan commands require typed input.
- Add `batch_material_plan_id` plus an enforced planned/unplanned XOR classification to material actuals.
- Add `purchase_order_line_id` to movement lines and a unique `reversal_of_movement_id` to movement headers.
- Expose JSON RPCs for projection summary/timeline, policy save, batch-plan save, order save/transition, receipt preview/post/reverse, and version-aware batch deletion/cancellation.
- Projection quantities are returned as JSON strings in each material's base UOM. Same-day demand sorts before incoming supply.

## Implementation Decisions
- Ordinary archive/cancellation removes remaining demand because archived batches and batches with `meta.batch_cancellation` are ineligible; a no-history physical delete removes plans through the existing cascade.
- Plan demand date uses `batch_material_plan.planned_use_at`, with a compatibility fallback to batch planned start/end only while legacy rows are repaired.
- Site-specific replenishment policy overrides a tenant-wide material fallback.
- On-hand includes positive/negative `inv_inventory.qty` at inventory-counted sites; quarantine/expiry/equipment-allocation availability refinements remain deferred and are surfaced as limitations.
- Planner/admin authorization uses tenant membership for plan/policy/order draft writes; order submit/confirm/cancel and receiving require tenant admin in this release.
- Confirmed and partially received open quantities are the only expected incoming supply counted by the default projection.

## Validation Plan
- Apply the migration and function files to the local PostgreSQL container and rerun them to verify idempotency.
- Run `DB/test/estimating_inventory_contract.sql` plus batch deletion, raw-material, tenant-authorization, and release-blocker contracts affected by the migration.
- Run focused frontend lint, full frontend type-check, production build, SQL deploy dry-run, stored-function version-comment checks, and `git diff --check`.
- Manually reconcile representative on-hand, demand, incoming, partial receipt, cancellation, reversal, batch edit, and batch deletion scenarios through SQL contract assertions.

## Final Decisions
- Estimating inventory is derived on every read; no mutable estimated-balance table or column was introduced. The implemented formula is current on-hand minus remaining eligible batch-plan demand plus confirmed open purchase supply, at material/site/base-UOM grain.
- Batch and plan triggers advance row versions for every writer. The new batch-plan command checks the batch and every edited plan version in one transaction; omission deletes unreferenced plans and retires history-bearing plans. Version-aware batch delete/cancel wrappers make projection removal atomic with the lifecycle change.
- Material actuals now retain their matched plan ID. Actuals without a match must persist a non-empty unplanned reason, preventing later edits from silently reassigning consumption.
- Procurement uses exactly the three approved `mes.proc_*` tables. Supplier sites and existing audit/idempotency infrastructure are reused; composite tenant foreign keys remain intentionally deferred.
- The canonical purchase open quantity is ordered minus effective received minus cancelled. Receipt reversal uses one typed compensating movement and never deletes posted ledger history; reconciliation errors are rejected without clamping.
- The planning summary and site-specific timeline use identical base-UOM conversion and same-day demand-before-supply ordering. The timeline requires a site in phase 1 so separate-site shortages cannot be hidden by an accidental aggregate.
- Material Planning and Purchase Orders are available from tenant navigation. Draft creation never auto-submits; submit/confirm/cancel/receive remain explicit commands with server-side authorization and row-version checks.

## Validation Results
- Applied `zz_estimating_inventory.sql` twice to local PostgreSQL and recompiled functions 98, 116, and 117 successfully; additive DDL remained idempotent.
- `DB/test/estimating_inventory_contract.sql`: passed and rolled back. It covers schema/RLS/version contracts, current-JST date enforcement, exact batch-plan create/edit/delete effects, converted plan/actual summary-to-timeline reconciliation, PO save/submit/confirm, partial receipt, exact reversal, and cancellation.
- Phase 2 release blockers and tenant operational authorization contracts passed and rolled back. Both equipment-material contracts passed static coverage and retained their existing runtime-fixture skips where reported.
- Focused ESLint for every changed frontend source file passed. Full Vue/TypeScript type-check and the production build passed; the build retains the existing large-chunk advisory.
- The frontend package has no unit-test script. The full repository ESLint scan still reports 77 pre-existing errors in unrelated legacy/demo files; no unrelated lint refactor was included.
- SQL safety patterns and function version comments are covered by the deploy guard and rollback contracts. A normal deploy dry-run cannot list the new SQL files until they are tracked by Git, but the files were applied directly in deployment order and rerun successfully.
- `git diff --check` is clean for the implementation files. The repository-wide check still reports the pre-existing trailing space in the user-owned `todo.txt`, which was left untouched.

## Completed Design Task: Estimating Inventory Grand Design

## Goal
- Define a durable, dated raw-material inventory projection that combines physical on-hand stock, remaining batch demand, and expected purchase receipts.
- Ensure batch creation, material-plan modification, rescheduling, cancellation, archive, and physical deletion are reflected immediately without stale estimated balances.

## Scope
- Define current/on-hand, committed demand, forecast demand, expected incoming, projected available, safety stock, shortage quantity, and first-shortage-date semantics.
- Reuse movement-led inventory and `mes.batch_material_plan`; do not create a second editable inventory balance.
- Define purchase-order, supplier-material, and replenishment-policy records needed for expected receipts and suggested ordering.
- Define server-side summary and timeline read models, authoritative batch mutation boundaries, concurrency behavior, UI workflows, and validation coverage.
- Integrate with the existing safe physical-delete and controlled cancellation designs.
- Define concrete PostgreSQL schemas, columns, constraints, indexes, status transitions, RPC request/response contracts, permissions, and transaction boundaries.
- Define concrete planner, purchaser, receiver, and batch-editor workflows plus page-level UI/UX behavior.
- Resolve review findings for durable plan-to-actual linkage, allocation-safe batch/plan deletion, conservative unresolved-demand migration, and receipt/reversal accounting.
- Resolve the second review findings for additive version-aware batch deletion/cancellation APIs, automatic plan-version increments, explicit projection-completeness output, and exact receipt-reversal arithmetic.
- Resolve the integrity review finding for enforceable plan-retirement/planned-actual constraints; composite tenant relational enforcement is deferred by product decision.
- Keep procurement lean with exactly three new business tables by reusing `public.mst_sites` for suppliers and existing audit infrastructure.
- Resolve final-review findings for procurement row-version advancement, cancelled line quantities, terminal partial-order closure, and safe Phase 1 `as_of_date` semantics.
- Resolve the final integrity findings for canonical open-quantity arithmetic, paired purchasing defaults, concrete procurement RLS, supplier-site eligibility, and destination-scoped receipt posting.

## Non-Goals
- Do not implement database, RPC, frontend, notification, or purchasing changes in this task.
- Do not redesign physical lot/movement accounting or existing batch execution.
- Do not create automatic supplier orders without explicit user confirmation.
- Do not promise lot-level allocation or ATP/CTP optimization in the first release.

## Affected Files
- `specs/current-task.md`
- `specs/estimating-inventory-grand-design.md`

## Data Model / API Changes
- Design-only proposal for purchase orders, purchase-order lines, supplier-material settings, and material/site replenishment policies.
- Design-only proposal for additive estimating-inventory summary/timeline RPCs and transactional batch material-plan mutation commands.
- Estimated inventory remains derived at read time from authoritative source rows; no persisted mutable estimated-quantity column is introduced.
- The design keeps procurement in the existing `mes` schema with `proc_`-prefixed tables/enums, typed relational linkage for material plans and receipts, additive command/read RPCs, and row-version/idempotency requirements.
- `public.mes_batches` gains an automatically maintained positive `row_version`; batch reads return it and all estimating-inventory-sensitive commands require the caller's expected version.
- Additive `*_v2` batch delete/cancellation wrappers preserve current production signatures while requiring batch row versions.
- `mes.batch_material_plan.row_version` advances through a database trigger on every update.
- Purchase receipt reversals gain durable original/reversal movement linkage and use a signed ledger-effective received-quantity formula.
- New relationships use normal ID foreign keys plus server-side tenant validation and existing RLS; composite tenant keys/FKs are outside the current scope.
- New tables are limited to `mes.proc_purchase_order`, `mes.proc_purchase_order_line`, and `mes.proc_material_replenishment_policy`; no separate supplier, supplier-material, command-audit, or PostgreSQL schema is introduced.
- All three procurement tables use automatic row-version triggers; order lines store cancelled quantity/audit fields; order headers store durable closure fields.
- Procurement tables use explicit tenant-select RLS and RPC-only writes; supplier eligibility uses the `SUPPLIER` site-type registry key; receipt commands accept only one destination site per posted movement.

## Validation Plan
- Review the proposal against raw-material inventory, MES execution, batch deletion/cancellation, quantity/UOM, date/time, and stored-function-versioning contracts.
- Verify every demand-changing batch event has an explicit projection consequence.
- Verify sample timelines for create, edit, reschedule, cancel/delete, partial receipt, late receipt, UOM conversion, and concurrent edits.
- Run Markdown/reference checks and `git diff --check` for this documentation-only task.

## Final Decisions
- See `specs/estimating-inventory-grand-design.md` for the approved design baseline; its release-one policy decisions are resolved.
- This completed design stage was documentation-only when approved. Its implementation and validation status are recorded in the active task above.
- Existing batch status values are complete and must not be changed for estimating inventory; projection maps the deployed `planned`, `ready`, `in_progress`, `hold`, and `finished` values and uses existing cancellation/archive metadata separately.
- Material actuals gain a durable plan FK, with staged backfill, server-side tenant validation, and an explicit unplanned-consumption exception.
- Any equipment-material allocation makes a batch history-bearing; active allocations block cancellation/plan retirement, while terminal references preserve audit through soft retirement.
- Unresolved committed demand makes projection incomplete and suppresses safe status and ordering suggestions until repaired.
- Procurement receipts extend the existing `purchase` movement workflow with durable PO-line linkage, idempotent posting, and compensating reversal rather than deleting posted receipts.
- Batch optimistic concurrency uses `public.mes_batches.row_version`, incremented by a database trigger on every update so legacy and new backend writers cannot bypass version advancement.
- Existing batch delete/cancellation functions remain compatible; version-aware behavior is introduced through new version-1 wrapper RPCs and clients migrate explicitly.
- Projection responses expose completeness and unresolved-demand counts at envelope level; incomplete committed demand disables safe severity and suggestions.
- Active/retired plan state and planned/unplanned actual classification are enforced with staged PostgreSQL check constraints, not documentation-only rules.
- Composite tenant-safe relational constraints are deferred. Command RPCs must still derive the tenant server-side and validate ownership before writes; existing RLS remains enabled.
- Suppliers reuse supplier-type `public.mst_sites` rows. Supplier-specific purchasing defaults live in the material/site replenishment policy and are snapshotted onto purchase-order lines.
- Phase 1 projections accept only the current JST business date as `as_of_date`; historical as-of projection is deferred until movement-derived opening balances are specified.
- Partially received orders with cancelled remainder become durably closed through `closed_at`/`closed_by`, while retaining `partially_received` as their receipt status.
- The only open-quantity formula is ordered minus effective received minus cancelled, without clamping reconciliation errors.
- Replenishment purchase-UOM/conversion and price/currency defaults are stored as complete pairs or both null.

## Active Implementation Task: Recipe and Batch Creation/Edit Site UX

## Goal
- Keep the new-recipe dialog focused on the two user-entered identifiers while applying the supported recipe defaults internally.
- Prevent batch creation from offering or accepting a recipe whose selected current version is not approved.
- Store the batch manufacturing/source site as a canonical batch field and make it editable from Batch Edit.

## Scope
- Remove recipe category, industry, and schema-key inputs from the New Recipe modal; new recipes continue to use the existing craft-beer industry and `recipe_body_v2` schema defaults, with no category.
- Filter the Batch Add recipe selector to active recipes whose current version is approved and repeat that approval check immediately before creation.
- Never satisfy the confirmation-time approval check from the cached selector options; refetch the active recipe header and its exact current version from the tenant-scoped recipe tables.
- Lock and pin the approved flat-recipe version selected by `create_batch_from_recipe_release` so the delegated legacy release cannot resolve a different current version during the same transaction.
- Add nullable `public.mes_batches.manufacturing_site_id`, tenant-safe site validation, compatibility backfill from existing batch meta, a foreign key, and a tenant/site lookup index.
- Persist the selected site through both recipe-release functions, the Batch Add compatibility update, `batch_save`, and the actual-yield save path.
- Add a manufacturing/source-site selector to Batch Edit and prefer the canonical column in batch execution/material consumers while retaining legacy meta fallback.
- Load the general Batch Edit active-site selector independently from the brewery site-type definition; resolve system/tenant brewery definitions deterministically only for the actual-yield selector.
- Update current UI/function documentation and contract coverage.

## Non-Goals
- Do not remove recipe category, industry, or schema metadata from recipe storage or from copy/edit workflows.
- Do not make a manufacturing site mandatory for existing or new batches.
- Do not remove legacy `meta.manufacturing_site_id` / `meta.source_site_id` compatibility keys in this release.
- Do not refactor unrelated batch, recipe, inventory, or equipment behavior.

## Affected Files
- `specs/current-task.md`
- `DB/ddl/mes_batches.sql`
- `DB/function/11_public.batch_save.sql`
- `DB/function/72_public.batch_step_complete_backflush.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/100_public.batch_step_post_inventory_outputs.sql`
- `DB/function/101_public.create_batch_from_recipe_release.sql`
- `DB/function/105_public.create_batch_from_recipe_tree_release.sql`
- `DB/test/batch_recipe_release_authorization_contract.sql`
- `DB/test/batch_manufacturing_site_contract.sql`
- `DB/test/phase2_release_blockers_contract.sql`
- `DB/test/tenant_user_operational_authorization_contract.sql`
- `DB/test/equipment_operations_foundation_contract.sql`
- `beeradmin_tail/src/views/Pages/RecipeList.vue`
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/views/Pages/BatchPacking.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`
- `docs/UI/mes/recipelist.md`
- `docs/UI/batchlist.md`
- `docs/UI/batchedit.md`
- `docs/UI/batch_step_execution.md`
- `docs/db/function/public.batch_save.md`
- `docs/db/function/public.create_batch_from_recipe_release.md`
- `docs/db/function/public.create_batch_from_recipe_tree_release.md`
- `docs/db/function/stored-function-error-catalog.md`
- `docs/db_table_crud_matrix.csv`
- `docs/db_table_level_crud_matrix.csv`

## Data Model / API Changes
- `public.mes_batches.manufacturing_site_id uuid NULL` references `public.mst_sites(id)`; existing valid same-tenant UUID values are copied from batch meta without making deployment depend on every legacy meta value being valid.
- `batch_save(uuid, jsonb)` accepts `manufacturing_site_id`, validates a changed non-null value as an active tenant-owned site, preserves unchanged historical references to sites later deactivated, and supports explicitly clearing it with JSON null.
- Both JSON recipe-release RPCs accept `manufacturing_site_id` (with `source_site_id` as an input alias), validate it within the tenant, and persist it in both the canonical column and compatibility meta.
- The flat recipe-release RPC locks the selected recipe header/version and passes the validated `version_no` to the legacy release function, guaranteeing that approval validation and released snapshot refer to the same version.
- Backflush, material-actual, output-posting, and frontend site resolution prefer the canonical column, then fall back to compatible meta keys.

## Validation Plan
- Apply the additive batch DDL and changed stored functions to local PostgreSQL.
- Run the batch recipe-release authorization contract plus related Phase 2, equipment-material, and tenant-authorization SQL contracts.
- Run focused frontend lint, full frontend type-check, and production build.
- Run the SQL deploy dry-run, stored-function version checks, and `git diff --check`.

## Final Decisions
- New Recipe exposes only recipe code and name. Category is stored as `NULL`; craft-beer industry and `recipe_body_v2` remain explicit internal defaults. Copy/edit workflows retain their metadata controls.
- Batch Add lists only active recipe headers whose current version is approved, and confirmation refetch/validation rejects a stale or newly unapproved selection before release.
- Flat release holds a shared lock on the selected recipe header/version and delegates using the validated version number, preventing current-version races.
- `mes_batches.manufacturing_site_id` is the nullable canonical batch site. Existing valid same-tenant meta site references are backfilled; the foreign key is `NOT VALID` so deployment does not scan/reject unrelated legacy rows.
- New site selections must be active and tenant-owned. An unchanged historical site remains saveable after deactivation and is shown as inactive on Batch Edit; users may replace or clear it.
- Recipe release, batch editing, actual-yield registration, backflush, material actuals, intermediate outputs, step execution, and packing now prefer the canonical column. Meta site keys remain synchronized compatibility mirrors/fallbacks.
- Batch Edit always loads its general active-site choices even when the brewery type definition is missing or ambiguous; brewery-only choices use a deterministic tenant override/system fallback.
- The deploy-blocked `GRANT ALL` statements in `mes_batches.sql` were replaced with scoped authenticated CRUD and no anonymous table access.

## Validation Results
- Review remediation applied `create_batch_from_recipe_release` version 6 locally; the release authorization contract verified the shared lock and pinned version-number delegation and passed with rollback.
- Batch Add confirmation now performs tenant-scoped fresh header/current-version queries with active/approved filters; no cached recipe option can satisfy confirmation.
- Batch Edit general-site loading is independent of brewery registry resolution, and brewery candidates resolve newest tenant override before newest system fallback.
- Focused ESLint, full frontend type-check, production build, SQL deploy dry-run, and `git diff --check` passed for the remediation. The build retains the existing large-chunk advisory.
- Applied the additive DDL and function versions locally, then reran the deployment successfully to verify idempotency. The first migration backfilled 52 local batch rows from valid same-tenant meta site references.
- `DB/test/batch_manufacturing_site_contract.sql`: passed set/mirror/clear behavior and schema/FK/index assertions, then rolled back.
- Batch recipe-release authorization, Phase 2 release blockers, tenant operational authorization, and equipment-operations contracts passed and rolled back.
- Equipment-material contract passed static coverage and retained its existing runtime-fixture skip.
- Focused ESLint for all touched Vue files, full frontend type-check, production build, SQL deploy dry-run, and `git diff --check`: passed. The build retains the existing large-chunk advisory.
- The repository has no frontend unit-test script. The full repository lint command still reports 77 pre-existing errors in unrelated legacy/demo files; focused lint for every changed Vue file is clean.

## Active Implementation Task: Root-Lot Deployment Dependency Repair

## Goal
- Make the durable root-lot schema migration safe to rerun after a partial or manually resumed deployment.
- Prevent `lot_root_lot_index.sql` from failing when the target database has not yet received the `root_lot_id` column migration.

## Scope
- Make `DB/ddl/lot_root_lot_index.sql` independently install the additive `root_lot_id` column, comment, foreign-key/check constraints, validation trigger, and concurrent lookup index.
- Keep `DB/ddl/lot.sql` responsible for base-table bootstrap and the additive column only; keep root-lot invariants in one canonical migration file.
- Extend the rollback-only root-lot contract to assert the migration-owned constraints, trigger, and index.

## Non-Goals
- Do not backfill historical lot rows.
- Do not change root-lot propagation or inventory-search behavior.
- Do not change general SQL deployment phase ordering.

## Affected Files
- `specs/current-task.md`
- `DB/ddl/lot.sql`
- `DB/ddl/lot_root_lot_index.sql`
- `DB/test/root_lot_identity_contract.sql`

## Data Model / API Changes
- No new model or API surface beyond the existing nullable `public.lot.root_lot_id` design.
- The root-lot migration becomes self-contained and safe when applied to a legacy `public.lot` table.

## Validation Plan
- Apply `lot_root_lot_index.sql` to a temporary database whose `public.lot` table lacks `root_lot_id`, then verify the column, constraints, trigger, and valid concurrent index exist.
- Rerun the migration to verify idempotency.
- Run `DB/test/root_lot_identity_contract.sql` and the related Phase 2/reconciliation contracts.
- Run SQL deployment dry-run, shell syntax checks, and `git diff --check`.

## Final Decisions
- `lot_root_lot_index.sql` is the canonical independently rerunnable root-lot migration. It installs the additive column, comment, constraints, validation trigger, and partial lookup index.
- Normal deployment creates the lookup index concurrently. Rollback-only contracts set `skip_root_lot_concurrent_index` so the same migration creates the index transactionally and remains self-contained.
- `lot.sql` retains the base table definition and additive column bootstrap but no longer duplicates the root-lot constraints or trigger.
- General SQL phase/path ordering is unchanged; the repair removes the index file's hidden prerequisite on successful prior execution of `lot.sql`.

## Validation Results
- Reproduced the reported prerequisite state in isolated database `beer_root_lot_migration_test` with a legacy `public.lot` table lacking `root_lot_id`.
- Applied `lot_root_lot_index.sql` twice successfully. Verification returned one column, two constraints, one validation trigger, and one ready/valid concurrent index; the temporary database was removed afterward.
- Applied the repaired migration idempotently to local Supabase PostgreSQL.
- `DB/test/root_lot_identity_contract.sql`, `DB/test/inventory_reconciliation_contract.sql`, and `DB/test/phase2_release_blockers_contract.sql`: passed and rolled back.
- `DB/test/equipment_material_contract.sql`: passed static coverage and retained its existing runtime-fixture skip.
- SQL deploy dry-run from `HEAD` lists `lot.sql` before `lot_root_lot_index.sql`.
- Deploy-script `bash -n`, frontend `npm run type-check`, and `git diff --check`: passed.

## Active Implementation Task: Durable Root-Lot Identity

## Goal
- Preserve an immutable, directly searchable reference from every generated child lot to its ultimate original/root lot.
- Let users find generated lots by either the current `lot_no` or the root lot's `lot_no` without changing existing lot-code generation or UUID identity.
- Introduce the field without rewriting existing production rows or breaking current callers.

## Scope
- Add nullable `public.lot.root_lot_id`; `NULL` means a root lot or a legacy row not yet backfilled.
- Enforce immutable, same-tenant ultimate-root references for newly assigned roots, serialize concurrent lineage assignment, and index `(tenant_id, root_lot_id)`.
- Populate child roots as `coalesce(source.root_lot_id, source.id)` in filling, product movement, and unpacking.
- Keep produce, raw-material receipt, and intermediate-output lots as roots with `root_lot_id = NULL`.
- Return `root_lot_id` / `root_lot_no` from `inventory_lot_balance_search` and match root lot numbers in its keyword filter.
- Include root lot numbers in produced-beer inventory and inventory-search keyword indexes.
- Add rollback-only contract coverage for schema integrity, root propagation, and root-code search.

## Non-Goals
- Do not change current automatic `lot_no` suffix generation.
- Do not make `root_lot_id` mandatory.
- Do not bulk-backfill all historical rows during deployment.
- Do not replace immediate parent/child traceability in `lot_edge`.
- Do not use `lot_no` as system identity; `lot.id` remains canonical.

## Affected Files
- `specs/current-task.md`
- `DB/ddl/lot.sql`
- `DB/ddl/lot_root_lot_index.sql`
- `DB/function/43_public.product_filling.sql`
- `DB/function/44_public.product_move.sql`
- `DB/function/71_public.product_unpacking.sql`
- `DB/function/106_public.inventory_read_models.sql`
- `DB/test/root_lot_identity_contract.sql`
- `DB/test/inventory_reconciliation_contract.sql`
- `DB/test/equipment_material_contract.sql`
- `DB/test/phase2_release_blockers_contract.sql`
- `beeradmin_tail/src/composables/useProducedBeerInventory.ts`
- `beeradmin_tail/src/views/Pages/ProducedBeerInventory.vue`
- `beeradmin_tail/src/components/inventory/InventorySearchModal.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`
- `docs/db/function/ProductFilling.md`
- `docs/db/function/ProductMove.md`
- `docs/db/function/ProductUnpacking.md`
- `docs/db/function/public.inventory_lot_balance_search.md`
- `docs/db/function/stored-function-error-catalog.md`
- `docs/db_table_crud_matrix.csv`

## Data Model / API Changes
- `public.lot.root_lot_id uuid NULL` references another `public.lot.id`; a trigger enforces same-tenant, ultimate-root, and immutability rules.
- Root/original lots store `NULL`; generated descendants store the ultimate root UUID, never merely the immediate parent.
- `inventory_lot_balance_search(jsonb)` rows add nullable `root_lot_id` and `root_lot_no`; keyword matching includes `root_lot_no`.

## Validation Plan
- Apply the additive DDL, concurrent partial index, and changed functions to local PostgreSQL.
- Run rollback-only root-lot, reconciliation, equipment-material, Phase 2, and authorization SQL contracts.
- Verify a generated child inherits an existing source root and root-code keyword search returns the child.
- Run focused frontend lint, type-check, production build, deployment dry-run, and touched-file whitespace checks.

## Final Decisions
- `lot.id` remains the canonical identity and current `lot_no` generation is unchanged. `root_lot_id` is an additional durable search/lineage field.
- Root lots and untouched historical rows keep `root_lot_id = NULL`; no deployment-time backfill or table rewrite is performed.
- Filling, movement, and unpacking descendants store the ultimate original UUID with `coalesce(source.root_lot_id, source.id)`. Immediate parentage remains in `lot_edge`.
- Once non-null, root identity is immutable. It must reference an existing same-tenant root, cannot reference itself or a descendant, and a referenced root cannot later be promoted into a descendant.
- Advisory transaction locks serialize child attachment with legacy-row root assignment so concurrent writes cannot violate ultimate-root identity.
- The foreign key and self-check are installed `NOT VALID`: new writes are enforced without scanning or rejecting legacy rows during deployment.
- The partial `(tenant_id, root_lot_id)` lookup index is deployed separately with `CREATE INDEX CONCURRENTLY` to avoid blocking normal lot writes during its build.
- Inventory search returns both current and root lot fields and matches either lot number. Produced-beer inventory displays the root lot only when it differs from the current lot.

## Validation Results
- Applied `lot.sql`, the concurrent root-lot index, and function versions `product_filling` 6, `product_move` 11, `product_unpacking` 4, and `inventory_lot_balance_search` 5 to local Supabase PostgreSQL.
- `DB/test/root_lot_identity_contract.sql`: passed with missing/self/cross-tenant/non-root references, immutability, referenced-root promotion, and root-code search coverage.
- Inventory reconciliation, Phase 2 release blocker, equipment material, equipment operations, and tenant authorization rollback-only contracts passed. The equipment-material runtime fixture retained its existing skip because no suitable local fixture exists.
- Both local administrator tenants remain reconciled with `mismatch_count = 0`; no inventory adjustment or lot backfill was posted.
- Concurrent index inspection reports `indisvalid = true` and `indisready = true`.
- Focused frontend ESLint, frontend type-check, and production build passed; the build retains only the existing large-chunk advisory.
- SQL deployment dry-run from `main` and touched-file `git diff --check` passed.
- No frontend unit-test script exists in `beeradmin_tail/package.json`; changed behavior is covered by the SQL contract and frontend static/build checks.

## Active Implementation Task: Legacy Produced-Lot Ledger Reconciliation

## Goal
- Prevent produced-beer and packaged-lot inventory from existing only in `lot` / `inv_inventory` projections.
- Make future brew-production and filling movements carry enough canonical lineage for movement-derived balances.
- Provide auditable, hash-reviewed adjustment commands for genuine historical differences after lineage/status normalization.

## Scope
- Update the movement-led read model to recognize optional line metadata `src_lot_id` and `dst_lot_id`, while retaining `inv_movement_lines.lot_id` / legacy `meta.lot_id` fallback compatibility.
- Update `product_produce(jsonb)` so a production receipt has no source site and its line carries the newly created lot ID canonically.
- Update `product_filling(jsonb)` so output lines identify the consumed source lot and produced destination lot separately; loss lines are source-only.
- Update production/filling rollback movements with the inverse source/destination lot lineage so rollback cannot reintroduce ledger drift.
- Update product-move and product-move rollback lines with destination/source lot lineage; legacy movement destinations remain derivable from their `lot_edge` links.
- Compare only inventory-counting sites during reconciliation, matching the durable `inv_inventory` projection rule.
- Treat a `void` movement as ledger-effective only when it names an existing posted reversal; this preserves the original-plus-inverse pair while excluding ordinary void records.
- Resolve legacy loss/rollback line roles and lot metadata (`restore_to_source_lot_id`, rollback lot IDs) before falling back to `lot_edge` and canonical line identity.
- Update the movement-led ledger detail to emit distinct source and destination rows when a transformation changes lot identity at one site.
- Add tenant-admin reconciliation preview/execute commands with a deterministic preview hash, required reason/request key, idempotency, row locks, and adjustment movements that move the ledger to the reviewed `inv_inventory` projection.
- Reuse the existing reconciliation report and require an exact fresh preview hash before repair.
- Re-run the reviewed local tenant after status/lineage correction; post no reconciliation adjustment when the corrected ledger already matches the projection, and verify the cutover gate passes.
- Add rollback-only SQL coverage for production/filling lineage and reconciliation command safety.

## Non-Goals
- Do not infer or rewrite the original historical production/filling movements.
- Do not change current lot or projection quantities during reconciliation; adjustment movements bring the ledger to the reviewed projection.
- Do not perform UOM conversion.
- Do not treat intermediate-output status as the cause of these legacy rows.
- Do not auto-repair every tenant during deployment.

## Affected Files
- `specs/current-task.md`
- `DB/function/42_public.product_produce.sql`
- `DB/function/43_public.product_filling.sql`
- `DB/function/45_public.product_produce_rollback.sql`
- `DB/function/47_public.product_filling_rollback.sql`
- `DB/function/44_public.product_move.sql`
- `DB/function/48_public.product_move_rollback.sql`
- `DB/function/106_public.inventory_read_models.sql`
- `DB/function/115_public.inventory_reconciliation_commands.sql`
- `DB/test/inventory_reconciliation_contract.sql`
- `DB/test/phase2_release_blockers_contract.sql`
- `DB/test/equipment_material_contract.sql`
- `docs/db/function/public.inventory_lot_balance_search.md`
- `docs/db/function/public.inventory_movement_ledger_get.md`
- `docs/db/function/public.inventory_reconciliation_get.md`
- `docs/db/function/stored-function-error-catalog.md`
- `docs/db/function/ProductProduce.md`
- `docs/db/function/ProductFilling.md`
- `docs/db/function/ProductMove.md`
- `docs/db/function/ProductMoveRollback.md`

## Data Model / API Changes
- No new physical table is required.
- Movement lines may carry UUID strings in `meta.src_lot_id` and `meta.dst_lot_id`; `meta.inventory_direction = source_only|destination_only` suppresses the opposite side when needed.
- `inventory_reconciliation_preview(jsonb)` returns mismatch rows plus `preview_hash`.
- `inventory_reconciliation_execute(jsonb)` requires `preview_hash`, `request_key`, and `reason`, posts idempotent adjustment movements, refreshes no projection quantities, and returns the post-repair reconciliation result.

## Validation Plan
- Apply changed functions to local PostgreSQL.
- Run the new rollback-only reconciliation contract plus existing Phase 2, equipment, and authorization contracts.
- Verify new production/filling movement lines resolve the correct source/destination lots.
- Re-run the local reviewed preview and verify `inventory_cutover_assert_reconciled()` succeeds without posting an adjustment when no genuine difference remains.
- Run SQL deployment dry-run and touched-file whitespace/version checks.

## Final Decisions
- The original mismatch was not caused by intermediate batch status and did not require historical inventory mutation.
- A void movement remains ledger-effective only when `meta.reversed_by_movement_id` resolves to an existing posted reversal. The original and compensating movement are then both counted; arbitrary void records remain excluded.
- Legacy movement sides resolve from explicit `src_lot_id` / `dst_lot_id`, legacy rollback/loss keys, `lot_edge`, then canonical/legacy line lot identity.
- Reconciliation only compares inventory-counting sites, matching the `inv_inventory` projection boundary.
- Future produce, filling, move, and rollback commands persist explicit side lineage and one-sided direction metadata where applicable.
- The admin preview/execute command remains available for genuine drift, but no local adjustment was posted because the corrected ledger reconciled exactly.

## Validation Results
- `DB/test/inventory_reconciliation_contract.sql`: passed, including stale-hash rejection, idempotent execution, projection immutability, legacy edge derivation, one-sided lineage, and void-original/posted-reversal pairing.
- `DB/test/phase2_release_blockers_contract.sql`: passed.
- `DB/test/equipment_material_contract.sql`: passed static coverage; the pre-existing runtime section skipped because no suitable fixture was available.
- `DB/test/equipment_operations_foundation_contract.sql`: passed.
- `DB/test/tenant_user_operational_authorization_contract.sql`: passed.
- Both local tenants that previously reported drift now return `mismatch_count = 0`; `inventory_cutover_assert_reconciled()` passes for both.
- Confirmed that no `INVENTORY_RECONCILIATION` adjustment was posted for the local legacy repair request.
- Focused frontend ESLint, frontend type-check, and production build passed; the build retains only the existing large-chunk advisory.
- SQL deployment dry-run, shell syntax check, and touched-file `git diff --check` passed.
- No frontend unit-test script exists in `beeradmin_tail/package.json`; rollback-only SQL contracts provide the changed-behavior coverage.

## Active Implementation Task: Phase 2 Release-Blocker Remediation

## Goal
- Close the Phase 2 release blockers found by the `phase2` versus `main` review.
- Prevent authenticated clients from bypassing execution RPC validation.
- Make reservation adjacency, assignment timing, equipment-code identity, step cancellation, and concurrent editing follow their documented contracts.
- Prevent inventory-ledger cutover when projection and movement-derived balances have not been reconciled.

## Scope
- Add a positive `row_version` to `mes.batch_step`, bump it for every step mutation, expose it to the execution page, and require `expected_row_version` for execution, material-actual replacement, and equipment-assignment replacement saves.
- Return the new authoritative `row_version` from all three save RPCs and refresh the execution-page version after every successful write.
- Revoke authenticated direct INSERT/UPDATE/DELETE privileges on execution-owned tables after confirming current frontend callers use RPCs for mutation; retain tenant-scoped SELECT access.
- Validate multi-step reservation adjacency by the ordered position of steps within the batch, not by arithmetic differences between `step_no` values; normalize persisted step IDs into batch order.
- Use half-open `[start,end)` ranges for equipment-assignment overlap validation.
- Allow duplicate `equipment_code` values within a tenant by removing both the table uniqueness constraint and normalized RPC duplicate rejection; equipment UUID remains the identity.
- Treat `cancelled` as a terminal execution transition that records an end timestamp, optionally readies the next ordered step, and finishes the batch when every step is terminal.
- Add a tenant-scoped inventory reconciliation read model that reports projection-versus-ledger differences and a cutover assertion that fails while drift exists.
- Add deterministic SQL contract coverage for privileges, non-unit step numbering, reversed reservation input order, half-open boundaries, duplicate equipment codes, cancellation progression, and stale-write rejection.

## Non-Goals
- Do not silently manufacture historical inventory movements or choose correction quantities on behalf of operators.
- Do not change quantity/UOM semantics or permit implicit UOM conversion.
- Do not redesign reservation persistence into one row per step.
- Do not add optimistic versions to unrelated master or batch tables.
- Do not refactor unrelated Phase 2 functions or frontend sections.

## Affected Files
- `specs/current-task.md`
- `DB/ddl/mes_recipe.sql`
- `DB/ddl/mst_equipment.sql`
- `DB/function/72_public.batch_step_complete_backflush.sql`
- `DB/function/73_public.batch_step_save_equipment_assignments.sql`
- `DB/function/97_public.batch_step_save_execution.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/103_public.batch_step_complete_backflush_release.sql`
- `DB/function/106_public.inventory_read_models.sql`
- `DB/function/108_public.batch_step_manual_create.sql`
- `DB/function/112_public.equipment_operations_foundation.sql`
- `DB/function/114_public.batch_step_save_supporting_records.sql`
- `DB/test/tenant_user_operational_authorization_contract.sql`
- `DB/test/equipment_operations_foundation_contract.sql`
- `DB/test/phase2_release_blockers_contract.sql`
- `docs/db/function/public.batch_step_save_execution.md`
- `docs/db/function/public.batch_step_save_material_actuals.md`
- `docs/db/function/public.equipment-operations-foundation.md`
- `docs/db/function/public.inventory_lot_balance_search.md`
- `docs/db/function/public.inventory_reconciliation_get.md`
- `docs/db/function/stored-function-error-catalog.md`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`

## Data Model / API Changes
- `mes.batch_step.row_version bigint NOT NULL DEFAULT 1 CHECK (row_version > 0)` is added and automatically incremented on updates.
- `batch_step_save_execution(uuid,jsonb)` requires `p_patch.expected_row_version` and returns `row_version`.
- `batch_step_save_material_actuals(uuid,jsonb)` and `batch_step_save_equipment_assignments(uuid,jsonb)` now require an object payload shaped as `{ "expected_row_version": number, "rows": [] }` and return `row_version`.
- `inventory_reconciliation_get(jsonb)` reports ledger/projection drift without mutating inventory.
- `inventory_cutover_assert_reconciled()` rejects cutover while projection/ledger mismatches remain; balance reads remain available for diagnosis and explicit remediation.
- `batch_step_save_execution_logs(uuid,jsonb)` and `batch_step_save_deviations(uuid,jsonb)` replace the final direct execution-page writes and participate in batch-step optimistic versioning.
- `batch_step_manual_delete(uuid,jsonb)` replaces direct step deletion, requires tenant admin plus `expected_row_version`, and rejects history-bearing steps.
- `equipment_code` is a non-unique display/business code; `mst_equipment.id` remains the stable identifier.

## Validation Plan
- Apply the changed DDL/functions to local PostgreSQL.
- Run rollback-only authorization, equipment foundation, equipment material, and Phase 2 blocker contracts.
- Verify authenticated mutation privileges are absent and SELECT privileges remain.
- Run focused frontend ESLint, frontend type-check, and production build.
- Run the SQL deployment dry-run from `main` and `git diff --check` on touched files.
- Update this section with final implementation decisions and exact validation results.

## Final Decisions
- `mes.batch_step.row_version` is the shared optimistic concurrency token for step execution plus replace-all material, assignment, log, and deviation collections. Every successful collection write bumps and returns it.
- Backflush completion requires the same expected version so the completion path cannot bypass stale-editor detection.
- Browser roles are read-only for step execution, plan/actual, assignment/reservation, log, and deviation tables. The remaining direct step-delete and log/deviation callers were migrated to command RPCs before revocation.
- Manual step deletion is tenant-admin-only, versioned, and limited to `open`/`ready` steps without execution or inventory history; deleting the current ready step promotes the next open step.
- Reservation adjacency uses ordered-row position and normalizes caller IDs, so sparse `10/20/30` numbering and reversed selection order are supported.
- Equipment assignment occupancy uses half-open `[start,end)` ranges, allowing exact back-to-back use.
- Equipment codes are non-unique display/business values. Both the exact table constraint and legacy normalized unique index/RPC check are removed; UUID remains identity.
- Cancellation records an end timestamp, readies the next ordered open step when requested, and participates in all-terminal batch completion.
- Inventory reconciliation is read-only and tenant-admin-scoped. Cutover must call `inventory_cutover_assert_reconciled()`; corrections remain explicit audited inventory transactions rather than synthetic migration history.

## Validation Results
- Applied all changed DDL/functions successfully to local Supabase PostgreSQL.
- `DB/test/phase2_release_blockers_contract.sql`: passed with runtime coverage for read-only authenticated privileges, optimistic conflicts across execution/material/assignment collections, half-open assignment boundaries, command-only log/deviation saves, command-only step deletion, cancellation progression/batch finish, and inventory cutover assertion.
- `DB/test/equipment_operations_foundation_contract.sql`: passed, including duplicate equipment codes, sparse `10/20/30` steps, reversed selection normalization, persistence, and non-consecutive rejection.
- `DB/test/tenant_user_operational_authorization_contract.sql`: passed.
- `DB/test/equipment_material_contract.sql`: passed static checks; its pre-existing runtime section skipped because no suitable local fixture was available.
- Focused ESLint for `BatchEdit.vue` and `BatchStepExecution.vue`: passed.
- Frontend type-check and production build: passed; build retains only the existing large-chunk advisory.
- SQL deployment dry-run from `main`: passed.
- Touched-file `git diff --check`: passed.
- No frontend unit-test script exists in `beeradmin_tail/package.json`.
- Repository-wide ESLint still fails on the existing baseline of 2,982 errors, dominated by generated `playwright-report` assets and unrelated legacy files; changed Vue files pass focused lint.
- Local inventory cutover remains intentionally blocked: reconciliation reports 3 legacy positions totaling 2,955 L of projection-versus-ledger difference (`BBTEST_002`, `B0001_001`, `BBTEST`). No inventory quantities were mutated by this task.

## Active Implementation Task: Equipment Reservation And Step Execution UX Fixes

## Goal
- Remove archived batches from equipment reservation selection.
- Let one equipment reservation cover a user-selected consecutive range of batch steps.
- Make equipment assignment and material/output editing on the step execution page faster and easier to scan.

## Scope
- Filter `mes_batches.archived_at IS NULL` when loading reservation-dialog batch choices.
- Add multi-select consecutive batch steps for batch reservations; persist the ordered step IDs in reservation metadata and retain the first selected step in `batch_step_id` for compatibility.
- Present batch-step selection as a compact dropdown with checkbox rows and `select all` / `clear all` actions at the top.
- Distinguish partial step rows discovered while rendering the board from a fully loaded batch step list, so opening the reservation modal always fetches every step in the selected batch.
- Validate selected step IDs server-side as same-tenant, same-batch, unique, and consecutive by `step_no`.
- Make multi-step reservations visible only on the selected execution steps.
- Add a one-click action to prepare assignments from all currently unlinked reservations and clarify assignment creation copy.
- Remove the four equipment-assignment summary cards (`required`, `reserved`, `in use`, and `mismatch`) from the step execution section header area.
- Hide the assignment-role field from equipment assignment cards while retaining the existing `main`/`aux` default in saved payloads.
- Default a new assignment's end timestamp to 24 hours after its start timestamp, including rows prepared from reservations.
- Compact equipment assignment cards by reducing padding/gaps and placing the editable controls in one desktop row.
- Replace the two-line assignment-note textarea with a single-line input limited to 120 characters.
- Hide the `planned equipment requirements` panel from the step execution equipment-assignment section.
- Remove explanatory helper notes beneath section titles and action toolbars throughout the step execution page.
- Rename the Japanese step material heading from `原材料計画 / 実績` to `材料計画 / 実績`.
- Keep each output-material row visually single-line by rendering material controls and destination controls horizontally.

## Non-Goals
- Do not create one overlapping reservation row per selected step.
- Do not change reservation time arithmetic or infer separate start/end timestamps from planned step durations.
- Do not redesign reservation/assignment database ownership, lifecycle transitions, or execution RPC authorization.
- Do not change material/output persistence payloads.

## Affected Files
- `specs/current-task.md`
- `specs/equipment-schedule-board-page.md`
- `specs/equipment-operations-phase-1a-safety-foundation.md`
- `specs/mes-execution-inventory-grand-design.md`
- `specs/recipe-nested-process-step-grand-design.md`
- `specs/shubo-management-grand-design.md`
- `docs/UI/batchedit.md`
- `docs/UI/batch_step_execution.md`
- `DB/function/112_public.equipment_operations_foundation.sql`
- `DB/test/equipment_operations_foundation_contract.sql`
- `beeradmin_tail/src/views/Pages/EquipmentScheduleBoard.vue`
- `beeradmin_tail/src/views/Pages/components/EquipmentReservationDialog.vue`
- `beeradmin_tail/src/views/Pages/equipment-schedule/types.ts`
- `beeradmin_tail/src/views/Pages/equipment-schedule/utils.ts`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Data Model / API Changes
- No table or column changes.
- `equipment_reservation_preview/save` accept optional `batch_step_ids: uuid[]` and return the validated ordered array in the plan.
- `equipment_reservation_save` stores multi-step membership in `equipment_reservation.meta_json.batch_step_ids`; `batch_step_id` remains the first selected step for compatibility.

## Validation Plan
- Extend SQL contracts for archived-batch independence, same-batch/consecutive step validation, metadata persistence, function versions, and existing single-step compatibility.
- Add focused frontend lint for the changed Vue/TypeScript files.
- Run frontend type-check and production build.
- Run rollback-only equipment operations SQL contracts against local PostgreSQL.
- Run `git diff --check`.

## Final Decisions
- Represent a consecutive multi-step reservation as one reservation/time window, not multiple overlapping rows.
- Persist the ordered step range in `meta_json.batch_step_ids` and keep the first selected ID in `batch_step_id` so existing board labels and integrations remain compatible.
- Treat an empty step selection as a batch-wide reservation; existing single-step reservations continue to work without metadata migration.
- Reject archived batches in the server planner as well as excluding them from the modal, preventing stale clients from creating new archived-batch reservations.
- Load all reservations for the current batch on the execution page, then show a metadata-scoped reservation only on its selected steps; legacy batch-wide reservations remain visible on all steps.
- Improve assignment workflow with one-click preparation from every unlinked reservation and clearer “add equipment” copy; retain the existing transactional save RPC and lifecycle actions.
- Keep output editing as a table but use horizontal material/destination controls and horizontal scrolling so one record remains one visual row.
- Never use the presence of a partial `batchStepsByBatch` cache entry as proof that the modal's full batch step list has loaded.
- Reuse the schedule board's multi-select dropdown interaction for reservation steps, with empty selection continuing to mean a batch-wide reservation.
- Keep requirement-count validation and mismatch highlighting even though the redundant summary cards are removed.
- Do not rewrite loaded assignment timestamps; the one-day end default applies only when preparing a new row or filling a previously empty start/end pair.
- Preserve the existing note payload field; the note change is presentation/input-length validation only.
- Continue using planned equipment requirements internally for minimum-count validation, option ranking, and mismatch highlighting even though the panel is hidden.
- Preserve business note/comment inputs and validation feedback; only static explanatory helper copy is removed.

## Validation Results
- Rollback-only `DB/test/equipment_operations_foundation_contract.sql`: passed against local Supabase PostgreSQL, including a transaction-local three-step fixture that verifies consecutive preview, metadata persistence/first-step compatibility, and non-consecutive rejection.
- Focused ESLint for `EquipmentScheduleBoard.vue`, `EquipmentReservationDialog.vue`, equipment-schedule types/utils, and `BatchStepExecution.vue`: passed.
- `npm run type-check`: passed.
- `npm run build`: passed; Vite reported only the existing large-chunk advisory.
- `scripts/sql_deploy_local.sh --dry-run main`: passed.
- `git diff --check`: passed.
- In-app browser visual verification was attempted through the browser skill, but no in-app browser instance was available in this session.
- Multi-step modal cache regression remediated: `ensureBatchStepsLoaded` always fetches the complete ordered batch list and replaces partial board-derived cache entries.
- Post-remediation focused `EquipmentScheduleBoard.vue` ESLint, frontend type-check, production build, and `git diff --check`: passed; build retains only the existing large-chunk advisory.
- Reservation step dropdown/select-all UX implemented by reusing `EquipmentScheduleMultiSelectFilter`; the closed control shows the selected summary and the open panel places select-all/clear-all actions above the checkbox list.
- Post-dropdown focused component ESLint, frontend type-check, production build, and `git diff --check`: passed; build retains only the existing large-chunk advisory.
- Equipment assignment summary cards removed; requirement-count validation and per-row reservation/mismatch behavior remain unchanged.
- Post-removal focused `BatchStepExecution.vue` ESLint, frontend type-check, production build, and `git diff --check`: passed; build retains only the existing large-chunk advisory.
- Static explanatory helper notes removed from all step-execution section headers and action toolbars; business note/comment inputs and feedback remain unchanged.
- Post-removal focused `BatchStepExecution.vue` ESLint, frontend type-check, production build, helper-key usage scan, and `git diff --check`: passed; build retains only the existing large-chunk advisory.
- Assignment role is hidden while internal `main`/`aux` defaults remain in save payloads; new manual and reservation-derived rows default `released_at` to JST `assigned_at + 24 hours` without rewriting loaded rows.
- Post-change focused `BatchStepExecution.vue` ESLint, frontend type-check, production build, and `git diff --check`: passed; build retains only the existing large-chunk advisory.
- Equipment assignment cards now use reduced padding/gaps and a six-column desktop control row; assignment note is a single-line input capped at 120 characters with the existing note payload unchanged.
- Post-compaction focused `BatchStepExecution.vue` ESLint, frontend type-check, production build, and `git diff --check`: passed; build retains only the existing large-chunk advisory.
- `予定設備要件` panel removed from the execution-page equipment section; requirement data remains active for validation, ranking, and mismatch feedback.
- Post-removal focused `BatchStepExecution.vue` ESLint, frontend type-check, production build, and `git diff --check`: passed; build retains only the existing large-chunk advisory.

## Active Implementation Task: Batch Cancellation Intermediate-Output Rollback

## Goal
- Allow batch cancellation to safely reverse `IMRCV-*` intermediate-output receipts created by `batch_step_post_inventory_outputs` instead of reporting `unsupported_movement_type`.

## Scope
- Recognize posted `production_receipt` movements whose source is `batch_step_intermediate_receipt` as a dedicated rollback type.
- Add a transactional rollback function that reverses every produced lot in a single intermediate-output movement, including multi-row and equipment-destination outputs.
- Block rollback when any produced lot has downstream live movement history or insufficient projected inventory.
- Integrate the new rollback type into batch-cancellation preview ordering and execution.
- Update the batch-cancellation function documentation and focused SQL contract coverage.

## Non-Goals
- Do not treat arbitrary `production_receipt` movements as reversible.
- Do not reuse the single-produced-lot `product_produce_rollback` contract for multi-output intermediate receipts.
- Do not change posting behavior, lot identity, quantity/UOM rules, or cancellation authorization.
- Do not make `PACKAGE_UNPACK` reversible.

## Affected Files
- `specs/current-task.md`
- `docs/db/function/public.batch_delete_rollback.md`
- `docs/db/function/stored-function-error-catalog.md`
- `DB/function/86_public._batch_delete_rollback_plan.sql`
- `DB/function/88_public.batch_delete_rollback_execute.sql`
- `DB/function/113_public.batch_step_inventory_outputs_rollback.sql`
- `DB/test/equipment_material_contract.sql`

## Data Model / API Changes
- Add `public.batch_step_inventory_outputs_rollback(p_doc jsonb) returns uuid` as an authenticated/service-role RPC with tenant-admin enforcement.
- Add rollback-plan classification `rollback_rpc = batch_step_inventory_outputs_rollback` for exact `batch_step_intermediate_receipt` movements.
- No table or column changes.

## Validation Plan
- Add static contracts for function versioning, exact source classification, multi-lot iteration, downstream-history rejection, inventory sufficiency, equipment-aware rollback lines, and batch-execute dispatch.
- Run the rollback-only equipment material SQL contract when local PostgreSQL is available.
- Run frontend type-check and repository lint as required by the project workflow.
- Run `git diff --check` and stored-function version/comment checks.

## Final Decisions
- Classify only `doc_type = production_receipt` plus `meta.source = batch_step_intermediate_receipt` as `BATCH_STEP_INTERMEDIATE_OUTPUT`; unrelated receipts remain unsupported.
- Use a dedicated multi-lot rollback instead of weakening `product_produce_rollback`'s single produced-lot contract.
- Lock destination equipment before produced lots, reject any live downstream lot edge or movement line, and require the full produced quantity at the original site/equipment position before reversal.
- Write one rollback line and `CONSUME` edge per produced lot, preserve the original destination equipment as the rollback source equipment, void the original receipt/lots, and rebuild inventory projections.
- Keep intermediate-output rollback in the same final rollback tier as production receipts; dependency depth still causes supported downstream movements to reverse first.

## Validation Results
- `DB/test/equipment_material_contract.sql`: passed against local Supabase PostgreSQL in its rollback-only transaction, including the new definition/version/dispatch contracts.
- The reported movement `IMRCV-BATCH_20260707_0005-593f92d1` was verified as a posted `batch_step_intermediate_receipt` with one 10-unit produced lot, 10 units of matching inventory, and no live downstream movement.
- Loading the changed functions in a rollback-only transaction changed that movement's preview classification from `unsupported_movement_type` to `rollback_rpc = batch_step_inventory_outputs_rollback` and `movement_intent = BATCH_STEP_INTERMEDIATE_OUTPUT`.
- Executing the new rollback against the reported movement inside a rollback-only transaction voided the movement, set its reversal link, changed the produced lot from quantity 10/active to 0/void, and changed its projected inventory from 10 to 0; the transaction was rolled back afterward.
- `scripts/sql_deploy_local.sh --dry-run main`: passed.
- `npm run type-check` in `beeradmin_tail`: passed.
- Repository-wide `npx eslint . --quiet`: remains red on the existing 2,982 unrelated findings; no frontend source changed in this task.
- Stored-function comments match versions 8 (`_batch_delete_rollback_plan`), 4 (`batch_delete_rollback_execute`), and 1 (`batch_step_inventory_outputs_rollback`).
- `git diff --check`: passed.

## Active Implementation Task: MES App-Role Grant Hardening

## Goal
- Unblock guarded SQL deployment of `DB/ddl/mes_recipe.sql` without weakening the deploy safety check.
- Replace broad app-role table privileges with the minimum existing browser access required by the MES RLS policies and current direct-write callers.

## Scope
- Keep owner and service-role administration privileges unchanged.
- Remove all table privileges from `anon`; the MES policies are authenticated-only and provide no anonymous data access.
- Grant `authenticated` only `SELECT`, `INSERT`, `UPDATE`, and `DELETE` across the existing MES tables, then retain the narrower command-only revocations already applied to equipment reservations and assignments.
- Keep existing tenant RLS policies and schema usage grants unchanged.

## Non-Goals
- Do not weaken or bypass the high-risk SQL guard.
- Do not redesign existing MES direct-write UI workflows or convert additional tables to command-only writes.
- Do not change table structure, RLS policy predicates, stored functions, or owner/service-role privileges.

## Affected Files
- `specs/current-task.md`
- `DB/ddl/mes_recipe.sql`

## Data Model / API Changes
- No data-model or API changes.
- Database grants change only for the `anon` and `authenticated` roles: anonymous table privileges are removed, and authenticated access is limited to ordinary CRUD privileges subject to existing tenant RLS.

## Validation Plan
- Run the local SQL deploy dry-run from `main` and confirm the high-risk grant check passes.
- Inspect effective privileges in a rollback-only/local PostgreSQL execution when available.
- Run repository unit tests, lint, and type-check commands applicable to this project.
- Run `git diff --check` for the touched files.

## Final Decisions
- Revoke all existing MES table grants from both app roles before applying the narrower grant so rerunning the DDL also removes legacy `TRUNCATE`, `REFERENCES`, and `TRIGGER` privileges.
- Give `authenticated` ordinary `SELECT`, `INSERT`, `UPDATE`, and `DELETE` access, still constrained by the existing tenant RLS policies and the later command-only table revocations.
- Give `anon` no MES table privileges; schema usage remains available, but every MES table policy is authenticated-only.
- Preserve `ALL` table privileges for `postgres` and `service_role`.

## Validation Results
- `bash -n scripts/sql_deploy_local.sh`: passed.
- `scripts/sql_deploy_local.sh --dry-run main`: passed; the high-risk SQL safety scan no longer blocks `DB/ddl/mes_recipe.sql`.
- Static scan for `GRANT ALL` to `anon` or `authenticated` in `DB/ddl/mes_recipe.sql`: passed with no matches.
- `npm run type-check` in `beeradmin_tail`: passed.
- No unit-test script is defined in the repository package manifests; no unit test was applicable to this grant-only SQL change.
- Repository-wide `npx eslint .`: attempted but remains red on 2,982 unrelated pre-existing findings, including generated `playwright-report` assets and legacy Vue files; neither changed file is linted by ESLint.
- Rollback-only local PostgreSQL privilege inspection was attempted but could not run because the local Docker daemon was not running.
- `git diff --check -- specs/current-task.md DB/ddl/mes_recipe.sql`: passed.

## Active Implementation Task: Equipment Operations Phase 1A Safety Foundation

## Goal
- Implement the first deployable slice of the approved equipment lifecycle grand design.
- Replace non-atomic equipment-master and direct reservation writes with tenant/role-checked, idempotent commands.
- Introduce the shared command-receipt and equipment-operation lock foundations required by later material/usage phases.

## Scope
- Add protected command receipts with tenant/command/request-key uniqueness, normalized payload hash, and replayable result.
- Add equipment lifecycle/condition/archive/version compatibility columns, deterministic legacy backfill, state events, and current location history.
- Add tenant-wide normalized equipment-code uniqueness and calibration-status compatibility.
- Add a shared sorted equipment-operation row lock.
- Add transactional equipment master save, reviewed legacy-state resolution, lifecycle transition, condition change, archive preview/archive, and operational read commands.
- Add reservation preview, draft save/update, reserve, confirm, and cancel commands using `[start,end)` overlap rules and row versions.
- Migrate Equipment Master and Equipment Schedule Board writes to the new commands while preserving current reads and UI layout.
- Add focused SQL contracts and update UI/database documentation.

## Non-Goals
- Do not add normalized requirement slots, template revisions/certification, usage sessions, output registries, emergency evacuation, predictive empty-time planning, or cross-site movement in this slice.
- Revoke equipment-master/profile/reservation/assignment table DML now that known callers use commands.
- Do not refactor unrelated equipment-material, deployment, batch execution, or product/tax behavior.
- Do not reinterpret legacy assignment timestamps as certified actual usage.

## Affected Files
- `specs/current-task.md`
- `specs/equipment-operations-phase-1a-safety-foundation.md`
- `docs/UI/master/mst_equipment.md`
- `specs/equipment-schedule-board-page.md`
- `docs/db/function/public.equipment-operations-foundation.md`
- `docs/db/function/public.equipment-material-management.md`
- `docs/db/function/stored-function-error-catalog.md`
- `DB/ddl/audit_logs.sql`
- `DB/ddl/mst_equipment.sql`
- `DB/ddl/mes_recipe.sql`
- `DB/function/73_public.batch_step_save_equipment_assignments.sql`
- `DB/function/72_public.batch_step_complete_backflush.sql`
- `DB/function/100_public.batch_step_post_inventory_outputs.sql`
- `DB/function/109_public.equipment_material_position.sql`
- `DB/function/110_public.equipment_material_commands.sql`
- `DB/function/112_public.equipment_operations_foundation.sql`
- `DB/test/equipment_operations_foundation_contract.sql`
- `DB/test/equipment_operation_lock_concurrency.sql`
- `DB/test/equipment_material_contract.sql`
- `beeradmin_tail/src/views/Pages/EquipmentMaster.vue`
- `beeradmin_tail/src/views/Pages/EquipmentScheduleBoard.vue`
- `beeradmin_tail/src/views/Pages/equipment-schedule/types.ts`

## Data Model / API Changes
- Add `audit_internal.equipment_command_receipt`.
- Add lifecycle, condition, record status, row version, legacy-review, and calibration-status compatibility columns to `public.mst_equipment`.
- Add `mes.equipment_state_event` and `mes.equipment_location_history`.
- Add row-version/cancellation fields to `mes.equipment_reservation`.
- Add versioned equipment master/legacy-review/reservation RPCs and shared internal helpers.

## Validation Plan
- Apply changed DDL/functions in rollback-only PostgreSQL transactions when a local database is available.
- Run focused SQL contracts for command replay/conflict, atomic master/profile save, lifecycle/condition/archive blockers, tenant/code/UOM constraints, reservation overlap/transitions, and operation locking.
- Run focused ESLint for changed Vue files, frontend type-check, and production build.
- Run `git diff --check` and static-review stored-function version comments, grants, and touched documentation.

## Final Decisions
- Implement only Phase 1A in this task; later grand-design phases require their own specs and migrations.
- Revoke direct equipment-master/profile/reservation/assignment mutations after moving known UI writers to RPCs.
- New equipment is created as visible `draft`/`serviceable`; activation/decommission/retirement use a separate lifecycle command, and existing rows receive deterministic compatibility backfill without fabricating actual usage.
- Legacy inactive rows remain quarantined until a reviewed decommissioned/retired mapping is recorded; an explicit safe activation request performs that review resolution before the normal activation transition.
- Use command receipts for successful state-changing command replay; unexpected SQL errors roll back normally.

## Review Remediation Scope

- Revoke browser-role direct equipment-master/profile/reservation/assignment mutations while retaining tenant-scoped reads.
- Adopt the shared equipment lock in assignment, output, and material-position writers and count active material allocations as lifecycle blockers.
- Treat `assigned` as selection rather than actual occupancy in reservation validation.
- Guard tank capacity/UOM changes against current contents and operational history.
- Repair archive audit payloads.
- Resume UI workflows safely after legacy-review or reservation-draft partial success.
- Fully validate legacy calibration points before marking them valid.
- Expand rollback contracts from definition inspection to executable behavior where fixtures are available.

## Second Review Remediation Scope

- Separate equipment-position serialization from serviceability validation so terminal allocation release remains possible after a condition change.
- Prevent normal condition transitions from stranding positive equipment stock or active allocations.
- Require an authoritative tenant administrator for replacement of batch-step equipment assignments.
- Render only actual `in_use` assignment intervals on the schedule board; keep `assigned` rows as planning state.
- Reclassify legacy calibration data independently from the lifecycle bootstrap guard so remediation is rerunnable.
- Add executable two-session lock serialization coverage, with an explicit skip only when the required PostgreSQL test facility is unavailable.

## Second Review Affected Files

- `specs/current-task.md`
- `specs/equipment-operations-phase-1a-safety-foundation.md`
- `DB/ddl/mst_equipment.sql`
- `DB/function/73_public.batch_step_save_equipment_assignments.sql`
- `DB/function/109_public.equipment_material_position.sql`
- `DB/function/110_public.equipment_material_commands.sql`
- `DB/function/112_public.equipment_operations_foundation.sql`
- `DB/test/equipment_operations_foundation_contract.sql`
- `beeradmin_tail/src/views/Pages/EquipmentScheduleBoard.vue`
- `docs/db/function/public.equipment-operations-foundation.md`
- `docs/db/function/public.equipment-material-management.md`
- `specs/equipment-schedule-board-page.md`

## Second Review Data Model / API Changes

- Add an internal lock-only equipment-position helper while retaining the existing serviceable-position helper for normal material movement.
- Change assignment replacement authorization from tenant membership to tenant administration.
- Increment stored-function versions for every behavior-changing function.

## Second Review Validation Plan

- Run the rollback-only equipment operations and equipment material SQL contracts.
- Run executable two-session serialization coverage where PostgreSQL `dblink` is available.
- Run focused schedule-board lint, frontend type-check, and production build.
- Run `git diff --check` and verify function version comments and grants.

## Implementation Results

- Added command receipts, lifecycle/condition/archive/version fields, state/location history, reservation cancellation/version fields, deterministic duplicate-code preflight, and compatibility triggers.
- Added 18 versioned functions for receipt handling, sorted equipment locks, master/profile save, reviewed legacy resolution, lifecycle/condition/archive, and reservation preview/save/transitions.
- Equipment Master now uses atomic/versioned commands; Schedule Board now uses command saves/transitions and cancels instead of hard delete.
- Added rollback-only static database contract coverage and updated the master, schedule, and database API documentation.
- Remediated the source review: command-only table mutations, coordinated locks across assignment/material/output paths, allocation-aware lifecycle blockers, audited archive, capacity/UOM safety, actual-only assignment overlap, and resumable partial-success UI flows.
- Expanded the rollback contract with executable replay/conflict, archive-audit, transition, cancellation-retention, stale-version, and privilege checks.
- Completed the second review remediation: assignment replacement is administrator-authorized; condition changes cannot strand positive stock/effective allocations; terminal allocation cleanup uses a lock-only position path; schedule actuals exclude `assigned`; and calibration remediation is independently rerunnable.
- Added a standalone `dblink` two-session contract that proves the shared equipment row lock serializes concurrent writers.

## Validation Results

- Focused ESLint for both Vue pages and the schedule type file: passed.
- `npm run type-check`: passed.
- `npm run build`: passed; Vite reported only the existing large-chunk advisory.
- `git diff --check`, trailing-whitespace scan, direct-write scan, and function/comment count (`18/18`): passed.
- No frontend unit-test script exists in `beeradmin_tail/package.json`.
- Rollback-only `equipment_operations_foundation_contract.sql`: passed against local Supabase PostgreSQL, including runtime fixture behavior.
- Existing rollback-only `equipment_material_contract.sql`: passed after shared-lock integration.
- Second review validation: focused schedule-board ESLint, frontend type-check, production build, rollback-only equipment operations contract, rollback-only equipment material contract, and committed-definition two-session lock contract passed.
- The production build retains only the existing large-chunk advisory.

## Active Documentation Task: Equipment Grand Design Review Remediation

## Goal
- Resolve the implementation-blocking findings from the completed review of `specs/equipment-lifecycle-and-operations-grand-design.md`.
- Make the grand design internally consistent, migratable from the current SQL/Vue behavior, and sufficiently explicit for later phase-specific implementation specifications.

## Scope
- Add a durable command-receipt/idempotency owner and align audit/event semantics.
- Define the Phase-1 lifecycle/bootstrap truth table, archive representation, condition matrix, and direct-DML cutover order.
- Add typed equipment-use/content context so occupied equipment can be safely used as source, destination, process-in-place, QC, or transfer support.
- Define stable-output legacy reconciliation, split lot identity, cumulative posting, reversal, and client compatibility.
- Make equipment-template revisions self-contained and add revision/certification administration contracts.
- Define shared equipment operation locking, reservation/assignment transition commands, relational constraints, relocation history, CIP prerequisites, and failed-equipment evacuation.
- Resolve usage-correction, reservation-completion, code-uniqueness, calibration compatibility, and implementation-file/test coverage gaps.

## Non-Goals
- Do not implement database, RPC, Vue, route, seed, or locale changes in this task.
- Do not weaken the movement ledger, lot genealogy, material-allocation, product-movement, tax, JST, or durable quantity boundaries.
- Do not add predictive expected-empty scheduling or cross-site material movement to the early implementation phases.

## Affected Files
- `specs/current-task.md`
- `specs/equipment-lifecycle-and-operations-grand-design.md`

## Data Model / API Changes
- Documentation-only proposals may add a command-receipt model, archive/location history, typed operation context, template revision content, certification commands, reservation/assignment transition commands, output reconciliation/reversal contracts, and explicit constraints for later implementation.
- No runtime schema or API changes are made by this task.

## Validation Plan
- Cross-check every remediation against the reviewed current equipment master, schedule-board direct writes, assignment save, output posting, equipment-material commands, and audit infrastructure.
- Re-run internal contradiction, migration-order, command-coverage, relational-constraint, permission, concurrency, and acceptance-test review.
- Verify referenced files, heading hierarchy, fenced blocks, trailing whitespace, and `git diff --check` for changed specifications.

## Final Decisions
- Add one protected command-receipt owner keyed by tenant/command/request key; entity/audit events reference it but do not independently own idempotent replay.
- Make normalized equipment code tenant-wide unique. New records start visible/draft/serviceable; lifecycle activation is explicit, archive is separate record state, and relocation uses non-overlapping location history.
- Bootstrap legacy lifecycle/UOM/profile/calibration data through preview, reviewed mapping, and operational quarantine before final constraints or write revocation.
- Freeze complete type/capacity/UOM/capability/registry semantics in published equipment-template revisions and require controlled exact-revision certification.
- Use typed equipment-use/content roles so exact-lot source withdrawal is allowed from occupied equipment while unrelated destination/process intent is blocked.
- Preserve legacy released snapshots, add immutable stable-output compatibility mapping and output-post registry, create one produced sibling lot per destination split, and require mapping/quarantine before v2 sequential posting.
- Use one shared equipment-operation lock across every equipment-addressing writer and migrate all lock orders in one coordinated gate.
- Require empty-safe CIP, add elevated outbound-only failed-equipment evacuation, prohibit wrong-equipment context correction, and use compensating output/material corrections.
- Deploy additive schema/helpers, reconcile data, deploy RPC/read/UI callers, verify dual behavior, then revoke direct DML/core RPCs and enforce final constraints.
- This remediation changes specifications only; runtime implementation remains phase-specific future work.

## Validation Results
- Rechecked the remediated design against current schedule-board direct reservation CRUD, replace-all assignment behavior, caller-index/one-post output behavior, mutable template type/capacity/UOM fields, legacy master status/kind/calibration fields, audit idempotency metadata, and equipment-material command boundaries.
- Verified the design now contains a durable command receipt, reviewed lifecycle bootstrap, separate archive/location history, typed equipment-use/content roles, output identity/registry migration, self-contained template revisions/certification commands, explicit reservation/assignment transitions, shared operation lock, CIP/evacuation recovery, correction/reversal contracts, relational constraints, caller cutover, and expanded migration/test gates.
- Confirmed all referenced source/spec files exist, top-level sections remain sequential, subsection hierarchy is valid, fenced blocks are balanced, and no trailing whitespace or unresolved placeholder remains.
- `git diff --check -- specs/current-task.md`: passed.
- The new grand-design file produced no whitespace diagnostics under `git diff --no-index --check`; its nonzero status is the expected new-file difference from `/dev/null`.
- Unit tests, frontend lint, and type-check were not run because this remediation changes documentation only and no runtime source.

## Active Documentation Task: Equipment Lifecycle And Operations Grand Design

## Goal
- Create one umbrella design for the complete equipment lifecycle: registration, classification, planning, reservation, assignment, actual usage, storage occupancy, material transfer, maintenance/CIP, correction, and retirement.
- Preserve the current movement-led inventory and equipment-material allocation architecture while closing the reviewed gaps between equipment master, schedule, execution, and physical material movements.
- Define a phased migration that can harden production safety before adding richer usage-session and requirement-slot structures.

## Scope
- Define authoritative ownership boundaries for equipment identity, lifecycle condition, derived utilization, process requirements, planned reservations, assignments, actual usage sessions, material allocations, tank occupancy, and movement history.
- Define equipment classification and capability rules, including the relationship among `equipment_type_id`, legacy `equipment_kind`, and tank/storage profiles.
- Define transactional equipment master, reservation, usage, transfer, correction, maintenance/CIP, archive, and read-model contracts.
- Define consistent JST timestamp, half-open interval, quantity/UOM, capacity, concurrency, idempotency, permission, audit, and immutable-history rules.
- Define how process outputs, material consumption, and equipment transfers link to reservation and actual-usage context.
- Define UI ownership, migration phases, rollout gates, contract tests, and acceptance criteria.
- Reconcile this umbrella design with the existing schedule-board, process-step inventory, MES execution, and equipment-material specifications.

## Non-Goals
- Do not implement database, RPC, Vue, route, or locale changes in this documentation task.
- Do not replace `inv_movements` / `inv_movement_lines` or create another authoritative inventory ledger.
- Do not redesign the protected site-level produced-beer `移入出登録` workflow or liquor-tax behavior.
- Do not introduce implicit blending, cross-site lot splitting, predictive finite-capacity scheduling, telemetry/SCADA integration, or a full maintenance work-order system in the first implementation phase.
- Do not migrate or reinterpret historical assignment timestamps automatically without an explicit reconciliation plan.

## Affected Files
- `specs/current-task.md`
- `specs/equipment-lifecycle-and-operations-grand-design.md`

## Data Model / API Changes
- This task is design-only and changes no runtime schema or API.
- The grand design may propose additive requirement-slot and actual-usage-session structures, transactional command RPCs, read models, indexes, and compatibility fields for later implementation.
- Existing `mes.equipment_material_allocation`, inventory ledger tables, lot identity, and product-movement compatibility boundaries remain authoritative within their current scopes.

## Validation Plan
- Cross-check every proposed responsibility against the current equipment master, reservation, assignment, material-allocation, inventory, movement, batch-execution, and schedule-board source.
- Verify durable quantity/UOM and JST timestamp rules are incorporated without contradiction.
- Verify the design closes the reviewed authorization, immutability, concurrency, idempotency, lifecycle, occupancy, and plan-versus-actual gaps.
- Verify phased changes preserve existing production movement/tax contracts and identify explicit deployment gates.
- Run `git diff --check` for the changed specification files.

## Final Decisions
- `specs/equipment-lifecycle-and-operations-grand-design.md` is the umbrella contract for cross-feature equipment ownership and lifecycle; existing feature specifications remain authoritative inside their narrower boundaries unless this document explicitly supersedes them.
- Preserve `inv_movements` / `inv_movement_lines` as physical truth and `mes.equipment_material_allocation` as planned quantity claims; do not make reservations, usage sessions, or UI state into another inventory ledger.
- Make `equipment_type_id` authoritative, keep legacy classification/status fields as database-owned compatibility projections, and route master/lifecycle/condition/relocation/archive changes through role-checked transactional commands.
- Separate released requirement, reservation, assignment, actual usage session, storage occupancy, material allocation, and movement responsibilities. Stable released requirement/output IDs replace caller array position as identity, and cumulative split output is serialized across request keys.
- Resolve template-bound requirements against immutable equipment-template revisions/hashes and exact equipment certification; planned volume is an explicit per-slot capacity claim.
- Treat assignment as selection, not actual time. Actual usage uses append-only sessions plus correction events and a rebuildable effective-interval projection; successful assignment completion is a separate terminal action.
- Derive storage occupancy from posted equipment-held balances. New-lot/new-batch confirmation against occupied storage remains blocked until a typed, versioned planned-empty/transfer contract is implemented.
- Preserve each movement family's top-level metadata schema and nest reservation/assignment/usage/handling context under a versioned operation-context member.
- Standardize server-owned timestamps, fixed JST calendar behavior, half-open `[start,end)` intervals, canonical integer-mL capacity checks, deterministic request-key locking, and immutable audit/reversal history.
- Deliver in gated phases: production safety hardening first, then normalized requirements/planning, actual usage integration, and finally calibration/predictive maturity.

## Validation Results
- Cross-checked the umbrella model against the current equipment master, schedule/reservation, assignment, process execution, equipment-material allocation, movement, inventory, lot/genealogy, and read-model source reviewed for this task.
- Reconciled the design with the durable quantity/UOM, fixed-JST timestamp, and stored-function version-comment rules.
- Completed an independent consistency review and resolved movement-metadata compatibility, correction/effective-interval concurrency, assignment completion, template revision/certification, lifecycle compatibility, occupied-storage planning, per-slot planned volume, and cumulative stable-output identity gaps.
- Confirmed all referenced specification/domain files exist, top-level section numbering is sequential, fenced blocks are balanced, and no trailing whitespace or malformed subsection hierarchy was found.
- `git diff --check -- specs/current-task.md`: passed.
- The new untracked grand-design file produced no whitespace diagnostics under `git diff --no-index --check`; its nonzero status is the expected “new file differs from `/dev/null`” result.
- Unit tests, frontend lint, and type-check were not run because this task changes documentation only and introduces no runtime behavior.

## Active Implementation Task: Equipment Material Storage And Movement

## Goal
- Implement the reviewed first release for storing process-step outputs in tanks/equipment, allocating equipment stock to downstream steps, transferring material between same-site equipment or site stock, and viewing equipment inventory and movement history.
- Reuse the existing movement-led inventory model and limit schema expansion to one additive allocation table.
- Preserve the current production `移入出登録` workflows and their produced-beer movement, tax, lot-split, rollback, and fast-entry behavior.

## Scope
- Remediate the latest high-severity review findings: unavailable-equipment consumption/reversal, source-side allocation omission in batch cancellation, and mixed dirty/commit remote deployments.
- Require every equipment-stock decrease and reversal return destination to enforce active equipment lifecycle, `available`/`in_use` status, tank configuration where applicable, and non-conflicting exclusive reservations.
- Treat active allocations sourced from lots produced by a batch as batch-cancellation blockers, in addition to allocations targeting that batch.
- Reject remote deployment when `DB`, Vue, configured Edge Functions, or deploy scripts/settings differ from the selected target commit; generated environment version-history files remain outside deploy inputs.
- Support equipment-material command request keys in browsers or HTTP stage environments where `crypto.randomUUID` is unavailable, without weakening unchanged-submission retry stability.
- Remediate the second source-review findings before promotion: canonical database lock order, retry-stable command keys, enforceable output storage policy, effective expiry handling, live allocation targets, and broader contract coverage.
- Define ownership boundaries between physical inventory, immutable movements, lots/genealogy, and planned allocations.
- Define `mes.equipment_material_allocation` as the only new table in the recommended first implementation.
- Keep existing inventory and movement table columns unchanged; use a versioned JSON metadata contract for new movement context.
- Define transactional allocation, transfer, moveout, reversal, and read-model RPC contracts.
- Define UI/UX changes for Process Step Execution, Equipment Material Inventory, Equipment Material Movements, Batch Edit, and equipment detail context.
- Define permissions, concurrency, capacity/UOM, lot chronology, audit, observability, migration, rollout, testing, and acceptance criteria.
- Correct the high-severity review finding that existing equipment-stock consumption paths could bypass active allocations.
- Require one shared allocation-aware lock/availability guard across every RPC that decreases an equipment inventory position before allocation writes are enabled.
- Define an explicit compatibility boundary between equipment-held inventory and the current site-level `移入出登録` routes and `product_move` RPC family.
- Implement the allocation table, shared position guard, versioned metadata, idempotent preview/post commands, read models, dedicated UI routes, and process-step allocation linkage.
- Resolve the final review findings by using deterministic request-key idempotency, requiring preview hashes for transfer posting, and limiting v1 transfer to one site.

## Non-Goals
- Do not create a second inventory ledger or tank-balance table.
- Do not make `inv_inventory` authoritative; posted movements remain the physical inventory source of truth.
- Do not introduce implicit blending, automatic lot identity changes, or liquor-tax behavior without an explicit movement intent and later implementation review.
- Do not redesign, replace, or reuse the current `移入出登録` UI or its `product_move`, `product_move_fast_post`, and `product_move_rollback` contracts for equipment movement in the first implementation.
- Do not support cross-site partial transfer, cross-site same-lot splitting, different-lot blending, generic waste/tax moveout, or direct equipment-to-`product_move` integration in v1.
- Do not automatically migrate historical stock or create allocations for existing inventory.

## Affected Files
- `specs/current-task.md`
- `specs/equipment-material-storage-and-movement-grand-design.md`
- `specs/process-step-material-inventory-grand-design.md`
- `docs/UI/equipment-material-inventory-and-movements.md`
- `docs/db/function/public.equipment-material-management.md`
- `docs/db/function/stored-function-error-catalog.md`
- `DB/ddl/mes_equipment_material_allocation.sql`
- `DB/function/109_public.equipment_material_position.sql`
- `DB/function/110_public.equipment_material_commands.sql`
- `DB/function/111_public.equipment_material_read_models.sql`
- `DB/test/equipment_material_contract.sql`
- `scripts/deploy_remote.sh`
- `scripts/test_deploy_remote_dirty_tree.sh`
- `scripts/sql_deploy_local.sh`
- `scripts/export_sql_deploy_commands.sh`
- `specs/remote-sql-vue-deploy-tool.md`
- `DB/function/44_public.product_move.sql`
- `DB/function/48_public.product_move_rollback.sql`
- `DB/function/67_public.inventory_lot_void.sql`
- `DB/function/86_public._batch_delete_rollback_plan.sql`
- `DB/function/72_public.batch_step_complete_backflush.sql`
- `DB/function/94_public.raw_material_transactional_commands.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/100_public.batch_step_post_inventory_outputs.sql`
- `beeradmin_tail/src/views/Pages/EquipmentMaterialInventory.vue`
- `beeradmin_tail/src/views/Pages/EquipmentMaterialMovements.vue`
- `beeradmin_tail/src/lib/requestKey.ts`
- `beeradmin_tail/src/views/Pages/ProducedBeer.vue`
- `beeradmin_tail/src/views/Pages/ProducedBeerMovementEdit.vue`
- `beeradmin_tail/src/views/Pages/ProductMoveFast.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/views/Pages/RecipeStepEditor.vue`
- `beeradmin_tail/src/components/layout/AppSidebar.vue`
- `beeradmin_tail/src/router/tenant-routes.ts`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- Add no tables or columns for this remediation. Extend existing blocker/error contracts with equipment lifecycle/reversal-policy failures and source-or-target allocation cancellation blockers.
- Add one `mes.equipment_material_allocation` table for planned reservations against a lot/site/equipment/UOM balance.
- Add no columns to `inv_movements`, `inv_movement_lines`, `inv_inventory`, `lot`, or existing MES execution tables.
- Add versioned movement metadata and additive security-definer RPCs without changing existing public function signatures.
- Add shared internal availability/lock/decrease helpers and integrate them into equipment-sourced process-step consumption.
- Add allocation save/release/get, inventory/movement reads, transfer preview/post, and transfer reversal commands.
- Require a request key and normalized payload hash for idempotency; transfer post also requires the current preview plan hash.
- Restrict v1 transfer to the source equipment's site. Destination may be another equipment item or site-level stock at that same site.
- Keep the current `移入出登録` payloads, results, movement rules, tax behavior, grants, and route names unchanged. Before equipment writes are enabled, isolate its inventory candidate/history reads, create/rollback mutations, and reversal eligibility from equipment-held positions; this is a compatibility hardening change, not equipment support in `product_move`.
- Add an explicit `storage_target_kind` (`site` or `equipment`) to new recipe/process-step output definitions. A released output configured for equipment cannot be downgraded to site stock during execution.
- Make allocation release request keys tenant-unique and preserve command keys across frontend retries.
- Treat elapsed active allocations as logically expired for availability, UI, and batch-deletion blockers without rewriting historical rows during reads.

## Validation Plan
- Reproduce and reject a decrease from equipment in `cleaning` status, plus reversal into unavailable, non-tank, or exclusively reserved equipment.
- Create an allocation sourced from a produced lot and confirm cancellation of the producing batch reports an active-allocation blocker.
- Run a shell regression in a temporary Git repository proving untracked DB and modified Vue deploy inputs are rejected before build/SSH, while generated version-history changes are ignored.
- Verify request-key creation with `crypto.randomUUID`, with only `crypto.getRandomValues`, and with no Web Crypto implementation; confirm equipment pages contain no direct `crypto.randomUUID()` calls.
- Cross-check the grand design against current equipment inventory columns, movement lines, output posting, material-actual consumption, inventory read models, tank capacity data, and existing UI routes.
- Confirm all quantity and timestamp rules follow durable domain documents.
- Confirm proposed function versioning and permissions follow stored-function rules.
- Confirm every user requirement maps to a table/API/UI workflow and acceptance criterion.
- Confirm unallocated requests can use only unreserved stock, allocation-linked requests can use only their own remaining allocation, and every equipment-stock decrease uses the same deterministic lock key.
- Confirm allocation rollout is blocked until the complete stock-decrease coverage matrix passes concurrency and bypass tests.
- Capture and compare the current `移入出登録` function signatures, ACLs, movement-rule hash, representative results, lot genealogy, and inventory deltas before and after the migration on production-like data.
- Confirm existing `移入出登録` UI and RPC inventory access uses only site-level projection rows where `equipment_id is null`, while new equipment rows and equipment movements are invisible, unselectable, and not reversible there.
- Validate DDL and changed functions in rollback-only PostgreSQL transactions when the local database is available.
- Run focused SQL contract checks for allocation lifecycle, over-allocation, same-site transfer, stale preview, idempotent retry, reserved-stock protection, projection reconciliation, and product-movement isolation.
- Run frontend type-check, targeted lint, production build, and route/page smoke checks.
- Run `git diff --check` and review documentation links and terminology.
- Assert canonical `lot -> equipment position -> allocation row` lock order in every changed command and add explicit retry/conflict coverage for allocation save, release, transfer, and reversal.
- Test configured equipment output rejection without a tank, non-tank/status/reservation destination blockers, capacity/content blockers, expired-allocation visibility, and archived-target rejection.

## Final Decisions
- Equipment lifecycle policy is a database invariant, not only a selector filter. Consumption and reversal must revalidate state transactionally even when the UI hides invalid choices.
- Batch cancellation considers an allocation related when the batch is its target or when the allocation source lot was produced by that batch.
- Remote deployment remains commit-addressed. Dirty deploy inputs are prohibited rather than implicitly added to the commit diff; operators must commit or stash them first.
- Generate client command keys through one compatibility helper. Prefer browser UUIDs, use random bytes when UUID convenience APIs are unavailable, and retain a non-cryptographic uniqueness fallback because request keys are idempotency identifiers rather than secrets.
- Keep `inv_movements` / `inv_movement_lines` as the physical source of truth and `inv_inventory` as projection only.
- Add only `mes.equipment_material_allocation` in the recommended first implementation; do not add columns to existing inventory, movement, lot, or MES execution tables.
- Store typed source position and target batch/step/plan references on allocations; use versioned movement metadata for allocation and cross-batch execution context.
- Calculate available quantity from posted on-hand minus effective remaining allocations; do not persist a second authoritative available/consumed balance.
- Preserve the producing batch on `lot.batch_id`; a receiving batch is allocation/movement context and does not rewrite lot origin.
- Default tanks to one active lot; different-lot combination requires a future explicit merge/blend workflow.
- Block implicit transfer of reserved material in v1; release and recreate the allocation at the destination.
- Route external/tax/disposal moveout through approved domain commands instead of a generic transfer implementation.
- Add dedicated Equipment Material Inventory and Equipment Material Movements pages plus focused Process Step Execution integration.
- Use additive, gated, security-definer RPCs with idempotency, deterministic locks, preview/reversal, audit, and stored-function versioning.
- Treat allocation enforcement as a database-wide equipment-position invariant: every existing and new path that decreases equipment stock must use the same position lock and allocation-aware availability guard.
- Unallocated requests may consume only unreserved quantity; allocation-linked requests may consume only their matching remaining allocation and may not borrow free stock.
- A guarded wrapper is insufficient while an older unguarded RPC remains application-callable; modify the existing function or revoke its application grant.
- Keep authoritative availability unclamped so deficits remain visible; clamp only `available_for_new_request` used by input controls.
- Do not enable allocation writes until the complete stock-decrease coverage and function-ACL matrices pass bypass and concurrency tests.
- Treat `移入出登録` as a protected site-level product-movement surface. Equipment transfer uses separate routes and RPCs; the existing UI and `product_move` family must neither display nor mutate equipment-held rows or equipment movements.
- Require production-like regression tests and an explicit deployment gate for `product_move`, fast post, rollback, all current movement intents, tax outcomes, partial/full-lot behavior, and destination-lot reuse before equipment write features can be enabled.
- Keep the new routes development-gated for initial rollout and exclude `DB/test/*` from normal remote/local/export SQL deployment discovery.
- Require transfer movement time and reason, and validate tank content/UOM/capacity both when receiving process output and when reversing a transfer into its original tank.
- Use the canonical `lot -> equipment position -> allocation row` lock order for allocation, transfer, and reversal commands; lock multiple equipment positions by stable equipment ID order.
- Keep allocation/release/transfer/reversal request keys stable for an unchanged frontend submission so network retries reuse the same database command.
- Restrict equipment destinations to active tanks in `available` or `in_use` status, and reject conflicting exclusive reservations at the effective movement/output time.
- Preserve expired allocation rows as history while treating elapsed active rows as logically expired for availability, open-allocation UI, and batch-deletion blockers.
- Reject allocation creation against archived batches and prevent a recipe output configured for equipment storage from being downgraded to site stock during execution.

## Validation Results
- Fixed the three latest high-severity findings. The shared decrease guard now rejects unavailable equipment; reversal blocks unavailable, non-tank, or conflicting-reservation return destinations; batch cancellation blocks active source-side and target-side allocations; and remote deploy rejects dirty DB/Vue/Edge/deploy inputs.
- Expanded the rollback-only SQL contract with cleaning-source, source-batch cancellation, reversal lifecycle/non-tank/reservation, and normal reversal cases. Added `scripts/test_deploy_remote_dirty_tree.sh` for untracked DB, modified Vue, and generated version-history behavior; both contracts passed.
- Final frontend `vue-tsc`, targeted ESLint, stage-mode Vite build, shell syntax, deploy dirty-tree contract, SQL contract, and `git diff --check`: passed. `shellcheck` was unavailable; the existing Vite large-chunk warning remains.
- Replaced direct equipment-page `crypto.randomUUID()` calls with `createRequestKey()`. Runtime compatibility checks passed for native UUID, `getRandomValues`-only, and no-Web-Crypto environments; equipment pages contain no remaining direct calls.
- Implemented one additive allocation table, internal position guards, allocation/transfer/reversal/read RPCs, process-output tank checks, process-step allocation consumption, dedicated inventory/movement pages, and development-gated navigation.
- Added explicit `equipment_id is null` isolation to current `product_move` inventory mutations and current `移入出登録` candidate/history views; equipment movements are rejected by product rollback.
- Added `DB/test/equipment_material_contract.sql`. It loaded every changed SQL file inside `BEGIN/ROLLBACK` and passed runtime checks for allocation create/retry/release, duplicate terminal-key rejection, archived-target rejection, logical-expiry visibility and batch-deletion behavior, same-site transfer preview/post/retry, capacity and exclusive-reservation rejection, stale-preview rejection, reversal preview/execute/retry, and final inventory restoration using local fixtures.
- The SQL contract also asserts canonical lock ordering, tank/reservation policy guards, product-move compatibility predicates, terminal request-key uniqueness, and stored-function versions. Normal SQL deployment discovery now excludes `DB/test/*`.
- Frontend `vue-tsc` type-check, targeted ESLint for all changed Vue/TypeScript files, locale JSON parsing, `bash -n` for changed deploy scripts, `git diff --check`, and `vite build --mode localtest`: passed.
- Repository-wide `npx eslint .` remains red with 2,982 pre-existing errors, primarily generated `playwright-report` assets and legacy template components; changed-file lint is clean.
- The Vite build retains the existing large-chunk warning.
- The dev server started successfully and returned HTTP 200 at `http://127.0.0.1:5177/`. Screenshot-based desktop/mobile verification could not run because the in-app browser was unavailable in this session.
- Production promotion still requires the documented production-like before/after regression gate for current `移入出登録`; the new UI remains development-gated until that gate passes.

## Active Implementation Task: Shared Recipe And Batch Process-Step Definition

## Goal
- Reuse the full `工程ステップを編集` page source for process-step definition in both Recipe Edit and Batch Edit.
- When adding a step from Batch Edit, collect the complete process-step definition first, create it atomically, and then navigate to `工程実行` for actual-result entry.

## Scope
- Reuse `RecipeStepEditor.vue` through recipe routes and a new batch-step-definition route.
- Replace the reduced Batch Edit add-step modal with navigation to the shared definition page.
- Support the shared page in recipe-node edit mode and batch-manual-step create mode.
- Add `public.batch_step_manual_create(jsonb)` to create the step and material plans atomically.
- After batch step creation, navigate directly to `BatchStepExecution` for actual-result entry.
- Add reusable/custom trace-field authoring to the shared definition page.
- Preserve both trace arrays through process-tree conversion and compatibility generation.
- Keep material actuals under `原材料計画 / 実績` and captured trace values under `工程実行`.
- Require tenant-admin access consistently in the Batch Edit action, route, and create RPC.
- Derive the displayed manual-step number from current batch steps while keeping the create RPC authoritative.
- Preserve and enforce trace `min`, `max`, `precision`, required fields, and `required_for_completion` during execution.
- Enforce completion trace rules in both normal-save and backflush-completion RPC paths.
- Reject malformed material requirements before filtering or inserting material plans.

## Non-Goals
- Do not add a new database table.
- Do not edit released recipe-generated step definitions from Batch Edit; create new manual steps only.
- Do not add process-step reordering or change the append-only Batch Edit policy.
- Do not move actual result data into process-step definitions.
- Do not expose custom `json` fields until execution has a dedicated JSON editor.

## Affected Files
- `specs/current-task.md`
- `specs/recipe-template-registry-grand-design.md`
- `docs/UI/mes/recipe_step_editor.md`
- `docs/UI/mes/recipeedit.md`
- `docs/UI/batchedit.md`
- `docs/UI/batch_step_execution.md`
- `docs/data/recipe_schema_v2.json`
- `docs/db/function/public.create_batch_from_recipe_tree_release.md`
- `docs/db/function/public.batch_step_manual_create.md`
- `docs/db/function/public._assert_batch_step_trace_completion.md`
- `docs/db/function/public.batch_step_save_execution.md`
- `docs/db/function/public.batch_step_complete_backflush_release.md`
- `docs/db/function/stored-function-error-catalog.md`
- `DB/dml/registry_def/recipe_body_schema_v2.sql`
- `DB/function/105_public.create_batch_from_recipe_tree_release.sql`
- `DB/function/108_public.batch_step_manual_create.sql`
- `DB/function/06_public._assert_batch_step_trace_completion.sql`
- `DB/function/97_public.batch_step_save_execution.sql`
- `DB/function/103_public.batch_step_complete_backflush_release.sql`
- `beeradmin_tail/src/components/mes/TraceDefinitionEditor.vue`
- `beeradmin_tail/src/lib/traceDefinitions.ts`
- `beeradmin_tail/src/lib/recipeProcessTree.ts`
- `beeradmin_tail/src/views/Pages/RecipeStepEditor.vue`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/router/tenant-routes.ts`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No table changes.
- Add `public.batch_step_manual_create(jsonb) returns jsonb` for atomic creation of a manual batch step and related `mes.batch_material_plan` rows.
- Recipe nodes keep reusable trace references in `data_capture_template_codes[]` and custom definitions in `data_capture_templates[]`.
- Manual batch steps store the complete definition in `planned_params` and `snapshot_json`, quality checks in `quality_checks_json`, and concrete trace definitions in both snapshots.
- Actual values remain in execution tables and `mes.batch_step.actual_params`.
- Add an internal JSON validator used by both completion RPCs to require completion-gated traces and enforce required/numeric trace-field constraints.
- Increment stored-function versions for completion RPC behavior changes and manual-step validation changes.

## Validation Plan
- Run frontend type-check, targeted ESLint, and production build.
- Validate locale and recipe-schema JSON with `jq`; confirm both recipe-schema copies remain equivalent.
- Validate changed SQL definitions in rollback-only local PostgreSQL transactions.
- Confirm stored-function version comments and error-catalog entries.
- Confirm Batch Edit opens the shared definition route and successful creation targets `工程実行`.
- Confirm conversion functions preserve both trace arrays.
- Confirm material-action confirmation is unavailable in trace authoring.
- Confirm standard tenant users cannot open or see the manual-step create action.
- Confirm a second manual step displays the next number from the current batch rather than the released recipe snapshot.
- Confirm completion rejects missing required traces and numeric values outside authored range/precision constraints in both completion paths.
- Confirm malformed material requirements fail instead of being silently omitted.
- Run `git diff --check` and review the scoped diff.

## Final Decisions
- Recipe Edit and Batch Edit use the same `RecipeStepEditor.vue` source for process-step definition.
- Batch Edit's reduced add-step modal is removed.
- The shared page captures main information, materials, equipment, parameters, QA, and trace definitions.
- Recipe mode persists reusable references and custom definitions on the executable recipe node.
- Batch mode resolves reusable trace definitions before invoking the atomic create RPC.
- Successful manual-step creation routes to `工程実行`, separating definition entry from actual-result entry.
- Released recipe-generated batch steps remain immutable in this flow.
- Material actions remain canonical on actual-material rows and are not authored as trace fields.
- Manual batch-step creation is tenant-admin-only in the Batch Edit action, route guard, and RPC.
- The manual-step page reads the current batch maximum for display, while `public.batch_step_manual_create` remains authoritative for the inserted `step_no`.
- Trace completion rules are shared by normal and backflush completion through `public._assert_batch_step_trace_completion`.
- Trace execution preserves and validates numeric minimum, maximum, and decimal precision; boolean trace values use an explicit blank/yes/no control so required `false` values remain representable.
- Material requirements are validated before the create RPC filters non-consumption rows.

## Validation Results
- Frontend production build and `vue-tsc` type-check: passed after the review fixes; the existing Vite large-chunk warning remains.
- Targeted ESLint for changed Vue/TypeScript/router files: passed.
- English/Japanese locale JSON and recipe schema JSON parsing: passed.
- Embedded SQL recipe schema and `docs/data/recipe_schema_v2.json` equivalence: passed.
- SQL deploy dry-run and stored-function version review: passed.
- Runtime SQL validation for the new helper and changed completion/create functions was attempted but could not run because the sandbox could not access the local Docker daemon and escalation was unavailable.
- The Playwright suite contains eight existing tests, but none target this new workflow; `npm run e2e:list` passed and the unrelated suite was not executed.
- `git diff --check`: passed.
- Browser verification was unavailable because no in-app browser instance was connected.

## Active Implementation Task: Server Backup And Restore Scripts

## Goal
- Implement server-side backup and restore commands from the accepted grand design.
- Back up PostgreSQL, the deployed Vue tree, Supabase Edge Functions, deployment history, and local Supabase Storage into one verified `.tar.zst` archive.
- Optionally upload the archive and checksum sidecar to a private S3 prefix using normal SSE-S3 encryption.
- Restore one exact local or S3 archive only after path, environment, compatibility, archive, checksum, role, and database-stream validation.

## Scope
- Add shared non-secret settings for `stage`, `localtest`, and `prod`, with environment-variable overrides.
- Add shared helpers for CLI validation, dry-run output, dependency checks, atomic operation locking, safe archive inspection/extraction, checksums, filesystem inventory, PostgreSQL catalog capture, and S3 transfer.
- Add `scripts/backup_server.sh` with `local`, `s3`, and `both` destinations and `online` or `quiesced` consistency.
- Preserve PostgreSQL ownership and ACLs, capture globals without role passwords, inventory required roles and catalog objects, and validate the complete custom dump stream with container-matched tools.
- Capture Vue, Edge Functions, deployment history, and local Storage bytes without following unsafe links.
- Add `scripts/restore_server.sh` with `in-place` and `disaster` modes, explicit data-loss acknowledgement, pre-mutation safety backup, staged filesystem replacement, complete database restore, catalog comparison, and health checks.
- Support local archive paths and confined S3 URIs; verify the external and internal SHA-256 checksums before mutation.
- Add focused shell tests for help, argument rejection, dry-run plans, archive path validation, and syntax.
- Keep the accepted architecture and future production gates in `specs/server-backup-restore-grand-design.md`.

## Non-Goals
- Do not run a real backup, restore, or S3 upload against a shared server during implementation validation.
- Do not create or change a server image, S3 bucket, IAM role, systemd unit, Docker service, or production database.
- Do not implement external S3-backed Supabase Storage capture in this pass; reject `STORAGE_BACKEND=s3` so an incomplete bundle cannot report success.
- Do not implement automated retention, isolated full-stack restore drills, WAL archiving/PITR, or deployment-script lock integration in this pass.
- Do not include plaintext secrets, role passwords, SSH keys, or AWS credentials in an archive.

## Affected Files
- `specs/current-task.md`
- `specs/server-backup-restore-grand-design.md`
- `scripts/backup_restore_settings.sh`
- `scripts/backup_restore_common.sh`
- `scripts/backup_server.sh`
- `scripts/restore_server.sh`
- `scripts/tests/backup_restore_scripts_test.sh`

## Data Model / API Changes
- No application database schema or HTTP API changes.
- `backup_server.sh` accepts environment, consistency, destination, output directory, confirmation, and dry-run options.
- `restore_server.sh` accepts one archive, environment, restore mode, explicit data-loss acknowledgement, confirmation, and dry-run options.
- Backup metadata uses bundle schema version 1, canonical JSON where practical, internal `SHA256SUMS`, and an external archive checksum sidecar.

## Validation Plan
- Run `bash -n` for every new shell script.
- Run the focused shell test suite without Docker or network access.
- Run help and dry-run commands for `stage`, `localtest`, and `prod` policy branches.
- Confirm restore rejects missing acknowledgement, cross-environment filenames/manifests, unsafe archive entries, unsupported Storage backends, and unconfined S3 URIs.
- Confirm scripts never pass `--no-owner` or `--no-privileges` to `pg_dump`/`pg_restore`.
- Confirm restore validates the full dump stream before mutation and uses `--clean --if-exists --single-transaction --exit-on-error` for the real database restore.
- Run `shellcheck` when installed; otherwise report it unavailable.
- There are no project application unit/lint/type-check targets affected by these standalone shell scripts; run the shell test suite as the unit check and syntax/static scans as lint/type-check equivalents.
- Run `git diff --check` and review the final diff for accidental changes.

## Final Decisions
- Added `scripts/backup_server.sh`, `scripts/restore_server.sh`, shared settings/helpers, and `scripts/tests/backup_restore_scripts_test.sh`.
- Backup captures one custom PostgreSQL dump with owners/ACLs, password-free globals, exact role attributes/memberships, a canonical catalog including constraints and security state, Vue, Edge Functions, deployment history, and local Storage bytes/object inventory.
- PostgreSQL dump, catalog, and role inventory use one exported repeatable-read snapshot. The container-matched `pg_restore` validates both the archive TOC and the complete SQL stream from a private container-side temporary file.
- Restore verifies external/internal SHA-256 checksums, archive paths/types, manifest/environment/image compatibility, PostgreSQL major version, exact required-role attributes, Storage inventory, and the complete DB stream before mutation.
- Real restore requires root, `--accept-data-loss`, staging, an operation lock, writer quiescence/session termination, and a verified safety backup. Production safety backup uses both local and verified S3 destinations.
- DB restore uses `--clean --if-exists --single-transaction --exit-on-error`, preserves owners/ACLs, and must reproduce the source catalog SHA-256 before filesystem components are committed.
- Local Storage, Edge Functions, and Vue use staged whole-tree replacement. In-place restore preserves current deployment history; disaster restore uses bundled history.
- S3 backup requires a private bucket with all Block Public Access flags, versioning, SSE-S3 `AES256`, provider SHA-256, object metadata binding, and an independent production download/hash check. No KMS dependency was added.
- Production restore requires a checksummed successful external full-component restore-verification report. The isolated verifier that creates this report remains a later phase, so production restore is intentionally gated.
- External S3-backed Supabase Storage remains unsupported and fails closed; the script never marks a reference-only or partial Storage backup complete.
- Deployment/rollback do not yet acquire this new lock, scheduling/retention/alerts are not implemented, and real server path/owner/health configuration still requires Phase 0 inventory.
- The complete accepted design remains in `specs/server-backup-restore-grand-design.md` and now records implemented versus pending phases.
- The requested zip is standardized as a `.tar.zst` backup bundle because it preserves Unix permissions and executable bits; this implementation rejects all links and special files to keep extraction fail-closed.
- Production requires a successfully verified off-host S3 copy; stage/localtest may retain local-only bundles by configuration.
- The server image contains runtime tools and immutable configuration templates, but not mutable data or plaintext secrets.
- Backup bundles contain PostgreSQL data with ACLs, a role/global-object inventory without role passwords, Vue, Edge Functions, deployment history, and exact local/S3-backed Supabase Storage bytes plus an object manifest.
- Backup and restore share an environment operation lock with each other. The design requires deploy/rollback to adopt it too, but that integration is not implemented yet.
- Production-consistent backup quiesces non-database services before capturing database and local/S3-backed Storage state; online backup is allowed only when its weaker consistency is explicitly accepted.
- In-place restore creates and verifies a safety bundle after quiescing writers and before modifying any component; production requires its off-host S3 copy before restore continues.
- Database restore preserves privileges and exact object ownership, requires all owner/ACL roles to exist, and does not use `--no-owner` or `--no-privileges`.
- Every bundle contains a canonical database catalog inventory and fingerprint for object owners, constraints and their state, indexes, triggers, RLS/policies, functions/security mode, extensions, ACLs, and default privileges.
- Database compatibility also records database owner/encoding/locale/ACL/settings plus required non-secret role attributes and memberships; role passwords remain outside the bundle.
- Backup validation uses the version-matched PostgreSQL container for `pg_restore --list` and a full archive-to-SQL stream check; the manifest records exact dump/restore tool versions.
- Production disaster-recovery readiness requires isolated restoration of every included component. A bundle is not `full_restore_verified` merely because its checksums, table of contents, or database catalog are readable.
- Verification is component-specific; `full_restore_verified` requires database, Vue, Edge Functions, and Storage restore verification for every included component.
- The design requires S3-backed Supabase Storage to be bundled by exact key/version/checksum/bytes. The current implementation rejects that backend until its adapter exists; bucket versioning alone is not accepted as a snapshot.
- Production requires a private versioned S3 bucket, normal server-side encryption, a prefix-scoped instance role, SHA-256 sidecars, provider or independent full-object checksum verification, and restore-verification reports.
- Each retained production bundle keeps its exact server image available and launch-tested; cross-account/region image copies are optional hardening configured when regional disaster recovery is required.
- `pg_dump`, the canonical database catalog, and required-role inventory are captured from one exported repeatable-read PostgreSQL snapshot.
- Restore supports `in-place` and `disaster` modes, rejects cross-environment archives, and requires `--accept-data-loss` for any non-empty target.
- Exact manifest-listed server-image build identity is required for disaster restore; in-place restore requires a matching compatibility identifier and PostgreSQL major version.
- Full design: `specs/server-backup-restore-grand-design.md`.
- Design validation:
  - reviewed existing deploy settings/backup behavior, local backup helpers, migration restore notes, and Supabase Storage usage;
  - reviewed project DDL containing primary/foreign/unique/check constraints, triggers, indexes, and RLS policies;
  - reviewed the project's `SECURITY DEFINER` functions and changed the design from owner omission to exact owner preservation;
  - added source/target catalog fingerprints, version-matched TOC/full-stream checks, and isolated restore verification;
  - expanded isolated verification to DB, Vue, Edge Functions, and Storage before `full_restore_verified`;
  - replaced external Storage references with exact bundled bytes and object-version/checksum manifests;
  - retained image retention/launch tests, exported DB snapshots, and independent S3 byte verification while simplifying encryption/integrity controls to private versioned S3, normal server-side encryption, scoped IAM, and SHA-256;
  - confirmed KMS signing, mandatory Object Lock, separate backup accounts/roles, and cross-region replication are optional hardening rather than v1 requirements;
  - retained the functional/recovery findings in acceptance tests while making advanced cryptographic/immutability hardening optional per the updated requirement and documenting the accepted tamper-resistance tradeoff;
  - confirmed all referenced existing repository files are present;
  - parsed the updated illustrative backup manifest successfully with `jq`;
  - confirmed required ownership/constraint verification clauses are present and obsolete owner-omission clauses are absent;
  - checked the new design for trailing whitespace and non-ASCII content;
  - `git diff --check`: passed;
  - Docker-backed matched-tool validation was deferred during the design-only pass and completed during implementation validation below.
- Implementation validation:
  - `bash -n` for all five new shell files: passed.
  - focused shell tests: 9 passed, including stage/localtest/prod dry-run policy, online local-Storage rejection, legacy-env rejection, data-loss acknowledgement, S3 prefix confinement, filenames with spaces, and link rejection.
  - generated PostgreSQL catalog and role SQL executed read-only against local `supabase_db_beer`: passed; catalog was valid JSON and included constraint/routine inventories.
  - exported repeatable-read snapshot was consumed by `pg_dump`, catalog generation, and role generation against local `supabase_db_beer`: passed.
  - container-matched custom dump TOC and full archive-to-SQL stream validation: passed on a temporary 2.2 MB dump.
  - owner/privilege omission scan: no `--no-owner` or `--no-privileges` in the new scripts.
  - `shellcheck`: not run because it is not installed.
  - application unit tests, lint, and type-check are not affected by these standalone scripts; the focused shell suite and `bash -n` are the applicable unit/static checks.
  - `git diff --check`: passed.

## Active Implementation Task: Stage and Localtest Frontend Build Modes

## Goal
- Use the renamed frontend env files during remote deploy: `.env.stage` for `stage` and `.env.localtest` for `localtest`.

## Scope
- Update this spec and the existing remote deploy tool spec before changing source/scripts.
- Add frontend package scripts for `build:stage` and `build:localtest`.
- Update `scripts/deploy_remote.sh` so:
  - `--env stage` runs `npm run build:stage`
  - `--env localtest` runs `npm run build:localtest`
  - `--env prod` continues running `npm run build:prod`
- Update deployment docs that still mention `.env.test` / `build:test` for the renamed stage environment.
- Keep the existing SQL deploy order, SSH behavior, remote backup, and Vue upload behavior unchanged.

## Non-Goals
- Do not edit env file contents.
- Do not remove test-mode references used only by automated tests or local Playwright unless they are deploy docs.
- Do not change production build behavior.

## Affected Files
- `specs/current-task.md`
- `specs/remote-sql-vue-deploy-tool.md`
- `beeradmin_tail/package.json`
- `scripts/deploy_remote.sh`
- `docs/supabase_test_environment_migration_manual.md`

## Data Model / API Changes
- No database or application API changes.
- Frontend npm scripts add `build:stage` and `build:localtest`.
- Remote deploy uses Vite modes `stage`, `localtest`, and `prod`.

## Validation Plan
- Run JSON parse for `beeradmin_tail/package.json`.
- Run `npm run build:stage -- --emptyOutDir=false` in `beeradmin_tail`.
- Run `npm run build:localtest -- --emptyOutDir=false` in `beeradmin_tail`.
- Run `scripts/deploy_remote.sh --dry-run --env stage --current HEAD~1 --target HEAD` and verify `npm run build:stage`.
- Run `scripts/deploy_remote.sh --dry-run --env localtest --current HEAD~1 --target HEAD` and verify `npm run build:localtest`.
- Run `bash -n scripts/deploy_remote.sh`.
- Run `git diff --check` for touched files.

## Final Decisions
- `beeradmin_tail/package.json` now defines:
  - `build:stage`: `vite build --mode stage`
  - `build:localtest`: `vite build --mode localtest`
- `scripts/deploy_remote.sh` now maps:
  - `--env stage` to `npm run build:stage`
  - `--env localtest` to `npm run build:localtest`
  - `--env prod` remains `npm run build:prod`
- Stage deploy now reads `.env.stage`; localtest deploy reads `.env.localtest`.
- The stage/localtest SSH settings, SQL ordering, backup flow, and Vue upload flow are unchanged.
- `docs/supabase_test_environment_migration_manual.md` now documents `.env.stage` and `build:stage`.
- Validation run:
  - JSON parse for `beeradmin_tail/package.json`: passed.
  - `bash -n scripts/deploy_remote.sh`: passed.
  - `scripts/deploy_remote.sh --dry-run --env stage --current HEAD~1 --target HEAD`: passed; output uses `npm run build:stage`.
  - `scripts/deploy_remote.sh --dry-run --env localtest --current HEAD~1 --target HEAD`: passed; output uses `npm run build:localtest`.
  - `npm run build:stage -- --emptyOutDir=false` in `beeradmin_tail`: passed with existing large-chunk Vite warning.
  - `npm run build:localtest -- --emptyOutDir=false` in `beeradmin_tail`: passed with existing large-chunk Vite warning.
  - Stale deploy-reference scan for `build:test`, `--mode test`, `.env.test`, and `npm run build:test`: only this task scope text remains.
  - `git diff --check -- specs/current-task.md specs/remote-sql-vue-deploy-tool.md scripts/deploy_remote.sh docs/supabase_test_environment_migration_manual.md beeradmin_tail/package.json`: passed.

## Active Implementation Task: SQL Deploy Dependency Ordering

## Goal
- Ensure SQL deploy scripts apply registry definition seed files before MES recipe seed files so prerequisites like `recipe_body_schema_v2` exist before dependent recipe DML such as `mes_recipe_highly_lively_ipa_10_b0349.sql`.

## Scope
- Update this spec and the existing remote deploy tool spec before changing shell scripts.
- Add deterministic SQL deploy ordering to `scripts/deploy_remote.sh`, `scripts/export_sql_deploy_commands.sh`, and `scripts/sql_deploy_local.sh`.
- Preserve existing exclusion of operator/helper SQL files under `scripts/`.
- Keep existing high-risk SQL safety checks, dry-run behavior, remote backup behavior, and Vue deploy sequencing unchanged.
- Apply SQL files in deployment phases:
  - `DB/ddl/*`
  - `DB/dml/registry_def/*`
  - other `DB/dml/*`
  - `DB/function/*`
  - all remaining deployable SQL paths
- Preserve path order within each phase.

## Non-Goals
- Do not rename SQL files or move directories.
- Do not bypass prerequisite checks inside seed files.
- Do not continue to Vue deployment after any SQL failure.

## Affected Files
- `specs/current-task.md`
- `specs/remote-sql-vue-deploy-tool.md`
- `scripts/deploy_remote.sh`
- `scripts/export_sql_deploy_commands.sh`
- `scripts/sql_deploy_local.sh`

## Data Model / API Changes
- No database or application API changes.
- Deploy output order changes only for changed SQL files.

## Validation Plan
- Run `bash -n scripts/deploy_remote.sh`.
- Run `bash -n scripts/export_sql_deploy_commands.sh`.
- Run `bash -n scripts/sql_deploy_local.sh`.
- Run dry-run remote deploy for `localtest` from `main` to `HEAD` and verify `DB/dml/registry_def/recipe_body_schema_v2.sql` appears before `DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`.
- Run dry-run local SQL deploy from `main` and verify the same ordering.
- Run `git diff --check` for touched files.

## Final Decisions
- SQL deploy scripts now sort changed deployable SQL files into phases before safety checks, dry-run output, copy, and execution:
  - `DB/ddl/*`
  - `DB/dml/registry_def/*`
  - other `DB/dml/*`
  - `DB/function/*`
  - remaining deployable SQL paths
- This makes `DB/dml/registry_def/recipe_body_schema_v2.sql` run before `DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`.
- The same ordering is used by remote deploy, remote SQL command export, and local SQL deploy.
- `scripts/deploy_remote.sh` dry-run Vue upload output now prints the `dist` directory quoted with the wildcard outside the quotes, so the preview remains copy-pasteable.
- Validation run:
  - `bash -n scripts/deploy_remote.sh`: passed.
  - `bash -n scripts/export_sql_deploy_commands.sh`: passed.
  - `bash -n scripts/sql_deploy_local.sh`: passed.
  - `scripts/deploy_remote.sh --dry-run --env localtest --current main --target HEAD`: passed; SQL list, command preview, and planned apply commands put `recipe_body_schema_v2.sql` before `mes_recipe_highly_lively_ipa_10_b0349.sql`.
  - `scripts/sql_deploy_local.sh --dry-run main`: passed; SQL list and planned local psql commands use the same ordering.
  - `git diff --check -- specs/current-task.md specs/remote-sql-vue-deploy-tool.md scripts/deploy_remote.sh scripts/export_sql_deploy_commands.sh scripts/sql_deploy_local.sh`: passed.

## Active Implementation Task: Stage and Localtest Remote Deploy Environments

## Goal
- Rename the old keyed `test` remote deploy environment to `stage`.
- Keep the new `localtest` deployment environment using host `192.168.11.101` with default SSH authentication and no configured key file.

## Scope
- Update this spec and the existing remote deploy tool spec before changing shell scripts.
- Extend `scripts/deploy_remote.sh` so `--env localtest` is accepted alongside `stage` and `prod`.
- Rename the old keyed `test` deploy environment to canonical `stage` while preserving the same host, key path, build command, and remote behavior.
- Configure `localtest` in `scripts/deploy_remote_settings.sh`.
- Configure the old test host/key as `STAGE_HOST` and `STAGE_SSH_KEY`.
- Make SSH/SCP key arguments conditional so existing keyed `stage`/`prod` deploys keep using `-i` and still require a key, while `localtest` omits `-i` when no key is configured.
- Keep current SQL diff, Edge Function deploy, Vue build, backup, version-file, and production source-map behavior unchanged.
- Preserve operator command preview output for both keyed and keyless environments.

## Non-Goals
- Do not change remote paths, database container names, SSH user, or backup layout.
- Do not add deployment to the local Docker-only SQL deploy script.
- Do not change production host/key settings.
- Do not change the old test/stage host or key value.

## Affected Files
- `specs/current-task.md`
- `specs/remote-sql-vue-deploy-tool.md`
- `scripts/deploy_remote.sh`
- `scripts/deploy_remote_settings.sh`
- `scripts/export_sql_deploy_commands.sh`

## Data Model / API Changes
- No database or application API changes.
- CLI accepts `--env stage` and `--env localtest`.
- `stage` is the canonical env name for the old keyed test server.
- Settings support `LOCALTEST_HOST` and optional `LOCALTEST_SSH_KEY`.
- Settings support `STAGE_HOST` and `STAGE_SSH_KEY` for the old keyed test server.
- Local successful deploy history for this environment is written to `scripts/localtest_version`.
- Local successful deploy history for the stage environment is written to `scripts/stage_version`.

## Validation Plan
- Run `bash -n scripts/deploy_remote.sh`.
- Run `bash -n scripts/export_sql_deploy_commands.sh`.
- Run `scripts/deploy_remote.sh --help` and verify `stage` and `localtest` are documented.
- Run `scripts/export_sql_deploy_commands.sh --help` and verify keyless preview is documented.
- Run dry-run deploys with explicit current/target commits for `localtest`, `stage`, and `prod` to verify:
  - `localtest` uses `npm run build:localtest` and omits `-i`.
  - `stage` uses `npm run build:stage`.
  - `stage` and `prod` keep key-based SSH/SCP commands.
  - `prod` still removes source maps.

## Final Decisions
- `scripts/deploy_remote.sh` now accepts `--env stage` and `--env localtest`.
- The old keyed `test` environment is now named `stage`.
- `localtest` resolves to `LOCALTEST_HOST="192.168.11.101"` from `scripts/deploy_remote_settings.sh`.
- `stage` uses `npm run build:stage`.
- `localtest` uses `npm run build:localtest`, writes dry-run/local success rows to `scripts/localtest_version`, and uses the same remote paths, backup flow, SQL flow, Edge Function flow, and version-row format as the other environments.
- `LOCALTEST_SSH_KEY` is intentionally empty by default. When it remains empty, `localtest` emits and runs `ssh`/`scp` without `-i`.
- `stage` and `prod` still require configured key paths and their dry-run output continues to include `-i ./test.pem` and `-i ./production.pem`.
- `scripts/export_sql_deploy_commands.sh` now supports `--no-ssh-key` so SQL command previews can match keyless localtest SSH behavior without changing its default keyed behavior.
- Validation run:
  - `bash -n scripts/deploy_remote.sh`: passed.
  - `bash -n scripts/export_sql_deploy_commands.sh`: passed.
  - `scripts/deploy_remote.sh --help`: passed and documents `stage|localtest|prod`.
  - `scripts/export_sql_deploy_commands.sh --help`: passed and documents `--no-ssh-key`.
  - `scripts/deploy_remote.sh --dry-run --env localtest --current HEAD~1 --target HEAD`: passed; output used host `192.168.11.101`, build `npm run build:localtest`, and keyless `ssh`/`scp`.
  - `scripts/deploy_remote.sh --dry-run --env stage --current HEAD~1 --target HEAD`: passed; output used the old test host, build `npm run build:stage`, retained `-i ./test.pem`, wrote `env:"stage"`, and planned local append to `scripts/stage_version`.
  - `scripts/deploy_remote.sh --dry-run --env prod --current HEAD~1 --target HEAD`: passed; output retained `-i ./production.pem`, `npm run build:prod`, and source-map removal.
  - `scripts/deploy_remote.sh --dry-run --env test --current HEAD~1 --target HEAD`: failed as expected with `error: --env must be stage, localtest, or prod`.
  - `scripts/export_sql_deploy_commands.sh --no-ssh-key HEAD~1 192.168.11.101 /home/ubuntu/deploy/sql_deploy`: passed with no SQL files in the tested diff.
  - `scripts/export_sql_deploy_commands.sh --pem-file ./test.pem HEAD~1 192.168.11.101 /home/ubuntu/deploy/sql_deploy`: passed with no SQL files in the tested diff.
  - `git diff --check -- specs/current-task.md specs/remote-sql-vue-deploy-tool.md scripts/deploy_remote.sh scripts/deploy_remote_settings.sh scripts/export_sql_deploy_commands.sh`: passed.
  - `shellcheck`: not run because it is not installed in this environment.

## Active Implementation Task: Batch Edit Brewing Ledger Preview Button

## Goal
- Add a clearly labeled `仕込簿プレビュー` action on Batch Edit that shows the brewing ledger in the browser instead of generating an Excel download.

## Scope
- Update this spec and existing Batch Edit UI docs before changing source.
- Keep the existing Excel workbook export helper available but do not use it for this preview button.
- Add a browser modal preview with `Brewing Sheet` and `Fermentation Sheet` tabs.
- Reuse the current batch, released recipe snapshot, execution summary rows, and filling rows already loaded on Batch Edit.
- Share extraction logic with the existing brewing-ledger helper so browser preview data stays aligned with the workbook layout.
- Refine the preview so it follows the supplied `仕込み帳簿.xlsx` sheet structure:
  - Brewing Sheet: 12-column numbered process ledger from target, checker/malt/water adjustment, milling, mashing, lautering, boiling, whirlpool, cooling, and memo.
  - Fermentation Sheet: 16-column ledger with fermentation daily rows, yeast/additions/disposal, transfer, sample check, and filling blocks.
- Preview sheet ruled lines must be visible in the browser; do not rely only on per-cell borders that can disappear under global CSS/theme rendering.
- Preview must not expose black grid background in unoccupied sheet slots; the sheet canvas itself stays white.
- Preview must provide zoom controls because the workbook-like sheet is wider than the Batch Edit modal viewport.
- Preview presentation should follow the existing Recipe Preview pattern: gray scroll canvas, centered fixed-width white sheet, compact toolbar above the document.
- Brewing ledger preview and Excel export must not populate material/addition rows from planned recipe material definitions such as `material_requirements[]`.
- Until Batch Edit exposes actual material detail rows, material/addition cells in preview/export remain blank instead of falling back to planned material.
- Compare the browser preview against `仕込み帳簿.xlsx` and refine exact visible workbook labels, unit rows, and section blocks where practical without changing backend data contracts.

## Non-Goals
- Do not download an `.xlsx` from `仕込簿プレビュー`.
- Do not remove the existing Excel exporter helper or template asset.
- Do not add backend APIs.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchedit.md`
- `beeradmin_tail/src/components/batch/BrewingLedgerPreviewDialog.vue`
- `beeradmin_tail/src/lib/brewingLedgerExport.ts`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Parse locale JSON files.
- Run focused ESLint for `BatchEdit.vue`, `BrewingLedgerPreviewDialog.vue`, and `brewingLedgerExport.ts`.
- Run frontend type-check.
- Run `git diff --check` for touched files.

## Final Decisions
- Batch Edit now presents `仕込簿プレビュー` as an in-browser preview action.
- The action opens a modal dialog instead of generating or downloading an `.xlsx`.
- The preview dialog renders two document-style tabs:
  - `Brewing Sheet`
  - `Fermentation Sheet`
- The preview was refined to resemble the supplied workbook structure rather than a generic summary table.
- The browser layout uses fixed paper width, visible 1px grid lines, gray section headers, merged-cell-like spans, and workbook labels from the template where practical.
- Preview grid lines are rendered with per-cell outlines on a white sheet grid, so unoccupied grid slots cannot appear as black blocks.
- Preview zoom defaults below 100% and supports zoom out, zoom in, and reset to 100%.
- Preview uses the same gray-canvas / centered-white-sheet interaction pattern as Recipe Preview, with zoom layered on top for this wider workbook sheet.
- Zoom defaults to 75%, has compact icon buttons for zoom out/in, and the percentage button resets the sheet to 100%.
- Material/addition rows no longer read planned recipe material rows; both browser preview and Excel export use actual material rows only when those rows are present in the Batch Edit read model.
- `brewingLedgerExport.ts` no longer reads `recipe_body.flow.process_tree[].material_requirements[]` for brewing-ledger material/addition output.
- Browser preview labels were tightened against the workbook template, including exact mashing labels, cooling fermenter scale/missing rows, transfer ABV/memo rows, sample-check decision row, filling unit rows, and canning/filler memo rows.
- `beeradmin_tail/src/lib/brewingLedgerExport.ts` now exposes a `buildBrewingLedgerPreviewModel` helper so the browser preview uses the same recipe/material/filling extraction path as the existing workbook helper.
- The existing Excel workbook helper and `public/templates/仕込み帳簿.xlsx` remain available, but Batch Edit no longer calls them from the preview button.
- Validation run:
  - Locale JSON parse for `ja.json` and `en.json`: passed.
  - Focused ESLint for `BatchEdit.vue`, `BrewingLedgerPreviewDialog.vue`, and `brewingLedgerExport.ts`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check` for touched files: passed.
  - Source search confirmed `brewingLedgerExport.ts` no longer references `material_requirements`.
  - Local Vite dev server started successfully at `http://127.0.0.1:5178/` after `5173`, `5174`, `5175`, `5176`, and `5177` were already in use.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.

## Active Implementation Task: Shared Material Picker Dialog

## Goal
- Define a reusable, simple modal dialog for choosing materials by material-type tree and optionally adding a material type or material from the same flow.

## Scope
- Update this spec and existing process-step material/output docs.
- Add a shared UI spec for a reusable material picker dialog.
- Implement the reusable material picker component.
- Integrate the picker into process-step material input and output rows.
- Cover material-type tree browsing, material search/list, selection result payload, and lightweight creation.
- Keep creation optional and permission-controlled by the caller.
- Keep the dialog generic so it can be reused by process-step inputs, process-step outputs, recipe material rows, inventory receipt/movement pages, and material master shortcuts.

## Non-Goals
- Do not design full material master maintenance inside the picker.
- Do not add lot/inventory allocation behavior to this picker; stock/lot selection remains a separate inventory selector concern.
- Do not create 酒母-specific behavior.
- Do not replace every existing material selector in this slice.

## Affected Files
- `specs/current-task.md`
- `docs/UI/material_picker_dialog.md`
- `specs/process-step-material-inventory-grand-design.md`
- `docs/UI/batch_step_execution.md`
- `beeradmin_tail/src/components/common/MaterialPickerDialog.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Review docs for consistency with `mes.mst_material` and `public.type_def` material-type usage.
- Parse locale JSON files.
- Run focused ESLint for the new picker component and process-step page.
- Run frontend type-check.
- Run `git diff --check` for touched docs/spec files.

## Final Decisions
- Added `docs/UI/material_picker_dialog.md` as the shared spec for reusable material selection.
- The picker browses `public.type_def` material types as a tree and lists active `mes.mst_material` rows under the selected type subtree.
- The picker returns both material type and material identity so callers can fill input/output rows consistently.
- Lightweight creation is optional and caller-controlled:
  - create material type under the selected tree node
  - create material under the selected material type
- Creation remains intentionally minimal; full material/type maintenance stays on dedicated master pages.
- The picker does not choose lots, stock, equipment, or storage destination. Those stay in inventory selector and destination controls.
- Implemented `MaterialPickerDialog.vue` as a reusable component under `src/components/common`.
- Process-step input rows now expose the shared picker beside the existing material dropdown, restricted to recipe-allowed material types.
- Process-step output rows now open the shared picker and store selected `material_type_id`, `material_id`, `uom_id`, and display labels.
- Process-step output save/post payloads now include `material_id` and `uom_id` while preserving `output_material_type`, `output_name`, and `uom_code` for compatibility/audit labels.
- Validation run:
  - Locale JSON parse for `ja.json` and `en.json`: passed.
  - Focused ESLint for `MaterialPickerDialog.vue` and `BatchStepExecution.vue`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check` for tracked touched files: passed.
  - explicit trailing-whitespace scan for new and touched files: passed.
  - Full no-fix ESLint (`npm exec eslint -- . --max-warnings=0`): failed on pre-existing/generated files outside this change set, including `playwright-report/trace/assets/*`, template/demo components without `script lang`, and existing unused imports.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.

## Active Documentation Task: Process Step Material Output Refinement

## Goal
- Refine the process step material output design so output rows choose material type/material from master data and can store outputs into site inventory or equipment/tanks with equipment availability rules.

## Scope
- Update this spec and existing process-step material/output docs.
- Document output material master selection rules.
- Document storage destination behavior for site inventory versus equipment/tank.
- Document equipment availability filtering based on step requirements and equipment status.
- Document row-per-destination behavior for outputs split across multiple equipment.
- Document that selecting output equipment should create or confirm a process-step equipment assignment.

## Non-Goals
- Do not implement UI or backend changes in this documentation pass.
- Do not add 酒母-specific output behavior.
- Do not change existing inventory posting functions in this pass.

## Affected Files
- `specs/current-task.md`
- `specs/process-step-material-inventory-grand-design.md`
- `docs/UI/batch_step_execution.md`

## Validation Plan
- Review docs for consistency with existing equipment inventory dimension design.
- Run `git diff --check` for touched docs/spec files.

## Final Decisions
- Material output rows choose `material_type_id` first and then `material_id` from active material master rows under that type.
- Planned outputs default from the released step snapshot; extra outputs still require an existing active material master row.
- One output row represents one material and one destination. Outputs split across multiple equipment/tanks should create multiple rows.
- Destination choice remains generic: site inventory or equipment/tank.
- Equipment destination selection should be filtered by active/usable equipment, site context, step equipment requirements, and conflicting reservations/assignments.
- Selecting output destination equipment should also reuse, create, or confirm the process-step equipment assignment.
- Equipment assignment is supporting execution context; inventory posting still depends on `dst_equipment_id` on the output movement line.
- Validation run:
  - `git diff --check -- specs/current-task.md specs/process-step-material-inventory-grand-design.md docs/UI/batch_step_execution.md`: passed.

## Active Implementation Task: Batch Create Scale Factor Placement

## Goal
- Move the Batch Create modal's `スケール係数` field directly under the recipe selection area.

## Scope
- Update this spec and existing Batch List UI docs before changing Vue source.
- Change only the Batch Create modal field order.
- When recipe selection is visible, show `スケール係数` immediately after `レシピ`.
- Keep scale factor validation, default value, payload, and backend behavior unchanged.

## Non-Goals
- Do not change batch creation RPCs or data model.
- Do not change scale-factor labels or validation rules.
- Do not redesign the whole modal.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchlist.md`
- `beeradmin_tail/src/views/Pages/components/BatchCreateDialog.vue`

## Validation Plan
- Run focused ESLint for `BatchCreateDialog.vue`.
- Run frontend type-check if the template change needs it.
- Run `git diff --check` for touched files.

## Final Decisions
- Batch Create now shows `スケール係数` directly under `レシピ` when recipe selection is visible.
- When recipe selection is hidden, `スケール係数` remains visible in the original general field area so the scale-factor payload behavior is unchanged.
- Scale factor validation, default value, labels, payload, and backend behavior were not changed.
- Validations run:
  - Focused ESLint for `BatchCreateDialog.vue`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/batchlist.md beeradmin_tail/src/views/Pages/components/BatchCreateDialog.vue`: passed.

## Active Implementation Task: Batch Delete Preserves Backflush Material Issues

## Goal
- Allow batch cancellation to proceed when the only unsupported related movement is a posted material backflush issue (`RMISS-*` / `production_issue` / `meta.source = batch_step_backflush`) by preserving that inventory impact instead of rolling it back.

## Scope
- Update this spec and existing batch cancellation docs before changing SQL.
- Keep `public.product_move_rollback` limited to explicit supported product movement intents.
- Classify live `batch_step_backflush` material issue movements as preserved movements, not rollback targets and not blockers.
- Return preserved movement details in `batch_delete_rollback_preview` so the UI can tell the operator that inventory consumption remains posted.
- Keep unsupported non-backflush movements as blockers.
- Avoid tax-impact notifications for preserved-only archive cancellation because no movement is voided and live tax/inventory data is not changed by the cancellation.

## Non-Goals
- Do not add true rollback support for batch-step backflush issue movements in this slice.
- Do not change stock quantities for preserved RMISS movements.
- Do not add rollback support for batch-step intermediate receipts, unpacking, or other unsupported movement families.
- Do not bypass existing rollback RPC validation.

## Affected Files
- `specs/current-task.md`
- `docs/db/function/public.batch_delete_rollback.md`
- `docs/UI/batchlist.md`
- `specs/batch-delete-rollback-grand-design.md`
- `DB/function/86_public._batch_delete_rollback_plan.sql`
- `DB/function/88_public.batch_delete_rollback_execute.sql`
- `beeradmin_tail/src/views/Pages/components/BatchDeleteDialog.vue`
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Run SQL text checks for the changed function.
- Parse locale JSON files.
- Run focused ESLint for changed Vue files.
- Run frontend type-check if the focused Vue/type changes require it.
- Run `git diff --check` for touched files.
- If a local database is available later, verify preview/execute returns `can_execute = true` for a batch with only preserved `RMISS-*` material issue movement and does not call `product_move_rollback`.

## Final Decisions
- `public._batch_delete_rollback_plan` now classifies live `production_issue` movements with `meta.source = batch_step_backflush` as `preserved_movements` with `preserve_reason = posted_backflush_material_issue`.
- Preserved RMISS/backflush material issue movements are not added to `rollback_plan`, are not added to `blockers`, and are not passed to `product_move_rollback`.
- Preserved movements keep their posted inventory consumption; batch cancellation archives/cancels the batch only.
- Unknown non-backflush movements remain blockers.
- `affected_tax_reports` is now calculated from rollback targets, so preserved-only cancellation does not report tax impact when no movement is voided.
- `public.batch_delete_rollback_execute` stores preserved movement details in `mes_batches.meta.batch_cancellation`.
- Batch Delete confirmation shows preserved posted movements in a dedicated warning section.
- Validations run:
  - Locale JSON parse for `ja.json` and `en.json`: passed.
  - SQL text search confirmed preserved movement classification, preserve reason, and function comment versions.
  - `git diff --check` for touched files: passed.
  - Focused ESLint for `BatchDeleteDialog.vue` and `BatchList.vue`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
- Local DB execution was not run in this environment.

## Active Implementation Task: Process Step Material Inventory Grand Design Implementation

## Goal
- Implement the first production slice of the process-step material inventory grand design: batch scale factor, scaled recipe material plans, generic equipment/tank inventory destination support, and safer process-step material quantity defaults/checks.

## Scope
- Update this spec and existing docs before changing runtime source.
- Add `scale_factor` handling to batch creation UI and recipe-backed batch creation RPC payloads.
- Persist `scale_factor` on `mes_batches` and scale copied batch material plan quantities from released recipe data.
- Add equipment/tank as a real inventory balance dimension for inventory projection and output movement lines.
- Add output destination equipment support to process-step output posting.
- Default process-step actual material rows from copied/scaled planned quantities.
- Add a focused inventory availability check path from process-step material input rows where feasible with existing inventory read models.
- Harden server-side actual material validation and backflush after introducing equipment-split inventory rows.
- Support material input consumption from site stock or equipment/tank stock through the same inventory equipment dimension.

## Non-Goals
- Do not specialize 酒母 in process-step code; it remains a normal material using the generic inventory/equipment model.
- Do not redesign all inventory transaction functions in this slice; existing site-only flows may continue to write `equipment_id = null`.
- Do not reorder process steps or change batch execution navigation.
- Do not introduce a new inventory engine when existing inventory stored functions/read models can be extended.

## Affected Files
- `specs/current-task.md`
- `specs/process-step-material-inventory-grand-design.md`
- `docs/UI/batchlist.md`
- `docs/UI/batch_step_execution.md`
- `DB/ddl/inv_inventory.sql`
- `DB/ddl/inv_movement_lines.sql`
- `DB/ddl/mst_equipment.sql`
- `DB/function/100_public.batch_step_post_inventory_outputs.sql`
- `DB/function/101_public.create_batch_from_recipe_release.sql`
- `DB/function/105_public.create_batch_from_recipe_tree_release.sql`
- `DB/function/106_public.inventory_read_models.sql`
- `DB/function/94_public.raw_material_transactional_commands.sql`
- `DB/function/72_public.batch_step_complete_backflush.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `beeradmin_tail/src/views/Pages/components/BatchCreateDialog.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Run locale JSON parse for Japanese and English locale files.
- Run focused ESLint for touched Vue files.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.

## Final Decisions
- Batch Create now captures a positive `scale_factor`, passes it to recipe-backed release RPCs, and persists it on `mes_batches`.
- Flat recipe release reuses the existing `public.create_batch_from_recipe` function and scales copied `mes.batch_material_plan` rows afterward.
- Tree recipe release scales copied step material inputs/requirements/outputs and records `scale_factor`, `recipe_qty`, and `scaled_qty` metadata.
- Process Step Execution now defaults actual material quantities from scaled planned quantities.
- Actual material save now requires positive quantities and checks available inventory through `public.inventory_lot_balance_search` before saving.
- Actual material rows expose a source equipment/tank selector; blank means ordinary site stock.
- Actual material save payload includes the selected source site so existing batches without persisted source-site meta can still validate against the UI-selected site.
- UI source-site derivation from source equipment only considers material actual rows that will be saved, so an empty equipment-only row cannot affect inventory checks or RPC payloads.
- Process Step Execution shows a material source-site selector whenever material actual rows can be saved, not only for backflush completion, and blocks inventory checks/saves before `BSSMA018` when the source site is unresolved.
- Server-side actual material save validates positive quantities, planned material type compatibility for both planned and extra rows, source site/equipment compatibility, lot stock, and inventory availability.
- When only source equipment is provided, actual save and backflush derive the source site from the selected active equipment.
- Backflush consumes from the selected `source_equipment_id` when present; otherwise it consumes site-level inventory rows where `equipment_id is null`.
- Multiple actual rows may remain linked to one planned material row to support partial-lot consumption.
- Output rows can choose a destination site and optional equipment/tank; posting validates equipment/site and writes `dst_equipment_id`.
- Inventory movement lines and inventory projection now include equipment dimensions; existing site-only inventory commands continue to use `equipment_id = null`.
- New equipment foreign keys are added only after `public.mst_equipment` exists so dependency-sensitive SQL deploys do not fail on inline references.
- Inventory read models expose and filter source/destination equipment.
- New source-equipment validation errors are localized for material-actual save and backflush completion.
- Full selector-dialog UX, add-material shortcut, and recipe quantity tolerance/reason policy remain future rollout items.
- Validations run:
  - Locale JSON parse for `ja.json` and `en.json`: passed.
  - Focused ESLint for `BatchCreateDialog.vue`, `BatchList.vue`, and `BatchStepExecution.vue`: passed after finding fixes.
  - Focused ESLint for `BatchStepExecution.vue`: passed after the empty-row source-site derivation fix.
  - `npm run type-check` in `beeradmin_tail`: passed after finding fixes.
  - `npm run type-check` in `beeradmin_tail`: passed after the empty-row source-site derivation fix.
  - `git diff --check`: passed after finding fixes.
  - `git diff --check -- specs/current-task.md beeradmin_tail/src/views/Pages/BatchStepExecution.vue`: passed after the empty-row source-site derivation fix.
  - Full no-fix ESLint (`npm exec eslint -- . --max-warnings=0`): failed on pre-existing/generated files outside this change set, including `playwright-report/trace/assets/*`, template/demo components without `script lang`, and an existing unused import in `e2e/specs/recorded-operation-20260609-073734.spec.ts`.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.

## Active Implementation Task: Batch Edit Step List Material-Section Styling

## Goal
- Make the Batch Edit `工程実行一覧` section borrow the Recipe Edit Materials section design.

## Scope
- Update this spec and Batch Edit docs before changing source code.
- Restyle only the Batch Edit step execution list section.
- Use the Recipe Edit Materials section visual pattern: compact bordered white section, border-bottom header, compact table header/cells, and compact icon action buttons.
- Keep process-step add/delete, execution summary navigation, row detail navigation, and data loading unchanged.

## Non-Goals
- Do not change batch step execution data model or RPC calls.
- Do not change Recipe Edit Materials behavior.
- Do not add section show/hide toggles to Batch Edit.
- Do not change process-step order behavior.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchedit.md`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`

## Validation Plan
- Run focused ESLint for `BatchEdit.vue`.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.

## Final Decisions
- Batch Edit `工程実行一覧` now uses the same compact bordered section shell as Recipe Edit Materials.
- The section header now uses a border-bottom compact layout with summary chips and actions grouped on the right.
- The step table now uses compact `py-1.5` header cells and `py-1` body cells like the Recipe Edit Materials grid.
- Row actions now use compact icon buttons (`Eye`, `Trash2`) with accessible labels instead of text buttons.
- Step add/delete behavior, row detail navigation, execution summary navigation, and data loading were not changed.
- Validations run:
  - `npx eslint src/views/Pages/BatchEdit.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/batchedit.md beeradmin_tail/src/views/Pages/BatchEdit.vue`: passed.

## Active Implementation Task: Hide Batch Edit Target Table

## Goal
- Hide the released recipe target table on Batch Edit.
- Keep released recipe link/version summary and process-step add/delete behavior unchanged.

## Scope
- Update this spec and Batch Edit docs before changing source code.
- Remove the Batch Edit target table rendering.
- Remove Batch Edit target-table-only computed state, helper functions, and locale strings when they are no longer used.
- Keep target metric capture/display in Recipe Edit unchanged.

## Non-Goals
- Do not change recipe target metric data model or release snapshot content.
- Do not change batch process-step add/delete behavior.
- Do not change `public.batch_execution_detail_get` or any backend SQL.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchedit.md`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Parse both locale JSON files.
- Run focused ESLint for `BatchEdit.vue`.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.

## Final Decisions
- Batch Edit no longer renders a released recipe target table.
- Released recipe link/version summary remains visible in the basic information section.
- Removed Batch Edit target-table-only display code and locale strings.
- Recipe target metrics remain available in recipe data and Recipe Edit; this change is display-only for Batch Edit.
- Validations run:
  - Locale JSON parse for `ja.json` and `en.json`: passed.
  - `npx eslint src/views/Pages/BatchEdit.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/batchedit.md beeradmin_tail/src/views/Pages/BatchEdit.vue beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.

## Active Implementation Task: Batch Edit Step Maintenance

## Goal
- Let Batch Edit add a new process step and delete an existing process step without supporting step reordering.

## Scope
- Update this spec before changing source code.
- Update Batch Edit docs to replace the previous read-only step-list rule with add/delete-only step maintenance.
- Add a Batch Edit process-step add dialog.
- New steps append after the current maximum `mes.batch_step.step_no`; step order is never edited in place.
- Existing steps can be deleted from the Batch Edit execution table after confirmation.
- Keep dedicated step execution details on `/batches/:batchId/step/:stepId`.

## Non-Goals
- Do not add drag/drop or direct `step_no` editing.
- Do not reorder existing steps after delete.
- Do not add material plans, quality checks, equipment requirements, or execution details in the add-step dialog.
- Do not change `public.batch_execution_detail_get`.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchedit.md`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Run focused ESLint for `BatchEdit.vue`.
- Parse both locale JSON files.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.

## Final Decisions
- Batch Edit now provides `工程を追加` / `Add step` in the step execution section.
- New process steps are appended with `step_no = current max step_no + 10`; no existing `step_no` values are changed.
- Batch Edit now provides a delete action for existing process steps with confirmation.
- No step reordering UI was added; to change order, users must delete and add the step again.
- Added process-step add/delete locale strings in Japanese and English.
- Validations run:
  - Locale JSON parse for `ja.json` and `en.json`: passed.
  - `npx eslint src/views/Pages/BatchEdit.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/batchedit.md beeradmin_tail/src/views/Pages/BatchEdit.vue beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`: passed.

## Active Implementation Task: Material Action Dialog Compact Layout

## Goal
- Make the Recipe Edit `材料アクション` dialog narrower and reduce internal spacing.

## Scope
- Update this spec before changing source code.
- Compact only the material-action modal in `RecipeEdit.vue`.
- Reduce modal max width, modal padding, table minimum width, table cell padding, and input/select padding inside the dialog.
- Keep the existing material-action data model, validation, save behavior, and labels unchanged.

## Non-Goals
- Do not change recipe material-action fields or persistence.
- Do not redesign other Recipe Edit dialogs.
- Do not change Batch Step Execution material-action confirmation UI.

## Affected Files
- `specs/current-task.md`
- `docs/UI/mes/recipeedit.md`
- `beeradmin_tail/src/views/Pages/RecipeEdit.vue`

## Validation Plan
- Run focused ESLint for `RecipeEdit.vue`.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.

## Final Decisions
- Reduced the material-action dialog shell from `max-w-7xl` to `max-w-5xl`.
- Reduced modal overlay/body/header/footer padding for a tighter layout.
- Reduced the material-action table minimum width from `1480px` to `1040px`.
- Reduced table text size, row/cell padding, and input/select vertical padding in the material-action rows.
- Further reduced horizontal spacing between material-action columns by tightening table cell and input/select left-right padding to `px-0.5`.
- Kept all material-action fields, validation, persistence, and labels unchanged.
- Validations run:
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.

## Active Implementation Task: Batch Backflush Source Site Capture

## Goal
- Prevent `BSBC011` during step completion by capturing a batch manufacturing/source site at batch creation.
- Persist the selected site in the existing `mes_batches.meta.manufacturing_site_id` field used by backflush source-site resolution.

## Scope
- Update this spec before changing source code.
- Add a manufacturing/source site selector to the batch create dialog.
- Add a backflush source-site selector to the batch step execution page for existing batches whose batch metadata does not already resolve a source site.
- Load active site options without relying on PostgREST embedded foreign-key relationships.
- Include the selected site in the create payload and persist it into `mes_batches.meta.manufacturing_site_id`.
- Pass the same source-site value to recipe release RPC payloads for future backend compatibility, while still persisting through the existing post-create batch update.
- Pass the selected step-level source site through the existing `p_patch.source_site_id` field when completing a backflush step.
- Add Japanese and English locale strings for the new create field.

## Non-Goals
- Do not change `public.batch_step_complete_backflush` inventory posting behavior.
- Do not require equipment assignment as the source-site source.
- Do not backfill already-created batches in this slice.
- Do not alter site master relationships or PostgREST embeds.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchlist.md`
- `docs/UI/batch_step_execution.md`
- `beeradmin_tail/src/views/Pages/components/BatchCreateDialog.vue`
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Run focused ESLint for `BatchCreateDialog.vue`, `BatchList.vue`, and `BatchStepExecution.vue`.
- Run `npm run type-check` in `beeradmin_tail`.
- Parse both locale JSON files.
- Run `git diff --check` for touched files.

## Final Decisions
- Batch creation now loads active `mst_sites` rows with a flat query and shows an optional manufacturing/source site selector.
- The selected create-time site is saved to `mes_batches.meta.manufacturing_site_id` and `meta.source_site_id`.
- Recipe release RPC payloads also receive `source_site_id` and `manufacturing_site_id` for forward compatibility, while current backflush continues to use persisted batch meta or step patch data.
- Step execution now shows a backflush source-site selector when the step has planned material rows with `consumption_mode = backflush`.
- The step page defaults that selector from the existing resolver: batch meta, single equipment assignment site, or single reservation site.
- If the user completes a backflush step without a resolvable/selected source site, the UI stops before the RPC and shows a direct required-field message.
- Backflush completion passes the selected site through existing `p_patch.source_site_id`; no stored function behavior was changed in this slice.
- Validations run:
  - Locale JSON parse for `ja.json` and `en.json`: passed.
  - `npx eslint src/views/Pages/components/BatchCreateDialog.vue src/views/Pages/BatchList.vue src/views/Pages/BatchStepExecution.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/batchlist.md docs/UI/batch_step_execution.md beeradmin_tail/src/views/Pages/components/BatchCreateDialog.vue beeradmin_tail/src/views/Pages/BatchList.vue beeradmin_tail/src/views/Pages/BatchStepExecution.vue beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.

## Active Implementation Task: Backflush RPC Error Locale Warning

## Goal
- Stop vue-i18n missing-key warnings for the `BSBC011` backflush business error.
- Show a concrete user-facing message when backflush cannot resolve the source site.

## Scope
- Update this spec before changing source code.
- Add locale entries for `rpcErrors.codes.BSBC011.message` in Japanese and English.
- Harden the global RPC error translation helper so optional code-specific lookups do not call `t()` for keys that are absent from the locale messages.
- Preserve the existing RPC error family fallback behavior for codes without dedicated translations.

## Non-Goals
- Do not change `public.batch_step_complete_backflush` behavior.
- Do not change batch source-site resolution rules.
- Do not add translations for every `BSBC` code in this slice.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/lib/rpcErrors.ts`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Parse both locale JSON files.
- Run focused ESLint for `src/lib/rpcErrors.ts`.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.

## Final Decisions
- Added dedicated Japanese and English `rpcErrors.codes.BSBC011.message` entries for unresolved backflush source-site errors.
- Updated the global RPC error translator to use `te()` before calling `t()` so missing optional code-specific keys can fall through to family/fallback messages without vue-i18n missing-key warnings.
- Left `public.batch_step_complete_backflush` unchanged; the operational cause of `BSBC011` is still missing/unresolved batch backflush source-site metadata.
- Validations run:
  - Locale JSON parse for `ja.json` and `en.json`: passed.
  - `npx eslint src/lib/rpcErrors.ts --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md beeradmin_tail/src/lib/rpcErrors.ts beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`: passed before final spec notes.
  - `npx eslint . --max-warnings=0`: failed on existing unrelated repository issues, including generated `playwright-report` assets, `e2e/specs/recorded-operation-20260609-073734.spec.ts`, and legacy Vue files missing `<script lang>`.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.

## Active Implementation Task: Recipe Seed Backflush Consumption Mode

## Goal
- Make seeded craft-beer recipe material consumption rows trigger inventory backflush on batch step completion.

## Scope
- Update this spec before changing source code.
- Add `consumption_mode = "backflush"` to seed recipe material requirements whose `execution.action_type = "consume"`.
- Keep non-consumption rows such as `adjust`, `transfer`, and `produce` unchanged.
- Validate embedded recipe seed JSON after the SQL edit.

## Non-Goals
- Do not change runtime backflush logic.
- Do not change recipe schema enums.
- Do not force existing already-created recipe versions or batches to update.

## Affected Files
- `specs/current-task.md`
- `DB/dml/registry_def/craft_beer_recipe_template_v1.sql`
- `DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`

## Validation Plan
- Parse embedded JSON in `craft_beer_recipe_template_v1.sql`.
- Verify all `execution.action_type = "consume"` seed material requirements include `consumption_mode = "backflush"`.
- Run `git diff --check` for touched files.

## Final Decisions
- Added `execution.consumption_mode = "backflush"` to every seeded craft-beer material requirement with `execution.action_type = "consume"`.
- Updated both the reusable recipe template seed and the concrete `Highly Lively IPA #10` recipe seed.
- Left `adjust`, `transfer`, and `produce` material requirements unchanged.
- Existing already-created recipes and batches are not automatically migrated by this seed change.
- Validations run:
  - Embedded JSON parse for `DB/dml/registry_def/craft_beer_recipe_template_v1.sql`: passed; 9 consume rows all set to backflush.
  - Embedded JSON parse for `DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`: passed; 48 consume rows all set to backflush.
  - `git diff --check -- specs/current-task.md DB/dml/registry_def/craft_beer_recipe_template_v1.sql DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`: passed.

## Active Implementation Task: Material Timing Locale Keys

## Goal
- Stop `BatchStepExecution.vue` i18n warnings for recipe material timing modes such as `step_start`.

## Scope
- Update this spec before changing source code.
- Add locale keys matching the persisted schema enum values for `execution.timing.mode`.
- Keep existing camelCase locale keys for compatibility.

## Non-Goals
- Do not change recipe schema values.
- Do not change batch execution behavior.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Run JSON parse validation for both locale files.
- Run focused ESLint for both locale files if supported by project config.
- Run `git diff --check` for touched files.

## Final Decisions
- Added snake_case `recipe.materialTimingModes` keys matching persisted `execution.timing.mode` values:
  - `step_start`
  - `step_end`
  - `after_step_start`
  - `before_step_end`
  - `after_observation`
- Kept existing camelCase keys for compatibility with any older UI references.
- Validations run:
  - JSON parse for `ja.json` and `en.json`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`: passed.
  - Focused ESLint on locale JSON files was not applicable because this ESLint config ignores JSON files.

## Active Implementation Task: Recipe Material Identity Release To Batch

## Goal
- When creating a batch from a recipe, copy the concrete recipe material identity into batch execution data instead of carrying only the material type.
- Make batch step execution preselect the recipe material when the released recipe requirement is bound to a material master row.

## Scope
- Update this spec before changing source code.
- Review existing batch/recipe docs and release functions.
- Resolve `material_id` from recipe `material_id`, `material_code`, or material-code-shaped `material_type` when releasing flat and process-tree recipes.
- Preserve broad `material_type_id` on `mes.batch_material_plan` for compatibility, but enrich `requirement_json` and `snapshot_json` with concrete `material_id`, `material_code`, `material_name`, and `material_type_code` when resolvable.
- Initialize batch step actual material rows from the released plan material identity.
- Update stored-function docs/comments.

## Non-Goals
- Do not add a `material_id` column to `mes.batch_material_plan` in this slice.
- Do not change recipe editing behavior.
- Do not change backflush inventory posting rules.
- Do not modify unrelated 酒母 export work already in progress.

## Affected Files
- `specs/current-task.md`
- `docs/db/function/public.create_batch_from_recipe_release.md`
- `docs/db/function/public.create_batch_from_recipe_tree_release.md`
- `DB/function/14_public.create_batch_from_recipe.sql`
- `DB/function/105_public.create_batch_from_recipe_tree_release.sql`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`

## Validation Plan
- Run SQL static review for material identity resolution and function comment version bumps.
- Run focused ESLint for `BatchStepExecution.vue`.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.

## Final Decisions
- `public.create_batch_from_recipe(...)` now resolves concrete material identity for flat recipe material inputs and recipe-level material fallbacks.
- `public.create_batch_from_recipe_tree_release(jsonb)` now resolves concrete material identity for process-tree material requirements, legacy material inputs, and recipe-level material fallbacks.
- Resolved `material_id`, `material_code`, `material_name`, and `material_type_code` are copied into `mes.batch_material_plan.requirement_json` and `snapshot_json`.
- `mes.batch_material_plan.material_type_id` is still populated for compatibility filtering; no DDL migration was added.
- `BatchStepExecution.vue` initializes actual material rows from the copied plan `material_id` when present.
- Validations run:
  - `npx eslint src/views/Pages/BatchStepExecution.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md docs/db/function/public.create_batch_from_recipe_release.md docs/db/function/public.create_batch_from_recipe_tree_release.md DB/function/14_public.create_batch_from_recipe.sql DB/function/105_public.create_batch_from_recipe_tree_release.sql beeradmin_tail/src/views/Pages/BatchStepExecution.vue`: passed.

## Active Implementation Task: Shubo Yeast Form And Ledger Excel Export

## Goal
- Implement the next safe `酒母` feature slice after gap analysis.
- Add starter-aware yeast form seed data and provide Excel export for `酒母受払管理表` from posted shubo ledger rows.

## Scope
- Update this spec before changing source code.
- Extend craft-beer material attribute seed `yeast_form` allowed values with `shubo`.
- Add a browser-side `.xlsx` export helper for shubo ledger rows using the existing workbook utility.
- Add `Excel出力` / `Export Excel` action on `酒母管理`.
- Export the current filtered ledger rows with gray bold header cells and bordered table rows.
- Keep Excel data sourced from `public.shubo_ledger_get(jsonb)` rows already loaded by the page.

## Non-Goals
- Do not implement historical PDF movement seeding in this slice.
- Do not implement process-step `SHUBO` consume/produce posting in this slice.
- Do not implement transfer/split or `shubo_transfer`.
- Do not add new npm dependencies.

## Affected Files
- `specs/current-task.md`
- `specs/shubo-management-grand-design.md`
- `docs/UI/shubo_inventory.md`
- `DB/dml/mes/craft_beer_material_equipment_master_seed.sql`
- `beeradmin_tail/src/lib/shuboLedgerExport.ts`
- `beeradmin_tail/src/views/Pages/ShuboInventory.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Validation Plan
- Run focused ESLint for `ShuboInventory.vue` and `shuboLedgerExport.ts`.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.
- Static-review seed allowed values and export workbook styling.

## Final Decisions
- `yeast_form` allowed values now include `shubo` so starter material attributes can distinguish usable starter stock from generic yeast forms.
- `酒母管理` now has an `Excel出力` action that exports the currently loaded and filtered ledger rows.
- The workbook is generated as `.xlsx` with one `酒母受払管理表` sheet, gray bold header cells, and bordered table rows.
- Receipt/issue zero quantities are blank in the report, while `払出後在庫` shows zero as `0 L`.
- Receipt-side fallback fields are exported only for rows with `receipt_qty > 0`, and issue-side fallback fields are exported only for rows with `issue_qty > 0`.
- Historical PDF movement seeding and process-step starter posting remain separate implementation slices.

## Active Implementation Task: Craft Beer Type/Attribute Seed Idempotency

## Goal
- Fix `DB/dml/mes/craft_beer_material_equipment_master_seed.sql` so rerunning it does not delete `public.type_def` rows referenced by `mes.mst_material`.
- Preserve stable IDs for existing craft-beer material/equipment type and attribute definitions.

## Scope
- Update this spec before changing the seed.
- Review existing type/attribute docs and schema constraints.
- Replace destructive delete/reinsert behavior for `type_def`, `attr_def`, and `attr_set` with id-preserving upserts.
- Keep assignment/rule tables refreshable where they do not hold business values.

## Non-Goals
- Do not migrate or rewrite existing `mes.mst_material` rows.
- Do not remove obsolete user-created types or attributes.
- Do not change table DDL or FK behavior.

## Affected Files
- `specs/current-task.md`
- `DB/dml/mes/craft_beer_material_equipment_master_seed.sql`

## Validation Plan
- Run SQL static review for delete statements and `ON CONFLICT` targets.
- Run `git diff --check` for touched files.

## Final Decisions
- `craft_beer_material_equipment_master_seed.sql` no longer deletes `public.type_def`, `public.attr_def`, or `public.attr_set` rows for material/equipment domains.
- Existing `type_def.type_id` values are reused by matching tenant/domain/industry/code before inserting; missing seed rows still receive new UUIDs.
- `type_def`, `attr_def`, and `attr_set` now use `ON CONFLICT (tenant_id, domain, industry_id, code) DO UPDATE` to refresh seeded metadata in place.
- `attr_set_rule` and `entity_attr_set` are still refreshed by delete/reinsert because they are seed-owned assignment rows, not business-value definitions.

## Active Implementation Task: Raw Material Inventory Visible Site Hardening

## Goal
- Fix raw-material inventory records that can be saved but then disappear from `原材料在庫管理`.
- Keep raw-material inventory create, adjust, and move destinations aligned with the inventory read model: only inventory-counting sites may receive visible stock.

## Scope
- Update this spec before changing code.
- Review existing raw-material inventory specs/docs and the `inventory_lot_balance_search` read model.
- Filter `RawMaterialInventoryEdit.vue` site choices to `mst_sites` rows whose `registry_def(kind = 'site_type').spec.inventory_count_flg` is not `false`.
- Add server-side validation to `raw_material_inventory_create`, `raw_material_inventory_adjust`, and `raw_material_inventory_move` so direct RPC calls cannot create, adjust, or move stock into non-inventory-counting sites.
- Document the edit-page validation expectation.

## Non-Goals
- Do not backfill or move already-created movements/lots.
- Do not change `inventory_lot_balance_search` visibility rules.
- Do not change site master behavior or add foreign keys.
- Do not create opening inventory quantities for the SHUBO material-master seed.

## Affected Files
- `specs/current-task.md`
- `specs/raw-material-inventory-edit-page.md`
- `beeradmin_tail/src/views/Pages/RawMaterialInventoryEdit.vue`
- `DB/function/94_public.raw_material_transactional_commands.sql`

## Validation Plan
- Run focused ESLint for `RawMaterialInventoryEdit.vue`.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.
- Static-review SQL function version comments after validation behavior changes.

## Final Decisions
- `RawMaterialInventoryEdit.vue` loads `mst_sites.site_type_id` plus active `registry_def(kind = 'site_type')` rows and only offers sites whose `inventory_count_flg` is not `false`.
- `public._raw_material_assert_inventory_counting_site(uuid, uuid, text)` centralizes raw-material inventory site validation.
- `public.raw_material_inventory_create(jsonb)`, `public.raw_material_inventory_adjust(uuid, jsonb)`, and `public.raw_material_inventory_move(uuid, jsonb)` now reject non-inventory-counting sites before posting movements.
- Existing hidden stock was not migrated; this change prevents new invisible stock from being created.

## Active Implementation Task: Shubo Material Seed From PDF

## Goal
- Create an idempotent SQL seed for every distinct `酒母名` listed in `/Users/zhao/Downloads/酒母受払管理表.xlsx.pdf`.
- Insert the listed starters as `mes.mst_material` rows under material type `SHUBO` with base UOM `L`.

## Scope
- Update this spec before creating the SQL seed.
- Extract distinct starter names from the PDF.
- Add a new `DB/dml/mes/*` seed SQL file for material master rows only.
- Use existing `type_def(domain = 'material_type', code = 'SHUBO')` and `mst_uom.code = 'L'`.
- Make the seed tenant-scoped and idempotent with `ON CONFLICT (tenant_id, material_code) DO UPDATE`.

## Non-Goals
- Do not create lots, movements, ledger rows, or inventory balances in this seed.
- Do not parse the PDF at runtime.
- Do not create missing `SHUBO` type or `L` UOM rows in this seed.

## Affected Files
- `specs/current-task.md`
- `DB/dml/mes/shubo_material_seed_from_pdf.sql`

## Validation Plan
- Verify extracted starter names against the PDF text.
- Run `git diff --check` for touched files.
- Run a SQL-shape/static review for required type/UOM checks and idempotent upsert.

## Final Decisions
- Seed contains 13 distinct `酒母名` values from the PDF.
- Seed inserts/updates `mes.mst_material` only; historical lot/movement seeding remains a later task.

## Active Implementation Task: Fix Shubo Site Type Loading

## Goal
- Fix the `酒母管理` page load failure caused by a PostgREST embedded relationship lookup from `mst_sites.site_type_id`.
- Keep the page's site selector limited to inventory-counting site types without depending on undeclared database foreign keys.

## Scope
- Update this spec before changing source code.
- Replace the `mst_sites.select('..., site_type:site_type_id(spec)')` query in `ShuboInventory.vue`.
- Load `mst_sites.site_type_id` and `registry_def(kind = site_type)` rows separately, then join them in frontend memory by `def_id`.
- Keep the existing interpretation that `inventory_count_flg !== false` means the site can be shown.

## Non-Goals
- Do not add a database foreign key from `mst_sites.site_type_id` to `registry_def.def_id`.
- Do not change `shubo_receive` server-side site validation in this fix.
- Do not change generic site master behavior.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/views/Pages/ShuboInventory.vue`

## Validation Plan
- Run focused ESLint for `ShuboInventory.vue`.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check` for touched files.

## Final Decisions
- `ShuboInventory.vue` now loads site type specs from `registry_def` explicitly and no longer relies on a PostgREST relationship between `mst_sites` and `site_type_id`.

## Active Implementation Task: SQL Deploy Scripts Exclude Scripts SQL

## Goal
- Prevent SQL deploy scripts from deploying operator/helper SQL files that live under the repository `scripts/` folder.
- Keep local SQL deployment focused on database schema/function/seed SQL under normal deploy directories such as `DB/`.

## Scope
- Update this spec before changing the shell script.
- Modify `scripts/sql_deploy_local.sh` so changed SQL files whose repository path starts with `scripts/` are excluded before safety checks, dry-run output, and execution.
- Apply the same exclusion to `scripts/deploy_remote.sh` and its SQL command preview path.
- Keep existing dry-run, Docker target, remote target, and high-risk SQL safety behavior unchanged for deployable SQL files.

## Non-Goals
- Do not move or rename any SQL files.
- Do not change operator-only cleanup scripts.

## Affected Files
- `specs/current-task.md`
- `scripts/sql_deploy_local.sh`
- `scripts/deploy_remote.sh`
- `scripts/export_sql_deploy_commands.sh`

## Validation Plan
- Run `bash -n scripts/sql_deploy_local.sh`.
- Run `bash -n scripts/deploy_remote.sh`.
- Run `bash -n scripts/export_sql_deploy_commands.sh`.
- Run `scripts/sql_deploy_local.sh --help`.
- Run `scripts/deploy_remote.sh --help`.
- Run `scripts/export_sql_deploy_commands.sh --help`.
- Verify the scripts-folder path predicate excludes `scripts/*.sql` and does not exclude `DB/**/*.sql`.

## Final Decisions
- `scripts/sql_deploy_local.sh` filters changed SQL files through `is_deployable_sql_file`.
- `scripts/deploy_remote.sh` and `scripts/export_sql_deploy_commands.sh` use the same deployable SQL predicate.
- Any changed SQL path under `scripts/` is omitted from printed deploy lists, safety scans, dry-run/preview command lists, copy steps, and execution loops.

## Active Implementation Task: Shubo Phase 1 Inventory Foundation

## Goal
- Implement the first safe slice of the `酒母` management grand design on top of the hardened movement-led inventory model.
- Manage `SHUBO` stock as normal inventory lots in L while preserving starter-specific metadata needed for `酒母受払管理表`.
- Reuse existing generic inventory read/write functions where they already provide stock integrity.

## Scope
- Update specs/docs before source-code changes.
- Add `SHUBO` material type under `YEAST` in the existing craft-beer material/equipment seed.
- Add stored-function docs and SQL for:
  - `public.shubo_receive(jsonb)`
  - `public.shubo_dispose(jsonb)`
  - `public.shubo_ledger_get(jsonb)`
- `public.shubo_receive(jsonb)` is a thin wrapper over `public.raw_material_inventory_create(jsonb)`:
  - validate material type is under `SHUBO`
  - validate UOM code is `L`
  - validate destination site participates in inventory counting
  - delegate stock creation to the existing raw-material inventory function
  - persist the required receipt reason on the returned `inv_movements.reason`
  - enrich returned lot, movement, and line metadata in the same transaction
- `public.shubo_dispose(jsonb)` is a thin wrapper over `public.raw_material_inventory_dispose(uuid, jsonb)`:
  - validate source lot material type is under `SHUBO`
  - validate UOM code is `L`
  - delegate full or partial disposal to the existing raw-material inventory function
  - enrich returned movement and line metadata in the same transaction
- `public.shubo_ledger_get(jsonb)` derives a starter ledger from `public.inventory_movement_ledger_get(jsonb)` filtered to `SHUBO`.
- Add a first `酒母管理` Vue page under `在庫管理` with:
  - current positive stock loaded from `public.inventory_lot_balance_search(jsonb)` using `material_type_root_code = 'SHUBO'`
  - ledger rows loaded from `public.shubo_ledger_get(jsonb)`
  - manual add dialog calling `public.shubo_receive(jsonb)` with required receipt date, generation, quantity, and reason fields
  - partial/full dispose dialog calling `public.shubo_dispose(jsonb)` with required disposal date, quantity, and reason fields
- Add route/menu/i18n entries for the new page.

## Non-Goals
- Do not implement starter transfer/split in this slice.
- Do not implement process-step starter consumption/production UI changes in this slice.
- Do not implement Excel export in this slice; keep the ledger RPC shaped for later export.
- Do not parse the PDF at runtime.
- Do not add a separate authoritative `酒母` ledger table.
- Do not bypass `inv_movements`, `inv_movement_lines`, or `lot` for stock changes.
- Do not implement UOM conversion; `SHUBO` stock is required to use L in this slice.
- Do not require new `CONSUME` lot edges from existing batch backflush movements.

## Affected Files
- `specs/current-task.md`
- `specs/shubo-management-grand-design.md`
- `docs/UI/shubo_inventory.md`
- `docs/db/function/public.shubo_receive.md`
- `docs/db/function/public.shubo_dispose.md`
- `docs/db/function/public.shubo_ledger_get.md`
- `DB/dml/mes/craft_beer_material_equipment_master_seed.sql`
- `DB/function/107_public.shubo_inventory.sql`
- `beeradmin_tail/src/router/tenant-routes.ts`
- `beeradmin_tail/src/components/layout/AppSidebar.vue`
- `beeradmin_tail/src/views/Pages/ShuboInventory.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No new physical tables are introduced.
- Adds one material type seed under existing `YEAST`:
  - code: `SHUBO`
  - label: Yeast Starter / 酒母
- Adds three stored functions:
  - `public.shubo_receive(p_doc jsonb) returns jsonb`
  - `public.shubo_dispose(p_doc jsonb) returns jsonb`
  - `public.shubo_ledger_get(p_filter jsonb default '{}'::jsonb) returns jsonb`
- Existing generic inventory function signatures remain unchanged.
- Starter-specific metadata is stored in existing `lot.meta`, `inv_movements.meta`, and `inv_movement_lines.meta`.

## Validation Plan
- Review the updated spec/docs for high findings before source-code changes.
- Run static checks:
  - `git diff --check -- <touched files>`
- Run frontend checks:
  - focused ESLint for touched Vue/TS files
  - `npm run type-check` in `beeradmin_tail`
  - `npm run build` in `beeradmin_tail`
- Review SQL for stored-function versioning comments and controlled errors.
- If local PostgreSQL is unavailable, report SQL apply as not run.
- If no frontend unit-test script exists, report it.

## Final Decisions
- Added `SHUBO` as a material type under `YEAST` in the craft-beer material/equipment seed.
- Added `public.shubo_receive(jsonb)` as a tenant-admin thin wrapper over `public.raw_material_inventory_create(jsonb)`.
- `public.shubo_receive(jsonb)` rejects destination sites whose site type does not have `inventory_count_flg = true`.
- Added `public.shubo_dispose(jsonb)` as a tenant-admin thin wrapper over `public.raw_material_inventory_dispose(uuid, jsonb)`.
- Added `public.shubo_ledger_get(jsonb)` as a tenant-user read wrapper over `public.inventory_movement_ledger_get(jsonb)` filtered to the `SHUBO` material-type subtree.
- Starter-specific data is stored in existing metadata fields on `lot`, `inv_movements`, and `inv_movement_lines`.
- Added the first `酒母管理` page behind the existing development-mode route gate:
  - current stock tab reads `public.inventory_lot_balance_search(jsonb)`
  - ledger tab reads `public.shubo_ledger_get(jsonb)`
  - add dialog calls `public.shubo_receive(jsonb)`
  - dispose dialog calls `public.shubo_dispose(jsonb)` and supports partial quantity
  - add dialog site selector only offers inventory-counting sites
  - add/dispose dialogs collect the business date and send it as `movement_at` so ledger rows do not depend on the submit timestamp
  - add requires `世代` and `理由`; dispose requires `理由`
  - `public.shubo_receive(jsonb)` persists the required add reason on `inv_movements.reason` after delegating to `public.raw_material_inventory_create(jsonb)`
- Transfer/split, process-step integration, historical PDF seed, and Excel export remain out of this implementation slice.
- SQL was reviewed statically but not applied to a PostgreSQL database in this environment.

## Previous Implementation Task: Inventory Critical/High Hardening

## Goal
- Harden the generic movement-led inventory layer by fixing the remaining critical/high inventory issues found in source review.
- Make raw-material lot balances strict about UOM consistency.
- Keep inventory list/edit reads aligned with the server-side balance read model.
- Store canonical lot linkage for batch backflush consumption lines.

## Scope
- Update this active spec section before source-code changes.
- Keep `lot`, `inv_movements`, and `inv_movement_lines` authoritative; keep `inv_inventory` as projection only.
- Reject raw-material inventory adjust/move/dispose commands when the submitted `uom_id` differs from the lot UOM. No implicit conversion is allowed in this slice.
- Make raw-material projection refresh validate that posted movement-line UOMs match the lot UOM.
- Make `public.inventory_lot_balance_search(jsonb)`:
  - aggregate by movement-line UOM
  - return only sites whose type has `inventory_count_flg = true`, matching `inv_inventory`
  - expose row UOM from movement lines, not by relabeling with lot UOM
- Make `public.inventory_movement_ledger_get(jsonb)` compute running balance by material and UOM.
- Update batch-step backflush inserts to write canonical `inv_movement_lines.lot_id` as well as legacy `meta.lot_id`.
- Update raw-material inventory edit page to load current balance from `public.inventory_lot_balance_search(jsonb)` instead of browser-side movement reconstruction.
- Migrate raw-material receipt and site movement material lookups from legacy `public.mst_materials` to `mes.mst_material` where feasible.
- Expose optional partial disposal quantity in the generic raw-material inventory page.
- Fix the high review finding in raw-material receipt material lookup: if the `RAW_MATERIAL` type root is missing, fail closed with no selectable materials instead of showing all active materials.

## Non-Goals
- Do not add new physical tables.
- Do not add `SHUBO` material type seeds or starter-specific RPCs in this slice.
- Do not add a `酒母管理` page in this slice.
- Do not create a separate authoritative starter ledger table.
- Do not rewrite batch-step execution flows beyond canonical `lot_id` persistence on existing backflush lines.
- Do not change existing beer product, tax, filling, packing, or recipe-template behavior.
- Do not implement generic split/partial-transfer unless it is required by the raw-material page change.
- Do not implement UOM conversion; mismatched UOMs are rejected instead.
- Do not add a full inventory reconciliation report in this slice unless needed to validate changed behavior.

## Affected Files
- `specs/current-task.md`
- `DB/function/94_public.raw_material_transactional_commands.sql`
- `DB/function/106_public.inventory_read_models.sql`
- `DB/function/72_public.batch_step_complete_backflush.sql`
- `docs/db/function/public.raw_material_inventory_dispose.md`
- `docs/db/function/public.inventory_lot_balance_search.md`
- `docs/db/function/public.inventory_movement_ledger_get.md`
- `beeradmin_tail/src/views/Pages/RawMaterialInventory.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventoryEdit.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialReceipts.vue`
- `beeradmin_tail/src/views/Pages/SiteMovement.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No new physical tables are introduced.
- Existing stored-function signatures remain unchanged.
- `public.inventory_lot_balance_search(jsonb)` semantics are tightened to inventory-counting sites and movement-line UOM grouping.
- `public.inventory_movement_ledger_get(jsonb)` semantics are tightened so `balance_after` partitions by material and UOM.
- Raw-material command functions reject lot UOM mismatches with controlled errors.
- Batch backflush writes `inv_movement_lines.lot_id` for new consumption lines.

## Validation Plan
- Run static checks:
  - `git diff --check -- <touched files>`
- Run frontend checks:
  - `npm run type-check` in `beeradmin_tail`
  - lint command if available in `beeradmin_tail/package.json`
  - `npm run build` in `beeradmin_tail`
- Review SQL for stored-function versioning comments and controlled errors.
- If local PostgreSQL is unavailable, report SQL apply as not run.

## Final Decisions
- Implemented generic inventory read models before `酒母`-specific functions:
  - `public.inventory_lot_balance_search(jsonb)`
  - `public.inventory_movement_ledger_get(jsonb)`
- The raw-material inventory list now reads current balances from `public.inventory_lot_balance_search` instead of reconstructing lot/site balances in the browser from movement tables.
- The raw-material material-detail movement history now reads from `public.inventory_movement_ledger_get`.
- `public.raw_material_inventory_dispose(uuid, jsonb)` keeps its existing signature and full-dispose behavior when `p_doc.qty` is absent.
- `public.raw_material_inventory_dispose(uuid, jsonb)` now supports partial disposal when `p_doc.qty` is present.
- Generic split/partial-transfer remains out of scope for this slice.
- `酒母` implementation should build on these generic read models and partial disposal instead of adding duplicate starter write/read logic.
- Review follow-up found critical/high generic inventory issues and this task now hardens those issues before any domain-specific inventory work.
- Raw-material inventory commands now reject submitted UOMs that differ from the lot UOM. This slice does not perform UOM conversion.
- Raw-material projection refresh now fails if a lot has posted movement lines in a different UOM from the lot UOM.
- `public.inventory_lot_balance_search(jsonb)` now supports `lot_id`, groups by movement-line UOM, and only returns inventory-counting sites.
- `public.inventory_movement_ledger_get(jsonb)` now computes running balance by material and UOM.
- Batch-step backflush now writes canonical `inv_movement_lines.lot_id` for explicit-lot and FIFO consumption lines while preserving `meta.lot_id`.
- Raw-material inventory edit now reads current lot/site balance through `public.inventory_lot_balance_search(jsonb)`.
- Raw-material inventory list now exposes a partial-disposal quantity dialog and passes `p_doc.qty` to `public.raw_material_inventory_dispose`.
- Raw-material receipts and generic site movement material selectors now read active materials from `mes.mst_material` instead of legacy `public.mst_materials`.
- Raw-material receipts now fail closed when the `RAW_MATERIAL` material-type root is missing: the material selector is emptied and a localized error is shown instead of allowing all active materials.
- Remaining architecture risk: product/MES inventory functions still maintain `inv_inventory` with direct updates while raw-material inventory rebuilds projection. This was not unified in this slice because those functions are broader product/tax workflows and need a separate reconciliation/refactor task.

## Goal
- Implement the approved recipe-template/material-requirement design for `recipe_body_v2`.
- Make the active schema, docs, sample recipes, frontend editing utilities, and tree release path understand the new model.
- Keep `flow.process_tree[]` as the canonical nested recipe authoring structure.
- Apply released recipe material-action and trace/data-capture definitions to the batch step execution page.
- Introduce a first-pass craft-beer batch execution template so trace/data-capture definitions can move from recipe-template ownership to batch-template ownership.

## Scope
- Update the current task spec before source-code changes.
- Add the missing system craft-beer process template seed as `registry_def(kind = 'recipe_template', def_key = 'craft_beer_process_v1')`.
- The craft-beer template seed must contain the default process step tree in `spec.process_tree[]`.
- New craft-beer recipe creation must populate the initial `recipe_body_v2` process tree from the system `craft_beer_process_v1` template.
- Template population into new recipe versions resolves embedded step/data-capture template definitions into concrete process-node fields before persistence.
- The craft-beer template must include generic trace/data-capture and material-action placeholders, not only process-step placeholders.
- Material-action editing must live in the main Recipe Edit Materials section per material row, not on the dedicated process-step editor page or as a process-tree row action.
- Fix source-review findings from the material-requirement implementation:
  - preserve and edit `material_type_code`-only material requirements without hiding them or releasing stale material type codes
  - preview must reject non-numeric or negative material requirement quantities before release casts them
  - target metric JSON editing must reject invalid rows instead of silently dropping them
- Update recipe schema/docs so `recipe_body_v2` supports:
  - top-level `quality.target_metrics[]`
  - process-node `material_requirements[]`
  - material requirement `attributes[]`
  - process-node `data_capture_templates[]`
  - process-node `data_capture_template_codes[]`
  - process-node `completion_rules`
  - process-node `quality_checks[]`
- Keep legacy `material_inputs[]` and `material_outputs[]` accepted during migration, but make `material_requirements[]` the preferred model.
- Update recipe sample data to demonstrate an image-style craft beer recipe:
  - recipe name and style
  - recipe-level targets
  - malt/water/hop/yeast/adjustment material requirements
  - hop timing and hop alpha-acid attributes
  - process parameters for planned time and temperature
  - step quality checks for pre/post boil values
  - fermentation program represented as parameters
- Update frontend schema-compatible editing for:
  - top-level recipe targets
  - process-node material requirements
  - material requirement attributes
  - process-node material action type, timing, condition, and confirmation flags in Recipe Edit
  - process-node parameters and quality checks
- Update backend preview/release compatibility:
  - preview validates new node extension shapes where practical
  - tree release snapshots material requirements
  - tree release derives material plans from `material_requirements[]` while preserving legacy input fallback
- Add an operator-only script to remove all `mes.mst_material` master rows for a single tenant.
- Add a local shell entrypoint, patterned after `scripts/sql_deploy_local.sh`, that runs the material cleanup SQL with `tenant_id` as the required positional parameter.
- Add a workbook-derived craft-beer material seed from `原材料受払簿.xlsx`, using only the `Malt`, `Hop`, and `Yeast` sheets.
- Rewrite the B0349 Highly Lively IPA recipe seed so recipe material rows bind to `mes.mst_material` through `material_code`, and the seed validates/snapshots resolved material IDs.

## Non-Goals
- Do not add new physical tables in this task.
- Do not implement actual material-requirement confirmation UI or inventory posting beyond existing material-plan generation.
- Do not implement dynamic observation storage tables/RPCs in this task.
- Do not introduce a general-purpose expression engine.
- Do not hardcode beer-specific fields into the industry-independent schema core.
- Do not refactor unrelated recipe, batch, inventory, tax, or master-data behavior.
- Do not delete existing recipe seed/source files or existing recipe versions as part of template population.
- Do not remove `recipe_body_v1` support in this task; template population is scoped to new craft-beer `recipe_body_v2` creation.
- Do not add new batch trace or material action confirmation tables in this task.
- Do not change existing batch execution RPC signatures for this task.
- Do not delete material type definitions, UOM rows, equipment, recipes, batches, lots, or inventory movements when removing material master rows.

## Affected Files
- `specs/current-task.md`
- `specs/recipe-template-registry-grand-design.md`
- `docs/data/recipe_schema_v2.json`
- `docs/data/recipe_sample_v2.json`
- `docs/mes_recipe.md`
- `docs/UI/mes/recipeedit.md`
- `docs/UI/mes/recipe_step_editor.md`
- `docs/db/function/public.recipe_process_tree_preview.md`
- `docs/db/function/public.create_batch_from_recipe_tree_release.md`
- `docs/db/function/stored-function-error-catalog.md`
- `DB/dml/registry_def/recipe_body_schema_v2.sql`
- `DB/dml/registry_def/craft_beer_recipe_template_v1.sql`
- `DB/dml/registry_def/craft_beer_batch_template_v1.sql`
- `DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`
- `DB/function/104_public.recipe_process_tree_preview.sql`
- `DB/function/105_public.create_batch_from_recipe_tree_release.sql`
- `beeradmin_tail/src/lib/recipeProcessTree.ts`
- `beeradmin_tail/src/views/Pages/RecipeEdit.vue`
- `beeradmin_tail/src/views/Pages/RecipeList.vue`
- `beeradmin_tail/src/views/Pages/RecipeStepEditor.vue`
- `beeradmin_tail/src/views/Pages/components/RecipeProcessTreeNode.vue`
- `docs/UI/batch_step_execution.md`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`
- `scripts/delete_material_master_by_tenant.sql`
- `scripts/delete_material_master_by_tenant_local.sh`
- `DB/dml/mes/mst_material_from_raw_material_ledger.sql`

## Data Model / API Changes
- No new tables are introduced.
- `recipe_body_v2` JSON Schema is extended additively.
- `material_requirements[]` becomes the preferred step-level material contract.
- Existing `material_inputs[]` and `material_outputs[]` remain accepted as legacy compatibility fields.
- Tree release snapshots both:
  - `snapshot_json.material_requirements`
  - legacy `snapshot_json.material_inputs` / `snapshot_json.material_outputs` derived from material requirements when needed for existing execution code.
- Tree release material planning reads `material_requirements[]` first and falls back to `material_inputs[]`.
- `public.recipe_process_tree_preview(uuid)` and `public.create_batch_from_recipe_tree_release(jsonb)` function comments are bumped after behavior changes.
- `public.recipe_process_tree_preview(uuid)` is bumped again when material quantity validation is added after source review.
- `public.create_batch_from_recipe_tree_release(jsonb)` is bumped again when step-level material requirement type-code precedence is corrected after source review.
- System craft-beer default process steps are stored in `public.registry_def.spec.process_tree[]` for `def_key = 'craft_beer_process_v1'`.
- Recipe creation may read the active system `recipe_template` row and copy its defaults into the new recipe version body.
- No existing recipe version rows are changed by the template seed.
- `RecipeEdit` edits material-action rows from each top-level material row through a modal window with add/delete row support.
- Material-action rows still persist inside process-node `material_requirements[]`; the material-row modal assigns each action to a process step.
- `RecipeStepEditor` may preserve existing material-action metadata, but it must not be the primary UI for editing process-tree material actions.
- Recipe Edit material grid rows use compact vertical padding, and material type/class code metadata is displayed in its own column immediately left of the material name column.
- Recipe Edit material grid row actions use compact icon buttons aligned with the Process Tree row action style.
- Recipe Edit header section uses compact form spacing, shorter fields, and tighter summary-card padding to reduce vertical height.
- Recipe Edit header section does not show editable Industry Type or Schema Code fields; those values remain internal metadata loaded from the recipe/version.
- Recipe Edit header section has the same display ON/OFF switch style as other editor sections and folds or expands the header form and schema summary.
- Recipe Edit top-level section headers must show only the section name and header controls; do not show descriptive detail text under the section name.
- Recipe Edit process-step section defaults to display OFF when the page opens.
- Recipe Edit material-action labels, table headers, validation messages, and enum option labels are locale-driven through i18n keys.
- Recipe Edit must include direct locale entries for every material-action modal key used by Vue templates, including `recipe.edit.material`.
- Recipe Edit must include `recipe.itemEditor.*` locale entries for material-action modal table headers reused from the item-editor namespace.
- Add a read-only recipe preview page that renders the selected recipe version as an Excel-like craft-beer recipe sheet based on the B0349 reference layout.
- Recipe List and Recipe Edit must provide navigation to the preview page for the selected recipe version.
- The craft-beer process template must define editable recipe target metrics for `FIRST_WORT`, `OG`, `FG`, `SRM`, `IBU`, `ABV`, `GV`, and `MALT_WATER_RATIO`.
- Recipe Edit must provide structured UI rows for editing `recipe_body_json.quality.target_metrics[]` instead of requiring users to edit raw JSON for 目標指標.
- Recipe Edit target metric rows copied from the recipe template must not allow editing `metric_code` or `label`; only recipe-specific values such as target/min/max/UOM/required remain editable.
- Recipe Edit target metric rows copied from the recipe template must not be deletable.
- Recipe Edit target metrics must be shown as their own top-level `目標指標` section between Recipe Header and Materials, not inside the Quality section.
- Recipe Edit must hide the top-level `品質` section; existing `quality.global_checks` and `quality.release_criteria` data stays preserved but is not edited from this page.
- Recipe Edit must hide the top-level `文書` section; existing `recipe_body_json.documents` data stays preserved but is not edited from this page.
- Refresh the B0349 Highly Lively IPA #10 recipe DML so the seeded recipe matches the current craft-beer template target metric contract.
- Batch Step Execution displays material-action execution metadata from `mes.batch_material_plan.requirement_json.execution` or `snapshot_json.execution`.
- Batch Step Execution captures material-action confirmation fields on the actual material row and persists them as `snapshot_json.material_action_confirmation`.
- Batch Step Execution displays trace/data-capture templates from `mes.batch_step.snapshot_json.data_capture_templates[]`.
- Batch Step Execution persists trace/data-capture values in `mes.batch_step.actual_params.data_capture[]` through the existing step-input save path.
- Update batch step execution so released material actions and trace/data-capture templates can be reviewed and captured during execution.
- Batch Step Execution renders `DAILY_PROCESS_OBSERVATION` trace rows as an editable table in the execution detail trace tab.
- Batch Step Execution renders `MATERIAL_ACTION_CONFIRMATION` trace rows as an editable table in the execution detail trace tab.
- Batch Edit provides a `仕込簿` export button that gathers the current batch, released recipe snapshot, execution steps, and filling data to generate an `.xlsx` workbook.
- Batch trace capture must read the released executable step snapshot and store captured rows in `mes.batch_step.actual_params`.
- Batch material action confirmation must stay tied to actual material rows and store confirmation metadata in `mes.batch_material_actual.snapshot_json`.
- Add a system `registry_def(kind = 'batch_template', def_key = 'craft_beer_batch_execution_v1')` seed.
- The craft-beer recipe template must declare its default batch template key so recipe-to-batch release can later resolve execution capture rules from the batch template.
- `public.create_batch_from_recipe_tree_release` must resolve the selected batch template and copy matching concrete `data_capture_templates[]` into each released `mes.batch_step` snapshot.
- Tree release must reject unresolved `data_capture_template_codes[]` instead of silently releasing incomplete step trace definitions.
- Tree release must guard batch-template JSON array fields and raise controlled batch-template validation errors for invalid shapes.
- Batch-template material-action capture rules must only match non-`produce` executable material actions that have a corresponding planned material row.

## Validation Plan
- Validate JSON files:
  - `jq empty docs/data/recipe_schema_v2.json docs/data/recipe_sample_v2.json`
- Validate registry schema SQL embedded JSON matches or parses.
- Validate sample SQL embedded `$json$` bodies parse as JSON where practical.
- Run static checks:
  - `git diff --check -- <touched files>`
- Run frontend checks after source changes:
  - `npm run type-check` in `beeradmin_tail`
  - lint changed frontend files where practical
  - `npm run build` in `beeradmin_tail`
- If local PostgreSQL is unavailable, report SQL apply as not run.

## Final Decisions
- Implement in this order:
  - current-task spec update
  - JSON schema and docs update
  - sample recipe JSON/SQL update
  - frontend schema-compatible editing
  - backend preview/release compatibility
  - full validation
- Planned process time and planned process temperature are represented as step `parameters[]`.
- Whole-recipe targets such as first wort, OG, FG, SRM, IBU, ABV, and GV are represented as `quality.target_metrics[]`.
- Step-level planned measurements such as pre-boil Plato and post-boil amount are represented as process-node `quality_checks[]`.
- Materials, timed additions, conditional adjustments, and outputs are represented as `material_requirements[]`.
- Each material requirement has a stable `requirement_code` unique within its process node.
- Recipe-specific material analysis and composition values, such as hop alpha acid and malt grist percentage, are represented as `material_requirements[].attributes[]`.
- Hop timing is represented in `material_requirements[].execution.timing`; boil-hop minutes remaining use `before_step_end`.
- Fermentation program logic is represented as `parameters[]` in the first implementation.
- Process tree material badges count `material_requirements[]` when present and use legacy material arrays only as fallback.
- Step editing treats `material_type` and `material_type_code` as equivalent display inputs, and saves both values together for input material requirements.
- Target metric JSON rows must be valid objects with `metric_code`; invalid rows block apply/save.
- The first craft-beer recipe template seed stores default process hierarchy and embedded step definitions; reusable data-capture definitions are owned by the linked batch template.
- Recipe creation copies `craft_beer_process_v1.spec.process_tree[]` into new craft-beer `recipe_body_v2` recipe bodies and regenerates `flow.steps[]`.
- Recipe creation resolves `step_template_code` from embedded recipe template definitions into concrete node fields and preserves `data_capture_template_codes[]` as trace intent for batch release.
- The craft-beer template includes generic editable material-action placeholders using `material_requirements[].execution`, with zero quantities that recipe authors replace per recipe.
- The craft-beer template includes `MATERIAL_ACTION_CONFIRMATION` as a reusable trace template for confirming material actions by `requirement_code`.
- The craft-beer template includes `DAILY_PROCESS_OBSERVATION` as a reusable process trace template for fermentation-style time-series observations.
- The Recipe Edit Materials section exposes material action type, assigned process step, timing mode, offset seconds, observation source, condition type, operator confirmation, and reason-required flags for process-tree material requirements.
- Material-action UI text must be multilingual; Vue templates and enum formatters must use locale keys instead of hardcoded Japanese or generated fallback labels.
- Missing material-action modal locale keys are fixed in both English and Japanese locale files instead of relying on fallback key rendering.
- Missing `recipe.itemEditor.*` material-action header locale keys are fixed in both English and Japanese locale files.
- Recipe preview is a browser-rendered sheet view in this task; creating or downloading a physical `.xlsx` file is out of scope for this pass.
- Recipe preview maps existing `recipe_body_json` sections into B0349-style blocks: header, targets, malt, hop, water, yeast, mash, boil, and fermentation memo.
- Recipe preview target values must prefer edited `quality.target_metrics[]` over legacy `recipe_info.targets` values.
- Recipe preview is available at `/recipePreview/:recipeId/:versionId` and can be opened from Recipe List or Recipe Edit.
- New craft-beer recipes start with target metric definition rows for first wort, OG, FG, SRM, IBU, ABV, GV, and malt-to-water ratio; values remain `null` until edited on the recipe.
- Target metrics are edited as table rows in Recipe Edit and serialized back to `quality.target_metrics[]` on save/version-up.
- Template-provided target metric rows keep their identity locked in Recipe Edit: `コード` and `指標名` render read-only, while added custom metric rows can edit those cells.
- Template-provided target metric rows cannot be deleted; only manually added custom target metric rows can be removed.
- The `目標指標` editor is a separate top-level section immediately after Recipe Header and before Materials; the Quality section remains for global quality checks and release criteria.
- The top-level `品質` section is hidden in Recipe Edit until quality-check/release-criteria editing is reintroduced.
- The top-level `文書` section is hidden in Recipe Edit until document-reference editing is reintroduced.
- Existing/current recipe source and `recipe_body_v1` compatibility are retained until a separate migration plan explicitly removes them.
- The existing Copy action keeps copying the selected source recipe version unchanged; it does not replace source process data with the craft-beer template.
- The Recipe Header section remains visible as a header row while its body can be folded with the same ON/OFF switch used by other sections.
- The Process Tree / Flow Steps section is still available when supported by schema, but its body starts folded by default.
- Top-level Recipe Edit section headers omit subtitle/detail text such as `recipe_body_json.*` storage hints.
- The B0349 Highly Lively IPA #10 recipe seed remains recipe-specific, but its target metric rows follow the current craft-beer template identity-lock contract and include `MALT_WATER_RATIO`.
- Batch Step Execution reads released material-action metadata from each planned material's requirement/snapshot JSON and shows it inside the expanded actual-material row.
- Batch Step Execution persists material-action confirmation data in `mes.batch_material_actual.snapshot_json.material_action_confirmation` without adding a new table.
- Batch Step Execution reads released trace/data-capture templates from `mes.batch_step.snapshot_json.data_capture_templates[]`.
- Batch Step Execution persists captured trace rows in `mes.batch_step.actual_params.data_capture[]` through `public.batch_step_save_execution`.
- Batch trace and material-action execution support uses existing RPC signatures; no DB function signature changes are required.
- `DAILY_PROCESS_OBSERVATION` keeps the same `actual_params.data_capture[]` persistence shape, but the Batch Step Execution UI renders its repeated rows in one table with template fields as columns.
- `MATERIAL_ACTION_CONFIRMATION` keeps the same `actual_params.data_capture[]` persistence shape, but the Batch Step Execution UI renders its repeated rows in one table with template fields as columns.
- The first `仕込簿` export is generated client-side from Batch Edit by loading the supplied `仕込み帳簿.xlsx` blank workbook template, populating known cells, and downloading the filled copy.
- The first craft-beer batch template seed is `registry_def(kind = 'batch_template', def_key = 'craft_beer_batch_execution_v1')`.
- Reusable trace/data-capture definitions move from `craft_beer_process_v1.spec.definitions.data_capture_templates[]` to `craft_beer_batch_execution_v1.spec.data_capture_templates[]`.
- The craft-beer recipe template links to the batch template through `default_batch_template_key` and `batch_template_ref`.
- `public.create_batch_from_recipe_tree_release` resolves reusable definitions from the selected batch template and snapshots them together with recipe-node custom `data_capture_templates[]` onto each matching released batch step.
- Batch-template resolution order for tree release is `p_doc.batch_template_key`, recipe body `batch_template_key`, recipe body `default_batch_template_key`, recipe body `batch_template_ref.def_key`, recipe body `execution.batch_template_key`, recipe body `recipe_info.batch_template_key`, then craft-beer industry fallback `craft_beer_batch_execution_v1`.
- Tree release snapshots resolved batch-template trace definitions into both `mes.batch_step.planned_params.data_capture_templates[]` and `mes.batch_step.snapshot_json.data_capture_templates[]`.
- Tree release validates `batch_template.spec.step_capture_rules[]`, `batch_template.spec.data_capture_templates[]`, and each rule `data_capture_template_codes[]` shape before per-step resolution; invalid shape raises `CBTR025`.
- Tree release raises `CBTR026` when any requested step `data_capture_template_codes[]` value cannot be resolved from the selected batch template.
- Batch-template `has_material_actions` rules match material requirements only when they have an `execution` object, are not `produce` actions, have a material type, and will produce a planned material row.
- Recipe creation keeps reusable registry trace definitions out of process nodes and preserves their `data_capture_template_codes[]` references for batch release; recipe-step-specific custom definitions may be stored inline in node `data_capture_templates[]`.
- `仕込簿` template population must not write values into non-anchor cells inside merged ranges; Excel treats those as repairable workbook damage. The exporter should preserve the template's existing cell style attributes when replacing cell values.
- `仕込簿` cell replacement must match self-closing `<c .../>` cells before normal `<c ...>...</c>` cells. Otherwise the regex can consume adjacent cells through the next closing `</c>`, causing Excel to delete worksheet cell records during repair.
- Material master cleanup is tenant-scoped and operator-only. By default it refuses to delete if material master rows are referenced by batch actuals, lots, or inventory movement lines. With explicit `allow_reference_cleanup=true`, it clears nullable references that can be cleared without deleting transaction rows, but still refuses inventory movement lines that would violate `inv_mov_line_has_item`.
- Local material master cleanup runs through `scripts/delete_material_master_by_tenant_local.sh <tenant-id>`, which validates the tenant UUID, targets the configured local Docker database, prompts for confirmation on real deletes, and delegates the guarded data changes to `scripts/delete_material_master_by_tenant.sql`.
- Workbook-derived material seed inserts or updates `mes.mst_material` rows only. It stores source workbook/sheet/row and ledger unit-price/summary quantities in `meta_json`; receipt and issue transaction rows are not generated by this material master seed.
- B0349 recipe JSON uses `material_code` as the stable recipe-to-material-master binding, while `resolved_reference_json.materials[]` snapshots the current `mes.mst_material.id` for approval/release traceability.
- B0349 recipe material-code scanning must use a PostgreSQL-compatible recursive CTE shape with one recursive term. Avoid `pg_temp`-qualified `DROP TABLE` for temporary staging tables before a temp schema exists.

## Validation Results
- Craft beer template seed validation:
  - `DB/dml/registry_def/craft_beer_recipe_template_v1.sql` embedded JSON parses: passed.
  - Internal template reference check passed: 19 process nodes, 15 executable steps, 12 embedded step templates, 1 embedded data-capture template.
  - `git diff --check -- specs/current-task.md specs/recipe-template-registry-grand-design.md docs/UI/mes/recipelist.md DB/dml/registry_def/craft_beer_recipe_template_v1.sql`: passed.
  - SQL apply test: not run because no local PostgreSQL server is listening on `/tmp/.s.PGSQL.5432`.
- Template-populated create flow validation:
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeList.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `DB/dml/registry_def/craft_beer_recipe_template_v1.sql` embedded JSON parses: passed; 19 process nodes, 15 executable steps, 12 embedded step templates, 1 embedded data-capture template.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipelist.md beeradmin_tail/src/views/Pages/RecipeList.vue DB/dml/registry_def/craft_beer_recipe_template_v1.sql`: passed.
  - Full `npm run lint` was not run because the package script is `eslint . --fix`; targeted lint was run on the changed Vue file instead.
  - Unit tests: not run because the available package scripts do not define a unit-test command.
- Review-fix validation:
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json docs/data/recipe_schema_v2.json docs/data/recipe_sample_v2.json`: passed.
  - `git diff --check -- <review-fix touched files>`: passed.
  - B0349 sample recipe SQL embedded JSON parses: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/lib/recipeProcessTree.ts src/views/Pages/RecipeEdit.vue src/views/Pages/RecipeStepEditor.vue src/views/Pages/components/RecipeProcessTreeNode.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
- `jq empty docs/data/recipe_schema_v2.json docs/data/recipe_sample_v2.json beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Registry schema SQL embedded JSON parses and matches `docs/data/recipe_schema_v2.json`: passed.
- B0349 sample recipe SQL embedded JSON parses: passed.
- `git diff --check -- <touched files>`: passed.
- `npm run type-check` in `beeradmin_tail`: passed.
- `npx eslint src/lib/recipeProcessTree.ts src/views/Pages/RecipeEdit.vue src/views/Pages/RecipeStepEditor.vue src/views/Pages/components/RecipeProcessTreeNode.vue --max-warnings=0`: passed.
- `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
- Unit tests: not run because the available package scripts do not define a unit-test command.
- SQL apply/transaction test: not run because no local PostgreSQL server is listening on `/tmp/.s.PGSQL.5432`.
- Ajv sample schema validation: not run because the installed Ajv does not support the schema's draft 2020-12 meta-schema and `ajv2020` is unavailable.
- Craft-beer template trace/material-action validation:
  - Embedded JSON parses: passed.
  - Internal reference check passed: all `step_template_code` and `data_capture_template_codes[]` references resolve.
  - Material requirement integrity check passed: every requirement has `requirement_code`, quantity, UOM, planning, action type, timing mode, and condition type.
  - Generated-recipe simulation passed: material actions populate executable recipe nodes, and Fermentation resolves both `MATERIAL_ACTION_CONFIRMATION` and `DAILY_PROCESS_OBSERVATION`.
  - `git diff --check -- specs/current-task.md DB/dml/registry_def/craft_beer_recipe_template_v1.sql`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeList.vue --max-warnings=0`: passed.
- Recipe Edit material-action editor validation:
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- `仕込簿` repair validation:
  - Root cause analysis found generated workbooks were ZIP/XML-readable, but the exporter could write values into non-anchor cells inside template merged ranges, which Excel can repair as workbook damage.
  - Exporter patch preserves existing cell style attributes when replacing cells and skips non-anchor merged cells.
  - Follow-up root cause analysis found the cell replacement regex could treat self-closing cells such as `<c r="A5" .../>` as an opening cell and consume adjacent cells through the next `</c>`, matching the Excel repair message `削除されたレコード: ... セル情報`.
  - Exporter patch now matches one worksheet cell at a time by checking self-closing cells before normal cells.
  - Generated `/private/tmp/brewing-ledger-test.xlsx` from the patched exporter: passed.
  - `unzip -t /private/tmp/brewing-ledger-test.xlsx`: passed.
  - `xmllint --noout` for generated `sheet1.xml` and `sheet2.xml`: passed.
  - `openpyxl.load_workbook('/private/tmp/brewing-ledger-test.xlsx')`: passed; both workbook sheets and key populated cells were readable.
  - Exact-cell XML check confirmed self-closing cells such as `A5`, `D7`, and `B3` remain isolated cells after population, while populated neighbors such as `B5`, `C5`, `D5`, `G3`, and `K24` are independent cell records.
  - `npx eslint src/lib/brewingLedgerExport.ts --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/batchedit.md beeradmin_tail/src/lib/brewingLedgerExport.ts`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue src/views/Pages/RecipeStepEditor.vue src/views/Pages/components/RecipeProcessTreeNode.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md docs/UI/mes/recipe_step_editor.md beeradmin_tail/src/views/Pages/RecipeEdit.vue beeradmin_tail/src/views/Pages/RecipeStepEditor.vue beeradmin_tail/src/views/Pages/components/RecipeProcessTreeNode.vue beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Recipe Edit material-grid density validation:
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Recipe Edit material-grid icon action validation:
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
- Batch-template release review-fix validation:
  - `git diff --check -- specs/current-task.md docs/db/function/public.create_batch_from_recipe_tree_release.md docs/db/function/stored-function-error-catalog.md DB/function/105_public.create_batch_from_recipe_tree_release.sql beeradmin_tail/src/views/Pages/RecipeList.vue`: passed.
  - `npx eslint src/views/Pages/RecipeList.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
  - SQL apply/transaction test: not run because `pg_isready` reported `/tmp:5432 - no response`.
- Batch Step Execution daily observation table validation:
  - `git diff --check -- specs/current-task.md docs/UI/batch_step_execution.md beeradmin_tail/src/views/Pages/BatchStepExecution.vue`: passed.
  - `npx eslint src/views/Pages/BatchStepExecution.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
- Batch Step Execution material action confirmation table validation:
  - `git diff --check -- specs/current-task.md docs/UI/batch_step_execution.md beeradmin_tail/src/views/Pages/BatchStepExecution.vue`: passed.
  - `npx eslint src/views/Pages/BatchStepExecution.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
- Batch Edit brewing ledger template export validation:
  - Added `beeradmin_tail/public/templates/仕込み帳簿.xlsx` from the supplied blank template.
  - Confirmed `npm run build` copies the template to `beeradmin_tail/dist/templates/仕込み帳簿.xlsx`.
  - `jq empty beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/batchedit.md beeradmin_tail/src/lib/brewingLedgerExport.ts beeradmin_tail/src/views/Pages/BatchEdit.vue beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json beeradmin_tail/public/templates/仕込み帳簿.xlsx`: passed.
  - `npx eslint src/lib/brewingLedgerExport.ts src/views/Pages/BatchEdit.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
- Recipe Edit header density validation:
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
- Batch execution material-action/trace validation:
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - `npx eslint src/views/Pages/BatchStepExecution.vue --max-warnings=0`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/batch_step_execution.md beeradmin_tail/src/views/Pages/BatchStepExecution.vue beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - Unit tests: not run because the available package scripts do not define a unit-test command.
- Craft-beer batch template seed validation:
  - Embedded JSON parse passed for `DB/dml/registry_def/craft_beer_recipe_template_v1.sql`.
  - Embedded JSON parse passed for `DB/dml/registry_def/craft_beer_batch_template_v1.sql`.
  - Confirmed `craft_beer_process_v1` has zero concrete `definitions.data_capture_templates[]` after the move.
  - Confirmed `craft_beer_batch_execution_v1` owns two concrete `data_capture_templates[]`.
  - `git diff --check -- specs/current-task.md specs/recipe-template-registry-grand-design.md DB/dml/registry_def/craft_beer_recipe_template_v1.sql DB/dml/registry_def/craft_beer_batch_template_v1.sql`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - Unit tests: not run because the available package scripts do not define a unit-test command.
- Batch-template release resolution validation:
  - Embedded JSON parse passed for `DB/dml/registry_def/craft_beer_recipe_template_v1.sql` and `DB/dml/registry_def/craft_beer_batch_template_v1.sql`.
  - Internal reference check passed: every recipe-template `data_capture_template_codes[]` value resolves against `craft_beer_batch_execution_v1.spec.data_capture_templates[]`.
  - Stale-reference scan passed for `not yet implemented`, `Do not wire batch-template`, old process-template filename, and recipe-template-owned `definitions.data_capture_templates[]` wording in touched docs/specs.
  - `git diff --check -- specs/current-task.md specs/recipe-template-registry-grand-design.md docs/UI/mes/recipelist.md docs/db/function/public.create_batch_from_recipe_tree_release.md docs/db/function/stored-function-error-catalog.md DB/function/105_public.create_batch_from_recipe_tree_release.sql DB/dml/registry_def/craft_beer_recipe_template_v1.sql DB/dml/registry_def/craft_beer_batch_template_v1.sql`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - SQL apply test: not run because no local PostgreSQL server is listening on `/tmp/.s.PGSQL.5432`.
  - Unit tests: not run because the available package scripts do not define a unit-test command.
- Recipe Edit material-action modal add/delete validation:
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Recipe Edit material-action multilingual validation:
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - Targeted search confirmed visible material-action title/add/empty text only appears in locale files, while Vue uses i18n keys.
  - Enum translation key check confirmed material action type, timing mode, and condition type options are defined in both English and Japanese locale files.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue src/views/Pages/components/RecipeProcessTreeNode.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Recipe Edit missing material locale key validation:
  - Added `recipe.edit.material` to both English and Japanese locale files because the material-action modal table uses that direct key.
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - Missing-key scan across `RecipeEdit.vue`, `RecipeMaterialOutputEditor.vue`, `BatchStepExecution.vue`, and `RecipeProcessTreeNode.vue`: passed for 186 `recipe.edit.*` references.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue src/views/Pages/RecipeMaterialOutputEditor.vue src/views/Pages/BatchStepExecution.vue src/views/Pages/components/RecipeProcessTreeNode.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Recipe Edit missing item-editor material-action locale key validation:
  - Added `recipe.itemEditor.materialActionType`, `materialTimingMode`, `materialTimingOffsetSec`, `materialSourceTemplateCode`, `materialSourceFieldCode`, `materialRowSelector`, `materialConditionType`, `materialOperatorConfirmationRequired`, and `materialRequiresReason` to both English and Japanese locale files.
  - Also added existing source references `recipe.itemEditor.materialTimingOffsetInvalid` and item-editor output type labels to both locale files so the full checked namespace resolves.
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - Missing-key scan across `RecipeEdit.vue`, `RecipeMaterialOutputEditor.vue`, `RecipeStepEditor.vue`, `BatchStepExecution.vue`, and `RecipeProcessTreeNode.vue`: passed for 276 `recipe.edit.*` and `recipe.itemEditor.*` references.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue src/views/Pages/RecipeMaterialOutputEditor.vue src/views/Pages/RecipeStepEditor.vue src/views/Pages/BatchStepExecution.vue src/views/Pages/components/RecipeProcessTreeNode.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Recipe Edit material-row material-action entry validation:
  - Materials grid rows expose a material-action icon button for process-tree recipe bodies.
  - The material-action modal opened from Materials filters existing process-node `material_requirements[]` to the selected material and requires a process-step assignment for each action row.
  - Process-tree rows no longer expose a material-action button.
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - Missing-key scan across `RecipeEdit.vue`, `RecipeMaterialOutputEditor.vue`, `RecipeStepEditor.vue`, `BatchStepExecution.vue`, and `RecipeProcessTreeNode.vue`: passed for 278 `recipe.edit.*` and `recipe.itemEditor.*` references.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue src/views/Pages/components/RecipeProcessTreeNode.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue beeradmin_tail/src/views/Pages/components/RecipeProcessTreeNode.vue beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Recipe Preview page validation:
  - Added `beeradmin_tail/src/views/Pages/RecipePreview.vue` and route `/recipePreview/:recipeId/:versionId`.
  - Added Preview navigation from Recipe List rows and Recipe Edit header.
  - Added `docs/UI/mes/recipe_preview.md`.
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - Missing-key scan across recipe pages: passed for 320 `recipe.*` references.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipePreview.vue src/views/Pages/RecipeEdit.vue src/views/Pages/RecipeList.vue src/router/tenant-routes.ts --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipe_preview.md beeradmin_tail/src/router/tenant-routes.ts beeradmin_tail/src/views/Pages/RecipePreview.vue beeradmin_tail/src/views/Pages/RecipeEdit.vue beeradmin_tail/src/views/Pages/RecipeList.vue beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - Local dev server started at `http://127.0.0.1:5174/` after port 5173 was already in use.
  - `curl -I http://127.0.0.1:5174/`: returned HTTP 200.
- Craft-beer template target metric definition validation:
  - Added default `quality.target_metrics[]` definition rows for `FIRST_WORT`, `OG`, `FG`, `SRM`, `IBU`, `ABV`, `GV`, and `MALT_WATER_RATIO` to `craft_beer_process_v1`.
  - Targets are initialized as `null` so new recipes get editable fields without false default values.
  - Embedded JSON parse and required metric-code check: passed.
  - Recipe preview Malt:Water fallback now reads `MALT_WATER_RATIO` when `recipe_info.water_summary.malt_water_ratio` is absent.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipePreview.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md DB/dml/registry_def/craft_beer_recipe_template_v1.sql beeradmin_tail/src/views/Pages/RecipePreview.vue`: passed.
- Recipe Edit target metrics UI validation:
  - Added structured table editing for `recipe_body_json.quality.target_metrics[]` in the Quality section.
  - Target metric rows support metric code, label, data type, target, min, max, UOM code, required flag, add, and delete.
  - Save/version-up serializes target metric rows into `quality.target_metrics[]`; release criteria remains JSON-edited.
  - Metric code is required and unique; number/json fields are validated before save.
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
  - Missing-key scan across recipe pages: passed for 327 `recipe.*` references.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Recipe Edit header field visibility validation:
  - Removed editable Industry Type and Schema Code fields from the Recipe Edit header form.
  - Kept industry type and schema code as internal metadata used by load/save/schema behavior.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- Recipe Edit header display control validation:
  - Added a Recipe Header display ON/OFF control that folds the header form and schema summary.
  - Process Tree / Flow Steps now defaults to display OFF while remaining available from its section header.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- Recipe Edit header display style validation:
  - Replaced the Recipe Header display radio group with the same switch-style control used by the other editor sections.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- Recipe Edit target metric identity-lock validation:
  - Craft-beer template target metrics now carry `identity_locked: true`.
  - Recipe Edit renders locked target metric `コード` and `指標名` as read-only text; added custom rows remain editable.
  - Template SQL embedded JSON parses and all 8 default target metrics have `identity_locked: true`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue DB/dml/registry_def/craft_beer_recipe_template_v1.sql`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- Recipe Edit target metrics section placement validation:
  - Moved `目標指標` out of the Quality section into its own top-level section between Recipe Header and Materials.
  - The new `目標指標` section uses the standard display switch and keeps the existing target metric add/delete/edit behavior.
  - Quality now contains global quality checks and release criteria only.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- Recipe Preview target metric precedence validation:
  - Preview target cells now read nonblank `quality.target_metrics[]` values before falling back to legacy `recipe_info.targets`.
  - This fixes edited ABV/OG/FG/SRM/IBU/GV values being hidden by stale legacy target fields.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipePreview.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipe_preview.md beeradmin_tail/src/views/Pages/RecipePreview.vue`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- Recipe Edit template target metric delete-lock validation:
  - Template-provided target metric rows no longer render a delete action.
  - `deleteTargetMetricRow()` preserves locked rows even if called with their row key.
  - Manually added target metric rows remain deletable.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- Recipe Edit section header subtitle removal validation:
  - Removed top-level section subtitle/detail lines from Recipe Header, Materials, Outputs, Quality, and Documents.
  - Confirmed `RecipeEdit.vue` no longer references `headerSubtitle`, `materialsStoredIn`, `outputsStoredIn`, `qualityStoredIn`, or `documentsStoredIn`.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- B0349 Highly Lively IPA #10 DML refresh validation:
  - Updated `DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql` to use `craft_beer` recipe industry metadata.
  - Refreshed B0349 target metrics to match the current craft-beer template identity contract: all 8 target rows are present and `identity_locked: true`.
  - Added `MALT_WATER_RATIO` with target `3` and UOM `L/kg`.
  - Embedded recipe JSON parses and target metric integrity check passed.
  - Local SQL apply/transaction test: not run because `pg_isready -h /tmp -p 5432` did not find a local PostgreSQL server.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue src/views/Pages/RecipePreview.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`: passed.
- Recipe Edit Quality section hide validation:
  - Hidden the top-level `品質` section in Recipe Edit and removed its schema-summary badge.
  - Existing `quality.global_checks` and `quality.release_criteria` JSON remains preserved by load/save normalization.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- Recipe Edit Documents section hide validation:
  - Hidden the top-level `文書` section in Recipe Edit and removed its schema-summary badge.
  - Existing `recipe_body_json.documents` remains preserved by load/save normalization.
  - Updated `docs/UI/mes/recipeedit.md` to describe the hidden-current-UI behavior.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipeedit.md beeradmin_tail/src/views/Pages/RecipeEdit.vue`: passed.
  - Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- Material master cleanup script validation:
  - Added `scripts/delete_material_master_by_tenant.sql` as an operator-only psql script.
  - Added `scripts/delete_material_master_by_tenant_local.sh` as the local Docker/psql entrypoint with `tenant_id` as the required positional parameter.
  - `rg -n "[ \t]+$" specs/current-task.md scripts/delete_material_master_by_tenant.sql scripts/delete_material_master_by_tenant_local.sh`: passed with no trailing whitespace matches.
  - `git diff --check -- specs/current-task.md`: passed.
  - `bash -n scripts/delete_material_master_by_tenant_local.sh`: passed.
  - `scripts/delete_material_master_by_tenant_local.sh --help`: passed.
  - `scripts/delete_material_master_by_tenant_local.sh not-a-uuid`: failed fast with the expected UUID validation error.
  - `psql --version`: passed, PostgreSQL client 18.4 is available.
  - `shellcheck`: not run because the command is not installed.
  - SQL apply/dry-run execution: not run because no local PostgreSQL server is listening on `/tmp:5432`.
- Raw material ledger material seed validation:
  - Read `/Users/zhao/Downloads/原材料受払簿.xlsx` sheets `Malt`, `Hop`, and `Yeast`.
  - Added `DB/dml/mes/mst_material_from_raw_material_ledger.sql` with 157 idempotent `mes.mst_material` source rows.
  - Workbook extraction count matched SQL source rows: 52 `Malt`, 74 `Hop`, 31 `Yeast`.
  - SQL material code uniqueness check passed: 157 material codes, no duplicates.
  - SQL type distribution check passed: 43 `MALT`, 68 `HOPS`, 29 `YEAST`, 15 `ADJUNCT`, 1 `PROCESS_AID`, 1 `FINING`.
  - `rg -n "[ \t]+$" specs/current-task.md DB/dml/mes/mst_material_from_raw_material_ledger.sql`: passed with no trailing whitespace matches.
  - `git diff --check -- specs/current-task.md`: passed.
  - SQL apply test: not run because no local PostgreSQL server is listening on `/tmp:5432`.
- B0349 material master reference rewrite validation:
  - Rewrote `DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql` so recipe material rows include `material_code` bindings to `mes.mst_material`.
  - Added B0349 material-reference seed rows for missing process-aid/material masters, while preserving existing workbook-derived material rows with `ON CONFLICT DO NOTHING`.
  - Added seed-time validation that scans every `material_code` in `v_recipe_body` and fails when the code is not present in `mes.mst_material`.
  - Added `resolved_reference_json.materials[]` snapshot with `material_code`, resolved `material_id`, material name, material type id, and status.
  - Embedded recipe JSON parse: passed.
  - Material-code coverage check passed: 118 material-name objects, 0 missing material codes, 18 distinct recipe material codes.
  - Material-reference consistency check passed: JSON material codes exactly match the B0349 material-reference table codes.
  - Process material-type guard passed: no process `material_requirements[]` row had `material_type` accidentally replaced with a `MAT_*` material code.
  - `rg -n "[ \t]+$" specs/current-task.md DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`: passed with no trailing whitespace matches.
  - `git diff --check -- specs/current-task.md DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`: passed.
  - SQL apply test: not run because no local PostgreSQL server is listening on `/tmp:5432`.
- B0349 material-code scan SQL follow-up validation:
  - Fixed PostgreSQL recursive CTE error by rewriting the JSON walk as one recursive term with a lateral child stream.
  - Removed the B0349 `pg_temp`-qualified temp-table drop that emitted `schema "pg_temp" does not exist, skipping`.
  - Embedded recipe JSON parse: passed.
  - Material-code coverage check passed: 118 material-name objects, 0 missing material codes, 18 distinct recipe material codes.
  - Material-reference consistency check passed: JSON material codes exactly match the B0349 material-reference table codes.
  - B0349-specific `DROP TABLE IF EXISTS pg_temp.b0349_material_ref` count: 0.
  - Recursive walk checks: 2 recursive scans and 2 lateral child streams.
  - `rg -n "[ \t]+$" specs/current-task.md DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`: passed with no trailing whitespace matches.
  - `git diff --check -- specs/current-task.md DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`: passed.
  - SQL apply test: not run because no local PostgreSQL server is listening on `/tmp:5432`.

## Active Implementation Task: Batch Execution Read Access

### Goal
- Allow authenticated tenant users to load the batch execution read model without receiving `BAD004: tenant admin role is required`.

### Scope
- Replace the tenant-admin assertion in `public.batch_execution_detail_get` with the standard server-derived tenant assertion.
- Preserve tenant isolation by continuing to scope every query to the tenant id from signed JWT `app_metadata`.
- Update the function and UI documentation to reflect that the execution read model is available to authenticated tenant users.
- Add a SQL contract test that prevents the read model from reverting to tenant-admin-only authorization.

### Non-Goals
- Do not relax authorization for execution writes, equipment assignment writes, batch deletion, or recipe release.
- Do not change the RPC signature or response payload.
- Do not change frontend routing or page layout.
- Do not accept a client-provided tenant id.

### Affected Files
- `specs/current-task.md`
- `docs/db/function/public.batch_execution_detail_get.md`
- `docs/UI/batch_execution_summary.md`
- `DB/function/102_public.batch_execution_detail_get.sql`
- `DB/test/batch_execution_detail_get_contract.sql`

### Data Model / API Changes
- No schema or payload changes.
- `public.batch_execution_detail_get(uuid)` authorization changes from tenant admin to authenticated tenant context.
- The stored-function version increments from 2 to 3.

### Validation Plan
- Run the focused SQL contract test in a rolled-back transaction.
- Apply the function to the local database and call it with a non-admin tenant member JWT context.
- Confirm cross-tenant batch ids still return `BEDG002` rather than data.
- Run the SQL deploy safety dry-run.
- Run `git diff --check` for touched files.

### Final Decisions
- `public.batch_execution_detail_get(uuid)` now uses `public._assert_tenant()` so authenticated tenant users can read the execution model; the later operational authorization audit below separately promotes normal execution writes while retaining administrative write restrictions.
- The RPC still derives tenant identity exclusively from JWT `app_metadata` and scopes the batch lookup and all child queries by that tenant.
- The stored-function version is now 3; its signature, grants, and response payload are unchanged.
- Added a focused SQL contract test for the tenant assertion, function version, execute grants, and tenant-scoped batch predicate.
- Validation results:
  - `DB/test/batch_execution_detail_get_contract.sql`: passed in a rolled-back local transaction.
  - Local authenticated non-admin JWT simulation: same-tenant batch read passed and returned the expected tenant id.
  - Local cross-tenant batch read: blocked with `BEDG002: batch not found`.
  - Local function apply: passed.
  - SQL deploy safety dry-run: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run lint -- --no-fix` in `beeradmin_tail`: failed with 2,982 pre-existing repository-wide errors; no frontend files were changed by this task.

## Active Implementation Task: Tenant-User Batch Creation

### Goal
- Allow authenticated tenant users to create a batch from an approved recipe without receiving `BAD004: tenant admin role is required`.

### Scope
- Promote process-tree preview and approved flat/tree recipe release from tenant-admin-only to authenticated tenant-user access.
- Continue deriving tenant identity server-side from signed JWT `app_metadata`.
- Keep `allow_draft = true` release restricted to tenant admins.
- Preserve all recipe ownership, approval-status, process-tree validation, and tenant-scoping checks.
- Update the RPC and Batch List documentation and add a focused SQL authorization contract test.

### Non-Goals
- Do not change batch creation payloads or response payloads.
- Do not allow normal tenant users to create batches from draft recipe versions.
- Do not change batch deletion, cancellation, manual step creation, execution writes, or recipe authoring permissions.
- Do not change frontend layout or routing.
- Do not change the legacy `public.create_batch_from_recipe` signature in this task.

### Affected Files
- `specs/current-task.md`
- `docs/UI/batchlist.md`
- `docs/db/function/public.recipe_process_tree_preview.md`
- `docs/db/function/public.create_batch_from_recipe_release.md`
- `docs/db/function/public.create_batch_from_recipe_tree_release.md`
- `DB/function/101_public.create_batch_from_recipe_release.sql`
- `DB/function/104_public.recipe_process_tree_preview.sql`
- `DB/function/105_public.create_batch_from_recipe_tree_release.sql`
- `DB/test/batch_recipe_release_authorization_contract.sql`

### Data Model / API Changes
- No table, signature, request, or response changes.
- `public.recipe_process_tree_preview(uuid)` changes from tenant admin to authenticated tenant context and increments from version 3 to 4.
- `public.create_batch_from_recipe_release(jsonb)` and `public.create_batch_from_recipe_tree_release(jsonb)` use authenticated tenant context for approved release, retain tenant-admin enforcement for `allow_draft = true`, and increment to versions 4 and 9 respectively.

### Validation Plan
- Run the focused SQL authorization contract test in a rolled-back transaction.
- Apply the three functions locally.
- Simulate an authenticated non-admin JWT and create approved flat/tree batches inside rolled-back transactions when matching fixtures exist.
- Confirm draft release remains blocked with `BAD004` for a non-admin context.
- Confirm cross-tenant recipe ids remain unavailable.
- Run SQL deploy safety dry-run, type-check, lint, and `git diff --check`.

### Final Decisions
- Approved recipe process-tree preview and flat/tree batch creation now use `public._assert_tenant()` and are available to authenticated tenant users.
- Both release functions call `public._assert_tenant_admin()` only when the caller explicitly requests `allow_draft = true`.
- Tenant, recipe ownership, approval-status, and tree-validation checks remain unchanged; no client-provided tenant id was introduced.
- Stored-function versions are now 4 for flat release, 4 for process-tree preview, and 9 for tree release.
- Added a focused SQL contract test for assertions, versions, anonymous denial, and authenticated execute grants.
- Validation results:
  - `DB/test/batch_recipe_release_authorization_contract.sql`: passed in a rolled-back local transaction.
  - Local function apply for all three RPCs: passed.
  - Authenticated non-admin process-tree preview: passed with `can_release = true`.
  - Authenticated non-admin approved tree batch creation: passed and produced a batch id inside a rolled-back transaction.
  - Non-admin `allow_draft = true`: blocked with `BAD004` as required.
  - Cross-tenant recipe preview: blocked with `RPTP002: recipe version not found`.
  - Approved flat runtime creation: not run because the local database has no approved flat recipe fixture; the flat authorization path passed the SQL contract test.
  - SQL deploy safety dry-run and `git diff --check`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run lint -- --no-fix` in `beeradmin_tail`: failed with 2,982 pre-existing repository-wide errors; no frontend files were changed by this task.

## Active Implementation Task: Tenant-User Operational RPC Authorization Audit

### Goal
- Remove remaining `BAD004` failures from authenticated-user production workflows whose routes and UI are already available to ordinary tenant users.

### Scope
- Promote batch-step execution saves, material actual saves, equipment assignment saves, intermediate-output posting, and backflush completion to authenticated tenant context.
- Promote equipment reservation preview, save, reserve, confirm, and cancel to authenticated tenant context.
- Preserve all existing tenant scoping, live-batch checks, state machines, locks, optimistic versions, inventory guards, idempotency, and audit behavior.
- Update affected function/UI documentation and SQL authorization contracts.
- Audit every frontend-called RPC that still uses `public._assert_tenant_admin()` and document intentional exclusions.

### Non-Goals
- Do not relax tenant-admin authorization for batch cancellation/rollback, manual batch-step definition, equipment master maintenance, draft recipe release, manual Shubo receive/dispose, equipment-material movement/allocation commands, or inventory-output rollback.
- Do not change request/response payloads or database schemas.
- Do not add a new operator/supervisor role model.
- Do not change frontend layout or routing.

### Affected Files
- `specs/current-task.md`
- `docs/UI/batch_step_execution.md`
- `specs/equipment-schedule-board-page.md`
- `docs/db/function/public.batch_step_save_execution.md`
- `docs/db/function/public.batch_step_save_material_actuals.md`
- `docs/db/function/public.batch_step_post_inventory_outputs.md`
- `docs/db/function/public.batch_step_complete_backflush_release.md`
- `docs/db/function/public.equipment-operations-foundation.md`
- `DB/function/73_public.batch_step_save_equipment_assignments.sql`
- `DB/function/97_public.batch_step_save_execution.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/100_public.batch_step_post_inventory_outputs.sql`
- `DB/function/103_public.batch_step_complete_backflush_release.sql`
- `DB/function/112_public.equipment_operations_foundation.sql`
- `DB/test/equipment_operations_foundation_contract.sql`
- `DB/test/tenant_user_operational_authorization_contract.sql`

### Data Model / API Changes
- No schema, signature, request, or response changes.
- The ten operational public RPCs switch from `public._assert_tenant_admin()` to `public._assert_tenant()`.
- Stored-function versions increment for every changed authorization behavior.

### Validation Plan
- Run the new focused tenant-user authorization contract in a rolled-back transaction.
- Run the updated equipment operations contract.
- Apply changed functions locally and simulate authenticated non-admin calls against same-tenant fixtures.
- Confirm cross-tenant identifiers remain hidden/not found.
- Confirm intentionally administrative frontend-called RPCs still contain tenant-admin assertions.
- Run SQL deploy safety dry-run, type-check, lint, and `git diff --check`.

### Final Decisions
- Promoted normal batch-step execution writes: execution state/results, material actuals, equipment assignments, intermediate-output posting, and backflush completion.
- Promoted normal equipment scheduling writes: reservation preview/save/reserve/confirm/cancel.
- All promoted RPCs still derive tenant from JWT `app_metadata`; their tenant predicates, live-batch checks, locks, row versions, state transitions, inventory validation, and idempotency behavior are unchanged.
- Intentionally retained tenant-admin assertions for draft recipe release, batch cancellation/rollback, manual batch-step definition, equipment master/lifecycle/archive, manual Shubo receive/dispose, equipment-material allocation/transfer/reversal, and inventory-output rollback.
- Stored-function versions now reflect the authorization changes: assignment 5, execution 4, material actuals 9, intermediate outputs 7, backflush release 4, reservation preview/save 4, reservation transition/reserve/confirm 3, and reservation cancel 2.
- Added `DB/test/tenant_user_operational_authorization_contract.sql` and updated the equipment operations contract version/authorization expectations.
- Validation results:
  - New tenant-user operational authorization contract: passed in a rolled-back local transaction.
  - Updated equipment operations foundation contract: passed.
  - Existing equipment-material integration contract: passed; its optional runtime fixture section was skipped because no suitable fixture was found.
  - Local function apply: passed for all changed operational RPCs.
  - Authenticated non-admin same-tenant execution save: passed.
  - Authenticated non-admin material actual and equipment assignment saves: passed inside a rolled-back transaction.
  - Authenticated non-admin equipment reservation save: passed and produced a draft inside a rolled-back transaction.
  - Reservation transition reached reservation business validation rather than `BAD004`; the selected existing reservation was blocked because its linked batch was inactive.
  - Intermediate-output and backflush RPC probes reached tenant-scoped `batch step not found` business errors rather than `BAD004`.
  - Cross-tenant execution step id: blocked with `BSSE003: batch step not found`.
  - SQL deploy safety dry-run and `git diff --check`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npm run lint -- --no-fix` in `beeradmin_tail`: failed with 2,982 pre-existing repository-wide errors; no frontend source files were changed.

## Active Implementation Task: Recipe Enum Translations

### Goal
- Stop Vue I18n warnings for valid recipe enum values displayed in Recipe Edit.

### Scope
- Add the `operation` step-type label to Japanese and English recipe locale dictionaries.
- Add the `per_batch` basis label, exposed through the normalized `recipe.basis.perBatch` key, to both locale dictionaries.
- Preserve the existing enum translation and unknown-value fallback behavior.

### Non-Goals
- Do not change recipe node types, process-tree data, or Recipe Edit rendering logic.
- Do not rename existing step-type labels.

### Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

### Data Model / API Changes
- None.

### Validation Plan
- Parse both locale JSON files.
- Verify both locales contain `recipe.stepTypes.operation`.
- Run frontend type-check and focused locale/reference checks.
- Run `git diff --check`.

### Final Decisions
- Added `recipe.stepTypes.operation` as `作業` in Japanese and `Operation` in English.
- Added `recipe.basis.perBatch` as `バッチ当たり` in Japanese and `Per Batch` in English.
- Recipe Edit continues using the existing `translateEnum` helper; no rendering or recipe-data changes were needed.
- Validation results:
  - Japanese and English locale JSON parse: passed.
  - Locale key/value presence check: passed.
  - Attached warning-log scan: `recipe.basis.perBatch` was the only missing key reported, and it is now present in both locales.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeEdit.vue --max-warnings=0`: passed.
  - `git diff --check`: passed.

## Active Design Task: Unified Equipment Material Management And Step Stock Selection

### Goal
- Define an implementation-ready grand design that merges equipment-held material stock and movement workflows into one operator page.
- Define a clear 工程実行 workflow for selecting material actuals from either site inventory or equipment-held inventory.
- Add production-safe equipment-material disposal semantics without creating a second inventory ledger.

### Scope
- Merge the current equipment-material inventory and movement user journeys under one page shell with stock, movement-history, transfer, allocation, and disposal actions.
- Preserve existing routes through redirects or compatibility entry points.
- Define one stock-source picker for 工程実行 that returns an exact material, lot, site/equipment position, UOM, and optional allocation.
- Reuse the current movement ledger, inventory projection, lot identity, and equipment-material allocation model.
- Define additive preview/post disposal commands, read-model evolution, permissions, locking, idempotency, audit, reversal/correction, and phased rollout.
- Reconcile the new design with the existing equipment-material, process-step inventory, equipment lifecycle, date/time, quantity/UOM, and stored-function versioning rules.

### Non-Goals
- Do not implement Vue, route, locale, SQL, schema, RPC, or test changes in this design task.
- Do not create a new physical inventory balance table or make browser code write inventory tables directly.
- Do not replace the existing site-level produced-beer `移入出登録` workflow.
- Do not add cross-site equipment transfer, implicit blending, or automatic lot merging.
- Do not silently implement disposal as an equipment-to-site transfer followed by a separate site disposal.
- Do not redesign recipe material planning or equipment reservation behavior.

### Affected Files
- `specs/current-task.md`
- `specs/equipment-material-unified-management-grand-design.md`

### Data Model / API Changes
- Design only; no database object changes in this task.
- The proposed first release retains `inv_movements` and `inv_movement_lines` as physical truth, `inv_inventory` as a projection, `lot` as material identity, and `mes.equipment_material_allocation` as planned quantity claims.
- The design proposes additive `equipment_material_dispose_preview(jsonb)` and `equipment_material_dispose_post(jsonb)` RPCs.
- The design proposes a task-specific `batch_step_material_source_get(uuid, jsonb)` read RPC while preserving existing material-actual save and backflush write contracts where feasible.

### Validation Plan
- Cross-check all proposed page actions against current equipment inventory, movement, allocation, reversal, material-actual, backflush, and output-posting APIs.
- Verify that the design follows durable quantity/UOM and JST timestamp rules.
- Verify that proposed stored-function changes include versioning, tenant derivation, grants, idempotency, and deterministic locking requirements.
- Review compatibility boundaries for existing routes and site-level produced-beer movement.
- Run `git diff --check` and documentation reference checks.

### Final Decisions
- Added `specs/equipment-material-unified-management-grand-design.md` as the implementation source for the consolidated workflow.
- Merge the two current pages at the UI/navigation layer while retaining separate allocation, transfer, reversal, disposal, and process-consumption commands.
- Use canonical route `/equipment-materials` with compatibility redirects from both existing equipment-material routes.
- Name the consolidated feature `設備内材料管理` because equipment may contain raw, intermediate, work-in-progress, or finished material.
- Preserve the existing movement ledger, inventory projection, lot identity, and equipment-material allocation ownership; no new table is proposed.
- Add dedicated preview/post equipment-disposal RPCs using a posted `waste` movement and `CONSUME` lot edge; do not reuse lot-wide raw-material disposal or hide a two-step site-stock workflow.
- Add one task-specific batch-step material-source read RPC and keep existing material-actual/backflush writes where feasible.
- One actual row represents one exact lot/site/equipment/UOM source; split consumption creates multiple actual rows.
- Preserve current tenant-admin write boundaries for equipment allocation, transfer, reversal, and disposal in the first release.
- Keep manual site-to-equipment loading outside the first consolidated release.
- Validation results:
  - Current equipment inventory, allocation, movement, transfer, reversal, material-actual, and backflush contracts were cross-checked against the design.
  - Durable quantity/UOM, JST timestamp, stored-function versioning, tenant, idempotency, locking, and compatibility requirements are represented explicitly.
  - All referenced repository documents exist.
  - `git diff --check`: passed.

## Active Design Remediation: Unified Equipment Material High Findings

### Goal
- Resolve the implementation-blocking review findings in the unified equipment-material grand design before application or SQL implementation begins.

### Scope
- Align picker availability with the existing one-allocation-per-actual-row consumption contract.
- Represent unallocated stock and every matching allocation as separate selectable source candidates.
- Make `source_site_id` explicit in the material-actual payload and preserve the current one-source-site-per-step invariant.
- Define the atomic equipment-disposal update for lot-wide `lot.qty` and canonical `lot.status`.
- Extend the validation plan for multiple allocations, mixed allocated/unallocated consumption, source-site consistency, and lot/projection reconciliation.

### Non-Goals
- Do not implement frontend, SQL, route, locale, schema, RPC, or test code.
- Do not enable multi-site consumption within one batch step.
- Do not change the existing allocation consumption semantics.
- Do not introduce a new lot status or inventory table.

### Affected Files
- `specs/current-task.md`
- `specs/equipment-material-unified-management-grand-design.md`

### Data Model / API Changes
- Design only; no deployed API or schema changes.
- The proposed source-read response changes from one physical-position row with one optional matching allocation to one selectable-candidate row per unallocated position or matching allocation.
- The proposed material-actual payload explicitly includes `source_site_id` and remains restricted to one source site per step.
- The proposed disposal post atomically decrements lot-wide `lot.qty`, keeps `status = 'active'` while positive, and sets `status = 'consumed'` only at zero.

### Validation Plan
- Cross-check the corrected picker candidate model against `_assert_equipment_material_decrease`.
- Cross-check source-site rules against `batch_step_save_material_actuals` and backflush movement ownership.
- Cross-check disposal lot updates against existing raw-material disposal and backflush behavior.
- Run documentation consistency checks and `git diff --check`.

### Final Decisions
- Corrected the source-picker contract so one physical position emits at most one unallocated candidate plus one candidate per matching allocation.
- One material-actual row now explicitly consumes either unallocated availability or one allocation's remaining quantity; combining both requires separate rows and no existing consumption semantic changes.
- Added `source_site_id` to the proposed actual-row payload and documented the current one-source-site-per-step and one-backflush-source-site invariant.
- Defined equipment disposal as an atomic lot-wide decrement: subtract the disposed quantity from locked `lot.qty` exactly once, keep `status = 'active'` while positive, and set `status = 'consumed'` only at zero.
- Explicitly prohibited writing `lot.status = 'disposed'`; disposal classification remains movement metadata.
- Expanded source-picker and disposal contract tests for multiple allocations, mixed allocated/unallocated rows, cross-site rejection, lot quantity/status, and projection reconciliation.
- Validation results:
  - Corrected picker semantics were cross-checked against `public._assert_equipment_material_decrease`.
  - Source-site payload/invariants were cross-checked against `public.batch_step_save_material_actuals` and backflush behavior.
  - Disposal quantity/status semantics were cross-checked against existing raw-material disposal and canonical lot status usage.
  - Documentation consistency, balanced code fences, and `git diff --check`: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint . --no-fix` in `beeradmin_tail`: failed on 77 pre-existing repository-wide errors; no frontend source files were changed.
  - No unit-test script is defined in `beeradmin_tail/package.json`; no executable implementation changed in this documentation-only remediation.

## Active Implementation: Unified Equipment Material Management

### Goal
- Deliver the approved first release of `設備内材料管理` as one page for equipment-held stock, movement history, transfer, allocation, and disposal.
- Let 工程実行 users select an exact material source from site stock, unallocated equipment stock, or one matching equipment allocation.
- Post equipment-held material disposal atomically through the existing inventory ledger and lot model.

### Scope
- Add canonical `/equipment-materials` navigation and preserve the two legacy URLs as redirects with tab/query intent.
- Consolidate current inventory and movement workflows into one page with stock, history, transfer, and disposal tabs/actions.
- Add tenant-scoped disposal preview/post RPCs with validation, plan hashing, idempotency, deterministic locking, movement/edge audit, projection refresh, and exact lot quantity/status updates.
- Add a tenant-scoped `batch_step_material_source_get` read RPC that emits distinct selectable candidates for site stock, unallocated equipment stock, and each compatible allocation.
- Add a source-picker dialog to the 工程実行 material actuals section and map the selected candidate to the existing actual-material save contract.
- Add focused SQL contract coverage and update operator/API documentation and Japanese/English labels.

### Non-Goals
- Do not add or change an inventory balance table.
- Do not add manual site-to-equipment loading or cross-site transfer.
- Do not enable one batch step to consume from multiple sites.
- Do not change allocation consumption semantics: one actual row may reference at most one allocation.
- Do not redesign recipes, material plans, equipment reservations, or unrelated batch execution sections.
- Do not relax the current tenant-admin permission boundary for equipment-material writes.

### Affected Files
- `DB/function/114_public.equipment_material_unified_management.sql` (new)
- `DB/test/equipment_material_unified_management_contract.sql` (new)
- `docs/db/function/public.equipment-material-management.md`
- `docs/UI/equipment-material-inventory-and-movements.md`
- `docs/UI/batch_step_execution.md`
- `beeradmin_tail/src/views/Pages/EquipmentMaterialManagement.vue` (new)
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/router/tenant-routes.ts`
- `beeradmin_tail/src/components/layout/AppSidebar.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`
- `specs/current-task.md`
- `specs/equipment-material-unified-management-grand-design.md`

### Data Model / API Changes
- No table or column change.
- Add `public.equipment_material_dispose_preview(p_doc jsonb) returns jsonb`.
- Add `public.equipment_material_dispose_post(p_doc jsonb) returns jsonb`.
- Add `public.batch_step_material_source_get(p_batch_step_id uuid, p_filter jsonb default '{}'::jsonb) returns jsonb`.
- Disposal uses `inv_movements.doc_type = 'waste'`, one source-only `inv_movement_lines` row, and a `lot_edge.edge_type = 'CONSUME'`; it decrements locked `lot.qty` once and derives `lot.status` as `active` or `consumed`.
- The source read model returns one unallocated candidate per physical position plus one candidate per compatible allocation, and always includes an explicit `site_id`.
- The existing `batch_step_save_material_actuals` write contract remains authoritative; the UI only fills its material, lot, source site/equipment, UOM, and optional allocation fields.

### Validation Plan
- Run the new SQL contract test through the repository database-test runner when a local database is available; otherwise run static SQL contract checks and report the environment limitation.
- Run frontend type-check.
- Run focused frontend lint without auto-fixing unrelated files.
- Parse both locale JSON files.
- Run `git diff --check` and inspect the scoped diff.
- Verify legacy routes preserve source-selection queries and open the intended consolidated tab.
- Verify disposal prevents allocated-quantity consumption, stale-plan posting, duplicate request divergence, cross-tenant access, and negative lot/projection quantities.
- Verify picker candidates split unallocated and allocation availability and reject cross-site actual selection.

### Final Decisions
- Added the canonical `/equipment-materials` workspace and one inventory navigation item. The two legacy routes redirect while preserving stock/operation intent and source query parameters.
- Reused the existing inventory and movement page implementations under a shared route shell, with consistent Current Stock, Movement History, Register Transfer, and Dispose navigation.
- Stock rows can open filtered history, allocation, transfer, or disposal. Disposal is explicitly labelled final in this release because one-click correction is outside scope.
- Added version-1 disposal preview/post functions. They require tenant admin, use deterministic request identity and stale-plan protection, lock `equipment -> lot -> position`, reject reserved/unavailable quantities, post `waste` plus `CONSUME`, decrement lot-wide quantity once, derive `active`/`consumed`, and rebuild the projection.
- Fixed the first-release disposal reason vocabulary to `quality_failure`, `contamination`, `expired`, `process_loss`, `spill`, `sampling_loss`, and `other`.
- Added the version-1 batch-step material-source read model. Site stock, equipment unallocated stock, and every compatible allocation are separate candidate rows; integrity-deficit equipment positions are not selectable.
- Replaced the main material-row inventory-check button with an `在庫から選択` picker. Selection fills the existing actual row and preserves the current material-actual/backflush write contracts and one-source-site-per-step rule.
- Added a rollback-only SQL contract containing function/version/grant checks and a fixture-dependent disposal post/retry/reconciliation scenario.
- Updated the equipment-material UI/API docs and batch-step execution docs; no table or column was added.
- Validation results:
  - `npm run type-check`: passed.
  - Focused ESLint on all changed frontend source files with `--max-warnings=0`: passed.
  - `npm run build-only -- --mode localtest`: passed; Vite reported only the existing large-chunk advisory.
  - Japanese and English locale JSON parse: passed.
  - `git diff --check`: passed.
  - Repository-wide `npx eslint . --no-fix`: still fails on 77 pre-existing errors outside the changed files.
  - No frontend or Supabase unit-test script exists in the repository package files.
  - `DB/test/equipment_material_unified_management_contract.sql` could not execute because no local PostgreSQL server was listening on `/tmp/.s.PGSQL.5432`; it remains the required rollback-only database check before release promotion.

## Active Remediation: Unified Equipment Material Source Review Findings

### Goal
- Correct the seven source-review findings in the unified equipment-material implementation before release.
- Preserve saved batch-step source identity, keep disposal quantities and ledgers internally consistent, and prevent equipment disposal from entering the produced-beer liquor-tax report path.
- Make source selection correct for reservations, compatible UOMs, large inventories, and repeated tab navigation.

### Scope
- Restore the one saved `source_site_id` from material-actual snapshots before applying batch/equipment fallback and preserve it in every edited actual row.
- Canonicalize equipment-disposal quantities to at most six fractional digits before hashing, planning, ledger insertion, lot update, and projection refresh; reject over-precision input.
- Keep equipment-disposal movement lines outside liquor-tax report selection by leaving the report-driving `batch_id` null while retaining the source batch UUID in line metadata for traceability.
- Revalidate equipment material actuals against unreserved availability or the linked allocation's remaining quantity inside `batch_step_save_material_actuals` under the existing position/allocation locks.
- Accept source-position UOMs that are exactly equal to, or multiplicatively compatible with, the plan/request UOM; return a source-UOM suggested quantity converted through `mst_uom.base_factor`.
- Add exact inventory-position filters and paged source search so transfer/disposal deep links and positions beyond the first 500 rows remain selectable.
- Move the canonical page layout/header/tabs into `EquipmentMaterialManagement` and keep child tab state alive when operators switch between stock and operations.
- Extend rollback-only SQL coverage and align API/UI documentation and error catalog entries.

### Non-Goals
- Do not add or change physical tables or columns.
- Do not enable affine UOM conversion or conversion between incompatible dimensions/base units.
- Do not change produced-beer product movement or liquor-tax report functions.
- Do not change the one-source-site-per-step or one-allocation-per-actual-row rules.
- Do not refactor unrelated inventory, batch execution, equipment, or tax code.

### Affected Files
- `specs/current-task.md`
- `specs/equipment-material-unified-management-grand-design.md`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/111_public.equipment_material_read_models.sql`
- `DB/function/114_public.equipment_material_unified_management.sql`
- `DB/test/equipment_material_unified_management_contract.sql`
- `DB/test/phase2_release_blockers_contract.sql`
- `DB/test/tenant_user_operational_authorization_contract.sql`
- `docs/db/function/public.batch_step_save_material_actuals.md`
- `docs/db/function/public.equipment-material-management.md`
- `docs/db/function/stored-function-error-catalog.md`
- `docs/UI/equipment-material-inventory-and-movements.md`
- `docs/UI/batch_step_execution.md`
- `beeradmin_tail/src/views/Pages/EquipmentMaterialManagement.vue`
- `beeradmin_tail/src/views/Pages/EquipmentMaterialInventory.vue`
- `beeradmin_tail/src/views/Pages/EquipmentMaterialMovements.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

### Data Model / API Changes
- No table or column changes.
- `public.batch_step_save_material_actuals(uuid, jsonb)` advances to version 12 and locks/revalidates aggregated equipment-source requests against allocation-aware availability before replacing actual rows.
- `public.equipment_material_inventory_get(jsonb)` advances to version 2 and accepts exact `lot_id` and `uom_id` filters in addition to existing site/equipment/search pagination.
- The new equipment disposal plan/preview/post functions remain at initial version 1 with their corrected pre-release behavior. Quantity is a canonical six-decimal-or-less numeric; over-precision raises controlled error `EMD017`.
- Disposal movement lines keep `batch_id = null`; `meta.source_batch_id` retains the lot's producing batch for non-tax traceability.
- The new `public.batch_step_material_source_get(uuid, jsonb)` remains at initial version 1 with its corrected pre-release behavior. Compatible UOM means the same UOM, or equal non-null dimension/base-code with non-null positive base factors. Candidate rows add `suggested_qty` in the exact source-position UOM.
- The consolidated Vue shell owns route tabs and refresh while cached embedded child pages retain filters, forms, and loaded state.

### Validation Plan
- Run rollback-only unified equipment-material, Phase 2 release-blocker, tenant authorization, and existing equipment-material SQL contracts when PostgreSQL is available.
- Add static/runtime assertions for disposal precision, tax isolation, compatible-UOM candidate conversion, saved-source-site precedence, allocation-aware draft validation, and exact inventory-position filtering.
- Run focused ESLint on every changed Vue file, full frontend type-check, and production/localtest build.
- Parse Japanese and English locale JSON.
- Run stored-function version checks, `git diff --check`, and inspect the scoped diff.

### Final Decisions
- Existing material-actual snapshot `source_site_id` is restored before fallback resolution and locks the selector while sourced rows remain. Each picker selection stores its site on the row and every save preserves the row/common site.
- Equipment disposal accepts no more than six fractional digits and uses the validated canonical quantity unchanged for hash, preview, movement line, lot edge, lot mirror, and projection rebuild.
- Equipment-disposal movement lines deliberately keep `batch_id = null` so current tax-report selection excludes them; `meta.source_batch_id` retains operational lineage without changing tax functions.
- Material-actual draft save is now allocation-aware. Exact equipment rows aggregate by position/allocation and call the shared decrease assertion; legacy equipment rows without a lot validate aggregate unreserved availability across matching locked positions.
- Source candidates accept exact or multiplicatively compatible UOMs only. `suggested_qty` converts planned quantity into the exact source-position UOM, and selecting a different UOM replaces the old plan-unit default.
- Transfer/disposal source lookup uses 200-row server pages plus keyword search. Stock-row navigation performs an exact lot/site/equipment/UOM lookup independently of the current page.
- The canonical `EquipmentMaterialManagement` page owns the common layout, breadcrumb, header, refresh, and tabs. Cached embedded stock/operations children preserve filters and forms while route-query watchers refresh deep-link/history context.
- Existing tracked functions advance to `batch_step_save_material_actuals` version 12 and `equipment_material_inventory_get` version 2. The new, not-yet-released disposal/source functions correctly remain at initial version 1.

### Validation Results
- `DB/test/equipment_material_unified_management_contract.sql`: passed and rolled back after function/version/grant/static assertions; its optional disposal fixture scenario was skipped because no suitable equipment-held stock fixture exists locally.
- `DB/test/equipment_material_contract.sql`: passed and rolled back; its optional equipment-material fixture scenario was skipped for the same reason.
- `DB/test/phase2_release_blockers_contract.sql`: passed and rolled back.
- `DB/test/tenant_user_operational_authorization_contract.sql`: passed and rolled back.
- Frontend `npm run type-check`: passed.
- Focused ESLint on the four changed Vue pages with `--max-warnings=0`: passed.
- `npm run build:localtest`: passed; only the existing large-chunk advisory remains.
- Japanese and English locale JSON parse: passed.
- SQL deployment script syntax/dry-run and `git diff --check`: passed.
- Repository-wide `npx eslint . --no-fix` still reports the same 77 pre-existing errors in unrelated legacy/demo files. No frontend unit-test script is defined; behavior is covered by SQL contracts and frontend static/build checks.

## Active Implementation: Create Raw Material From Inventory Registration

### Goal
- Let an operator create a new raw-material master while registering its initial inventory, instead of limiting `原材料在庫登録` to materials that already exist.

### Scope
- Update this spec and the raw-material inventory edit-page spec before changing source code.
- Replace the create-mode material dropdown with the shared material picker.
- Restrict the picker to the `RAW_MATERIAL` type tree and keep the currently selected material type as its initial context.
- Allow lightweight material-master creation in the picker with material code, name, base UOM, lot-managed flag, and batch-managed flag.
- After selection or creation, copy material type and base UOM into the inventory form and continue to use `public.raw_material_inventory_create(jsonb)` for the initial lot and opening movement.
- Keep edit and move modes read-only for material identity.
- Keep the intermediate-inventory create flow selection-only in this slice; lightweight raw-material creation is enabled only on `原材料在庫登録`.

### Non-Goals
- Do not add or change database tables, columns, RPC signatures, RLS policies, or stored functions.
- Do not duplicate full material-master maintenance or material-type creation inside the inventory page.
- Do not combine material-master insertion and inventory posting into one transaction; creating a material is an independently valid master-data action even if the operator later cancels inventory registration.
- Do not change existing lot, movement, projection, quantity, site, or type-driven lot-attribute rules.

### Affected Files
- `specs/current-task.md`
- `specs/raw-material-inventory-edit-page.md`
- `beeradmin_tail/src/views/Pages/RawMaterialInventoryEdit.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

### Data Model / API Changes
- No database or RPC change.
- The page reuses `MaterialPickerDialog` and its existing direct tenant-scoped `mes.mst_material` insert.
- The picker returns `material_id`, `material_type_id`, and `base_uom_id`; the existing inventory create payload remains `{ material_id, site_id, qty, uom_id, ...attributes }`.

### Validation Plan
- Run focused ESLint for `RawMaterialInventoryEdit.vue`.
- Run `npm run type-check` in `beeradmin_tail`.
- Run `npm run build:localtest` in `beeradmin_tail`.
- Parse Japanese and English locale JSON.
- Run the available frontend test command or report that no unit-test script exists.
- Run `git diff --check` for the touched files and inspect the scoped diff.

### Final Decisions
- `原材料在庫登録` now opens the shared material picker instead of using a fixed existing-material dropdown.
- The picker is rooted at `RAW_MATERIAL`, restricted to that type subtree, and starts from the type already selected on the inventory form.
- Raw-material create mode enables the picker's existing lightweight material creation; intermediate-inventory create mode uses the same picker but remains selection-only.
- Selecting or creating a material updates the form's material ID, material type, and base UOM, then reloads the existing type-driven lot attributes.
- Inventory save remains on `public.raw_material_inventory_create(jsonb)` with no database or RPC change. A created material remains valid master data if inventory registration is cancelled.
- Validation results:
  - `npx eslint src/views/Pages/RawMaterialInventoryEdit.vue --max-warnings=0`: passed.
  - `npm run type-check`: passed.
  - `npm run build:localtest`: passed; only the existing large-chunk advisory remains.
  - Japanese and English locale JSON parse: passed.
  - `npm run test`: unavailable because `beeradmin_tail/package.json` has no `test` script.
  - Repository-wide `npx eslint . --no-fix`: still reports 77 pre-existing errors outside the changed files; focused lint for the changed page passes.

## Active Remediation: Replay-Safe Claimed Material Actual Migrations

### Goal
- Make `./scripts/sql_deploy_local.sh main` safe to rerun against a database that already has inventory-claimed `mes.batch_material_actual` rows and the immutable claim triggers installed.
- Preserve the application-level `BMC008` protection while allowing validated migration-only plan-link, snapshot, claim, reversal, and outcome backfills.
- Prevent a failure inside one SQL file from leaving the earlier statements in that file committed.

### Scope
- Guard the material-actual data backfills in `DB/ddl/zz_estimating_inventory.sql` by temporarily removing only the two existing claim triggers under an exclusive table lock and restoring exactly the triggers that existed before the migration block.
- Keep the material-actual claim triggers absent through all repair/backfill statements in `DB/ddl/zz_raw_material_stocktake_consumption.sql`, then restore them after the backfills and before constraint validation.
- Run each changed SQL file deployed by `scripts/sql_deploy_local.sh` in one PostgreSQL transaction.
- Add focused static/contract coverage for trigger restoration order and local deploy transaction flags where feasible.

### Non-Goals
- Do not weaken `BMC008` or allow ordinary application writes to modify inventory-claimed material actual identity.
- Do not delete or rewrite inventory movements, movement lines, lots, or quantities.
- Do not change material-consumption RPC signatures, table columns, or stored-function versions.
- Do not make the complete multi-file deployment one transaction; transaction scope remains one SQL file at a time.
- Do not refactor unrelated deployment scripts or migrations.

### Affected Files
- `specs/current-task.md`
- `DB/ddl/zz_estimating_inventory.sql`
- `DB/ddl/zz_raw_material_stocktake_consumption.sql`
- `DB/test/estimating_inventory_contract.sql`
- `scripts/sql_deploy_local.sh`

### Data Model / API Changes
- No table, column, RPC, or stored-function API change.
- Migration execution temporarily removes only `trg_batch_material_actual_inventory_claim` and `trg_batch_material_actual_claim_deferred` while holding an `ACCESS EXCLUSIVE` lock. Successful migration restores each trigger only when it existed on entry; a failed `DO` block rolls back both data changes and trigger DDL.
- Local deployment invokes `psql` with `--single-transaction` for each SQL file, so an error rolls back that file while retaining the current deterministic cross-file ordering. It defines `skip_root_lot_concurrent_index=1`, selecting the existing non-concurrent local index branch because PostgreSQL does not allow `CREATE INDEX CONCURRENTLY` inside a transaction.

### Validation Plan
- Run shell syntax validation for `scripts/sql_deploy_local.sh`.
- Run the local deploy dry-run and verify generated commands include `--single-transaction`.
- Execute the affected DDL files against the local database and rerun them to prove replay idempotency with existing claimed material actual rows.
- Verify both material-actual claim triggers exist and are enabled after successful replay.
- Verify valid claimed movement references and quantities are unchanged, invalid legacy claims are cleared only by the existing diagnostic policy, and eligible plan-link/outcome backfills complete.
- Run relevant raw-material/estimating-inventory SQL contract tests.
- Run repository-required unit tests, lint, and type-check; report unavailable commands or unrelated pre-existing failures explicitly.
- Run `git diff --check` and inspect the scoped diff.

### Final Decisions
- Both estimating-inventory and consumption repair backfills now acquire an `ACCESS EXCLUSIVE` lock and remove only the two material-actual claim triggers. They restore exactly the trigger names that existed on entry before leaving the atomic `DO` block; PostgreSQL rolls back the trigger DDL and data changes together on error.
- `BMC005`/`BMC008` remain unchanged for application writes. The exception is limited to the locked migration block and is not exposed through an RPC or session flag.
- The consumption migration restores the triggers only after issue, reversal, and outcome repair statements finish, preventing an already-deployed immutable trigger from interrupting replay.
- Every local deployment file runs with `psql --single-transaction`. Local deployment sets `skip_root_lot_concurrent_index=1` so the existing ordinary-index branch is used instead of attempting `CREATE INDEX CONCURRENTLY` inside a transaction.
- The estimating-inventory contract replays the migration twice while the immutable triggers are installed and asserts their presence. Its later legacy projection fixture uses a test-only trigger bypass after those assertions; the enclosing rollback restores the deployed state.

### Validation Results
- Exact `./scripts/sql_deploy_local.sh main`: passed against the local database without `BMC008` after all changed SQL files were included.
- `DB/test/estimating_inventory_contract.sql`: passed and rolled back, including two consecutive estimating-migration replays with the claim triggers initially installed.
- `DB/test/raw_material_stocktake_consumption_contract.sql`: passed and rolled back.
- Consecutive focused migration replays retained 23 valid claims with stable fingerprint `23:80ae6053f9553247f9dc9efe64367dcb`; both claim triggers were restored and enabled. The existing migration diagnostic still reports one unresolved/ambiguous legacy row.
- The first consumption replay cleared one pre-existing invalid issue claim under the migration's existing diagnostic repair policy; a second replay cleared zero and was stable. No inventory movement, movement-line, lot, or quantity record was deleted or rewritten by this change.
- `bash -n scripts/sql_deploy_local.sh`, `git diff --check`, and frontend `npm run type-check`: passed.
- The dry-run command text contains both `--single-transaction` and `skip_root_lot_concurrent_index=1`; a full `--dry-run main` scan was stopped after it exceeded the validation wait, while the exact non-dry-run deployment completed successfully.
- No frontend unit-test script is defined. Repository-wide `npx eslint . --no-fix` continues to report the same 77 pre-existing errors in unrelated frontend/demo files; no frontend source was changed by this remediation.
