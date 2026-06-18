# Audit Log Grand Design

## Goal
- Record important user and administrator actions in a compact, searchable, append-only audit log.
- Let system administrators review all audit logs.
- Let tenant owners/admins review audit logs for their own tenant only.
- Prevent ordinary tenant users from accessing audit logs.
- Preserve audit entries for about one year while keeping database growth bounded.
- Keep the first implementation small by logging explicit business commands instead of wiring table triggers.

## Scope
- Add a fresh audit-log design for a new dedicated audit model.
- Log successful, committed, high-value actions from backend command boundaries.
- Log auth lifecycle events only when they pass through a backend-owned boundary.
- Provide a tenant-admin audit view and a system-admin audit view.
- Provide a retention purge path.

## Design Inputs
- Follow timestamp rules in `docs/domain/date-and-time.md`.
- Follow stored-function comment/version rules in `docs/db/stored-function-versioning.md`.
- Align system-admin audit and tenant-lifecycle expectations with `docs/system-admin-ground-design.md`.
- Align user-management events with `docs/UI/user_mng.md`.
- Align password-reset completion logging with `docs/supabase/password-reset-page-spec.md`.

## Non-Goals
- Do not use table-wired triggers in v1.
- Do not use frontend audit logging in v1.
- Do not capture every table update.
- Do not store full business records, full request bodies, passwords, tokens, invite links, recovery links, service-role keys, or authorization headers.
- Do not replace domain history records such as inventory movements, lot lineage, batch cancellation metadata, or tax report snapshots.
- Do not provide screen replay, keystroke logging, or detailed client telemetry.

## Design Principles
- Audit rows describe business intent, not only table changes.
- Backend command logging is authoritative for committed business mutations.
- Audit logging should be explicit at the RPC or Edge Function boundary.
- Frontend code may pass command inputs to a backend boundary, but it must not create audit rows directly.
- Audit recording is best-effort and fail-open. Audit write errors must not rollback or block the business action.
- Main business mutations should attempt audit recording after the business mutation data is known, but failed audit recording is ignored for business success/failure.
- Audit rows are append-only. Corrections are additional audit rows.
- JSON summaries must stay compact and redacted.
- Every tenant-affecting operation must carry `tenant_id`, including system-admin and system-service actions against a tenant.
- Platform operations may omit `tenant_id` only when they are truly not about a specific tenant.
- Cross-tenant operations should write one tenant-scoped row per affected tenant for tenant-admin visibility.
- Optional `cross_tenant` or `platform` summary rows are system-admin-only and must not replace the tenant-scoped rows.

## Access Rules
- System admin:
  - can list and inspect all audit rows across all tenants
  - can filter by tenant, actor, action, target, source, status, and time range
- Tenant owner/admin:
  - can list and inspect audit rows where `tenant_id` equals the current tenant
  - cannot inspect another tenant's rows
  - cannot inspect system-scoped rows with no tenant unless a future policy explicitly allows it
- Tenant user excluding owner/admin:
  - cannot access audit-log list or detail APIs
  - should not see audit-log navigation
- Application users:
  - cannot update audit rows
  - cannot delete audit rows
  - cannot insert arbitrary raw table rows
- Maintenance job:
  - may delete expired audit rows through a controlled purge function.

## Audit Failure Behavior
- Audit recording must be best-effort.
- If an audit write fails, the business operation continues and commits normally.
- The caller should not receive a business error only because audit recording failed.
- Backend code should catch audit-write exceptions and ignore them for business control flow.
- When practical, audit-write failures may be reported to operational logs or metrics outside `public.audit_logs`.
- Failed audit recording must never be retried by frontend code.

## Retention
- Default retention: 400 days.
- 400 days preserves at least one year plus operational buffer.
- Retention applies to normal audit rows.
- If future compliance requires longer retention for security or tenant lifecycle events, use `retention_policy`, `retain_until`, or an archive path.
- Purge should run daily through the available scheduled job mechanism.
- Purge should delete by `retain_until < now()` and `legal_hold = false`.
- If archival is required later, export/archive before purge; do not block v1 on archival.

## Proposed Data Model

