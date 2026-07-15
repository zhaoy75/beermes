create or replace function public._raw_material_generate_doc_no(p_prefix text, p_movement_at timestamptz default now())
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  return p_prefix
    || '-'
    || to_char((coalesce(p_movement_at, now()) at time zone 'Asia/Tokyo')::date, 'YYYYMMDD')
    || '-'
    || upper(substr(md5(gen_random_uuid()::text), 1, 6));
end;
$$;

create or replace function public._raw_material_generate_lot_no(p_prefix text default 'LOT-RM', p_movement_at timestamptz default now())
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  return p_prefix
    || '-'
    || to_char((coalesce(p_movement_at, now()) at time zone 'Asia/Tokyo')::date, 'YYYYMMDD')
    || '-'
    || upper(substr(md5(gen_random_uuid()::text), 1, 6));
end;
$$;

drop function if exists public._raw_material_lot_site_qty(uuid, uuid, uuid);

create or replace function public._raw_material_lot_site_qty(
  p_tenant uuid,
  p_lot_id uuid,
  p_site_id uuid,
  p_uom_id uuid default null
)
returns numeric
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_qty numeric;
begin
  select coalesce(sum(delta_qty), 0)
    into v_qty
  from (
    select l.qty as delta_qty
    from public.inv_movement_lines l
    join public.inv_movements m
      on m.id = l.movement_id
     and m.tenant_id = l.tenant_id
    where l.tenant_id = p_tenant
      and m.status = 'posted'
      and m.dest_site_id = p_site_id
      and (p_uom_id is null or l.uom_id = p_uom_id)
      and coalesce(
        l.lot_id,
        case
          when l.meta ->> 'lot_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            then (l.meta ->> 'lot_id')::uuid
          else null
        end
      ) = p_lot_id

    union all

    select -l.qty as delta_qty
    from public.inv_movement_lines l
    join public.inv_movements m
      on m.id = l.movement_id
     and m.tenant_id = l.tenant_id
    where l.tenant_id = p_tenant
      and m.status = 'posted'
      and m.src_site_id = p_site_id
      and (p_uom_id is null or l.uom_id = p_uom_id)
      and coalesce(
        l.lot_id,
        case
          when l.meta ->> 'lot_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            then (l.meta ->> 'lot_id')::uuid
          else null
        end
      ) = p_lot_id
  ) movements;

  return coalesce(v_qty, 0);
end;
$$;

create or replace function public._raw_material_refresh_projection_locked(
  p_tenant uuid,
  p_lot_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_lot record;
  v_rows jsonb;
begin
  if p_tenant is null or p_lot_id is null then
    raise exception 'RMPRJ001: tenant and lot id are required';
  end if;

  select id, uom_id
    into v_lot
  from public.lot
  where tenant_id = p_tenant
    and id = p_lot_id
  for update;

  if not found then
    raise exception 'RMPRJ002: lot not found: %', p_lot_id;
  end if;

  if exists (
    select 1
    from public.inv_movement_lines l
    join public.inv_movements m
      on m.id = l.movement_id
     and m.tenant_id = l.tenant_id
    where l.tenant_id = p_tenant
      and m.status = 'posted'
      and l.uom_id is distinct from v_lot.uom_id
      and coalesce(
        l.lot_id,
        case
          when l.meta ->> 'lot_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            then (l.meta ->> 'lot_id')::uuid
          else null
        end
      ) = p_lot_id
  ) then
    raise exception 'RMPRJ003: lot % has posted movements with a different uom', p_lot_id;
  end if;

  delete from public.inv_inventory
  where tenant_id = p_tenant
    and lot_id = p_lot_id;

  with movement_deltas as (
    select m.dest_site_id as site_id, l.dst_equipment_id as equipment_id, l.qty as delta_qty
    from public.inv_movement_lines l
    join public.inv_movements m
      on m.id = l.movement_id
     and m.tenant_id = l.tenant_id
    where l.tenant_id = p_tenant
      and m.status = 'posted'
      and m.dest_site_id is not null
      and l.uom_id = v_lot.uom_id
      and coalesce(
        l.lot_id,
        case
          when l.meta ->> 'lot_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            then (l.meta ->> 'lot_id')::uuid
          else null
        end
      ) = p_lot_id

    union all

    select m.src_site_id as site_id, l.src_equipment_id as equipment_id, -l.qty as delta_qty
    from public.inv_movement_lines l
    join public.inv_movements m
      on m.id = l.movement_id
     and m.tenant_id = l.tenant_id
    where l.tenant_id = p_tenant
      and m.status = 'posted'
      and m.src_site_id is not null
      and l.uom_id = v_lot.uom_id
      and coalesce(
        l.lot_id,
        case
          when l.meta ->> 'lot_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            then (l.meta ->> 'lot_id')::uuid
          else null
        end
      ) = p_lot_id
  ),
  balances as (
    select d.site_id, d.equipment_id, sum(d.delta_qty) as qty
    from movement_deltas d
    join public.mst_sites s
      on s.id = d.site_id
     and s.tenant_id = p_tenant
    join public.registry_def r
      on r.def_id = s.site_type_id
     and r.kind = 'site_type'
     and r.is_active = true
    group by d.site_id, d.equipment_id
    having sum(d.delta_qty) > 0
       and coalesce((max(r.spec ->> 'inventory_count_flg'))::boolean, true) = true
  ),
  inserted as (
    insert into public.inv_inventory (tenant_id, site_id, equipment_id, lot_id, qty, uom_id)
    select p_tenant, b.site_id, b.equipment_id, p_lot_id, b.qty, v_lot.uom_id
    from balances b
    returning site_id, equipment_id, qty, uom_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'site_id', site_id,
    'equipment_id', equipment_id,
    'qty', qty,
    'uom_id', uom_id
  )), '[]'::jsonb)
    into v_rows
  from inserted;

  return jsonb_build_object('lot_id', p_lot_id, 'inventory', coalesce(v_rows, '[]'::jsonb));
end;
$$;

create or replace function public._raw_material_assert_inventory_counting_site(
  p_tenant uuid,
  p_site_id uuid,
  p_error_code text default 'RMSITE001'
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if p_tenant is null or p_site_id is null then
    raise exception '%: tenant and site id are required', coalesce(nullif(p_error_code, ''), 'RMSITE001');
  end if;

  if not exists (
    select 1
    from public.mst_sites site
    join public.registry_def site_type
      on site_type.def_id = site.site_type_id
     and site_type.kind = 'site_type'
     and site_type.is_active = true
    where site.tenant_id = p_tenant
      and site.id = p_site_id
      and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true) = true
  ) then
    raise exception '%: site must be inventory-counting', coalesce(nullif(p_error_code, ''), 'RMSITE001');
  end if;
