# Current Task

## Goal
- Change the current その他移入出登録ウィザード / 移入・戻入 behavior so external-source returned lots can be found even when `lot.package_id` is null.

## Scope
- Update the product movement wizard spec to allow non-package lots in RETURN_FROM_CUSTOMER lot lookup.
- Update the Vue movement wizard candidate query to include tenant lots with `package_id is null`.
- Keep existing package-aware movement quantity behavior for packaged lots.
- Keep non-package lots using quantity/UOM input.
- Preserve existing rule-engine-driven source/destination/tax-decision behavior.

## Non-Goals
- Do not change `product_move` backend behavior unless analysis shows the UI cannot post non-package lots.
- Do not change inventory search modal behavior.
- Do not change fast movement behavior.
- Do not change movement rules or tax transformation rules.

## Affected Files
- `specs/current-task.md`
- `docs/UI/product_move.md`
- `beeradmin_tail/src/views/Pages/ProducedBeerMovementEdit.vue`

## Data Model / API Changes
- No data model changes.
- No API changes.
- `RETURN_FROM_CUSTOMER` external-source lot lookup now includes lots with or without `package_id`.

## Validation Plan
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check`.
- If feasible, run focused manual verification later with a tenant lot where `package_id is null`, `qty > 0`, and `status != 'void'`.

## Planned File Changes
- Remove the spec sentence that restricts special-case RETURN_FROM_CUSTOMER lot lookup to rows where `package_id` is present.
- Replace it with a rule that both packaged and non-packaged lots are eligible when quantity/UOM is valid.
- Remove `.not('package_id', 'is', null)` from the tenant-wide lot lookup query.
- Rename local helper names that imply "filled/package-only" if needed for clarity.

## Final Decisions
- `RETURN_FROM_CUSTOMER` tenant-wide external-source lookup now includes active positive-quantity lots regardless of `package_id`.
- Packaged lots still use package-count entry when fixed-volume package data is available.
- Non-package lots use normal quantity/UOM entry through the existing non-packaged path.
- Local helper names were changed from "Filled" to "Return" to avoid implying package-only lookup.
- Backend RPC behavior was not changed because the UI already posts non-package lots as quantity/UOM movements.

## Validation Results
- Targeted search confirmed old package-only wording/query was removed from the changed spec and Vue file.
- `npm run type-check` in `beeradmin_tail`: passed.
- `git diff --check`: passed.
