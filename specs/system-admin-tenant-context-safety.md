# System Admin Tenant Context Safety Spec

## Goal
- Analyze and resolve the high-risk design points in `specs/current-task.md` for system-admin tenant viewing.
- Define a safe low-effort model for:
  - persisted `app_metadata.tenant_id`
  - system-admin access to tenant owner/admin pages
  - frontend route/page checks and backend authorization checks
- Define how selected tenant context is cleared and validated.
- Keep audit-log storage and audit-log UI out of scope for now.

## Background
- Tenant-scoped pages and RLS currently depend heavily on Supabase Auth JWT `app_metadata.tenant_id`.
- `set-tenant` writes `tenant_id` into `auth.users.app_metadata`, then the frontend refreshes the session so tenant-scoped reads use the selected tenant.
- Ordinary tenant-admin checks use `tenant_members` owner/admin role for the selected tenant.
- System-admin scope is stored separately in Auth app metadata:
  - `app_metadata.is_system_admin`
  - `app_metadata.system_role`
- The planned system-admin view-as-tenant flow reuses existing tenant pages instead of duplicating pages under `/system-admin`.

## Risk Analysis

### Risk 1: Persisted Tenant Context Can Outlive System Scope
- If a system admin selects tenant A, `app_metadata.tenant_id = tenant A` is persisted on the Auth user.
- If system-admin scope is later removed but `tenant_id` remains, the user may still have a tenant context without a matching `tenant_members` row.
- Any data path that trusts only JWT `tenant_id` and does not also verify membership/system scope can accidentally expose tenant A data.

### Required Rule
- `tenant_id` in JWT is a selected context, not proof of tenant membership.
- Backend and frontend admin decisions must not treat selected tenant context alone as authorization.
- When a user has no membership in the selected tenant and is not currently system admin, the selected tenant context must be rejected or cleared.

### Low-Effort Mitigation
- Update `set-tenant` so every explicit or fallback selection validates the caller at selection time:
  - ordinary user: must have `tenant_members` row for selected tenant
  - system admin: selected tenant must exist
- Add centralized frontend bootstrap/session validation before tenant pages render:
  - if `auth.tenantId` exists and `auth.isSystemAdmin` is false, verify membership before allowing tenant routes
  - if validation fails, call `set-tenant({})` for a valid membership fallback or force tenant selection/sign-in
  - tenant guards and page helpers must depend on the validated auth/context state, not raw JWT state alone
- Add an enforceable revocation rule:
  - any system-admin revocation script/function must clear `app_metadata.tenant_id` unless the user has membership in that tenant
  - session bootstrap still performs stale-context validation so revocation safety does not depend only on operator discipline

## System Admin Context Model

### Selected Tenant Context
- `app_metadata.tenant_id` means "current tenant context".
- It is used by RLS and page queries to scope tenant data.
- It does not mean the user is a tenant member.

### System Admin Tenant Viewing
- A system admin may select any active/existing tenant through `set-tenant({ tenant_id })`.
- After session refresh, existing tenant pages use that tenant context.
- UI must show a persistent system-admin context indicator so operators know they are viewing a tenant context.

### Leaving Tenant Viewing
- Provide a `Back to system admin` action.
- This action must clear selected tenant context before routing back to system-admin pages.
- Clearing context uses `set-tenant({ "clear_tenant": true })`, followed by `supabase.auth.refreshSession()`.
- System-admin pages should not silently carry a previously selected tenant context after leaving view-as-tenant mode.

## Authorization Rules

### Frontend Route Guards
- Public routes remain public.
- Auth routes still require an authenticated session.
- Tenant routes require a centrally validated tenant context.
- Tenant admin routes allow:
  - ordinary users with `tenant_members.role in ('owner', 'admin')` for selected tenant
  - system admins with a valid selected tenant context
- If `auth.tenantId` exists but the user is neither a member nor system admin, block the route and force context reselection.
- Guards must call or rely on a shared context validation function before authorizing tenant routes.

### Frontend Page-Level Checks
- Pages that call `isCurrentUserTenantAdmin()` should receive system-admin-aware behavior through that shared helper.
- Pages with local direct checks against `tenant_members` must be reviewed.
- For v1, prefer changing shared helpers instead of editing every page.
- If a page has hard-coded direct membership checks and cannot be covered safely, mark it unsupported for system-admin view-as-tenant until a scoped fix is made.

### Backend RPC / Stored Function Checks
- Existing tenant-scoped reads can keep using selected `tenant_id` through RLS.
- Sensitive write RPCs that require tenant-admin authority must be reviewed separately.
- A frontend guard alone is not enough for backend authorization.
- V1 page access means navigation and page data visibility in selected tenant context.
- V1 does not guarantee every tenant-owner write action works for system admins.
- Write actions are supported only when one of these is true:
  - backend checks already accept trusted system-admin authority
  - the specific backend guard/RPC is updated in this task and validated
