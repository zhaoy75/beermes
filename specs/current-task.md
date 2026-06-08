# Current Task

## Goal
- Implement Phase 1 of the transactional workflow hardening spec for raw-material workflows.
- Move raw-material receipt, inventory create/edit/move, disposal, and inventory projection mutations behind backend RPC transaction boundaries.
- Keep implementation scoped to the raw-material degradation points documented in `specs/transactional-workflows-hardening.md`.

## Scope
- Add transactional SQL functions for:
  - raw-material receipt save/post/delete
  - raw-material inventory create/adjust/move/dispose
  - raw-material inventory projection refresh
  - command-tied lot attribute upsert/delete
- Update raw-material UI command handlers to call the new RPCs instead of orchestrating direct writes.
- Preserve existing read-only raw-material list/detail queries unless they must read the new canonical `lot_id`.
- Add the missing `inv_movement_lines.lot_id` schema column and raw-material projection uniqueness key.
- Fix P1 review findings:
  - make receipt save-and-post atomic from the UI
  - close app-role direct mutation grants on transactional tables after moving remaining direct movement UI writes to RPCs
- Fix follow-up degradation findings from the modified-source review:
  - remove duplicate receipt posting after `raw_material_receipt_save_and_post`
  - restrict generic movement RPCs to open/non-posted movement rows
  - remove posted movement creation through generic `movement_create`
  - make function source declarations match the security-definer hardening instead of relying only on a later `ALTER FUNCTION`
  - add an inventory projection duplicate preflight before creating the unique index
  - move remaining batch `entity_attr` writes to a backend RPC after `entity_attr` table writes are revoked
  - make `entity_attr` and `entity_attr_set` RLS policy creation idempotent for repeat DDL deploys
  - remove unrelated site-table statements from `inv_movement_lines.sql` so it can run without `mst_site_types`
  - remove unrelated `v_sites` creation from `inv_movements.sql` so it can run without `mst_site_types`

## Non-Goals
- Do not implement batch, packing, finished-product movement, rollback, or tax-report transactional hardening in this pass.
- Do not migrate existing production data in this documentation pass.
- Do not redesign unrelated master-data CRUD.
- Do not require PostgreSQL transactions to cover browser file generation or Supabase Storage uploads; specify a staged workflow instead.

## Affected Files
- `specs/current-task.md`
- `specs/transactional-workflows-hardening.md`
- `DB/ddl/inv_movement_lines.sql`
- `DB/ddl/inv_movements.sql`
- `DB/ddl/inv_inventory.sql`
- `DB/function/94_public.raw_material_transactional_commands.sql`
- `beeradmin_tail/src/views/Pages/RawMaterialReceipts.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventoryEdit.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialInventory.vue`
- `DB/ddl/lot.sql`
- `DB/ddl/lot_edge.sql`
- `DB/ddl/entity_attr_set.sql`
- `DB/function/31_public.movement_save.sql`
- `DB/function/11_public.batch_save.sql`
- `DB/function/42_public.product_produce.sql`
- `DB/function/43_public.product_filling.sql`
- `DB/function/44_public.product_move.sql`
- `DB/function/45_public.product_produce_rollback.sql`
- `DB/function/46_public.product_move_fast_post.sql`
- `DB/function/47_public.product_filling_rollback.sql`
- `DB/function/48_public.product_move_rollback.sql`
- `DB/function/67_public.inventory_lot_void.sql`
- `DB/function/70_public.domestic_removal_complete.sql`
- `DB/function/71_public.product_unpacking.sql`
- `DB/function/72_public.batch_step_complete_backflush.sql`
- `beeradmin_tail/src/views/Pages/SiteMovement.vue`
- `beeradmin_tail/src/views/Pages/BatchPacking.vue`
- `beeradmin_tail/src/views/Pages/BatchEdit.vue`
- `beeradmin_tail/src/views/Pages/BatchList.vue`
- `DB/function/95_public.transactional_rpc_security_hardening.sql`

