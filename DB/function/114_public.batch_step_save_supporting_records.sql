create or replace function public.batch_step_save_execution_logs(
  p_batch_step_id uuid,
  p_doc jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_batch_id uuid;
  v_expected_version bigint;
  v_current_version bigint;
  v_new_version bigint;
  v_rows jsonb;
  v_row jsonb;
  v_id uuid;
  v_saved_count integer := 0;
begin
  if p_batch_step_id is null then raise exception 'BSLOG001: batch step id is required'; end if;
  if jsonb_typeof(coalesce(p_doc, '{}'::jsonb)) <> 'object' then raise exception 'BSLOG002: payload must be an object'; end if;

  v_tenant := public._assert_tenant();
  v_actor := auth.uid();
  v_expected_version := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  v_rows := coalesce(p_doc -> 'rows', '[]'::jsonb);
  if v_expected_version is null then raise exception 'BSLOG003: expected_row_version is required'; end if;
  if jsonb_typeof(v_rows) <> 'array' then raise exception 'BSLOG004: rows must be an array'; end if;

  select step.batch_id, step.row_version
    into v_batch_id, v_current_version
  from mes.batch_step step
  where step.tenant_id = v_tenant and step.id = p_batch_step_id
  for update;
  if not found then raise exception 'BSLOG005: batch step not found'; end if;
  perform public._assert_live_batch_for_write(v_batch_id);
  if v_current_version <> v_expected_version then raise exception 'BSLOG409: stale batch step row version'; end if;

  if exists (select 1 from jsonb_array_elements(v_rows) item(value) where jsonb_typeof(item.value) <> 'object') then
    raise exception 'BSLOG006: each row must be an object';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(v_rows) item(value)
    where nullif(item.value ->> 'event_type', '') is null
       or nullif(item.value ->> 'event_at', '') is null
       or jsonb_typeof(coalesce(item.value -> 'event_data', '{}'::jsonb)) <> 'object'
  ) then
    raise exception 'BSLOG007: event_type, event_at, and object event_data are required';
  end if;

  delete from mes.batch_execution_log log
  where log.tenant_id = v_tenant
    and log.batch_step_id = p_batch_step_id
    and not exists (
      select 1
      from jsonb_array_elements(v_rows) item(value)
      where nullif(item.value ->> 'id', '')::uuid = log.id
    );

  for v_row in select value from jsonb_array_elements(v_rows)
  loop
    v_id := nullif(btrim(coalesce(v_row ->> 'id', '')), '')::uuid;
    if v_id is null then
      insert into mes.batch_execution_log (
        tenant_id, batch_id, batch_step_id, event_type, event_at, actor_user_id, event_data, comment
      ) values (
        v_tenant,
        v_batch_id,
        p_batch_step_id,
        (v_row ->> 'event_type')::mes.execution_event_type,
        (v_row ->> 'event_at')::timestamptz,
        v_actor,
        coalesce(v_row -> 'event_data', '{}'::jsonb),
        nullif(v_row ->> 'comment', '')
      );
    else
      update mes.batch_execution_log log
         set event_type = (v_row ->> 'event_type')::mes.execution_event_type,
             event_at = (v_row ->> 'event_at')::timestamptz,
             event_data = coalesce(v_row -> 'event_data', '{}'::jsonb),
             comment = nullif(v_row ->> 'comment', '')
       where log.tenant_id = v_tenant
         and log.batch_step_id = p_batch_step_id
         and log.id = v_id;
      if not found then raise exception 'BSLOG008: execution log does not belong to the batch step'; end if;
    end if;
    v_saved_count := v_saved_count + 1;
  end loop;

  update mes.batch_step step
     set updated_by = v_actor, updated_at = now()
   where step.tenant_id = v_tenant and step.id = p_batch_step_id
  returning step.row_version into v_new_version;

  return jsonb_build_object('batch_step_id', p_batch_step_id, 'saved_count', v_saved_count, 'row_version', v_new_version);
end;
$$;
comment on function public.batch_step_save_execution_logs(uuid, jsonb) is '{"version":1}';