- Do not silently assume all owner/admin page writes work for system admins.

## `set-tenant` API Requirements

### Request
```json
{
  "tenant_id": "uuid (optional)",
  "clear_tenant": "boolean (optional)"
}
```

### Validation
- Resolve caller from bearer JWT.
- Resolve current system-admin status from trusted `app_metadata`.
- `tenant_id` and `clear_tenant: true` are mutually exclusive.
- If `clear_tenant: true` is present:
  - clear `app_metadata.tenant_id`
  - preserve system-admin metadata and other app metadata
  - return success with `tenant_id: null`
- If `tenant_id` is present:
  - validate UUID format
  - validate tenant exists
  - if caller is not system admin, validate `tenant_members(tenant_id, user_id)` exists
- If `tenant_id` is absent:
  - ordinary user fallback chooses deterministically from caller memberships only
  - system admin with tenant memberships may use the same ordinary-user membership fallback
  - system admin without tenant membership returns no tenant selection
  - system admin must pass explicit `tenant_id` to view an arbitrary tenant
  - the function must not choose an arbitrary tenant for a system admin

### Response
Selected tenant response:

```json
{
  "ok": true,
  "user_id": "uuid",
  "tenant_id": "uuid",
  "tenant": {
    "id": "uuid",
    "name": "string",
    "tenant_code": null
  },
  "mode": "member",
  "note": "Call supabase.auth.refreshSession() to refresh JWT with tenant_id."
}
```

Cleared or no-selection response:

```json
{
  "ok": true,
  "user_id": "uuid",
  "tenant_id": null,
  "tenant": null,
  "mode": "cleared",
  "note": "Call supabase.auth.refreshSession() to refresh JWT with tenant_id."
}
```

### Deterministic Ordinary-User Fallback
- If no explicit `tenant_id` is supplied for an ordinary user:
  - prefer the existing `app_metadata.tenant_id` when the user is still a member of that tenant
  - otherwise prefer owner/admin memberships before editor/viewer memberships
  - within the same role priority, prefer newest `tenant_members.created_at`
  - if still tied, sort by `tenant_id` ascending

## Required Implementation Checks
- Search for direct uses of `tenant_members` role checks in frontend pages.
- Search for local reads of `app_metadata.tenant_id` that bypass shared context helpers.
- Search backend functions for tenant-admin checks that do not consider system-admin scope.
- Add or update a shared `validateSelectedTenantContext()` path used by auth bootstrap and tenant route guards.
- Decide per page/action:
  - supported for system-admin view-as-tenant
  - unsupported until backend/page-level guard is updated

## Non-Goals
- No audit-log tables.
- No audit-log UI.
- No full impersonation model.
- No duplicate system-admin page tree for tenant pages.
- No broad rewrite of all tenant data access.
- No guaranteed write access to every tenant-owner action in v1.

## Affected Files To Review
- `docs/supabase/set-tenant-spec.md`
- `supabase/supabase/functions/set-tenant/index.ts`
- `beeradmin_tail/src/stores/auth.ts`
- `beeradmin_tail/src/modules/tenant/services/tenantContext.ts`
- `beeradmin_tail/src/guards/tenantGuard.ts`
- system-admin revocation/bootstrap scripts or functions, when they exist
- Tenant pages with local admin checks under `beeradmin_tail/src/views/Pages`
- Backend functions/RPC specs that enforce tenant-admin authorization

## Validation Plan
- Confirm ordinary user cannot select a tenant without membership.
- Confirm system admin can select an existing tenant.
- Confirm system admin cannot select a non-existent tenant.
- Confirm `Back to system admin` clears selected tenant context and refreshes the session.
- Confirm stale tenant context is rejected when the user is not system admin and lacks membership.
- Confirm tenant admin routes pass for:
  - tenant owner/admin member
  - system admin with selected tenant
- Confirm tenant admin routes fail for:
  - non-admin tenant member
  - user with stale `tenant_id` but no membership/system scope
- Confirm no audit-log storage/UI was introduced.

## Final Recommendation
- Implement view-as-tenant as a context switch, but treat selected tenant context as a scope selector only.
- Authorization still depends on membership or current system-admin scope.
- Clear tenant context when leaving view-as-tenant mode.
- Validate selected tenant context centrally during auth bootstrap and tenant route guards.
- Do not claim that every tenant-owner write action is supported until page-level and backend admin checks are reviewed.