### Table: `public.audit_logs`
```sql
create table public.audit_logs (
  id uuid primary key default gen_random_uuid(),

  -- Event identity and time.
  event_schema_version integer not null default 1,
  occurred_at timestamptz not null default now(),
  recorded_at timestamptz not null default now(),

  -- Tenant scope and durable tenant snapshot.
  tenant_id uuid null,
  tenant_code text null,
  tenant_name text null,
  tenant_scope text not null default 'tenant',

  -- Actor snapshot at action time.
  actor_type text not null default 'user',
  actor_user_id uuid null,
  actor_email text null,
  actor_display_name text null,
  actor_tenant_role text null,
  actor_system_role text null,
  actor_is_system_admin boolean not null default false,

  -- Stable business action classification.
  action text not null,
  action_group text not null,
  action_kind text not null,
  severity text not null default 'info',
  source text not null,
  source_name text null,
  status text not null default 'success',

  -- Primary target for filtering and display.
  target_type text null,
  target_id text null,
  target_label text null,
  business_date date null,
  business_period text null,

  -- Optional parent and related objects for multi-object operations.
  parent_type text null,
  parent_id text null,
  parent_label text null,
  related_objects jsonb not null default '[]'::jsonb,

  -- Request and correlation data from backend-owned boundaries.
  request_id text null,
  correlation_id uuid not null default gen_random_uuid(),
  idempotency_key text null,
  session_id text null,
  ip_address inet null,
  user_agent text null,

  -- Compact summaries. Do not store full domain records.
  before_summary jsonb null,
  after_summary jsonb null,
  change_summary jsonb not null default '{}'::jsonb,
  metadata jsonb not null default '{}'::jsonb,

  -- Failure or blocked-action detail when safe.
  error_code text null,
  error_message text null,

  -- Retention controls.
  retention_policy text not null default 'standard_400d',
  retain_until timestamptz not null default (now() + interval '400 days'),
  legal_hold boolean not null default false,
  archived_at timestamptz null,

  -- Future extension buckets. Keep these compact and redacted.
  actor_context jsonb not null default '{}'::jsonb,
  request_context jsonb not null default '{}'::jsonb
);
```

This table intentionally has more typed columns than the immediate v1 UI needs. The goal is to avoid near-term table changes for predictable audit requirements while keeping action-specific detail in compact JSON fields.

### Column Notes
- `event_schema_version`: payload/schema interpretation version for future audit writer evolution.
- `occurred_at`: when the audited action happened. It is an operational timestamp and remains `timestamptz`.
- `recorded_at`: when the audit row was inserted. Usually equals `occurred_at`, but can differ for server-side auth integrations or replayed maintenance jobs.
- `tenant_id`: tenant scope for tenant operations. Do not use `on delete set null`; audit scope should remain durable even if tenant lifecycle rules change later.
- `tenant_code` / `tenant_name`: display snapshot so tenant rename or later tenant void does not make old logs unreadable.
- `tenant_scope`: one of `tenant`, `platform`, or `cross_tenant`. Tenant-affecting rows use `tenant`.
- `actor_type`: actor category, such as `user`, `system`, or `service_role`.
- `actor_user_id`: Supabase Auth user id when available.
- `actor_email`: optional display/search field. Do not rely on it for authorization.
- `actor_display_name`: optional display snapshot when available.
- `actor_tenant_role`: tenant role at action time, such as `owner`, `admin`, `editor`, or `viewer`.
- `actor_system_role`: system role at action time, when relevant.
- `actor_is_system_admin`: snapshot of system-admin status at action time.
- `action`: stable event name such as `product_move.create`.
- `action_group`: coarse grouping for filters, such as `movement`, `batch`, `tax_report`, `user`, `tenant`, `auth`, or `system`.
- `action_kind`: generic verb for UI grouping, such as `create`, `update`, `delete`, `void`, `rollback`, `login`, `password_reset`, or `admin`.
- `severity`: operational importance, such as `info`, `warning`, `security`, or `critical`.
- `source`: one of `db_rpc`, `edge_function`, or `system`.
- `source_name`: backend-owned boundary name, such as `public.product_move`, `user-admin-action`, or `audit_log_purge_expired`.
- `status`: one of `success`, `failure`, `blocked`, or `started`.
- `target_type`: object family, such as `inv_movement`, `mes_batch`, `tax_report`, `auth_user`, or `tenant`.
- `target_id`: target identifier as text so UUID and non-UUID ids can coexist.
- `target_label`: human-readable label such as movement doc number, batch code, tax report period, or tenant name.
- `business_date`: optional JST business date for the target action, such as movement business date.
- `business_period`: optional compact business period, such as tax report `YYYY-MM`.
- `parent_type` / `parent_id` / `parent_label`: optional parent object, for example a batch for a filling movement or a tenant for a user action.
- `related_objects`: array of secondary objects touched by the same action. Use compact entries like `{ "type": "lot", "id": "...", "label": "..." }`.
- `request_id`: request trace id from Edge Function/API when available.
- `correlation_id`: shared id to connect Edge Function and DB RPC work when practical.
- `idempotency_key`: optional command id to help detect duplicate audit writes for retried backend calls.
- `session_id`: optional server-visible session identifier or hashed session reference. Do not store tokens.
- `ip_address` / `user_agent`: optional backend-observed request metadata.
- `before_summary`: compact snapshot before change, only for fields useful to audit review.
- `after_summary`: compact snapshot after change, only for fields useful to audit review.
- `change_summary`: compact changed-field or command summary for table display and detail review.
- `metadata`: action-specific extension object for values that do not deserve first-class columns.
- `error_code` / `error_message`: safe failure or blocked-action detail.
- `retention_policy`: row policy label, for example `standard_400d`, `security_400d`, or `legal_hold`.
- `retain_until`: timestamp used by the purge job. This avoids changing purge logic if retention differs by event class later.
- `legal_hold`: prevents purge while true.
- `archived_at`: set when a future archive process exports the row before purge.
- `actor_context`: extension object for role/membership snapshot details that are not first-class columns.
- `request_context`: extension object for backend request details that are not first-class columns.

