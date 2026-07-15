# Estimating Inventory Grand Design

## Status
- Implemented baseline for the first operational release.
- Additive contracts are deployed through `DB/ddl/zz_estimating_inventory.sql`, `DB/function/116_public.estimating_inventory.sql`, and `DB/function/117_public.procurement_commands.sql`; existing public batch-delete signatures remain unchanged.

## Goal
- Give planners a reliable dated view of raw-material availability.
- Combine physical stock, future batch requirements, and expected purchase receipts.
- Identify the first date a material falls below safety stock or below zero.
- Keep the projection correct when batches or batch material plans change or disappear.
- Support an explicit purchase-order workflow from shortage discovery through receipt.

## Scope
- Raw-material supply projection by tenant, material, site, and business date.
- Forecast and committed batch demand from `mes.batch_material_plan`.
- Expected supply from open purchase-order lines.
- Safety-stock and replenishment policy.
- Shortage detection and suggested-order quantities.
- Batch create/edit/reschedule/status/cancel/archive/delete effects.
- Projection summary/timeline read models and planning UI.
- Purchase-order status, partial receipt, cancellation, and inventory linkage.

## Non-Goals
- Finished-product demand planning.
- Supplier portal, invoice matching, payment, tax, or accounting journal design.
- Fully automatic purchase-order submission.
- Lot-level reservation, substitution optimization, or finite-capacity planning in phase 1.
- Replacing `lot`, movements, or `inv_inventory` as the physical inventory architecture.

## Existing System Alignment
- `public.inv_movements` and `public.inv_movement_lines` remain the authoritative inventory ledger.
- `public.lot` remains the stock identity and attribute container.
- `public.inv_inventory` remains a rebuildable projection and is not an estimating-inventory source of truth by itself.
- `mes.batch_material_plan` supplies planned batch demand.
- `mes.batch_material_actual` and posted consumption movements supply actual usage.
- `public.mes_batches.planned_start` supplies the fallback demand date.
- Physical batch deletion already cascades `mes.batch_material_plan` rows through `batch_id`.
- History-bearing deletion uses controlled cancellation/archive and therefore must be excluded by batch eligibility rules rather than depending on row deletion.

## Terminology and Formulas

### Quantities
- `on_hand_qty`: current posted physical balance in the requested material/site/base UOM.
- `remaining_demand_qty`: eligible planned quantity minus eligible posted consumption already applied to that plan.
- `forecast_demand_qty`: remaining demand from batches in existing status `planned`.
- `committed_demand_qty`: remaining demand from batches in existing statuses `ready`, `in_progress`, or `hold`.
- `expected_incoming_qty`: unreceived quantity on eligible open purchase-order lines due by the projection date.
- `projected_available_qty`: dated running availability after demand and supply events.
- `safety_stock_qty`: configured minimum desired balance, never an inventory transaction.
- `shortage_qty`: amount required to restore the minimum running balance to the configured target.

For projection date `D`:

```text
projected_available(D)
  = on_hand(now)
  + sum(eligible incoming events with event_date <= D)
  - sum(eligible remaining demand events with event_date <= D)
```

Shortage measures:

```text
first_shortage_date = first event date where running_qty < safety_stock_qty
negative_shortage_qty = max(0, 0 - minimum_running_qty)
safety_shortage_qty = max(0, safety_stock_qty - minimum_running_qty)
```

The UI must not label forecast or expected supply as real inventory. Preferred labels are `On hand`, `Committed demand`, `Forecast demand`, `Expected incoming`, and `Projected available`.

## Projection Grain and UOM
- Canonical calculation grain is `(tenant_id, material_id, site_id, event_date)`.
- A tenant-wide summary is the sum of site projections only when inter-site availability is intentionally requested.
- Each material has a canonical base UOM for projection.
- Inventory, demand, purchase, safety-stock, and suggested-order quantities must be converted to that base UOM using durable configured conversions.
- Missing or ambiguous conversion blocks aggregation for that row and produces a visible data-quality error; it must not silently assume a factor of one.
- Use PostgreSQL `numeric` and preserve the durable scale rules in `docs/domain/quantity-and-money.md`.

## Event Model

The projection is a deterministic ordered stream, not one stored estimated quantity.

### Opening Event
- Calculate current on-hand from the current movement-derived `inv_inventory` projection at active sites.
- Phase 1 does not yet subtract quarantine, quality hold, expiry, or equipment allocations; those refinements remain explicit limitations rather than hidden assumptions.

### Demand Event
One event represents the remaining requirement of one material-plan row.

Required identity:
- `batch_material_plan_id`
- `batch_id`
- `batch_step_id`, when present
- `material_id`
- `site_id`
- `event_date`
- `demand_class`: `forecast` or `committed`
- `planned_qty`, `consumed_qty`, and `remaining_qty` in base UOM

Preferred date order:
1. explicit planned material-use date in the plan/step schedule;
2. planned start of the linked batch step;
3. `mes_batches.planned_start` converted to the JST business date;
4. unresolved-date error rather than silently using today.

### Incoming Event
One event represents the unreceived quantity of one purchase-order line at one destination site.

Required identity:
- `purchase_order_line_id`
- `purchase_order_id`
- `material_id`
- `destination_site_id`
- `scheduled_delivery_date`
- `ordered_qty`, `received_qty`, and `open_qty` in base UOM
- order and line status

### Same-Day Ordering
- Phase 1 uses conservative ordering: demand events apply before expected receipt events on the same business date.
- If operational timestamps later become reliable, timestamp ordering may replace this policy through a versioned read-model change.
- Event ordering must finish with a stable ID tie-breaker so identical inputs always generate the same timeline and hash.

## Batch Demand Eligibility

Do not hard-code status assumptions only in the frontend. The server read model owns the mapping.

Binding mapping for the existing batch statuses:

| Batch state | Projection treatment |
|---|---|
| `planned` | Forecast demand, optionally included by filter |
| `ready` | Committed remaining demand |
| `in_progress` | Committed remaining demand |
| `hold` | Committed remaining demand; holding production does not release material need |
| `finished` | No future remaining demand; posted movements remain in on-hand history |
| any archived batch | Excluded regardless of the retained batch status or archive reason |
| physically deleted | Absent because plan rows cascade-delete |

The existing `public.mes_batch_status` enum is complete and must not be extended or renamed for estimating inventory. Contract tests must cover every deployed value. Cancellation is an orthogonal lifecycle marker: the controlled cancellation flow sets `archived_at`, `archived_by`, `archive_reason`, and the structured `meta.batch_cancellation` payload. Every archived batch is projection-ineligible; the structured marker still distinguishes cancellation for audit/workflow purposes. Finished historical batches contribute posted inventory movements but no future planned demand.

For a plan linked to `mes.batch_step`, step status is an additional eligibility boundary:

| Batch-step state | Projection treatment |
|---|---|
| `open`, `ready`, `in_progress` | Follow the parent batch's forecast/committed treatment |
| `hold` | Follow the parent batch; holding a step does not release material need |
| `completed` | No future remaining demand; effective posted consumption remains physical history |
| `skipped`, `cancelled` | No future remaining demand; the plan row remains audit history |

An active plan without `batch_step_id` continues to follow only the parent batch rule. A step completion/skip/cancel and the corresponding execution validation commit atomically. A later completed-step material correction changes effective physical consumption and actual history but does not reactivate that plan as future demand.

## Remaining Demand Rules
- Link consumption to `batch_material_plan_id` whenever possible.
- For an execution-eligible step, remaining demand is `greatest(planned_qty - effective_claimed_posted_consumed_qty, 0)`.
- `effective_claimed_posted_consumed_qty` is the base-UOM sum of effective posted issue lines whose actual row durably claims that issue and the same plan, excluding an issue once its actual durably claims an effective posted reversal. Replacement usage contributes through the replacement actual's own claim.
- For `completed`, `skipped`, or `cancelled` steps, remaining demand is zero even when actual use was below plan or recorded as a reasoned no-use outcome.
- Draft `mes.batch_material_actual` rows do not reduce demand unless the system contract makes them inventory-effective.
- Posted consumption reduces physical on-hand through movements and reduces remaining demand by the same base quantity. This prevents double subtraction.
- Consumption above plan yields zero remaining demand and a variance indicator; it does not create negative demand.
- If actual consumption cannot be linked reliably to a plan, show a reconciliation warning and follow one documented fallback. Do not guess using material alone when multiple plan rows could match.

## Batch Change and Deletion Integrity

### Core Decision
Estimated inventory is calculated from authoritative current rows at query time. There is no mutable `estimated_inventory_qty` to update or invalidate. Therefore a committed transactional batch mutation becomes visible on the next projection read.

### Batch Creation
- Recipe release creates the batch and material-plan rows in one transaction.
- The new demand is invisible before commit and visible atomically after commit.
- A failure must roll back both batch and plan creation.

### Material-Plan Modification
- Add, update, and remove plan rows through a server command, not direct browser writes.
- The command locks the batch and affected plan rows, validates tenant, batch state, material/UOM/site/date, and row version, then commits all changes atomically.
- Changing material, quantity, UOM, site, planned-use date, step, or demand class changes the next projection result.
- After execution/consumption exists, edits must preserve audit history. Recommended policy:
  - prevent planned quantity below posted consumed quantity;
  - store revision/audit records or immutable before/after snapshots;
  - require reason and elevated permission for material identity, site, or date changes;
  - never rewrite posted inventory movements.
- An unreferenced, unconsumed plan row may be physically deleted.
- A plan row referenced by a material actual or any terminal equipment-material allocation is retained and soft-retired with `is_active = false`, `retired_at`, `retired_by`, and `retirement_reason`; retired rows produce no future demand.
- A plan with an active, unexpired allocation cannot be retired, deleted, moved to another site/material, or reduced below its allocated requirement until that allocation is released or fulfilled through its existing command workflow.

### Batch Reschedule
- Changing `planned_start` or a step/material-use date moves the demand event date.
- The batch scheduling and plan scheduling fields must be saved in one backend transaction when both change.
- A stale UI update must fail through `row_version` or equivalent optimistic concurrency.

### Status Change
- Moving from `planned` to `ready` reclassifies forecast demand as committed demand.
- `ready`, `in_progress`, and `hold` remain committed; moving among them does not add or remove demand.
- Moving to `finished` removes any unconsumed future-plan remainder from projection while preserving posted physical movements and execution variance.
- Cancellation excludes all remaining demand only after the cancellation transaction commits.
- Reopening a controlled-cancelled batch, if ever allowed, must be a dedicated audited command that clears/reverses the cancellation marker intentionally; it does not require a new batch status.

