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
  v_scale_factor numeric := 1;
  v_manufacturing_site_id uuid;
  v_recipe_code text;
  v_recipe_name text;
  v_selected_version_id uuid;
  v_selected_version_no integer;
  v_selected_version_label text;
  v_selected_version_status text;
  v_recipe_body jsonb;
  v_resolved_reference jsonb;
  v_batch_template_key text;
  v_batch_template_spec jsonb;
  v_batch_template_data_capture_templates jsonb;
  v_batch_template_step_capture_rules jsonb;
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
  v_step_data_capture_template_codes jsonb;
  v_step_data_capture_templates jsonb;
  v_unresolved_data_capture_template_codes jsonb;
  v_conflicting_data_capture_template_codes jsonb;
  v_step_material_inputs_scaled jsonb;
  v_step_material_requirements_scaled jsonb;
  v_step_material_outputs_scaled jsonb;
  v_step_planned_params jsonb;
  v_step_snapshot_json jsonb;
  v_step_count integer := 0;
  v_material jsonb;
  v_material_type_code text;
  v_material_type_id uuid;
  v_material_id uuid;
  v_material_code text;
  v_material_name text;
  v_material_identity_json jsonb;
  v_material_role text;
  v_uom_code text;
  v_uom_id uuid;
  v_recipe_qty numeric;
  v_planned_qty numeric;
  v_exists_in_steps boolean;
