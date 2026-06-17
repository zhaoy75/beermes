# Current Task

## Goal
- Implement the documented system-admin tenant detail backend read path so the limited internal tenant detail page can show Supabase Auth email for tenant members.

## Scope
- Document that member Auth email does not live in `public.tenant_members`.
- Document that the browser must not access Supabase Auth admin APIs or service-role credentials.
- Specify a backend-owned system-admin read path for tenant detail member email resolution.
- Specify that the frontend tenant detail read must use that backend path when Auth email is required.
- Specify the tenant detail response contract, fallback behavior, and lookup degradation behavior.
- Keep the response contract aligned with the current system-admin frontend model and database column names.
- Add `get_tenant_detail` to the existing `system-admin-action` Edge Function.
- Change the system-admin frontend tenant detail service to use `get_tenant_detail` instead of direct table reads when loading tenant members.

## Non-Goals
- Do not change `tenant_members` table structure.
- Do not add email to `tenant_members`.
- Do not change tenant invitation acceptance behavior.
- Do not change role-editing behavior.
- Do not refactor unrelated system-admin pages.

## Affected Files
- `specs/current-task.md`
- `specs/system-admin-feature-grand-design.md`
- `docs/system-admin-ground-design.md`
- `supabase/supabase/functions/system-admin-action/index.ts`
- `beeradmin_tail/src/modules/system-admin/services/systemAdminService.ts`

## Data Model / API Changes
- No table definition change.
- Planned API behavior:
  - Add or extend a trusted system-admin backend read action for tenant detail.
  - Backend resolves `tenant_members.user_id` to Supabase Auth email with service-role/admin access.
  - Backend returns a stable tenant detail payload containing `tenant`, `members`, and `invitations`.
  - Auth email lookup failures degrade per member instead of failing the full tenant detail response.
  - Frontend service normalizes nullable API email to an empty string before Vue display models use `member.email || member.userId`.

## Validation Plan
- Run:
  - `npm run type-check`
  - focused ESLint for changed frontend service file
  - `git diff --check`

## Final Decisions
- Updated `specs/system-admin-feature-grand-design.md` to require a trusted backend `get_tenant_detail` read action when tenant member Auth email is needed.
- Documented that `public.tenant_members` stores `user_id`, not email.
- Documented that browser code must not call Supabase Auth admin APIs or receive service-role credentials.
- Documented response/fallback behavior: backend returns Auth email when available, and frontend displays `member.email || member.userId`.
- Documented the frontend migration rule: tenant detail must call `system-admin-action.get_tenant_detail` when the page needs member Auth email; direct reads remain acceptable only when Auth-owned fields are not needed.
- Documented the response shape for `get_tenant_detail`, including nullable `members[].email`.
- Documented bounded/partial Auth email lookup behavior so one failed member lookup does not fail the page.
- Corrected the response contract to use existing field names and enums:
  - `tenant.tenant_code`, not `tenant.code`
  - member/invitation roles: `owner`, `admin`, `editor`, `viewer`
  - invitation timestamp: `invited_at`, not `created_at`
  - Auth email API value may be null, but the frontend service maps it to `""` for the existing Vue model.
- Updated `docs/system-admin-ground-design.md` with the same tenant member email boundary and service-module direction.
- Added `get_tenant_detail` to `system-admin-action`.
- `get_tenant_detail` validates `tenant_id`, loads the tenant, members, invitations, and optional industry name with service-role access.
- Member Auth emails are resolved through Supabase Auth admin lookup with at most 5 concurrent lookups.
- Auth lookup failure degrades per member: the response keeps the member row and returns null/fallback email instead of failing the whole page.
- The frontend tenant detail service now calls `system-admin-action.get_tenant_detail` and maps the snake_case response to the existing Vue camelCase model.
- Nullable backend member email is normalized to `""` for the existing `SystemAdminTenantMember.email: string` model.
- No database DDL or table structure changes were required.
- Completed validation:
  - `npm run type-check`
  - `npx eslint src/modules/system-admin/services/systemAdminService.ts`
  - `git diff --check -- specs/current-task.md specs/system-admin-feature-grand-design.md docs/system-admin-ground-design.md supabase/supabase/functions/system-admin-action/index.ts beeradmin_tail/src/modules/system-admin/services/systemAdminService.ts`
- Not completed:
  - No unit-test script exists in `beeradmin_tail/package.json`.
  - `deno` is not installed in this environment, so native Edge Function type-check was not available.