### Constraints
- `action` must be non-blank.
- `action_group` and `action_kind` must be non-blank.
- `tenant_scope` must be in:
  - `tenant`
  - `platform`
  - `cross_tenant`
- `actor_type` must be in:
  - `user`
  - `system`
  - `service_role`
  - `unknown`
- `severity` must be in:
  - `info`
  - `warning`
  - `security`
  - `critical`
- `source` must be in:
  - `db_rpc`
  - `edge_function`
  - `system`
- `status` must be in:
  - `success`
  - `failure`
  - `blocked`
  - `started`
- `before_summary`, `after_summary`, `change_summary`, `metadata`, `actor_context`, and `request_context` must be JSON objects.
- `related_objects` must be a JSON array.
- `tenant_id` is required when `tenant_scope = 'tenant'`.
- `tenant_id` must be null when `tenant_scope = 'platform'`.
- `tenant_scope = 'cross_tenant'` should be rare. It must include tenant references in `related_objects`, must be visible only to system admins, and must not be the only audit evidence for tenant-affecting actions.
- `retain_until` must be greater than or equal to `occurred_at` unless `legal_hold = true`.
- Redacted JSON must not include forbidden key names or sensitive key patterns.

### Indexes
- `(tenant_id, occurred_at desc)`
- `(tenant_scope, occurred_at desc)`
- `(tenant_id, action_group, occurred_at desc)`
- `(tenant_id, action_kind, occurred_at desc)`
- `(tenant_id, action, occurred_at desc)`
- `(tenant_id, actor_user_id, occurred_at desc)`
- `(tenant_id, target_type, target_id, occurred_at desc)`
- `(tenant_id, business_date, occurred_at desc)`
- `(tenant_id, business_period, action_group, occurred_at desc)`
- `(tenant_id, parent_type, parent_id, occurred_at desc)`
- `(correlation_id)`
- `(request_id)`
- `(source, source_name, occurred_at desc)`
- `(status, occurred_at desc)`
- `(retain_until) where legal_hold = false` for retention purge.
- Optional BRIN index on `occurred_at` if volume becomes high.
- Add GIN indexes on `metadata` or `related_objects` only after a real query need exists.

### Durability Rules
- Do not add a new column for every action-specific field. Use typed columns for common query/display needs and JSON summaries for action-specific detail.
- Do not make `action` or `action_group` hard database enums. Stable text values avoid table changes when new audit categories are added.
- Do keep `source`, `status`, and `severity` constrained because their values are infrastructure-level and should stay small.
- Do not store full row snapshots by default. Store compact before/after summaries and target identifiers.
- Do not store raw request bodies. Normalize safe values into typed columns, `change_summary`, or `metadata`.
- Use `business_date` and `business_period` only for domain-effective dates/periods. Do not replace `occurred_at` with business dates.
- Do not null out `tenant_id` during tenant void/delete workflows. Tenant scope must remain queryable.
- Do not use a platform-scoped row for a tenant-affecting action just because the actor is a system admin.
- Do not show `cross_tenant` rows to tenant admins. Tenant admins see only tenant-scoped rows for their own tenant.

## API and Function Direction

### Audit Write Function
Add a controlled helper in a future implementation. This helper is not a frontend API.

```sql
create or replace function public.audit_log_write(p_event jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
-- validate actor, tenant scope, enum values, retention fields, and redacted JSON;
-- insert one audit row;
-- return id;
$$;

comment on function public.audit_log_write(jsonb) is '{"version":1}';
```

