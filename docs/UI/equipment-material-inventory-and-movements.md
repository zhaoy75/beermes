# Equipment Material Inventory And Movements

## Purpose

- Show positive material/lot balances stored in equipment.
- Show active allocations and unreserved available quantity.
- Register same-site equipment transfers and equipment-to-site-stock transfers.
- Dispose unallocated equipment-held material through preview/post controls.
- Keep current `移入出登録` limited to site-level produced-beer inventory.

## Routes

- `/equipment-materials`: canonical workspace with Current Stock, Movement History, Register Transfer, and Dispose tabs.
- `/equipment-material-inventory`: redirects to `/equipment-materials?tab=stock`.
- `/equipment-material-movements`: redirects to the matching consolidated tab and preserves source-position query parameters.
- The routes require authentication and remain development-gated for the first release.
- The canonical page owns the breadcrumb, header, refresh control, and all four tabs. Stock and operations children are cached so switching tabs preserves their filters and in-progress form state.

## Current Stock Tab

Filters:

- site
- equipment
- material or lot keyword
- allocated only

Each row represents one `tenant + lot + site + equipment + UOM` position and shows:

- site and equipment
- material and lot
- producing batch when present
- on-hand, allocated, available, and UOM
- tank capacity/working limit and warning state
- actions for allocation, transfer, and disposal

Allocation entry requires allocation kind, quantity, target batch, a target step for `next_step`, optional expiry, and notes. The modal also lists active allocations for the exact position and allows release with a required reason. `moveout` allocation is not exposed in v1.

Allocation create/release request keys remain stable while retrying an unchanged form. Expired allocations remain visible and releasable. Archived batches are not selectable as allocation targets.

## History And Transfer Tabs

Transfer registration requires:

- source position
- destination equipment or site stock at the same site
- quantity in the source UOM
- movement timestamp interpreted as JST
- reason/note

The user previews before posting. Preview shows source and destination projected balances, capacity, and blockers. Changing an input invalidates the preview. Post sends the preview plan hash and a stable request key.

Transfer and disposal source selectors use server-side keyword search and incremental paging. A stock-row deep link performs an exact lot/site/equipment/UOM lookup, so a source remains selectable even when it is outside the first result page.

## Disposal Tab

Disposal requires an exact equipment position, positive quantity, JST movement time, reason category, reason, and optional note. The reason vocabulary is `quality_failure`, `contamination`, `expired`, `process_loss`, `spill`, `sampling_loss`, and `other`.

Disposal quantity accepts at most six fractional digits.

Preview blocks allocated quantity, an unavailable source equipment state, stale/negative inventory, quantity above lot quantity, and a movement time before the lot effective start. Post requires the preview plan hash. A successful post creates a `waste` movement and `CONSUME` edge, decrements `lot.qty` once, keeps the lot `active` while positive, changes it to `consumed` at zero, and refreshes `inv_inventory`.

## Process-Step Integration

- Material actual rows may select an active allocation targeting the current batch/step/material plan.
- The main row action opens one stock-source picker backed by `batch_step_material_source_get`.
- The picker lists site stock, unallocated equipment stock, and each compatible allocation as separate candidates. One selected candidate fills material, lot, source site/equipment, UOM, and optional allocation.
- When a compatible source UOM differs from the plan UOM, the suggested quantity is converted into the exact source-position UOM before it is placed in the actual row.
- One step remains limited to one source site. Split lot or allocation consumption uses multiple actual rows.
- Reopening a step restores the common saved source site from actual-row snapshots before considering the batch-site or equipment-site fallback.
- Selecting an allocation fills the source lot/site/equipment/UOM context. Changing the lot or equipment clears the allocation, and the server validates the complete source/target match again on save.
- Saving actual rows stores `allocation_id` in `snapshot_json`.
- Backflush consumes the linked allocation and movement metadata records `allocation_effect = consume`.
- Unallocated equipment consumption remains allowed only against unreserved available quantity. Saving a draft rechecks that availability, and an allocation-linked draft is rejected above the allocation's remaining quantity instead of deferring the error until completion.
- Source selectors include only active equipment in `available` or `in_use` status. The server revalidates this state during save/completion so a concurrent cleaning or maintenance transition blocks consumption.

Recipe and manual-step output definitions choose `Site Inventory` or `Storage Tank`. An output released as `Storage Tank` cannot be changed to site inventory during execution. Destination lists include only active tanks in `available` or `in_use` status; server checks remain authoritative.

Reversal preview applies the same return-destination policy: the original source must still be an active available/in-use tank without a conflicting exclusive reservation.

## Compatibility

- `ProducedBeerMovementEdit` and `ProductMoveFast` show only `inv_inventory.equipment_id is null` candidates.
- The existing `移入出登録` list/export/reversal flow excludes movements with source/destination equipment IDs or `equipment_material_movement_v1` metadata.
- Equipment-held produced beer must first be transferred to same-site site stock before current `移入出登録` can use it.

## Validation

- Empty/loading/error/success states are required.
- Posting controls are disabled while a request is pending.
- Server business errors are localized through existing RPC error handling.
- Desktop tables remain horizontally scrollable; transfer/allocation dialogs become full-screen on narrow mobile viewports.
