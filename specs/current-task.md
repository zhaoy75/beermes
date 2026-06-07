# Current Task

## Goal
- Implement the first audit log feature slice.
- Keep the implementation direction small and explicit.
- Add the durable audit table and controlled database functions from the grand design.
- Do not use table-wired triggers in v1.
- Do not use frontend audit logging.

## Scope
- Add `public.audit_logs` DDL with RLS, indexes, and retention fields.
- Add controlled audit write/list/purge SQL functions.
- Add a non-PostgREST-exposed internal audit schema for DB RPC audit wrappers.
- Record initial audit rows from backend-owned system-admin and tenant user-admin Edge Function actions.
- Add a basic system-admin audit list UI wired to the list function.
- Keep external/frontend code from creating audit rows directly.

## Non-Goals
- Do not add table-wired triggers.
- Do not add frontend audit logging.
- Do not replace existing domain history or tax report snapshot records.
- Do not log secrets, passwords, tokens, invite links, recovery links, or service-role data.
- Do not instrument every business/auth action in this first slice; add the safe foundation and listing path first.

## Affected Files
- `specs/current-task.md`
- `specs/audit-log-grand-design.md`
- `DB/ddl/audit_logs.sql`
- `DB/function/90_public.audit_log_write.sql`
- `DB/function/91_public.audit_log_list.sql`
- `DB/function/92_public.audit_log_purge_expired.sql`
- `supabase/supabase/functions/system-admin-action/index.ts`
- `supabase/supabase/functions/user-admin-action/index.ts`
- `beeradmin_tail/src/modules/system-admin/services/systemAdminService.ts`
- `beeradmin_tail/src/modules/system-admin/pages/SystemAdminAuditPage.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- Add a new dedicated audit-log table with durable typed columns, controlled JSON extension fields, and retention controls.
- Add SQL functions:
  - `public.audit_log_write(jsonb)`
  - `public.audit_log_list(jsonb)`
  - `public.audit_log_purge_expired(integer)`
- Keep `audit_log_write` and purge execution unavailable to `public`, `anon`, and `authenticated`.
- Allow listing through backend authorization only.
- Edge Function audit calls use service-role backend context and ignore audit write failures.

## Validation Plan
- Confirm SQL functions follow `docs/db/stored-function-versioning.md`.
- Confirm timestamp/date handling follows `docs/domain/date-and-time.md`.
- Confirm table-wired triggers and frontend audit logging are still excluded.
- Run frontend lint/type-check where affected.
- Run `git diff --check`.

## Planned File Changes
- Update this spec from design-only to implementation scope.
- Add SQL DDL/functions for the audit foundation.
- Add best-effort audit writes to `system-admin-action` and `user-admin-action`.
- Replace the system-admin audit placeholder with a functional list view.
- Add system-admin service and locale entries for audit list display.

## Final Decisions
- Implement a new `public.audit_logs` table and keep it independent from older operation-log designs.
- Use a durable single-table audit schema with event versioning, actor/tenant snapshots, target fields, request fields, before/after/change summaries, and retention fields.
- Use explicit audit writes only at DB RPC, Edge Function, or system-maintenance boundaries.
- Make `public.audit_log_write(jsonb)` trusted-backend-only; do not expose it to normal authenticated clients.
- Do not grant the audit write helper to `authenticated` to support existing `security invoker` RPCs.
- Create `audit_internal` as the non-PostgREST-exposed schema reserved for future DB RPC audit wrappers.
- Restrict audit purge execution to scheduled maintenance and trusted backend roles.
- Require tenant-affecting audit rows to keep `tenant_id`.
- Make audit recording fail-open in Edge Functions: audit write errors are logged to operational logs and ignored for business success.
- Make `cross_tenant` and `platform` audit rows system-admin-only; tenant admins see only tenant-scoped rows for their own tenant.
- Require recursive, case-insensitive sensitive-key checks in `audit_log_write`.
- Wire first audit producers from `system-admin-action` and `user-admin-action`.
- Wire the existing system-admin audit page to `public.audit_log_list(jsonb)`.
- Do not use table-wired triggers in v1.
- Do not use frontend audit logging.
- Use operational `timestamptz` audit timestamps and JST-aware UI/date-range filtering.
- Retain audit logs for 400 days by default unless compliance later requires another value.

## Validation Results
- SQL functions include stored-function version comments.
- SQL grants keep `audit_log_write` and `audit_log_purge_expired` unavailable to `public`, `anon`, and `authenticated`.
- `audit_log_list` is executable by authenticated users but enforces system-admin or tenant owner/admin access.
- Tenant-admin visibility is limited to `tenant_scope = 'tenant'` and first-class matching `tenant_id`.
- Edge Function audit recording is fail-open and does not expose audit writing to frontend code.
- Current implementation files do not reference the deleted old operation-log DB files/functions.
- `npm run type-check` in `beeradmin_tail`: passed.
- Targeted ESLint for changed system-admin frontend files: passed.
- Locale JSON parse for `en.json` and `ja.json`: passed.
- `npm run build-only -- --mode test` in `beeradmin_tail`: passed.
- `git diff --check`: passed.
- `deno check` for Edge Functions was not run because `deno` is not installed in this environment.
- Edge Function TypeScript transpile check with the local TypeScript compiler: passed.
- SQL was not executed against a live database because no local PostgreSQL server binary is available in PATH.