Requirements:
- Follow `docs/db/stored-function-versioning.md`.
- Set `event_schema_version` for every row.
- Revoke execute from `public`, `anon`, and `authenticated`.
- Grant execute only to trusted backend roles such as `service_role`, a dedicated non-login `audit_writer` role, and function owners that need to call it from trusted DB wrappers.
- Never expose this helper as a callable frontend RPC.
- Do not grant this helper to `authenticated` just so existing `security invoker` business RPCs can call it.
- Use `auth.uid()` and JWT metadata where available for DB RPC calls.
- For Edge Function calls, require the Edge Function to pass a verified caller context after it validates the caller session and authorization.
- Derive or verify authorization-sensitive fields such as `tenant_id`, `tenant_scope`, `actor_user_id`, `actor_tenant_role`, `actor_system_role`, `actor_is_system_admin`, `source`, and `source_name` from trusted backend context.
- Reject payloads that try to set authorization-sensitive fields inconsistent with the trusted context.
- Snapshot tenant code/name and actor role/email/display values where available.
- Reject tenant-affecting events without `tenant_id`, even when the actor is a system admin.
- Allow `tenant_id` to be null only for `tenant_scope = 'platform'`.
- Derive `business_date` from domain timestamps using JST rules when the action has a meaningful business date.
- Normalize `source_name` from the RPC, Edge Function, or system job name.
- Resolve `retention_policy` and `retain_until` at insert time.
- Reject forbidden keys in `before_summary`, `after_summary`, `change_summary`, `metadata`, `actor_context`, `request_context`, and related object payloads.
- Do not grant raw table insert to normal app roles.
- Service-role Edge Functions may call the helper only with verified actor/tenant context.
- Callers must catch and ignore `audit_log_write` failures so audit recording cannot rollback or block the business action.

### Trusted DB Caller Model
Existing tenant business RPCs are commonly `security invoker`. A `security invoker` RPC called by an authenticated Supabase user cannot call a helper whose execute privilege is revoked from `authenticated`.

Therefore, DB-side audit instrumentation must use one of these explicit trusted patterns:
- Preferred v1 pattern for existing `security invoker` RPCs: add a narrow internal `security definer` audit wrapper per audited business operation or operation family in a non-PostgREST-exposed schema, for example `audit_internal`.
  - The internal schema must not be included in Supabase/PostgREST exposed schemas.
  - The wrapper is owned by a trusted function owner or dedicated non-login `audit_writer` role.
  - The wrapper has execute privilege on `public.audit_log_write(jsonb)`.
  - The wrapper may grant execute to `authenticated` only when required so an existing `security invoker` business RPC can call it.
  - The wrapper must not live in an exposed schema when execute is granted to `authenticated`.
  - The wrapper derives actor, tenant, source, and target values from trusted function arguments and backend context.
  - The wrapper must not be callable as a frontend RPC.
- Alternative pattern for new or heavily edited DB RPCs: convert the audited business RPC itself to `security definer` only when its authorization and tenant checks are explicitly preserved in the function body.
  - It must keep existing `_assert_tenant()` or `_assert_tenant_admin()` checks.
  - It must set a safe `search_path`.
  - It must not broaden table access beyond the existing business operation.
  - It must document the behavior change and increment the stored-function version comment.
- Edge Function pattern: service-role Edge Functions may call `audit_log_write` after validating the caller session and authorization.

Do not instrument a `security invoker` business RPC by granting `audit_log_write` to `authenticated`; that would make the helper directly callable by normal clients and weaken audit integrity.

Implementation requirements:
- Create or reuse a dedicated trusted audit writer ownership path before instrumenting DB RPCs.
- Create the internal audit-wrapper schema before instrumenting existing `security invoker` RPCs.
- Revoke schema usage from `public` and `anon`.
- Grant schema usage and wrapper execute to `authenticated` only for the non-exposed internal schema functions that existing `security invoker` RPCs need to call.
- `audit_log_write` execute grants must be auditable in SQL review:
  - allowed: trusted function owner role, dedicated non-login `audit_writer`, maintenance role, or `service_role`
  - forbidden: `public`, `anon`, `authenticated`, tenant app roles, or any role directly reachable from normal client JWTs