create or replace function public.batch_step_save_deviations(
  p_batch_step_id uuid,
  p_doc jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_batch_id uuid;
  v_expected_version bigint;
  v_current_version bigint;
  v_new_version bigint;
  v_rows jsonb;
  v_row jsonb;
  v_id uuid;
  v_opened_at timestamptz;
  v_closed_at timestamptz;
  v_saved_count integer := 0;
begin
  if p_batch_step_id is null then raise exception 'BSDEV001: batch step id is required'; end if;
  if jsonb_typeof(coalesce(p_doc, '{}'::jsonb)) <> 'object' then raise exception 'BSDEV002: payload must be an object'; end if;

  v_tenant := public._assert_tenant();
  v_actor := auth.uid();
  v_expected_version := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  v_rows := coalesce(p_doc -> 'rows', '[]'::jsonb);
  if v_expected_version is null then raise exception 'BSDEV003: expected_row_version is required'; end if;
  if jsonb_typeof(v_rows) <> 'array' then raise exception 'BSDEV004: rows must be an array'; end if;

  select step.batch_id, step.row_version
    into v_batch_id, v_current_version
  from mes.batch_step step
  where step.tenant_id = v_tenant and step.id = p_batch_step_id
  for update;
  if not found then raise exception 'BSDEV005: batch step not found'; end if;
  perform public._assert_live_batch_for_write(v_batch_id);
  if v_current_version <> v_expected_version then raise exception 'BSDEV409: stale batch step row version'; end if;

  if exists (select 1 from jsonb_array_elements(v_rows) item(value) where jsonb_typeof(item.value) <> 'object') then
    raise exception 'BSDEV006: each row must be an object';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(v_rows) item(value)
    where nullif(btrim(coalesce(item.value ->> 'summary', '')), '') is null
       or nullif(item.value ->> 'opened_at', '') is null
       or jsonb_typeof(coalesce(item.value -> 'detail_json', '{}'::jsonb)) <> 'object'
  ) then
    raise exception 'BSDEV007: summary, opened_at, and object detail_json are required';
  end if;

  delete from mes.batch_deviation deviation
  where deviation.tenant_id = v_tenant
    and deviation.batch_step_id = p_batch_step_id
    and not exists (
      select 1
      from jsonb_array_elements(v_rows) item(value)
      where nullif(item.value ->> 'id', '')::uuid = deviation.id
    );

  for v_row in select value from jsonb_array_elements(v_rows)
  loop
    v_id := nullif(btrim(coalesce(v_row ->> 'id', '')), '')::uuid;
    v_opened_at := (v_row ->> 'opened_at')::timestamptz;
    v_closed_at := nullif(v_row ->> 'closed_at', '')::timestamptz;
    if v_closed_at is not null and v_opened_at > v_closed_at then
      raise exception 'BSDEV008: opened_at must not be after closed_at';
    end if;

    if v_id is null then
      insert into mes.batch_deviation (
        tenant_id, batch_id, batch_step_id, deviation_code, summary, severity, status,
        detail_json, opened_at, opened_by, closed_at, closed_by, updated_by
      ) values (
        v_tenant,
        v_batch_id,
        p_batch_step_id,
        nullif(v_row ->> 'deviation_code', ''),
        btrim(v_row ->> 'summary'),
        coalesce(nullif(v_row ->> 'severity', ''), 'minor')::mes.deviation_severity,
        coalesce(nullif(v_row ->> 'status', ''), 'open')::mes.deviation_status,
        coalesce(v_row -> 'detail_json', '{}'::jsonb),
        v_opened_at,
        v_actor,
        v_closed_at,
        case when v_closed_at is null then null else v_actor end,
        v_actor
      );
    else
      update mes.batch_deviation deviation
         set deviation_code = nullif(v_row ->> 'deviation_code', ''),
             summary = btrim(v_row ->> 'summary'),
             severity = coalesce(nullif(v_row ->> 'severity', ''), 'minor')::mes.deviation_severity,
             status = coalesce(nullif(v_row ->> 'status', ''), 'open')::mes.deviation_status,
             detail_json = coalesce(v_row -> 'detail_json', '{}'::jsonb),
             opened_at = v_opened_at,
             closed_at = v_closed_at,
             closed_by = case when v_closed_at is null then null else v_actor end,
             updated_by = v_actor
       where deviation.tenant_id = v_tenant
         and deviation.batch_step_id = p_batch_step_id
         and deviation.id = v_id;
      if not found then raise exception 'BSDEV009: deviation does not belong to the batch step'; end if;
    end if;
    v_saved_count := v_saved_count + 1;
  end loop;

  update mes.batch_step step
     set updated_by = v_actor, updated_at = now()
   where step.tenant_id = v_tenant and step.id = p_batch_step_id
  returning step.row_version into v_new_version;

  return jsonb_build_object('batch_step_id', p_batch_step_id, 'saved_count', v_saved_count, 'row_version', v_new_version);
end;
$$;
comment on function public.batch_step_save_deviations(uuid, jsonb) is '{"version":1}';

revoke execute on function public.batch_step_save_execution_logs(uuid, jsonb) from public, anon;
revoke execute on function public.batch_step_save_deviations(uuid, jsonb) from public, anon;
grant execute on function public.batch_step_save_execution_logs(uuid, jsonb) to authenticated, service_role;
grant execute on function public.batch_step_save_deviations(uuid, jsonb) to authenticated, service_role;
