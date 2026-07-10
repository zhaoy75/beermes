create or replace function public.batch_step_complete_backflush_release(
  p_batch_step_id uuid,
  p_patch jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_patch jsonb;
  v_quality_checks_json jsonb;
  v_snapshot_json jsonb;
  v_planned_params jsonb;
  v_actual_params jsonb;
begin
  if p_batch_step_id is null then
    raise exception 'BSBCR001: p_batch_step_id is required';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_patch := coalesce(p_patch, '{}'::jsonb);

  if jsonb_typeof(v_patch) <> 'object' then
    raise exception 'BSBCR002: p_patch must be a JSON object';
  end if;

  select
    case
      when v_patch ? 'quality_checks_json' then coalesce(v_patch -> 'quality_checks_json', '[]'::jsonb)
      else coalesce(s.quality_checks_json, '[]'::jsonb)
    end,
    s.snapshot_json,
    s.planned_params,
    case
      when v_patch ? 'actual_params' then coalesce(v_patch -> 'actual_params', '{}'::jsonb)
      else coalesce(s.actual_params, '{}'::jsonb)
    end
    into v_quality_checks_json, v_snapshot_json, v_planned_params, v_actual_params
  from mes.batch_step s
  where s.tenant_id = v_tenant
    and s.id = p_batch_step_id;

  if v_quality_checks_json is null then
    raise exception 'BSBCR003: batch step not found';
  end if;

  if coalesce(jsonb_typeof(v_quality_checks_json), 'null') <> 'array' then
    raise exception 'BSBCR004: quality_checks_json must be an array';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(v_quality_checks_json) as check_row(value)
    where jsonb_typeof(check_row.value) = 'object'
      and lower(coalesce(check_row.value ->> 'required', 'false')) in ('true', 't', '1', 'yes', 'on')
      and (
        lower(coalesce(check_row.value ->> 'haccp', 'false')) in ('true', 't', '1', 'yes', 'on')
        or nullif(btrim(coalesce(check_row.value ->> 'haccp_ccp_id', '')), '') is not null
        or jsonb_typeof(check_row.value -> 'haccp') = 'object'
      )
      and nullif(btrim(coalesce(check_row.value ->> 'result_status', '')), '') is null
  ) then
    raise exception 'BSBCR005: required HACCP checks must be recorded before completion';
  end if;

  perform public._assert_batch_step_trace_completion(v_snapshot_json, v_planned_params, v_actual_params);

  return public.batch_step_complete_backflush(p_batch_step_id, v_patch);
end;
$$;
comment on function public.batch_step_complete_backflush_release(uuid, jsonb) is '{"version":3}';

revoke execute on function public.batch_step_complete_backflush_release(uuid, jsonb) from public, anon;
grant execute on function public.batch_step_complete_backflush_release(uuid, jsonb) to authenticated, service_role;
