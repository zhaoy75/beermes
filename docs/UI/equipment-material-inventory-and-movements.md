# Equipment Material Inventory And Movements

## Purpose

- Show positive material/lot balances stored in equipment.
- Show active allocations and unreserved available quantity.
- Register same-site equipment transfers and equipment-to-site-stock transfers.
- Keep current `移入出登録` limited to site-level produced-beer inventory.

## Routes

- `/equipment-material-inventory`: equipment-grouped current positions.
- `/equipment-material-movements`: equipment-relative movement history and transfer registration.
- Both routes require authentication and remain development-gated for the first release.

## Inventory Page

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
- actions for allocation and transfer

Allocation entry requires allocation kind, quantity, target batch, a target step for `next_step`, optional expiry, and notes. The modal also lists active allocations for the exact position and allows release with a required reason. `moveout` allocation is not exposed in v1.

Allocation create/release request keys remain stable while retrying an unchanged form. Expired allocations remain visible and releasable. Archived batches are not selectable as allocation targets.

## Movements Page

The page has two tabs:

- Movement History
- Register Transfer

Transfer registration requires:

- source position
- destination equipment or site stock at the same site
- quantity in the source UOM
- movement timestamp interpreted as JST
- reason/note

The user previews before posting. Preview shows source and destination projected balances, capacity, and blockers. Changing an input invalidates the preview. Post sends the preview plan hash and a stable request key.

## Process-Step Integration

- Material actual rows may select an active allocation targeting the current batch/step/material plan.
- Selecting an allocation fills the source lot/site/equipment/UOM context. Changing the lot or equipment clears the allocation, and the server validates the complete source/target match again on save.
- Saving actual rows stores `allocation_id` in `snapshot_json`.
- Backflush consumes the linked allocation and movement metadata records `allocation_effect = consume`.
- Unallocated equipment consumption remains allowed only against unreserved available quantity.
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
