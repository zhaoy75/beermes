# Current Task

## Goal
- Refine the `サイト管理` page UI and error messages:
  - Japanese page title should be `サイト管理`.
  - Delete failures, especially sites already referenced by movements or inventory, should show a clear user-facing message instead of `[object Object]`.

## Scope
- Update the site management page spec to require localized title and readable error messages.
- Update site management locale strings for title and common operation errors.
- Update `SiteMaster.vue` to format save/delete/load errors through a structured message path instead of `String(err)`.
- Add a site-delete-specific message for foreign-key/reference failures.

## Non-Goals
- Do not change backend RPC behavior.
- Do not change site data model or database constraints.
- Do not redesign site hierarchy behavior.
- Do not change site type management.

## Affected Files
- `specs/current-task.md`
- `docs/UI/master/mst_site.md`
- `beeradmin_tail/src/views/Pages/SiteMaster.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Data Model / API Changes
- No data model changes.
- No API changes.

## Validation Plan
- Run `npm run type-check` in `beeradmin_tail`.
- Run focused eslint for `src/views/Pages/SiteMaster.vue`.
- Run `git diff --check`.
- Full `npm run lint` may still fail due to existing project-wide lint debt; record result if run.

## Planned File Changes
- Change Japanese `site.title` from `サイト` to `サイト管理`.
- Add localized site error keys for load/save/delete failures and delete-blocked reference failures.
- Import and use the shared RPC error formatter in `SiteMaster.vue`.
- Add a delete error formatter that maps SQLSTATE `23503` to the localized delete-blocked message.
- Show the existing site subtitle under the title and use the site-specific delete dialog title.

## Final Decisions
- Japanese site page title is now `サイト管理`; English title is now `Site Management`.
- The page header now also shows the existing localized site subtitle.
- Site load/save/delete errors use `formatRpcErrorMessage` instead of direct object stringification.
- Delete errors with SQLSTATE `23503` show a localized blocked-delete message explaining the site is already used by movements, inventory, lots, or other operational records.
- The delete confirmation dialog uses the site-specific delete title.
- No backend, data model, site hierarchy, or site type behavior was changed.

## Validation Results
- `npm run type-check` in `beeradmin_tail`: passed.
- `npx eslint src/views/Pages/SiteMaster.vue` in `beeradmin_tail`: passed.
- `git diff --check`: passed after final spec update.
- `npm run lint` in `beeradmin_tail`: failed on pre-existing project-wide lint issues outside `SiteMaster.vue`.
- No unit test script is defined in `beeradmin_tail/package.json`.
