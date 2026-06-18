create or replace function public.audit_log_list(p_filter jsonb default '{}'::jsonb)
returns table (
  id uuid,
  occurred_at timestamptz,
  recorded_at timestamptz,
  tenant_id uuid,
  tenant_code text,
  tenant_name text,
  tenant_scope text,
  actor_type text,
  actor_user_id uuid,
  actor_email text,
  actor_display_name text,
  actor_tenant_role text,
  actor_system_role text,
  actor_is_system_admin boolean,
  action text,
  action_group text,
  action_kind text,
  severity text,
  source text,
  source_name text,
  status text,
  target_type text,
  target_id text,
  target_label text,
  business_date date,
  business_period text,
  parent_type text,
  parent_id text,
  parent_label text,
  related_objects jsonb,
  request_id text,
  correlation_id uuid,
  before_summary jsonb,
  after_summary jsonb,
  change_summary jsonb,
  metadata jsonb,
  error_code text,
  error_message text,
  retention_policy text,
  retain_until timestamptz
)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_filter jsonb := coalesce(p_filter, '{}'::jsonb);
  v_is_system_admin boolean;
  v_current_tenant_id uuid;
  v_current_tenant_text text;
  v_is_tenant_admin boolean := false;
  v_tenant_filter uuid;
  v_tenant_scope_filter text;
  v_from timestamptz;
  v_to timestamptz;
  v_limit integer;
  v_offset integer;
  v_keyword text;
  v_actor text;
