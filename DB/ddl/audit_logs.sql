create schema if not exists audit_internal;

revoke all on schema audit_internal from public;
revoke all on schema audit_internal from anon;
revoke all on schema audit_internal from authenticated;

create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),

  event_schema_version integer not null default 1,
  occurred_at timestamptz not null default now(),
  recorded_at timestamptz not null default now(),

  tenant_id uuid null,
  tenant_code text null,
  tenant_name text null,
  tenant_scope text not null default 'tenant',

  actor_type text not null default 'user',
  actor_user_id uuid null,
  actor_email text null,
  actor_display_name text null,
  actor_tenant_role text null,
  actor_system_role text null,
  actor_is_system_admin boolean not null default false,

  action text not null,
  action_group text not null,
  action_kind text not null,
  severity text not null default 'info',
  source text not null,
  source_name text null,
  status text not null default 'success',

  target_type text null,
  target_id text null,
  target_label text null,
  business_date date null,
  business_period text null,

  parent_type text null,
  parent_id text null,
  parent_label text null,
  related_objects jsonb not null default '[]'::jsonb,

  request_id text null,
  correlation_id uuid not null default gen_random_uuid(),
  idempotency_key text null,
  session_id text null,
  ip_address inet null,
  user_agent text null,

  before_summary jsonb null,
  after_summary jsonb null,
  change_summary jsonb not null default '{}'::jsonb,
  metadata jsonb not null default '{}'::jsonb,

  error_code text null,
  error_message text null,

  retention_policy text not null default 'standard_400d',
  retain_until timestamptz not null default (now() + interval '400 days'),
  legal_hold boolean not null default false,
  archived_at timestamptz null,

  actor_context jsonb not null default '{}'::jsonb,
  request_context jsonb not null default '{}'::jsonb,

  constraint audit_logs_action_nonblank check (btrim(action) <> ''),
  constraint audit_logs_action_group_nonblank check (btrim(action_group) <> ''),
  constraint audit_logs_action_kind_nonblank check (btrim(action_kind) <> ''),
  constraint audit_logs_tenant_scope_check check (tenant_scope in ('tenant', 'platform', 'cross_tenant')),
  constraint audit_logs_actor_type_check check (actor_type in ('user', 'system', 'service_role', 'unknown')),
  constraint audit_logs_severity_check check (severity in ('info', 'warning', 'security', 'critical')),
  constraint audit_logs_source_check check (source in ('db_rpc', 'edge_function', 'system')),
  constraint audit_logs_status_check check (status in ('success', 'failure', 'blocked', 'started')),
  constraint audit_logs_tenant_scope_tenant_id_check check (
    (tenant_scope = 'tenant' and tenant_id is not null)
    or (tenant_scope = 'platform' and tenant_id is null)
    or tenant_scope = 'cross_tenant'
  ),
  constraint audit_logs_json_object_check check (
    (before_summary is null or jsonb_typeof(before_summary) = 'object')
    and (after_summary is null or jsonb_typeof(after_summary) = 'object')
    and jsonb_typeof(change_summary) = 'object'
    and jsonb_typeof(metadata) = 'object'
    and jsonb_typeof(actor_context) = 'object'
    and jsonb_typeof(request_context) = 'object'
  ),
  constraint audit_logs_related_objects_array_check check (jsonb_typeof(related_objects) = 'array'),
  constraint audit_logs_retain_until_check check (legal_hold = true or retain_until >= occurred_at)
);

create index if not exists idx_audit_logs_tenant_occurred
  on public.audit_logs (tenant_id, occurred_at desc);
create index if not exists idx_audit_logs_scope_occurred
  on public.audit_logs (tenant_scope, occurred_at desc);
create index if not exists idx_audit_logs_tenant_group_occurred
  on public.audit_logs (tenant_id, action_group, occurred_at desc);
create index if not exists idx_audit_logs_tenant_kind_occurred
  on public.audit_logs (tenant_id, action_kind, occurred_at desc);
create index if not exists idx_audit_logs_tenant_action_occurred
  on public.audit_logs (tenant_id, action, occurred_at desc);
create index if not exists idx_audit_logs_tenant_actor_occurred
  on public.audit_logs (tenant_id, actor_user_id, occurred_at desc);
create index if not exists idx_audit_logs_tenant_target_occurred
  on public.audit_logs (tenant_id, target_type, target_id, occurred_at desc);
create index if not exists idx_audit_logs_tenant_business_date_occurred
  on public.audit_logs (tenant_id, business_date, occurred_at desc);
create index if not exists idx_audit_logs_tenant_business_period_group_occurred
  on public.audit_logs (tenant_id, business_period, action_group, occurred_at desc);
create index if not exists idx_audit_logs_tenant_parent_occurred
  on public.audit_logs (tenant_id, parent_type, parent_id, occurred_at desc);
create index if not exists idx_audit_logs_correlation_id
  on public.audit_logs (correlation_id);
create index if not exists idx_audit_logs_request_id
  on public.audit_logs (request_id);
create index if not exists idx_audit_logs_source_occurred
  on public.audit_logs (source, source_name, occurred_at desc);
create index if not exists idx_audit_logs_status_occurred
  on public.audit_logs (status, occurred_at desc);
create index if not exists idx_audit_logs_retain_until_purge
  on public.audit_logs (retain_until)
  where legal_hold = false;

alter table public.audit_logs enable row level security;

drop policy if exists audit_logs_select_system_or_tenant_admin on public.audit_logs;
create policy audit_logs_select_system_or_tenant_admin
on public.audit_logs
for select
to authenticated
using (
  public.app_is_system_admin()
  or (
    tenant_scope = 'tenant'
    and tenant_id = nullif(auth.jwt() -> 'app_metadata' ->> 'tenant_id', '')::uuid
    and public.app_is_tenant_admin(tenant_id)
  )
);

revoke all on public.audit_logs from anon;
revoke all on public.audit_logs from authenticated;
grant select on public.audit_logs to authenticated;
grant all on public.audit_logs to service_role;

create table if not exists audit_internal.equipment_command_receipt (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  command_code text not null,
  request_key text not null,
  request_payload_hash text not null,
  result_json jsonb not null,
  primary_entity_type text null,
  primary_entity_id uuid null,
  created_at timestamptz not null default now(),
  completed_at timestamptz not null default now(),
  actor_user_id uuid null,
  constraint equipment_command_receipt_command_nonblank_ck
    check (btrim(command_code) <> ''),
  constraint equipment_command_receipt_key_nonblank_ck
    check (btrim(request_key) <> ''),
  constraint equipment_command_receipt_hash_nonblank_ck
    check (btrim(request_payload_hash) <> ''),
  constraint equipment_command_receipt_result_object_ck
    check (jsonb_typeof(result_json) = 'object'),
  constraint equipment_command_receipt_tenant_command_key_uq
    unique (tenant_id, command_code, request_key)
);

create index if not exists idx_equipment_command_receipt_tenant_created
  on audit_internal.equipment_command_receipt (tenant_id, created_at desc);

revoke all on audit_internal.equipment_command_receipt from public, anon, authenticated;
grant all on audit_internal.equipment_command_receipt to service_role;