### No-History Physical Delete
- `public.batch_archive_or_delete` remains the only safe physical-delete route.
- `mes.batch_material_plan.batch_id ... ON DELETE CASCADE` removes the demand rows in the same transaction.
- Any `mes.equipment_material_allocation` related by target batch, target step, target material plan, or source batch lot makes the batch history-bearing, including terminal allocation rows. `batch_archive_or_delete` must count these rows before delete and route the operation to controlled cancellation instead of allowing a foreign-key failure.
- Active, unexpired allocations are cancellation blockers. Terminal allocations remain as audit history and the batch is archived, not physically deleted.
- The projection must not cache deleted plan rows beyond the read transaction.
- Contract tests must prove that a deleted no-history batch disappears from both summary and timeline immediately after commit.

### History-Bearing Cancellation/Archive
- Use `batch_delete_rollback_preview` and `batch_delete_rollback_execute` according to the existing grand design.
- Posted physical consumption movements may remain or be reversed according to cancellation policy; those movements control on-hand inventory.
- Regardless of whether prior consumption is preserved, the cancelled/archived batch contributes no future remaining demand after commit.
- The cancellation transaction must set the existing durable cancellation fields and structured `meta.batch_cancellation` marker used for audit/workflow distinction; it must not introduce a new batch status.
- A generic archive is also projection-ineligible. The eligibility predicate checks both `archived_at is null` and absence of the structured cancellation marker so either durable representation safely removes remaining demand.

### Transaction and Cache Boundary
- Phase 1 should execute the projection directly from source data or a normal SQL view/RPC.
- Do not introduce a materialized projection until measured performance requires it.
- If a cache/materialized view is later introduced, write commands must append an outbox/invalidation event in the same transaction, and UI must display `calculated_at` plus freshness state.
- Database triggers that manually increment an estimated balance are rejected because multi-row edits, rollback, status mapping, and rescheduling make drift likely.

## Proposed Purchasing Data Model

### Supplier Reuse
- Supplier identity reuses active supplier-type rows in `public.mst_sites`; no separate supplier table is introduced.
- Supplier code/name, address, contact, and active state come from the site master.
- Supplier-specific material defaults live in the replenishment policy and are copied into immutable purchase-order-line snapshots.

### `mes.proc_material_replenishment_policy`
- `id`, `tenant_id`, `material_id`, nullable `site_id`, base `uom_id`.
- Preferred supplier site, purchase UOM/conversion, safety-stock quantity, reorder-point quantity, target-stock quantity, lead-time days, minimum order quantity, order multiple, default price/currency, and active flag.
- Site-specific policy overrides tenant-wide material policy; ambiguity is an error.

### `mes.proc_purchase_order`
- `id`, `tenant_id`, `order_no`, `supplier_site_id`, `status`.
- Ordered/submitted/confirmed/cancelled timestamps and users.
- Default scheduled delivery date, currency, notes, row version, audit columns.

Recommended statuses:
- `draft`
- `submitted`
- `confirmed`
- `partially_received`
- `received`
- `cancelled`

### `mes.proc_purchase_order_line`
- `id`, `tenant_id`, `purchase_order_id`, line number, `material_id`.
- Ordered quantity/UOM, destination site, scheduled delivery date, unit price, line status, notes, row version.
- `received_qty` should be derived from linked posted receipt movements or maintained only as a transactional projection.
- Unique `(tenant_id, purchase_order_id, line_no)`.

### Receipt Linkage
- Each receipt movement line must identify its purchase-order line through a durable relational column or an indexed, contractually stable metadata key.
- A relational link is the target design; metadata compatibility may be used during migration.
- Posting a receipt movement and updating order/line status must occur in one transaction.
- Partial receipt leaves `open_qty = ordered_qty - posted_received_qty - cancelled_qty`, with all values converted through the immutable order-line base factor.
- Only positive open quantity can produce expected incoming events.

## Incoming Supply Eligibility

Recommended initial mapping:

| Order/line state | Expected incoming treatment |
|---|---|
| draft | Excluded, optionally shown as proposed supply |
| submitted | Optional/provisional; not counted in conservative projection |
| confirmed | Count open quantity |
| partially received | Count remaining open quantity |
| received | No expected event; receipt is already in on-hand |
| cancelled | Excluded |

The default operational dashboard should be conservative and count only confirmed and partially received orders. Users may enable a separate scenario including submitted orders.

## Suggested Order Calculation

For the selected planning horizon:

```text
raw_suggestion = max(0, target_stock_qty - minimum_projected_qty)
suggested_qty = round_up_to_order_multiple(max(raw_suggestion, minimum_order_qty))
```

- Suggested delivery date should be early enough that lead time places receipt before the first shortage date.
- If today plus lead time is later than the first shortage date, flag `expedite required`.
- Suggestions are advisory. Creating a draft order requires an explicit user action; submitting/confirming it requires the purchasing authorization workflow.
- Existing open orders must be visible beside the suggestion to avoid duplicate ordering.

## Proposed Read APIs

Use additive functions and follow `docs/db/stored-function-versioning.md`.

### `public.raw_material_supply_projection_get(p_filter jsonb) returns jsonb`

Filters:
- as-of business date and horizon end date
- site/material/material-type
- include forecast demand
- include submitted/provisional supply
- shortage-only

Summary row:
- material/site/base UOM
- on hand
- committed demand
- forecast demand
- confirmed incoming
- projected ending balance
- minimum projected balance
- safety stock
- first shortage date
- shortage and suggested-order quantity
- data-quality warnings
- `calculated_at`

### `public.raw_material_supply_timeline_get(p_material_id uuid, p_filter jsonb) returns jsonb`

Return ordered events with:
- business date and stable sort key
- event type/class
- source ID and human-readable reference
- batch/order status
- quantity delta and running balance
- site/UOM
- warnings

### Write Commands
Recommended additive commands:
- `batch_material_plan_save_command(p_batch_id uuid, p_doc jsonb)`
- `purchase_order_save_command(p_order_id uuid, p_doc jsonb)`
- `purchase_order_transition_command(p_order_id uuid, p_doc jsonb)`
- `purchase_order_receipt_preview(p_order_id uuid, p_doc jsonb)`
- `purchase_order_receipt_post(p_order_id uuid, p_doc jsonb)`
- `purchase_order_receipt_reverse(p_movement_id uuid, p_reason text, p_request_key text)`

Each command must derive tenant server-side, validate authorization, lock rows deterministically, require expected row versions, perform all business writes atomically, and write audit records.

## UI Grand Design

### Raw Material Planning Dashboard
- Keep the current raw-material inventory page focused on physical stock.
- Add a distinct `Material Planning` / `Estimating Inventory` view so users cannot confuse projection with real inventory.
- Default horizon: configurable, initially 90 days.
- Filters: site, material type, material, horizon, include forecast, shortage only.

Recommended columns:
- material and site
- on hand
- committed demand
- forecast demand
- confirmed incoming
- projected ending balance
- minimum projected balance
- safety stock
- first shortage date
- suggested order quantity
- open-order status
- actions

States:
- `OK`: minimum is at or above safety stock.
- `Below safety stock`: minimum is non-negative but below safety stock.
- `Shortage`: minimum is negative.
- `Data issue`: missing UOM conversion, date, material, or site.
- Do not communicate state through color alone.

### Material Timeline Drawer/Page
- Summary cards for on hand, demand, incoming, minimum balance, and suggested order.
- Dated running-balance chart plus accessible event table.
- Demand rows link to batch and material plan.
- Incoming rows link to purchase order and line.
- Show before/after effect when a planner edits a batch or order.
- Show `calculated_at` and active scenario filters.

### Future Batch UI Integration (Deferred after Phase 1)
- Batch create preview shows the material availability impact before confirmation.
- Batch edit material section shows current plan, consumed quantity, editable remaining plan, and projected shortage impact.
- Save confirmation highlights newly introduced or worsened shortages.
- Delete/cancel preview shows that future demand will be removed and separately explains whether posted physical consumption will remain or be reversed.
- After successful create/edit/reschedule/cancel/delete, refresh affected material projection queries.

### Purchase Order UI
- Shortage row action: `Create draft order` with prefilled material, quantity, destination, requested delivery date, and available supplier/purchasing defaults. Missing defaults open a guided, editable draft instead of disabling the action.
- Order list: supplier, status, order date, next delivery date, open amount/quantity, late flag.
- Order detail: multiple lines, per-line scheduled delivery and received/open quantities.
- Receipt action supports partial delivery and posts physical inventory through the authoritative receipt command.
- Warn when scheduled delivery is later than the first shortage date.

## Security, Audit, and Concurrency
- All reads and writes are tenant-scoped using server tenant context.
- The browser must not directly write authoritative batch plan, purchase status, receipt movement, or inventory projection rows.
- Batch plan and purchase-order writes use row versions to reject lost updates.
- Commands lock batch/order, plan/line, and affected inventory rows in deterministic order.
- Plan changes after execution begins require reason and audit before/after values.
- Purchase status transitions are server-enforced; clients cannot set arbitrary status values.
- Receipt idempotency/request keys prevent duplicate inventory receipts.
- Projection reads use one database statement/transaction snapshot so summary and events are internally consistent.

## Concrete Database Design Policy

This section is the implementation baseline. Later implementation specs may add fields, but must not weaken these integrity rules without updating this grand design.

### Schema Ownership
- Procurement remains in the existing `mes` schema. Tables and enums use the `proc_` prefix; no new PostgreSQL schema is created.
- Cross-domain read/write entry points exposed to the application live in `public` as tenant-safe RPCs.
- MES demand remains in `mes`; physical inventory remains in `public`.
- Application roles receive no direct insert/update/delete grants on procurement documents, batch material plans, receipt linkage, or derived inventory projections.
- Exactly three new business tables are introduced: `mes.proc_material_replenishment_policy`, `mes.proc_purchase_order`, and `mes.proc_purchase_order_line`. Supplier identity and audit/idempotency reuse existing tables.

### Required MES Additions

Add batch-level optimistic concurrency before introducing material-plan editing or inventory-impact previews:

