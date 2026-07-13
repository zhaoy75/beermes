create or replace function public.batch_step_manual_create(
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_doc jsonb;
  v_batch_id uuid;
  v_step jsonb;
  v_step_id uuid;
  v_step_no integer;
  v_step_code text;
  v_step_name text;
  v_step_template_code text;
  v_duration_sec integer;
  v_notes text;
  v_status mes.batch_step_status;
  v_material_requirements jsonb;
  v_material_inputs jsonb;
  v_material_outputs jsonb;
  v_equipment_requirements jsonb;
  v_parameters jsonb;
  v_quality_checks jsonb;
  v_data_capture_templates jsonb;
  v_data_capture_template_codes jsonb;
  v_planned_params jsonb;
  v_snapshot_json jsonb;
  v_material jsonb;
  v_material_type_code text;
  v_material_type_id uuid;
  v_material_id uuid;
  v_material_code text;
  v_material_name text;
  v_material_identity jsonb;
  v_uom_code text;
  v_uom_id uuid;
  v_planned_qty numeric;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_doc := coalesce(p_doc, '{}'::jsonb);

  if jsonb_typeof(v_doc) <> 'object' then
    raise exception 'BSMC001: p_doc must be a JSON object';
  end if;

  begin
    v_batch_id := nullif(btrim(coalesce(v_doc ->> 'batch_id', '')), '')::uuid;
  exception
    when invalid_text_representation then
      raise exception 'BSMC002: batch_id is required or invalid';
  end;
  if v_batch_id is null then
    raise exception 'BSMC002: batch_id is required or invalid';
  end if;

  v_step := v_doc -> 'step';
  if coalesce(jsonb_typeof(v_step), 'null') <> 'object' then
    raise exception 'BSMC003: step must be a JSON object';
  end if;

  v_step_code := nullif(btrim(coalesce(v_step ->> 'step_code', '')), '');
  v_step_name := nullif(btrim(coalesce(v_step ->> 'step_name', '')), '');
  v_step_template_code := nullif(btrim(coalesce(v_step ->> 'step_template_code', '')), '');
  v_notes := nullif(btrim(coalesce(v_step ->> 'notes', '')), '');
  if v_step_code is null then
    raise exception 'BSMC004: step_code is required';
  end if;
  if v_step_name is null then
    raise exception 'BSMC005: step_name is required';
  end if;

  begin
    v_duration_sec := nullif(btrim(coalesce(v_step ->> 'duration_sec', '')), '')::integer;
  exception
    when invalid_text_representation then
      raise exception 'BSMC006: duration_sec must be a non-negative integer';
  end;
  if v_duration_sec is not null and v_duration_sec < 0 then
    raise exception 'BSMC006: duration_sec must be a non-negative integer';
  end if;

  if exists (
    select 1
    from (values
      ('material_requirements', v_step -> 'material_requirements'),
      ('material_inputs', v_step -> 'material_inputs'),
      ('material_outputs', v_step -> 'material_outputs'),
      ('equipment_requirements', v_step -> 'equipment_requirements'),
      ('parameters', v_step -> 'parameters'),
      ('quality_checks', v_step -> 'quality_checks'),
      ('data_capture_templates', v_step -> 'data_capture_templates'),
      ('data_capture_template_codes', v_step -> 'data_capture_template_codes')
    ) as array_field(path, value)
    where coalesce(jsonb_typeof(array_field.value), 'null') not in ('array', 'null')
  ) then
    raise exception 'BSMC007: step definition array field is invalid';
  end if;

  v_material_requirements := case when jsonb_typeof(v_step -> 'material_requirements') = 'array' then v_step -> 'material_requirements' else '[]'::jsonb end;
  v_material_inputs := case when jsonb_typeof(v_step -> 'material_inputs') = 'array' then v_step -> 'material_inputs' else '[]'::jsonb end;
  v_material_outputs := case when jsonb_typeof(v_step -> 'material_outputs') = 'array' then v_step -> 'material_outputs' else '[]'::jsonb end;
  v_equipment_requirements := case when jsonb_typeof(v_step -> 'equipment_requirements') = 'array' then v_step -> 'equipment_requirements' else '[]'::jsonb end;
  v_parameters := case when jsonb_typeof(v_step -> 'parameters') = 'array' then v_step -> 'parameters' else '[]'::jsonb end;
  v_quality_checks := case when jsonb_typeof(v_step -> 'quality_checks') = 'array' then v_step -> 'quality_checks' else '[]'::jsonb end;
  v_data_capture_templates := case when jsonb_typeof(v_step -> 'data_capture_templates') = 'array' then v_step -> 'data_capture_templates' else '[]'::jsonb end;
  v_data_capture_template_codes := case when jsonb_typeof(v_step -> 'data_capture_template_codes') = 'array' then v_step -> 'data_capture_template_codes' else '[]'::jsonb end;

  if exists (
    select 1
    from jsonb_array_elements(v_material_requirements) as material_row(value)
    where jsonb_typeof(material_row.value) <> 'object'
      or jsonb_typeof(material_row.value -> 'qty') <> 'number'
      or case
        when jsonb_typeof(material_row.value -> 'qty') = 'number' then (material_row.value ->> 'qty')::numeric < 0
        else false
      end
      or (
        coalesce(lower(nullif(btrim(coalesce(material_row.value -> 'execution' ->> 'action_type', '')), '')), 'consume') = 'produce'
        and nullif(btrim(coalesce(material_row.value ->> 'output_material_type', '')), '') is null
      )
      or (
        coalesce(lower(nullif(btrim(coalesce(material_row.value -> 'execution' ->> 'action_type', '')), '')), 'consume') <> 'produce'
        and nullif(btrim(coalesce(material_row.value ->> 'material_type_code', material_row.value ->> 'material_type', '')), '') is null
      )
  ) then
    raise exception 'BSMC009: material requirement is invalid';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(v_data_capture_templates) as template_row(value)
    where jsonb_typeof(template_row.value) <> 'object'
      or nullif(btrim(coalesce(template_row.value ->> 'template_code', '')), '') is null
      or nullif(btrim(coalesce(template_row.value ->> 'template_name', '')), '') is null
      or jsonb_typeof(template_row.value -> 'fields') <> 'array'
      or jsonb_array_length(case when jsonb_typeof(template_row.value -> 'fields') = 'array' then template_row.value -> 'fields' else '[]'::jsonb end) = 0
      or nullif(btrim(coalesce(template_row.value ->> 'template_code', '')), '') = 'MATERIAL_ACTION_CONFIRMATION'
  ) or exists (
    select 1
    from jsonb_array_elements(v_data_capture_templates) as template_row(value)
    group by template_row.value ->> 'template_code'
    having count(*) > 1
  ) then
    raise exception 'BSMC008: data capture template definition is invalid';
  end if;

  perform public._assert_live_batch_for_write(v_batch_id);

  select
    coalesce(max(s.step_no), 0) + 10,
    case when count(*) = 0 then 'ready'::mes.batch_step_status else 'open'::mes.batch_step_status end
    into v_step_no, v_status
  from mes.batch_step s
  where s.tenant_id = v_tenant
    and s.batch_id = v_batch_id;

  v_planned_params := jsonb_strip_nulls(jsonb_build_object(
    'source', 'batch_edit_manual_step',
    'step_type', nullif(btrim(coalesce(v_step ->> 'step_type', '')), ''),
    'instructions', nullif(btrim(coalesce(v_step ->> 'instructions', '')), ''),
    'material_requirements', v_material_requirements,
    'material_inputs', v_material_inputs,
    'material_outputs', v_material_outputs,
    'equipment_requirements', v_equipment_requirements,
    'parameters', v_parameters,
    'quality_checks', v_quality_checks,
    'data_capture_template_codes', v_data_capture_template_codes,
    'data_capture_templates', v_data_capture_templates
  ));
  v_snapshot_json := v_planned_params || jsonb_build_object(
    'source', 'batch_edit_manual_step',
    'order_policy', 'append_only',
    'step_no', v_step_no,
    'step_code', v_step_code,
    'step_name', v_step_name
  );

  insert into mes.batch_step (
    tenant_id,
    batch_id,
    step_no,
    step_code,
    step_name,
    step_template_code,
    planned_duration_sec,
    status,
    planned_params,
    actual_params,
    quality_checks_json,
    snapshot_json,
    notes,
    created_by,
    updated_by
  )
  values (
    v_tenant,
    v_batch_id,
    v_step_no,
    v_step_code,
    v_step_name,
    v_step_template_code,
    v_duration_sec,
    v_status,
    v_planned_params,
    '{}'::jsonb,
    v_quality_checks,
    v_snapshot_json,
    v_notes,
    v_actor,
    v_actor
  )
  returning id into v_step_id;

  for v_material in
    select material_row.value
    from jsonb_array_elements(v_material_requirements) as material_row(value)
    where coalesce(lower(nullif(btrim(coalesce(material_row.value -> 'execution' ->> 'action_type', '')), '')), 'consume') <> 'produce'
      and nullif(btrim(coalesce(material_row.value ->> 'material_type_code', material_row.value ->> 'material_type', '')), '') is not null
    union all
    select material_row.value
    from jsonb_array_elements(v_material_inputs) as material_row(value)
    where jsonb_array_length(v_material_requirements) = 0
  loop
    if jsonb_typeof(v_material) <> 'object'
       or jsonb_typeof(v_material -> 'qty') <> 'number'
       or (v_material ->> 'qty')::numeric < 0 then
      raise exception 'BSMC009: material planned quantity is invalid';
    end if;

    v_material_type_code := coalesce(
      nullif(btrim(coalesce(v_material ->> 'material_type_code', '')), ''),
      nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), ''),
      nullif(btrim(coalesce(v_material ->> 'material_type', '')), '')
    );
    v_uom_code := nullif(btrim(coalesce(v_material ->> 'uom_code', '')), '');
    v_planned_qty := (v_material ->> 'qty')::numeric;
    if v_material_type_code is null then
      raise exception 'BSMC010: material type is required';
    end if;
    if v_uom_code is null then
      raise exception 'BSMC011: material UOM is required';
    end if;

    v_material_id := null;
    v_material_code := nullif(btrim(coalesce(v_material ->> 'material_code', '')), '');
    v_material_name := null;
    v_material_type_id := null;
    if nullif(btrim(coalesce(v_material ->> 'material_id', '')), '') is not null then
      begin
        v_material_id := (v_material ->> 'material_id')::uuid;
      exception
        when invalid_text_representation then
          raise exception 'BSMC012: material_id is invalid';
      end;
    end if;

    if v_material_id is not null then
      select m.id, m.material_code, m.material_name, m.material_type_id
        into v_material_id, v_material_code, v_material_name, v_material_type_id
      from mes.mst_material m
      where m.tenant_id = v_tenant
        and m.id = v_material_id
        and m.status = 'active'
      limit 1;
    elsif v_material_code is not null then
      select m.id, m.material_code, m.material_name, m.material_type_id
        into v_material_id, v_material_code, v_material_name, v_material_type_id
      from mes.mst_material m
      where m.tenant_id = v_tenant
        and m.material_code = v_material_code
        and m.status = 'active'
      order by m.updated_at desc
      limit 1;
    end if;

    if v_material_type_id is null then
      select td.type_id
        into v_material_type_id
      from public.type_def td
      where td.tenant_id = v_tenant
        and td.domain = 'material_type'
        and td.code = v_material_type_code
      order by td.created_at
      limit 1;
    end if;
    if v_material_type_id is null then
      raise exception 'BSMC013: material type was not found'
        using detail = jsonb_build_object('material_type', v_material_type_code, 'step_code', v_step_code)::text;
    end if;

    select u.id
      into v_uom_id
    from public.mst_uom u
    where u.code = v_uom_code
      and (u.tenant_id = v_tenant or u.tenant_id is null)
    order by case when u.tenant_id = v_tenant then 0 else 1 end
    limit 1;
    if v_uom_id is null then
      raise exception 'BSMC014: material UOM was not found'
        using detail = jsonb_build_object('uom_code', v_uom_code, 'step_code', v_step_code)::text;
    end if;

    v_material_identity := jsonb_strip_nulls(jsonb_build_object(
      'material_id', v_material_id,
      'material_code', v_material_code,
      'material_name', coalesce(v_material_name, nullif(btrim(coalesce(v_material ->> 'material_name', '')), '')),
      'material_type_code', v_material_type_code
    ));

    insert into mes.batch_material_plan (
      tenant_id,
      batch_id,
      batch_step_id,
      material_role,
      material_type_id,
      planned_qty,
      uom_id,
      requirement_json,
      snapshot_json,
      created_by
    )
    values (
      v_tenant,
      v_batch_id,
      v_step_id,
      nullif(btrim(coalesce(v_material ->> 'material_role', '')), ''),
      v_material_type_id,
      v_planned_qty,
      v_uom_id,
      v_material || v_material_identity,
      jsonb_build_object(
        'source', 'batch_edit_manual_step',
        'step_code', v_step_code,
        'step_no', v_step_no,
        'requirement_code', nullif(btrim(coalesce(v_material ->> 'requirement_code', '')), '')
      ) || v_material || v_material_identity,
      v_actor
    );
  end loop;

  return jsonb_build_object(
    'batch_id', v_batch_id,
    'batch_step_id', v_step_id,
    'step_no', v_step_no,
    'status', v_status
  );
