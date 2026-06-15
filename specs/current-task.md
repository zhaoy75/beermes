# Current Task

## Goal
- Remove TailAdmin branding from the 404 page.
- Replace the template-style 404 design with an app-specific not-found page.

## Scope
- Modify `beeradmin_tail/src/views/Errors/FourZeroFour.vue`.
- Remove TailAdmin footer text.
- Remove TailAdmin decorative grid / generic template 404 image treatment.
- Keep a clear navigation path back to the app home page.

## Non-Goals
- Do not change 404 routing.
- Do not change guards or authentication behavior.
- Do not add new assets.
- Do not change other TailAdmin sample pages in this task.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/views/Errors/FourZeroFour.vue`

## Data Model / API Changes
- None.

## Validation Plan
- Run targeted ESLint for `FourZeroFour.vue`.
- Run frontend type-check.
- Run `git diff --check`.

## Planned File Changes
- Replace the TailAdmin template layout with a restrained app-specific layout.
- Use existing app logo/brand asset.
- Keep home navigation as the primary recovery action.

## Final Decisions
- `FourZeroFour.vue` no longer uses the TailAdmin footer label.
- Removed the TailAdmin decorative grid and generic 404 image treatment.
- Added an app-specific not-found page using the existing Craft Beer Admin logo asset.
- Kept a primary home navigation action and added a secondary browser-history back action.
- Validation completed:
  - `npx eslint src/views/Errors/FourZeroFour.vue` passed
  - `npm run type-check` passed
  - `git diff --check` passed