```sql
alter table public.mes_batches
  add column if not exists row_version bigint not null default 1;

alter table public.mes_batches
  drop constraint if exists mes_batches_row_version_ck,
  add constraint mes_batches_row_version_ck check (row_version > 0);

create or replace function public.trg_mes_batches_increment_row_version()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  new.row_version := old.row_version + 1;
  return new;
end;
$$;

drop trigger if exists trg_mes_batches_increment_row_version
  on public.mes_batches;
create trigger trg_mes_batches_increment_row_version
before update on public.mes_batches
for each row execute function public.trg_mes_batches_increment_row_version();
```

Batch row-version policy:
- New and existing batches start at version `1`; no business backfill beyond the additive default is required.
- The trigger increments the version on every batch update, including date, site, status, recipe/scale context, actual-yield, archive, and cancellation changes. Existing backend writers therefore advance the version without requiring every function to set it manually.
- Callers cannot choose or decrement the resulting version. Command RPCs lock the row and compare `expected_row_version` before changing business fields.
- `batch_get_detail`, `batch_search`, execution detail, delete/cancellation preview, and any batch edit read model used by a mutation must return `row_version`.
- `batch_save`, material-plan save, reschedule/status commands, delete/cancellation execute, and other estimating-inventory-sensitive mutations require an expected batch version once their clients have migrated.
- For compatibility rollout, add the column/trigger and read fields first; then migrate each writer/client to expected-version validation. Do not make the argument mandatory for an existing production signature without an additive wrapper or versioned replacement.
- Version-aware delete/cancellation preview returns both plan hash and batch row version. Version-aware execute requires both; a changed version returns `plan_changed`/conflict without mutation even if the older plan hash happens to compare equal.
- Updating only `row_version` directly is not a supported business operation and application roles receive no direct update authority for this purpose.

Why both batch and plan versions are required:
- A plan-row version detects another user changing that material line.
- The batch version detects changes to shared projection context such as planned date, manufacturing site, status, scale/recipe context, archive, or cancellation.
- A plan save validates the locked batch version and every affected plan version in the same transaction, preventing a plan reviewed against one batch context from committing into another.

`mes.batch_material_plan` must receive typed fields used by projection instead of relying on JSON joins:

```sql
alter table mes.batch_material_plan
  add column material_id uuid null,
  add column demand_site_id uuid null,
  add column planned_use_at timestamptz null,
  add column is_active boolean not null default true,
  add column retired_at timestamptz null,
  add column retired_by uuid null,
  add column retirement_reason text null,
  add column row_version bigint not null default 1,
  add column updated_at timestamptz not null default now(),
  add column updated_by uuid null;

alter table mes.batch_material_plan
  add constraint batch_material_plan_material_fk
    foreign key (material_id) references mes.mst_material(id) on delete restrict,
  add constraint batch_material_plan_demand_site_fk
    foreign key (demand_site_id) references public.mst_sites(id) on delete restrict;
```

Constraints and policy:
- `material_id` and `demand_site_id` use ordinary ID foreign keys; command RPCs validate same-tenant ownership before writes.
- `row_version > 0`.
- Active rows have no retirement metadata. Retired rows require `retired_at` and a non-empty `retirement_reason`.
- New recipe-release and manual-plan writes must populate `material_id` and `demand_site_id`.
- Projection demand includes only `is_active = true` plan rows.
- `planned_use_at` is an operational timestamp and follows `docs/domain/date-and-time.md`; the projection business date is `(planned_use_at AT TIME ZONE 'Asia/Tokyo')::date`.
- If `planned_use_at` is null, the read model uses the linked step planned start when implemented, otherwise the batch planned start.

Enforce plan lifecycle state in the database:

```sql
alter table mes.batch_material_plan
  add constraint batch_material_plan_retirement_ck
  check (
    (
      is_active
      and retired_at is null
      and retired_by is null
      and retirement_reason is null
    )
    or
    (
      not is_active
      and retired_at is not null
      and retired_by is not null
      and nullif(btrim(retirement_reason), '') is not null
    )
  ) not valid;
```

- Install as `NOT VALID` during additive migration so existing rows are not scanned under deployment locks; PostgreSQL still enforces it for new/changed rows.
- Backfill any pre-release inconsistent lifecycle metadata, then `VALIDATE CONSTRAINT` before enabling plan editing.
- Only the plan command may set retirement fields. Reactivation is not allowed in phase 1; create a replacement plan instead.

Indexes:

```sql
create index on mes.batch_material_plan
  (tenant_id, material_id, demand_site_id, planned_use_at, batch_id)
  where is_active;

create index on mes.batch_material_actual
  (tenant_id, batch_id, material_id);
```

Automatically advance plan versions for both existing and new backend writers:

```sql
create or replace function mes.trg_batch_material_plan_increment_row_version()
returns trigger
language plpgsql
set search_path = pg_catalog, mes
as $$
begin
  new.row_version := old.row_version + 1;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_batch_material_plan_increment_row_version
  on mes.batch_material_plan;
create trigger trg_batch_material_plan_increment_row_version
before update on mes.batch_material_plan
for each row execute function mes.trg_batch_material_plan_increment_row_version();
```

Plan row-version policy:
- Every SQL update advances `row_version` exactly once, including existing recipe-release scaling or compatibility functions that do not mention the column.
- Commands never assign the new version themselves; after locking and comparing the expected version, they update business fields and let the trigger advance it.
- An update that touches multiple business fields advances once because the trigger fires once per updated row.
- Direct application-role updates remain revoked. The trigger protects legacy backend writers, not unauthorized browser writes.
- Command results return the trigger-produced version from `RETURNING row_version`.

### Durable Plan-to-Actual Link

Add an explicit relationship instead of relying on transient input or snapshot JSON:

```sql
alter table mes.batch_material_actual
  add column batch_material_plan_id uuid null,
  add column unplanned_reason text null,
  add constraint batch_material_actual_plan_fk
    foreign key (batch_material_plan_id)
    references mes.batch_material_plan(id)
    on delete restrict;

alter table mes.batch_material_actual
  add constraint batch_material_actual_plan_or_unplanned_ck
  check (
    (
      batch_material_plan_id is not null
      and nullif(btrim(unplanned_reason), '') is null
    )
    or
    (
      batch_material_plan_id is null
      and nullif(btrim(unplanned_reason), '') is not null
    )
  ) not valid;

create index on mes.batch_material_actual
  (tenant_id, batch_material_plan_id)
  where batch_material_plan_id is not null;
```

Rules:
- Every new planned material actual must populate `batch_material_plan_id`.
- A null plan ID is allowed only for an explicitly unplanned consumption row with a non-empty `unplanned_reason`; the command writes `snapshot_json.consumption_class = 'unplanned'`.
- The linked plan must belong to the same tenant, batch, and compatible step/material/UOM context. The write RPC enforces the batch/step checks that cannot be expressed by the FK alone.
- Posted consumption for remaining-demand calculation is summed by typed `batch_material_plan_id`, using only the effective `production_issue` named by the actual's durable `inventory_issue_movement_id` claim. A saved draft actual, unclaimed movement metadata, or an issue with an effective claimed reversal does not reduce demand. A correction replacement contributes through its own issue claim; an explicit no-use outcome closes demand only when the linked step reaches a terminal state.
- An inconsistent or ambiguous legacy actual-to-movement claim or zero-actual outcome makes the affected projection incomplete and blocks safe order suggestions until repaired; the read model never guesses from movement metadata or material identity alone. The explicit `consumption_outcome = 'no_use'` plus nonblank `no_use_reason` contract is defined in the workspace grand design.
- A linked plan cannot be physically deleted. It may be soft-retired after active allocations are resolved; its actual and audit history remain queryable.

Migration sequence:
1. Add nullable columns, FK, and index without changing current writers.
2. Backfill `batch_material_plan_id` from validated existing `snapshot_json.plan_id`, `snapshot_json.planned_plan_id`, or movement metadata, requiring same tenant/batch and unambiguous identity.
3. Produce counts for linked, explicitly unplanned, ambiguous, and unresolved actuals; do not guess by material when more than one candidate plan exists.
4. Update `batch_step_save_material_actuals`, backflush, manual execution, and rollback paths to write/read the typed link while preserving compatibility metadata.
5. Mark legitimate no-plan rows explicitly unplanned with an audited reason.
6. Backfill classifications, then validate `batch_material_actual_plan_or_unplanned_ck`; it requires exactly one of a plan link or non-empty unplanned reason.
7. Remove JSON fallback from projection only after unresolved legacy actual count reaches zero.

### Legacy Plan Resolution and Projection Completeness

- Backfill plan `material_id` from validated `requirement_json.material_id` or `snapshot_json.material_id`, then from an unambiguous same-tenant material code snapshot.
- Backfill `demand_site_id` from an explicit plan/step snapshot, then the canonical batch manufacturing site. Do not infer a site from arbitrary current stock.
- Record each migration result as `resolved`, `ambiguous`, or `unresolved`, with reason and source field.
- Projection may exclude an unresolved row from a material-specific numeric total because its material/site is unknown, but it must set the whole response `projection_complete = false` and return unresolved counts grouped by forecast/committed class.
- If any unresolved committed demand exists, no row may return severity `OK`; affected/unknown scope uses `data_issue`, dashboard summary shows a blocking banner, and suggested-order actions are disabled.
- Unresolved forecast demand also produces an incomplete warning but may be hidden only when the user explicitly excludes forecast; the response still reports its count.
- Phase 1 release requires all new plan writers to populate typed identity and a migration report proving zero unresolved committed demand for the tenant before the projection can be used for purchasing decisions.

### Tenant Validation Scope

- Composite `(tenant_id, id)` foreign keys are intentionally deferred and are not required for this implementation.
- New tables retain `tenant_id`, existing RLS, and ordinary ID-based foreign keys.
- Every command RPC derives tenant from server context and validates that batches, steps, plans, materials, sites, orders, lines, lots, movements, and supplier sites belong to that tenant before mutation.
- Cross-tenant references must return stable business errors from the RPC. Database-level composite enforcement may be added in a later hardening task without changing the estimating-inventory formulas or UI contract.
- UOM validation remains server-side: the UOM must be active and visible to the tenant/system scope, purchase/base UOMs must be multiplicatively compatible, and the submitted conversion snapshot must match the validated factors.

### Procurement Enums

