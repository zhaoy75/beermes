# System Admin Feature Grand Design

## Goal
- Define a very small v1 system-admin feature set:
  - create tenant
  - add tenant admin user
  - edit tenant information
  - expose tenant ids in tenant-management pages
- Keep the design intentionally narrow because many other product features also need development capacity.

## Existing Context
- System-admin routes and module structure already exist:
  - `beeradmin_tail/src/router/system-routes.ts`
  - `beeradmin_tail/src/modules/system-admin/*`
  - `beeradmin_tail/src/guards/systemAdminGuard.ts`
- Current system-admin routes:
  - `/system-admin`
  - `/system-admin/tenants`
  - `/system-admin/tenants/:tenantId`
  - `/system-admin/audit`
  - `/system-admin/attr-definitions`
  - `/system-admin/attr-sets`
- Current tenant tables:
  - `public.tenants`
  - `public.tenant_members`
  - `public.tenant_invitations`
- Current system-admin identity signal uses Supabase Auth app metadata:
  - `app_metadata.is_system_admin`
  - `app_metadata.system_role`

## V1 Scope

### In Scope
- Create a tenant with a name and initial tenant admin email.
- Add another tenant admin user to an existing tenant.
- Edit basic tenant information from System Admin.
- Show tenant ids on tenant list/detail/edit pages.
- Show Supabase Auth email for active tenant members on the limited internal tenant detail page.

### Release Constraint
- V1 is limited/internal only.
- Only trusted internal operators should use this feature.
- Do not expose v1 as a general customer-facing or broad production administration workflow.
- Broader rollout requires a later operation-log design, or a separately approved operational control that records who performed each tenant/admin-user action.

### Out of Scope
- Tenant suspension/reactivation.
- Tenant page access.
- Tenant context switching.
- Separate read-only tenant page wrappers.
- Broad custom APIs for arbitrary tenant business data.
- Feature entitlement management.
- System-admin operation-log storage, API, and UI.
- Broad application-wide operation logging.
- Separate `system_user_roles` table.
- Billing/subscription/contract management.
- Password handling by system admin.
- Tenant deletion.
- Tenant transaction-data purge.

## V1 Design Principles
- Prefer one simple backend Edge Function over many new APIs.
- Reuse existing tenant membership and invitation concepts.
- Avoid broad RLS changes.
- Backend must validate system-admin authority for every system-admin mutation.

## Authority Model

### V1 Source of Truth
- Use existing Supabase Auth app metadata for v1:
  - `is_system_admin = true`, or
  - non-empty `system_role`

### Backend Rule
- Frontend route guards are only convenience.
- The Edge Function must validate the caller from the bearer JWT before doing any action.
- Do not trust request body user ids for actor identity.

### Future Hardening
- If immediate revocation or richer system roles are needed, add `public.system_user_roles` later.
- That table is intentionally not part of v1.

## System Admin Bootstrap Script

### Purpose
- Provide an operator-only script to grant initial system-admin access before the system-admin UI exists.
- The script is for trusted operators and requires Supabase service-role credentials.

### V1 Behavior
- Target an existing Supabase Auth user by email or user id.
- Preserve existing Auth app metadata.
- Set:
  - `is_system_admin = true`
  - `system_role = "system_admin"` by default
- Do not create tenant membership rows.
- Do not create new Auth users.
- Do not store service-role credentials in the repository.

### Expected Usage
- Operators run the script locally or in a trusted admin environment.
- The target user must refresh their session or sign in again before the new JWT claims are visible to the frontend and RLS helpers.

## Tenant Creation

### Minimal Inputs
- `tenant_name`
- `admin_email`

### Behavior
1. Validate caller is system admin.
2. Normalize and validate tenant name and email.
3. Create `public.tenants` row.
4. Create a tenant admin invitation with role `owner`.
5. Send invitation using the existing invitation email pattern where practical.
6. Return tenant id and invitation id/status.

