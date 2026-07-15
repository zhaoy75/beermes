create or replace function public.batch_step_save_execution(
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
  v_actor_user_id uuid;
  v_patch jsonb;
  v_batch_id uuid;
  v_step_no integer;
  v_previous_status text;
  v_target_status text;
  v_started_at timestamptz;
  v_ended_at timestamptz;
  v_notes text;
  v_actual_params jsonb;
  v_quality_checks_json jsonb;
  v_snapshot_json jsonb;
  v_planned_params jsonb;
  v_auto_ready_next_step boolean;
  v_next_step_id uuid;
  v_next_step_status text;
  v_all_steps_terminal boolean;
  v_event_type mes.execution_event_type;
  v_expected_row_version bigint;
  v_current_row_version bigint;
  v_new_row_version bigint;
begin
  if p_batch_step_id is null then
    raise exception 'BSSE001: p_batch_step_id is required';
  end if;

  v_tenant := public._assert_tenant();
  v_actor_user_id := auth.uid();
  v_patch := coalesce(p_patch, '{}'::jsonb);

  if jsonb_typeof(v_patch) <> 'object' then
    raise exception 'BSSE002: p_patch must be a JSON object';
  end if;

  v_expected_row_version := nullif(btrim(coalesce(v_patch ->> 'expected_row_version', '')), '')::bigint;
  if v_expected_row_version is null then
    raise exception 'BSSE011: expected_row_version is required';
  end if;

  select s.batch_id
    into v_batch_id
  from mes.batch_step s
  where s.tenant_id = v_tenant
    and s.id = p_batch_step_id;

  if v_batch_id is null then
    raise exception 'BSSE003: batch step not found';
  end if;

  perform public._assert_live_batch_for_write(v_batch_id);

  select
    s.batch_id,
    s.step_no,
    s.status::text,
    s.started_at,
    s.ended_at,
    s.notes,
    s.actual_params,
    s.quality_checks_json,
    s.snapshot_json,
    s.planned_params,
    s.row_version
    into
      v_batch_id,
      v_step_no,
      v_previous_status,
      v_started_at,
      v_ended_at,
      v_notes,
      v_actual_params,
      v_quality_checks_json,
      v_snapshot_json,
      v_planned_params,
      v_current_row_version
  from mes.batch_step s
  where s.tenant_id = v_tenant
    and s.id = p_batch_step_id
  for update;

  if not found then
    raise exception 'BSSE003: batch step not found';
  end if;

  if v_current_row_version <> v_expected_row_version then
    raise exception 'BSSE409: stale batch step row version';
  end if;

  v_target_status := coalesce(nullif(btrim(coalesce(v_patch ->> 'status', '')), ''), v_previous_status);

  if v_target_status not in ('open', 'ready', 'in_progress', 'hold', 'completed', 'skipped', 'cancelled') then
    raise exception 'BSSE004: invalid target status %', v_target_status;
  end if;

  if v_previous_status in ('completed', 'skipped', 'cancelled')
     and v_target_status <> v_previous_status then
    raise exception 'BSSE005: terminal step status % cannot transition to %', v_previous_status, v_target_status;
  end if;

  if v_target_status <> v_previous_status then
    if v_previous_status = 'open'
       and v_target_status not in ('ready', 'in_progress', 'skipped', 'cancelled') then
      raise exception 'BSSE006: invalid transition from % to %', v_previous_status, v_target_status;
    elsif v_previous_status = 'ready'
       and v_target_status not in ('in_progress', 'hold', 'skipped', 'cancelled') then
      raise exception 'BSSE006: invalid transition from % to %', v_previous_status, v_target_status;
    elsif v_previous_status = 'in_progress'
       and v_target_status not in ('hold', 'completed', 'skipped', 'cancelled') then
      raise exception 'BSSE006: invalid transition from % to %', v_previous_status, v_target_status;
    elsif v_previous_status = 'hold'
       and v_target_status not in ('in_progress', 'skipped', 'cancelled') then
      raise exception 'BSSE006: invalid transition from % to %', v_previous_status, v_target_status;
    end if;
  end if;

  if v_patch ? 'started_at' then
    v_started_at := case
      when nullif(btrim(coalesce(v_patch ->> 'started_at', '')), '') is null then null
      else (v_patch ->> 'started_at')::timestamptz
    end;
  end if;

  if v_patch ? 'ended_at' then
    v_ended_at := case
      when nullif(btrim(coalesce(v_patch ->> 'ended_at', '')), '') is null then null
      else (v_patch ->> 'ended_at')::timestamptz
    end;
  end if;

  if v_patch ? 'notes' then
    v_notes := nullif(v_patch ->> 'notes', '');
  end if;

  if v_patch ? 'actual_params' then
    if coalesce(jsonb_typeof(v_patch -> 'actual_params'), 'null') not in ('object', 'null') then
      raise exception 'BSSE007: actual_params must be a JSON object';
    end if;
    v_actual_params := coalesce(v_patch -> 'actual_params', '{}'::jsonb);
  end if;

  if v_patch ? 'quality_checks_json' then
    if coalesce(jsonb_typeof(v_patch -> 'quality_checks_json'), 'null') not in ('array', 'null') then
      raise exception 'BSSE008: quality_checks_json must be a JSON array';
    end if;
    v_quality_checks_json := coalesce(v_patch -> 'quality_checks_json', '[]'::jsonb);
  end if;

  if v_target_status = 'in_progress' and v_started_at is null then
    v_started_at := now();
  end if;

  if v_target_status in ('completed', 'skipped', 'cancelled') and v_ended_at is null then
    v_ended_at := now();
  end if;

  if v_started_at is not null and v_ended_at is not null and v_started_at > v_ended_at then
    raise exception 'BSSE009: started_at must be earlier than or equal to ended_at';
  end if;

  if v_target_status = 'completed' and exists (
    select 1
    from jsonb_array_elements(coalesce(v_quality_checks_json, '[]'::jsonb)) as check_row(value)
    where jsonb_typeof(check_row.value) = 'object'
      and (
        lower(coalesce(check_row.value ->> 'required', 'false')) in ('true', 't', '1', 'yes', 'on')
      )
      and (
        lower(coalesce(check_row.value ->> 'haccp', 'false')) in ('true', 't', '1', 'yes', 'on')
        or nullif(btrim(coalesce(check_row.value ->> 'haccp_ccp_id', '')), '') is not null
        or jsonb_typeof(check_row.value -> 'haccp') = 'object'
      )
      and nullif(btrim(coalesce(check_row.value ->> 'result_status', '')), '') is null
  ) then
    raise exception 'BSSE010: required HACCP checks must be recorded before completion';
  end if;

  if v_target_status = 'completed' then
    perform public._assert_batch_step_trace_completion(v_snapshot_json, v_planned_params, v_actual_params);
  end if;

  perform public._batch_step_material_consumption_assert_complete(
    v_tenant,
    p_batch_step_id,
    v_target_status
  );

  v_auto_ready_next_step := coalesce((v_patch ->> 'auto_ready_next_step')::boolean, true);

  update mes.batch_step s
     set status = v_target_status::mes.batch_step_status,
         started_at = v_started_at,
         ended_at = v_ended_at,
         notes = v_notes,
         actual_params = coalesce(v_actual_params, '{}'::jsonb),
         quality_checks_json = coalesce(v_quality_checks_json, '[]'::jsonb),
         updated_by = v_actor_user_id,
         updated_at = now()
   where s.tenant_id = v_tenant
     and s.id = p_batch_step_id
  returning s.row_version into v_new_row_version;

  if v_auto_ready_next_step
     and v_previous_status not in ('completed', 'skipped', 'cancelled')
     and v_target_status in ('completed', 'skipped', 'cancelled') then
    select s.id, s.status::text
      into v_next_step_id, v_next_step_status
    from mes.batch_step s
    where s.tenant_id = v_tenant
      and s.batch_id = v_batch_id
      and s.step_no > v_step_no
    order by s.step_no
    limit 1
    for update;

    if v_next_step_id is not null and v_next_step_status = 'open' then
      update mes.batch_step s
         set status = 'ready',
             updated_by = v_actor_user_id,
             updated_at = now()
       where s.tenant_id = v_tenant
         and s.id = v_next_step_id;
    end if;
  end if;

  if v_target_status = 'in_progress' then
    update public.mes_batches b
       set status = 'in_progress'
     where b.tenant_id = v_tenant
       and b.id = v_batch_id
       and b.status in ('planned', 'ready', 'hold');
  elsif v_target_status = 'hold' then
    update public.mes_batches b
       set status = 'hold'
     where b.tenant_id = v_tenant
       and b.id = v_batch_id
       and b.status <> 'finished';
  elsif v_target_status in ('completed', 'skipped', 'cancelled') then
    select not exists (
      select 1
      from mes.batch_step s
      where s.tenant_id = v_tenant
        and s.batch_id = v_batch_id
        and s.status::text not in ('completed', 'skipped', 'cancelled')
    ) into v_all_steps_terminal;

    if v_all_steps_terminal then
      update public.mes_batches b
         set status = 'finished',
             actual_end = coalesce(b.actual_end, v_ended_at)
       where b.tenant_id = v_tenant
         and b.id = v_batch_id;
    end if;
  end if;

  if v_target_status <> v_previous_status then
    v_event_type := case
      when v_target_status = 'in_progress' and v_previous_status = 'hold' then 'resume'::mes.execution_event_type
      when v_target_status = 'in_progress' then 'start'::mes.execution_event_type
      when v_target_status = 'hold' then 'pause'::mes.execution_event_type
      when v_target_status = 'completed' then 'complete'::mes.execution_event_type
      else 'comment'::mes.execution_event_type
    end;

    insert into mes.batch_execution_log (
      tenant_id,
      batch_id,
      batch_step_id,
      event_type,
      event_at,
      actor_user_id,
      event_data,
      comment
    ) values (
      v_tenant,
      v_batch_id,
      p_batch_step_id,
      v_event_type,
      coalesce(v_ended_at, v_started_at, now()),
      v_actor_user_id,
      jsonb_build_object(
        'source', 'batch_step_save_execution',
        'previous_status', v_previous_status,
        'target_status', v_target_status
      ),
      null
    );
  end if;

  return jsonb_build_object(
    'batch_id', v_batch_id,
    'batch_step_id', p_batch_step_id,
    'previous_status', v_previous_status,
    'status', v_target_status,
    'next_step_id', v_next_step_id,
    'next_step_status', v_next_step_status,
    'row_version', v_new_row_version
  );
end;
$$;
comment on function public.batch_step_save_execution(uuid, jsonb) is '{"version":6}';
revoke execute on function public.batch_step_save_execution(uuid, jsonb) from public, anon;
grant execute on function public.batch_step_save_execution(uuid, jsonb) to authenticated, service_role;