```sql
do $$ begin
  create type mes.proc_purchase_order_status as enum (
    'draft', 'submitted', 'confirmed',
    'partially_received', 'received', 'cancelled'
  );
exception when duplicate_object then null;
end $$;

do $$ begin
  create type mes.proc_purchase_order_line_status as enum (
    'open', 'partially_received', 'received', 'cancelled'
  );
exception when duplicate_object then null;
end $$;
```

Status values are changed only through transition RPCs. Do not expose generic CRUD status updates.

### Supplier Identity Policy
- Reuse `public.mst_sites` as supplier master data.
- The stable supplier site-type definition is `registry_def.kind = 'site_type'` and `registry_def.def_key = 'supplier'` (`def_key` is lowercase to satisfy the existing registry key constraint).
- Seed one active system definition when absent. A tenant-scoped active `supplier` definition may override presentation/spec metadata, but eligibility always requires the site's exact `site_type_id` to reference a visible active `supplier` definition.
- An eligible supplier is an active `public.mst_sites` row whose `site_type_id = registry_def.def_id` for that definition and whose tenant matches the command tenant.
- Orders snapshot supplier code, name, address, and contact in header metadata so later site-master edits do not rewrite history.
- No separate supplier or supplier-material table is created in this design.
- A shared validator and every relevant command RPC enforce this rule for `supplier_site_id` and `preferred_supplier_site_id`. An ordinary inventory or customer site is not accepted merely because it belongs to the tenant.

### `mes.proc_material_replenishment_policy`

```sql
create table mes.proc_material_replenishment_policy (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  material_id uuid not null references mes.mst_material(id) on delete restrict,
  site_id uuid null references public.mst_sites(id) on delete restrict,
  base_uom_id uuid not null references public.mst_uom(id) on delete restrict,
  preferred_supplier_site_id uuid null references public.mst_sites(id) on delete restrict,
  supplier_material_code text null,
  purchase_uom_id uuid null references public.mst_uom(id) on delete restrict,
  base_qty_per_purchase_uom numeric null,
  lead_time_days integer not null default 0,
  minimum_order_qty numeric not null default 0,
  order_multiple_qty numeric not null default 0,
  default_unit_price numeric null,
  currency_code text null,
  safety_stock_qty numeric not null default 0,
  reorder_point_qty numeric not null default 0,
  target_stock_qty numeric not null default 0,
  planning_horizon_days integer not null default 90,
  active boolean not null default true,
  row_version bigint not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,
  check (safety_stock_qty >= 0),
  check (reorder_point_qty >= 0),
  check (target_stock_qty >= safety_stock_qty),
  check (planning_horizon_days between 1 and 730),
  check (lead_time_days >= 0),
  check (minimum_order_qty >= 0),
  check (order_multiple_qty >= 0),
  check (base_qty_per_purchase_uom is null or base_qty_per_purchase_uom > 0),
  check (default_unit_price is null or default_unit_price >= 0),
  check ((purchase_uom_id is null) = (base_qty_per_purchase_uom is null)),
  check ((default_unit_price is null) = (currency_code is null)),
  check (row_version > 0)
);
```

Uniqueness policy:
- At most one active tenant-wide row per `(tenant_id, material_id)` where `site_id is null`.
- At most one active site row per `(tenant_id, material_id, site_id)` where `site_id is not null`.
- Implement with partial unique indexes.
- Site policy wins; tenant-wide material policy is fallback; no policy means safety stock zero and `policy_missing = true`.
- Preferred supplier and purchase defaults are optional. If present, supplier site, purchase UOM, conversion, price, and currency are copied to the draft order line; later policy edits do not reinterpret an existing order. If purchase conversion is absent, draft prefill uses the material base UOM with factor `1`; missing currency uses the UI's `JPY` default, while missing supplier remains blank and required before save.
- Purchase UOM/conversion are a pair and price/currency are a pair in replenishment policy. Purchase-order save validates its required supplier and line snapshots independently, including the authoritative UOM-master conversion.

### `mes.proc_purchase_order`

```sql
create table mes.proc_purchase_order (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  order_no text not null,
  supplier_site_id uuid not null references public.mst_sites(id) on delete restrict,
  status mes.proc_purchase_order_status not null default 'draft',
  currency_code text not null,
  ordered_on date null,
  submitted_at timestamptz null,
  submitted_by uuid null,
  confirmed_at timestamptz null,
  confirmed_by uuid null,
  cancelled_at timestamptz null,
  cancelled_by uuid null,
  cancellation_reason text null,
  closed_at timestamptz null,
  closed_by uuid null,
  closure_reason text null,
  supplier_snapshot_json jsonb not null default '{}'::jsonb,
  note text null,
  row_version bigint not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,
  unique (tenant_id, order_no),
  check (row_version > 0),
  check (jsonb_typeof(supplier_snapshot_json) = 'object'),
  check ((status <> 'cancelled') or
         (cancelled_at is not null and nullif(btrim(cancellation_reason), '') is not null)),
  check (status not in ('received', 'cancelled') or closed_at is not null),
  check (
    (closed_at is null and closed_by is null and closure_reason is null)
    or
    (closed_at is not null and closed_by is not null and nullif(btrim(closure_reason), '') is not null)
  )
);
```

- `ordered_on` is a business date, not a timestamp.
- Money uses numeric unit prices and explicit currency; this design does not prescribe accounting rounding beyond `docs/domain/quantity-and-money.md`.
- Physical deletion is allowed only for untouched drafts with no audit/receipt linkage; otherwise cancel.

### `mes.proc_purchase_order_line`

```sql
create table mes.proc_purchase_order_line (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  purchase_order_id uuid not null references mes.proc_purchase_order(id) on delete cascade,
  line_no integer not null,
  material_id uuid not null references mes.mst_material(id) on delete restrict,
  destination_site_id uuid not null references public.mst_sites(id) on delete restrict,
  ordered_qty numeric not null,
  cancelled_qty numeric not null default 0,
  cancelled_at timestamptz null,
  cancelled_by uuid null,
  cancellation_reason text null,
  purchase_uom_id uuid not null references public.mst_uom(id) on delete restrict,
  base_uom_id uuid not null references public.mst_uom(id) on delete restrict,
  base_qty_per_purchase_uom numeric not null,
  scheduled_delivery_date date not null,
  supplier_material_code text null,
  unit_price numeric null,
  policy_snapshot_json jsonb not null default '{}'::jsonb,
  status mes.proc_purchase_order_line_status not null default 'open',
  note text null,
  row_version bigint not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,
  unique (tenant_id, purchase_order_id, line_no),
  check (line_no > 0),
  check (ordered_qty > 0),
  check (cancelled_qty >= 0 and cancelled_qty <= ordered_qty),
  check (
    (cancelled_qty = 0 and cancelled_at is null and cancelled_by is null and cancellation_reason is null)
    or
    (cancelled_qty > 0 and cancelled_at is not null and cancelled_by is not null and nullif(btrim(cancellation_reason), '') is not null)
  ),
  check (status <> 'cancelled' or cancelled_qty = ordered_qty),
  check (status <> 'received' or cancelled_qty = 0),
  check (base_qty_per_purchase_uom > 0),
  check (unit_price is null or unit_price >= 0),
  check (jsonb_typeof(policy_snapshot_json) = 'object'),
  check (row_version > 0)
);
```

Do not store an independently editable `received_qty`. The read model derives it from posted receipt movement lines. If performance later requires a stored projection, it must be backend-maintained and reconciled to movements.

Indexes:

```sql
create index on mes.proc_purchase_order
  (tenant_id, status, supplier_site_id, ordered_on);

create index on mes.proc_purchase_order_line
  (tenant_id, material_id, destination_site_id,
   scheduled_delivery_date, status);
```

Automatically advance versions for all three procurement tables:

```sql
create or replace function mes.trg_proc_increment_row_version()
returns trigger
language plpgsql
set search_path = pg_catalog, mes
as $$
begin
  new.row_version := old.row_version + 1;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_proc_replenishment_policy_row_version
  on mes.proc_material_replenishment_policy;
create trigger trg_proc_replenishment_policy_row_version
before update on mes.proc_material_replenishment_policy
for each row execute function mes.trg_proc_increment_row_version();

drop trigger if exists trg_proc_purchase_order_row_version
  on mes.proc_purchase_order;
create trigger trg_proc_purchase_order_row_version
before update on mes.proc_purchase_order
for each row execute function mes.trg_proc_increment_row_version();

drop trigger if exists trg_proc_purchase_order_line_row_version
  on mes.proc_purchase_order_line;
create trigger trg_proc_purchase_order_line_row_version
before update on mes.proc_purchase_order_line
for each row execute function mes.trg_proc_increment_row_version();
```

- Migration files use `DROP TRIGGER IF EXISTS` before each `CREATE TRIGGER` so deployment is idempotent.
- Commands lock rows and compare expected versions before updating business fields; they never assign the resulting version directly.
- Each updated row advances exactly once per SQL update. Command results use `RETURNING row_version`.
- All procurement read/detail APIs return header, line, and policy row versions required by their corresponding commands.

### Procurement RLS and Grants

Apply the same explicit read-only application policy to all three tables:

```sql
alter table mes.proc_material_replenishment_policy enable row level security;
alter table mes.proc_material_replenishment_policy force row level security;
drop policy if exists proc_replenishment_policy_select on mes.proc_material_replenishment_policy;
create policy proc_replenishment_policy_select
on mes.proc_material_replenishment_policy
for select to authenticated
using (tenant_id = public.app_current_tenant_id());

alter table mes.proc_purchase_order enable row level security;
alter table mes.proc_purchase_order force row level security;
drop policy if exists proc_purchase_order_select on mes.proc_purchase_order;
create policy proc_purchase_order_select
on mes.proc_purchase_order
for select to authenticated
using (tenant_id = public.app_current_tenant_id());

alter table mes.proc_purchase_order_line enable row level security;
alter table mes.proc_purchase_order_line force row level security;
drop policy if exists proc_purchase_order_line_select on mes.proc_purchase_order_line;
create policy proc_purchase_order_line_select
on mes.proc_purchase_order_line
for select to authenticated
using (tenant_id = public.app_current_tenant_id());

revoke all on mes.proc_material_replenishment_policy from public, anon, authenticated;
revoke all on mes.proc_purchase_order from public, anon, authenticated;
revoke all on mes.proc_purchase_order_line from public, anon, authenticated;

grant select on mes.proc_material_replenishment_policy to authenticated;
grant select on mes.proc_purchase_order to authenticated;
grant select on mes.proc_purchase_order_line to authenticated;

grant all on mes.proc_material_replenishment_policy to service_role;
grant all on mes.proc_purchase_order to service_role;
grant all on mes.proc_purchase_order_line to service_role;
```

