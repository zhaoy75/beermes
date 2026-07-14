# Equipment Material Management Functions

## Data Model

`mes.equipment_material_allocation` stores a planned claim against one exact equipment position:

```text
tenant_id + source_lot_id + source_site_id + source_equipment_id + uom_id
```

Physical quantity remains owned by posted `inv_movements` and `inv_movement_lines`. `inv_inventory` remains a projection.

## Internal Functions

- `_equipment_material_position_lock_only(uuid, uuid, uuid, uuid, uuid)` serializes a position without imposing movement eligibility; terminal allocation cleanup uses this helper.
- `_equipment_material_position_lock(uuid, uuid, uuid, uuid, uuid)` adds the active/serviceable eligibility required for normal material movement.
- `_equipment_material_position_availability(uuid, uuid, uuid, uuid, uuid)`
- `_assert_equipment_material_decrease(uuid, uuid, uuid, uuid, uuid, numeric, uuid, uuid, uuid, uuid)`
- `_equipment_material_transfer_plan(uuid, jsonb, boolean)`
- `_equipment_material_dispose_plan(uuid, jsonb, boolean)`

Internal functions are not executable by browser roles.

## Public RPCs

- `equipment_material_allocation_save(jsonb) returns jsonb`
- `equipment_material_allocation_release(uuid, jsonb) returns jsonb`
- `equipment_material_allocation_get(jsonb) returns jsonb`
- `equipment_material_inventory_get(jsonb) returns jsonb`
- `equipment_material_movement_get(jsonb) returns jsonb`
- `equipment_material_transfer_preview(jsonb) returns jsonb`
- `equipment_material_transfer_post(jsonb) returns jsonb`
- `equipment_material_movement_reverse(uuid, jsonb) returns jsonb`
- `equipment_material_dispose_preview(jsonb) returns jsonb`
- `equipment_material_dispose_post(jsonb) returns jsonb`
- `batch_step_material_source_get(uuid, jsonb) returns jsonb`

All public write RPCs are `security definer`, derive tenant and actor server-side, and require tenant-admin permission in v1.

## Transfer Contract

V1 supports only:

- equipment to another equipment at the same site
- equipment to site-level stock at the same site

It does not support cross-site transfer, blend, waste, taxable removal, external movement, or direct `product_move` delegation.

Preview input and post input share:

```json
{
  "request_key": "client-command-key",
  "source_lot_id": "uuid",
  "source_site_id": "uuid",
  "source_equipment_id": "uuid",
  "destination_site_id": "uuid",
  "destination_equipment_id": "uuid-or-null",
  "qty": 100,
  "uom_id": "uuid",
  "movement_at": "2026-07-10T14:30:00+09:00",
  "reason": "transfer reason",
  "notes": null
}
```

Post additionally requires `expected_plan_hash` from preview. The server locks both positions in deterministic order, recomputes the plan, and rejects a stale hash.

`movement_at` and `reason` are mandatory. Tank destinations reject a different active lot, unconvertible volume UOMs, and quantities above the configured working capacity.

The movement document number is deterministic from tenant, command, and request key. Metadata stores `schema_code`, `request_key`, and `request_payload_hash`. A repeated key with a different payload is rejected.

Equipment destinations must be active tanks. Preview blocks non-tank equipment, conflicting exclusive reservations at `movement_at`, different-lot contents, unconvertible UOMs, and working-capacity overflow.

## Allocation Contract

`equipment_material_allocation_save` accepts `next_step` or `cross_batch`. It validates tenant relationships, locks the source position, and rejects quantity above unreserved availability. Repeating the same request returns the existing allocation only when the normalized payload hash matches.

The target batch must be live (`archived_at is null`). Commands first acquire the shared equipment-operation row lock in stable equipment-ID order, then preserve the material hierarchy `lot -> equipment position -> allocation row`. Allocation, transfer, reversal, output, and assignment writers therefore serialize with lifecycle/condition commands before final state validation.

Every equipment-stock decrease locks and revalidates the source equipment. The source must remain active, belong to the requested site, and have status `available` or `in_use`; cleaning, maintenance, retired, or inactive equipment cannot be consumed even when a stale UI selection remains.

`equipment_material_allocation_release` changes only an active allocation to `released` or `cancelled`. Terminal allocations never reactivate. Release request keys are tenant-wide and a retry is accepted only for the same allocation, action, and reason.

