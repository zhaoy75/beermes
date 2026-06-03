# Current Task

## Goal
- Refine the `詰口容器管理` page UI to align with the recent `サイト管理` cleanup.
- Remove the global `フィルタ解除` button from the page header.

## Scope
- Update the package master UI documentation.
- Remove the header-level clear-filters action from `PackageMaster.vue`.
- Keep the existing per-column sort/filter controls in the package table.

## Non-Goals
- Do not change package master data loading, saving, or deactivate behavior.
- Do not change database schema or RPC behavior.
- Do not redesign the modal form.
- Do not change shared table filter components.

## Affected Files
- `specs/current-task.md`
- `docs/UI/master/mst_package.md`
- `beeradmin_tail/src/views/Pages/PackageMaster.vue`

## Data Model / API Changes
- No data model changes.
- No API changes.

## Validation Plan
- Run `npm run type-check` in `beeradmin_tail`.
- Run focused eslint for `src/views/Pages/PackageMaster.vue`.
- Run `git diff --check`.
- Full `npm run lint` may still fail due to existing project-wide lint debt; record result if run.

## Planned File Changes
- Document that `詰口容器管理` header actions are limited to `新規` and `更新`.
- Remove the global `フィルタ解除` button from the `PackageMaster.vue` header.
- Remove now-unused `hasColumnFilters` and `clearColumnFilters` destructuring from `useColumnTableControls`.

## Final Decisions
- `詰口容器管理` already had the title/subtitle header styling needed for this request.
- Removed the header-level `フィルタ解除` action from `PackageMaster.vue`.
- Kept existing per-column table filters and sorting unchanged.
- Documented that the header actions are limited to `新規` and `更新`, with filters controlled inside table column headers.

## Validation Results
- `npm run type-check` in `beeradmin_tail`: passed.
- `npx eslint src/views/Pages/PackageMaster.vue` in `beeradmin_tail`: passed.
- `git diff --check`: passed after final spec update.
- `npx eslint .` in `beeradmin_tail`: failed on pre-existing project-wide lint issues outside the changed package page.
- No unit test script is defined in `beeradmin_tail/package.json`.
