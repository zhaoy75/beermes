# Intermediate Inventory

## Purpose
- Show and maintain intermediate-product inventory using the same movement-led model as raw-material inventory.
- Keep the feature hidden from normal users until release.

## Routes
- `/intermediateInventory`
- `/intermediateInventory/edit`
- `/intermediateInventory/edit/:lotId`

## Permissions
- Routes require authentication and development mode.

## Behavior
- Reuse `RawMaterialInventory.vue` and `RawMaterialInventoryEdit.vue`.
- Use the `INTERMEDIATE_PRODUCT` material-type tree root when it exists.
- Keep raw-material inventory routes unchanged and still rooted at `RAW_MATERIAL`.
- Create/edit/move/dispose actions use existing raw-material inventory RPCs, which are movement-led and lot-based.

## Batch Links
- Batch-step output posting creates movement metadata:
  - `source = batch_step_intermediate_receipt`
  - `batch_id`
  - `batch_step_id`
- Inventory movement history can use that metadata to link back to batch execution in a later UI hardening pass.
