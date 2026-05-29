# User Operation Log Grand Design

## Goal
- Trace who did what, when, from where, and against which business object for important user operations.
- Support tenant administrators investigating day-to-day operations and system administrators investigating cross-tenant support/security issues.
- Preserve enough evidence for audit without leaking secrets or duplicating full business records.

## Scope
- Capture user-facing operations from:
  - Vue route/view activity
  - Supabase table/RPC mutations
  - Supabase Edge Function admin actions
  - high-value database workflows such as movements, rollbacks, batch operations, tax report actions, master-data edits, and user administration
- Provide search/list UI for tenant admins and system admins.
- Use full operational timestamps (`timestamptz`) per `docs/domain/date-and-time.md`.

## Non-Goals
- Do not replace domain history tables:
  - `inv_movements`, `inv_movement_lines`, `lot_edge`, MES batch records, and tax report audit rows remain the source of business truth.
- Do not record passwords, tokens, service role keys, invite/recovery links, raw authorization headers, or full request bodies by default.
- Do not provide screen replay, mouse tracking, or keystroke logging.
- Do not guarantee audit capture for failed client-side validation that never reaches the backend, except optional UI telemetry.

## Current System Context
- Frontend is Vue/Vite under `beeradmin_tail`.
- Authentication and tenant context come from Supabase Auth JWT app metadata:
  - `app_metadata.tenant_id`
  - `app_metadata.system_role`
  - `app_metadata.is_system_admin`
- Tenant admin checks already use `tenant_members.role in ('owner', 'admin')`.
- There is an existing system-admin audit route placeholder at `/system-admin/audit`.
- Admin-only user operations already pass through `supabase/supabase/functions/user-admin-action/index.ts`.
- Business writes are heavily represented by PostgreSQL functions in `DB/function/*.sql`.
- Existing DB function changes must follow `docs/db/stored-function-versioning.md`.

## Design Principles
- Backend committed mutations are authoritative.
- Frontend events are useful for navigation/support context, but they are not legal proof of a committed mutation.
- Logs are append-only. Corrections are represented by additional log rows, not updates.
- Store compact structured metadata and stable references, not full domain objects.
- Every row is tenant-scoped unless it is a system-admin event that intentionally has no tenant.
- Event creation must be best-effort only where failure would block non-critical telemetry; for critical mutation logs, write inside the same transaction as the business operation.

## Event Taxonomy
- `view`: user opened a major page or detail view.
- `create`: user created a business object.
- `update`: user changed a business object or setting.
- `delete`: user physically deleted an object.
- `void`: user cancelled/voided a business record while preserving history.
- `rollback`: user reversed a movement or batch operation.
- `approve`: user approved/submitted a controlled record.
- `export`: user generated or downloaded an external artifact.
- `auth`: login/logout/password/invite lifecycle events where available.
- `admin`: tenant or system administration actions.
- `error`: backend rejected a requested operation after authorization or validation.

## Proposed Data Model

### Table: `public.user_operation_logs`
```sql
create table public.user_operation_logs (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid,
  actor_user_id uuid,
  actor_email text,
  actor_role text,
  actor_is_system_admin boolean not null default false,
  event_type text not null,
  action text not null,
  status text not null default 'success',
  source text not null,
  route_path text,
  edge_function text,
  rpc_name text,
  object_type text,
  object_id text,
  object_label text,
  correlation_id uuid not null default gen_random_uuid(),
  request_id text,
  ip_address inet,
  user_agent text,
  before_summary jsonb,
  after_summary jsonb,
  metadata jsonb not null default '{}'::jsonb,
  error_code text,
  error_message text,
  occurred_at timestamptz not null default now()
);
```

### Constraints
- `event_type` should be constrained to the taxonomy above.
- `status` should be constrained to `success`, `failure`, `blocked`, or `started`.
- `source` should be constrained to `frontend`, `edge_function`, `db_rpc`, `db_trigger`, or `system`.
- `tenant_id` is required unless `actor_is_system_admin = true` and the event is intentionally cross-tenant.
- `before_summary`, `after_summary`, and `metadata` must be JSON objects.

