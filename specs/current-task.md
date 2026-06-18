# Current Task

## Goal
- Make the System Admin audit-log page search behavior functional and add a dedicated `実行者` actor search field.

## Scope
- Keep the existing audit-log page layout and pagination behavior.
- Add a dedicated actor text filter to the audit-log search form.
- Send the actor filter to `public.audit_log_list`.
- Update `public.audit_log_list` so actor text search matches:
  - `actor_email`
  - `actor_display_name`
  - `actor_user_id` text
  - `actor_type`
- Keep the existing generic keyword search and make sure it continues to search across common audit fields.
- Update Japanese and English locale labels.

## Non-Goals
- Do not change the audit-log table definition.
- Do not change audit-log write behavior.
- Do not change audit-log permissions or visibility rules.
- Do not add new audit-log indexes in this task.
- Do not refactor unrelated System Admin pages.

## Affected Files
- `specs/current-task.md`
- `specs/audit-log-grand-design.md`
- `DB/function/91_public.audit_log_list.sql`
- `beeradmin_tail/src/modules/system-admin/pages/SystemAdminAuditPage.vue`
- `beeradmin_tail/src/modules/system-admin/services/systemAdminService.ts`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Data Model / API Changes
- No table definition change.
- Extend the existing `public.audit_log_list(p_filter jsonb)` filter contract with optional `actor` text.
- Frontend sends `actor` only when the field is non-empty.
- Actor search is case-insensitive partial matching.

## Validation Plan
- Run:
  - `npm run type-check`
  - focused ESLint for changed frontend files
  - `git diff --check`

## Final Decisions
- Added a dedicated `actor` text filter to the System Admin audit-log page.
- The actor field label is `実行者` in Japanese and `Actor` in English.
- The frontend sends `actor` to `listSystemAdminAuditLogs` only when non-empty, using the existing empty-value payload filtering.
- `public.audit_log_list` now accepts optional `actor` text and matches it against actor email, display name, user id text, and actor type.
- The broad `keyword` search now also includes actor user id text, action kind, status, target type, and source.
- Incremented `public.audit_log_list(jsonb)` version comment from 1 to 2 because filter behavior changed.
- No audit-log table definition, write behavior, permission rule, or index was changed.
- Completed validation:
  - `npm run type-check`
  - `npx eslint src/modules/system-admin/pages/SystemAdminAuditPage.vue src/modules/system-admin/services/systemAdminService.ts`
  - `git diff --check -- specs/current-task.md specs/audit-log-grand-design.md DB/function/91_public.audit_log_list.sql beeradmin_tail/src/modules/system-admin/pages/SystemAdminAuditPage.vue beeradmin_tail/src/modules/system-admin/services/systemAdminService.ts beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`
