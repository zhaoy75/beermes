create or replace function public.recipe_process_tree_preview(
  p_recipe_version_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_recipe_body jsonb;
  v_recipe_version_status text;
  v_schema_version text;
  v_process_tree jsonb;
  v_dependencies jsonb;
  v_nodes jsonb := '[]'::jsonb;
  v_executable_steps jsonb := '[]'::jsonb;
  v_errors jsonb := '[]'::jsonb;
  v_warnings jsonb := '[]'::jsonb;
  v_append jsonb;
begin
  if p_recipe_version_id is null then
    raise exception 'RPTP001: p_recipe_version_id is required';
  end if;

  v_tenant := public._assert_tenant_admin();

  select
    rv.recipe_body_json,
    rv.status::text
  into
    v_recipe_body,
    v_recipe_version_status
  from mes.mst_recipe_version rv
  join mes.mst_recipe r
    on r.tenant_id = rv.tenant_id
   and r.id = rv.recipe_id
  where rv.tenant_id = v_tenant
    and rv.id = p_recipe_version_id
  limit 1;

  if v_recipe_body is null then
    raise exception 'RPTP002: recipe version not found';
  end if;

  if jsonb_typeof(v_recipe_body) <> 'object' then
    raise exception 'RPTP003: recipe_body_json must be a JSON object';
  end if;

  v_schema_version := nullif(btrim(coalesce(v_recipe_body ->> 'schema_version', '')), '');
  v_process_tree := v_recipe_body -> 'flow' -> 'process_tree';
  v_dependencies := v_recipe_body -> 'flow' -> 'dependencies';

  if coalesce(jsonb_typeof(v_process_tree), 'null') <> 'array' then
    raise exception 'RPTP004: recipe_body_json.flow.process_tree must be an array';
  end if;

  with recursive tree as (
    select
      root.value as node,
      f.node_id,
      f.node_code,
      f.node_name,
      f.node_type,
      f.sequence_value,
      f.execution_mode,
      ''::text as parent_path_key,
      null::text as parent_node_code,
      f.node_code as root_node_code,
      array[f.node_code]::text[] as path,
      array[f.node_name]::text[] as path_names,
      f.display_sequence,
      f.sort_key,
      0 as depth,
      f.child_count,
      f.children_invalid,
      f.allow_empty
    from jsonb_array_elements(v_process_tree) with ordinality as root(value, ord)
    cross join lateral (
      select
        nullif(btrim(coalesce(root.value ->> 'node_id', '')), '') as node_id,
        coalesce(
          nullif(btrim(coalesce(root.value ->> 'node_code', '')), ''),
          format('#%s', root.ord)
        ) as node_code,
        coalesce(
          nullif(btrim(coalesce(root.value ->> 'node_name', '')), ''),
          nullif(btrim(coalesce(root.value ->> 'node_code', '')), ''),
          format('#%s', root.ord)
        ) as node_name,
        nullif(btrim(coalesce(root.value ->> 'node_type', '')), '') as node_type,
        case
          when nullif(btrim(coalesce(root.value ->> 'sequence', '')), '') ~ '^[0-9]+$'
            then (root.value ->> 'sequence')::integer
          else null
        end as sequence_value,
        nullif(btrim(coalesce(root.value ->> 'execution_mode', '')), '') as execution_mode,
        case
          when nullif(btrim(coalesce(root.value ->> 'sequence', '')), '') ~ '^[0-9]+$'
            then (root.value ->> 'sequence')
          else '?'
        end as display_sequence,
        lpad(
          coalesce(
            case
              when nullif(btrim(coalesce(root.value ->> 'sequence', '')), '') ~ '^[0-9]+$'
                then (root.value ->> 'sequence')::integer
              else null
            end,
            2147483647
          )::text,
          10,
          '0'
        ) || ':' || coalesce(nullif(btrim(coalesce(root.value ->> 'node_code', '')), ''), format('#%s', root.ord)) as sort_key,
        case
          when jsonb_typeof(root.value -> 'children') = 'array' then jsonb_array_length(root.value -> 'children')
          else 0
        end as child_count,
        (root.value ? 'children') and coalesce(jsonb_typeof(root.value -> 'children'), 'null') <> 'array' as children_invalid,
        lower(coalesce(root.value ->> 'allow_empty', '')) = 'true' as allow_empty
    ) f

    union all

    select
      child.value as node,
      f.node_id,
      f.node_code,
      f.node_name,
      f.node_type,
      f.sequence_value,
      f.execution_mode,
      array_to_string(t.path, '/') as parent_path_key,
      t.node_code as parent_node_code,
      t.root_node_code,
      t.path || f.node_code,
      t.path_names || f.node_name,
      t.display_sequence || '.' || f.display_sequence,
      t.sort_key || '/' || f.sort_key,
      t.depth + 1,
      f.child_count,
      f.children_invalid,
      f.allow_empty
    from tree t
    cross join lateral jsonb_array_elements(
      case
        when t.child_count > 0 and not t.children_invalid then t.node -> 'children'
        else '[]'::jsonb
      end
    ) with ordinality as child(value, ord)
    cross join lateral (
      select
        nullif(btrim(coalesce(child.value ->> 'node_id', '')), '') as node_id,
        coalesce(
          nullif(btrim(coalesce(child.value ->> 'node_code', '')), ''),
          format('#%s', child.ord)
        ) as node_code,
        coalesce(
          nullif(btrim(coalesce(child.value ->> 'node_name', '')), ''),
          nullif(btrim(coalesce(child.value ->> 'node_code', '')), ''),
          format('#%s', child.ord)
        ) as node_name,
        nullif(btrim(coalesce(child.value ->> 'node_type', '')), '') as node_type,
        case
          when nullif(btrim(coalesce(child.value ->> 'sequence', '')), '') ~ '^[0-9]+$'
            then (child.value ->> 'sequence')::integer
          else null
        end as sequence_value,
        nullif(btrim(coalesce(child.value ->> 'execution_mode', '')), '') as execution_mode,
        case
          when nullif(btrim(coalesce(child.value ->> 'sequence', '')), '') ~ '^[0-9]+$'
            then (child.value ->> 'sequence')
          else '?'
        end as display_sequence,
        lpad(
          coalesce(
            case
              when nullif(btrim(coalesce(child.value ->> 'sequence', '')), '') ~ '^[0-9]+$'
                then (child.value ->> 'sequence')::integer
              else null
            end,
            2147483647
          )::text,
          10,
          '0'
        ) || ':' || coalesce(nullif(btrim(coalesce(child.value ->> 'node_code', '')), ''), format('#%s', child.ord)) as sort_key,
        case
          when jsonb_typeof(child.value -> 'children') = 'array' then jsonb_array_length(child.value -> 'children')
          else 0
        end as child_count,
        (child.value ? 'children') and coalesce(jsonb_typeof(child.value -> 'children'), 'null') <> 'array' as children_invalid,
        lower(coalesce(child.value ->> 'allow_empty', '')) = 'true' as allow_empty
    ) f
  )
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'source_node', node,
        'node_id', node_id,
        'node_code', node_code,
        'node_name', node_name,
        'node_type', node_type,
        'sequence', sequence_value,
        'execution_mode', execution_mode,
        'parent_path_key', parent_path_key,
        'parent_node_code', parent_node_code,
        'root_node_code', root_node_code,
        'path', to_jsonb(path),
        'path_names', to_jsonb(path_names),
        'display_sequence', display_sequence,
        'depth', depth,
        'sort_key', sort_key,
        'child_count', child_count,
        'children_invalid', children_invalid,
        'allow_empty', allow_empty,
        'hierarchy', jsonb_build_object(
          'node_id', node_id,
          'path', to_jsonb(path),
          'path_names', to_jsonb(path_names),
          'display_sequence', display_sequence,
          'depth', depth,
          'parent_node_code', parent_node_code,
          'root_node_code', root_node_code
        )
      )
      order by sort_key
    ),
    '[]'::jsonb
  )
  into v_nodes
  from tree;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP010',
      'message', 'node_required_field_missing',
      'field', req.field_name,
      'path', n.value -> 'path',
      'node_id', n.value ->> 'node_id',
      'node_code', n.value ->> 'node_code'
    )
    order by n.value ->> 'sort_key', req.field_name
  ), '[]'::jsonb)
  into v_append
  from jsonb_array_elements(v_nodes) as n(value)
  cross join lateral (
    values
      ('node_id'),
      ('node_code'),
      ('node_name'),
      ('node_type'),
      ('sequence'),
      ('execution_mode')
  ) as req(field_name)
  where nullif(btrim(coalesce(n.value -> 'source_node' ->> req.field_name, '')), '') is null;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP020',
      'message', 'node_sequence_invalid',
      'path', n.value -> 'path',
      'node_id', n.value ->> 'node_id',
      'node_code', n.value ->> 'node_code',
      'sequence', n.value -> 'source_node' ->> 'sequence'
    )
    order by n.value ->> 'sort_key'
  ), '[]'::jsonb)
  into v_append
  from jsonb_array_elements(v_nodes) as n(value)
  where nullif(btrim(coalesce(n.value -> 'source_node' ->> 'sequence', '')), '') is not null
    and not case
      when nullif(btrim(coalesce(n.value -> 'source_node' ->> 'sequence', '')), '') ~ '^[0-9]+$'
        then (n.value -> 'source_node' ->> 'sequence')::integer >= 1
      else false
    end;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP022',
      'message', 'node_children_must_be_array',
      'path', n.value -> 'path',
      'node_id', n.value ->> 'node_id',
      'node_code', n.value ->> 'node_code'
    )
    order by n.value ->> 'sort_key'
  ), '[]'::jsonb)
  into v_append
  from jsonb_array_elements(v_nodes) as n(value)
  where (n.value ->> 'children_invalid')::boolean;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP023',
      'message', 'execution_mode_invalid',
      'path', n.value -> 'path',
      'node_id', n.value ->> 'node_id',
      'node_code', n.value ->> 'node_code',
      'execution_mode', n.value ->> 'execution_mode'
    )
    order by n.value ->> 'sort_key'
  ), '[]'::jsonb)
  into v_append
  from jsonb_array_elements(v_nodes) as n(value)
  where nullif(btrim(coalesce(n.value ->> 'execution_mode', '')), '') is not null
    and n.value ->> 'execution_mode' not in ('group', 'executable', 'milestone');
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP024',
      'message', 'material_requirements_must_be_array',
      'path', n.value -> 'path',
      'node_id', n.value ->> 'node_id',
      'node_code', n.value ->> 'node_code'
    )
    order by n.value ->> 'sort_key'
  ), '[]'::jsonb)
  into v_append
  from jsonb_array_elements(v_nodes) as n(value)
  where (n.value -> 'source_node') ? 'material_requirements'
    and coalesce(jsonb_typeof(n.value -> 'source_node' -> 'material_requirements'), 'null') <> 'array';
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP025',
      'message', 'material_requirement_code_duplicate',
      'path', d.path,
      'node_id', d.node_id,
      'node_code', d.node_code,
      'requirement_code', d.requirement_code
    )
    order by d.sort_key, d.requirement_code
  ), '[]'::jsonb)
  into v_append
  from (
    select
      n.value ->> 'sort_key' as sort_key,
      n.value -> 'path' as path,
      n.value ->> 'node_id' as node_id,
      n.value ->> 'node_code' as node_code,
      req.value ->> 'requirement_code' as requirement_code
    from jsonb_array_elements(v_nodes) as n(value)
    cross join lateral jsonb_array_elements(
      case
        when jsonb_typeof(n.value -> 'source_node' -> 'material_requirements') = 'array'
          then n.value -> 'source_node' -> 'material_requirements'
        else '[]'::jsonb
      end
    ) as req(value)
    where nullif(btrim(coalesce(req.value ->> 'requirement_code', '')), '') is not null
    group by n.value ->> 'sort_key', n.value -> 'path', n.value ->> 'node_id', n.value ->> 'node_code', req.value ->> 'requirement_code'
    having count(*) > 1
  ) d;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP026',
      'message', 'material_requirement_required_field_missing',
      'field', req_field.field_name,
      'path', n.value -> 'path',
      'node_id', n.value ->> 'node_id',
      'node_code', n.value ->> 'node_code',
      'requirement_index', req.ord
    )
    order by n.value ->> 'sort_key', req.ord, req_field.field_name
  ), '[]'::jsonb)
  into v_append
  from jsonb_array_elements(v_nodes) as n(value)
  cross join lateral jsonb_array_elements(
    case
      when jsonb_typeof(n.value -> 'source_node' -> 'material_requirements') = 'array'
        then n.value -> 'source_node' -> 'material_requirements'
      else '[]'::jsonb
    end
  ) with ordinality as req(value, ord)
  cross join lateral (
    values
      ('requirement_code'),
      ('qty'),
      ('uom_code'),
      ('planning'),
      ('material_or_output_type')
  ) as req_field(field_name)
  where (
      (req_field.field_name = 'requirement_code' and nullif(btrim(coalesce(req.value ->> 'requirement_code', '')), '') is null)
      or (req_field.field_name = 'qty' and nullif(btrim(coalesce(req.value ->> 'qty', '')), '') is null)
      or (req_field.field_name = 'uom_code' and nullif(btrim(coalesce(req.value ->> 'uom_code', '')), '') is null)
      or (req_field.field_name = 'planning' and coalesce(jsonb_typeof(req.value -> 'planning'), 'null') <> 'object')
      or (
        req_field.field_name = 'material_or_output_type'
        and nullif(btrim(coalesce(req.value ->> 'material_type', req.value ->> 'material_type_code', req.value ->> 'output_material_type', '')), '') is null
      )
    );
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP029',
      'message', 'material_requirement_qty_invalid',
      'path', n.value -> 'path',
      'node_id', n.value ->> 'node_id',
      'node_code', n.value ->> 'node_code',
      'requirement_index', req.ord,
      'requirement_code', req.value ->> 'requirement_code',
      'qty', req.value -> 'qty'
    )
    order by n.value ->> 'sort_key', req.ord
  ), '[]'::jsonb)
  into v_append
  from jsonb_array_elements(v_nodes) as n(value)
  cross join lateral jsonb_array_elements(
    case
      when jsonb_typeof(n.value -> 'source_node' -> 'material_requirements') = 'array'
        then n.value -> 'source_node' -> 'material_requirements'
      else '[]'::jsonb
    end
  ) with ordinality as req(value, ord)
  where nullif(btrim(coalesce(req.value ->> 'qty', '')), '') is not null
    and case
      when jsonb_typeof(req.value -> 'qty') = 'number'
        then (req.value ->> 'qty')::numeric < 0
      else true
    end;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP027',
      'message', 'data_capture_template_shape_invalid',
      'field', d.field_name,
      'path', d.path,
      'node_id', d.node_id,
      'node_code', d.node_code
    )
    order by d.sort_key, d.field_name
  ), '[]'::jsonb)
  into v_append
  from (
    select
      n.value ->> 'sort_key' as sort_key,
      n.value -> 'path' as path,
      n.value ->> 'node_id' as node_id,
      n.value ->> 'node_code' as node_code,
      f.field_name
    from jsonb_array_elements(v_nodes) as n(value)
    cross join lateral (
      values
        ('data_capture_templates'),
        ('data_capture_template_codes')
    ) as f(field_name)
    where (n.value -> 'source_node') ? f.field_name
      and coalesce(jsonb_typeof(n.value -> 'source_node' -> f.field_name), 'null') <> 'array'
  ) d;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP028',
      'message', 'quality_check_code_duplicate',
      'path', d.path,
      'node_id', d.node_id,
      'node_code', d.node_code,
      'check_code', d.check_code
    )
    order by d.sort_key, d.check_code
  ), '[]'::jsonb)
  into v_append
  from (
    select
      n.value ->> 'sort_key' as sort_key,
      n.value -> 'path' as path,
      n.value ->> 'node_id' as node_id,
      n.value ->> 'node_code' as node_code,
      check_row.value ->> 'check_code' as check_code
    from jsonb_array_elements(v_nodes) as n(value)
    cross join lateral jsonb_array_elements(
      case
        when jsonb_typeof(n.value -> 'source_node' -> 'quality_checks') = 'array'
          then n.value -> 'source_node' -> 'quality_checks'
        else '[]'::jsonb
      end
    ) as check_row(value)
    where nullif(btrim(coalesce(check_row.value ->> 'check_code', '')), '') is not null
    group by n.value ->> 'sort_key', n.value -> 'path', n.value ->> 'node_id', n.value ->> 'node_code', check_row.value ->> 'check_code'
    having count(*) > 1
  ) d;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP011',
      'message', 'node_id_duplicate',
      'node_id', d.node_id,
      'paths', d.paths
    )
    order by d.node_id
  ), '[]'::jsonb)
  into v_append
  from (
    select
      n.value ->> 'node_id' as node_id,
      jsonb_agg(n.value -> 'path' order by n.value ->> 'sort_key') as paths
    from jsonb_array_elements(v_nodes) as n(value)
    where nullif(btrim(coalesce(n.value ->> 'node_id', '')), '') is not null
    group by n.value ->> 'node_id'
    having count(*) > 1
  ) d;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP012',
      'message', 'sibling_node_code_duplicate',
      'parent_path', d.parent_path_key,
      'node_code', d.node_code,
      'paths', d.paths
    )
    order by d.parent_path_key, d.node_code
  ), '[]'::jsonb)
  into v_append
  from (
    select
      n.value ->> 'parent_path_key' as parent_path_key,
      n.value ->> 'node_code' as node_code,
      jsonb_agg(n.value -> 'path' order by n.value ->> 'sort_key') as paths
    from jsonb_array_elements(v_nodes) as n(value)
    where nullif(btrim(coalesce(n.value ->> 'node_code', '')), '') is not null
    group by n.value ->> 'parent_path_key', n.value ->> 'node_code'
    having count(*) > 1
  ) d;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP013',
      'message', 'executable_node_code_duplicate',
      'node_code', d.node_code,
      'paths', d.paths
    )
    order by d.node_code
  ), '[]'::jsonb)
  into v_append
  from (
    select
      n.value ->> 'node_code' as node_code,
      jsonb_agg(n.value -> 'path' order by n.value ->> 'sort_key') as paths
    from jsonb_array_elements(v_nodes) as n(value)
    where n.value ->> 'execution_mode' = 'executable'
      and nullif(btrim(coalesce(n.value ->> 'node_code', '')), '') is not null
    group by n.value ->> 'node_code'
    having count(*) > 1
  ) d;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP014',
      'message', 'executable_node_has_children',
      'path', n.value -> 'path',
      'node_id', n.value ->> 'node_id',
      'node_code', n.value ->> 'node_code'
    )
    order by n.value ->> 'sort_key'
  ), '[]'::jsonb)
  into v_append
  from jsonb_array_elements(v_nodes) as n(value)
  where n.value ->> 'execution_mode' = 'executable'
    and (n.value ->> 'child_count')::integer > 0;
  v_errors := v_errors || v_append;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'code', 'RPTP019',
      'message', 'empty_group_node',
      'severity', case when v_recipe_version_status = 'draft' then 'warning' else 'error' end,
      'path', n.value -> 'path',
      'node_id', n.value ->> 'node_id',
      'node_code', n.value ->> 'node_code'
    )
    order by n.value ->> 'sort_key'
  ), '[]'::jsonb)
  into v_append
  from jsonb_array_elements(v_nodes) as n(value)
  where n.value ->> 'execution_mode' = 'group'
    and (n.value ->> 'child_count')::integer = 0
    and not (n.value ->> 'allow_empty')::boolean;

  if v_recipe_version_status = 'draft' then
    v_warnings := v_warnings || v_append;
  else
    v_errors := v_errors || v_append;
  end if;

  if not exists (
    select 1
    from jsonb_array_elements(v_nodes) as n(value)
    where n.value ->> 'execution_mode' = 'executable'
  ) then
    v_errors := v_errors || jsonb_build_array(jsonb_build_object(
      'code', 'RPTP015',
      'message', 'missing_executable_leaf'
    ));
  end if;

  if v_dependencies is not null and jsonb_typeof(v_dependencies) <> 'array' then
    v_errors := v_errors || jsonb_build_array(jsonb_build_object(
      'code', 'RPTP016',
      'message', 'dependencies_must_be_array'
    ));
  elsif jsonb_typeof(v_dependencies) = 'array' then
    select coalesce(jsonb_agg(
      jsonb_build_object(
        'code', 'RPTP016',
        'message', 'dependency_required_field_missing_or_invalid',
        'dependency_index', dep.ord,
        'field', req.field_name,
        'dependency', dep.value
      )
      order by dep.ord, req.field_name
    ), '[]'::jsonb)
    into v_append
    from jsonb_array_elements(v_dependencies) with ordinality as dep(value, ord)
    cross join lateral (
      values
        ('from_node_id'),
        ('to_node_id'),
        ('relation_type')
    ) as req(field_name)
    where nullif(btrim(coalesce(dep.value ->> req.field_name, '')), '') is null
       or (
         req.field_name = 'relation_type'
         and dep.value ->> req.field_name not in ('finish_start', 'start_start', 'finish_finish', 'start_finish')
       );
    v_errors := v_errors || v_append;

    select coalesce(jsonb_agg(
      jsonb_build_object(
        'code', 'RPTP017',
        'message', 'dependency_node_not_executable',
        'dependency_index', d.ord,
        'from_node_id', d.from_node_id,
        'to_node_id', d.to_node_id,
        'from_resolved', d.from_resolved,
        'to_resolved', d.to_resolved
      )
      order by d.ord
    ), '[]'::jsonb)
    into v_append
    from (
      select
        dep.ord,
        dep.value ->> 'from_node_id' as from_node_id,
        dep.value ->> 'to_node_id' as to_node_id,
        exists (
          select 1
          from jsonb_array_elements(v_nodes) as n(value)
          where n.value ->> 'execution_mode' = 'executable'
            and n.value ->> 'node_id' = dep.value ->> 'from_node_id'
        ) as from_resolved,
        exists (
          select 1
          from jsonb_array_elements(v_nodes) as n(value)
          where n.value ->> 'execution_mode' = 'executable'
            and n.value ->> 'node_id' = dep.value ->> 'to_node_id'
        ) as to_resolved
      from jsonb_array_elements(v_dependencies) with ordinality as dep(value, ord)
      where nullif(btrim(coalesce(dep.value ->> 'from_node_id', '')), '') is not null
        and nullif(btrim(coalesce(dep.value ->> 'to_node_id', '')), '') is not null
    ) d
    where not d.from_resolved or not d.to_resolved;
    v_errors := v_errors || v_append;

    with recursive valid_edges as (
      select distinct
        dep.value ->> 'from_node_id' as from_node_id,
        dep.value ->> 'to_node_id' as to_node_id
      from jsonb_array_elements(v_dependencies) as dep(value)
      where exists (
          select 1
          from jsonb_array_elements(v_nodes) as n(value)
          where n.value ->> 'execution_mode' = 'executable'
            and n.value ->> 'node_id' = dep.value ->> 'from_node_id'
        )
        and exists (
          select 1
          from jsonb_array_elements(v_nodes) as n(value)
          where n.value ->> 'execution_mode' = 'executable'
            and n.value ->> 'node_id' = dep.value ->> 'to_node_id'
        )
    ),
    walk as (
      select
        e.from_node_id as start_node_id,
        e.to_node_id as current_node_id,
        array[e.from_node_id, e.to_node_id]::text[] as path,
        e.to_node_id = e.from_node_id as cycle
      from valid_edges e

      union all

      select
        w.start_node_id,
        e.to_node_id,
        w.path || e.to_node_id,
        e.to_node_id = any(w.path) as cycle
      from walk w
      join valid_edges e
        on e.from_node_id = w.current_node_id
      where not w.cycle
        and array_length(w.path, 1) < 100
    )
    select coalesce(jsonb_agg(
      jsonb_build_object(
        'code', 'RPTP018',
        'message', 'dependency_cycle',
        'path', c.path
      )
      order by array_to_string(c.path, '>')
    ), '[]'::jsonb)
    into v_append
    from (
      select distinct path
      from walk
      where cycle
    ) c;
    v_errors := v_errors || v_append;
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'step_no', e.rn * 10,
      'node_id', e.node ->> 'node_id',
      'step_code', e.node ->> 'node_code',
      'step_name', e.node ->> 'node_name',
      'step_type', e.node ->> 'node_type',
      'path', e.node -> 'path',
      'path_names', e.node -> 'path_names',
      'display_sequence', e.node ->> 'display_sequence',
      'hierarchy', e.node -> 'hierarchy',
      'source_node', e.node -> 'source_node'
    )
    order by e.rn
  ), '[]'::jsonb)
  into v_executable_steps
  from (
    select
      n.value as node,
      row_number() over (order by n.value ->> 'sort_key') as rn
    from jsonb_array_elements(v_nodes) as n(value)
    where n.value ->> 'execution_mode' = 'executable'
  ) e;

  return jsonb_build_object(
    'recipe_version_id', p_recipe_version_id,
    'schema_version', v_schema_version,
    'version_status', v_recipe_version_status,
    'has_process_tree', true,
    'node_count', jsonb_array_length(v_nodes),
    'executable_steps', v_executable_steps,
    'warnings', v_warnings,
    'errors', v_errors,
    'can_release', jsonb_array_length(v_errors) = 0
  );
end;
$$;
revoke execute on function public.recipe_process_tree_preview(uuid) from public, anon;
grant execute on function public.recipe_process_tree_preview(uuid) to authenticated, service_role;
comment on function public.recipe_process_tree_preview(uuid) is '{"version":3}';