### Indexes
- `(tenant_id, occurred_at desc)`
- `(tenant_id, actor_user_id, occurred_at desc)`
- `(tenant_id, object_type, object_id, occurred_at desc)`
- `(tenant_id, event_type, occurred_at desc)`
- `(correlation_id)`
- Optional GIN index on `metadata` only after a real search need exists.

### Retention
- Default v1 retention: 400 days for tenant operation logs.
- Keep security/admin events longer if required by operations policy.
- Archive/export before purge if compliance requires it.

## Capture Architecture

### Frontend Capture
- Add a small client logger such as `beeradmin_tail/src/lib/operationLog.ts`.
- Capture:
  - route/page view for important pages
  - export button clicks
  - user-confirmed destructive dialog intent
  - client-side validation failure only when useful for support
- Send via a lightweight RPC or Edge Function.
- Include:
  - route path/name
  - page/component identifier
  - object type/id when visible in route or page model
  - generated `correlation_id`
- Do not send:
  - passwords
  - full form payloads
  - tokens
  - personally sensitive notes unless explicitly summarized.

### Edge Function Capture
- Instrument Edge Functions that perform privileged or external side effects.
- First target:
  - `user-admin-action`
  - `invite-member`
  - `accept-invitation`
  - `set-tenant`
- Log success and controlled failure paths.
- For `user-admin-action`, record:
  - action
  - target user/invitation id
  - old/new role where applicable
  - result flags such as membership deleted, invitation revoked, auth user deleted
- Never log invite links, recovery links, tokens, or service-role details.

### Database RPC Capture
- Add a helper function:
```sql
create or replace function public.log_user_operation(p_event jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
-- validate tenant, actor, enum values, and redacted JSON shape;
-- insert into public.user_operation_logs;
-- return id;
$$;
comment on function public.log_user_operation(jsonb) is '{"version":1}';
```
- Business functions call this helper after successful mutation, inside the same transaction.
- High-priority RPCs:
  - `public.product_move(jsonb)`
  - `public.product_produce(jsonb)`
  - `public.product_filling(jsonb)`
  - rollback functions
  - `public.batch_create(...)`
  - `public.batch_save(...)`
  - `public.batch_archive_or_delete(...)`
  - tax report generate/status/void/delete-draft functions
  - batch delete rollback preview/execute functions
- Use the existing JWT tenant assertion pattern from `public._assert_tenant()`.
- Use `auth.uid()` as the actor when available.

### Trigger Capture
- Use triggers only for generic master-data changes where writes happen through direct Supabase table APIs.
- Avoid broad trigger logging for hot inventory tables until volume and performance are measured.
- Trigger logs should store table name, primary key, changed columns, and compact before/after summaries.

## Correlation IDs
- The frontend generates a `correlation_id` for each user command.
- The same id is passed into Edge Function/RPC payload metadata where practical.
- Backend log rows created from the same user action use that same id.
- If no id is supplied, backend generates one.
- This allows one operation to show:
  - UI intent
  - Edge Function/RPC execution
  - DB mutation result
  - export/download completion

## Security and RLS
- Insert:
  - authenticated users may insert only their own frontend logs through controlled RPC, not raw table writes.
  - DB/Edge privileged paths may insert through service role or `security definer` helper.
- Select:
  - tenant `owner/admin` can view logs for their tenant.
  - regular users can optionally view their own logs if product needs it; default v1 should not expose this.
  - system admins can view all tenant logs and system-scope logs.
- Update/delete:
  - no application role can update/delete log rows.
  - retention purge runs only through a controlled maintenance job.
- Redaction:
  - reject keys such as `password`, `token`, `authorization`, `apikey`, `service_role`, `recovery_link`, `invite_link`.
  - store email only where operationally useful; prefer actor id and target id for normal queries.

## UI Design

