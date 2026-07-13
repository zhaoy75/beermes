create or replace function public.batch_step_post_inventory_outputs(
  p_batch_step_id uuid,
  p_rows jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_rows jsonb;
  v_row jsonb;
  v_batch_id uuid;
  v_batch_code text;
  v_batch_meta jsonb;
  v_batch_manufacturing_site_id uuid;
  v_step_no integer;
  v_step_code text;
  v_step_actual_params jsonb;
  v_step_snapshot_json jsonb;
  v_existing_movement_id uuid;
  v_existing_lot_ids uuid[];
  v_dest_site_id uuid;
  v_row_dest_site_id uuid;
  v_row_dest_equipment_id uuid;
  v_dest_equipment_ids uuid[] := '{}'::uuid[];
  v_doc_no text;
  v_movement_id uuid;
  v_line_no integer := 0;
  v_row_index integer := 0;
  v_output_type text;
  v_output_material_type text;
  v_output_name text;
  v_storage_target_kind text;
  v_configured_storage_target_kind text;
  v_planned_output_index integer;
  v_material_id uuid;
  v_material_candidates uuid[];
  v_material_type_id uuid;
  v_uom_id uuid;
  v_qty numeric;
  v_equipment_existing_ml numeric;
  v_requested_ml numeric;
  v_capacity_value numeric;
  v_capacity_uom text;
  v_capacity_factor numeric;
  v_capacity_ml numeric;
  v_lot_id uuid;
  v_line_id uuid;
  v_lot_ids uuid[] := '{}'::uuid[];
begin
  if p_batch_step_id is null then
    raise exception 'BSIO001: p_batch_step_id is required';
  end if;

  v_tenant := public._assert_tenant();
  v_actor := auth.uid();

  if p_rows is null then
    p_rows := '[]'::jsonb;
  end if;
  if jsonb_typeof(p_rows) <> 'array' then
    raise exception 'BSIO002: p_rows must be an array';
  end if;

  select
    s.batch_id,
    s.step_no,
    s.step_code,
    s.actual_params,
    s.snapshot_json,
    b.batch_code,
    b.manufacturing_site_id,
    coalesce(b.meta, '{}'::jsonb)
    into
      v_batch_id,
      v_step_no,
      v_step_code,
      v_step_actual_params,
      v_step_snapshot_json,
      v_batch_code,
      v_batch_manufacturing_site_id,
      v_batch_meta
  from mes.batch_step s
  join public.mes_batches b
    on b.tenant_id = s.tenant_id
   and b.id = s.batch_id
  where s.tenant_id = v_tenant
    and s.id = p_batch_step_id
  for update of s;

  if not found then
    raise exception 'BSIO003: batch step not found';
  end if;

  perform public._assert_live_batch_for_write(v_batch_id);

  select m.id, coalesce(array_agg(l.lot_id order by l.line_no) filter (where l.lot_id is not null), '{}'::uuid[])
    into v_existing_movement_id, v_existing_lot_ids
  from public.inv_movements m
  left join public.inv_movement_lines l
    on l.tenant_id = m.tenant_id
   and l.movement_id = m.id
  where m.tenant_id = v_tenant
    and m.status = 'posted'
    and m.doc_type = 'production_receipt'
    and m.meta ->> 'source' = 'batch_step_intermediate_receipt'
    and m.meta ->> 'batch_step_id' = p_batch_step_id::text
  group by m.id
  order by m.created_at desc
  limit 1;

  if v_existing_movement_id is not null then
    return jsonb_build_object(
      'batch_step_id', p_batch_step_id,
      'batch_id', v_batch_id,
      'movement_id', v_existing_movement_id,
      'lot_ids', to_jsonb(coalesce(v_existing_lot_ids, '{}'::uuid[])),
      'reused_existing_movement', true
    );
  end if;

  v_rows := case
    when jsonb_array_length(p_rows) > 0 then p_rows
    else coalesce(v_step_actual_params -> 'material_outputs', '[]'::jsonb)
  end;

  if jsonb_typeof(v_rows) <> 'array' then
    raise exception 'BSIO004: output rows must be an array';
  end if;

  v_dest_site_id := coalesce(
    v_batch_manufacturing_site_id,
    nullif(btrim(coalesce(v_batch_meta ->> 'manufacturing_site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'manufacture_site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'brew_site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'dest_site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'movement_site_id', '')), '')::uuid
  );

  for v_row in select value from jsonb_array_elements(v_rows)
  loop
    v_row_index := v_row_index + 1;
    v_output_type := lower(nullif(btrim(coalesce(v_row ->> 'output_type', '')), ''));
    v_qty := coalesce(nullif(v_row ->> 'actual_qty', '')::numeric, 0);
    continue when v_output_type <> 'intermediate' or v_qty <= 0;

    v_row_dest_site_id := nullif(btrim(coalesce(v_row ->> 'dest_site_id', '')), '')::uuid;
    v_row_dest_equipment_id := nullif(btrim(coalesce(v_row ->> 'dest_equipment_id', '')), '')::uuid;
    v_planned_output_index := coalesce(
      nullif(btrim(coalesce(v_row ->> 'planned_output_index', '')), '')::integer,
      v_row_index - 1
    );
    v_configured_storage_target_kind := lower(nullif(btrim(coalesce(
      v_step_snapshot_json -> 'material_outputs' -> v_planned_output_index ->> 'storage_target_kind',
      ''
    )), ''));
    if v_configured_storage_target_kind = 'equipment_required' then
      v_configured_storage_target_kind := 'equipment';
    end if;
    v_storage_target_kind := lower(coalesce(
      nullif(btrim(coalesce(v_row ->> 'storage_target_kind', '')), ''),
      case when v_row_dest_equipment_id is null then 'site' else 'equipment' end
    ));
    if v_storage_target_kind = 'equipment_required' then
      v_storage_target_kind := 'equipment';
    end if;

    if v_storage_target_kind not in ('site', 'equipment') then
      raise exception 'BSIO018: storage_target_kind must be site or equipment';
    end if;
    if v_configured_storage_target_kind = 'equipment' and v_storage_target_kind <> 'equipment' then
      raise exception 'BSIO019: configured equipment output cannot be posted to site stock';
    end if;
    if v_storage_target_kind = 'equipment' and v_row_dest_equipment_id is null then
      raise exception 'BSIO020: equipment output requires a destination tank';
    end if;
    if v_storage_target_kind = 'site' and v_row_dest_equipment_id is not null then
      raise exception 'BSIO021: site output cannot include destination equipment';
    end if;

    if v_row_dest_equipment_id is not null then
      select e.site_id
        into v_row_dest_site_id
      from public.mst_equipment e
      where e.tenant_id = v_tenant
        and e.id = v_row_dest_equipment_id
        and coalesce(e.is_active, true) = true
        and e.equipment_status in ('available', 'in_use')
      limit 1;

      if v_row_dest_site_id is null then
        raise exception 'BSIO012: destination equipment is not active or has no site';
      end if;

      if nullif(btrim(coalesce(v_row ->> 'dest_site_id', '')), '') is not null
         and nullif(btrim(coalesce(v_row ->> 'dest_site_id', '')), '')::uuid is distinct from v_row_dest_site_id then
        raise exception 'BSIO013: destination equipment site does not match output destination site';
      end if;
    end if;

    if v_row_dest_site_id is not null then
      if v_dest_site_id is not null and v_dest_site_id is distinct from v_row_dest_site_id then
        raise exception 'BSIO005: all intermediate outputs must use one destination site';
      end if;
      v_dest_site_id := v_row_dest_site_id;
    end if;
  end loop;

  v_row_index := 0;

  if v_dest_site_id is null then
    raise exception 'BSIO006: destination site could not be resolved';
  end if;

  perform public._equipment_operation_lock(array(
    select distinct nullif(btrim(coalesce(row.value ->> 'dest_equipment_id', '')), '')::uuid
    from jsonb_array_elements(v_rows) row(value)
    where lower(nullif(btrim(coalesce(row.value ->> 'output_type', '')), '')) = 'intermediate'
      and coalesce(nullif(row.value ->> 'actual_qty', '')::numeric, 0) > 0
      and nullif(btrim(coalesce(row.value ->> 'dest_equipment_id', '')), '') is not null
  ));

  v_batch_code := upper(regexp_replace(coalesce(v_batch_code, 'BATCH'), '[^A-Za-z0-9]+', '_', 'g'));
  v_batch_code := regexp_replace(v_batch_code, '^_+|_+$', '', 'g');
  v_batch_code := coalesce(nullif(v_batch_code, ''), 'BATCH');
  v_doc_no := format('IMRCV-%s-%s', v_batch_code, left(replace(p_batch_step_id::text, '-', ''), 8));

  insert into public.inv_movements (
    tenant_id,
    doc_no,
    doc_type,
    status,
    movement_at,
    src_site_id,
    dest_site_id,
    reason,
    meta,
    notes,
    created_by
  ) values (
    v_tenant,
    v_doc_no,
    'production_receipt',
    'posted',
    now(),
    null,
    v_dest_site_id,
    'batch_step_intermediate_receipt',
    jsonb_strip_nulls(jsonb_build_object(
      'source', 'batch_step_intermediate_receipt',
      'batch_id', v_batch_id,
      'batch_step_id', p_batch_step_id,
      'step_no', v_step_no,
      'step_code', v_step_code
    )),
    'batch_step_intermediate_receipt',
    v_actor
  )
  returning id into v_movement_id;

  for v_row in select value from jsonb_array_elements(v_rows)
  loop
    v_row_index := v_row_index + 1;
    v_output_type := lower(nullif(btrim(coalesce(v_row ->> 'output_type', '')), ''));
    v_qty := coalesce(nullif(v_row ->> 'actual_qty', '')::numeric, 0);
    continue when v_output_type <> 'intermediate' or v_qty <= 0;

    v_output_material_type := nullif(btrim(coalesce(v_row ->> 'output_material_type', '')), '');
    v_output_name := nullif(btrim(coalesce(v_row ->> 'output_name', '')), '');
    v_material_id := nullif(btrim(coalesce(v_row ->> 'material_id', '')), '')::uuid;
    v_uom_id := nullif(btrim(coalesce(v_row ->> 'uom_id', '')), '')::uuid;
    v_row_dest_equipment_id := nullif(btrim(coalesce(v_row ->> 'dest_equipment_id', '')), '')::uuid;
    v_storage_target_kind := lower(coalesce(
      nullif(btrim(coalesce(v_row ->> 'storage_target_kind', '')), ''),
      case when v_row_dest_equipment_id is null then 'site' else 'equipment' end
    ));
    if v_storage_target_kind = 'equipment_required' then
      v_storage_target_kind := 'equipment';
    end if;

    if v_row_dest_equipment_id is not null then
      perform 1
      from public.mst_equipment e
      where e.tenant_id = v_tenant
        and e.id = v_row_dest_equipment_id
        and e.site_id = v_dest_site_id
        and coalesce(e.is_active, true) = true
        and e.equipment_status in ('available', 'in_use');
      if not found then
        raise exception 'BSIO013: destination equipment site does not match output destination site';
      end if;
    end if;

    if v_material_id is not null then
      perform 1
      from mes.mst_material m
      where m.tenant_id = v_tenant
        and m.id = v_material_id
        and m.status = 'active';
      if not found then
        raise exception 'BSIO007: output material_id is not active or not found';
      end if;
    else
      select coalesce(array_agg(m.id order by
        case
          when v_output_material_type is not null and m.material_code = v_output_material_type then 0
          when v_output_name is not null and m.material_code = v_output_name then 1
          when v_output_name is not null and m.material_name = v_output_name then 2
          else 3
        end,
        m.material_code
      ), '{}'::uuid[])
        into v_material_candidates
      from mes.mst_material m
      where m.tenant_id = v_tenant
        and m.status = 'active'
        and (
          (v_output_material_type is not null and m.material_code = v_output_material_type)
          or (v_output_name is not null and (m.material_code = v_output_name or m.material_name = v_output_name))
        );

      if coalesce(array_length(v_material_candidates, 1), 0) = 0 and v_output_material_type is not null then
        select td.type_id
          into v_material_type_id
        from public.type_def td
        where td.tenant_id = v_tenant
          and td.domain = 'material_type'
          and td.code = v_output_material_type
          and td.is_active = true
        limit 1;

        if v_material_type_id is not null then
          select coalesce(array_agg(m.id order by m.material_code), '{}'::uuid[])
            into v_material_candidates
          from mes.mst_material m
          where m.tenant_id = v_tenant
            and m.status = 'active'
            and m.material_type_id = v_material_type_id;
        end if;
      end if;

      if coalesce(array_length(v_material_candidates, 1), 0) = 0 then
        raise exception 'BSIO008: output material could not be resolved for %', coalesce(v_output_material_type, v_output_name, '(blank)');
      elsif array_length(v_material_candidates, 1) > 1 then
        raise exception 'BSIO009: output material is ambiguous for %', coalesce(v_output_material_type, v_output_name, '(blank)');
      end if;

      v_material_id := v_material_candidates[1];
    end if;

    if v_uom_id is null then
      select u.id
        into v_uom_id
      from public.mst_uom u
      where u.code = nullif(btrim(coalesce(v_row ->> 'uom_code', '')), '')
        and (u.tenant_id = v_tenant or u.tenant_id is null)
      order by case when u.tenant_id = v_tenant then 0 else 1 end
      limit 1;
    end if;

    if v_uom_id is null then
      raise exception 'BSIO010: output uom could not be resolved';
    end if;

    if v_row_dest_equipment_id is not null then
      perform 1
      from public.mst_equipment equipment
      where equipment.tenant_id = v_tenant
        and equipment.id = v_row_dest_equipment_id
        and equipment.site_id = v_dest_site_id
        and equipment.record_status = 'active'
        and equipment.asset_lifecycle_status = 'active'
        and equipment.operational_condition = 'serviceable'
        and not equipment.legacy_state_review_required;
      if not found then
        raise exception 'BSIO013: destination equipment is no longer active and serviceable';
      end if;

      perform pg_advisory_xact_lock(
        hashtext(v_tenant::text),
        hashtext('equipment-capacity:' || v_row_dest_equipment_id::text)
      );

      if exists (
        select 1
        from public.inv_inventory inventory
        where inventory.tenant_id = v_tenant
          and inventory.site_id = v_dest_site_id
          and inventory.equipment_id = v_row_dest_equipment_id
          and inventory.qty > 0
      ) then
        raise exception 'BSIO014: destination equipment already contains material';
      end if;

      if exists (
        select 1
        from mes.equipment_reservation reservation
        where reservation.tenant_id = v_tenant
          and reservation.equipment_id = v_row_dest_equipment_id
          and reservation.exclusive_use = true
          and reservation.status in ('reserved', 'confirmed', 'in_progress')
          and reservation.start_at <= now()
          and reservation.end_at > now()
          and reservation.batch_id is distinct from v_batch_id
      ) then
        raise exception 'BSIO022: destination tank has a conflicting exclusive reservation';
      end if;

      v_equipment_existing_ml := 0;
      v_requested_ml := v_qty * public._equipment_material_uom_to_ml(v_uom_id);
      v_capacity_value := null;
      v_capacity_uom := null;
      v_capacity_factor := null;
      v_capacity_ml := null;

      select
        coalesce(tank.max_work_volume, tank.capacity_volume),
        coalesce(tank.max_work_uom, tank.volume_uom)
        into v_capacity_value, v_capacity_uom
      from public.mst_equipment_tank tank
      where tank.equipment_id = v_row_dest_equipment_id;

      if not found then
        raise exception 'BSIO015: destination equipment must be configured as a tank';
      end if;

      select public._equipment_material_uom_to_ml(uom.id)
        into v_capacity_factor
      from public.mst_uom uom
      where uom.id::text = v_capacity_uom
         or lower(uom.code) = lower(v_capacity_uom)
      order by case when uom.tenant_id = v_tenant then 0 else 1 end
      limit 1;

      v_capacity_ml := v_capacity_value * v_capacity_factor;
      if v_requested_ml is null or v_capacity_ml is null then
        raise exception 'BSIO016: output or tank capacity UOM is not convertible to mL';
      end if;
      if v_equipment_existing_ml + v_requested_ml > v_capacity_ml then
        raise exception 'BSIO017: output quantity exceeds destination tank working capacity';
      end if;
    end if;

    insert into public.lot (
      tenant_id,
      lot_no,
      material_id,
      batch_id,
      site_id,
      produced_at,
      qty,
      uom_id,
      status,
      meta
    ) values (
      v_tenant,
      format('IM-%s-%s-%s', v_batch_code, v_step_no, upper(substr(md5(gen_random_uuid()::text), 1, 6))),
      v_material_id,
      v_batch_id,
      v_dest_site_id,
      now(),
      v_qty,
      v_uom_id,
      'active',
      jsonb_strip_nulls(jsonb_build_object(
        'source', 'batch_step_intermediate_receipt',
        'batch_id', v_batch_id,
        'batch_step_id', p_batch_step_id,
        'step_no', v_step_no,
        'step_code', v_step_code,
        'output_index', v_row_index,
        'output_material_type', v_output_material_type,
        'output_name', v_output_name,
        'storage_target_kind', v_storage_target_kind,
        'dest_equipment_id', v_row_dest_equipment_id
      ))
    )
    returning id into v_lot_id;

    v_line_no := v_line_no + 1;
    insert into public.inv_movement_lines (
      tenant_id,
      movement_id,
      line_no,
      material_id,
      batch_id,
      lot_id,
      dst_equipment_id,
      qty,
      uom_id,
      meta
    ) values (
      v_tenant,
      v_movement_id,
      v_line_no,
      v_material_id,
      v_batch_id,
      v_lot_id,
      v_row_dest_equipment_id,
      v_qty,
      v_uom_id,
      jsonb_strip_nulls(jsonb_build_object(
        'source', 'batch_step_intermediate_receipt',
        'batch_step_id', p_batch_step_id,
        'lot_id', v_lot_id,
        'output_index', v_row_index,
        'storage_target_kind', v_storage_target_kind,
        'dest_equipment_id', v_row_dest_equipment_id
      ))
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
      jsonb_build_object('source', 'batch_step_intermediate_receipt')
    );

    perform public._raw_material_refresh_projection_locked(v_tenant, v_lot_id);
    v_lot_ids := array_append(v_lot_ids, v_lot_id);
    if v_row_dest_equipment_id is not null and not v_row_dest_equipment_id = any(v_dest_equipment_ids) then
      v_dest_equipment_ids := array_append(v_dest_equipment_ids, v_row_dest_equipment_id);
    end if;
  end loop;

  if coalesce(array_length(v_lot_ids, 1), 0) = 0 then
    raise exception 'BSIO011: no positive intermediate output rows found';
  end if;

  return jsonb_build_object(
    'batch_step_id', p_batch_step_id,
    'batch_id', v_batch_id,
    'movement_id', v_movement_id,
    'destination_site_id', v_dest_site_id,
    'destination_equipment_ids', to_jsonb(v_dest_equipment_ids),
    'lot_ids', to_jsonb(v_lot_ids),
    'reused_existing_movement', false
  );
end;
$$;

revoke execute on function public.batch_step_post_inventory_outputs(uuid, jsonb) from public, anon;
grant execute on function public.batch_step_post_inventory_outputs(uuid, jsonb) to authenticated, service_role;
comment on function public.batch_step_post_inventory_outputs(uuid, jsonb) is '{"version":8}';
