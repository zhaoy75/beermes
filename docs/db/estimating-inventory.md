# Estimating Inventory and Procurement

## Purpose

This release adds a dated raw-material supply projection without creating a second editable inventory balance. Physical inventory remains authoritative in `public.inv_inventory` and its posted movement ledger. Future demand comes from active `mes.batch_material_plan` rows. Expected incoming comes from the unreceived, uncancelled balance of confirmed purchase-order lines.

The approved design baseline is `specs/estimating-inventory-grand-design.md`. This document describes the implemented database contract.

## Quantity Formula

At each material/site/base-UOM grain:

```text
projected quantity = real on hand - remaining batch demand + expected incoming
```

- `real on hand`: `inv_inventory.qty`, converted from its UOM to `mst_material.base_uom_id`.
- `remaining batch demand`: for an eligible non-terminal step, planned quantity minus inventory-effective posted `production_issue` quantity linked through `batch_material_actual.inventory_issue_movement_id`, excluding an actual with an effective reversal claim, never below zero. Saving a draft actual does not reduce demand.
- `expected incoming`: ordered quantity minus effective received quantity minus cancelled quantity.
- `effective received`: posted receipt quantities minus posted compensating reversal quantities. A void original with its linked posted reversal remains part of the zero-net pair.
- Demand is applied before incoming supply on the same JST business date.
- Missing or incompatible UOM conversion is reported as incomplete data; the calculation does not guess.

Phase 1 accepts only the current JST date as `as_of_date`. The physical balance is current, so using it as a historical opening balance is explicitly rejected.

## Schema

Procurement stays in the existing `mes` schema and adds exactly three business tables:

- `mes.proc_material_replenishment_policy`: safety/target/reorder quantities, planning horizon, lead time, supplier, purchase UOM conversion, minimum/multiple, and price/currency defaults. A site policy overrides the active tenant-wide material fallback.
- `mes.proc_purchase_order`: supplier-site order header and lifecycle/audit timestamps.
- `mes.proc_purchase_order_line`: material, destination, ordered/cancelled quantities, immutable purchase/base-UOM factor, delivery date, price, status, and policy snapshot.

Supplier identity reuses an active same-tenant `public.mst_sites` row whose visible active registry definition is `kind = 'site_type'` and `def_key = 'supplier'`.

The migration also adds:

- `public.mes_batches.row_version`.
- Typed material, demand-site, planned-use, lifecycle, audit, and row-version fields on `mes.batch_material_plan`.
- `mes.batch_material_actual.batch_material_plan_id` and `unplanned_reason`, enforced as planned/unplanned XOR.
- Durable material-consumption outcome and issue/reversal/correction claim columns on `mes.batch_material_actual`; projection readers do not infer posting from free-form movement metadata.
- `public.inv_movement_lines.purchase_order_line_id`.
- `public.inv_movements.reversal_of_movement_id`, with at most one reversal per original movement.

Existing recipe-release writers are supported by a compatibility trigger that resolves typed plan identity/site/date from their durable snapshot and batch. New plan writes must use the typed command API.

Legacy actual migration links a plan only when a snapshot or posted movement identifies one compatible plan unambiguously. All other legacy rows receive an explicit unplanned reason, and deployment emits linked/unplanned counts instead of guessing by material. The durable-consumption migration emits claimed/reversed/unresolved diagnostics before constraint validation. A positive plan-linked actual that still has production-issue metadata but no durable issue claim, or has an invalid durable issue/reversal chain, makes the projection incomplete. When that demand class is included, suggestions are disabled and suggested quantities fail closed at zero until the linkage is repaired.

## Concurrency and Lifecycle

Database triggers increment the positive `row_version` on every update to:

- `public.mes_batches`
- `mes.batch_material_plan`
- all three procurement tables

Callers send the version they read. A stale batch, plan, policy, order, or line is rejected before mutation.

An omitted unreferenced material plan is physically deleted. A plan referenced by consumption or allocation is retired with actor, time, and reason. Actual-linked plan step/material/UOM identity is immutable, planned quantity cannot fall below posted linked consumption, and an active, unexpired equipment-material allocation blocks retirement or protected changes.

Archived or controlled-cancelled batches do not contribute future demand. A plan linked to a step in `completed`, `skipped`, or `cancelled` also contributes no future demand; its plans and actuals remain historical. A no-history physical batch delete removes plan demand through the existing cascade. Batch List uses the additive version-aware `*_v2` deletion/cancellation functions; legacy public signatures remain available for compatibility.

## Purchase Lifecycle

Supported transitions:

