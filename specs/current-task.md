# Current Task

## Goal
- Refine the Site Management (`サイト管理`) page so location-folder creation is labeled and behaves as folder creation in the UI.
- Fix folder save failures where the database rejects folder `site_type_id` with `mst_sites.site_type_id is invalid or not accessible for tenant`.
- Align the Site Management tree node GUI with the existing `種別管理` tree node style.

## Scope
- Rename the left-panel create action from `ロケーション追加` / `Add Location` to `フォルダ追加` / `Add Folder`.
- When the folder create action is clicked:
  - Continue creating an internal `mst_sites.node_kind = 'LOCATION'` temporary row.
  - Show the folder icon in the tree panel for the new folder row, even before it has children.
  - Show the right-panel title as `フォルダ追加`.
- Add a cancel button to the right detail panel.
- Keep changes limited to Site Management UI, docs, and localization.
- Correct `mst_sites` site-type validation so folder (`LOCATION`) rows are not forced to reference a tenant-accessible `site_type`.
- Restyle Site Management tree rows to match the compact `TypeMaster.vue` tree row behavior.

## Non-Goals
- Do not rename database values, API fields, or stored functions from `LOCATION` to folder.
- Do not change Site Management delete, drag-and-drop, reorder, or archive behavior.
- Do not change table definitions, RLS, RPC contracts, or tenant scoping.
- Do not refactor unrelated master pages.
- Do not replace Site Management drag-and-drop, folder icons, inactive badge, or owner badge behavior.

## Affected Files
- `specs/current-task.md`
- `docs/UI/master/mst_site.md`
- `beeradmin_tail/src/views/Pages/SiteMaster.vue`
- `beeradmin_tail/src/views/Pages/components/SiteTreeNode.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`
- `DB/dml/registry_def/mst_sites_trigger_site_type.sql`

## Data Model / API Changes
- No table definition change.
- `mst_sites.node_kind = 'LOCATION'` remains the persisted/internal value for folder-like grouping nodes.
- The folder wording is presentation-only.
- `LOCATION` rows use the existing zero UUID placeholder in `site_type_id` because the column is currently `NOT NULL`.
- The trigger `public.trg_sites_same_tenant_type()` must normalize `node_kind = 'LOCATION'` rows to the zero UUID placeholder and skip site-type registry validation.
- `SITE` rows must still require a non-zero tenant-accessible or system `registry_def` row where `kind = 'site_type'` and `is_active = true`.

## UI Rules
- The left-panel action label must be `フォルダ追加` in Japanese and `Add Folder` in English.
- The right-panel create title must be:
  - `フォルダ追加` / `Add Folder` when creating a `LOCATION` node.
  - Existing site-create title when creating a `SITE` node.
  - Existing edit title when editing a saved row.
- Folder/tree icon display must be based on `node_kind = 'LOCATION'`, not on child count.
- Site tree node row styling must match the `種別管理` tree:
  - compact rounded row with `px-2 py-1 text-sm`
  - selected row uses `bg-blue-50 text-blue-700`
  - normal row uses `text-gray-700 hover:bg-gray-50`
  - drag-over row uses an emerald ring highlight
  - dragged row uses reduced opacity
  - disclosure control uses text arrows `▾` and `▸`
  - child indentation is depth-based instead of nested visual margins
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
- Fixed `public.trg_sites_same_tenant_type()` so `LOCATION` folder rows normalize `site_type_id` to the zero UUID placeholder and bypass registry validation, while `SITE` rows still require a valid tenant-accessible or system `site_type`.
- Kept the zero UUID placeholder for `LOCATION.site_type_id` because the current `mst_sites.site_type_id` column is `NOT NULL`.
- Restyled Site Management tree node rows to follow the `種別管理` tree row pattern:
  - compact rounded node rows
  - text arrow disclosure controls
  - depth-based indentation
  - matching selected, drag-over, and dragged states
- Kept Site-specific folder icon, owner badge, inactive badge, and drag/drop emit behavior.
- Completed validation:
  - `npm run type-check`
  - `npx eslint src/views/Pages/SiteMaster.vue src/views/Pages/components/SiteTreeNode.vue`
  - `git diff --check -- specs/current-task.md docs/UI/master/mst_site.md DB/dml/registry_def/mst_sites_trigger_site_type.sql beeradmin_tail/src/views/Pages/SiteMaster.vue beeradmin_tail/src/views/Pages/components/SiteTreeNode.vue beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`
- Additional validation notes:
  - `npx eslint .` was run without auto-fix and failed on pre-existing broad lint issues outside this task, including generated `playwright-report` assets, `e2e/specs/recorded-operation-20260609-073734.spec.ts`, and older template/demo components.
  - `beeradmin_tail/package.json` has no unit-test script; available test-like scripts are Playwright e2e commands.
  - The SQL trigger replacement was edited and diff-checked, but not executed against a live database in this session.
  - Vite dev server was started at `http://127.0.0.1:5174/`, but in-app Browser verification could not be completed because the `iab` browser surface was unavailable in this session.