Elapsed rows stored as `active` are logically exposed as `expired`: they do not reserve quantity or block batch deletion, but remain visible through the `open` allocation filter so an operator can release them explicitly.

Consumption quantity is derived from posted movement-line metadata:

- `allocation_effect = consume`: add line quantity
- `allocation_effect = reverse_consume`: subtract line quantity

Process-step intermediate output posting uses the same equipment-capacity lock. An equipment destination must be an empty configured tank, its output UOM must convert to mL, and the quantity must remain within working capacity.

New output definitions persist `storage_target_kind` as `site` or `equipment`. When a released output is configured for equipment, execution cannot post it to site stock. Tank status and conflicting exclusive reservations are validated server-side.

Reversal preview locks and validates both the current material source and the original return tank. It blocks insufficient downstream stock, unavailable or inactive return equipment, missing tank configuration, conflicting exclusive reservations, different-lot content, unconvertible UOMs, and return-tank overflow. Repeating the same reversal request key and payload returns the original reversal result.

## Disposal Contract

Equipment disposal is an equipment-only decrease and accepts the exact source lot/site/equipment/UOM, quantity, JST-aware `movement_at`, a controlled `reason_code`, a required reason, and an optional note. Preview and post use the lock order `equipment -> lot -> equipment position`; post requires a current plan hash and tenant-stable request key.

Disposal may use only unreserved availability. Post writes a posted `waste` movement, a source-only movement line with `allocation_effect = none`, and a `CONSUME` lot edge. In the same transaction it subtracts the quantity from locked `lot.qty` exactly once, derives status as `active` while positive or `consumed` at zero, validates non-negative quantity, and refreshes the inventory projection. Disposal classification stays in movement metadata; `disposed` is not a lot status.

Disposal quantity supports at most six fractional digits. The same canonical numeric value is used for request hashing, preview, movement line, lot edge, lot update, and projection refresh. Equipment disposal intentionally leaves `inv_movement_lines.batch_id` null so this workflow does not enter the produced-beer liquor-tax report source. When the lot has a producing batch, its UUID remains available as `line.meta.source_batch_id` for operational traceability.

## Batch-Step Source Candidate Contract

`batch_step_material_source_get` is an authenticated tenant read model. It validates the live step, material plan, active source site, exact material/material-type compatibility, UOM compatibility, and the one-source-site-per-step invariant.

It emits selectable rows rather than aggregated physical positions:

- one `site_stock` candidate for a positive site-level position;
- one `equipment_unallocated` candidate for positive equipment on-hand minus all active allocation reservations;
- one `equipment_allocation` candidate for every active, unexpired allocation compatible with the current batch, step, and optional material plan.

The source row always uses the exact inventory-position UOM. A different plan/request UOM is compatible only when both UOMs have the same dimension and base code and positive multiplicative `base_factor` values. The response includes the exact lot, material, site, equipment, UOM, optional allocation, `max_selectable_qty`, and a plan-derived `suggested_qty` converted into the source UOM. Affine or incomplete conversion definitions are rejected. The existing material-actual save and backflush RPCs remain the write authority and revalidate allocation-aware availability under lock.

`equipment_material_inventory_get` accepts exact `lot_id`, `site_id`, `equipment_id`, and `uom_id` filters as well as keyword and offset/limit filters. Operation-page source selectors use these exact filters for deep links and use paged keyword search instead of assuming the first 500 positions are complete.

## Deployment

`DB/test/equipment_material_contract.sql` and `DB/test/equipment_material_unified_management_contract.sql` are explicit rollback-only contract tests. Normal remote, local, and SQL-command export discovery excludes `DB/test/*`.

Batch cancellation preview counts allocation records as MES history. Active allocations targeting the batch or sourced from lots produced by the batch are explicit blockers until released/cancelled; terminal allocation history forces archive behavior instead of physical deletion.

Remote deployment rejects tracked or untracked deploy-input changes under DB, Vue, configured Edge Functions, and deploy scripts/settings. SQL selection and Vue build therefore describe the same target commit. Generated environment version-history files do not block deployment.

## Product-Movement Isolation

- `product_move` and `product_move_rollback` may read or mutate only site-level `inv_inventory` rows where `equipment_id is null`.
- `product_move_rollback` rejects any target movement containing equipment line IDs or the equipment movement schema.
- Existing product movement signatures, grants, movement rules, tax behavior, and response contracts remain unchanged.
