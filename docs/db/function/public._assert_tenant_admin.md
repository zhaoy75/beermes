# `public._assert_tenant_admin() returns uuid`

## Purpose
- Shared tenant-admin authorization guard for sensitive tenant operations.

## Trusted Sources
- `public.tenant_members.role in ('owner', 'admin')` for `auth.uid()`.
- JWT `app_metadata.role in ('owner', 'admin', 'tenant_admin')`.
- JWT `app_metadata.is_admin` when it is a truthy trusted app metadata value.

## Rules
- Calls `public._assert_tenant()` and returns the tenant id when allowed.
- Does not trust `user_metadata`.

## Errors
- `BAD004`: tenant admin role is required.
