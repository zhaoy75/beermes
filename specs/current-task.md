# Current Task

## Goal
- Support one email/Auth user belonging to multiple tenants.
- Let system admins navigate and view the same tenant page surface that a tenant owner/admin can access for any selected tenant, with minimal implementation effort.
- Keep audit-log storage/UI out of this task.

## Scope
- Treat email as the stable Supabase Auth identity and allow one Auth user to have multiple `tenant_members` rows.
- Make tenant context selection explicit for users with multiple memberships.
- Extend the `set-tenant` Edge Function so it can accept an optional `tenant_id`:
  - ordinary tenant users may select only tenants where they have `tenant_members` membership
  - system admins may explicitly select any existing tenant
  - when no `tenant_id` is supplied, ordinary users get a deterministic membership fallback
  - system admins must pass explicit `tenant_id` to view a tenant where they are not a member
- Add a low-effort system-admin "view as tenant" flow:
  - from the system-admin tenant list/detail, choose a target tenant
  - call `set-tenant` with that tenant id
  - refresh the Supabase session so JWT `app_metadata.tenant_id` updates
  - route into the existing tenant application pages
- Allow system admins with an active selected tenant context to pass tenant-admin/owner route guards.
- Add a visible tenant-context indicator/banner when a system admin is viewing a tenant context.
- Add a `Back to system admin` flow that clears selected tenant context before returning to system-admin pages.
- Add centralized selected-tenant validation during auth bootstrap and tenant route guards so stale `tenant_id` is rejected when the user is neither a member nor system admin.
- Keep existing tenant pages as the primary UI. Do not create duplicate system-admin copies of tenant pages.

## Non-Goals
- Do not add audit-log tables, audit-log UI, or operation-log capture in this task.
- Do not implement a full system-admin impersonation model.
- Do not create multiple Supabase Auth users with the same email.
- Do not rewrite tenant pages to use a new data-access layer.
- Do not guarantee every tenant-owner write action works for system admins in v1; writes are supported only where backend authorization already permits them or where a scoped backend guard is updated in this task.
- Do not add feature entitlement, billing, lifecycle, suspend/reactivate, or tenant deletion behavior.
- Do not change durable quantity/money/date/timestamp behavior.

