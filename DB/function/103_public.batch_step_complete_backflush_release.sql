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
  v_expected_batch_row_version bigint;
  v_current_batch_row_version bigint;
  v_result jsonb;
  v_movement_id uuid;
  v_claimed_count integer := 0;
begin
  if p_batch_step_id is null then
    raise exception 'BSBCR001: p_batch_step_id is required';
  end if;

  v_tenant := public._assert_tenant();
  v_patch := coalesce(p_patch, '{}'::jsonb);

  if jsonb_typeof(v_patch) <> 'object' then
    raise exception 'BSBCR002: p_patch must be a JSON object';
  end if;

  v_expected_batch_row_version := nullif(
    btrim(coalesce(v_patch ->> 'expected_batch_row_version', '')),
    ''
  )::bigint;
  if v_expected_batch_row_version is null then
    raise exception 'BSBCR006: expected_batch_row_version is required';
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
    end,
    b.row_version
    into v_quality_checks_json, v_snapshot_json, v_planned_params, v_actual_params,
      v_current_batch_row_version
  from mes.batch_step s
  join public.mes_batches b
    on b.tenant_id = s.tenant_id
   and b.id = s.batch_id
  where s.tenant_id = v_tenant
    and s.id = p_batch_step_id
  for update of b;

  if v_quality_checks_json is null then
    raise exception 'BSBCR003: batch step not found';
  end if;

  if v_current_batch_row_version <> v_expected_batch_row_version then
    raise exception 'BSBCR409: stale batch row version';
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

  v_result := public.batch_step_complete_backflush(p_batch_step_id, v_patch);
  v_movement_id := nullif(v_result ->> 'movement_id', '')::uuid;

  update mes.batch_material_actual actual
     set inventory_issue_movement_id = v_movement_id,
         inventory_posted_at = movement.movement_at
    from public.inv_movements movement
   where actual.tenant_id = v_tenant
     and actual.batch_step_id = p_batch_step_id
     and actual.actual_qty > 0
     and actual.inventory_issue_movement_id is null
     and movement.tenant_id = v_tenant
     and movement.id = v_movement_id
     and movement.doc_type = 'production_issue'
     and movement.status = 'posted';
  get diagnostics v_claimed_count = row_count;

  perform public._batch_step_material_consumption_assert_complete(
    v_tenant,
    p_batch_step_id,
    'completed'
  );

  select batch.row_version into v_current_batch_row_version
  from mes.batch_step step
  join public.mes_batches batch
    on batch.tenant_id = step.tenant_id and batch.id = step.batch_id
  where step.tenant_id = v_tenant and step.id = p_batch_step_id;

  return v_result || jsonb_build_object(
    'inventory_claimed_count', v_claimed_count,
    'batch_row_version', v_current_batch_row_version
  );
end;
$$;
comment on function public.batch_step_complete_backflush_release(uuid, jsonb) is '{"version":6}';

revoke execute on function public.batch_step_complete_backflush_release(uuid, jsonb) from public, anon;
grant execute on function public.batch_step_complete_backflush_release(uuid, jsonb) to authenticated, service_role;
revoke execute on function public.batch_step_complete_backflush(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.batch_step_complete_backflush(uuid, jsonb) to service_role;