begin
  v_tenant := public._assert_tenant();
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
  v_scale_factor := coalesce(nullif(btrim(coalesce(v_doc ->> 'scale_factor', '')), '')::numeric, 1);
  begin
    v_manufacturing_site_id := nullif(btrim(coalesce(
      v_doc ->> 'manufacturing_site_id',
      v_doc ->> 'source_site_id',
      ''
    )), '')::uuid;
  exception
    when invalid_text_representation then
      raise exception 'CBTR030: manufacturing_site_id is invalid';
  end;

  if v_allow_draft then
    perform public._assert_tenant_admin();
  end if;

  if v_recipe_id is null then
    raise exception 'CBTR002: recipe_id is required or invalid';
  end if;

  if v_batch_code is null then
    raise exception 'CBTR003: batch_code is required';
  end if;

  if v_scale_factor <= 0 then
    raise exception 'CBTR027: scale_factor must be greater than 0';
  end if;

  if v_manufacturing_site_id is not null and not exists (
    select 1
    from public.mst_sites s
    where s.id = v_manufacturing_site_id
      and s.tenant_id = v_tenant
      and s.active = true
  ) then
    raise exception 'CBTR031: manufacturing_site_id must reference an active tenant site';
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

  v_batch_template_key := coalesce(
    nullif(btrim(coalesce(v_doc ->> 'batch_template_key', '')), ''),
    nullif(btrim(coalesce(v_recipe_body ->> 'batch_template_key', '')), ''),
    nullif(btrim(coalesce(v_recipe_body ->> 'default_batch_template_key', '')), ''),
    nullif(btrim(coalesce(v_recipe_body -> 'batch_template_ref' ->> 'def_key', '')), ''),
    nullif(btrim(coalesce(v_recipe_body -> 'execution' ->> 'batch_template_key', '')), ''),
    nullif(btrim(coalesce(v_recipe_body -> 'recipe_info' ->> 'batch_template_key', '')), '')
  );

  if v_batch_template_key is null
     and lower(nullif(btrim(coalesce(v_recipe_body -> 'recipe_info' ->> 'industry_type', '')), '')) = 'craft_beer' then
    v_batch_template_key := 'craft_beer_batch_execution_v1';
  end if;

  if v_batch_template_key is not null then
    select r.spec
      into v_batch_template_spec
    from public.registry_def r
    where r.kind = 'batch_template'
      and r.def_key = v_batch_template_key
      and r.is_active = true
      and (
        r.scope = 'system'
        or (r.scope = 'tenant' and r.owner_id = v_tenant)
      )
    order by case when r.scope = 'tenant' then 0 else 1 end, r.updated_at desc
    limit 1;

    if v_batch_template_spec is null then
      raise exception 'CBTR024: batch template not found'
        using detail = jsonb_build_object('batch_template_key', v_batch_template_key)::text;
    end if;

    if jsonb_typeof(v_batch_template_spec) <> 'object' then
      raise exception 'CBTR025: invalid batch template definition'
        using detail = jsonb_build_object('batch_template_key', v_batch_template_key)::text;
    end if;

    if coalesce(jsonb_typeof(v_batch_template_spec -> 'data_capture_templates'), 'null') not in ('array', 'null') then
      raise exception 'CBTR025: invalid batch template definition'
        using detail = jsonb_build_object(
          'batch_template_key', v_batch_template_key,
          'path', 'data_capture_templates',
          'reason', 'must_be_array'
        )::text;
    end if;

    if coalesce(jsonb_typeof(v_batch_template_spec -> 'step_capture_rules'), 'null') not in ('array', 'null') then
      raise exception 'CBTR025: invalid batch template definition'
        using detail = jsonb_build_object(
          'batch_template_key', v_batch_template_key,
          'path', 'step_capture_rules',
          'reason', 'must_be_array'
        )::text;
    end if;

    v_batch_template_data_capture_templates := case
      when jsonb_typeof(v_batch_template_spec -> 'data_capture_templates') = 'array'
        then v_batch_template_spec -> 'data_capture_templates'
      else '[]'::jsonb
    end;

    v_batch_template_step_capture_rules := case
      when jsonb_typeof(v_batch_template_spec -> 'step_capture_rules') = 'array'
        then v_batch_template_spec -> 'step_capture_rules'
      else '[]'::jsonb
    end;

    if exists (
      select 1
      from jsonb_array_elements(v_batch_template_step_capture_rules) with ordinality as rule_row(value, ord)
      where coalesce(jsonb_typeof(rule_row.value -> 'data_capture_template_codes'), 'null') not in ('array', 'null')
    ) then
      raise exception 'CBTR025: invalid batch template definition'
        using detail = jsonb_build_object(
          'batch_template_key', v_batch_template_key,
          'path', 'step_capture_rules[].data_capture_template_codes',
          'reason', 'must_be_array'
        )::text;
    end if;
  else
    v_batch_template_spec := '{}'::jsonb;
    v_batch_template_data_capture_templates := '[]'::jsonb;
    v_batch_template_step_capture_rules := '[]'::jsonb;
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
    scale_factor,
    manufacturing_site_id,
    meta,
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
    v_scale_factor,
    v_manufacturing_site_id,
    case
      when v_manufacturing_site_id is null then '{}'::jsonb
      else jsonb_build_object(
        'manufacturing_site_id', v_manufacturing_site_id,
        'source_site_id', v_manufacturing_site_id
      )
    end,
    coalesce(v_resolved_reference, '{}'::jsonb) || jsonb_build_object(
      'mes_recipe_id', v_recipe_id,
      'recipe_code', v_recipe_code,
      'recipe_name', v_recipe_name,
      'recipe_version_id', v_selected_version_id,
      'version_no', v_selected_version_no,
      'version_label', v_selected_version_label,
      'batch_template_key', v_batch_template_key,
      'batch_template_code', nullif(btrim(coalesce(v_batch_template_spec ->> 'template_code', '')), ''),
      'batch_template_version', v_batch_template_spec -> 'template_version',
      'scale_factor', v_scale_factor,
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

    with requested_codes as (
      select
        code,
        min(sort_order) as sort_order
      from (
        select
          code.value as code,
          code.ord::integer as sort_order
        from jsonb_array_elements_text(
          case
            when jsonb_typeof(v_node -> 'data_capture_template_codes') = 'array'
              then v_node -> 'data_capture_template_codes'
            else '[]'::jsonb
          end
        ) with ordinality as code(value, ord)

        union all

        select
          rule_code.value as code,
          (1000 + rule_row.ord::integer * 100 + rule_code.ord::integer) as sort_order
        from jsonb_array_elements(v_batch_template_step_capture_rules) with ordinality as rule_row(value, ord)
        cross join lateral jsonb_array_elements_text(
          case
            when jsonb_typeof(rule_row.value -> 'data_capture_template_codes') = 'array'
              then rule_row.value -> 'data_capture_template_codes'
            else '[]'::jsonb
          end
        ) with ordinality as rule_code(value, ord)
        where (
          nullif(btrim(coalesce(rule_row.value -> 'match' ->> 'node_code', '')), '') is not null
          and nullif(btrim(coalesce(rule_row.value -> 'match' ->> 'node_code', '')), '') = nullif(btrim(coalesce(v_node ->> 'node_code', v_step_code, '')), '')
        )
        or (
          nullif(btrim(coalesce(rule_row.value -> 'match' ->> 'step_code', '')), '') is not null
          and nullif(btrim(coalesce(rule_row.value -> 'match' ->> 'step_code', '')), '') = v_step_code
        )
        or (
          nullif(btrim(coalesce(rule_row.value -> 'match' ->> 'step_template_code', '')), '') is not null
          and nullif(btrim(coalesce(rule_row.value -> 'match' ->> 'step_template_code', '')), '') = nullif(btrim(coalesce(v_node ->> 'step_template_code', '')), '')
        )
        or (
          coalesce((rule_row.value -> 'match' ->> 'has_material_actions')::boolean, false)
          and exists (
            select 1
            from jsonb_array_elements(
              case
                when jsonb_typeof(v_node -> 'material_requirements') = 'array'
                  then v_node -> 'material_requirements'
                else '[]'::jsonb
              end
            ) as req(value)
            where jsonb_typeof(req.value -> 'execution') = 'object'
              and nullif(btrim(coalesce(req.value ->> 'material_type_code', req.value ->> 'material_type', '')), '') is not null
              and coalesce(lower(nullif(btrim(coalesce(req.value -> 'execution' ->> 'action_type', '')), '')), 'consume') <> 'produce'
          )
        )
      ) all_codes
      where nullif(btrim(code), '') is not null
      group by code
    )
    select coalesce(jsonb_agg(to_jsonb(code) order by sort_order), '[]'::jsonb)
      into v_step_data_capture_template_codes
    from requested_codes;

    select coalesce(jsonb_agg(to_jsonb(code.value) order by code.ord), '[]'::jsonb)
      into v_unresolved_data_capture_template_codes
    from jsonb_array_elements_text(coalesce(v_step_data_capture_template_codes, '[]'::jsonb)) with ordinality as code(value, ord)
    where not exists (
      select 1
      from jsonb_array_elements(v_batch_template_data_capture_templates) as template_row(value)
      where nullif(btrim(coalesce(template_row.value ->> 'template_code', '')), '') = code.value
    );

    if jsonb_array_length(coalesce(v_unresolved_data_capture_template_codes, '[]'::jsonb)) > 0 then
      raise exception 'CBTR026: unresolved data capture template code'
        using detail = jsonb_build_object(
          'batch_template_key', v_batch_template_key,
          'step_code', v_step_code,
          'node_code', nullif(btrim(coalesce(v_node ->> 'node_code', '')), ''),
          'unresolved_data_capture_template_codes', v_unresolved_data_capture_template_codes
        )::text;
    end if;

    select coalesce(jsonb_agg(to_jsonb(custom_code.code) order by custom_code.ord), '[]'::jsonb)
      into v_conflicting_data_capture_template_codes
    from (
      select nullif(btrim(coalesce(template_row.value ->> 'template_code', '')), '') as code, template_row.ord
      from jsonb_array_elements(
        case when jsonb_typeof(v_node -> 'data_capture_templates') = 'array' then v_node -> 'data_capture_templates' else '[]'::jsonb end
      ) with ordinality as template_row(value, ord)
    ) custom_code
    where exists (
      select 1
      from jsonb_array_elements_text(coalesce(v_step_data_capture_template_codes, '[]'::jsonb)) as requested(code)
      where requested.code = custom_code.code
    );

    if jsonb_array_length(v_conflicting_data_capture_template_codes) > 0 then
      raise exception 'CBTR029: reusable and custom data capture template codes conflict'
        using detail = jsonb_build_object(
          'step_code', v_step_code,
          'conflicting_data_capture_template_codes', v_conflicting_data_capture_template_codes
        )::text;
    end if;

    with requested_codes as (
      select
        code.value as code,
        code.ord::integer as sort_order
      from jsonb_array_elements_text(coalesce(v_step_data_capture_template_codes, '[]'::jsonb)) with ordinality as code(value, ord)
    ),
    batch_templates as (
      select
        template_row.value as template_value,
        requested_codes.sort_order,
        template_row.ord::integer as template_order
      from requested_codes
      join jsonb_array_elements(v_batch_template_data_capture_templates) with ordinality as template_row(value, ord)
        on nullif(btrim(coalesce(template_row.value ->> 'template_code', '')), '') = requested_codes.code
    ),
    legacy_templates as (
      select
        template_row.value as template_value,
        (100000 + template_row.ord::integer) as sort_order,
        template_row.ord::integer as template_order
      from jsonb_array_elements(
        case
          when jsonb_typeof(v_node -> 'data_capture_templates') = 'array'
            then v_node -> 'data_capture_templates'
          else '[]'::jsonb
        end
      ) with ordinality as template_row(value, ord)
      where not exists (
        select 1
        from batch_templates bt
        where nullif(btrim(coalesce(bt.template_value ->> 'template_code', '')), '') = nullif(btrim(coalesce(template_row.value ->> 'template_code', '')), '')
      )
    )
    select coalesce(jsonb_agg(template_value order by sort_order, template_order), '[]'::jsonb)
      into v_step_data_capture_templates
    from (
      select * from batch_templates
      union all
      select * from legacy_templates
    ) resolved_templates;

    select coalesce(jsonb_agg(
      case
        when nullif(btrim(coalesce(input_row.value ->> 'qty', '')), '') is null then input_row.value
        else input_row.value || jsonb_build_object(
          'qty', (input_row.value ->> 'qty')::numeric * v_scale_factor,
          'recipe_qty', (input_row.value ->> 'qty')::numeric,
          'scale_factor', v_scale_factor
        )
      end
      order by input_row.ord
    ), '[]'::jsonb)
      into v_step_material_inputs_scaled
    from jsonb_array_elements(
      case
        when jsonb_typeof(v_node -> 'material_inputs') = 'array'
          then v_node -> 'material_inputs'
        else '[]'::jsonb
      end
    ) with ordinality as input_row(value, ord);

    select coalesce(jsonb_agg(
      case
        when nullif(btrim(coalesce(req_row.value ->> 'qty', '')), '') is null then req_row.value
        else req_row.value || jsonb_build_object(
          'qty', (req_row.value ->> 'qty')::numeric * v_scale_factor,
          'recipe_qty', (req_row.value ->> 'qty')::numeric,
          'scale_factor', v_scale_factor
        )
      end
      order by req_row.ord
    ), '[]'::jsonb)
      into v_step_material_requirements_scaled
    from jsonb_array_elements(
      case
        when jsonb_typeof(v_node -> 'material_requirements') = 'array'
          then v_node -> 'material_requirements'
        else '[]'::jsonb
      end
    ) with ordinality as req_row(value, ord);

    select coalesce(jsonb_agg(
      case
        when nullif(btrim(coalesce(output_row.value ->> 'qty', output_row.value ->> 'planned_qty', '')), '') is null then output_row.value
        else output_row.value || jsonb_build_object(
          'qty', nullif(btrim(coalesce(output_row.value ->> 'qty', output_row.value ->> 'planned_qty', '')), '')::numeric * v_scale_factor,
          'planned_qty', nullif(btrim(coalesce(output_row.value ->> 'planned_qty', output_row.value ->> 'qty', '')), '')::numeric * v_scale_factor,
          'recipe_qty', nullif(btrim(coalesce(output_row.value ->> 'planned_qty', output_row.value ->> 'qty', '')), '')::numeric,
          'scale_factor', v_scale_factor
        )
      end
      order by output_row.ord
    ), '[]'::jsonb)
      into v_step_material_outputs_scaled
    from jsonb_array_elements(
      case
        when jsonb_typeof(v_node -> 'material_outputs') = 'array'
          then v_node -> 'material_outputs'
        else '[]'::jsonb
      end
    ) with ordinality as output_row(value, ord);

    v_step_planned_params := jsonb_strip_nulls(jsonb_build_object(
      'node_id', nullif(btrim(coalesce(v_node ->> 'node_id', '')), ''),
      'step_type', nullif(btrim(coalesce(v_node ->> 'step_type', v_node ->> 'node_type', '')), ''),
      'instructions', nullif(btrim(coalesce(v_node ->> 'instructions', '')), ''),
      'parameters', coalesce(v_node -> 'parameters', '[]'::jsonb),
      'material_requirements', v_step_material_requirements_scaled,
      'material_inputs', v_step_material_inputs_scaled,
      'material_outputs', v_step_material_outputs_scaled,
      'equipment_requirements', coalesce(v_node -> 'equipment_requirements', '[]'::jsonb),
      'data_capture_template_codes', case
        when jsonb_array_length(coalesce(v_step_data_capture_template_codes, '[]'::jsonb)) > 0
          then v_step_data_capture_template_codes
        else null
      end,
      'data_capture_templates', case
        when jsonb_array_length(coalesce(v_step_data_capture_templates, '[]'::jsonb)) > 0
          then v_step_data_capture_templates
        else null
      end,
      'batch_template_key', v_batch_template_key,
      'hierarchy', v_hierarchy
    ));

    v_step_snapshot_json := v_node || jsonb_strip_nulls(jsonb_build_object(
      'hierarchy', v_hierarchy,
      'material_requirements', v_step_material_requirements_scaled,
      'material_inputs', v_step_material_inputs_scaled,
      'material_outputs', v_step_material_outputs_scaled,
      'data_capture_template_codes', case
        when jsonb_array_length(coalesce(v_step_data_capture_template_codes, '[]'::jsonb)) > 0
          then v_step_data_capture_template_codes
        else null
      end,
      'data_capture_templates', case
        when jsonb_array_length(coalesce(v_step_data_capture_templates, '[]'::jsonb)) > 0
          then v_step_data_capture_templates
        else null
      end,
      'batch_template_key', v_batch_template_key
    ));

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
      v_step_planned_params,
      coalesce(v_node -> 'quality_checks', '[]'::jsonb),
      v_step_snapshot_json,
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
            v_step_material_requirements_scaled
          ) with ordinality as req(value, ord)
          where nullif(btrim(coalesce(req.value ->> 'material_type_code', req.value ->> 'material_type', '')), '') is not null
            and coalesce(req.value -> 'execution' ->> 'action_type', 'consume') <> 'produce'
        ),
        case
          when jsonb_array_length(v_step_material_inputs_scaled) > 0
            then v_step_material_inputs_scaled
          else '[]'::jsonb
        end
      ))
    loop
      v_material_type_code := coalesce(
        case
          when nullif(btrim(coalesce(v_material ->> 'requirement_code', '')), '') is not null
            then nullif(btrim(coalesce(v_material ->> 'material_type_code', '')), '')
          else nullif(btrim(coalesce(v_material ->> 'material_type_code', '')), '')
        end,
        case
          when nullif(btrim(coalesce(v_material ->> 'requirement_code', '')), '') is not null
            then nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '')
          else nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '')
        end,
        nullif(btrim(coalesce(v_material ->> 'material_type', '')), '')
      );
      v_material_id := nullif(btrim(coalesce(v_material ->> 'material_id', '')), '')::uuid;
      v_material_code := nullif(btrim(coalesce(v_material ->> 'material_code', '')), '');
      v_material_name := null;
      v_material_type_id := null;
      v_material_identity_json := '{}'::jsonb;
      v_uom_code := nullif(btrim(coalesce(v_material ->> 'uom_code', '')), '');
      v_recipe_qty := coalesce((v_material ->> 'recipe_qty')::numeric, (v_material ->> 'qty')::numeric, 0);
      v_planned_qty := coalesce((v_material ->> 'qty')::numeric, 0);

      if v_material_type_code is null then
        raise exception 'CBTR020: material requirement/input missing material_type'
          using detail = jsonb_build_object('step_code', v_step_code, 'node_id', v_node ->> 'node_id')::text;
      end if;
      if v_uom_code is null then
        raise exception 'CBTR021: material requirement/input missing uom_code'
          using detail = jsonb_build_object('step_code', v_step_code, 'node_id', v_node ->> 'node_id', 'material_type', v_material_type_code)::text;
      end if;

      if v_material_id is not null then
        select m.id, m.material_code, m.material_name, m.material_type_id
          into v_material_id, v_material_code, v_material_name, v_material_type_id
        from mes.mst_material m
        where m.tenant_id = v_tenant
          and m.id = v_material_id
          and m.status = 'active'
        limit 1;
      end if;
      if v_material_id is null then
        v_material_code := nullif(btrim(coalesce(v_material ->> 'material_code', '')), '');
      end if;

      if v_material_id is null and v_material_code is not null then
        select m.id, m.material_code, m.material_name, m.material_type_id
          into v_material_id, v_material_code, v_material_name, v_material_type_id
        from mes.mst_material m
        where m.tenant_id = v_tenant
          and m.material_code = v_material_code
          and m.status = 'active'
        order by m.updated_at desc
        limit 1;
      end if;

      if v_material_id is null
         and nullif(btrim(coalesce(v_material ->> 'material_type_code', '')), '') is not null
         and nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '') is not null
         and nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '') <> v_material_type_code then
        select m.id, m.material_code, m.material_name, m.material_type_id
          into v_material_id, v_material_code, v_material_name, v_material_type_id
        from mes.mst_material m
        where m.tenant_id = v_tenant
          and m.material_code = nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '')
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
        raise exception 'CBTR022: material type not found'
          using detail = jsonb_build_object('material_type', v_material_type_code, 'step_code', v_step_code)::text;
      end if;

      v_material_identity_json := jsonb_strip_nulls(jsonb_build_object(
        'material_id', v_material_id,
        'material_code', v_material_code,
        'material_name', coalesce(v_material_name, nullif(btrim(coalesce(v_material ->> 'material_name', '')), '')),
        'material_type_code', v_material_type_code
      ));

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
        v_material || v_material_identity_json || jsonb_build_object(
          'scale_factor', v_scale_factor,
          'recipe_qty', v_recipe_qty,
          'scaled_qty', v_planned_qty
        ),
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
        ) || v_material || v_material_identity_json || jsonb_build_object(
          'scale_factor', v_scale_factor,
          'recipe_qty', v_recipe_qty,
          'scaled_qty', v_planned_qty
        )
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
    v_material_id := nullif(btrim(coalesce(v_material ->> 'material_id', '')), '')::uuid;
    v_material_code := nullif(btrim(coalesce(v_material ->> 'material_code', '')), '');
    v_material_name := null;
    v_material_type_id := null;
    v_material_identity_json := '{}'::jsonb;
    v_material_role := nullif(btrim(coalesce(v_material ->> 'material_role', '')), '');
    v_uom_code := nullif(btrim(coalesce(v_material ->> 'uom_code', '')), '');
    v_recipe_qty := coalesce((v_material ->> 'qty')::numeric, 0);
    v_planned_qty := v_recipe_qty * v_scale_factor;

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
            then nullif(btrim(coalesce(input_row.value ->> 'material_type_code', '')), '')
          else nullif(btrim(coalesce(input_row.value ->> 'material_type_code', '')), '')
        end,
        case
          when nullif(btrim(coalesce(input_row.value ->> 'requirement_code', '')), '') is not null
            then nullif(btrim(split_part(coalesce(input_row.value ->> 'material_type', ''), ':', 1)), '')
          else nullif(btrim(split_part(coalesce(input_row.value ->> 'material_type', ''), ':', 1)), '')
        end,
        nullif(btrim(coalesce(input_row.value ->> 'material_type', '')), '')
      ) = v_material_type_code
    );

    if v_exists_in_steps then
      continue;
    end if;

    if v_material_id is not null then
      select m.id, m.material_code, m.material_name, m.material_type_id
        into v_material_id, v_material_code, v_material_name, v_material_type_id
      from mes.mst_material m
      where m.tenant_id = v_tenant
        and m.id = v_material_id
        and m.status = 'active'
      limit 1;
    end if;
    if v_material_id is null then
      v_material_code := nullif(btrim(coalesce(v_material ->> 'material_code', '')), '');
    end if;

    if v_material_id is null and v_material_code is not null then
      select m.id, m.material_code, m.material_name, m.material_type_id
        into v_material_id, v_material_code, v_material_name, v_material_type_id
      from mes.mst_material m
      where m.tenant_id = v_tenant
        and m.material_code = v_material_code
        and m.status = 'active'
      order by m.updated_at desc
      limit 1;
    end if;

    if v_material_id is null
       and nullif(btrim(coalesce(v_material ->> 'material_type_code', '')), '') is not null
       and nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '') is not null
       and nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '') <> v_material_type_code then
      select m.id, m.material_code, m.material_name, m.material_type_id
        into v_material_id, v_material_code, v_material_name, v_material_type_id
      from mes.mst_material m
      where m.tenant_id = v_tenant
        and m.material_code = nullif(btrim(split_part(coalesce(v_material ->> 'material_type', ''), ':', 1)), '')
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
      raise exception 'CBTR022: material type not found'
        using detail = jsonb_build_object('material_type', v_material_type_code, 'source', 'materials.required_or_optional')::text;
    end if;

    v_material_identity_json := jsonb_strip_nulls(jsonb_build_object(
      'material_id', v_material_id,
      'material_code', v_material_code,
      'material_name', coalesce(v_material_name, nullif(btrim(coalesce(v_material ->> 'material_name', '')), '')),
      'material_type_code', v_material_type_code
    ));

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
      v_material || v_material_identity_json || jsonb_build_object(
        'scale_factor', v_scale_factor,
        'recipe_qty', v_recipe_qty,
        'scaled_qty', v_planned_qty
      ),
      jsonb_build_object('source', 'materials.required_or_optional') || v_material || v_material_identity_json || jsonb_build_object(
        'scale_factor', v_scale_factor,
        'recipe_qty', v_recipe_qty,
        'scaled_qty', v_planned_qty
      )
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
        'scale_factor', v_scale_factor,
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
comment on function public.create_batch_from_recipe_tree_release(jsonb) is '{"version":10}';
