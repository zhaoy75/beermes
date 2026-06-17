# Current Task

## Goal
- Improve the System Admin Audit Log (`監査ログ`) page for faster scanning and rapid detail review.

## Scope
- Reduce audit-log table row height.
- Remove low-value row content from the main table, especially the tenant id second line.
- Keep enough context in each row for quick scanning:
  - occurred time
  - tenant display name/code/scope
  - actor display
  - action
  - target
  - status
  - source
- Replace the current inline detail area below the table with a floating detail window.
- Allow clicking different log rows to update the floating window immediately so multiple logs can be checked quickly.
- Allow pressing `Esc` to close the floating detail window.
- Keep existing filters, pagination, permissions, and backend RPC usage unchanged.

## Non-Goals
- Do not change `public.audit_log_list` or any audit-log table/function definition.
- Do not change audit-log security, RLS, or visibility rules.
- Do not add new filters or export features.
- Do not alter audit-log write/redaction behavior.
- Do not refactor unrelated system-admin pages.

## Affected Files
- `specs/current-task.md`
- `specs/audit-log-grand-design.md`
- `beeradmin_tail/src/modules/system-admin/pages/SystemAdminAuditPage.vue`

## Data Model / API Changes
- None.
- This is a presentation-only change using the existing `SystemAdminAuditLog` row payload.

## UI Rules
- Main table rows should use compact spacing:
  - smaller cell padding
  - single-line values with truncation where appropriate
  - no tenant id line in the tenant column
- Tenant column should prefer:
  - `tenantName`
  - `tenantCode`
  - `tenantScope`
- Detail review must be a floating window:
  - fixed position over the page
  - visible when a row is selected
  - close button
  - closes when the user presses `Esc`
  - compact header with action and occurred time
  - summary fields for tenant, actor, target, status, source, correlation id, retention, and retain-until
  - scrollable JSON detail area
- Selecting a different row while the detail window is open must update the floating window without navigation or page reload.
- Floating window must not change filters or pagination state.

## Validation Plan
- Run:
  - `npm run type-check`
  - focused ESLint for `SystemAdminAuditPage.vue`
  - `git diff --check`

## Final Decisions
- Updated the System Admin Audit Log table to a compact, single-line row layout.
- Removed tenant id from the main table row; tenant display now uses tenant name, tenant code, or tenant scope.
- Kept action, actor, target, status, source, and occurred time visible in the table with truncation/tooltips for long values.
- Replaced the inline bottom detail panel with a fixed floating detail window.
- The floating detail window updates immediately when another log row is selected.
- Pressing `Esc` closes the floating detail window without changing filters, pagination, or the selected page.
- The floating detail window shows compact summary fields plus the existing JSON detail payload.
- No backend, API, database, permission, or locale changes were needed.
- Completed validation:
  - `npm run type-check`
  - `npx eslint src/modules/system-admin/pages/SystemAdminAuditPage.vue`
  - `git diff --check -- specs/current-task.md specs/audit-log-grand-design.md beeradmin_tail/src/modules/system-admin/pages/SystemAdminAuditPage.vue`
- Additional completed validation after adding `Esc` close:
  - `npm run type-check`
  - `npx eslint src/modules/system-admin/pages/SystemAdminAuditPage.vue`
  - `git diff --check -- specs/current-task.md specs/audit-log-grand-design.md beeradmin_tail/src/modules/system-admin/pages/SystemAdminAuditPage.vue`
- Not completed:
  - No unit-test script exists in `beeradmin_tail/package.json`.
  - Browser visual verification was not completed in this session.