### V1 Constraints
- Do not seed broad master data unless the application cannot function without it.
- Do not create feature permission rows.
- Do not add tenant lifecycle/status behavior.
- If email send fails after tenant creation, keep the tenant and invitation row and return a recoverable warning.

## Add Tenant Admin User

### Minimal Inputs
- `tenant_id`
- `admin_email`
- optional `role`, default `admin`

### Behavior
1. Validate caller is system admin.
2. Validate tenant exists.
3. Normalize email.
4. If an `invited` invitation already exists for the tenant/email, return it.
5. Otherwise create `tenant_invitations` row with role `admin`.
6. Send invitation using the existing invitation email pattern where practical.
7. Return invitation id/status.

### V1 Constraints
- Role editing for active tenant users is allowed only from the limited internal tenant detail page and must use the `system-admin-action` backend path.
- Do not implement member deletion.
- Do not implement password reset.
- Promote-existing-user behavior can be added later if needed; v1 can rely on the invitation acceptance flow.

## Future Operation Log Design
- Operation-log storage, API contracts, and UI are not part of this v1.
- Existing route `/system-admin/audit` can remain a placeholder until the later operation-log design is written.
- The later design should decide:
  - storage table or reuse of `public.user_operation_logs`
  - required events and fields
  - retention and redaction rules
  - behavior when audit write fails
  - system-admin audit page filters and detail view

## Backend API Design

### Read Path
- V1 tenant list reads can use direct Supabase table reads from the existing system-admin frontend service.
- V1 tenant detail reads can use direct Supabase table reads only when Auth-owned user fields such as email are not required.
- Existing RLS already allows system admins to select tenants, tenant members, and tenant invitations.
- Direct table reads cannot resolve Supabase Auth email for arbitrary tenant members because `public.tenant_members` stores `user_id`, not email.
- When tenant detail needs member Auth email, use a trusted backend-owned system-admin read path instead of browser-side direct table reads.
- Frontend tenant detail code must call `system-admin-action` with action `get_tenant_detail` for the member list when Auth email is displayed. Direct tenant detail table reads are still acceptable only for views that do not need Auth-owned fields.
- System-admin mutations must not use direct client-side table writes.

### Tenant Detail Auth Email Read Path
- Add or extend a trusted backend action for tenant detail, recommended:
  - `system-admin-action`
  - action: `get_tenant_detail`
- Request:
```json
{
  "action": "get_tenant_detail",
  "payload": {
    "tenant_id": "uuid"
  }
}
```
- Response:
```json
{
  "tenant": {
    "id": "uuid",
    "name": "tenant name",
    "tenant_code": "tenant-code",
    "billing_rank": "standard",
    "industry_id": "industry-uuid-or-null",
    "industry_name": "industry name or null",
    "status": "active",
    "rank": 10,
    "created_at": "timestamp",
    "updated_at": "timestamp",
    "owner_count": 1,
    "user_count": 3
  },
  "members": [
    {
      "user_id": "auth-user-uuid",
      "email": "user@example.com",
      "role": "admin",
      "created_at": "timestamp"
    }
  ],
  "invitations": [
    {
      "id": "uuid",
      "email": "invitee@example.com",
      "role": "admin",
      "status": "invited",
      "invited_user_id": "auth-user-uuid-or-null",
      "invited_at": "timestamp"
    }
  ]
}
```
- Response field rules:
  - Backend action responses use snake_case fields at the API boundary.
  - Tenant fields must align with the existing system-admin tenant summary model: `tenant_code`, `billing_rank`, `industry_id`, `industry_name`, `rank`, `created_at`, `updated_at`, `owner_count`, and `user_count`.
  - Member and invitation roles must use the existing role enum: `owner`, `admin`, `editor`, `viewer`.
  - Invitations use `invited_at`; do not introduce `created_at` for invitation display.
  - Frontend service mapping may convert snake_case fields to Vue camelCase models, including `tenant_code` to `tenantCode`, `owner_count` to `ownerCount`, `user_id` to `userId`, `created_at` to `createdAt`, and `invited_at` to `invitedAt`.
  - `members[].email` is nullable at the API boundary. The frontend service should normalize it to an empty string for the current `SystemAdminTenantMember.email: string` model, then the UI displays `member.email || member.userId`.
  - `tenant.id` must always be returned so the tenant detail page can show the tenant id without a second read.
