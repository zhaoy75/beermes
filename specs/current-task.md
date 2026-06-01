# Current Task

## Goal
- Update the system-admin tenant UI so it reflects the expanded `public.tenants` table and presents tenant management as a table.

## Scope
- Read the new tenant metadata fields in the system-admin frontend service:
  - `tenant_code`
  - `billing_rank`
  - `industry_id`
  - `status`
  - `rank`
  - `updated_at`
- Change `/system-admin/tenants` from tenant cards to a compact table, following the style used by other list pages such as batch management.
- Show the same tenant metadata on `/system-admin/tenants/:tenantId`.
- Update English and Japanese labels/placeholders used by the modified pages.

## Non-Goals
- Do not add tenant edit/update behavior.
- Do not implement suspend/archive behavior for `status`.
- Do not implement billing behavior for `billing_rank`.
- Do not change the tenant creation backend payload in this task.
- Do not modify unrelated user changes in the working tree.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/modules/system-admin/services/systemAdminService.ts`
- `beeradmin_tail/src/modules/system-admin/pages/SystemAdminTenantsPage.vue`
- `beeradmin_tail/src/modules/system-admin/pages/SystemAdminTenantDetailPage.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No database schema changes in this task.
- Frontend read model for `SystemAdminTenantSummary` now includes the tenant metadata columns listed in scope.
- Existing tenant create/invite mutation APIs remain unchanged.

## Validation Plan
- Run frontend type-check.
- Run eslint on modified system-admin frontend files.
- Validate locale JSON parses.
- Run `git diff --check`.

## Planned File Changes
- Extend the system-admin tenant service select list and summary mapping.
- Render the tenant management page with a table and searchable metadata columns.
- Add tenant metadata rows to the tenant detail header.
- Add i18n keys for tenant code, billing rank, industry, status, rank, updated timestamp, and table action text.

## Final Decisions
- Keep tenant create/invite mutation APIs unchanged for this UI pass.
- Show nullable tenant metadata as `-` in the list and detail pages.
- Translate known `billing_rank` values (`free`, `standard`, `premium`, `enterprise`) and known status values, while showing unknown values as stored.
- Resolve `industry_id` to `industry.name` when readable; fall back to the raw `industry_id` in the UI when no name is available.

## Validation Results
- `npm run type-check` in `beeradmin_tail`: passed.
- Scoped eslint on modified system-admin frontend files: passed.
- Parsed `src/locales/en.json` and `src/locales/ja.json`: passed.
- `git diff --check`: passed.
- Vite dev server route smoke check for `/system-admin/tenants`: HTTP 200.
- Unit tests were not run because `beeradmin_tail/package.json` has no `test` script.
