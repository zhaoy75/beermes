create or replace function public.audit_log_write(p_event jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_event jsonb;
  v_tenant_id uuid;
  v_tenant_scope text;
  v_tenant_code text;
  v_tenant_name text;
  v_actor_user_id uuid;
  v_actor_is_system_admin boolean;
  v_action text;
  v_action_group text;
  v_action_kind text;
  v_severity text;
  v_source text;
  v_source_name text;
  v_status text;
  v_related_objects jsonb;
  v_before_summary jsonb;
  v_after_summary jsonb;
  v_change_summary jsonb;
  v_metadata jsonb;
  v_actor_context jsonb;
  v_request_context jsonb;
  v_occurred_at timestamptz;
  v_recorded_at timestamptz;
  v_retain_until timestamptz;
  v_retention_policy text;
  v_legal_hold boolean;
  v_error_message text;
  v_has_sensitive_key boolean;
begin
  if p_event is null or jsonb_typeof(p_event) <> 'object' then
    raise exception 'AUD001: audit event must be a JSON object';
  end if;

  v_event := p_event;
  v_tenant_scope := lower(nullif(btrim(coalesce(v_event ->> 'tenant_scope', 'tenant')), ''));
  v_tenant_id := nullif(v_event ->> 'tenant_id', '')::uuid;
  v_action := nullif(btrim(v_event ->> 'action'), '');
  v_action_group := nullif(btrim(v_event ->> 'action_group'), '');
  v_action_kind := nullif(btrim(v_event ->> 'action_kind'), '');
  v_severity := lower(nullif(btrim(coalesce(v_event ->> 'severity', 'info')), ''));
  v_source := lower(nullif(btrim(v_event ->> 'source'), ''));
  v_source_name := nullif(btrim(v_event ->> 'source_name'), '');
  v_status := lower(nullif(btrim(coalesce(v_event ->> 'status', 'success')), ''));
  v_related_objects := coalesce(v_event -> 'related_objects', '[]'::jsonb);
  v_before_summary := v_event -> 'before_summary';
  v_after_summary := v_event -> 'after_summary';
  v_change_summary := coalesce(v_event -> 'change_summary', '{}'::jsonb);
  v_metadata := coalesce(v_event -> 'metadata', '{}'::jsonb);
  v_actor_context := coalesce(v_event -> 'actor_context', '{}'::jsonb);
  v_request_context := coalesce(v_event -> 'request_context', '{}'::jsonb);
  v_occurred_at := coalesce(nullif(v_event ->> 'occurred_at', '')::timestamptz, now());
  v_recorded_at := now();
  v_retention_policy := nullif(btrim(coalesce(v_event ->> 'retention_policy', 'standard_400d')), '');
  v_legal_hold := coalesce(nullif(v_event ->> 'legal_hold', '')::boolean, false);
  v_retain_until := coalesce(nullif(v_event ->> 'retain_until', '')::timestamptz, v_occurred_at + interval '400 days');
  v_error_message := nullif(v_event ->> 'error_message', '');

  if v_action is null or v_action_group is null or v_action_kind is null then
    raise exception 'AUD002: action, action_group, and action_kind are required';
  end if;

  if v_tenant_scope not in ('tenant', 'platform', 'cross_tenant') then
    raise exception 'AUD003: invalid tenant_scope';
  end if;
  if v_tenant_scope = 'tenant' and v_tenant_id is null then
    raise exception 'AUD004: tenant_id is required for tenant-scoped audit events';
  end if;
  if v_tenant_scope = 'platform' and v_tenant_id is not null then
    raise exception 'AUD005: tenant_id must be null for platform audit events';
  end if;
  if v_severity not in ('info', 'warning', 'security', 'critical') then
    raise exception 'AUD007: invalid severity';
  end if;
  if v_source not in ('db_rpc', 'edge_function', 'system') then
    raise exception 'AUD008: invalid source';
  end if;
  if v_status not in ('success', 'failure', 'blocked', 'started') then
    raise exception 'AUD009: invalid status';
  end if;
  if (v_before_summary is not null and jsonb_typeof(v_before_summary) <> 'object')
     or (v_after_summary is not null and jsonb_typeof(v_after_summary) <> 'object')
     or jsonb_typeof(v_change_summary) <> 'object'
     or jsonb_typeof(v_metadata) <> 'object'
     or jsonb_typeof(v_actor_context) <> 'object'
     or jsonb_typeof(v_request_context) <> 'object' then
    raise exception 'AUD010: audit summary/context payloads must be JSON objects';
  end if;
  if jsonb_typeof(v_related_objects) <> 'array' then
    raise exception 'AUD011: related_objects must be a JSON array';
  end if;
  if v_tenant_scope = 'cross_tenant' and jsonb_array_length(v_related_objects) = 0 then
    raise exception 'AUD006: cross_tenant audit events require related_objects';
  end if;
  if v_legal_hold = false and v_retain_until < v_occurred_at then
    raise exception 'AUD012: retain_until must be greater than or equal to occurred_at';
  end if;

  with recursive walk(value) as (
    select jsonb_build_object(
      'before_summary', coalesce(v_before_summary, '{}'::jsonb),
      'after_summary', coalesce(v_after_summary, '{}'::jsonb),
      'change_summary', v_change_summary,
      'metadata', v_metadata,
      'actor_context', v_actor_context,
      'request_context', v_request_context,
      'related_objects', v_related_objects
    )
    union all
    select child.value
    from walk w
    cross join lateral (
      select item.value
      from jsonb_each(
        case when jsonb_typeof(w.value) = 'object' then w.value else '{}'::jsonb end
      ) item
      union all
      select item.value
      from jsonb_array_elements(
        case when jsonb_typeof(w.value) = 'array' then w.value else '[]'::jsonb end
      ) item
    ) child
  ),
  keys as (
    select regexp_replace(lower(item.key), '[^a-z0-9]', '', 'g') as normalized_key
    from walk w
    cross join lateral jsonb_each(
      case when jsonb_typeof(w.value) = 'object' then w.value else '{}'::jsonb end
    ) item
  )
  select exists (
    select 1
    from keys
    where normalized_key like '%password%'
       or normalized_key like '%passcode%'
       or normalized_key like '%secret%'
       or normalized_key like '%token%'
       or normalized_key like '%authorization%'
       or normalized_key like '%apikey%'
       or normalized_key like '%servicerole%'
       or normalized_key like '%invitelink%'
       or normalized_key like '%recoverylink%'
  )
  into v_has_sensitive_key;

  if v_has_sensitive_key then
    raise exception 'AUD013: audit JSON contains sensitive key names';
  end if;

  if v_error_message is not null
     and v_error_message ~* '(password|token|authorization|service[ _-]?role|api[ _-]?key|secret)' then
    raise exception 'AUD014: audit error_message may contain sensitive content';
  end if;

  if v_tenant_id is not null then
    select t.tenant_code, t.name
    into v_tenant_code, v_tenant_name
    from public.tenants t
    where t.id = v_tenant_id;
  end if;

  v_actor_user_id := coalesce(nullif(v_event ->> 'actor_user_id', '')::uuid, auth.uid());
  v_actor_is_system_admin := coalesce(
    nullif(v_event ->> 'actor_is_system_admin', '')::boolean,
    public.app_is_system_admin()
  );

  insert into public.audit_logs (
    event_schema_version,
    occurred_at,
    recorded_at,
    tenant_id,
    tenant_code,
    tenant_name,
    tenant_scope,
    actor_type,
    actor_user_id,
    actor_email,
    actor_display_name,
    actor_tenant_role,
    actor_system_role,
    actor_is_system_admin,
    action,
    action_group,
    action_kind,
    severity,
    source,
    source_name,
    status,
    target_type,
    target_id,
    target_label,
    business_date,
    business_period,
    parent_type,
    parent_id,
    parent_label,
    related_objects,
    request_id,
    correlation_id,
    idempotency_key,
    session_id,
    ip_address,
    user_agent,
    before_summary,
    after_summary,
    change_summary,
    metadata,
    error_code,
    error_message,
    retention_policy,
    retain_until,
    legal_hold,
    archived_at,
    actor_context,
    request_context
  ) values (
    coalesce(nullif(v_event ->> 'event_schema_version', '')::integer, 1),
    v_occurred_at,
    v_recorded_at,
    v_tenant_id,
    coalesce(nullif(v_event ->> 'tenant_code', ''), v_tenant_code),
    coalesce(nullif(v_event ->> 'tenant_name', ''), v_tenant_name),
    v_tenant_scope,
    coalesce(nullif(v_event ->> 'actor_type', ''), 'user'),
    v_actor_user_id,
    nullif(v_event ->> 'actor_email', ''),
    nullif(v_event ->> 'actor_display_name', ''),
    nullif(v_event ->> 'actor_tenant_role', ''),
    nullif(v_event ->> 'actor_system_role', ''),
    v_actor_is_system_admin,
    v_action,
    v_action_group,
    v_action_kind,
    v_severity,
    v_source,
    v_source_name,
    v_status,
    nullif(v_event ->> 'target_type', ''),
    nullif(v_event ->> 'target_id', ''),
    nullif(v_event ->> 'target_label', ''),
    nullif(v_event ->> 'business_date', '')::date,
    nullif(v_event ->> 'business_period', ''),
    nullif(v_event ->> 'parent_type', ''),
    nullif(v_event ->> 'parent_id', ''),
    nullif(v_event ->> 'parent_label', ''),
    v_related_objects,
    nullif(v_event ->> 'request_id', ''),
    coalesce(nullif(v_event ->> 'correlation_id', '')::uuid, gen_random_uuid()),
    nullif(v_event ->> 'idempotency_key', ''),
    nullif(v_event ->> 'session_id', ''),
    nullif(v_event ->> 'ip_address', '')::inet,
    nullif(v_event ->> 'user_agent', ''),
    v_before_summary,
    v_after_summary,
    v_change_summary,
    v_metadata,
    nullif(v_event ->> 'error_code', ''),
    v_error_message,
    v_retention_policy,
    v_retain_until,
    v_legal_hold,
    nullif(v_event ->> 'archived_at', '')::timestamptz,
    v_actor_context,
    v_request_context
  )
  returning id into v_id;

  return v_id;
end;
$$;

comment on function public.audit_log_write(jsonb) is '{"version":1}';

revoke all on function public.audit_log_write(jsonb) from public;
revoke execute on function public.audit_log_write(jsonb) from anon;
revoke execute on function public.audit_log_write(jsonb) from authenticated;
grant execute on function public.audit_log_write(jsonb) to service_role;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'audit_writer') then
    grant execute on function public.audit_log_write(jsonb) to audit_writer;
  end if;
end $$;