end;
$$;

comment on function public._raw_material_assert_inventory_counting_site(uuid, uuid, text) is '{"version":1}';

create or replace function public._raw_material_validate_attr_values(
  p_tenant uuid,
  p_attr_values jsonb default '[]'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_attr jsonb;
  v_attr_id bigint;
  v_definition public.attr_def%rowtype;
  v_data_type text;
  v_value_count integer;
  v_value_text text;
  v_value_num numeric;
  v_value_date date;
  v_value_ts timestamptz;
  v_value_ref_type_id uuid;
  v_registry_def_id uuid;
  v_uom_id uuid;
begin
  if p_tenant is null then
    raise exception 'RMATTR004: tenant is required';
  end if;
  if coalesce(jsonb_typeof(p_attr_values), 'null') <> 'array' then
    raise exception 'RMATTR001: attr_values must be an array';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(p_attr_values) attr(value)
    where jsonb_typeof(attr.value) <> 'object'
  ) then
    raise exception 'RMATTR005: every attribute value must be an object';
  end if;

  for v_attr in select value from jsonb_array_elements(p_attr_values)
  loop
    begin
      v_attr_id := nullif(btrim(coalesce(v_attr ->> 'attr_id', '')), '')::bigint;
    exception when invalid_text_representation or numeric_value_out_of_range then
      raise exception 'RMATTR003: attr_id is required and must be a bigint';
    end;
    if v_attr_id is null then
      raise exception 'RMATTR003: attr_id is required and must be a bigint';
    end if;

    select definition.* into v_definition
    from public.attr_def definition
    where definition.tenant_id = p_tenant
      and definition.attr_id = v_attr_id
      and definition.domain = 'lot'
      and definition.is_active;
    if not found then
      raise exception 'RMATTR006: active lot attribute definition not found: %', v_attr_id;
    end if;

    v_value_count :=
      case when nullif(btrim(coalesce(v_attr ->> 'value_text', '')), '') is null then 0 else 1 end
      + case when v_attr ? 'value_num' and v_attr -> 'value_num' <> 'null'::jsonb then 1 else 0 end
      + case when v_attr ? 'value_bool' and v_attr -> 'value_bool' <> 'null'::jsonb then 1 else 0 end
      + case when v_attr ? 'value_date' and v_attr -> 'value_date' <> 'null'::jsonb then 1 else 0 end
      + case when v_attr ? 'value_ts' and v_attr -> 'value_ts' <> 'null'::jsonb then 1 else 0 end
      + case when v_attr ? 'value_json' and v_attr -> 'value_json' <> 'null'::jsonb then 1 else 0 end
      + case when nullif(btrim(coalesce(v_attr ->> 'value_ref_type_id', '')), '') is null then 0 else 1 end;
    if v_value_count <> 1 then
      raise exception 'RMATTR007: attribute % requires exactly one non-null value', v_attr_id;
    end if;

    begin
      v_uom_id := nullif(btrim(coalesce(v_attr ->> 'uom_id', '')), '')::uuid;
    exception when invalid_text_representation then
      raise exception 'RMATTR008: attribute % has an invalid UOM id', v_attr_id;
    end;
    if v_uom_id is distinct from v_definition.uom_id then
      raise exception 'RMATTR008: attribute % UOM must match its definition', v_attr_id;
    end if;

    v_data_type := lower(btrim(v_definition.data_type));
    if v_data_type in ('string', 'text', 'enum') then
      if nullif(btrim(coalesce(v_attr ->> 'value_text', '')), '') is null then
        raise exception 'RMATTR009: attribute % requires value_text', v_attr_id;
      end if;
      v_value_text := btrim(v_attr ->> 'value_text');
      if nullif(btrim(coalesce(v_definition.text_regex, '')), '') is not null then
        begin
          if v_value_text !~ v_definition.text_regex then
            raise exception 'RMATTR010: attribute % does not match its text pattern', v_attr_id;
          end if;
        exception when invalid_regular_expression then
          raise exception 'RMATTR010: attribute % has an invalid configured text pattern', v_attr_id;
        end;
      end if;
      if v_definition.allowed_values is not null
         and (case jsonb_typeof(v_definition.allowed_values)
           when 'array' then jsonb_array_length(v_definition.allowed_values) > 0
           when 'object' then exists (
             select 1 from jsonb_object_keys(v_definition.allowed_values)
           )
           else false
         end)
         and not (
           (
             jsonb_typeof(v_definition.allowed_values) = 'array'
             and exists (
               select 1
               from jsonb_array_elements_text(v_definition.allowed_values) allowed(value)
               where btrim(allowed.value) = v_value_text
             )
           )
           or (
             jsonb_typeof(v_definition.allowed_values) = 'object'
             and (
               v_definition.allowed_values ? v_value_text
               or exists (
                 select 1
                 from jsonb_each_text(v_definition.allowed_values) allowed(key, value)
                 where btrim(allowed.value) = v_value_text
               )
             )
           )
         ) then
        raise exception 'RMATTR011: attribute % is outside its allowed values', v_attr_id;
      end if;
    elsif v_data_type in ('number', 'numeric', 'decimal', 'integer') then
      if not (v_attr ? 'value_num') or v_attr -> 'value_num' = 'null'::jsonb then
        raise exception 'RMATTR009: attribute % requires value_num', v_attr_id;
      end if;
      begin
        v_value_num := (v_attr ->> 'value_num')::numeric;
      exception when invalid_text_representation or numeric_value_out_of_range then
        raise exception 'RMATTR012: attribute % requires a valid finite number', v_attr_id;
      end;
      if v_value_num::text in ('NaN', 'Infinity', '-Infinity')
         or (v_data_type = 'integer' and trunc(v_value_num) <> v_value_num)
         or (v_definition.num_min is not null and v_value_num < v_definition.num_min)
         or (v_definition.num_max is not null and v_value_num > v_definition.num_max) then
        raise exception 'RMATTR012: attribute % violates its numeric constraints', v_attr_id;
      end if;
    elsif v_data_type in ('boolean', 'bool') then
      if not (v_attr ? 'value_bool')
         or jsonb_typeof(v_attr -> 'value_bool') <> 'boolean' then
        raise exception 'RMATTR009: attribute % requires boolean value_bool', v_attr_id;
      end if;
    elsif v_data_type = 'date' then
      if not (v_attr ? 'value_date')
         or jsonb_typeof(v_attr -> 'value_date') <> 'string'
         or coalesce(v_attr ->> 'value_date', '') !~ '^\d{4}-\d{2}-\d{2}$' then
        raise exception 'RMATTR009: attribute % requires YYYY-MM-DD value_date', v_attr_id;
      end if;
      begin
        v_value_date := (v_attr ->> 'value_date')::date;
      exception when invalid_datetime_format or datetime_field_overflow then
        raise exception 'RMATTR013: attribute % has an invalid date', v_attr_id;
      end;
    elsif v_data_type in ('timestamp', 'timestamptz', 'datetime') then
      if not (v_attr ? 'value_ts')
         or jsonb_typeof(v_attr -> 'value_ts') <> 'string'
         or coalesce(v_attr ->> 'value_ts', '') !~* '(z|[+-]\d{2}:\d{2})$' then
        raise exception 'RMATTR009: attribute % requires timezone-qualified value_ts', v_attr_id;
      end if;
      begin
        v_value_ts := (v_attr ->> 'value_ts')::timestamptz;
      exception when invalid_datetime_format or datetime_field_overflow then
        raise exception 'RMATTR013: attribute % has an invalid timestamp', v_attr_id;
      end;
    elsif v_data_type = 'json' then
      if not (v_attr ? 'value_json') or v_attr -> 'value_json' = 'null'::jsonb then
        raise exception 'RMATTR009: attribute % requires value_json', v_attr_id;
      end if;
    elsif v_data_type = 'ref' then
      if v_definition.ref_kind = 'type_def' then
        if nullif(btrim(coalesce(v_attr ->> 'value_ref_type_id', '')), '') is null then
          raise exception 'RMATTR009: attribute % requires value_ref_type_id', v_attr_id;
        end if;
        begin
          v_value_ref_type_id := (v_attr ->> 'value_ref_type_id')::uuid;
        exception when invalid_text_representation then
          raise exception 'RMATTR014: attribute % has an invalid type reference', v_attr_id;
        end;
        if not exists (
          select 1
          from public.type_def reference
          where reference.tenant_id = p_tenant
            and reference.type_id = v_value_ref_type_id
            and reference.domain = v_definition.ref_domain
            and reference.is_active
        ) then
          raise exception 'RMATTR014: attribute % type reference is inactive or outside its domain', v_attr_id;
        end if;
      elsif v_definition.ref_kind = 'registry_def' then
        if not (v_attr ? 'value_json')
           or jsonb_typeof(v_attr -> 'value_json') <> 'object'
           or nullif(btrim(coalesce(v_attr #>> '{value_json,def_id}', '')), '') is null
           or v_attr #>> '{value_json,kind}' is distinct from v_definition.ref_domain then
          raise exception 'RMATTR009: attribute % requires a typed registry value_json reference', v_attr_id;
        end if;
        begin
          v_registry_def_id := (v_attr #>> '{value_json,def_id}')::uuid;
        exception when invalid_text_representation then
          raise exception 'RMATTR014: attribute % has an invalid registry reference', v_attr_id;
        end;
        if not exists (
          select 1
          from public.registry_def reference
          where reference.def_id = v_registry_def_id
            and reference.kind = v_definition.ref_domain
            and reference.is_active
            and (
              reference.scope = 'system'
              or (reference.scope = 'tenant' and reference.owner_id = p_tenant)
              or (reference.scope = 'user' and reference.owner_id = auth.uid())
            )
        ) then
          raise exception 'RMATTR014: attribute % registry reference is inactive or outside its kind', v_attr_id;
        end if;
      else
        raise exception 'RMATTR014: attribute % uses an unsupported reference kind', v_attr_id;
      end if;
    else
      raise exception 'RMATTR015: attribute % uses unsupported data type %', v_attr_id, v_definition.data_type;
    end if;
  end loop;
end;
$$;
comment on function public._raw_material_validate_attr_values(uuid, jsonb) is '{"version":1}';

create or replace function public._raw_material_save_lot_attrs(
  p_tenant uuid,
  p_lot_id uuid,
  p_attr_values jsonb default '[]'::jsonb,
  p_delete_attr_ids jsonb default '[]'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_attr jsonb;
  v_attr_id bigint;
begin
  if p_attr_values is null then
    p_attr_values := '[]'::jsonb;
  end if;
  if p_delete_attr_ids is null then
    p_delete_attr_ids := '[]'::jsonb;
  end if;
  if jsonb_typeof(p_attr_values) <> 'array' then
    raise exception 'RMATTR001: attr_values must be an array';
  end if;
  if jsonb_typeof(p_delete_attr_ids) <> 'array' then
    raise exception 'RMATTR002: delete_attr_ids must be an array';
  end if;

  delete from public.entity_attr ea
  where ea.tenant_id = p_tenant
    and ea.entity_type = 'lot'
    and ea.entity_id = p_lot_id
    and ea.attr_id in (
      select value::bigint
      from jsonb_array_elements_text(p_delete_attr_ids)
      where nullif(value, '') is not null
    );

  for v_attr in select value from jsonb_array_elements(p_attr_values)
  loop
    v_attr_id := nullif(v_attr ->> 'attr_id', '')::bigint;
    if v_attr_id is null then
      raise exception 'RMATTR003: attr_id is required';
    end if;

    insert into public.entity_attr (
      tenant_id,
      entity_type,
      entity_id,
      attr_id,
      value_text,
      value_num,
      value_bool,
      value_date,
      value_ts,
      value_json,
      value_ref_type_id,
      uom_id,
      updated_at,
      updated_by
    ) values (
      p_tenant,
      'lot',
      p_lot_id,
      v_attr_id,
      nullif(v_attr ->> 'value_text', ''),
      nullif(v_attr ->> 'value_num', '')::numeric,
      nullif(v_attr ->> 'value_bool', '')::boolean,
      nullif(v_attr ->> 'value_date', '')::date,
      nullif(v_attr ->> 'value_ts', '')::timestamptz,
      case when v_attr ? 'value_json' then v_attr -> 'value_json' else null end,
      nullif(v_attr ->> 'value_ref_type_id', '')::uuid,
      nullif(v_attr ->> 'uom_id', '')::uuid,
      now(),
      auth.uid()
    )
    on conflict (tenant_id, entity_type, entity_id, attr_id)
    do update set
      value_text = excluded.value_text,
      value_num = excluded.value_num,
      value_bool = excluded.value_bool,
      value_date = excluded.value_date,
      value_ts = excluded.value_ts,
      value_json = excluded.value_json,
      value_ref_type_id = excluded.value_ref_type_id,
      uom_id = excluded.uom_id,
      updated_at = now(),
      updated_by = auth.uid();
  end loop;
end;
$$;

create or replace function public._raw_material_posted_movement(
  p_tenant uuid,
  p_doc_no text,
  p_doc_type public.inv_doc_type,
  p_movement_at timestamptz,
  p_src_site_id uuid,
  p_dest_site_id uuid,
  p_reason text,
  p_notes text,
  p_meta jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_movement_id uuid;
begin
  insert into public.inv_movements (
    tenant_id,
    doc_no,
    doc_type,
    status,
    movement_at,
    src_site_id,
    dest_site_id,
    reason,
    notes,
    meta,
    created_by
  ) values (
    p_tenant,
    p_doc_no,
    p_doc_type,
    'posted',
    coalesce(p_movement_at, now()),
    p_src_site_id,
    p_dest_site_id,
    nullif(p_reason, ''),
    nullif(p_notes, ''),
    coalesce(p_meta, '{}'::jsonb),
    auth.uid()
  )
  returning id into v_movement_id;

  return v_movement_id;
end;
$$;

create or replace function public.raw_material_inventory_create(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_material_id uuid;
  v_site_id uuid;
  v_uom_id uuid;
  v_qty numeric;
  v_lot_id uuid;
  v_lot_no text;
  v_doc_no text;
  v_movement_at timestamptz;
  v_movement_id uuid;
  v_line_id uuid;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'RMINVC001: p_doc object is required';
  end if;

  v_tenant := public._assert_tenant();
  v_material_id := nullif(p_doc ->> 'material_id', '')::uuid;
  v_site_id := nullif(p_doc ->> 'site_id', '')::uuid;
  v_uom_id := nullif(p_doc ->> 'uom_id', '')::uuid;
  v_qty := coalesce(nullif(p_doc ->> 'qty', '')::numeric, 0);
  v_movement_at := coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, now());
  v_doc_no := coalesce(nullif(btrim(p_doc ->> 'doc_no'), ''), public._raw_material_generate_doc_no('RMINV', v_movement_at));
  v_lot_no := coalesce(nullif(btrim(p_doc ->> 'lot_no'), ''), public._raw_material_generate_lot_no('LOT-RM', v_movement_at));

  if v_material_id is null or v_site_id is null or v_uom_id is null or v_qty <= 0 then
    raise exception 'RMINVC002: material_id, site_id, uom_id, and positive qty are required';
  end if;
  perform public._raw_material_assert_inventory_counting_site(v_tenant, v_site_id, 'RMINVC003');
  perform public._inventory_stocktake_lock_sites_shared(v_tenant, array[v_site_id]);
  perform public._inventory_assert_no_active_stocktake(v_tenant, array[v_site_id], 'RMINVC409');

  insert into public.lot (
    tenant_id,
    lot_no,
    material_id,
    site_id,
    qty,
    uom_id,
    status,
    meta
  ) values (
    v_tenant,
    v_lot_no,
    v_material_id,
    v_site_id,
    v_qty,
    v_uom_id,
    'active',
    coalesce(p_doc -> 'lot_meta', '{}'::jsonb) || jsonb_build_object('source', 'raw_material_inventory_create')
  )
  returning id into v_lot_id;

  perform public._raw_material_save_lot_attrs(
    v_tenant,
    v_lot_id,
    coalesce(p_doc -> 'attr_values', '[]'::jsonb),
    coalesce(p_doc -> 'delete_attr_ids', '[]'::jsonb)
  );

  v_movement_id := public._raw_material_posted_movement(
    v_tenant,
    v_doc_no,
    'adjustment'::public.inv_doc_type,
    v_movement_at,
    null,
    v_site_id,
    'raw_material_inventory_create',
    p_doc ->> 'notes',
    jsonb_build_object('source', 'raw_material_inventory_create', 'lot_id', v_lot_id)
  );

  insert into public.inv_movement_lines (
    tenant_id,
    movement_id,
    line_no,
    material_id,
    lot_id,
    qty,
    uom_id,
    meta
  ) values (
    v_tenant,
    v_movement_id,
    1,
    v_material_id,
    v_lot_id,
    v_qty,
    v_uom_id,
    jsonb_build_object('lot_id', v_lot_id)
  )
  returning id into v_line_id;

  insert into public.lot_edge (
    tenant_id,
    movement_id,
    movement_line_id,
    edge_type,
    from_lot_id,
    to_lot_id,
    qty,
    uom_id,
    meta
  ) values (
    v_tenant,
    v_movement_id,
    v_line_id,
    'PRODUCE'::public.lot_edge_type,
    null,
    v_lot_id,
    v_qty,
    v_uom_id,
    jsonb_build_object('source', 'raw_material_inventory_create')
  );

  perform public._raw_material_refresh_projection_locked(v_tenant, v_lot_id);

  return jsonb_build_object('lot_id', v_lot_id, 'movement_id', v_movement_id);
end;
$$;

comment on function public.raw_material_inventory_create(jsonb) is '{"version":3}';

create or replace function public.raw_material_inventory_adjust(p_lot_id uuid, p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_lot record;
  v_lock_site_id uuid;
  v_next_qty numeric;
  v_current_qty numeric;
  v_delta numeric;
  v_uom_id uuid;
  v_movement_at timestamptz;
  v_doc_no text;
  v_movement_id uuid;
  v_line_id uuid;
begin
  if p_lot_id is null or p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'RMINVA001: lot id and p_doc object are required';
  end if;

  v_tenant := public._assert_tenant();
  select lot.site_id into v_lock_site_id
  from public.lot lot
  where lot.tenant_id = v_tenant and lot.id = p_lot_id;
  if not found then
    raise exception 'RMINVA002: lot not found: %', p_lot_id;
  end if;
  if v_lock_site_id is null then
    raise exception 'RMINVA003: lot site is required';
  end if;
  perform public._raw_material_assert_inventory_counting_site(v_tenant, v_lock_site_id, 'RMINVA006');
  perform public._inventory_stocktake_lock_sites_shared(v_tenant, array[v_lock_site_id]);
  perform public._inventory_assert_no_active_stocktake(v_tenant, array[v_lock_site_id], 'RMINVA409');
  perform public._lock_lots(array[p_lot_id]);

  select *
    into v_lot
  from public.lot
  where tenant_id = v_tenant
    and id = p_lot_id
  for update;

  if not found then
    raise exception 'RMINVA002: lot not found: %', p_lot_id;
  end if;
  if v_lot.site_id is null then
    raise exception 'RMINVA003: lot site is required';
  end if;
  if v_lot.site_id is distinct from v_lock_site_id then
    raise exception 'RMINVA409: lot site changed while waiting; retry the adjustment';
  end if;

  v_next_qty := coalesce(nullif(p_doc ->> 'next_qty', '')::numeric, nullif(p_doc ->> 'qty', '')::numeric);
  v_uom_id := coalesce(nullif(p_doc ->> 'uom_id', '')::uuid, v_lot.uom_id);
  v_current_qty := public._raw_material_lot_site_qty(v_tenant, p_lot_id, v_lot.site_id, v_lot.uom_id);
  v_delta := round(v_next_qty - v_current_qty, 6);
  v_movement_at := coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, now());
  v_doc_no := coalesce(nullif(btrim(p_doc ->> 'doc_no'), ''), public._raw_material_generate_doc_no('RMINV', v_movement_at));

  if v_next_qty is null or v_next_qty <= 0 or v_uom_id is null then
    raise exception 'RMINVA004: positive qty and uom_id are required';
  end if;
  if v_uom_id is distinct from v_lot.uom_id then
    raise exception 'RMINVA005: uom_id must match the lot uom_id';
  end if;

  if v_delta < 0 and exists (
    select 1
    from public.inv_inventory inventory
    where inventory.tenant_id = v_tenant
      and inventory.lot_id = p_lot_id
      and inventory.equipment_id is not null
      and inventory.qty > 0
  ) then
    raise exception 'RMINVA007: lot-wide negative adjustment cannot reduce equipment-held stock';
  end if;

  update public.lot
     set qty = v_next_qty,
         uom_id = v_uom_id,
         status = 'active',
         updated_at = now()
   where tenant_id = v_tenant
     and id = p_lot_id;

  perform public._raw_material_save_lot_attrs(
    v_tenant,
    p_lot_id,
    coalesce(p_doc -> 'attr_values', '[]'::jsonb),
    coalesce(p_doc -> 'delete_attr_ids', '[]'::jsonb)
  );

  if v_delta <> 0 then
    v_movement_id := public._raw_material_posted_movement(
      v_tenant,
      v_doc_no,
      'adjustment'::public.inv_doc_type,
      v_movement_at,
      case when v_delta < 0 then v_lot.site_id else null end,
      case when v_delta > 0 then v_lot.site_id else null end,
      'raw_material_inventory_adjust',
      p_doc ->> 'notes',
      jsonb_build_object('source', 'raw_material_inventory_adjust', 'lot_id', p_lot_id)
    );

    insert into public.inv_movement_lines (
      tenant_id,
      movement_id,
      line_no,
      material_id,
      lot_id,
      qty,
      uom_id,
      meta
    ) values (
      v_tenant,
      v_movement_id,
      1,
      v_lot.material_id,
      p_lot_id,
      abs(v_delta),
      v_uom_id,
      jsonb_build_object('lot_id', p_lot_id)
    )
    returning id into v_line_id;

    insert into public.lot_edge (
      tenant_id,
      movement_id,
      movement_line_id,
      edge_type,
      from_lot_id,
      to_lot_id,
      qty,
      uom_id,
      meta
    ) values (
      v_tenant,
      v_movement_id,
      v_line_id,
      case when v_delta > 0 then 'PRODUCE' else 'CONSUME' end::public.lot_edge_type,
      case when v_delta < 0 then p_lot_id else null end,
      case when v_delta > 0 then p_lot_id else null end,
      abs(v_delta),
      v_uom_id,
      jsonb_build_object('source', 'raw_material_inventory_adjust')
    );
  end if;

  perform public._raw_material_refresh_projection_locked(v_tenant, p_lot_id);

  return jsonb_build_object('lot_id', p_lot_id, 'movement_id', v_movement_id, 'delta', v_delta);
end;
$$;

comment on function public.raw_material_inventory_adjust(uuid, jsonb) is '{"version":5}';

create or replace function public.raw_material_inventory_move(p_lot_id uuid, p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_lot record;
  v_lock_site_id uuid;
  v_dest_site_id uuid;
  v_uom_id uuid;
  v_qty numeric;
  v_movement_at timestamptz;
  v_doc_no text;
  v_movement_id uuid;
  v_line_id uuid;
begin
  if p_lot_id is null or p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'RMINVM001: lot id and p_doc object are required';
  end if;

  v_tenant := public._assert_tenant();
  v_dest_site_id := nullif(p_doc ->> 'dest_site_id', '')::uuid;
  select lot.site_id into v_lock_site_id
  from public.lot lot
  where lot.tenant_id = v_tenant and lot.id = p_lot_id;
  if not found then
    raise exception 'RMINVM002: lot not found: %', p_lot_id;
  end if;
  if v_lock_site_id is null then
    raise exception 'RMINVM003: source site is required';
  end if;
  if v_dest_site_id is null or v_dest_site_id = v_lock_site_id then
    raise exception 'RMINVM004: different destination site is required';
  end if;
  perform public._raw_material_assert_inventory_counting_site(v_tenant, v_dest_site_id, 'RMINVM007');
  perform public._inventory_stocktake_lock_sites_shared(
    v_tenant,
    array[v_lock_site_id, v_dest_site_id]
  );
  perform public._inventory_assert_no_active_stocktake(
    v_tenant,
    array[v_lock_site_id, v_dest_site_id],
    'RMINVM409'
  );
  perform public._lock_lots(array[p_lot_id]);

  select *
    into v_lot
  from public.lot
  where tenant_id = v_tenant
    and id = p_lot_id
  for update;

  if not found then
    raise exception 'RMINVM002: lot not found: %', p_lot_id;
  end if;
  if v_lot.site_id is null then
    raise exception 'RMINVM003: source site is required';
  end if;
  if v_lot.site_id is distinct from v_lock_site_id then
    raise exception 'RMINVM409: lot site changed while waiting; retry the move';
  end if;

  v_uom_id := coalesce(nullif(p_doc ->> 'uom_id', '')::uuid, v_lot.uom_id);
  v_qty := public._raw_material_lot_site_qty(v_tenant, p_lot_id, v_lot.site_id, v_lot.uom_id);
  v_movement_at := coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, now());
  v_doc_no := coalesce(nullif(btrim(p_doc ->> 'doc_no'), ''), public._raw_material_generate_doc_no('RMITR', v_movement_at));

  if v_uom_id is null or v_qty <= 0 then
    raise exception 'RMINVM005: move requires positive current quantity and uom_id';
  end if;
  if v_uom_id is distinct from v_lot.uom_id then
    raise exception 'RMINVM006: uom_id must match the lot uom_id';
  end if;

  if exists (
    select 1
    from public.inv_inventory inventory
    where inventory.tenant_id = v_tenant
      and inventory.lot_id = p_lot_id
      and inventory.equipment_id is not null
      and inventory.qty > 0
  ) then
    raise exception 'RMINVM008: lot-wide move cannot move equipment-held stock';
  end if;

  perform public._raw_material_save_lot_attrs(
    v_tenant,
    p_lot_id,
    coalesce(p_doc -> 'attr_values', '[]'::jsonb),
    coalesce(p_doc -> 'delete_attr_ids', '[]'::jsonb)
  );

  v_movement_id := public._raw_material_posted_movement(
    v_tenant,
    v_doc_no,
    'transfer'::public.inv_doc_type,
    v_movement_at,
    v_lot.site_id,
    v_dest_site_id,
    'raw_material_inventory_move',
    p_doc ->> 'notes',
    jsonb_build_object('source', 'raw_material_inventory_move', 'lot_id', p_lot_id)
  );

  insert into public.inv_movement_lines (
    tenant_id,
    movement_id,
    line_no,
    material_id,
    lot_id,
    qty,
    uom_id,
    meta
  ) values (
    v_tenant,
    v_movement_id,
    1,
    v_lot.material_id,
    p_lot_id,
    v_qty,
    v_uom_id,
    jsonb_build_object('lot_id', p_lot_id)
  )
  returning id into v_line_id;

  insert into public.lot_edge (
    tenant_id,
    movement_id,
    movement_line_id,
    edge_type,
    from_lot_id,
    to_lot_id,
    qty,
    uom_id,
    meta
  ) values (
    v_tenant,
    v_movement_id,
    v_line_id,
    'MOVE'::public.lot_edge_type,
    p_lot_id,
    p_lot_id,
    v_qty,
    v_uom_id,
    jsonb_build_object('source', 'raw_material_inventory_move')
  );

  update public.lot
     set site_id = v_dest_site_id,
         qty = v_qty,
         uom_id = v_uom_id,
         status = 'active',
         updated_at = now()
   where tenant_id = v_tenant
     and id = p_lot_id;

  perform public._raw_material_refresh_projection_locked(v_tenant, p_lot_id);

  return jsonb_build_object('lot_id', p_lot_id, 'movement_id', v_movement_id);
end;
$$;

comment on function public.raw_material_inventory_move(uuid, jsonb) is '{"version":5}';

create or replace function public.raw_material_inventory_dispose(p_lot_id uuid, p_doc jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_lot record;
  v_lock_site_id uuid;
  v_current_qty numeric;
  v_qty numeric;
  v_remaining_qty numeric;
  v_uom_id uuid;
  v_movement_at timestamptz;
  v_doc_no text;
  v_movement_id uuid;
  v_line_id uuid;
begin
  if p_lot_id is null then
    raise exception 'RMINVD001: lot id is required';
  end if;
  if p_doc is null then
    p_doc := '{}'::jsonb;
  end if;
  if jsonb_typeof(p_doc) <> 'object' then
    raise exception 'RMINVD002: p_doc must be an object';
  end if;

  v_tenant := public._assert_tenant();
  select lot.site_id into v_lock_site_id
  from public.lot lot
  where lot.tenant_id = v_tenant and lot.id = p_lot_id;
  if not found then
    raise exception 'RMINVD003: lot not found: %', p_lot_id;
  end if;
  if v_lock_site_id is null then
    raise exception 'RMINVD004: lot site is required';
  end if;
  perform public._inventory_stocktake_lock_sites_shared(v_tenant, array[v_lock_site_id]);
  perform public._inventory_assert_no_active_stocktake(v_tenant, array[v_lock_site_id], 'RMINVD409');
  perform public._lock_lots(array[p_lot_id]);

  select *
    into v_lot
  from public.lot
  where tenant_id = v_tenant
    and id = p_lot_id
  for update;

  if not found then
    raise exception 'RMINVD003: lot not found: %', p_lot_id;
  end if;
  if v_lot.site_id is null then
    raise exception 'RMINVD004: lot site is required';
  end if;
  if v_lot.site_id is distinct from v_lock_site_id then
    raise exception 'RMINVD409: lot site changed while waiting; retry the disposal';
  end if;

  v_uom_id := coalesce(nullif(p_doc ->> 'uom_id', '')::uuid, v_lot.uom_id);
  v_current_qty := public._raw_material_lot_site_qty(v_tenant, p_lot_id, v_lot.site_id, v_lot.uom_id);
  v_qty := coalesce(nullif(p_doc ->> 'qty', '')::numeric, v_current_qty);
  v_movement_at := coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, now());
  v_doc_no := coalesce(nullif(btrim(p_doc ->> 'doc_no'), ''), public._raw_material_generate_doc_no('RMWST', v_movement_at));

  if v_uom_id is null or v_current_qty <= 0 then
    raise exception 'RMINVD005: dispose requires positive current quantity and uom_id';
  end if;
  if v_uom_id is distinct from v_lot.uom_id then
    raise exception 'RMINVD008: uom_id must match the lot uom_id';
  end if;
  if v_qty <= 0 then
    raise exception 'RMINVD006: dispose quantity must be positive';
  end if;
  if v_qty > v_current_qty then
    raise exception 'RMINVD007: dispose quantity % exceeds current quantity %', v_qty, v_current_qty;
  end if;

  if exists (
    select 1
    from public.inv_inventory inventory
    where inventory.tenant_id = v_tenant
      and inventory.lot_id = p_lot_id
      and inventory.equipment_id is not null
      and inventory.qty > 0
  ) then
    raise exception 'RMINVD009: lot-wide disposal cannot consume equipment-held stock';
  end if;

  v_remaining_qty := round(v_current_qty - v_qty, 6);

  v_movement_id := public._raw_material_posted_movement(
    v_tenant,
    v_doc_no,
    'waste'::public.inv_doc_type,
    v_movement_at,
    v_lot.site_id,
    null,
    'raw_material_inventory_dispose',
    p_doc ->> 'notes',
    jsonb_build_object('source', 'raw_material_inventory_dispose', 'lot_id', p_lot_id)
  );

  insert into public.inv_movement_lines (
    tenant_id,
    movement_id,
    line_no,
    material_id,
    lot_id,
    qty,
    uom_id,
    meta
  ) values (
    v_tenant,
    v_movement_id,
    1,
    v_lot.material_id,
    p_lot_id,
    v_qty,
    v_uom_id,
    jsonb_build_object('lot_id', p_lot_id)
  )
  returning id into v_line_id;

  insert into public.lot_edge (
    tenant_id,
    movement_id,
    movement_line_id,
    edge_type,
    from_lot_id,
    to_lot_id,
    qty,
    uom_id,
    meta
  ) values (
    v_tenant,
    v_movement_id,
    v_line_id,
    'CONSUME'::public.lot_edge_type,
    p_lot_id,
    null,
    v_qty,
    v_uom_id,
    jsonb_build_object('source', 'raw_material_inventory_dispose')
  );

  update public.lot
     set qty = greatest(v_remaining_qty, 0),
         uom_id = v_uom_id,
         status = case when v_remaining_qty <= 0 then 'consumed' else 'active' end,
         updated_at = now()
   where tenant_id = v_tenant
     and id = p_lot_id;

  perform public._raw_material_refresh_projection_locked(v_tenant, p_lot_id);

  return jsonb_build_object(
    'lot_id', p_lot_id,
    'movement_id', v_movement_id,
    'qty', v_qty,
    'remaining_qty', greatest(v_remaining_qty, 0)
  );
end;
$$;

create or replace function public.raw_material_receipt_save(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_movement_id uuid;
  v_doc_no text;
  v_movement_at timestamptz;
  v_src_site_id uuid;
  v_dest_site_id uuid;
  v_line jsonb;
  v_line_count int := 0;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'RMRCP001: p_doc object is required';
  end if;

  v_tenant := public._assert_tenant();
  v_movement_id := nullif(p_doc ->> 'movement_id', '')::uuid;
  v_doc_no := nullif(btrim(p_doc ->> 'doc_no'), '');
  v_movement_at := coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, now());
  v_src_site_id := nullif(p_doc ->> 'src_site_id', '')::uuid;
  v_dest_site_id := nullif(p_doc ->> 'dest_site_id', '')::uuid;

  if v_doc_no is null or v_dest_site_id is null then
    raise exception 'RMRCP002: doc_no and dest_site_id are required';
  end if;
  if jsonb_typeof(coalesce(p_doc -> 'lines', '[]'::jsonb)) <> 'array' then
    raise exception 'RMRCP003: lines must be an array';
  end if;

  if v_movement_id is not null then
    perform 1
    from public.inv_movements m
    where m.tenant_id = v_tenant
      and m.id = v_movement_id
      and m.doc_type = 'purchase'::public.inv_doc_type
      and m.status = 'open'
    for update;

    if not found then
      raise exception 'RMRCP004: open receipt not found: %', v_movement_id;
    end if;

    update public.inv_movements
       set doc_no = v_doc_no,
           doc_type = 'purchase'::public.inv_doc_type,
           status = 'open',
           movement_at = v_movement_at,
           src_site_id = v_src_site_id,
           dest_site_id = v_dest_site_id,
           notes = nullif(p_doc ->> 'notes', ''),
           meta = coalesce(p_doc -> 'meta', '{}'::jsonb) || jsonb_build_object('site_id', v_dest_site_id)
     where tenant_id = v_tenant
       and id = v_movement_id;

    delete from public.inv_movement_lines
    where tenant_id = v_tenant
      and movement_id = v_movement_id;
  else
    insert into public.inv_movements (
      tenant_id,
      doc_no,
      doc_type,
      status,
      movement_at,
      src_site_id,
      dest_site_id,
      notes,
      meta,
      created_by
    ) values (
      v_tenant,
      v_doc_no,
      'purchase'::public.inv_doc_type,
      'open',
      v_movement_at,
      v_src_site_id,
      v_dest_site_id,
      nullif(p_doc ->> 'notes', ''),
      coalesce(p_doc -> 'meta', '{}'::jsonb) || jsonb_build_object('site_id', v_dest_site_id),
      auth.uid()
    )
    returning id into v_movement_id;
  end if;

  for v_line in select value from jsonb_array_elements(coalesce(p_doc -> 'lines', '[]'::jsonb))
  loop
    v_line_count := v_line_count + 1;
    if nullif(v_line ->> 'material_id', '') is null
       or nullif(v_line ->> 'uom_id', '') is null
       or coalesce(nullif(v_line ->> 'qty', '')::numeric, 0) <= 0 then
      raise exception 'RMRCP005: each line requires material_id, uom_id, and positive qty';
    end if;

    insert into public.inv_movement_lines (
      tenant_id,
      movement_id,
      line_no,
      material_id,
      qty,
      uom_id,
      notes,
      meta
    ) values (
      v_tenant,
      v_movement_id,
      coalesce(nullif(v_line ->> 'line_no', '')::int, v_line_count),
      nullif(v_line ->> 'material_id', '')::uuid,
      nullif(v_line ->> 'qty', '')::numeric,
      nullif(v_line ->> 'uom_id', '')::uuid,
      nullif(v_line ->> 'notes', ''),
      coalesce(v_line -> 'meta', '{}'::jsonb)
    );
  end loop;

  if v_line_count = 0 then
    raise exception 'RMRCP006: at least one receipt line is required';
  end if;

  return jsonb_build_object('movement_id', v_movement_id);
end;
$$;

create or replace function public.raw_material_receipt_post(p_movement_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_movement record;
  v_line record;
  v_lot_id uuid;
  v_line_lot_ids uuid[] := '{}'::uuid[];
begin
  if p_movement_id is null then
    raise exception 'RMRCPPOST001: movement id is required';
  end if;

  v_tenant := public._assert_tenant();

  select *
    into v_movement
  from public.inv_movements
  where tenant_id = v_tenant
    and id = p_movement_id
    and doc_type = 'purchase'::public.inv_doc_type
  for update;

  if not found then
    raise exception 'RMRCPPOST002: receipt not found: %', p_movement_id;
  end if;
  if v_movement.status <> 'open' then
    raise exception 'RMRCPPOST003: only open receipts can be posted';
  end if;
  if v_movement.dest_site_id is null then
    raise exception 'RMRCPPOST004: destination site is required';
  end if;
  perform public._inventory_stocktake_lock_sites_shared(v_tenant, array[v_movement.dest_site_id]);
  perform public._inventory_assert_no_active_stocktake(
    v_tenant,
    array[v_movement.dest_site_id],
    'RMRCPPOST409'
  );

  for v_line in
    select *
    from public.inv_movement_lines
    where tenant_id = v_tenant
      and movement_id = p_movement_id
    order by line_no, id
    for update
  loop
    if v_line.material_id is null or v_line.uom_id is null or v_line.qty <= 0 then
      raise exception 'RMRCPPOST005: receipt line % is invalid', v_line.id;
    end if;

    if v_line.lot_id is null then
      insert into public.lot (
        tenant_id,
        lot_no,
        material_id,
        site_id,
        qty,
        uom_id,
        status,
        meta
      ) values (
        v_tenant,
        public._raw_material_generate_lot_no('LOT-RM', v_movement.movement_at),
        v_line.material_id,
        v_movement.dest_site_id,
        v_line.qty,
        v_line.uom_id,
        'active',
        jsonb_build_object(
          'source', 'raw_material_receipt_post',
          'receipt_movement_id', p_movement_id,
          'receipt_line_id', v_line.id
        )
      )
      returning id into v_lot_id;

      update public.inv_movement_lines
         set lot_id = v_lot_id,
             meta = coalesce(meta, '{}'::jsonb) || jsonb_build_object('lot_id', v_lot_id)
       where tenant_id = v_tenant
         and id = v_line.id;
    else
      v_lot_id := v_line.lot_id;
      perform public._lock_lots(array[v_lot_id]);
    end if;

    insert into public.lot_edge (
      tenant_id,
      movement_id,
      movement_line_id,
      edge_type,
      from_lot_id,
      to_lot_id,
      qty,
      uom_id,
      meta
    ) values (
      v_tenant,
      p_movement_id,
      v_line.id,
      'PRODUCE'::public.lot_edge_type,
      null,
      v_lot_id,
      v_line.qty,
      v_line.uom_id,
      jsonb_build_object('source', 'raw_material_receipt_post')
    )
    on conflict do nothing;

    v_line_lot_ids := array_append(v_line_lot_ids, v_lot_id);
  end loop;

  if coalesce(array_length(v_line_lot_ids, 1), 0) = 0 then
    raise exception 'RMRCPPOST006: at least one receipt line is required';
  end if;

  update public.inv_movements
     set status = 'posted',
         meta = coalesce(meta, '{}'::jsonb) || jsonb_build_object('posted_by_rpc', true)
   where tenant_id = v_tenant
     and id = p_movement_id;

  for v_lot_id in select distinct unnest(v_line_lot_ids)
  loop
    perform public._raw_material_refresh_projection_locked(v_tenant, v_lot_id);
  end loop;

  return jsonb_build_object('movement_id', p_movement_id, 'lot_ids', to_jsonb(v_line_lot_ids));
end;
$$;

create or replace function public.raw_material_receipt_save_and_post(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_saved jsonb;
  v_movement_id uuid;
begin
  v_saved := public.raw_material_receipt_save(p_doc);
  v_movement_id := nullif(v_saved ->> 'movement_id', '')::uuid;
  if v_movement_id is null then
    raise exception 'RMRCPPOST007: receipt save did not return a movement id';
  end if;

  return public.raw_material_receipt_post(v_movement_id);
end;
$$;

create or replace function public.raw_material_receipt_delete(p_movement_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
begin
  if p_movement_id is null then
    raise exception 'RMRCPDEL001: movement id is required';
  end if;

  v_tenant := public._assert_tenant();

  delete from public.inv_movements
  where tenant_id = v_tenant
    and id = p_movement_id
    and doc_type = 'purchase'::public.inv_doc_type
    and status = 'open';

  if not found then
    raise exception 'RMRCPDEL002: open receipt not found: %', p_movement_id;
  end if;

  return jsonb_build_object('movement_id', p_movement_id, 'deleted', true);
end;
$$;

create or replace function public.inv_inventory_refresh_projection(p_lot_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_lot_id uuid;
  v_results jsonb := '[]'::jsonb;
begin
  if p_lot_ids is null or coalesce(array_length(p_lot_ids, 1), 0) = 0 then
    raise exception 'RMPRJ003: p_lot_ids is required';
  end if;

  v_tenant := public._assert_tenant();
  perform public._lock_lots(p_lot_ids);

  for v_lot_id in
    select distinct unnest(p_lot_ids)
    order by 1
  loop
    v_results := v_results || jsonb_build_array(public._raw_material_refresh_projection_locked(v_tenant, v_lot_id));
  end loop;

  return jsonb_build_object('lots', v_results);
end;
$$;

revoke execute on function public._raw_material_generate_doc_no(text, timestamptz) from public, anon, authenticated;
revoke execute on function public._raw_material_generate_lot_no(text, timestamptz) from public, anon, authenticated;
revoke execute on function public._raw_material_lot_site_qty(uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public._raw_material_refresh_projection_locked(uuid, uuid) from public, anon, authenticated;
revoke execute on function public._raw_material_assert_inventory_counting_site(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public._raw_material_validate_attr_values(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public._raw_material_save_lot_attrs(uuid, uuid, jsonb, jsonb) from public, anon, authenticated;
revoke execute on function public._raw_material_posted_movement(uuid, text, public.inv_doc_type, timestamptz, uuid, uuid, text, text, jsonb) from public, anon, authenticated;

revoke execute on function public.raw_material_inventory_create(jsonb) from public, anon;
revoke execute on function public.raw_material_inventory_adjust(uuid, jsonb) from public, anon;
revoke execute on function public.raw_material_inventory_move(uuid, jsonb) from public, anon;
revoke execute on function public.raw_material_inventory_dispose(uuid, jsonb) from public, anon;
revoke execute on function public.raw_material_receipt_save(jsonb) from public, anon;
revoke execute on function public.raw_material_receipt_post(uuid) from public, anon;
revoke execute on function public.raw_material_receipt_save_and_post(jsonb) from public, anon;
revoke execute on function public.raw_material_receipt_delete(uuid) from public, anon;
revoke execute on function public.inv_inventory_refresh_projection(uuid[]) from public, anon, authenticated;

grant execute on function public.raw_material_inventory_create(jsonb) to authenticated, service_role;
grant execute on function public.raw_material_inventory_adjust(uuid, jsonb) to authenticated, service_role;
grant execute on function public.raw_material_inventory_move(uuid, jsonb) to authenticated, service_role;
grant execute on function public.raw_material_inventory_dispose(uuid, jsonb) to authenticated, service_role;
grant execute on function public.raw_material_receipt_save(jsonb) to authenticated, service_role;
grant execute on function public.raw_material_receipt_post(uuid) to authenticated, service_role;
grant execute on function public.raw_material_receipt_save_and_post(jsonb) to authenticated, service_role;
grant execute on function public.raw_material_receipt_delete(uuid) to authenticated, service_role;
grant execute on function public.inv_inventory_refresh_projection(uuid[]) to service_role;

comment on function public.raw_material_inventory_dispose(uuid, jsonb) is '{"version":5}';
comment on function public.raw_material_receipt_save(jsonb) is '{"version":1}';
comment on function public.raw_material_receipt_post(uuid) is '{"version":2}';
comment on function public.raw_material_receipt_save_and_post(jsonb) is '{"version":1}';
comment on function public.raw_material_receipt_delete(uuid) is '{"version":1}';
comment on function public._raw_material_refresh_projection_locked(uuid, uuid) is '{"version":1}';
comment on function public.inv_inventory_refresh_projection(uuid[]) is '{"version":2}';
