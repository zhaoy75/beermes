# Current Task

## Goal
- Implement the Business RPC audit log slice.
- Keep the implementation direction small and explicit.
- Use the durable audit foundation and controlled database functions from the grand design.
- Do not use table-wired triggers in v1.
- Do not use frontend audit logging.

## Scope
- Add `public.audit_logs` DDL with RLS, indexes, and retention fields.
- Add controlled audit write/list/purge SQL functions.
- Add a non-PostgREST-exposed internal audit schema for DB RPC audit wrappers.
- Record initial audit rows from backend-owned system-admin and tenant user-admin Edge Function actions.
- Record audit rows from main backend-owned Business RPC actions.
- Record audit rows for `create_batch_from_recipe`, which is the current UI batch creation RPC.
- Record successful login audit rows through a backend-verified Edge Function.
- Add a basic system-admin audit list UI wired to the list function.
- Keep external/frontend code from creating audit rows directly.

## Non-Goals
- Do not add table-wired triggers.
- Do not add frontend audit logging.
- Do not replace existing domain history or tax report snapshot records.
- Do not log secrets, passwords, tokens, invite links, recovery links, or service-role data.
- Do not add frontend audit logging.
- Do not add table-wired triggers.
- Do not instrument rollback helper RPCs outside the required `batch_delete_rollback_execute` command path in this slice.
- Do not let frontend code call `audit_log_write` or insert audit rows directly.

## Affected Files
- `specs/current-task.md`
- `specs/audit-log-grand-design.md`
- `DB/ddl/audit_logs.sql`
- `DB/function/90_public.audit_log_write.sql`
- `DB/function/91_public.audit_log_list.sql`
- `DB/function/92_public.audit_log_purge_expired.sql`
- `DB/function/93_audit_internal.record_business_event.sql`
- `DB/function/10_public.batch_create.sql`
- `DB/function/14_public.create_batch_from_recipe.sql`
- `DB/function/11_public.batch_save.sql`
- `DB/function/42_public.product_produce.sql`
- `DB/function/43_public.product_filling.sql`
- `DB/function/44_public.product_move.sql`
- `DB/function/74_public.tax_report_generate.sql`
- `DB/function/75_public.tax_report_set_status.sql`
- `DB/function/83_public.tax_report_void.sql`
- `DB/function/84_public.tax_report_delete_draft.sql`
- `DB/function/85_public.batch_archive_or_delete.sql`
- `DB/function/88_public.batch_delete_rollback_execute.sql`
- `supabase/supabase/functions/system-admin-action/index.ts`
- `supabase/supabase/functions/user-admin-action/index.ts`
- `supabase/supabase/functions/auth-audit/index.ts`
- `beeradmin_tail/src/stores/auth.ts`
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
- Business RPC audit calls use `audit_internal.record_business_event(jsonb)` so `public.audit_log_write(jsonb)` remains unavailable to normal authenticated clients.
- Business RPC audit failures are ignored and must not affect the business mutation result.
- Login audit calls use a backend Edge Function that verifies the bearer session before writing `auth.login`.
- Login audit failures are ignored and must not block successful sign-in.

## Validation Plan
- Confirm SQL functions follow `docs/db/stored-function-versioning.md`.
- Confirm timestamp/date handling follows `docs/domain/date-and-time.md`.
- Confirm table-wired triggers and frontend audit logging are still excluded.
- Run frontend lint/type-check where affected.
- Run `git diff --check`.

## Planned File Changes
- Update this spec from design-only to implementation scope.
- Add SQL DDL/functions for the audit foundation.
- Add `audit_internal.record_business_event(jsonb)` for non-PostgREST-exposed Business RPC audit writes.
- Add best-effort audit writes to main Business RPC functions:
  - `product_produce`
  - `product_filling`
  - `product_move`
  - `batch_create`
  - `create_batch_from_recipe`
  - `batch_save`
  - `batch_archive_or_delete`
  - `batch_delete_rollback_execute`
  - `tax_report_generate`
  - `tax_report_set_status`
  - `tax_report_void`
  - `tax_report_delete_draft`
- Add best-effort audit writes to `system-admin-action` and `user-admin-action`.
- Add a backend-verified `auth-audit` Edge Function and call it after successful sign-in.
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
- Add `audit_internal.record_business_event(jsonb)` as the internal Business RPC audit wrapper.
- Make Business RPC audit recording fully fail-open: audit exceptions are swallowed and never returned to the RPC caller.
- Record Business RPC audit rows only after successful mutations; validation failures, blocked plans, plan changes, and idempotent existing-result returns do not create success audit rows.
- Use compact, explicit Business RPC payloads instead of raw request JSON.
- Record product produce/filling/move actions with JST business dates and movement targets.
- Record batch create/update/delete and delete-rollback execution at the command boundary.
- Record `create_batch_from_recipe` as a batch create action because the batch UI uses that RPC.
- Record tax report create/modify/status/delete/void actions with tax-report business periods.
- Record successful login as `auth.login` through a backend-owned Edge Function after the session is verified.
- Keep login audit best-effort; a failed audit write must not make login fail.
- Dedupe login audit rows by verified Supabase session id when the JWT carries one.
- Keep the login audit Edge Function backend-owned: it verifies the bearer token, derives actor/tenant context server-side, and calls `audit_log_write` with the service role.
- Do not use table-wired triggers in v1.
- Do not use frontend audit logging.
- Use operational `timestamptz` audit timestamps and JST-aware UI/date-range filtering.
- Retain audit logs for 400 days by default unless compliance later requires another value.

## Validation Results
- Business RPC SQL functions include stored-function version comments.
- Changed Business RPC SQL files were parsed by PostgreSQL through a rollback-only local `psql` transaction: passed.
- `create_batch_from_recipe` SQL was parsed by PostgreSQL through a rollback-only local `psql` transaction: passed.
- `auth-audit` Edge Function TypeScript transpile check with the local TypeScript compiler: passed.
- SQL functions include stored-function version comments.
- SQL grants keep `audit_log_write` and `audit_log_purge_expired` unavailable to `public`, `anon`, and `authenticated`.
- `audit_log_list` is executable by authenticated users but enforces system-admin or tenant owner/admin access.
- Tenant-admin visibility is limited to `tenant_scope = 'tenant'` and first-class matching `tenant_id`.
- Edge Function audit recording is fail-open and does not expose audit writing to frontend code.
- Business RPC audit recording is fail-open and does not expose `public.audit_log_write(jsonb)` to normal authenticated clients.
- Current task spec, audit grand design, and touched implementation files do not reference the deleted old operation-log DB files/functions.
- `npm run type-check` in `beeradmin_tail`: passed.
- Targeted ESLint for `beeradmin_tail/src/stores/auth.ts`: passed.
- Read-only `npx eslint .` in `beeradmin_tail`: failed on existing unrelated frontend lint errors outside this SQL-only change.
- Targeted ESLint for changed system-admin frontend files: passed.
- Locale JSON parse for `en.json` and `ja.json`: passed.
- `npm run build-only -- --mode test` in `beeradmin_tail`: passed.
- `git diff --check`: passed.
- `supabase db lint --local --schema public,audit_internal`: completed against the running local DB and reported existing unrelated DB issues.
- `deno check` for Edge Functions was not run because `deno` is not installed in this environment.
- Edge Function TypeScript transpile check with the local TypeScript compiler: passed.
- Changed SQL was not persisted to the local DB; the SQL validation transaction was rolled back.