- Backend behavior:
  1. Validate caller is system admin from the bearer JWT.
  2. Validate `tenant_id` and load the target tenant.
  3. Load `public.tenant_members` for the tenant.
  4. Resolve each `tenant_members.user_id` to Supabase Auth user data using service-role/admin access, such as `auth.admin.getUserById(user_id)`, with bounded concurrency of at most 5 Auth admin lookups at a time.
  5. Return member rows with `email` from Supabase Auth when available.
  6. If Auth email is unavailable for a member, return `email = null` and keep `user_id` so the frontend can display `member.email || member.userId`.
  7. Load tenant invitations separately from `public.tenant_invitations`, returning `invited_at`.
- Degradation behavior:
  - A failed Auth lookup for one member must not fail the full tenant detail response.
  - If the caller is not system admin, fail the request.
  - If the tenant cannot be loaded or is not accessible, fail the request.
  - If member or invitation table reads fail, fail the request because the page data would be incomplete.
  - Log Auth lookup failures on the backend with `tenant_id` and `user_id`, but do not expose service-role errors to the browser.
- Security rules:
  - Never expose service-role keys or Supabase Auth admin API calls to browser code.
  - Do not add Auth email to `public.tenant_members` only to support display.
  - Treat Auth email as system-admin-only operational data on this page.
  - Do not authorize by email; use Auth user id and backend system-admin checks.
- Optional fallback:
  - If an invitation row has `invited_user_id = tenant_members.user_id`, the backend may use `tenant_invitations.email` as a display fallback when Auth email is missing.
  - Auth email remains the preferred value when available.

### Edge Function
Use one Edge Function for v1:
- `system-admin-action`

Request shape:
```json
{
  "action": "create_tenant",
  "payload": {}
}
```

Supported actions:
- `get_tenant_detail`
- `create_tenant`
- `invite_tenant_admin`
- `update_tenant`
- `update_tenant_member_role`

### Update Tenant Member Role

Request:
```json
{
  "action": "update_tenant_member_role",
  "payload": {
    "tenant_id": "uuid",
    "user_id": "uuid",
    "role": "owner|admin|editor|viewer"
  }
}
```

Behavior:
1. Validate caller is system admin.
2. Validate tenant and member exist.
3. Validate role is one of `owner`, `admin`, `editor`, or `viewer`.
4. Prevent changing the only owner to a non-owner role.
5. Update `tenant_members.role`.
6. Write audit event `user.role_update` with before/after role summaries.
7. Return updated member row.

### Update Tenant

Request:
```json
{
  "action": "update_tenant",
  "payload": {
    "tenant_id": "uuid",
    "tenant_name": "string",
    "tenant_code": "string|null",
    "billing_rank": "free|standard|premium|enterprise|null",
    "status": "active|suspended|voided|null",
    "rank": "integer|null",
    "industry_id": "uuid|null"
  }
}
```

Behavior:
1. Validate caller is system admin.
2. Validate tenant exists.
3. Normalize and validate editable fields.
4. Reject duplicate tenant name or duplicate tenant code with `409`.
5. Validate `industry_id` exists when present.
6. Update only the allowed tenant columns and set `updated_at = now()`.
7. Write an audit event with `action = tenant.update`.

V1 editable fields:
- `name`
- `tenant_code`
- `billing_rank`
- `status`
- `rank`
- `industry_id`

V1 read-only fields:
- `id`
- `created_at`
- `updated_at`
- user/member counts

Note:
- Tenant `status` remains metadata unless a separate access-control task wires status into `set-tenant`, route guards, or RLS behavior.

### Error Behavior
- `401`: missing/invalid JWT
- `403`: caller is not system admin
- `400`: invalid payload
- `409`: duplicate tenant name or duplicate `invited` invitation
- `500`: unexpected backend failure

## Frontend Design