begin
  if jsonb_typeof(v_filter) <> 'object' then
    raise exception 'AUL001: filter must be a JSON object';
  end if;

  v_is_system_admin := public.app_is_system_admin();
  v_current_tenant_text := nullif(auth.jwt() -> 'app_metadata' ->> 'tenant_id', '');
  if v_current_tenant_text ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_current_tenant_id := v_current_tenant_text::uuid;
  end if;
  if v_current_tenant_id is not null then
    v_is_tenant_admin := public.app_is_tenant_admin(v_current_tenant_id);
  end if;

  if not v_is_system_admin and not v_is_tenant_admin then
    raise exception 'AUL403: audit logs require system admin or tenant owner/admin access';
  end if;

  if v_is_system_admin and nullif(v_filter ->> 'tenant_id', '') is not null then
    v_tenant_filter := nullif(v_filter ->> 'tenant_id', '')::uuid;
  end if;

  v_tenant_scope_filter := nullif(v_filter ->> 'tenant_scope', '');
  if v_tenant_scope_filter is not null
     and v_tenant_scope_filter not in ('tenant', 'platform', 'cross_tenant') then
    raise exception 'AUL002: invalid tenant_scope filter';
  end if;

  if not v_is_system_admin then
    v_tenant_filter := v_current_tenant_id;
    v_tenant_scope_filter := 'tenant';
  end if;

  v_from := nullif(v_filter ->> 'from', '')::timestamptz;
  v_to := nullif(v_filter ->> 'to', '')::timestamptz;
  v_limit := least(greatest(coalesce(nullif(v_filter ->> 'limit', '')::integer, 100), 1), 500);
  v_offset := greatest(coalesce(nullif(v_filter ->> 'offset', '')::integer, 0), 0);
  v_keyword := nullif(btrim(v_filter ->> 'keyword'), '');
  v_actor := nullif(btrim(v_filter ->> 'actor'), '');

  return query
  select
    al.id,
    al.occurred_at,
    al.recorded_at,
    al.tenant_id,
    al.tenant_code,
    al.tenant_name,
    al.tenant_scope,
    al.actor_type,
    al.actor_user_id,
    al.actor_email,
    al.actor_display_name,
    al.actor_tenant_role,
    al.actor_system_role,
    al.actor_is_system_admin,
    al.action,
    al.action_group,
    al.action_kind,
    al.severity,
    al.source,
    al.source_name,
    al.status,
    al.target_type,
    al.target_id,
    al.target_label,
    al.business_date,
    al.business_period,
    al.parent_type,
    al.parent_id,
    al.parent_label,
    al.related_objects,
    al.request_id,
    al.correlation_id,
    al.before_summary,
    al.after_summary,
    al.change_summary,
    al.metadata,
    al.error_code,
    al.error_message,
    al.retention_policy,
    al.retain_until
  from public.audit_logs al
  where (v_tenant_filter is null or al.tenant_id = v_tenant_filter)
    and (v_tenant_scope_filter is null or al.tenant_scope = v_tenant_scope_filter)
    and (v_from is null or al.occurred_at >= v_from)
    and (v_to is null or al.occurred_at < v_to)
    and (nullif(v_filter ->> 'actor_type', '') is null or al.actor_type = v_filter ->> 'actor_type')
    and (nullif(v_filter ->> 'actor_user_id', '') is null or al.actor_user_id = (v_filter ->> 'actor_user_id')::uuid)
    and (
      v_actor is null
      or al.actor_email ilike '%' || v_actor || '%'
      or al.actor_display_name ilike '%' || v_actor || '%'
      or al.actor_user_id::text ilike '%' || v_actor || '%'
      or al.actor_type ilike '%' || v_actor || '%'
    )
    and (nullif(v_filter ->> 'action_group', '') is null or al.action_group = v_filter ->> 'action_group')
    and (nullif(v_filter ->> 'action_kind', '') is null or al.action_kind = v_filter ->> 'action_kind')
    and (nullif(v_filter ->> 'action', '') is null or al.action = v_filter ->> 'action')
    and (nullif(v_filter ->> 'status', '') is null or al.status = v_filter ->> 'status')
    and (nullif(v_filter ->> 'source', '') is null or al.source = v_filter ->> 'source')
    and (nullif(v_filter ->> 'source_name', '') is null or al.source_name = v_filter ->> 'source_name')
    and (nullif(v_filter ->> 'target_type', '') is null or al.target_type = v_filter ->> 'target_type')
    and (nullif(v_filter ->> 'target_id', '') is null or al.target_id = v_filter ->> 'target_id')
    and (nullif(v_filter ->> 'business_date', '') is null or al.business_date = (v_filter ->> 'business_date')::date)
    and (nullif(v_filter ->> 'business_period', '') is null or al.business_period = v_filter ->> 'business_period')
    and (nullif(v_filter ->> 'parent_type', '') is null or al.parent_type = v_filter ->> 'parent_type')
    and (nullif(v_filter ->> 'parent_id', '') is null or al.parent_id = v_filter ->> 'parent_id')
    and (nullif(v_filter ->> 'severity', '') is null or al.severity = v_filter ->> 'severity')
    and (nullif(v_filter ->> 'retention_policy', '') is null or al.retention_policy = v_filter ->> 'retention_policy')
    and (nullif(v_filter ->> 'legal_hold', '') is null or al.legal_hold = (v_filter ->> 'legal_hold')::boolean)
    and (
      v_keyword is null
      or al.action ilike '%' || v_keyword || '%'
      or al.action_group ilike '%' || v_keyword || '%'
      or al.action_kind ilike '%' || v_keyword || '%'
      or al.actor_email ilike '%' || v_keyword || '%'
      or al.actor_display_name ilike '%' || v_keyword || '%'
      or al.actor_user_id::text ilike '%' || v_keyword || '%'
      or al.tenant_name ilike '%' || v_keyword || '%'
      or al.tenant_code ilike '%' || v_keyword || '%'
      or al.status ilike '%' || v_keyword || '%'
      or al.target_label ilike '%' || v_keyword || '%'
      or al.target_id ilike '%' || v_keyword || '%'
      or al.target_type ilike '%' || v_keyword || '%'
      or al.source ilike '%' || v_keyword || '%'
      or al.source_name ilike '%' || v_keyword || '%'
    )
  order by al.occurred_at desc, al.id desc
  limit v_limit
  offset v_offset;
end;
$$;

comment on function public.audit_log_list(jsonb) is '{"version":2}';

revoke all on function public.audit_log_list(jsonb) from public;
revoke execute on function public.audit_log_list(jsonb) from anon;
grant execute on function public.audit_log_list(jsonb) to authenticated;
grant execute on function public.audit_log_list(jsonb) to service_role;
