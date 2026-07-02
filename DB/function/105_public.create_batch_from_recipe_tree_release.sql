create or replace function public.create_batch_from_recipe_tree_release(
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_doc jsonb;
  v_recipe_id uuid;
  v_batch_code text;
  v_planned_start timestamptz;
  v_process_version integer;
  v_notes text;
  v_allow_draft boolean;
  v_recipe_code text;
  v_recipe_name text;
  v_selected_version_id uuid;
  v_selected_version_no integer;
  v_selected_version_label text;
  v_selected_version_status text;
  v_recipe_body jsonb;
  v_resolved_reference jsonb;
  v_preview jsonb;
  v_executable_steps jsonb;
  v_process_tree_summary jsonb;
  v_batch_id uuid;
  v_first_step_id uuid;
  v_batch_note text;
  v_product_name text;
  v_step_preview jsonb;
  v_node jsonb;
  v_hierarchy jsonb;
  v_batch_step_id uuid;
  v_step_no integer;
  v_step_code text;
  v_step_name text;
  v_step_count integer := 0;
  v_material jsonb;
  v_material_type_code text;
  v_material_type_id uuid;
  v_material_role text;
  v_uom_code text;
  v_uom_id uuid;
  v_planned_qty numeric;
  v_exists_in_steps boolean;
begin
  v_tenant := public._assert_tenant_admin();
  v_doc := coalesce(p_doc, '{}'::jsonb);

  if jsonb_typeof(v_doc) <> 'object' then
    raise exception 'CBTR001: p_doc must be a JSON object';
  end if;

  begin
    v_recipe_id := nullif(btrim(coalesce(v_doc ->> 'recipe_id', '')), '')::uuid;
  exception
    when invalid_text_representation then
      raise exception 'CBTR002: recipe_id is required or invalid';
  end;

  v_batch_code := nullif(btrim(coalesce(v_doc ->> 'batch_code', '')), '');
  v_planned_start := case
    when nullif(btrim(coalesce(v_doc ->> 'planned_start', '')), '') is null then null
    else (v_doc ->> 'planned_start')::timestamptz
  end;
  v_process_version := case
    when nullif(btrim(coalesce(v_doc ->> 'process_version', '')), '') is null then null
    else (v_doc ->> 'process_version')::integer
  end;
  v_notes := nullif(v_doc ->> 'notes', '');
  v_allow_draft := lower(coalesce(v_doc ->> 'allow_draft', 'false')) = 'true';

  if v_recipe_id is null then
    raise exception 'CBTR002: recipe_id is required or invalid';
  end if;

  if v_batch_code is null then
    raise exception 'CBTR003: batch_code is required';
  end if;

  select
    r.recipe_code,
    r.recipe_name,
    rv.id,
    rv.version_no,
    rv.version_label,
    rv.status::text,
    rv.recipe_body_json,
    rv.resolved_reference_json
  into
    v_recipe_code,
    v_recipe_name,
    v_selected_version_id,
    v_selected_version_no,
    v_selected_version_label,
    v_selected_version_status,
    v_recipe_body,
    v_resolved_reference
  from mes.mst_recipe r
  join mes.mst_recipe_version rv
    on rv.tenant_id = r.tenant_id
   and rv.recipe_id = r.id
  where r.tenant_id = v_tenant
    and r.id = v_recipe_id
    and (
      (v_process_version is not null and rv.version_no = v_process_version)
      or (v_process_version is null and rv.id = r.current_version_id)
      or (
        v_process_version is null
        and r.current_version_id is null
        and rv.id = (
          select rv2.id
          from mes.mst_recipe_version rv2
          where rv2.tenant_id = r.tenant_id
            and rv2.recipe_id = r.id
          order by
            case when rv2.status = 'approved' then 0 else 1 end,
            rv2.version_no desc
          limit 1
        )
      )
    )
  order by rv.version_no desc
  limit 1;

  if v_selected_version_id is null then
    raise exception 'CBTR004: recipe version not found';
  end if;

  if not v_allow_draft and v_selected_version_status <> 'approved' then
    raise exception 'CBTR005: selected recipe version must be approved';
  end if;

  if jsonb_typeof(v_recipe_body) <> 'object' then
    raise exception 'CBTR007: recipe_body_json must be a JSON object';
  end if;

  if coalesce(jsonb_typeof(v_recipe_body -> 'flow' -> 'process_tree'), 'null') <> 'array' then
    raise exception 'CBTR008: recipe_body_json.flow.process_tree must be an array';
  end if;

  v_preview := public.recipe_process_tree_preview(v_selected_version_id);

  if not coalesce((v_preview ->> 'can_release')::boolean, false) then
    raise exception 'CBTR006: process_tree validation failed'
      using detail = v_preview::text;
  end if;

  v_executable_steps := coalesce(v_preview -> 'executable_steps', '[]'::jsonb);
  if jsonb_array_length(v_executable_steps) = 0 then
    raise exception 'CBTR006: process_tree validation failed'
      using detail = jsonb_build_object(
        'reason', 'missing_executable_steps',
        'preview', v_preview
      )::text;
  end if;

  v_process_tree_summary := jsonb_build_object(
    'schema_version', v_recipe_body ->> 'schema_version',
    'recipe_version_id', v_selected_version_id,
    'node_count', v_preview -> 'node_count',
    'executable_step_count', jsonb_array_length(v_executable_steps),
    'step_order', (
      select coalesce(jsonb_agg(
        jsonb_build_object(
          'step_no', step_row.value -> 'step_no',
          'node_id', step_row.value -> 'node_id',
          'step_code', step_row.value -> 'step_code',
          'step_name', step_row.value -> 'step_name',
          'path', step_row.value -> 'path',
          'path_names', step_row.value -> 'path_names',
          'display_sequence', step_row.value -> 'display_sequence'
        )
        order by (step_row.value ->> 'step_no')::integer
      ), '[]'::jsonb)
      from jsonb_array_elements(v_executable_steps) as step_row(value)
    )
  );

  v_batch_note := coalesce(
    nullif(btrim(coalesce(v_notes, '')), ''),
    nullif(btrim(coalesce(v_recipe_body -> 'recipe_info' ->> 'notes', '')), ''),
    nullif(btrim(coalesce(v_recipe_body -> 'recipe_info' ->> 'description', '')), ''),
    nullif(btrim(coalesce(v_recipe_name, '')), '')
  );

  v_product_name := coalesce(
    nullif(btrim(coalesce(v_recipe_body -> 'outputs' -> 'primary' -> 0 ->> 'output_name', '')), ''),
    nullif(btrim(coalesce(v_recipe_name, '')), '')
  );

  insert into public.mes_batches (
    tenant_id,
    batch_code,
    recipe_id,
    mes_recipe_id,
    recipe_version_id,
    recipe_json,
    planned_start,
    status,
    notes,
    product_name,
    released_reference_json
  )
  values (
    v_tenant,
    v_batch_code,
    null,
    v_recipe_id,
    v_selected_version_id,
    v_recipe_body,
    coalesce(v_planned_start, now()),
    'planned',
    v_batch_note,
    v_product_name,
    coalesce(v_resolved_reference, '{}'::jsonb) || jsonb_build_object(
      'mes_recipe_id', v_recipe_id,
      'recipe_code', v_recipe_code,
      'recipe_name', v_recipe_name,
      'recipe_version_id', v_selected_version_id,
      'version_no', v_selected_version_no,
      'version_label', v_selected_version_label,
      'released_at', now(),
      'released_by_function', 'public.create_batch_from_recipe_tree_release',
      'process_tree_summary', v_process_tree_summary
    )
  )
  returning id into v_batch_id;

  insert into entity_attr_set (
    tenant_id,
    entity_type,
    entity_id,
    attr_set_id,
    is_active
  )
  select
    v_tenant,
    'batch',
    v_batch_id,
    s.attr_set_id,
    true
  from attr_set s
  where s.tenant_id = v_tenant
    and s.domain = 'batch'
    and s.is_active = true
  on conflict (tenant_id, entity_type, entity_id, attr_set_id) do nothing;

  for v_step_preview in
    select value
    from jsonb_array_elements(v_executable_steps)
    order by (value ->> 'step_no')::integer
  loop
    v_node := v_step_preview -> 'source_node';
    v_hierarchy := v_step_preview -> 'hierarchy';
    v_step_no := (v_step_preview ->> 'step_no')::integer;
    v_step_code := nullif(btrim(coalesce(v_step_preview ->> 'step_code', '')), '');
    v_step_name := nullif(btrim(coalesce(v_step_preview ->> 'step_name', '')), '');

    if v_step_no is null or v_step_code is null or v_step_name is null then
      raise exception 'CBTR006: process_tree validation failed'
        using detail = jsonb_build_object(
          'reason', 'preview_step_missing_required_field',
          'step_preview', v_step_preview
        )::text;
    end if;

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
      quality_checks_json,
      snapshot_json,
      notes
    )
    values (
      v_tenant,
      v_batch_id,
      v_step_no,
      v_step_code,
      v_step_name,
      nullif(btrim(coalesce(v_node ->> 'step_template_code', '')), ''),
      case
        when nullif(btrim(coalesce(v_node ->> 'duration_sec', '')), '') is null then null
        else (v_node ->> 'duration_sec')::integer
      end,
      'open',
      jsonb_strip_nulls(jsonb_build_object(
        'node_id', nullif(btrim(coalesce(v_node ->> 'node_id', '')), ''),
        'step_type', nullif(btrim(coalesce(v_node ->> 'step_type', v_node ->> 'node_type', '')), ''),
        'instructions', nullif(btrim(coalesce(v_node ->> 'instructions', '')), ''),
        'parameters', coalesce(v_node -> 'parameters', '[]'::jsonb),
        'material_requirements', coalesce(v_node -> 'material_requirements', '[]'::jsonb),
        'material_outputs', coalesce(v_node -> 'material_outputs', '[]'::jsonb),
        'equipment_requirements', coalesce(v_node -> 'equipment_requirements', '[]'::jsonb),
        'hierarchy', v_hierarchy
      )),
      coalesce(v_node -> 'quality_checks', '[]'::jsonb),
      v_node || jsonb_build_object('hierarchy', v_hierarchy),
      nullif(btrim(coalesce(v_node ->> 'notes', v_node ->> 'instructions', '')), '')
    )
    returning id into v_batch_step_id;

    if v_first_step_id is null then
      v_first_step_id := v_batch_step_id;
    end if;

    v_step_count := v_step_count + 1;

    for v_material in
      select value
      from jsonb_array_elements(coalesce(
        (
          select jsonb_agg(req.value order by req.ord)
          from jsonb_array_elements(
            case
              when jsonb_typeof(v_node -> 'material_requirements') = 'array'
                then v_node -> 'material_requirements'
              else '[]'::jsonb
            end
          ) with ordinality as req(value, ord)
          where nullif(btrim(coalesce(req.value ->> 'material_type_code', req.value ->> 'material_type', '')), '') is not null
            and coalesce(req.value -> 'execution' ->> 'action_type', 'consume') <> 'produce'
        ),
        case
          when jsonb_typeof(v_node -> 'material_inputs') = 'array'
            then v_node -> 'material_inputs'
          else '[]'::jsonb
        end
      ))
    loop
      v_material_type_code := coalesce(
        case
          when nullif(btrim(coalesce(v_material ->> 'requirement_code', '')), '') is not null
            then nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '')
          else nullif(btrim(coalesce(v_material ->> 'material_type_code', '')), '')
        end,
        case
          when nullif(btrim(coalesce(v_material ->> 'requirement_code', '')), '') is not null
            then nullif(btrim(coalesce(v_material ->> 'material_type_code', '')), '')
          else nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '')
        end,
        nullif(btrim(coalesce(v_material ->> 'material_type', '')), '')
      );
      v_uom_code := nullif(btrim(coalesce(v_material ->> 'uom_code', '')), '');
      v_planned_qty := coalesce((v_material ->> 'qty')::numeric, 0);

      if v_material_type_code is null then
        raise exception 'CBTR020: material requirement/input missing material_type'
          using detail = jsonb_build_object('step_code', v_step_code, 'node_id', v_node ->> 'node_id')::text;
      end if;
      if v_uom_code is null then
        raise exception 'CBTR021: material requirement/input missing uom_code'
          using detail = jsonb_build_object('step_code', v_step_code, 'node_id', v_node ->> 'node_id', 'material_type', v_material_type_code)::text;
      end if;

      select td.type_id
        into v_material_type_id
      from public.type_def td
      where td.tenant_id = v_tenant
        and td.domain = 'material_type'
        and td.code = v_material_type_code
      order by td.created_at
      limit 1;

      if v_material_type_id is null then
        raise exception 'CBTR022: material type not found'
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
        raise exception 'CBTR023: uom code not found'
          using detail = jsonb_build_object('uom_code', v_uom_code, 'step_code', v_step_code)::text;
      end if;

      insert into mes.batch_material_plan (
        tenant_id,
        batch_id,
        batch_step_id,
        material_role,
        material_type_id,
        planned_qty,
        uom_id,
        requirement_json,
        snapshot_json
      )
      values (
        v_tenant,
        v_batch_id,
        v_batch_step_id,
        nullif(btrim(coalesce(v_material ->> 'material_role', '')), ''),
        v_material_type_id,
        v_planned_qty,
        v_uom_id,
        v_material,
        jsonb_build_object(
          'source', case
            when nullif(btrim(coalesce(v_material ->> 'requirement_code', '')), '') is null
              then 'flow.process_tree.material_inputs'
            else 'flow.process_tree.material_requirements'
          end,
          'node_id', v_node ->> 'node_id',
          'requirement_code', nullif(btrim(coalesce(v_material ->> 'requirement_code', '')), ''),
          'step_code', v_step_code,
          'step_no', v_step_no,
          'hierarchy', v_hierarchy
        ) || v_material
      );
    end loop;
  end loop;

  for v_material in
    select value
    from jsonb_array_elements(
      coalesce(v_recipe_body -> 'materials' -> 'required', '[]'::jsonb)
      || coalesce(v_recipe_body -> 'materials' -> 'optional', '[]'::jsonb)
    )
  loop
    v_material_type_code := coalesce(
      nullif(btrim(coalesce(v_material ->> 'material_type_code', '')), ''),
      nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), ''),
      nullif(btrim(coalesce(v_material ->> 'material_type', '')), '')
    );
    v_material_role := nullif(btrim(coalesce(v_material ->> 'material_role', '')), '');
    v_uom_code := nullif(btrim(coalesce(v_material ->> 'uom_code', '')), '');
    v_planned_qty := coalesce((v_material ->> 'qty')::numeric, 0);

    if v_material_type_code is null or v_uom_code is null then
      continue;
    end if;

    v_exists_in_steps := exists (
      select 1
      from jsonb_array_elements(v_executable_steps) as step_row(value)
      cross join lateral jsonb_array_elements(coalesce(
        (
          select jsonb_agg(req.value order by req.ord)
          from jsonb_array_elements(
            case
              when jsonb_typeof(step_row.value -> 'source_node' -> 'material_requirements') = 'array'
                then step_row.value -> 'source_node' -> 'material_requirements'
              else '[]'::jsonb
            end
          ) with ordinality as req(value, ord)
          where nullif(btrim(coalesce(req.value ->> 'material_type_code', req.value ->> 'material_type', '')), '') is not null
            and coalesce(req.value -> 'execution' ->> 'action_type', 'consume') <> 'produce'
        ),
        case
          when jsonb_typeof(step_row.value -> 'source_node' -> 'material_inputs') = 'array'
            then step_row.value -> 'source_node' -> 'material_inputs'
          else '[]'::jsonb
        end
      )) as input_row(value)
      where coalesce(
        case
          when nullif(btrim(coalesce(input_row.value ->> 'requirement_code', '')), '') is not null
            then nullif(btrim(split_part(coalesce(input_row.value ->> 'material_type', ''), ':', 1)), '')
          else nullif(btrim(coalesce(input_row.value ->> 'material_type_code', '')), '')
        end,
        case
          when nullif(btrim(coalesce(input_row.value ->> 'requirement_code', '')), '') is not null
            then nullif(btrim(coalesce(input_row.value ->> 'material_type_code', '')), '')
          else nullif(btrim(split_part(coalesce(input_row.value ->> 'material_type', ''), ':', 1)), '')
        end,
        nullif(btrim(coalesce(input_row.value ->> 'material_type', '')), '')
      ) = v_material_type_code
    );

    if v_exists_in_steps then
      continue;
    end if;

    select td.type_id
      into v_material_type_id
    from public.type_def td
    where td.tenant_id = v_tenant
      and td.domain = 'material_type'
      and td.code = v_material_type_code
    order by td.created_at
    limit 1;

    if v_material_type_id is null then
      raise exception 'CBTR022: material type not found'
        using detail = jsonb_build_object('material_type', v_material_type_code, 'source', 'materials.required_or_optional')::text;
    end if;

    select u.id
      into v_uom_id
    from public.mst_uom u
    where u.code = v_uom_code
      and (u.tenant_id = v_tenant or u.tenant_id is null)
    order by case when u.tenant_id = v_tenant then 0 else 1 end
    limit 1;

    if v_uom_id is null then
      raise exception 'CBTR023: uom code not found'
        using detail = jsonb_build_object('uom_code', v_uom_code, 'source', 'materials.required_or_optional')::text;
    end if;

    insert into mes.batch_material_plan (
      tenant_id,
      batch_id,
      batch_step_id,
      material_role,
      material_type_id,
      planned_qty,
      uom_id,
      requirement_json,
      snapshot_json
    )
    values (
      v_tenant,
      v_batch_id,
      null,
      v_material_role,
      v_material_type_id,
      v_planned_qty,
      v_uom_id,
      v_material,
      jsonb_build_object('source', 'materials.required_or_optional') || v_material
    );
  end loop;

  if v_first_step_id is not null then
    update mes.batch_step s
       set status = 'ready',
           updated_by = auth.uid(),
           updated_at = now()
     where s.tenant_id = v_tenant
       and s.id = v_first_step_id
       and s.status = 'open';

    update public.mes_batches b
       set status = 'ready'
     where b.tenant_id = v_tenant
       and b.id = v_batch_id
       and b.status = 'planned';
  end if;

  begin
    perform audit_internal.record_business_event(jsonb_build_object(
      'tenant_id', v_tenant,
      'tenant_scope', 'tenant',
      'action', 'batch.create',
      'action_group', 'batch',
      'action_kind', 'create',
      'severity', 'info',
      'source_name', 'public.create_batch_from_recipe_tree_release',
      'status', 'success',
      'target_type', 'mes_batch',
      'target_id', v_batch_id::text,
      'target_label', v_batch_code,
      'business_date', (coalesce(v_planned_start, now()) at time zone 'Asia/Tokyo')::date::text,
      'related_objects', jsonb_build_array(
        jsonb_strip_nulls(jsonb_build_object(
          'type', 'mes_recipe',
          'id', v_recipe_id::text,
          'label', v_recipe_code
        )),
        jsonb_strip_nulls(jsonb_build_object(
          'type', 'mes_recipe_version',
          'id', v_selected_version_id::text,
          'label', v_selected_version_label
        ))
      ),
      'change_summary', jsonb_build_object(
        'batch_code', v_batch_code,
        'status', 'ready',
        'product_name', v_product_name,
        'created_from_recipe', true,
        'recipe_id', v_recipe_id,
        'recipe_code', v_recipe_code,
        'recipe_name', v_recipe_name,
        'recipe_version_id', v_selected_version_id,
        'version_no', v_selected_version_no,
        'version_label', v_selected_version_label,
        'tree_release', true,
        'step_count', v_step_count
      )
    ));
  exception
    when others then null;
  end;

  return jsonb_build_object(
    'batch_id', v_batch_id,
    'recipe_id', v_recipe_id,
    'recipe_version_id', v_selected_version_id,
    'first_step_id', v_first_step_id,
    'step_count', v_step_count,
    'process_tree_summary', v_process_tree_summary,
    'warnings', coalesce(v_preview -> 'warnings', '[]'::jsonb)
  );
end;
$$;
revoke execute on function public.create_batch_from_recipe_tree_release(jsonb) from public, anon;
grant execute on function public.create_batch_from_recipe_tree_release(jsonb) to authenticated, service_role;
comment on function public.create_batch_from_recipe_tree_release(jsonb) is '{"version":3}';