- If an audited business RPC remains `security invoker`, it must call a trusted internal audit wrapper in the non-exposed internal schema, not `audit_log_write` directly.
- Trusted audit wrappers must accept only the minimal business identifiers and safe summaries needed for the event.
- Trusted audit wrappers must derive or verify tenant and actor context. They must not trust client-supplied `actor_is_system_admin`, `actor_system_role`, `actor_tenant_role`, or `tenant_scope`.
- Trusted audit wrappers must be named as internal helpers, for example `audit_internal.product_move_audit(...)`.
- Trusted audit wrappers in exposed schemas such as `public` must not be granted to `anon` or `authenticated`.
- Trusted audit wrappers in the internal schema may be granted to `authenticated` only because the schema is not exposed as a frontend RPC surface.
- Every DB RPC or Edge Function instrumentation point must have an explicit local `exception`/`catch` block around the audit call.
- The audit exception handler must not change the business result, rethrow the audit error, or write fallback data into `public.audit_logs`.

### Audit List Function
Add a controlled list API in a future implementation:

```sql
create or replace function public.audit_log_list(p_filter jsonb)
returns table (...)
language plpgsql
stable
security invoker
as $$
-- system admin can filter all rows;
-- tenant owner/admin is forced to current tenant;
-- tenant non-admin raises an authorization error;
$$;

comment on function public.audit_log_list(jsonb) is '{"version":1}';
```

Filter inputs:
- `tenant_id` for system admin only
- `tenant_scope`
- `from`
- `to`
- `actor_type`
- `actor_user_id`
- `actor`
- `action_group`
- `action_kind`
- `action`
- `status`
- `source`
- `source_name`
- `target_type`
- `target_id`
- `business_date`
- `business_period`
- `parent_type`
- `parent_id`
- `severity`
- `retention_policy`
- `legal_hold`
- `keyword`
- `limit`
- `offset`

Search behavior:
- `keyword` is the broad audit search box. It should match common audit review fields such as action, action group, tenant name/code, target label/id, actor email/display name/user id, source name, and status where practical.
- `actor` is the dedicated 実行者 search box. It must use case-insensitive partial matching against:
  - `actor_email`
  - `actor_display_name`
  - `actor_user_id::text`
  - `actor_type`
- `actor_user_id` remains the exact UUID filter for callers that already know the actor user id.
- Empty search strings must be ignored rather than sent as restrictive filters.

Date handling:
- `occurred_at` is a timestamp instant.
- UI date filters must convert JST local dates to timestamp bounds and use exclusive upper bound, following `docs/domain/date-and-time.md`.

### Audit Purge Function
Add a retention function in a future implementation:

```sql
create or replace function public.audit_log_purge_expired(p_retention_days integer default 400)
returns integer
language plpgsql
security definer
set search_path = public
as $$
-- delete rows where retain_until < now() and legal_hold = false;
-- return row count;
$$;

comment on function public.audit_log_purge_expired(integer) is '{"version":1}';
```

Requirements:
- Follow `docs/db/stored-function-versioning.md`.
- Revoke execute from `public`, `anon`, and `authenticated`.
- Grant execute only to the scheduled maintenance role, `service_role`, or another explicitly trusted backend role.
- Do not expose this function as a normal frontend RPC.
- Minimum accepted retention should be guarded, for example no less than 365 days unless called by a privileged maintenance role.
- Purge should use `retain_until`, not recompute retention from `occurred_at`.
- Run daily when scheduling is available.
- Return deleted row count for operational monitoring.

## Event Naming

Use stable action names in dot-separated lowercase form:

### Movement Actions
- `product_produce.create`
- `product_filling.create`
- `product_move.create`
- `batch_delete_rollback.execute`

### User Actions
- `user.create`
- `user.login`
- `user.delete`
- `user.password_reset.request`
- `user.password_reset.complete`
- `user.password_change`

### Tax Report Actions
- `tax_report.create`
- `tax_report.update`
- `tax_report.delete`
- `tax_report.void`
- `tax_report.status_change`

### Batch Actions
- `batch.create`
- `batch.update`
- `batch.delete`
- `batch.archive`
- `batch.rollback_delete`

### Tenant Actions
- `tenant.create`
- `tenant.void`
- `tenant.status_change`

## Required Capture Points

### Database RPCs
Attempt to log after successful mutation data is known. Audit write failure must be ignored and must not rollback the mutation.

Target functions:
- `public.product_produce(jsonb)`
- `public.product_filling(jsonb)`
- `public.product_move(jsonb)`
- `public.batch_delete_rollback_execute(jsonb)`
- `public.batch_create(...)`
- `public.batch_save(...)`
- `public.batch_archive_or_delete(...)`
- tax report create/generate, update/status, void/delete functions

Payload guidance:
- movement actions:
  - `target_type = 'inv_movement'`
  - `target_id = movement_id`
  - `target_label = doc_no`
  - `business_date` is the JST movement business date when available
  - `source_name` is the RPC name, such as `public.product_move`
  - `change_summary` includes movement date/time, line count, source/destination site ids when relevant, batch id when relevant
