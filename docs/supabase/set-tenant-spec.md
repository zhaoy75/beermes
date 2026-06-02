# `set-tenant` Edge Function Specification

## Purpose
- Resolve or clear the current user’s selected tenant context.
- Write resolved `tenant_id` into `auth.users.app_metadata`.
- Enable tenant-scoped RLS access after sign-in/session refresh.

## Endpoint
- Function name: `set-tenant`
- Method: `POST`
- Path: `/functions/v1/set-tenant`
- Auth: `Authorization: Bearer <JWT>` required

## Request Contract

### Payload
- Empty JSON body is allowed for deterministic ordinary-user membership fallback:

```json
{}
```

- Explicit tenant selection:

```json
{
  "tenant_id": "uuid"
}
```

- Clear selected tenant context:

```json
{
  "clear_tenant": true
}
```

## Behavior
1. Validate HTTP method:
   - `OPTIONS` returns CORS response.
   - Non-`POST` returns `405`.
2. Validate bearer token and current user (`auth.getUser` using anon client bound to caller JWT).
3. Parse request body.
4. If `clear_tenant = true`, remove `tenant_id` from app metadata and return `mode = cleared`.
5. If explicit `tenant_id` is supplied:
   - validate tenant exists
   - ordinary users must have `tenant_members` membership
   - system admins may select any existing tenant
6. If no `tenant_id` is supplied:
   - ordinary users choose deterministic membership fallback
   - system admins with memberships may use the same membership fallback
   - system admins without memberships return no tenant selection
7. Update user app metadata:
   - `auth.admin.updateUserById(user_id, { app_metadata: { ...existing, tenant_id } })`
8. Return success JSON with `tenant_id`, tenant display metadata, mode, and a note to refresh session/JWT.

## Response Contract

### 200 OK
```json
{
  "ok": true,
  "user_id": "uuid",
  "tenant_id": "uuid",
  "tenant": {
    "id": "uuid",
    "name": "Tenant name",
    "tenant_code": null
  },
  "mode": "member",
  "note": "Call supabase.auth.refreshSession() or sign in again to refresh JWT with tenant_id."
}
```

### Error Responses
- `400`: DB/admin update error
- `401`: missing or invalid/expired JWT
- `403`: ordinary user requested a tenant where they are not a member
- `404`: tenant not found or ordinary user has no tenant membership fallback
- `405`: method is not `POST`

## Data Dependencies
- `tenant_members(tenant_id, user_id, role, ...)`
- `auth.users.app_metadata`

## Security Requirements
- Service role key is used only in Edge Function runtime.
- Caller identity is always derived from bearer JWT (`auth.getUser`), never from request body.
- Function must not expose service-role secrets in responses/logs.

## Current Constraints
- `tenant_id` is a selected context, not proof of tenant membership.
- Backend authorization must still verify membership or current system-admin scope where required.

## Recommended Enhancements
1. Keep invite finalization separate:
   - invitation acceptance is handled by `accept-invitation` from `/accept-invite`,
   - `set-tenant` should remain focused on tenant context selection only.
