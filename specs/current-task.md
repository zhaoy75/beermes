# Current Task

## Goal
- Adjust the `バッチ管理` search panel so non-attribute filters fit on one line and the `バッチ名／メモ` search field is shorter.

## Scope
- Modify `BatchList.vue` search panel layout only.
- Keep dynamic attribute search fields in their existing separate horizontal row.
- Put all non-attribute filters in one desktop line:
  - `バッチ名／メモ`
  - status
  - start date
  - end date
  - reset
  - `アーカイブ済みを表示`
- Update canonical UI docs for the batch list page.

## Non-Goals
- Do not change search/filter behavior or persisted date-filter behavior.
- Do not change batch table columns, delete behavior, or bulk delete behavior.
- Do not alter backend data model or RPCs.
- Do not revert unrelated worktree changes.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchlist.md`
- `beeradmin_tail/src/views/Pages/BatchList.vue`

## Data Model / API Changes
- None.

## Validation Plan
- Run focused ESLint for `BatchList.vue`.
- Run frontend type-check.
- Run `git diff --check` for changed files.

## Final Decisions
- Changed the non-attribute search controls to a single desktop grid row.
- Removed the previous two-column span from the `バッチ名／メモ` field so it is shorter.
- Kept dynamic attribute filters below the non-attribute row in the existing horizontal overflow area.
- Added no behavior changes to search, reset, archived filtering, or date persistence.
- Updated `docs/UI/batchlist.md` to document the one-row non-attribute search layout.

## Validation Results
- `npx eslint src/views/Pages/BatchList.vue` passed in `beeradmin_tail`.
- `npm run type-check` passed in `beeradmin_tail`.
- `git diff --check -- specs/current-task.md docs/UI/batchlist.md beeradmin_tail/src/views/Pages/BatchList.vue` passed.