- batch actions:
  - `target_type = 'mes_batch'`
  - `target_id = batch id`
  - `target_label = batch code`
  - `change_summary` includes changed fields, status, archive/delete reason when relevant
- tax report actions:
  - `target_type = 'tax_report'`
  - `target_id = report id`
  - `target_label = period/status`
  - `business_period` is the report period, such as `2026-06`
  - `change_summary` includes report period, status transition, file/export ids when relevant

### Edge Functions
Attempt to log privileged admin actions in Edge Functions. Audit write failure must be ignored and must not change the action response from success to failure.

Target flows:
- user creation/invitation
- user deletion
- password reset request
- tenant creation
- tenant void/status change
- invitation acceptance where it creates or updates membership

Requirements:
- Never log generated invite links or recovery links.
- Never log service role keys.
- Include target user id, target email, old/new role, tenant id, and result status when safe.

### Auth Capture Without Frontend Logging
User login, password change, and password reset completion must not be logged from frontend code.

Accepted designs:
- route the action through an Edge Function that performs the auth action and writes the audit row after success
- use a trusted server-side Supabase Auth event integration, if available in the deployed environment
- leave the event explicitly out of v1 until a backend-owned boundary exists

Requirements:
- Log only after success.
- Do not log password content.
- Do not log access token or refresh token.
- `user.login` requires a backend-owned sign-in boundary or trusted server-side auth event.
- `user.password_change` requires a backend-owned password-change boundary.
- `user.password_reset.complete` requires a backend-owned reset-completion boundary.
- The existing direct Supabase Auth client reset flow should not write audit logs from the frontend; logging it requires moving completion through a backend-owned path.

## Table Trigger Decision
- V1 will not use table-wired triggers.
- Reason:
  - triggers capture row-level change but not business intent
  - the same table update can represent multiple actions
  - auth lifecycle events often do not touch application tables
  - trigger payloads risk becoming noisy and hard to read
- Future fallback triggers may be considered only for simple direct CRUD tables that cannot be routed through RPC/Edge Function boundaries.

## Authorization Model

### Backend Checks
- Audit write helper validates payload shape and redaction.
- Audit list helper enforces role-based access.
- Tenant admin access must use tenant membership role `owner` or `admin`.
- System admin access must use trusted system-admin metadata/checks.
- Frontend route guards are only a convenience for navigation; backend authorization is mandatory.

### RLS Direction
- Enable RLS on `public.audit_logs`.
- Permit select for:
  - system admin
  - tenant owner/admin for rows where `tenant_scope = 'tenant'` and `tenant_id` matches their tenant, including rows written by system admins against that tenant
- `platform` and `cross_tenant` rows are visible only to system admins.
- Do not permit update.
- Do not permit delete to app roles.
- Avoid raw insert grants; prefer the write helper.
- RLS select policy must not authorize tenant admins through `related_objects`; only first-class `tenant_id` on `tenant_scope = 'tenant'` rows controls tenant visibility.
- `audit_log_list` must apply the same visibility rule as RLS:
  - tenant admins cannot request `tenant_scope = 'platform'` or `tenant_scope = 'cross_tenant'`
  - tenant admins cannot override `tenant_id`
  - tenant admins cannot see rows where their tenant appears only inside `related_objects`
- System-admin-only rows may include other-tenant references in `related_objects`, but those rows must remain hidden from tenant admins.

## UI Direction

### Tenant Admin Audit Page
Route:
- `/auditLogs` or `/operationAudit`

Access:
- tenant owner/admin only

Filters:
- JST date range
- actor
- action group
- action
- status
- source
- target type/id
- keyword

Columns:
- occurred time
- actor
- action
- target
- status
- source
- change summary
- Rows should stay compact for high-volume review:
  - use single-line values where possible
  - avoid showing tenant id or other long identifiers directly in the table row unless they are the only available label
  - put long identifiers and full payload detail in the detail view

Pagination:
- Audit log tables must be multi-page, not a fixed first-page list.
- Use backend `limit` and `offset` filters.
- Default page size: 50 rows.
- Page-size choices: 25, 50, 100.
- The UI may fetch `pageSize + 1` rows to determine whether a next page exists when no total-count API is available.
- Changing filters must reset to page 1.
- Previous/next controls must be disabled while loading.