### Tenant Admin Page
- Add tenant route: `/operationLogs` or `/auditLogs`.
- Required admin meta: `requiresAdmin: true`.
- Filters:
  - date/time range
  - actor
  - event type
  - action
  - status
  - object type/id
  - free text over object label/error summary
- Table columns:
  - occurred time
  - actor
  - action
  - object
  - status
  - source
  - route/RPC/function
- Detail drawer:
  - summaries
  - metadata
  - correlation timeline
  - error detail when safe

### System Admin Page
- Reuse existing placeholder `SystemAdminAuditPage.vue`.
- Add tenant filter and cross-tenant search.
- Show system-admin events clearly so support activity is distinguishable from tenant user activity.

## Event Naming
- Use stable action names in snake_case:
  - `product_move.create`
  - `product_move.rollback`
  - `product_filling.create`
  - `batch.create`
  - `batch.update`
  - `batch.archive`
  - `batch.delete_rollback.execute`
  - `tax_report.generate`
  - `tax_report.submit`
  - `tax_report.approve`
  - `tax_report.void`
  - `user.invite`
  - `user.role_update`
  - `user.delete`
  - `user.reset_password`
  - `master.site.update`
  - `master.package.update`
  - `export.filling_report_excel`

## Payload Shape Examples

### Product movement
```json
{
  "event_type": "create",
  "action": "product_move.create",
  "source": "db_rpc",
  "rpc_name": "public.product_move",
  "object_type": "inv_movement",
  "object_id": "movement uuid",
  "object_label": "doc_no",
  "after_summary": {
    "doc_no": "MV-2026-0001",
    "movement_at": "2026-05-28T10:20:00+09:00",
    "line_count": 3
  },
  "metadata": {
    "from_site_id": "uuid",
    "to_site_id": "uuid"
  }
}
```

### User admin action
```json
{
  "event_type": "admin",
  "action": "user.role_update",
  "source": "edge_function",
  "edge_function": "user-admin-action",
  "object_type": "tenant_member",
  "object_id": "target user uuid",
  "before_summary": { "role": "viewer" },
  "after_summary": { "role": "editor" }
}
```

## Implementation Phases

### Phase 1: Foundation
- Add `user_operation_logs` DDL.
- Add `public.log_user_operation(jsonb)`.
- Add read RPC/view for tenant-admin log list.
- Wire `SystemAdminAuditPage.vue` to real data.
- Instrument `user-admin-action` because it is privileged and already centralized.

### Phase 2: High-Value Business Mutations
- Instrument movement, filling, produce, rollback, batch archive/delete, and tax report RPCs.
- Add correlation id support to frontend command payloads where compatible.
- Add tenant admin log page.

### Phase 3: Master Data and Exports
- Add trigger/helper logging for master pages that write directly to tables.
- Add explicit export logs for Excel/XML/report download flows.
- Add object timeline links from business detail pages.

### Phase 4: Retention and Operations
- Add retention job.
- Add archived export if needed.
- Add monitoring for log insert failures and table growth.

## Validation Plan
- Database:
  - SQL syntax check for new DDL/functions.
  - Verify function comments use `{"version":1}` for new functions.
  - RLS tests for tenant admin, tenant non-admin, system admin, and cross-tenant denial.
  - Insert tests for redaction and enum validation.
- Edge Functions:
  - Unit or local invocation tests for success/failure logs.
  - Verify secrets and links are not logged.
- Frontend:
  - Type-check.
  - Lint changed files.
  - Manual browser check for tenant admin/system admin audit pages.
- Regression:
  - Existing business RPCs still commit/rollback atomically with their operation log rows.

## Open Questions
- Exact retention period: 400 days is proposed, but compliance may require a different value.
- Whether regular users should see their own operation history.
- Whether failed authorization attempts should be visible to tenant admins or only system admins.
- Whether export/download logs need immutable file hashes for tax-facing artifacts.

## Final Decisions
- Keep operation logging separate from domain history.
- Use backend capture for committed mutations and frontend capture only for context.
- Store compact summaries and references, not full before/after records.
- Build first around privileged admin actions and high-value business RPCs.