Write policy:
- No authenticated insert/update/delete policy is created. Browser mutations must use approved `public` command RPCs.
- Procurement command RPCs are `SECURITY DEFINER`, derive tenant through `public._assert_tenant()`, validate role/ownership, and use an explicit fixed `search_path = pg_catalog, public, mes, audit_internal`.
- Function ownership must be a deployment role allowed to perform the writes under forced RLS, such as the established backend owner/BYPASSRLS role; authenticated callers receive only execute grants on approved commands.
- Revoke function execution from `public` and `anon`; grant only to `authenticated` and `service_role` as appropriate.
- Service-role access does not remove tenant predicates inside commands; it supports deployment, maintenance, and controlled backend operations.

### Order Quantity Reconciliation and Closure

For each order line, `received_base_qty` is movement-derived and `cancelled_base_qty` is `cancelled_qty * base_qty_per_purchase_uom`:

```text
ordered_base_qty = ordered_qty * base_qty_per_purchase_uom
open_base_qty = ordered_base_qty - effective_received_base_qty - cancelled_base_qty
```

Rules:
- Commands reject any transition that would make open quantity negative; this validation is performed against locked, recomputed movement totals in the same transaction.
- Phase 1 cancellation applies only to the unreceived remainder. It sets `cancelled_qty`, actor, timestamp, and reason atomically and changes the line to `cancelled` when nothing was received or leaves it `partially_received` when a receipt exists.
- `cancelled_qty` is expressed in the immutable order-line purchase UOM and is never independently edited after closure.
- A header is open while at least one non-cancelled line has positive open quantity.
- When every line has zero open quantity, the command sets `closed_at`, `closed_by`, and `closure_reason`. Fully received orders retain status `received`; partially received orders with cancelled remainder retain status `partially_received` plus `closed_at`.
- Closed orders reject receipt and ordinary edit commands. Reopening requires a separately specified audited workflow and is not supported in phase 1.
- Expected incoming includes only positive open quantity on eligible confirmed/partially received headers that are not closed.

### Receipt Linkage

Add a nullable typed column to the authoritative inventory movement line:

```sql
alter table public.inv_movement_lines
  add column purchase_order_line_id uuid null
    references mes.proc_purchase_order_line(id) on delete restrict;
```

- New procurement receipts must populate this column. One order line may link to many posted movement lines/lots across partial receipts.
- Procurement receiving extends the existing `public.raw_material_receipt_save`, `raw_material_receipt_post`, and purchase `inv_doc_type` behavior through new additive PO-aware wrapper commands; it must not change current function signatures or reinterpret existing non-PO purchase receipts.
- The receipt header uses `doc_type = 'purchase'`, the order's `supplier_site_id` as `src_site_id`, the order-line destination as `dest_site_id`, supplier/order references in `external_ref`/metadata, and an actual JST `movement_at` timestamp. This preserves compatibility with the existing raw-material receipt UI/read model, which resolves supplier from `src_site_id`.
- One posted receipt movement contains lines for exactly one destination site because `inv_movements` has one `dest_site_id`. A purchase order may contain several destinations, but the UI and command group them into separate receipt submissions/movements.
- Each line carries material, positive receipt quantity, purchase/base UOM context, durable `purchase_order_line_id`, canonical `lot_id` after post, and metadata containing the immutable order-line conversion snapshot.
- The post command creates one destination lot per submitted receipt-lot entry or resolves an explicitly selected compatible existing lot according to current raw-material receipt rules. It saves expiry and type-driven attributes through the established lot-attribute path.
- Lot number uniqueness, material/site/UOM compatibility, inventory-counting site, chronology, and no-over-receipt checks are server-authoritative.
- Add an index on `(tenant_id, purchase_order_line_id)` where non-null.
- Received quantity is the base-UOM sum of effective posted purchase receipt lines minus effective posted compensating reversal lines for that purchase-order line.
- Open quantity is `ordered_base_qty - effective_received_base_qty - cancelled_base_qty`. Phase 1 rejects any post, cancellation, or reversal that would make it negative; reconciliation errors are surfaced and never hidden by clamping to zero.

### Receipt Posting and Reversal Commands

Add durable movement-to-reversal linkage. This avoids interpreting free-form metadata when calculating received quantity:

```sql
alter table public.inv_movements
  add column reversal_of_movement_id uuid null
    references public.inv_movements(id) on delete restrict;

create unique index inv_movements_one_reversal_per_original_uq
  on public.inv_movements (tenant_id, reversal_of_movement_id)
  where reversal_of_movement_id is not null;
```

- The reversal RPC validates that original and reversal movements share the current tenant before insert.
- PO receipt reversal movements populate `reversal_of_movement_id`; the original receipt stores the reverse movement ID in stable metadata for compatibility/navigation.
- The unique index permits at most one compensating reversal for an original movement. Retry idempotency returns that existing reversal.

Additive commands:

```sql
public.purchase_order_receipt_preview(p_order_id uuid, p_doc jsonb) returns jsonb
public.purchase_order_receipt_post(p_order_id uuid, p_doc jsonb) returns jsonb
public.purchase_order_receipt_reverse(
  p_movement_id uuid,
  p_reason text,
  p_request_key text
) returns jsonb
```

Posting transaction:
1. Assert tenant and receiver permission; require request key and expected order/line row versions.
2. Lock order, selected lines ordered by ID, referenced lots ordered by ID, then inventory rows using the existing lock order.
3. Require `closed_at is null`, header status `confirmed` or `partially_received`, line status `open` or `partially_received`, and one common `destination_site_id` across every submitted line; reject a mixed-destination payload before any mutation.
4. Recalculate posted received/open quantity from movements inside the transaction; never trust client open quantity.
5. Validate destination, material, UOM conversion snapshot, lot/expiry attributes, receipt chronology, and positive quantities not above open quantity.
6. Create and post one `purchase` movement using the existing raw-material receipt internals, populate typed PO-line linkage and canonical lot IDs, and refresh affected inventory projections.
7. Derive line/header receipt statuses from movement totals, increment row versions, and write command audit.
8. Return movement/document IDs, lot IDs, received/open quantities, statuses, affected material/site keys, and the idempotent request result.

Reversal policy:
- A posted PO receipt is never physically deleted and must not use the draft-only `raw_material_receipt_delete` path.
- Reversal requires a non-empty reason, stable request key, receiver/admin permission, and locks the original movement, order lines, lots, and inventory rows.
- Reject reversal when any received lot quantity has been consumed, transferred, split, transformed, allocated, or otherwise lacks enough reversible balance. A future downstream rollback design is separate.
- Create a posted compensating `adjustment` movement that removes the exact original quantities from the same lots/sites/UOMs. Its metadata identifies `reversal_of_movement_id`, original purchase order/line IDs, reason, actor, and request key.
- Mark the original purchase movement `status = 'void'` only in the same transaction and only after the posted reversal row has the durable link. A void original with no valid posted reversal is not considered a completed reversal and is surfaced as a reconciliation error.
- Restore order-line/header status and closure fields from recomputed effective received/cancelled/open quantities; a previously received order may return to `partially_received` or `confirmed` only when the reversal leaves positive uncancelled open quantity and clears the prior receipt-derived closure atomically.
- Refresh lot and `inv_inventory` projections in the same transaction and return affected projection keys.
- Repeating the same reversal request key returns the original result. Reversing an already reversed movement with a different key returns a business error.

Ledger-effective received-quantity formula:

```text
effective_received_qty(order_line)
  = sum(original_purchase_receipt_base_qty)
  + sum(compensating_reversal_signed_base_qty)
```

Inclusion and sign rules:
- An original `purchase` receipt contributes positive quantity when it is `posted`.
- An original receipt marked `void` still contributes its original positive quantity only when exactly one linked reversal movement exists and that reversal is `posted`. This preserves the repository's original-plus-inverse reversal ledger semantics.
- The linked compensating reversal contributes the exact same quantity with a negative sign, even though the stored movement-line `qty` remains positive under the existing schema. Direction/sign is derived from reversal role and source/destination semantics, never from a negative stored `qty`.
- A plain void receipt without a valid posted linked reversal contributes zero and produces a reconciliation warning; commands must not create this state.
- A draft/open or void reversal contributes zero and causes the original/reversal pair to be incomplete; reversal posting and original voiding must therefore commit atomically.
- For a complete reversal pair, `+original - reversal = 0`. The query must not exclude the void original and then subtract the reversal, which would create a false negative received quantity.
- `open_qty = ordered_base_qty - effective_received_qty - cancelled_base_qty`; commands must reject a negative result rather than clamp it. Effective received quantity must never be negative; either negative result is a blocking reconciliation error.

Deployment order:
1. Create the two `mes.proc_*` enums and three `mes.proc_*` tables with ordinary foreign keys, tenant columns, and RLS; do not create a new PostgreSQL schema.
2. Add `purchase_order_line_id` to movement lines in a later migration after the referenced table exists, initially nullable and `NOT VALID` where deployment safety requires it.
3. Add the partial lookup index concurrently where supported.
4. Deploy PO-aware read models and preview command.
5. Deploy post/reverse commands and contract tests.
6. Enable purchasing UI only after posting, reversal, reconciliation, and idempotency tests pass.

### Audit and Idempotency Tables

Do not add a fourth procurement table. Reuse:
- `public.audit_logs` / `audit_internal.record_business_event` for immutable business audit;
- existing `audit_internal.equipment_command_receipt` as the durable generic command-receipt store, using procurement-specific `command_code` values despite its legacy table name.

The command receipt stores tenant, command code, request key, payload hash, result JSON, actor, entity ID, and the existing unique `(tenant_id, command_code, request_key)`. Procurement result JSON includes expected/resulting row versions and relevant before/after summaries.

Every receipt command requires a client-generated request key stable across retries. Repeating the same key with the same payload returns the first result; a different payload with the same key is rejected.

### RLS and Grants
- Enable RLS on all `proc` tables.
- Read policy requires current tenant membership.
- Do not grant direct mutation privileges to `authenticated`; mutations use `SECURITY DEFINER` RPCs with fixed `search_path` and server-side tenant/role assertions.
- Supplier-site maintenance continues through the existing site master permissions; replenishment-policy maintenance requires planner/admin permission.
- Draft order editing requires purchaser permission.
- Submit/confirm/cancel requires purchaser approver permission according to tenant policy.
- Receipt requires inventory receiver permission.

