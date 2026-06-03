# Current Task

## Goal
- Change the その他移入出登録ウィザード navigation and site selection behavior:
  - Step 1 should move to Step 2 immediately after the user clicks a movement type.
  - Step 2 should auto-select the first matching site when the user chooses a source or destination site type.

## Scope
- Update the product movement wizard spec for Step 1 and Step 2 interaction behavior.
- Update the Vue movement wizard so movement-type card clicks advance from Step 1 to Step 2.
- Update source/destination site-type handling so the site dropdown value becomes the first matching active site when the current site is empty or no longer matches the selected type.
- Preserve existing rule-engine-driven movement intent, site-type, lot, and tax-decision behavior.

## Non-Goals
- Do not change backend RPC behavior.
- Do not change movement rules or tax transformation rules.
- Do not change Step 3 lot lookup behavior.
- Do not change fast movement behavior.

## Affected Files
- `specs/current-task.md`
- `docs/UI/product_move.md`
- `beeradmin_tail/src/views/Pages/ProducedBeerMovementEdit.vue`

## Data Model / API Changes
- No data model changes.
- No API changes.

## Validation Plan
- Run `npm run type-check` in `beeradmin_tail`.
- Run `git diff --check`.
- If feasible, inspect the wizard manually to confirm Step 1 advances and Step 2 selects the first matching site after site-type selection.

## Planned File Changes
- Add Step 1 spec wording for auto-advance after movement type click.
- Add Step 2 spec wording for first matching source/destination site auto-selection after site-type choice.
- Change `selectStep1Option` to advance to Step 2 after setting the selected option.
- Add source/destination site auto-selection helpers/watchers in `ProducedBeerMovementEdit.vue`.

## Final Decisions
- Step 1 movement-type card clicks now select the requested option and immediately advance the wizard to Step 2 when Step 2 is enterable.
- The other-brewery shipment preset follows the same Step 1 auto-advance behavior after applying the preset selection.
- Step 2 now preserves an already valid source/destination site selection, but auto-selects the first matching active site when the selected site type changes and the current site is empty or no longer matches.
- Backend RPC behavior, movement rules, tax rules, and Step 3 lot lookup behavior were not changed.

## Validation Results
- `npm run type-check` in `beeradmin_tail`: passed.
- `npx eslint src/views/Pages/ProducedBeerMovementEdit.vue` in `beeradmin_tail`: passed.
- `npm run lint` in `beeradmin_tail`: failed on pre-existing project-wide lint issues outside this wizard file.
- `git diff --check`: passed after final spec update.
- No unit test script is defined in `beeradmin_tail/package.json`.