## Data Model / API Changes
- Add `inv_movement_lines.lot_id uuid null references public.lot(id)` for canonical receipt/inventory line-to-lot identity.
- Add a unique projection key on `inv_inventory(tenant_id, lot_id, site_id)`.
- Add security-definer RPCs that derive `tenant_id` from `_assert_tenant()` and accept JSON command documents from the UI.
- Attribute changes for raw-material lot commands move into the same RPC document as `attr_values` and `delete_attr_ids`.
- Add `raw_material_receipt_save_and_post(p_doc jsonb)` for atomic receipt modal save behavior.
- Add general `movement_create(p_doc jsonb)` and `movement_delete(p_movement_id uuid)` RPCs for remaining open/non-posted movement UI command paths only.
- Add `batch_attr_save(p_batch_id uuid, p_attr_values jsonb, p_delete_attr_ids jsonb)` so app users can save batch attributes without direct `entity_attr` table writes.
- Add missing `inv_movements.address` and `inv_movements.contact` compatibility columns used by `SiteMovement`.
- Revoke app-role mutation grants on `inv_movements`, `inv_movement_lines`, `lot`, `lot_edge`, and `entity_attr`; keep app-role read access.

## Validation Plan
- Run SQL/static checks feasible in the local environment.
- Run frontend lint and type-check for the Vue changes.
- Run unit tests where available.
- Run `git diff --check`.

## Planned File Changes
- Add raw-material transactional command SQL in `DB/function/94_public.raw_material_transactional_commands.sql`.
- Add schema support for canonical movement line lot identity and inventory projection uniqueness.
- Replace raw-material receipt save/post/delete direct writes with `raw_material_receipt_save`, `raw_material_receipt_post`, and `raw_material_receipt_delete`.
- Replace raw-material inventory create/edit/move/dispose direct writes with `raw_material_inventory_create`, `raw_material_inventory_adjust`, `raw_material_inventory_move`, and `raw_material_inventory_dispose`.
- Update balance/history read paths to prefer `inv_movement_lines.lot_id` with `meta.lot_id` as compatibility fallback.
- Add receipt save-and-post RPC and call it from the receipt modal.
- Add movement create/delete RPCs and use `movement_create`/`movement_save`/`movement_delete` in remaining direct movement UI paths.
- Reject generic movement create/save/delete requests for posted or void movements; posted inventory-affecting workflows must use specific transactional RPCs.
- Replace remaining batch page direct `entity_attr` mutations with `batch_attr_save`.
- Add `DROP POLICY IF EXISTS` before recreating `entity_attr` and `entity_attr_set` policies.
- Keep `inv_movement_lines.sql` scoped to movement-line DDL; site defaults/views remain in their owning DDL files.
- Keep `inv_movements.sql` scoped to movement-header DDL; do not create site views from movement DDL.
- Convert `movement_save` to security-definer execution with a fixed search path.
- Update the underlying function source files for existing transactional RPCs to declare security-definer execution directly.
- Carry supported `SiteMovement` address/contact JSON through movement create/save RPCs.
- Tighten transactional table grants so browser table mutations must go through approved RPCs.

## Final Decisions
- Added `specs/transactional-workflows-hardening.md` as the detailed scope document.
- Defined the required approved-RPC execution model for future table permission lockdown:
  - mutation RPCs that write locked-down tables must use a trusted `security definer` pattern
  - fixed `search_path`
  - explicit tenant assertions and tenant predicates
  - no trusted browser-supplied tenant ids
  - internal helpers remain non-executable by app roles unless intentionally public
- Defined raw-material receipt lot semantics:
  - posting creates or resolves one raw-material lot per receipt line
  - `inv_movement_lines.lot_id` is canonical
  - `meta.lot_id` may be mirrored for compatibility
  - receipt posting must update lot and inventory projection in the same transaction
- Defined raw-material inventory semantics:
  - `lot` is the authoritative stock identity
  - `inv_inventory` is projection only
  - create/edit/move/dispose must post movements and update lot/projection in one backend transaction
- Chose `(tenant_id, lot_id, site_id)` as the `inv_inventory` projection uniqueness key for this hardening pass.
- Expanded Phase 1 to remove raw-material direct writes to `inv_movements`, `inv_movement_lines`, `inv_inventory`, `lot`, and command-tied lot attributes.
- Expanded static review scope to include `mes_batches`, active batch step tables, `entity_attr`, and `entity_attr_set`.
- Implemented Phase 1 raw-material command RPCs in `DB/function/94_public.raw_material_transactional_commands.sql`.
- Implemented raw-material receipt save/post/delete as backend transactions:
  - receipt save stores an open movement and line set
  - receipt post creates one lot per receipt line, mirrors `lot_id` into line `meta`, posts the movement, writes lot edges, and refreshes inventory projection
  - receipt delete only deletes open purchase movements