## Concrete RPC Contracts

### Projection Summary

```sql
public.raw_material_supply_projection_get(p_filter jsonb) returns jsonb
```

Required input:

```json
{
  "as_of_date": "2026-07-14",
  "horizon_end_date": "2026-10-12",
  "site_id": null,
  "material_id": null,
  "material_type_id": null,
  "include_forecast": true,
  "include_submitted_supply": false,
  "shortage_only": false,
  "page": 1,
  "page_size": 50,
  "sort": "first_shortage_date"
}
```

Rules:
- `as_of_date` defaults to and, in phase 1, must equal the current JST business date derived server-side. A different past or future value returns a stable validation error and no projection rows.
- Historical as-of support is deferred until a separate design reconstructs the opening balance from effective movements at the requested JST date; the current on-hand balance must never be presented as a historical opening balance.
- Horizon is at most 730 days; page size is 1–200.
- The function derives tenant and never accepts `tenant_id`.
- Unknown keys are rejected for command APIs; read filters may ignore only explicitly documented forward-compatible keys.
- Return one consistent `calculated_at` and `as_of_date` for the entire payload.

Required output envelope:

```json
{
  "calculated_at": "2026-07-14T03:00:00Z",
  "as_of_date": "2026-07-14",
  "horizon_end_date": "2026-10-12",
  "projection_complete": false,
  "suggestions_enabled": false,
  "unresolved_demand": {
    "committed_count": 2,
    "forecast_count": 1,
    "total_count": 3
  },
  "total": 1,
  "rows": [{
    "material_id": "uuid",
    "site_id": "uuid",
    "base_uom_id": "uuid",
    "on_hand_qty": "1000.000000",
    "committed_demand_qty": "900.000000",
    "forecast_demand_qty": "100.000000",
    "confirmed_incoming_qty": "400.000000",
    "ending_projected_qty": "500.000000",
    "minimum_projected_qty": "100.000000",
    "safety_stock_qty": "200.000000",
    "first_shortage_date": "2026-08-01",
    "suggested_order_qty": "100.000000",
    "severity": "below_safety_stock",
    "policy_missing": false,
    "warnings": []
  }]
}
```

Quantities are JSON strings to prevent JavaScript floating-point corruption.

Completeness response policy:
- `projection_complete` is true only when every demand row included by the scenario can be assigned to a typed material, site, date, and compatible base UOM and every counted incoming row is similarly resolvable.
- `unresolved_demand` is always present, including zero counts, so clients do not infer completeness from missing fields.
- `suggestions_enabled` is false whenever unresolved committed demand exists or another blocking data-quality condition makes the shortage result unsafe.
- When `projection_complete = false`, the response includes top-level warning/error objects with repair references where available; individual rows may still be shown but cannot report `severity = 'OK'` when unresolved committed demand could affect them.
- Timeline responses return the same completeness fields for their scoped material/site and identify any excluded event source IDs.

### Projection Timeline

```sql
public.raw_material_supply_timeline_get(
  p_material_id uuid,
  p_filter jsonb
) returns jsonb
```

- Requires `site_id`. Phase 1 does not expose an aggregate-sites mode because a tenant-wide sum can hide a site shortage.
- Returns opening balance then ordered events.
- Every event includes `event_key`, `event_date`, `event_type`, `source_id`, `reference_no`, `qty_delta`, `running_qty`, status/class, and navigation target.
- Summary values in the timeline response must equal the corresponding summary RPC row for the same snapshot/filter semantics.

### Batch Material Plan Save

```sql
public.batch_material_plan_save_command(
  p_batch_id uuid,
  p_doc jsonb
) returns jsonb
```

Request contains:
- required batch `expected_row_version` matching `public.mes_batches.row_version`;
- request key and required reason when editing after release/execution;
- complete desired plan-line set, each with plan ID or client line key, expected row version, material, site, quantity, UOM, planned-use timestamp, step, and role.

Transaction policy:
1. Assert tenant and batch-edit permission.
2. Lock batch, then existing plan rows ordered by ID.
3. Recheck the batch expected version, each affected plan expected version, and batch lifecycle policy. Any mismatch returns a conflict without partial mutation.
4. Resolve/validate material, site, UOM conversion, step ownership, and planned-use chronology.
5. Reject plan quantity below posted linked consumption.
6. Insert/update/delete only unconsumed plan rows; consumed rows are revised with audit rather than physically erased.
7. Increment versions and write audit.
8. Return affected material/site keys and before/after shortage summaries from one transaction snapshot where practical.

### Version-Aware Batch Delete and Cancellation

Keep these existing production signatures and behavior unchanged during migration:

```sql
public.batch_archive_or_delete(uuid, text)
public.batch_delete_rollback_preview(uuid)
public.batch_delete_rollback_execute(uuid, text, text)
```

Add new wrapper/command functions, each starting at stored-function version `1`:

```sql
public.batch_archive_or_delete_v2(
  p_batch_id uuid,
  p_reason text,
  p_expected_row_version bigint
) returns jsonb

public.batch_delete_rollback_preview_v2(
  p_batch_id uuid
) returns jsonb

public.batch_delete_rollback_execute_v2(
  p_batch_id uuid,
  p_reason text,
  p_expected_plan_hash text,
  p_expected_row_version bigint
) returns jsonb
```

Contract:
- Preview v2 locks/reads the tenant batch consistently, calculates the existing rollback plan through the shared internal planner, and returns `batch_row_version` alongside `plan_hash`.
- Physical-delete v2 requires a positive expected version, locks the batch, compares it, rechecks all no-history criteria including equipment-material allocations, and performs the physical delete in the same transaction.
- Cancellation execute v2 requires both expected values, locks the batch, compares `row_version`, recomputes the rollback plan/hash, and mutates only when both still match.
- A row-version mismatch returns `{ "action": "conflict", "reason": "batch_row_version_changed", "current_row_version": ... }` with no mutation.
- A plan-hash mismatch returns the existing `plan_changed` behavior with no mutation.
- The wrappers must not call an existing function in a way that releases the batch lock or creates a check-then-act gap. Shared internal helpers may be extracted additively; existing public signatures and results remain compatible.
- Successful archive/cancellation updates fire the batch version trigger. The result returns the final row version for archived rows; physical deletion returns the matched pre-delete version for audit.
- New UI uses only v2. Existing UI may remain on old functions during rollout, but release of estimating-inventory editing requires Batch List/Edit delete flows to migrate to v2.
- After all clients migrate, old execute functions remain compatibility entry points until a separately approved deprecation; they are not silently changed to require new arguments.

### Purchase Commands

```sql
public.purchase_order_save_command(p_order_id uuid, p_doc jsonb) returns jsonb
public.purchase_order_transition_command(p_order_id uuid, p_doc jsonb) returns jsonb
public.purchase_order_receipt_preview(p_order_id uuid, p_doc jsonb) returns jsonb
public.purchase_order_receipt_post(p_order_id uuid, p_doc jsonb) returns jsonb
public.purchase_order_receipt_reverse(p_movement_id uuid, p_reason text, p_request_key text) returns jsonb
```

- Save is allowed only in `draft` or, by explicit policy, returned-to-draft state if later introduced.
- Transition request contains `expected_row_version`, `transition`, request key, and reason when required.
- Receipt request contains order/line versions, receipt date/time, destination site, received quantities, lot attributes, and request key.
- Receipt locks order, lines ordered by ID, then lots/inventory rows in the existing deterministic lock order.
- Receipt posts movement, links lines, derives line/order statuses, writes audit, and returns new on-hand/open quantities atomically.

## Concrete Workflow Policy

### Roles
- `Planner`: views projection, maintains replenishment policy, creates/edits eligible batch plans, creates draft purchase suggestions.
- `Purchaser`: edits draft orders and submits them.
- `Purchasing Approver`: confirms or cancels submitted/confirmed orders.
- `Receiver`: posts partial/full receipts but cannot change commercial terms.
- `Tenant Admin`: may perform all tenant workflows and controlled batch cancellation.
- One user may hold multiple roles; backend authorization remains authoritative.

### Batch-to-Demand Workflow
1. Planner creates a batch from an approved recipe.
2. Release RPC writes typed material-plan rows in the same transaction.
3. New batch demand appears as forecast or committed according to the server status map.
4. Planner reviews the batch impact panel before changing material, quantity, site, or date.
5. Save command returns affected projections; UI refreshes only those material/site keys plus dashboard totals.
6. If the change creates or worsens a shortage, save succeeds when business rules permit but returns a warning requiring acknowledgement; policy may later make selected materials blocking.
7. Actual posted consumption decreases on-hand and linked remaining demand atomically in the resulting projection.

### Batch Delete/Cancel Workflow
1. User selects Delete/Cancel from Batch Edit or Batch List.
2. UI requests the existing deletion/cancellation preview plus an estimating-inventory impact preview.
3. Confirmation separates:
   - future demand that will be removed;
   - posted material consumption that will remain;
   - posted inventory that will be reversed;
   - new shortages that may appear for other reasons, if any.
4. No-history delete calls `batch_archive_or_delete`; cascade deletes plan rows.
5. History-bearing cancellation calls the plan-hash controlled cancellation command.
6. After commit, UI invalidates batch, projection summary, and affected material timelines.
7. If plan hash or row version changed, confirmation closes without mutation and reloads a new preview.

### Shortage-to-Order Workflow
1. Planner opens a shortage row and reviews the dated event timeline.
2. `Create draft order` uses the calculated quantity, destination site, delivery date before first shortage, and any available preferred-supplier/purchasing defaults.
3. If supplier/UOM/policy defaults are incomplete, open a guided form with a review warning. Keep supplier blank, use base UOM/factor `1` only when conversion is missing, and show the `JPY` currency fallback for review before save.
4. Draft creation never counts as expected incoming.
5. Purchaser may combine compatible suggestions for the same supplier/currency into one order with separate lines.
6. Submission freezes material, quantity, UOM-conversion snapshot, site, price, and delivery date from ordinary edits.
7. Confirmation makes open line quantity count in the conservative projection.

