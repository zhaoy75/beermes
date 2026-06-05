# Current Task

## Goal
- Add recognizable icons to each visible sidebar menu entry so users can scan the main menu and nested menu items more quickly.

## Scope
- Update the tenant app sidebar menu definitions with distinct icons for each active top-level menu and active submenu item.
- Render submenu and third-level child icons in the existing sidebar dropdown rows.
- Keep the current sidebar layout, routes, labels, permissions, active-state behavior, and development-feature visibility unchanged.

## Non-Goals
- Do not redesign the sidebar or change its collapsed/expanded behavior.
- Do not add or remove menu entries.
- Do not change route paths, i18n labels, permissions, data models, APIs, or stored functions.
- Do not alter the separate system-admin sidebar unless required by the tenant sidebar change.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/components/layout/AppSidebar.vue`

## Data Model / API Changes
- No data model changes.
- No API changes.
- UI-only change to sidebar menu metadata and rendering.

## Validation Plan
- Run `npm run type-check` in `beeradmin_tail`.
- Run `npm run lint` in `beeradmin_tail`.
- Run `git diff --check`.

## Planned File Changes
- Update `beeradmin_tail/src/components/layout/AppSidebar.vue` to import sidebar icons, assign them to visible menu items, and render nested item icons.

## Final Decisions
- Used `lucide-vue-next`, which is already installed in the frontend, for domain-specific sidebar icons instead of adding new local SVG files.
- Replaced repeated top-level calendar icons with distinct icons for production, inventory, liquor tax, master maintenance, system maintenance, and user management.
- Added icons to visible second-level and third-level sidebar entries, including development-only entries when they are shown.
- Kept menu labels, routes, permission checks, active-state behavior, and collapsed sidebar behavior unchanged.

## Validation Results
- Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- `npm run type-check` in `beeradmin_tail`: passed.
- `npx eslint .` in `beeradmin_tail`: failed on existing unrelated lint debt across legacy/demo files; the changed sidebar file was not listed.
- `npx eslint src/components/layout/AppSidebar.vue` in `beeradmin_tail`: passed.
- `npm run build` in `beeradmin_tail`: passed; Vite bundled the new icon imports successfully.
- `git diff --check`: passed.
- In-app Browser verification could not run because the `iab` browser backend was unavailable in this session.
- Local Playwright browser verification could not run because the Chromium binary is not installed in the local Playwright cache.