Detail drawer:
- target identifiers
- actor snapshot
- safe before/after/change summaries
- request/correlation id
- error detail when safe
- The audit detail surface may be implemented as a floating window instead of an inline drawer when the UI goal is rapid comparison across many log rows.
- Floating detail behavior:
  - opens when a row is selected
  - selecting another row updates the same floating window immediately
  - closes when the user presses `Esc`
  - does not reset filters, pagination, or scroll position
  - contains compact summary fields plus a scrollable JSON detail area

### System Admin Audit Page
Route:
- `/system-admin/audit`

Access:
- system admin only

Additional filters:
- tenant
- tenant scope
- platform-scoped events
- cross-tenant events
- actor-is-system-admin

Behavior:
- show system-admin actions clearly
- keep selected tenant context separate from audit filtering
- do not rely on "view as tenant" to authorize system audit access

## Security and Redaction
- Never store:
  - passwords
  - password hashes
  - access tokens
  - refresh tokens
  - authorization headers
  - service-role keys
  - invite links
  - recovery links
  - full raw request bodies
- Prefer ids and compact labels.
- Store email only when operationally useful.
- Summaries should capture what changed, not entire records.
- Error messages must be safe for the viewer role.

### Redaction Rules
- Redaction validation must walk JSON recursively through objects and arrays.
- Key checks must be case-insensitive and should normalize separators such as `_`, `-`, and spaces.
- Reject or redact keys matching sensitive patterns, including:
  - `password`
  - `passcode`
  - `secret`
  - `token`
  - `access_token`
  - `refresh_token`
  - `authorization`
  - `api_key`
  - `apikey`
  - `service_role`
  - `invite_link`
  - `recovery_link`
  - `password_hash`
  - `new_password`
  - `old_password`
- Do not rely only on exact key names; variants such as `newPassword`, `accessToken`, `refresh-token`, and `passwordHash` must be covered.
- `error_message` must be a curated safe message or sanitized business error. Raw exception messages from Auth, HTTP clients, or database internals must not be stored if they may include secrets or implementation details.
- `request_context` must not contain raw headers. If request tracing is needed, store only safe identifiers such as `request_id`, sanitized IP, user agent, and backend function name.

## Example Payloads

### Product Move
```json
{
  "tenant_id": "tenant uuid",
  "tenant_scope": "tenant",
  "action": "product_move.create",
  "action_group": "movement",
  "action_kind": "create",
  "source": "db_rpc",
  "source_name": "public.product_move",
  "status": "success",
  "target_type": "inv_movement",
  "target_id": "movement uuid",
  "target_label": "MV-2026-0001",
  "business_date": "2026-06-07",
  "change_summary": {
    "movement_at": "2026-06-07T10:00:00+09:00",
    "from_site_id": "uuid",
    "to_site_id": "uuid",
    "line_count": 2
  }
}
```

### User Delete
```json
{
  "tenant_id": "tenant uuid",
  "tenant_scope": "tenant",
  "action": "user.delete",
  "action_group": "user",
  "action_kind": "delete",
  "source": "edge_function",
  "source_name": "user-admin-action",
  "status": "success",
  "target_type": "auth_user",
  "target_id": "target user uuid",
  "target_label": "target@example.com",
  "change_summary": {
    "membership_deleted": true,
    "previous_role": "viewer"
  }
}
```

### Tenant Void
```json
{
  "tenant_id": "tenant uuid",
  "tenant_scope": "tenant",
  "action": "tenant.void",
  "action_group": "tenant",
  "action_kind": "void",
  "source": "edge_function",
  "source_name": "tenant-admin-action",
  "status": "success",
  "target_type": "tenant",
  "target_id": "tenant uuid",
  "target_label": "Tenant Name",
  "change_summary": {
    "previous_status": "active",
    "new_status": "void",
    "reason": "operator supplied reason"
  }
}
```

## Implementation Phases

### Phase 1: Foundation
- Add `public.audit_logs` DDL.
- Add `public.audit_log_write(jsonb)`.
- Add trusted audit writer role/grant model.
- Add non-PostgREST-exposed internal audit-wrapper schema and grant model for DB RPC instrumentation.
- Add `public.audit_log_list(jsonb)`.
- Add RLS policies.
- Add retention purge function.
- Add retention purge execute grants for maintenance-only callers.
- Add basic system-admin audit page list.

### Phase 2: User and Tenant Admin Events
- Instrument user admin Edge Functions.
- Instrument tenant create/void/status Edge Functions.
- Add tenant-admin audit page.
- Add login/password audit only after those flows have a backend-owned auth boundary.

### Phase 3: Business RPC Events
- For each audited DB RPC, choose one trusted caller pattern before adding audit writes:
  - call a `security definer` audit wrapper in the non-exposed internal schema from the existing RPC
  - convert the business RPC itself to `security definer` only if authorization behavior remains equivalent and is documented