### Receipt Workflow
1. Receiver opens a confirmed or partially received order.
2. UI groups receivable lines by destination site. The receiver handles one destination group per submission; quantities default to open quantity but permit a positive partial amount.
3. Receiver enters actual JST receipt timestamp, destination site if policy permits, lot number/expiry/attributes, and note.
4. Preview validates line open quantity, UOM conversion, site, duplicate lot policy, and chronology.
5. Confirm posts exactly one destination-scoped receipt movement using the stable request key. Other destination groups remain available for separate receipt submissions.
6. On commit, physical on-hand rises and expected incoming falls by the same base quantity.
7. Lines become partially received or received; header status is derived from all non-cancelled lines.
8. Over-receipt is rejected in phase 1. A later tolerance policy requires a separate specification.

### Purchase Order Transition Matrix

| From | Action | To | Required policy |
|---|---|---|---|
| draft | submit | submitted | At least one valid line; active supplier; all dates/UOMs valid |
| submitted | confirm | confirmed | Approver permission; reason/note optional |
| submitted | return | draft | Purchaser policy; required reason and audit |
| submitted | cancel | cancelled | Required reason; no receipts |
| confirmed | receive partially | partially_received | Receiver permission; posted receipt |
| confirmed | receive fully | received | All open quantities received |
| confirmed | cancel remainder | cancelled or partially_received + closed | Required reason; store cancelled remainder; preserve receipts; set closure fields |
| partially_received | receive remainder | received | All remaining quantities received |
| partially_received | cancel remainder | partially_received + closed | Store cancelled remainder, close order, preserve posted receipts; required reason |

The final receipt status for partial-receipt cancellation remains `partially_received`, while non-null `closed_at` is the durable terminal marker. UI displays `Partially received / closed`; receipt actions are disabled.

## Concrete UI/UX Design Policy

This section defines the target-state UX. The delivered phase-1 subset is authoritative in `docs/UI/material-planning.md` and `docs/UI/purchase-orders.md`: responsive paged planning rows, event table, per-row policy edit/draft creation, status/supplier order filters, draft editing, transitions, and destination-scoped receipts. Batch impact previews, charts/deep links, bulk order grouping, expanded order filters/late comparisons, skeleton/stale compare states, and dedicated reversal UI remain sequenced follow-ups; they are not claims about the current source.

### Navigation and Information Architecture
- Under `Inventory Management`, add `Material Planning` next to `Raw Material Inventory`.
- Under a new or existing `Purchasing` group, add `Purchase Orders` and `Replenishment Policies` according to permission. Supplier maintenance links to the existing Site Master filtered to supplier-type sites.
- Never merge physical and projected quantities into one unlabeled `Inventory` column.
- Preserve the current physical inventory page and link between it and the planning detail for the same material/site.

### Material Planning List Page

Desktop layout:
- Header: page title, `calculated_at`, refresh, horizon selector, and `Create purchase order` when rows are selected.
- Filter bar: site, material type, material keyword, horizon end, shortage only, include forecast, optional optimistic supply scenario.
- Summary strip: materials in shortage, below safety stock, total suggested lines, and data issues.
- Main PrimeVue `DataTable`, server-paginated and URL-query synchronized.

Required columns in default order:
1. severity/status;
2. material code/name;
3. site;
4. on hand;
5. committed demand;
6. expected incoming;
7. minimum projected;
8. safety stock;
9. first shortage date;
10. suggested order;
11. open order state;
12. actions.

Column policy:
- Forecast demand and ending projected quantity are available through column chooser and material detail; show forecast by default when the filter is active.
- Quantity cells always show value plus UOM and use locale formatting without converting through binary float.
- Negative values include a minus sign, semantic label, and icon; color is supplemental.
- First shortage date sorts null last.
- Sticky material and action columns are preferred on wide screens.

Row actions:
- `View timeline` is primary.
- `Create draft order` is enabled only when the projection permits suggestions, the suggested base quantity is positive, the base UOM exists, and the user has permission. Missing optional replenishment-policy defaults do not disable the action.
- `View open orders` appears when related orders exist.
- `Edit policy` appears for planner/admin roles.

Selection/bulk behavior:
- Bulk order creation allows only rows compatible by supplier and currency; otherwise group them into separate draft orders and show the grouping preview.
- Never silently merge duplicate material/site lines; show consolidation and source-shortage references.

### Responsive Policy
- At widths below the table breakpoint, replace the wide grid with material cards showing severity, on hand, minimum projected, shortage date, and primary action.
- Filters open in a full-height drawer and active filters remain visible as removable chips.
- Timeline event table may stack reference/status above quantity/running balance, but must remain accessible without the chart.

### Timeline Detail
- Route or drawer must be deep-linkable using material, site, as-of date, horizon, and scenario query parameters.
- Top cards: on hand, committed/forecast demand, confirmed incoming, minimum projected, safety stock, suggestion.
- Chart: step-line running balance; safety-stock line; demand markers; incoming markers; red interval below zero and amber interval below safety stock.
- Table beneath the chart is authoritative/accessibility equivalent and cannot be omitted.
- Clicking a batch/order reference opens the existing batch or order page in the same application context.
- Event rows use signed deltas: demand negative, receipt positive.
- Data issues appear above the chart and identify the exact unresolved plan/order row with a repair link when permitted.

### Batch Impact Panel
- Batch create/edit shows an `Inventory impact` panel after material plans are valid.
- Each material row shows current projected minimum, proposed delta, resulting minimum, and first-shortage-date change.
- Debounce preview requests by approximately 300–500 ms and cancel superseded requests.
- Preview is advisory; save RPC revalidates authoritative state.
- Worsened shortages require an explicit acknowledgement checkbox before save, but acknowledgement never bypasses hard validation.
- Delete/cancel confirmation must avoid saying inventory will return unless rollback preview proves that physical movements will be reversed.

### Purchase Order List and Detail
- List filters: order number, supplier, status, order-date range, delivery-date range, late only, material.
- Default sort: actionable status then nearest scheduled delivery.
- Detail header shows order number, supplier, status badge, row version conflict banner, ordered date, currency, and actions allowed from the transition matrix.
- Line grid shows ordered, received, open, UOM, destination, scheduled date, price, and shortage timing comparison.
- Delivery after first shortage displays `Arrives N days late for projected need`.
- Submitted/confirmed commercial fields are read-only; use explicit return-to-draft or amendment workflow rather than hidden edits.

### Receipt UX
- Receipt is a dedicated modal/page with one row per receivable line.
- Default receipt quantity is open quantity; clearing a row means not receiving that line now.
- Validate quantity inline and again on preview/submit.
- Show purchase UOM and base-UOM equivalent together.
- Request key is created when the form starts and retained through retries; generate a new key only after success or deliberate reset.
- While submitting, disable repeated confirmation. On timeout, retain the request key; retrying unchanged content replays the durable command result. Editing content creates a new key.
- Success page shows receipt movement/document number, received lots, remaining open quantities, and updated projection link.

### Loading, Empty, Error, and Stale States
- Initial load uses skeleton rows; filter changes retain the prior table with an updating indicator to reduce visual jump.
- No inventory/material data: explain that physical inventory and material plans are required and link to relevant pages.
- No shortages: show `No projected shortages in this horizon`, retain filters, and allow viewing all materials.
- Data issue rows are never hidden by shortage-only filtering unless the user explicitly hides errors.
- Row-version conflict: preserve the user's unsaved form, show changed server fields, and offer reload/compare; do not overwrite automatically.
- Projection failure: show retry and correlation/error code; do not display old numbers as current without a prominent stale badge.
- If cached reads are ever introduced, show `Last calculated` and disable consequential order suggestions when freshness exceeds the approved threshold.

### Accessibility and Localization
- All controls have labels; badges/icons have textual equivalents.
- Table and chart information is keyboard reachable.
- Focus returns to the triggering row after closing drawers/modals.
- Confirmation dialogs focus the least destructive action initially.
- Dates display in the user's locale but calculations and API values follow the JST business-date policy.
- Japanese and English copy must distinguish `実在庫`/`On hand` from `予測在庫`/`Projected available`.

### Permissions in UI
- Hide navigation that the user cannot access, but backend authorization remains mandatory.
- Users with read-only access may view projections and timelines but cannot see enabled mutation controls.
- Disabled actions should explain missing data or lifecycle restrictions; actions forbidden solely by permission should normally be hidden.
- Tenant-admin destructive actions require the existing controlled preview/confirmation flow and a reason.

### Refresh and Client Cache Policy
- Projection query keys include tenant context, as-of date, horizon, site, material/type, and scenario flags.
- Batch create/edit/status/cancel/delete invalidates affected material/site summary rows and timelines after successful commit.
- Purchase confirm/cancel/reschedule and receipt/reversal do the same.
- Do not optimistically change authoritative quantity totals. Show pending operation state, then use the RPC result/refetch.
- Route changes and browser back/forward restore filters from URL parameters.

## Performance and Indexing
- Start with derived reads and measure with realistic tenant volumes.
- Candidate indexes:
  - `mes.batch_material_plan (tenant_id, material_id, batch_id)`; add `material_id` to the plan model if not already durable there.
  - `public.mes_batches (tenant_id, status, planned_start)` with cancellation/archive predicates as supported.
  - linked material actual/receipt movement indexes by plan/order-line identity.
  - purchase-order line `(tenant_id, material_id, scheduled_delivery_date, status)`.
  - replenishment policy `(tenant_id, material_id, site_id)`.
- Avoid indexing JSON-only material identity for the final design; promote frequently joined identities to typed columns.
- Pagination applies to summary rows; timeline calls are material/site scoped.

## Failure and Edge Cases
- Batch quantity reduced below consumed quantity: reject and show consumed quantity.
- Batch deleted while another user edits it: row lock/version check causes one operation to fail cleanly.
- Batch cancellation fails/rolls back: demand remains eligible because no cancellation commit occurred.
- Purchase order cancelled: remaining expected incoming disappears after commit; received physical stock remains.
- Partial receipt: received portion moves into on-hand and is removed from expected incoming atomically.
- Late order: keep its scheduled event, mark late, and expose any shortage before arrival.
- Material substituted during execution: reduce the linked original plan only according to explicit substitution rules; record variance for both materials.
- Site changed: move the demand event between site projections; do not assume tenant-wide stock can satisfy it without a transfer policy.
- UOM conversion changes: effective-dated/immutable conversion policy is preferred; historical receipt and demand snapshots must remain reproducible.
- Negative on-hand mismatch: show reconciliation warning; do not hide it by clamping the opening balance.

## Implementation Phases

