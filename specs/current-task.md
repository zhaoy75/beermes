# Current Task

## Goal
- Add user role editing to the limited internal tenant management page (`限定内部利用のテナント管理`).

## Scope
- Add role-change UI for active tenant members on the system-admin tenant detail page.
- Add a system-admin backend action to update `tenant_members.role`.
- Keep the mutation backend-owned through the existing `system-admin-action` Edge Function.
- Audit successful role changes.
- Preserve tenant safety by preventing the last owner from being demoted.

## Non-Goals
- Do not implement member deletion.
- Do not implement invitation role editing.
- Do not implement password reset.
- Do not change tenant-scoped user management pages.
- Do not change tenant membership RLS.

## Affected Files
- `specs/current-task.md`
- `specs/system-admin-feature-grand-design.md`
- `supabase/supabase/functions/system-admin-action/index.ts`
- `beeradmin_tail/src/modules/system-admin/services/systemAdminService.ts`
- `beeradmin_tail/src/modules/system-admin/stores/useSystemAdminStore.ts`
- `beeradmin_tail/src/modules/system-admin/pages/SystemAdminTenantDetailPage.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Data Model / API Changes
- No table definition change.
- Extend `system-admin-action` supported actions with:
  - `update_tenant_member_role`
- Request payload:
  - `tenant_id`
  - `user_id`
  - `role`: `owner`, `admin`, `editor`, or `viewer`
- Response payload:
  - updated member row with `tenant_id`, `user_id`, `role`, `created_at`

## Business Rules
- Caller must be system admin, enforced by the existing Edge Function authorization path.
- Target tenant and member must exist.
- Role must be one of the DB enum values: `owner`, `admin`, `editor`, `viewer`.
- If the target member is the only owner, changing role from `owner` to another role is blocked.
- Successful changes write an audit log event:
  - action: `user.role_update`
  - action group: `user`
  - action kind: `update`
  - before/after summaries include the role.

## UI Rules
- Active member rows show a role select and save button.
- The save button is disabled when the selected role is unchanged or a save is in progress.
- On success, reload tenant detail and show localized feedback.
- On failure, show localized or backend error text.

## Validation Plan
- Run:
  - `npm run type-check`
  - focused ESLint for changed Vue/service/store files
  - `git diff --check`

## Final Decisions
- Implemented `update_tenant_member_role` in `system-admin-action`.
- Role changes are backend-owned and audited through `audit_log_write`.
- The backend blocks demoting the last tenant owner.
- The tenant detail page now shows role selectors and per-member save buttons.
- Tenant detail reloads after successful role updates.
- Completed validation:
  - `npm run type-check`
  - `npx eslint src/modules/system-admin/pages/SystemAdminTenantDetailPage.vue src/modules/system-admin/services/systemAdminService.ts src/modules/system-admin/stores/useSystemAdminStore.ts`
  - `git diff --check -- specs/current-task.md specs/system-admin-feature-grand-design.md supabase/supabase/functions/system-admin-action/index.ts beeradmin_tail/src/modules/system-admin/services/systemAdminService.ts beeradmin_tail/src/modules/system-admin/stores/useSystemAdminStore.ts beeradmin_tail/src/modules/system-admin/pages/SystemAdminTenantDetailPage.vue beeradmin_tail/src/locales/ja.json beeradmin_tail/src/locales/en.json`
- Not completed:
  - `deno check supabase/supabase/functions/system-admin-action/index.ts` because `deno` is not installed in this environment.