- Instrument movement RPCs:
  - `product_produce`
  - `product_filling`
  - `product_move`
  - `batch_delete_rollback_execute`
- Instrument batch create/update/delete/archive flows.
- Instrument tax report create/update/delete/void/status flows.

### Phase 4: Hardening
- Add correlation id propagation across Edge Function/RPC payloads.
- Add detailed RLS/access tests.
- Add purge monitoring.
- Add export/archive only if compliance requires it.

## Validation Plan
- SQL:
  - syntax check new DDL and functions
  - verify every new `create or replace function` in `DB/function/*.sql` has a version comment
  - verify `audit_log_write` is not executable by `anon` or `authenticated`
  - verify `audit_log_write` execute grants exist only for trusted backend roles or trusted function owners
  - verify internal audit-wrapper schema is not exposed through Supabase/PostgREST RPC
  - verify internal audit-wrapper schema usage is not granted to `public` or `anon`
  - verify internal audit wrappers granted to `authenticated` are only in the non-exposed internal schema
  - verify direct frontend RPC calls cannot invoke internal audit wrappers
  - verify `security invoker` business RPCs do not require granting `audit_log_write` to `authenticated`
  - verify every audited DB RPC uses an approved trusted caller pattern
  - verify `audit_log_purge_expired` is not executable by `public`, `anon`, or `authenticated`
  - verify `audit_log_purge_expired` execute grants exist only for scheduled maintenance or trusted backend roles
  - verify raw table insert is not granted to app roles
  - verify forbidden JSON keys and sensitive key-pattern variants are rejected recursively and case-insensitively
  - verify unsafe raw `error_message` values are rejected or sanitized
  - verify tenant-affecting audit events require `tenant_id`, including system-admin and system-service events
  - verify `tenant_id` is null only for explicit `tenant_scope = 'platform'` rows
  - verify audit write failures are caught/ignored by business RPCs and Edge Functions
  - verify `business_date` is derived with JST rules when populated from a timestamp
  - verify retention purge uses `retain_until` and ignores rows with `legal_hold = true`
- Authorization:
  - system admin can list all rows
  - tenant owner/admin can list only own tenant rows, including system-admin actions against that tenant
  - tenant owner/admin cannot list platform-scoped or cross-tenant rows
  - tenant owner/admin cannot see system-admin-only rows by matching tenant references in `related_objects`
  - tenant user cannot list audit rows
  - cross-tenant rows are system-admin-only
  - application roles cannot update/delete rows
- Frontend:
  - type-check
  - lint changed files
  - manual browser check for tenant-admin and system-admin audit pages
- Regression:
  - audited RPCs still commit the business mutation when audit recording fails
  - Edge Functions still return business success when the business action succeeds but audit recording fails
  - audit failure behavior is fail-open and explicit for each command path

## Open Questions
- Should failed authorization attempts be visible to tenant admins, or only to system admins?
- Should system-scoped auth events with no tenant be retained longer than tenant-scoped business events?
- Should tax report export/download actions be logged in v1 or added after report mutation logging?
- Should retention be exactly 365 days, 400 days, or configurable per deployment?

## Final Decisions
- Use a new dedicated audit-log design.
- Use a durable single-table schema with typed fields for common filters and compact JSON fields for action-specific detail.
- Include event versioning, actor/tenant snapshots, primary target, parent target, related objects, backend request metadata, business date/period, before/after/change summaries, retention policy, retain-until, and legal-hold fields from the start.
- Do not use table-wired triggers in v1.
- Do not use frontend audit logging in v1.
- Use explicit audit writes from DB RPCs, Edge Functions, and system-maintenance paths only.
- Keep `audit_log_write` trusted-backend-only; do not grant it to `authenticated` for existing `security invoker` RPCs.
- Existing `security invoker` DB RPC instrumentation must use trusted audit wrappers in a non-PostgREST-exposed internal schema, or use explicitly reviewed `security definer` business RPCs with preserved authorization checks.
- Keep retention purge execution restricted to scheduled maintenance and trusted backend roles.
- Ignore audit recording errors; audit write failure must not rollback or block the business action.
- Treat `cross_tenant` and `platform` rows as system-admin-only; tenant admins see only tenant-scoped rows for their own tenant.
- Do not authorize tenant-admin visibility through tenant references inside `related_objects`.
- Login/password audit requires a backend-owned auth boundary; direct frontend Supabase Auth flows do not create audit rows.
- Use `timestamptz` for audit timestamps and JST-aware UI filtering.
- Default retention is 400 days.
