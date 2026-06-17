# Current Task

## Goal
- Reconcile the new `酒類種別管理` page spec with the current source.
- Keep the only intentional behavior difference as the new display-mode requirement:
  - tenant-over-system default mode
  - show-all mode

## Scope
- Implement the documented display-mode requirement.
- Keep the source changes limited to `AlcoholTypeMaster.vue` and locale strings needed for the new control.
- Do not change unrelated validation, APIs, permissions, SQL, or reporting logic.

## Non-Goals
- Do not change SQL, RLS, or `v_alcohol_type_options`.
- Do not delete or mutate system-scope rows.
- Do not change report/category resolution logic.

## Affected Files
- `specs/current-task.md`
- `docs/UI/master/alcohol_type.md`
- `beeradmin_tail/src/views/Pages/AlcoholTypeMaster.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Data Model / API Changes
- None.
- Existing data source remains `public.registry_def` with `kind = 'alcohol_type'`.
- New rows from the page remain tenant scope.

## Display Rules
- Current source displays all rows returned by the `registry_def(kind = 'alcohol_type')` query and RLS.
- New default mode must hide a system row when the current tenant has a tenant row with the same non-empty trimmed `spec.tax_category_code`.
- New default mode must keep system rows when the tenant does not have the same non-empty `spec.tax_category_code`.
- Tenant rows with empty `spec.tax_category_code` must not hide any system rows.
- Show-all mode must display all visible system and tenant rows returned by RLS.

## UI Plan
- Add a checkbox or toggle near the filters.
- Checked/default state: `テナント優先`.
- Unchecked state: `すべて表示`.
- Apply the mode before existing name/tax-category search filters and table sorting.

## Validation Plan
- Review spec coverage for:
  - tenant override by tax category code
  - system fallback
  - show-all mode
  - empty tax category code behavior
- After implementation in a later step, run:
  - `npm run type-check`
  - focused ESLint for `AlcoholTypeMaster.vue`
  - `git diff --check`

## Planned File Changes
- Add a display mode checkbox/toggle to `AlcoholTypeMaster.vue`.
- Add computed display-list filtering before existing name/tax-category filters.
- Add locale strings for the display mode labels.

## Final Decisions
- Added `docs/UI/master/alcohol_type.md` as the page specification.
- Rewrote the spec to match current `AlcoholTypeMaster.vue` behavior:
  - current fetch query
  - current columns/cards
  - current filters and sorting
  - current create/edit/delete behavior
  - current optional `spec.tax_category_code`
- Kept the only intended behavior change as the new display-mode requirement:
  - default tenant-over-system mode
  - show-all mode
  - matching by trimmed non-empty `spec.tax_category_code`
- Implemented the display mode in `beeradmin_tail/src/views/Pages/AlcoholTypeMaster.vue`.
- Added `filters.tenantOverSystem` with default `true`.
- Added a display-mode checkbox near the existing filters.
- Added `displayRows` so tenant-over-system filtering runs before the existing name and tax-category filters.
- Added Japanese and English labels for the display mode control.
- Validation completed:
  - `npm run type-check`
  - `npx eslint src/views/Pages/AlcoholTypeMaster.vue`
  - `git diff --check -- beeradmin_tail/src/views/Pages/AlcoholTypeMaster.vue beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json docs/UI/master/alcohol_type.md specs/current-task.md`
- No unit-test npm script exists in `beeradmin_tail/package.json`.
- The project `npm run lint` script uses `eslint . --fix`; it was not run to avoid unrelated auto-fix edits.