```text
draft -> submitted -> confirmed -> partially_received -> received
   \---------- cancel/close from eligible open states ----------/
```

- Draft and submitted quantities are excluded from the conservative projection.
- Confirmed and partially received open quantities are included.
- A partial receipt increases physical stock and reduces expected incoming in one transaction.
- Demand is ordered before incoming on the same date, so the suggested delivery date is the day before first shortage when possible. The API also returns `order_by_date` and `expedite_required` from policy lead time.
- Cancelling the unreceived remainder persists cancelled quantity and audit fields. A partially received terminal order remains `partially_received` with `closed_at` populated.
- Posted receipts are never deleted. Reversal creates one posted outbound compensation, links it to the original, voids the original for audit presentation, refreshes inventory, and reopens the appropriate expected incoming quantity.
- Reversal accepts only a complete PO receipt whose lines all belong to one order and match the header link. It is blocked after downstream lot use, while an affected lot has an active effective allocation, or when inventory/lot balances cannot support an exact compensation.

Each receipt movement has one destination site. Multi-destination orders must be received in separate destination-scoped submissions.

## Public RPCs

Read APIs:

- `raw_material_supply_projection_get(jsonb)`
- `raw_material_supply_timeline_get(uuid, jsonb)`
- `purchase_order_list_get(jsonb)`
- `purchase_order_detail_get(uuid)`

Write APIs:

- `replenishment_policy_save_command(uuid, jsonb)`
- `batch_material_plan_save_command(uuid, jsonb)`
- `purchase_order_save_command(uuid, jsonb)`
- `purchase_order_transition_command(uuid, jsonb)`
- `purchase_order_receipt_preview(uuid, jsonb)`
- `purchase_order_receipt_post(uuid, jsonb)`
- `purchase_order_receipt_reverse(uuid, text, text)`
- `batch_archive_or_delete_v2(uuid, text, bigint)`
- `batch_delete_rollback_preview_v2(uuid)`
- `batch_delete_rollback_execute_v2(uuid, text, text, bigint)`

Quantities in projection/read JSON are strings to avoid JavaScript floating-point reinterpretation. Command payloads accept numeric JSON strings and persist PostgreSQL `numeric`.

`suggested_order_qty` is always in material base UOM. `suggested_order_purchase_qty` is the server-derived purchase-UOM quantity. Purchase/policy conversion factors must equal the visible compatible UOM-master ratio and receipt lines preserve that immutable snapshot. JPY prices are truncated to integer yen before persistence.

The timeline is site-specific in phase 1 and requires `site_id`. This prevents a tenant-wide sum from hiding a shortage at one destination site; any future aggregate view needs an explicit inter-site availability policy.

Retry-sensitive purchase save/transition/receipt/reversal commands reuse `audit_internal.equipment_command_receipt`. The client retains a request key for unchanged content across failures/timeouts. Reusing that key returns the first result; editing the payload creates a new key, and different content with the old key is rejected. Business events are written through the existing audit infrastructure.

Demand, policy, and purchase destinations must be active inventory-counting sites. Supplier identity may remain a non-inventory external site. Receipt timestamps require an explicit offset; the client converts JST local input to an ISO instant before posting.

## Security

All three procurement tables have enabled and forced RLS. Authenticated clients receive tenant-scoped `SELECT` only and no direct insert/update/delete privilege. Mutations use fixed-search-path `SECURITY DEFINER` commands that derive the tenant from the JWT and validate referenced material, site, supplier, UOM, order, line, movement, and lot ownership.

This release intentionally defers composite tenant foreign keys. Ordinary foreign keys, RLS, and command ownership validation are the current enforcement boundary.

## Known Limits

- No historical opening-balance reconstruction.
- No automatic order submission, alerts, substitution, ATP/CTP, or lot allocation optimization.
- Quarantine, quality hold, expiry, and equipment allocations are not deducted from real on-hand in the first projection; effective allocations still block unsafe receipt reversal.
- Batch-specific shortage preview/acknowledgement UI is deferred. Batch mutations remain transactionally reflected on the next projection read.
- The optional submitted-order scenario remains an API capability but is not exposed as an operational default.
- Planning is calculated directly from source rows; no cache or materialized projection is introduced.

## Validation

`DB/test/estimating_inventory_contract.sql` verifies schema, RLS/grants, version comments/triggers, current-date enforcement, durable-claim posted-only demand reduction, ambiguous legacy linkage fail-closed behavior, terminal-step demand closure, linked-plan protection, UOM/site validation, integer JPY storage, non-PO reversal rejection, order lifecycle, partial receipt/reversal arithmetic, and mixed-line cancellation inside a rollback-only transaction.