### Existing Platform Master Pages
- `/system-admin/attr-definitions` and `/system-admin/attr-sets` are existing system-admin platform master-data pages.
- They are not tenant-page access and do not satisfy the deferred tenant-context-switching design.
- Keep them separate from this tenant-management v1 scope.

### Tenant List
Use existing route:
- `/system-admin/tenants`

V1 behavior:
- show tenant list
- show tenant id for each tenant in a compact copyable form
- add "Create tenant" button
- open tenant detail
- open tenant edit

### Tenant Create
Recommended route:
- `/system-admin/tenants/new`

Fields:
- tenant name
- initial admin email

### Tenant Detail
Use existing route:
- `/system-admin/tenants/:tenantId`

V1 sections:
- tenant summary
- tenant id in the summary metadata
- active tenant members loaded through `system-admin-action.get_tenant_detail` when Auth email is displayed
- member display fallback: `member.email || member.userId`
- tenant admins and `invited` admin invitations
- invite tenant admin form
- edit tenant action

### Tenant Edit
Recommended route:
- `/system-admin/tenants/:tenantId/edit`

Fields:
- tenant name
- tenant code
- billing rank
- status
- rank
- industry

Behavior:
- show tenant id as read-only with copy action
- save through `system-admin-action.update_tenant`
- cancel returns to tenant detail
- successful save refreshes tenant data and returns to tenant detail

## Data Model Changes

### Required
- None for `public.tenants` if tenant name alone is enough.

### Optional
- Add `created_by uuid` to `public.tenants` if useful.
- Add `tenant_code text` only if operators need a stable short code.

No v1 tables for:
- tenant lifecycle/status
- tenant feature permissions
- system role grants
- operation logs

## Implementation Phases

### Phase 1: Backend Foundation
- Add simple system-admin action Edge Function.
- Implement create tenant.
- Implement invite tenant admin.

### Phase 2: Frontend
- Wire tenant list create button.
- Add tenant create form.
- Add tenant admin invite form on tenant detail.
- Add tenant id display to list/detail/edit pages.
- Add tenant edit route, page, service, and store action.

### Phase 3: Hardening
- Add focused Edge Function tests.
- Add RLS/authorization checks.
- Add manual browser checks.

## Validation Plan

### Backend
- Create tenant success.
- Create tenant duplicate name failure.
- Invite tenant admin success.
- Update tenant success.
- Update tenant duplicate name/code failure.
- Duplicate `invited` admin invitation returns existing invitation or controlled conflict.
- Non-system-admin caller receives `403`.

### Frontend
- `npm run type-check`.
- Lint changed files if feasible.
- Manual check:
  - create tenant form
  - tenant admin invite form
  - tenant edit form
  - tenant id visible and copyable on list/detail/edit

## Risks

### Tenant Creation Partial Failure
- Tenant creation touches tenant row, invitation row, and email sending.
- V1 should keep the tenant and invitation if email sending fails, then show a retryable warning.

### System-Admin Revocation
- V1 uses app metadata, so revocation may depend on session refresh.
- If this is unacceptable, implement `system_user_roles` before production rollout.

### Missing Operation Logs In V1
- System-admin operation logs are intentionally deferred.
- This is acceptable only because v1 is limited/internal.
- Broader production rollout must revisit operation logs before enabling sensitive or destructive system-admin actions.

## Final Decisions
- Keep v1 deliberately small.
- V1 is limited/internal only.
- System-admin reads use direct Supabase table reads under existing RLS.
- System-admin mutations use `system-admin-action`.
- Initial tenant admin invitation uses role `owner`.
- Additional tenant admin invitations default to role `admin`.
- Tenant information edits use `system-admin-action.update_tenant`.
- Tenant ids are shown in tenant-management list, detail, and edit pages.
- No tenant suspension/reactivation.
- No tenant page access or tenant context switching in v1.
- No separate read-only tenant page wrappers.
- No broad custom tenant data APIs.
- No tenant feature permission management.
- No system-admin operation-log design in v1.
- Use one backend action surface for v1.