## Affected Files
- `specs/current-task.md`
- `docs/supabase/set-tenant-spec.md`
- `docs/supabase/accept-invite-spec.md`
- `docs/supabase/invite-member-spec.md`
- `supabase/supabase/functions/set-tenant/index.ts`
- `supabase/supabase/functions/accept-invitation/index.ts`
- `supabase/supabase/functions/invite-member/index.ts`
- `supabase/supabase/functions/system-admin-action/index.ts`
- `beeradmin_tail/src/stores/auth.ts`
- `beeradmin_tail/src/modules/tenant/services/tenantContext.ts`
- `beeradmin_tail/src/guards/tenantGuard.ts`
- `beeradmin_tail/src/modules/tenant/stores/useTenantSessionStore.ts`
- `beeradmin_tail/src/modules/system-admin/services/systemAdminService.ts`
- `beeradmin_tail/src/modules/system-admin/pages/SystemAdminTenantsPage.vue`
- `beeradmin_tail/src/modules/system-admin/pages/SystemAdminTenantDetailPage.vue`
- `beeradmin_tail/src/components/layout/AppSidebar.vue`
- `beeradmin_tail/src/components/layout/header/UserMenu.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- Supabase Auth email remains globally unique.
- `tenant_members` remains the tenant membership source of truth.
- Required data rule:
  - one user may have many `tenant_members` rows
  - each `(tenant_id, user_id)` membership must be unique
- Invitation lookup remains tenant-scoped:
  - pending invitations should be unique per tenant/email, not globally by email
  - when the invited email already belongs to an Auth user, keep one Auth user and create a tenant-scoped pending invitation linked to that user
  - existing Auth users must still accept the tenant invitation before the new `tenant_members` row is created
  - invitation acceptance reuses the existing Auth user and upserts membership rows
  - when the invited email has no Auth user, the normal Supabase invite flow creates the user before acceptance
- `set-tenant` request shape changes from empty-only body to:

```json
{
  "tenant_id": "uuid (optional)",
  "clear_tenant": "boolean (optional)"
}
```

- `set-tenant` response should include the chosen tenant id and enough tenant display metadata for the frontend to show context after session refresh where practical.
- `tenant_id` and `clear_tenant: true` are mutually exclusive.
- `clear_tenant: true` clears `app_metadata.tenant_id`, preserves other app metadata, and is used by `Back to system admin`.
- Fallback behavior when no `tenant_id` is supplied:
  - ordinary users choose deterministically from valid memberships
  - system admins with tenant memberships may use the same membership fallback
  - system admins without tenant memberships get no tenant selection
  - system admins must pass explicit `tenant_id` to view a non-member tenant
- Tenant guard behavior changes:
  - tenant admin checks still require owner/admin membership for ordinary users
  - system admins are allowed through tenant-admin routes when a valid selected tenant context exists
- Selected tenant context is not authorization by itself. It must be validated against membership or current system-admin scope.

## Proposed UX
- Add a `View as tenant` action on `/system-admin/tenants` and `/system-admin/tenants/:tenantId`.
- After selecting a tenant:
  - call `set-tenant({ tenant_id })`
  - call `supabase.auth.refreshSession()`
  - update auth store state
  - navigate to the tenant home page or a selected common owner/admin page
- When `auth.isSystemAdmin` is true and `auth.tenantId` is set:
  - show a persistent banner/header marker with the current tenant name/code
  - show a `Back to system admin` action
- When `Back to system admin` is selected:
  - call `set-tenant({ clear_tenant: true })`
  - call `supabase.auth.refreshSession()`
  - update auth store state
  - navigate to `/system-admin/tenants`
- For multi-tenant ordinary users:
  - if the current selected tenant is missing or ambiguous, show a tenant selector rather than relying on first membership order

## Validation Plan
- Update docs/specs first, then implementation.
- Run Edge Function type/lint checks where available.
- Run frontend type-check.
- Run frontend lint.
- Validate locale JSON parses.
- Manually verify:
  - an existing email can be invited to a second tenant
  - accepting the invite creates a second `tenant_members` row instead of requiring a duplicate Auth user
  - `set-tenant({ tenant_id })` switches tenant context for a multi-tenant user
  - `set-tenant({ clear_tenant: true })` clears tenant context for system-admin return flow
  - system admin can select a tenant and open tenant owner/admin pages
  - ordinary users cannot select tenants where they are not members
  - stale `tenant_id` is rejected when a user is neither system admin nor a member of that tenant
  - no audit-log UI or storage is introduced
- Run `git diff --check`.

## Planned File Changes
- Update Supabase specs for explicit tenant selection and multi-tenant membership.
- Update `set-tenant` to validate optional explicit `tenant_id` and support `clear_tenant`.
- Update invite/accept-invitation flows only as needed to support existing Auth users joining another tenant.
- Add system-admin view-as-tenant action in tenant list/detail UI.
- Adjust auth/tenant context helpers and guards so selected tenant context works for system admins and stale context is rejected centrally.
- Add tenant context indicator/banner and translations.

## Final Decisions
- One email means one Supabase Auth user.
- Multi-tenant access is represented by multiple `tenant_members` rows.
- System-admin tenant viewing should reuse existing tenant pages through explicit tenant context switching.
- `Back to system admin` clears selected tenant context instead of carrying it into system-admin pages.
- V1 supports page access/navigation in selected tenant context; tenant-owner write actions are supported only after backend authorization is confirmed or updated.
- Audit logging is intentionally deferred and must not be added in this task.
- Existing Auth users invited to another tenant get a pending tenant invitation linked to the existing Auth user; membership is still created by invitation acceptance.
- System admins without tenant memberships do not receive arbitrary `set-tenant` fallback selection; they must pass explicit `tenant_id`.
- The shared auth store owns tenant context switching, clearing, session refresh, and selected tenant metadata for the UI banner.

## Validation Results
- Frontend type-check (`npm run type-check` in `beeradmin_tail`): passed.
- Locale JSON parse for `src/locales/en.json` and `src/locales/ja.json`: passed.
- Scoped eslint on modified frontend source files: passed.
- `git diff --check`: passed.
- Vite dev server started at `http://127.0.0.1:5173/`.
- HTTP smoke check for `/system-admin/tenants`: passed with HTTP 200.
- Full project lint (`npm run lint`) was run and failed on pre-existing unrelated lint errors across the project.
- Edge Function native Deno checks were not run because `deno` is not installed in this environment.
- Unit tests were not run because `beeradmin_tail/package.json` has no `test` script.
