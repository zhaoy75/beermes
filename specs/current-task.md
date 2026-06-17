# Current Task

## Goal
- Refine the Site Management (`サイト管理`) page so location-folder creation is labeled and behaves as folder creation in the UI.

## Scope
- Rename the left-panel create action from `ロケーション追加` / `Add Location` to `フォルダ追加` / `Add Folder`.
- When the folder create action is clicked:
  - Continue creating an internal `mst_sites.node_kind = 'LOCATION'` temporary row.
  - Show the folder icon in the tree panel for the new folder row, even before it has children.
  - Show the right-panel title as `フォルダ追加`.
- Add a cancel button to the right detail panel.
- Keep changes limited to Site Management UI, docs, and localization.

## Non-Goals
- Do not rename database values, API fields, or stored functions from `LOCATION` to folder.
- Do not change Site Management delete, drag-and-drop, reorder, or archive behavior.
- Do not change table definitions, RLS, RPC contracts, or tenant scoping.
- Do not refactor unrelated master pages.

## Affected Files
- `specs/current-task.md`
- `docs/UI/master/mst_site.md`
- `beeradmin_tail/src/views/Pages/SiteMaster.vue`
- `beeradmin_tail/src/views/Pages/components/SiteTreeNode.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Data Model / API Changes
- None.
- `mst_sites.node_kind = 'LOCATION'` remains the persisted/internal value for folder-like grouping nodes.
- The folder wording is presentation-only.

## UI Rules
- The left-panel action label must be `フォルダ追加` in Japanese and `Add Folder` in English.
- The right-panel create title must be:
  - `フォルダ追加` / `Add Folder` when creating a `LOCATION` node.
  - Existing site-create title when creating a `SITE` node.
  - Existing edit title when editing a saved row.
- Folder/tree icon display must be based on `node_kind = 'LOCATION'`, not on child count.
- The right detail panel must include a cancel button.
- Cancel behavior:
  - For an unsaved temporary folder/site, remove the temporary tree row, clear selection, and reset the form.
  - For a saved selected row, reload the selected row into the form and clear validation errors.
  - If nothing is selected, reset the form.

## Validation Plan
- Run:
  - `npm run type-check`
  - focused ESLint for `SiteMaster.vue` and `SiteTreeNode.vue`
  - `git diff --check`

## Final Decisions
- Implemented folder wording as a UI-only change; internal `node_kind = 'LOCATION'` remains unchanged.
- The Site Management left-panel action now shows `フォルダ追加` / `Add Folder`.
- New `LOCATION` rows now show the right-panel title `フォルダ追加` / `Add Folder`.
- Tree folder icons now render for `LOCATION` nodes even when they have no children.
- Added a right-panel cancel button that removes unsaved temporary rows or reloads the saved selected row.
- Completed validation:
  - `npm run type-check`
  - `npx eslint src/views/Pages/SiteMaster.vue src/views/Pages/components/SiteTreeNode.vue`
  - `git diff --check -- specs/current-task.md docs/UI/master/mst_site.md beeradmin_tail/src/views/Pages/SiteMaster.vue beeradmin_tail/src/views/Pages/components/SiteTreeNode.vue beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`
- Additional validation notes:
  - `npx eslint .` was run without auto-fix and failed on pre-existing broad lint issues outside this task, including generated `playwright-report` assets, `e2e/specs/recorded-operation-20260609-073734.spec.ts`, and older template/demo components.
  - `beeradmin_tail/package.json` has no unit-test script; available test-like scripts are Playwright e2e commands.