end;
$$;
comment on function public.batch_step_manual_create(jsonb) is '{"version":2}';
revoke execute on function public.batch_step_manual_create(jsonb) from public, anon;
grant execute on function public.batch_step_manual_create(jsonb) to authenticated, service_role;

create or replace function public.batch_step_manual_delete(
  p_batch_step_id uuid,
  p_doc jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_batch_id uuid;
  v_step_no integer;
  v_status text;
  v_row_version bigint;
  v_expected_version bigint;
  v_next_step_id uuid;
begin
  if p_batch_step_id is null then raise exception 'BSMD001: batch step id is required'; end if;
  if jsonb_typeof(coalesce(p_doc, '{}'::jsonb)) <> 'object' then raise exception 'BSMD002: payload must be an object'; end if;

  v_tenant := public._assert_tenant_admin();
  v_expected_version := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  if v_expected_version is null then raise exception 'BSMD003: expected_row_version is required'; end if;

  select step.batch_id, step.step_no, step.status::text, step.row_version
    into v_batch_id, v_step_no, v_status, v_row_version
  from mes.batch_step step
  where step.tenant_id = v_tenant and step.id = p_batch_step_id
  for update;
  if not found then raise exception 'BSMD004: batch step not found'; end if;
  perform public._assert_live_batch_for_write(v_batch_id);
  if v_row_version <> v_expected_version then raise exception 'BSMD409: stale batch step row version'; end if;
  if v_status not in ('open', 'ready') then raise exception 'BSMD005: only open or ready steps can be deleted'; end if;

  if exists (select 1 from mes.batch_material_actual row where row.tenant_id = v_tenant and row.batch_step_id = p_batch_step_id)
     or exists (select 1 from mes.batch_equipment_assignment row where row.tenant_id = v_tenant and row.batch_step_id = p_batch_step_id)
     or exists (select 1 from mes.equipment_reservation row where row.tenant_id = v_tenant and row.batch_step_id = p_batch_step_id)
     or exists (select 1 from mes.batch_execution_log row where row.tenant_id = v_tenant and row.batch_step_id = p_batch_step_id)
     or exists (select 1 from mes.batch_deviation row where row.tenant_id = v_tenant and row.batch_step_id = p_batch_step_id)
     or exists (
       select 1 from public.inv_movements movement
       where movement.tenant_id = v_tenant
         and movement.meta ->> 'batch_step_id' = p_batch_step_id::text
     ) then
    raise exception 'BSMD006: history-bearing batch step cannot be deleted';
  end if;

  if v_status = 'ready' then
    select step.id into v_next_step_id
    from mes.batch_step step
    where step.tenant_id = v_tenant
      and step.batch_id = v_batch_id
      and step.step_no > v_step_no
      and step.status = 'open'
    order by step.step_no
    limit 1
    for update;
  end if;

  delete from mes.batch_step step
  where step.tenant_id = v_tenant and step.id = p_batch_step_id;

  if v_next_step_id is not null then
    update mes.batch_step step
       set status = 'ready', updated_by = auth.uid(), updated_at = now()
     where step.tenant_id = v_tenant and step.id = v_next_step_id;
  end if;

  return jsonb_build_object('batch_id', v_batch_id, 'batch_step_id', p_batch_step_id, 'deleted', true, 'next_step_id', v_next_step_id);
end;
$$;
comment on function public.batch_step_manual_delete(uuid, jsonb) is '{"version":1}';
revoke execute on function public.batch_step_manual_delete(uuid, jsonb) from public, anon;
grant execute on function public.batch_step_manual_delete(uuid, jsonb) to authenticated, service_role;
