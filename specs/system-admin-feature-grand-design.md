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
- V1 tenant list/detail reads can use direct Supabase table reads from the existing system-admin frontend service.
- Existing RLS already allows system admins to select tenants, tenant members, and tenant invitations.
- System-admin mutations must not use direct client-side table writes.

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