### Phase 1: Read-Only Planning
- Finalize status/date/availability policies.
- Add typed material/date/site linkage where missing.
- Implement server projection summary and timeline.
- Add planning dashboard and batch-impact links.
- No purchasing writes; incoming may initially be zero.

### Phase 2: Replenishment and Purchasing
- Add only replenishment-policy, purchase-order, and purchase-order-line tables; reuse supplier-type sites and existing audit/command-receipt infrastructure.
- Add transactional order commands and conservative expected incoming.
- Add shortage-to-draft-order workflow.

### Phase 3: Receiving
- Link purchase-order lines to posted receipt movements.
- Add partial receipt, status derivation, idempotency, and order reconciliation.

### Phase 4: Optimization and Alerts
- Add notification rules, expedite/late alerts, scenario comparison, and measured caching if required.
- Consider lot allocations and substitution only as separately specified features.

## Validation Plan

### Formula Tests
- On hand only.
- Multiple demand events across dates.
- Incoming before and after shortage.
- Same-day demand-before-receipt ordering.
- Safety-stock and negative-stock shortage calculations.
- UOM conversion and missing-conversion error.

### Batch Lifecycle Contract Tests
- Batch creation adds plan demand only after commit.
- Quantity increase/decrease changes projection exactly once.
- Material change removes old-material demand and adds new-material demand atomically.
- Site/date/UOM edits move or convert the event correctly.
- Forecast-to-committed transition reclassifies without double counting.
- Completing a step releases only that step's unconsumed future demand while preserving posted physical consumption.
- Skipping/cancelling a step releases its linked demand; putting it on hold does not.
- A completed-step material correction changes effective on-hand/actual history without reintroducing future plan demand.
- No-history physical delete cascade-removes demand.
- Any terminal allocation routes physical delete to controlled cancellation; an active allocation blocks cancellation and material-plan retirement with a stable business error.
- A referenced plan is soft-retired rather than deleted and disappears from future demand without losing actual/allocation history.
- History-bearing cancellation excludes remaining demand while preserving/reversing on-hand solely through posted movements.
- Failed deletion/cancellation leaves projection unchanged.
- Concurrent edit/delete and stale row-version cases fail safely.
- Every batch update path increments `mes_batches.row_version` exactly once per updated row, including legacy backend functions that do not mention the column.
- Every plan update path increments `batch_material_plan.row_version` exactly once per updated row, including recipe scaling/compatibility writers that do not mention the column.
- A material-plan save fails without mutation when only batch date/site/status changed after preview, even when plan-row versions are unchanged.
- V2 physical delete and cancellation execute reject a stale batch row version independently of the plan-hash check; existing signatures retain their current contracts during migration.
- Active plan rows reject retirement metadata; retired rows require actor, timestamp, and reason; reactivation is rejected.
- Material actual rows reject both plan-plus-unplanned-reason and neither-plan-nor-reason states.
- Cross-tenant batch, step, material, site, plan, supplier-site, order, order-line, receipt, and reversal requests fail through server-side RPC ownership validation.
- System-scope UOMs remain usable, tenant UOMs are limited to their owner tenant, and incompatible conversion dimensions/base codes are rejected by command validation.

### Purchasing Contract Tests
- Draft/submitted orders do not enter the conservative incoming total.
- Confirmed order enters incoming on its scheduled date.
- Partial receipt atomically increases on-hand and decreases expected incoming by the same base quantity.
- Full receipt removes incoming and closes the line/order.
- Cancellation removes only unreceived incoming.
- Duplicate receipt request key does not duplicate inventory.
- Receipt lines link typed purchase-order lines and reconcile ordered = received + cancelled + open quantities in base UOM.
- Receipt reversal posts one compensation, restores on-hand and expected incoming/status exactly once, and is idempotent by request key.
- Received-quantity reconciliation proves `+10 posted = 10`, `+10 original paired with -10 posted reversal = 0`, and never produces `-10` by excluding the void original twice.
- Receipt reversal is blocked when downstream lot use prevents exact safe reversal.
- Unresolved committed plan demand sets `projection_complete = false`, prevents `OK` severity, and disables suggestions.
- Replenishment-policy, purchase-order, and purchase-order-line updates each advance their row version exactly once; stale expected versions fail without mutation.
- Order-line reconciliation proves `ordered = effective received + cancelled + open` in base UOM for open, partially received, received, cancelled, and partially received/closed cases.
- Cancelling an unreceived remainder sets line cancellation audit fields and header closure fields atomically; closed orders reject further receipts.
- Phase 1 accepts omitted/current-JST `as_of_date` and rejects past or future dates without returning projection rows.
- Replenishment policy rejects purchase UOM without conversion, conversion without purchase UOM, price without currency, and currency without price.
- Authenticated users can select only their tenant's procurement rows and cannot directly insert/update/delete any procurement table; approved RPCs remain executable.
- Supplier selection accepts only an active same-tenant site linked to an active visible `registry_def(kind='site_type', def_key='supplier')` definition.
- Receipt preview/post rejects mixed destination sites; separate destination groups create separate movements and preserve one `dest_site_id` per movement.

### UI Tests
- Labels clearly distinguish real and projected inventory.
- Timeline totals reconcile to summary.
- Shortage-only and forecast filters are correct.
- Batch edit/delete refreshes affected rows.
- Data-quality errors are visible and actionable.
- Status is understandable without color.

### Required Repository Checks for Implementation
- Unit and SQL contract tests.
- Frontend lint.
- Frontend type-check and production build.
- SQL deployment dry-run and stored-function version checks.
- `git diff --check`.

## Final Decisions
- Estimating inventory is a derived dated projection, never a second editable inventory quantity.
- Batch material plans are the source of future demand; posted movements remain the source of physical stock.
- A linked step in `completed`, `skipped`, or `cancelled` state closes that plan's future demand without deleting the plan; completed-step corrections do not reopen it.
- Batch edits use transactional server commands. Projection results change on the next read after commit.
- No-history physical deletion removes plan demand through the existing cascade in the same transaction.
- Controlled cancellation excludes future demand through durable cancellation/status eligibility while physical inventory follows preserved or reversal movements.
- Conservative projection counts confirmed and partially received open purchase quantities, not drafts.
- Demand precedes expected receipt on the same business date in phase 1.
- Calculation is material/site/base-UOM specific and reports missing conversions instead of guessing.
- Direct derived reads are preferred initially; cache invalidation infrastructure is deferred until performance evidence requires it.
- Procurement data uses `mes.proc_*` tables/enums and application mutations use tenant-safe `public` command RPCs rather than direct table writes.
- `mes.batch_material_plan` gains typed material, demand-site, planned-use, and row-version fields; new writes may not depend on JSON-only material identity.
- Purchase receipt lines link durably to purchase-order lines, and received quantity is derived from effective posted movements.
- Purchase-order lifecycle transitions, batch-plan edits, and receipts are server-enforced, row-versioned, audited, and idempotent where retry can duplicate business effects.
- The planning UI is separate from physical inventory and provides an accessible dated event timeline. Batch-specific shortage preview and acknowledgement remain the deferred workflow extension described above.
- Client quantity totals are not optimistically mutated; successful commands return affected keys and trigger scoped projection refresh.
- Planned material actuals use a durable typed `batch_material_plan_id`; only explicitly reasoned unplanned consumption may omit it.
- Remaining-demand consumption is recognized only through the actual's durable issue/reversal claims. Ambiguous legacy linkage marks the projection incomplete; correction replacements count through their own claim and completed-step correction never reopens future demand.
- Referenced material plans are soft-retired, active allocations block retirement/cancellation, and any allocation makes a batch history-bearing for physical-delete decisions.
- Unresolved committed legacy demand makes the projection incomplete and blocks safe-status/order suggestions until repaired.
- PO receiving extends the existing `purchase` raw-material receipt ledger through additive wrappers; posted receipts are corrected only by idempotent compensating reversal, never physical deletion.
- `public.mes_batches.row_version` is the authoritative batch concurrency token. A database trigger advances it on every update, while commands compare caller expectations after locking the batch.
- `mes.batch_material_plan.row_version` is likewise trigger-maintained so legacy backend updates cannot leave a stale plan token.
- Version-aware delete/cancellation behavior uses additive `*_v2` functions; existing production signatures remain unchanged until separately deprecated.
- Projection API envelopes always state completeness, unresolved-demand counts, and whether purchase suggestions are enabled.
- Receipt reversals use a typed one-to-one movement link and count the void original plus posted inverse as a zero-net pair.
- Plan retirement and planned/unplanned actual classification are enforced by staged, validated check constraints.
- Composite tenant keys/FKs are deferred; ordinary foreign keys, RLS, and mandatory server-side ownership/UOM validation are used in this implementation.
- Procurement is intentionally limited to three new tables. Supplier sites reuse `public.mst_sites`, supplier-material defaults are part of the replenishment policy and order snapshots, and command audit/idempotency reuse existing audit infrastructure.
- All three procurement tables use trigger-maintained row versions.
- Purchase-order lines persist cancelled quantity and cancellation audit; header closure fields distinguish an open partial receipt from a terminal partial receipt with cancelled remainder.
- Phase 1 `as_of_date` is fixed to the current JST business date; historical opening-balance reconstruction is deferred.
- The canonical open quantity is ordered minus effective received minus cancelled; no projection or receipt path clamps negative reconciliation results.
- Procurement RLS grants authenticated tenant-scoped reads only; all writes use fixed-search-path command RPCs.
- Supplier identity is an active `mst_sites` row linked to the active visible lowercase registry key `site_type/supplier`.
- Each receipt movement is destination-scoped; multi-destination purchase orders are received through separate submissions.

## Implementation Policy Resolutions
- Ordinary archive/cancellation removes remaining demand; archived batches and batches with the structured cancellation marker are projection-ineligible.
- Submitted purchase orders remain excluded from the conservative UI scenario. The read contract retains an explicit optional flag for later scenario work.
- `batch_material_plan.planned_use_at` is authoritative. Compatibility backfill/trigger logic falls back to the batch plan date for legacy release writers.
- Phase 1 on-hand does not subtract quarantine, quality hold, expiry, or equipment allocations; those availability refinements remain visible implementation limits.
- Site-specific replenishment policy wins, with one active tenant-wide material policy as fallback.
- Tenant members may maintain plans, policies, and draft orders through commands; submit/confirm/cancel and receiving require tenant admin in the first release.