- Implemented raw-material inventory create/adjust/move/dispose as backend transactions:
  - create and positive adjustments write `PRODUCE` lot edges
  - negative adjustments and disposal write `CONSUME` lot edges
  - move writes a `MOVE` lot edge and refreshes the projection after updating the lot site
  - command-tied lot attributes are saved inside the same RPC using `attr_values` and `delete_attr_ids`
- Added canonical `inv_movement_lines.lot_id` schema support and kept `meta.lot_id` as compatibility fallback for existing reads.
- Updated raw-material UI command paths to call RPCs and removed browser-side writes to the Phase 1 transactional tables.
- Fixed P1 review findings:
  - raw-material receipt modal save now calls `raw_material_receipt_save_and_post`, so save and post happen inside one backend transaction
  - added `movement_create` and `movement_delete`, converted `movement_save` to security-definer execution, and moved the remaining `SiteMovement` and packing movement writes to RPCs
  - added missing `inv_movements.address` and `inv_movements.contact` compatibility columns used by `SiteMovement`
  - revoked app-role mutation grants on `inv_movements`, `inv_movement_lines`, `lot`, `lot_edge`, and `entity_attr`, keeping authenticated read access
  - converted existing transactional product/backflush RPCs that write these tables to security-definer execution with a fixed search path
  - confirmed source no longer has direct browser writes to `inv_movements`, `inv_movement_lines`, `lot`, `lot_edge`, or `entity_attr`
- Fixed modified-source degradation findings:
  - removed the duplicate raw-material receipt post after `raw_material_receipt_save_and_post`
  - restricted generic `movement_create`, `movement_save`, and `movement_delete` to open/non-lot-specific movement rows
  - changed generic packing fallback movement records from posted to open
  - disabled generic `SiteMovement` edit/delete UI actions for non-open rows and limited the status selector to open
  - replaced remaining batch page `entity_attr` writes with `batch_attr_save`
  - replaced remaining packing-event direct movement void writes with `movement_delete`
  - added a duplicate projection preflight before creating `ux_inv_inventory_tenant_lot_site`
  - updated existing product/backflush/void/removal function source files to declare `security definer` directly, not only via a later hardening script
  - made `entity_attr` and `entity_attr_set` RLS policy creation idempotent with `DROP POLICY IF EXISTS`
  - removed duplicated site-table default alters and duplicated `v_sites` creation from `inv_movement_lines.sql`
  - removed duplicated `v_sites` creation from `inv_movements.sql`
- Validation results:
  - `npm run type-check` passed after the final edits
  - targeted ESLint passed for changed raw-material, `SiteMovement`, and `BatchPacking` Vue files
  - targeted ESLint passed for changed raw-material, `SiteMovement`, `BatchPacking`, `BatchEdit`, and `BatchList` Vue files
  - `git diff --check` passed
  - rollback-only `psql` compile of the new schema prerequisites and changed function files passed against local Supabase Postgres
  - rollback-only `psql` replay of `DB/ddl/entity_attr_set.sql` twice passed, confirming duplicate policy deploy errors are fixed
  - rollback-only `psql` replay of `DB/ddl/inv_movement_lines.sql` passed, confirming it no longer references missing `mst_site_types`
  - rollback-only `psql` replay of `DB/ddl/inv_movements.sql` passed, confirming it no longer references missing `mst_site_types`
  - multiline static scan found no browser direct writes to `inv_movements`, `inv_movement_lines`, `inv_inventory`, `lot`, `lot_edge`, or `entity_attr`
  - security scan confirmed the updated product/backflush/void/removal function source files no longer declare `security invoker`
  - full project `npm run lint` still fails on pre-existing unrelated Vue/template lint violations outside this task scope
  - full project `npx eslint .` still fails on pre-existing unrelated Vue/template lint violations outside this task scope
  - no unit-test script is defined in `beeradmin_tail/package.json`
