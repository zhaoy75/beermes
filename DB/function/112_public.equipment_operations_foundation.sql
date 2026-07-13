create or replace function public._equipment_command_begin(
  p_tenant uuid,
  p_command_code text,
  p_request_key text,
  p_payload_hash text
)
returns jsonb
language plpgsql
security definer
set search_path = public, audit_internal, pg_temp
as $$
declare
  v_receipt audit_internal.equipment_command_receipt%rowtype;
  v_receipt_id uuid;
begin
  if p_tenant is null
     or nullif(btrim(coalesce(p_command_code, '')), '') is null
     or nullif(btrim(coalesce(p_request_key, '')), '') is null
     or nullif(btrim(coalesce(p_payload_hash, '')), '') is null then
    raise exception 'EOC001: tenant, command, request key, and payload hash are required';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(p_tenant::text || ':' || p_command_code || ':' || p_request_key, 0)
  );

  select receipt.*
    into v_receipt
  from audit_internal.equipment_command_receipt receipt
  where receipt.tenant_id = p_tenant
    and receipt.command_code = p_command_code
    and receipt.request_key = p_request_key;

  if found then
    if v_receipt.request_payload_hash <> p_payload_hash then
      raise exception 'EOC409: request key was already used with a different payload';
    end if;

    return jsonb_build_object(
      'receipt_id', v_receipt.id,
      'replay', true,
      'result', v_receipt.result_json
    );
  end if;

  insert into audit_internal.equipment_command_receipt (
    tenant_id,
    command_code,
    request_key,
    request_payload_hash,
    result_json,
    actor_user_id
  ) values (
    p_tenant,
    p_command_code,
    p_request_key,
    p_payload_hash,
    '{}'::jsonb,
    auth.uid()
  )
  returning id into v_receipt_id;

  return jsonb_build_object(
    'receipt_id', v_receipt_id,
    'replay', false
  );
end;
$$;
comment on function public._equipment_command_begin(uuid, text, text, text) is '{"version":1}';

create or replace function public._equipment_command_finish(
  p_tenant uuid,
  p_receipt_id uuid,
  p_result jsonb,
  p_entity_type text default null,
  p_entity_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, audit_internal, pg_temp
as $$
begin
  if p_result is null or jsonb_typeof(p_result) <> 'object' then
    raise exception 'EOC002: command result must be a JSON object';
  end if;

  update audit_internal.equipment_command_receipt receipt
  set result_json = p_result,
      primary_entity_type = p_entity_type,
      primary_entity_id = p_entity_id,
      completed_at = now()
  where receipt.id = p_receipt_id
    and receipt.tenant_id = p_tenant;

  if not found then
    raise exception 'EOC003: command receipt not found';
  end if;

  return p_result;
end;
$$;
comment on function public._equipment_command_finish(uuid, uuid, jsonb, text, uuid) is '{"version":1}';

create or replace function public._equipment_operation_lock(p_equipment_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_expected integer;
  v_locked integer := 0;
  v_equipment_id uuid;
begin
  v_tenant := public._assert_tenant();

  select count(*)
    into v_expected
  from (
    select distinct id
    from unnest(coalesce(p_equipment_ids, '{}'::uuid[])) as ids(id)
    where id is not null
  ) distinct_ids;

  for v_equipment_id in
    select equipment.id
    from public.mst_equipment equipment
    join (
      select distinct id
      from unnest(coalesce(p_equipment_ids, '{}'::uuid[])) as ids(id)
      where id is not null
    ) requested on requested.id = equipment.id
    where equipment.tenant_id = v_tenant
    order by equipment.id
    for update of equipment
  loop
    v_locked := v_locked + 1;
  end loop;

  if v_locked <> v_expected then
    raise exception 'EOP404: equipment not found in current tenant';
  end if;

  return v_locked;
end;
$$;
comment on function public._equipment_operation_lock(uuid[]) is '{"version":1}';

create or replace function public._equipment_master_blockers(
  p_tenant uuid,
  p_equipment_id uuid
)
returns jsonb
language sql
security definer
set search_path = public, mes, pg_temp
as $$
  select jsonb_build_object(
    'positive_stock_count', (
      select count(*)
      from public.inv_inventory inventory
      where inventory.tenant_id = p_tenant
        and inventory.equipment_id = p_equipment_id
        and inventory.qty > 0
    ),
    'active_reservation_count', (
      select count(*)
      from mes.equipment_reservation reservation
      where reservation.tenant_id = p_tenant
        and reservation.equipment_id = p_equipment_id
        and reservation.status in ('draft', 'reserved', 'confirmed', 'in_progress')
    ),
    'assignment_count', (
      select count(*)
      from mes.batch_equipment_assignment assignment
      where assignment.tenant_id = p_tenant
        and assignment.equipment_id = p_equipment_id
    ),
    'active_assignment_count', (
      select count(*)
      from mes.batch_equipment_assignment assignment
      where assignment.tenant_id = p_tenant
        and assignment.equipment_id = p_equipment_id
        and assignment.status in ('assigned', 'in_use')
    ),
    'active_material_allocation_count', (
      select count(*)
      from mes.equipment_material_allocation allocation
      where allocation.tenant_id = p_tenant
        and allocation.source_equipment_id = p_equipment_id
        and allocation.status = 'active'
        and (allocation.expires_at is null or allocation.expires_at > now())
    ),
    'movement_line_count', (
      select count(*)
      from public.inv_movement_lines movement_line
      where movement_line.tenant_id = p_tenant
        and (
          movement_line.src_equipment_id = p_equipment_id
          or movement_line.dst_equipment_id = p_equipment_id
        )
    )
  );
$$;
comment on function public._equipment_master_blockers(uuid, uuid) is '{"version":2}';

create or replace function public.equipment_master_save(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_request_key text;
  v_payload_hash text;
  v_begin jsonb;
  v_receipt_id uuid;
  v_equipment_doc jsonb;
  v_tank_doc jsonb;
  v_equipment_id uuid;
  v_expected_version bigint;
  v_existing public.mst_equipment%rowtype;
  v_existing_tank public.mst_equipment_tank%rowtype;
  v_equipment_code text;
  v_name_i18n jsonb;
  v_description text;
  v_equipment_type_id uuid;
  v_equipment_kind text;
  v_site_id uuid;
  v_sort_order integer;
  v_capacity numeric;
  v_capacity_uom text;
  v_capacity_uom_id uuid;
  v_max_work numeric;
  v_max_work_uom text;
  v_tank_attr jsonb;
  v_calibration jsonb;
  v_calibration_status text := 'not_configured';
  v_current_contents_ml numeric := 0;
  v_working_limit_ml numeric;
  v_blockers jsonb;
  v_event_id uuid;
  v_equipment_json jsonb;
  v_tank_json jsonb;
  v_result jsonb;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();

  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'EOMS001: payload must be a JSON object';
  end if;

  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  if v_request_key is null then
    raise exception 'EOMS002: request_key is required';
  end if;

  v_payload_hash := md5(p_doc::text);
  v_begin := public._equipment_command_begin(v_tenant, 'equipment_master_save', v_request_key, v_payload_hash);
  if coalesce((v_begin ->> 'replay')::boolean, false) then
    return v_begin -> 'result';
  end if;
  v_receipt_id := (v_begin ->> 'receipt_id')::uuid;

  v_equipment_id := nullif(btrim(coalesce(p_doc ->> 'equipment_id', '')), '')::uuid;
  v_expected_version := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  v_equipment_doc := p_doc -> 'equipment';
  v_tank_doc := p_doc -> 'tank_profile';

  if v_equipment_doc is null or jsonb_typeof(v_equipment_doc) <> 'object' then
    raise exception 'EOMS003: equipment object is required';
  end if;

  v_equipment_code := nullif(btrim(coalesce(v_equipment_doc ->> 'equipment_code', '')), '');
  v_name_i18n := coalesce(v_equipment_doc -> 'name_i18n', '{}'::jsonb);
  v_description := nullif(btrim(coalesce(v_equipment_doc ->> 'description', '')), '');
  v_equipment_type_id := nullif(btrim(coalesce(v_equipment_doc ->> 'equipment_type_id', '')), '')::uuid;
  v_equipment_kind := lower(nullif(btrim(coalesce(v_equipment_doc ->> 'equipment_kind', '')), ''));
  v_site_id := nullif(btrim(coalesce(v_equipment_doc ->> 'site_id', '')), '')::uuid;
  v_sort_order := coalesce(nullif(v_equipment_doc ->> 'sort_order', '')::integer, 0);

  if v_equipment_code is null or v_site_id is null or v_equipment_kind is null then
    raise exception 'EOMS004: equipment_code, site_id, and equipment_kind are required';
  end if;
  if jsonb_typeof(v_name_i18n) <> 'object' then
    raise exception 'EOMS005: name_i18n must be an object';
  end if;
  if v_equipment_kind not in ('tank','pump','filler','labeler','kettle','mash_tun','lauter_tun','chiller','other') then
    raise exception 'EOMS006: unsupported equipment_kind';
  end if;

  if not exists (
    select 1
    from public.mst_sites site
    where site.id = v_site_id
      and site.tenant_id = v_tenant
      and site.active
  ) then
    raise exception 'EOMS007: active site not found in current tenant';
  end if;

  if v_equipment_type_id is not null and not exists (
    select 1
    from public.type_def equipment_type
    where equipment_type.tenant_id = v_tenant
      and equipment_type.type_id = v_equipment_type_id
      and equipment_type.domain = 'equipment_type'
      and equipment_type.is_active
  ) then
    raise exception 'EOMS008: active equipment type not found in current tenant';
  end if;

  if v_equipment_kind = 'tank' then
    if v_tank_doc is null or jsonb_typeof(v_tank_doc) <> 'object' then
      raise exception 'EOMS010: tank_profile object is required for tank equipment';
    end if;

    v_capacity := nullif(v_tank_doc ->> 'capacity_volume', '')::numeric;
    v_capacity_uom := nullif(btrim(coalesce(v_tank_doc ->> 'volume_uom', '')), '');
    v_max_work := nullif(v_tank_doc ->> 'max_work_volume', '')::numeric;
    v_max_work_uom := nullif(btrim(coalesce(v_tank_doc ->> 'max_work_uom', '')), '');
    v_tank_attr := coalesce(v_tank_doc -> 'tank_attr_doc', '{}'::jsonb);
    v_calibration := coalesce(v_tank_doc -> 'calibration_table', '{}'::jsonb);

    if v_capacity is null or v_capacity <= 0 or v_capacity_uom is null then
      raise exception 'EOMS011: positive tank capacity and volume UOM are required';
    end if;
    if jsonb_typeof(v_tank_attr) <> 'object' or jsonb_typeof(v_calibration) <> 'object' then
      raise exception 'EOMS012: tank attributes and calibration must be objects';
    end if;

    select uom.code, uom.id
      into v_capacity_uom, v_capacity_uom_id
    from public.mst_uom uom
    where lower(uom.code) = lower(v_capacity_uom)
      and uom.dimension = 'volume'
      and (uom.scope = 'system' or uom.tenant_id = v_tenant or uom.owner_id = v_tenant)
    order by case when uom.tenant_id = v_tenant or uom.owner_id = v_tenant then 0 else 1 end, uom.id
    limit 1;
    if v_capacity_uom is null then
      raise exception 'EOMS013: capacity UOM must be a visible volume UOM';
    end if;

    if (v_max_work is null) <> (v_max_work_uom is null) then
      raise exception 'EOMS014: max working volume and UOM must be supplied together';
    end if;
    if v_max_work is not null then
      if v_max_work <= 0 then
        raise exception 'EOMS015: max working volume must be positive';
      end if;
      if lower(v_max_work_uom) <> lower(v_capacity_uom) then
        raise exception 'EOMS016: Phase 1A requires matching capacity and max working UOM';
      end if;
      v_max_work_uom := v_capacity_uom;
      if v_max_work > v_capacity then
        raise exception 'EOMS017: max working volume cannot exceed capacity';
      end if;
    end if;

    if v_calibration = '{}'::jsonb then
      v_calibration_status := 'not_configured';
    elsif jsonb_typeof(v_calibration -> 'points') = 'array'
      and jsonb_array_length(v_calibration -> 'points') >= 2 then
      if exists (
        select 1
        from jsonb_array_elements(v_calibration -> 'points') point(value)
        where jsonb_typeof(point.value) <> 'object'
          or jsonb_typeof(point.value -> 'depth_mm') <> 'number'
          or jsonb_typeof(point.value -> 'volume_l') <> 'number'
      ) then
        raise exception 'EOMS018: calibration points are invalid';
      end if;

      if exists (
        select 1
        from (
          select
            ordinality,
            (point ->> 'depth_mm')::numeric as depth_mm,
            (point ->> 'volume_l')::numeric as volume_l,
            lag((point ->> 'depth_mm')::numeric) over (order by ordinality) as prior_depth,
            lag((point ->> 'volume_l')::numeric) over (order by ordinality) as prior_volume
          from jsonb_array_elements(v_calibration -> 'points') with ordinality rows(point, ordinality)
        ) ordered_points
        where depth_mm < 0
           or volume_l < 0
           or (prior_depth is not null and depth_mm <= prior_depth)
           or (prior_volume is not null and volume_l < prior_volume)
      ) then
        raise exception 'EOMS018: calibration points are invalid';
      end if;

      v_calibration_status := 'valid';
    else
      raise exception 'EOMS018: calibration points are invalid';
    end if;
  elsif v_tank_doc is not null and v_tank_doc <> 'null'::jsonb then
    raise exception 'EOMS019: tank_profile is only allowed for tank equipment';
  end if;

  if v_equipment_id is not null then
    perform public._equipment_operation_lock(array[v_equipment_id]);
    select equipment.*
      into v_existing
    from public.mst_equipment equipment
    where equipment.tenant_id = v_tenant
      and equipment.id = v_equipment_id
    for update;
    if not found then
      raise exception 'EOMS020: equipment not found';
    end if;
    if v_expected_version is null or v_existing.row_version <> v_expected_version then
      raise exception 'EOMS409: stale equipment row version';
    end if;
    if lower(btrim(v_existing.equipment_code)) <> lower(v_equipment_code) then
      raise exception 'EOMS021: equipment code is immutable';
    end if;

    select tank.* into v_existing_tank
    from public.mst_equipment_tank tank
    where tank.equipment_id = v_equipment_id;

    if v_existing.site_id is distinct from v_site_id
       or v_existing.equipment_type_id is distinct from v_equipment_type_id
       or v_existing.equipment_kind is distinct from v_equipment_kind then
      v_blockers := public._equipment_master_blockers(v_tenant, v_equipment_id);
      if coalesce((v_blockers ->> 'positive_stock_count')::integer, 0) > 0
         or coalesce((v_blockers ->> 'active_reservation_count')::integer, 0) > 0
         or coalesce((v_blockers ->> 'assignment_count')::integer, 0) > 0
         or coalesce((v_blockers ->> 'active_material_allocation_count')::integer, 0) > 0
         or coalesce((v_blockers ->> 'movement_line_count')::integer, 0) > 0 then
        raise exception 'EOMS022: site, type, or kind cannot change after operational use';
      end if;
    end if;

    if v_equipment_kind = 'tank' and v_existing_tank.equipment_id is not null then
      v_blockers := public._equipment_master_blockers(v_tenant, v_equipment_id);
      if lower(v_existing_tank.volume_uom) <> lower(v_capacity_uom)
         and coalesce((v_blockers ->> 'movement_line_count')::integer, 0) > 0 then
        raise exception 'EOMS024: tank capacity UOM cannot change after material history';
      end if;

      if exists (
        select 1
        from public.inv_inventory inventory
        where inventory.tenant_id = v_tenant
          and inventory.equipment_id = v_equipment_id
          and inventory.qty > 0
          and public._equipment_material_uom_to_ml(inventory.uom_id) is null
      ) then
        raise exception 'EOMS026: current tank contents contain a non-convertible volume UOM';
      end if;

      select coalesce(sum(
        inventory.qty * public._equipment_material_uom_to_ml(inventory.uom_id)
      ), 0)
        into v_current_contents_ml
      from public.inv_inventory inventory
      where inventory.tenant_id = v_tenant
        and inventory.equipment_id = v_equipment_id
        and inventory.qty > 0;

      v_working_limit_ml := coalesce(v_max_work, v_capacity)
        * public._equipment_material_uom_to_ml(v_capacity_uom_id);
      if v_current_contents_ml > v_working_limit_ml then
        raise exception 'EOMS025: tank working capacity cannot be lower than current contents';
      end if;
    end if;

    update public.mst_equipment equipment
    set name_i18n = v_name_i18n,
        description = v_description,
        equipment_type_id = v_equipment_type_id,
        equipment_kind = v_equipment_kind,
        site_id = v_site_id,
        sort_order = v_sort_order,
        calibration_status = v_calibration_status
    where equipment.tenant_id = v_tenant
      and equipment.id = v_equipment_id;
  else
    insert into public.mst_equipment (
      tenant_id,
      equipment_code,
      name_i18n,
      description,
      equipment_type_id,
      equipment_kind,
      site_id,
      equipment_status,
      asset_lifecycle_status,
      operational_condition,
      record_status,
      calibration_status,
      is_active,
      sort_order
    ) values (
      v_tenant,
      v_equipment_code,
      v_name_i18n,
      v_description,
      v_equipment_type_id,
      v_equipment_kind,
      v_site_id,
      'available',
      'draft',
      'serviceable',
      'active',
      v_calibration_status,
      false,
      v_sort_order
    )
    returning id into v_equipment_id;
  end if;

  if v_equipment_kind = 'tank' then
    insert into public.mst_equipment_tank (
      equipment_id,
      capacity_volume,
      volume_uom,
      max_work_volume,
      max_work_uom,
      is_pressurized,
      is_jacketed,
      cip_supported,
      tank_attr_doc,
      calibration_table
    ) values (
      v_equipment_id,
      v_capacity,
      v_capacity_uom,
      v_max_work,
      v_max_work_uom,
      coalesce((v_tank_doc ->> 'is_pressurized')::boolean, false),
      coalesce((v_tank_doc ->> 'is_jacketed')::boolean, false),
      coalesce((v_tank_doc ->> 'cip_supported')::boolean, true),
      v_tank_attr,
      v_calibration
    )
    on conflict (equipment_id) do update
    set capacity_volume = excluded.capacity_volume,
        volume_uom = excluded.volume_uom,
        max_work_volume = excluded.max_work_volume,
        max_work_uom = excluded.max_work_uom,
        is_pressurized = excluded.is_pressurized,
        is_jacketed = excluded.is_jacketed,
        cip_supported = excluded.cip_supported,
        tank_attr_doc = excluded.tank_attr_doc,
        calibration_table = excluded.calibration_table;
  elsif exists (
    select 1 from public.mst_equipment_tank tank where tank.equipment_id = v_equipment_id
  ) then
    v_blockers := public._equipment_master_blockers(v_tenant, v_equipment_id);
    if coalesce((v_blockers ->> 'movement_line_count')::integer, 0) > 0
       or coalesce((v_blockers ->> 'positive_stock_count')::integer, 0) > 0 then
      raise exception 'EOMS023: tank profile cannot be removed after material history';
    end if;
    delete from public.mst_equipment_tank tank where tank.equipment_id = v_equipment_id;
  end if;

  insert into mes.equipment_state_event (
    tenant_id,
    equipment_id,
    event_kind,
    command_code,
    from_code,
    to_code,
    reason,
    request_key,
    request_payload_hash,
    command_receipt_id,
    actor_user_id,
    metadata
  ) values (
    v_tenant,
    v_equipment_id,
    'master_save',
    'equipment_master_save',
    case when v_existing.id is null then null else v_existing.asset_lifecycle_status end,
    (select asset_lifecycle_status from public.mst_equipment where id = v_equipment_id),
    case when v_existing.id is null then 'equipment master created' else 'equipment master updated' end,
    v_request_key,
    v_payload_hash,
    v_receipt_id,
    v_actor,
    jsonb_build_object('site_id', v_site_id, 'equipment_kind', v_equipment_kind)
  ) returning id into v_event_id;

  if v_existing.id is null then
    insert into mes.equipment_location_history (
      tenant_id, equipment_id, site_id, valid_from, state_event_id, created_by
    ) values (
      v_tenant, v_equipment_id, v_site_id, now(), v_event_id, v_actor
    );
  elsif v_existing.site_id is distinct from v_site_id then
    update mes.equipment_location_history history
    set valid_to = now()
    where history.tenant_id = v_tenant
      and history.equipment_id = v_equipment_id
      and history.valid_to is null;
    insert into mes.equipment_location_history (
      tenant_id, equipment_id, site_id, valid_from, state_event_id, created_by
    ) values (
      v_tenant, v_equipment_id, v_site_id, now(), v_event_id, v_actor
    );
  end if;

  select to_jsonb(equipment), to_jsonb(tank)
    into v_equipment_json, v_tank_json
  from public.mst_equipment equipment
  left join public.mst_equipment_tank tank on tank.equipment_id = equipment.id
  where equipment.tenant_id = v_tenant
    and equipment.id = v_equipment_id;

  v_result := jsonb_build_object(
    'ok', true,
    'command_receipt_id', v_receipt_id,
    'equipment', v_equipment_json,
    'tank_profile', v_tank_json
  );

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant,
    'action', 'equipment_master_save',
    'action_group', 'equipment',
    'action_kind', 'write',
    'target_type', 'equipment',
    'target_id', v_equipment_id,
    'idempotency_key', v_request_key,
    'metadata', jsonb_build_object('command_receipt_id', v_receipt_id)
  ));

  return public._equipment_command_finish(v_tenant, v_receipt_id, v_result, 'equipment', v_equipment_id);
end;
$$;
comment on function public.equipment_master_save(jsonb) is '{"version":3}';

create or replace function public.equipment_master_legacy_review_preview(p_equipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_equipment public.mst_equipment%rowtype;
  v_blockers jsonb;
  v_preview_hash text;
begin
  v_tenant := public._assert_tenant_admin();
  select equipment.* into v_equipment
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;
  if not found then raise exception 'EOMR404: equipment not found'; end if;

  v_blockers := public._equipment_master_blockers(v_tenant, p_equipment_id);
  v_preview_hash := md5(jsonb_build_object(
    'equipment_id', p_equipment_id,
    'row_version', v_equipment.row_version,
    'current_lifecycle', v_equipment.asset_lifecycle_status,
    'current_condition', v_equipment.operational_condition,
    'blockers', v_blockers
  )::text);
  return jsonb_build_object(
    'equipment_id', p_equipment_id,
    'row_version', v_equipment.row_version,
    'review_required', v_equipment.legacy_state_review_required,
    'current_lifecycle', v_equipment.asset_lifecycle_status,
    'current_condition', v_equipment.operational_condition,
    'preview_hash', v_preview_hash,
    'can_resolve', v_equipment.record_status = 'active'
      and v_equipment.legacy_state_review_required
      and coalesce((v_blockers ->> 'positive_stock_count')::integer, 0) = 0
      and coalesce((v_blockers ->> 'active_reservation_count')::integer, 0) = 0
      and coalesce((v_blockers ->> 'active_assignment_count')::integer, 0) = 0
      and coalesce((v_blockers ->> 'active_material_allocation_count')::integer, 0) = 0,
    'blockers', v_blockers
  );
end;
$$;
comment on function public.equipment_master_legacy_review_preview(uuid) is '{"version":2}';

create or replace function public.equipment_master_legacy_review_resolve(
  p_equipment_id uuid,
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
  v_request_key text;
  v_payload_hash text;
  v_begin jsonb;
  v_receipt_id uuid;
  v_expected_version bigint;
  v_target_lifecycle text;
  v_target_condition text;
  v_expected_preview_hash text;
  v_actual_preview_hash text;
  v_reason text;
  v_equipment public.mst_equipment%rowtype;
  v_blockers jsonb;
  v_result jsonb;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_expected_version := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  v_target_lifecycle := lower(nullif(btrim(coalesce(p_doc ->> 'target_lifecycle', '')), ''));
  v_target_condition := lower(coalesce(nullif(btrim(p_doc ->> 'target_condition'), ''),
    case when v_target_lifecycle = 'retired' then 'out_of_service' else 'serviceable' end));
  v_expected_preview_hash := nullif(btrim(coalesce(p_doc ->> 'expected_preview_hash', '')), '');
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  if p_equipment_id is null or v_request_key is null or v_expected_version is null
     or v_expected_preview_hash is null or v_reason is null
     or v_target_lifecycle not in ('decommissioned','retired')
     or v_target_condition not in ('serviceable','out_of_service') then
    raise exception 'EOMR001: equipment, request key, version, reviewed target, and reason are required';
  end if;
  if v_target_lifecycle = 'retired' and v_target_condition <> 'out_of_service' then
    raise exception 'EOMR002: retired equipment must be out of service';
  end if;

  v_payload_hash := md5(jsonb_build_object('equipment_id', p_equipment_id, 'doc', p_doc)::text);
  v_begin := public._equipment_command_begin(v_tenant, 'equipment_master_legacy_review_resolve', v_request_key, v_payload_hash);
  if coalesce((v_begin ->> 'replay')::boolean, false) then return v_begin -> 'result'; end if;
  v_receipt_id := (v_begin ->> 'receipt_id')::uuid;

  perform public._equipment_operation_lock(array[p_equipment_id]);
  select equipment.* into v_equipment
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id
  for update;
  if not found then raise exception 'EOMR404: equipment not found'; end if;
  if v_equipment.row_version <> v_expected_version then raise exception 'EOMR409: stale equipment row version'; end if;
  if v_equipment.record_status <> 'active' or not v_equipment.legacy_state_review_required then
    raise exception 'EOMR003: equipment does not require legacy review';
  end if;

  v_blockers := public._equipment_master_blockers(v_tenant, p_equipment_id);
  v_actual_preview_hash := md5(jsonb_build_object(
    'equipment_id', p_equipment_id,
    'row_version', v_equipment.row_version,
    'current_lifecycle', v_equipment.asset_lifecycle_status,
    'current_condition', v_equipment.operational_condition,
    'blockers', v_blockers
  )::text);
  if v_actual_preview_hash <> v_expected_preview_hash then
    raise exception 'EOMR410: legacy review preview is stale';
  end if;
  if coalesce((v_blockers ->> 'positive_stock_count')::integer, 0) > 0
     or coalesce((v_blockers ->> 'active_reservation_count')::integer, 0) > 0
     or coalesce((v_blockers ->> 'active_assignment_count')::integer, 0) > 0
     or coalesce((v_blockers ->> 'active_material_allocation_count')::integer, 0) > 0 then
    raise exception 'EOMR004: legacy review has stock, reservation, or active assignment blockers';
  end if;

  update public.mst_equipment equipment
  set asset_lifecycle_status = v_target_lifecycle,
      operational_condition = v_target_condition,
      legacy_state_review_required = false,
      decommissioned_at = coalesce(equipment.decommissioned_at, (now() at time zone 'Asia/Tokyo')::date)
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;

  insert into mes.equipment_state_event (
    tenant_id, equipment_id, event_kind, command_code, from_code, to_code,
    reason, request_key, request_payload_hash, command_receipt_id, actor_user_id, metadata
  ) values (
    v_tenant, p_equipment_id, 'correction', 'equipment_master_legacy_review_resolve',
    v_equipment.asset_lifecycle_status, v_target_lifecycle, v_reason,
    v_request_key, v_payload_hash, v_receipt_id, v_actor,
    jsonb_build_object('prior_condition', v_equipment.operational_condition, 'target_condition', v_target_condition)
  );

  select jsonb_build_object(
    'ok', true,
    'command_receipt_id', v_receipt_id,
    'equipment', to_jsonb(equipment)
  ) into v_result
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'action', 'equipment_master_legacy_review_resolve',
    'action_group', 'equipment', 'action_kind', 'status_change',
    'target_type', 'equipment', 'target_id', p_equipment_id,
    'idempotency_key', v_request_key,
    'metadata', jsonb_build_object('command_receipt_id', v_receipt_id, 'reason', v_reason)
  ));
  return public._equipment_command_finish(v_tenant, v_receipt_id, v_result, 'equipment', p_equipment_id);
end;
$$;
comment on function public.equipment_master_legacy_review_resolve(uuid, jsonb) is '{"version":2}';

create or replace function public.equipment_master_transition_lifecycle(
  p_equipment_id uuid,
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
  v_request_key text;
  v_payload_hash text;
  v_begin jsonb;
  v_receipt_id uuid;
  v_expected_version bigint;
  v_action text;
  v_reason text;
  v_equipment public.mst_equipment%rowtype;
  v_blockers jsonb;
  v_target_status text;
  v_result jsonb;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_expected_version := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  v_action := lower(nullif(btrim(coalesce(p_doc ->> 'action', '')), ''));
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  if p_equipment_id is null or v_request_key is null or v_expected_version is null or v_action is null then
    raise exception 'EOML001: equipment, request key, expected version, and action are required';
  end if;

  v_payload_hash := md5(jsonb_build_object('equipment_id', p_equipment_id, 'doc', p_doc)::text);
  v_begin := public._equipment_command_begin(v_tenant, 'equipment_master_transition_lifecycle', v_request_key, v_payload_hash);
  if coalesce((v_begin ->> 'replay')::boolean, false) then return v_begin -> 'result'; end if;
  v_receipt_id := (v_begin ->> 'receipt_id')::uuid;

  perform public._equipment_operation_lock(array[p_equipment_id]);
  select equipment.* into v_equipment
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id
  for update;
  if not found then raise exception 'EOML404: equipment not found'; end if;
  if v_equipment.row_version <> v_expected_version then raise exception 'EOML409: stale equipment row version'; end if;
  if v_equipment.record_status <> 'active' then raise exception 'EOML002: archived equipment cannot transition'; end if;
  if v_equipment.legacy_state_review_required then raise exception 'EOML003: legacy state review is required'; end if;

  if v_action = 'activate' then
    if v_equipment.asset_lifecycle_status not in ('draft','commissioned','decommissioned') then
      raise exception 'EOML004: equipment cannot be activated from current lifecycle';
    end if;
    if v_equipment.operational_condition <> 'serviceable' then
      raise exception 'EOML005: equipment must be serviceable before activation';
    end if;
    v_target_status := 'active';
  elsif v_action = 'decommission' then
    if v_equipment.asset_lifecycle_status <> 'active' or v_reason is null then
      raise exception 'EOML006: active equipment and reason are required for decommission';
    end if;
    v_blockers := public._equipment_master_blockers(v_tenant, p_equipment_id);
    if coalesce((v_blockers ->> 'positive_stock_count')::integer, 0) > 0
       or coalesce((v_blockers ->> 'active_reservation_count')::integer, 0) > 0
       or coalesce((v_blockers ->> 'active_assignment_count')::integer, 0) > 0
       or coalesce((v_blockers ->> 'active_material_allocation_count')::integer, 0) > 0 then
      raise exception 'EOML007: equipment has stock, reservation, or assignment blockers';
    end if;
    v_target_status := 'decommissioned';
  elsif v_action = 'retire' then
    if v_equipment.asset_lifecycle_status <> 'decommissioned' or v_reason is null then
      raise exception 'EOML008: decommissioned equipment and reason are required for retirement';
    end if;
    v_blockers := public._equipment_master_blockers(v_tenant, p_equipment_id);
    if coalesce((v_blockers ->> 'positive_stock_count')::integer, 0) > 0
       or coalesce((v_blockers ->> 'active_reservation_count')::integer, 0) > 0
       or coalesce((v_blockers ->> 'active_material_allocation_count')::integer, 0) > 0 then
      raise exception 'EOML009: equipment has stock or reservation blockers';
    end if;
    v_target_status := 'retired';
  else
    raise exception 'EOML010: action must be activate, decommission, or retire';
  end if;

  update public.mst_equipment equipment
  set asset_lifecycle_status = v_target_status,
      operational_condition = case when v_target_status = 'retired' then 'out_of_service' else equipment.operational_condition end,
      commissioned_at = case
        when v_action = 'activate' then coalesce(equipment.commissioned_at, (now() at time zone 'Asia/Tokyo')::date)
        else equipment.commissioned_at
      end,
      decommissioned_at = case
        when v_action in ('decommission','retire') then (now() at time zone 'Asia/Tokyo')::date
        when v_action = 'activate' then null
        else equipment.decommissioned_at
      end,
      legacy_usage_unverified = false
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;

  insert into mes.equipment_state_event (
    tenant_id, equipment_id, event_kind, command_code, from_code, to_code,
    reason, request_key, request_payload_hash, command_receipt_id, actor_user_id, metadata
  ) values (
    v_tenant, p_equipment_id, 'lifecycle_transition', 'equipment_master_transition_lifecycle',
    v_equipment.asset_lifecycle_status, v_target_status, coalesce(v_reason, v_action),
    v_request_key, v_payload_hash, v_receipt_id, v_actor,
    jsonb_build_object('action', v_action, 'implicit_commission', v_equipment.asset_lifecycle_status = 'draft')
  );

  select jsonb_build_object(
    'ok', true,
    'command_receipt_id', v_receipt_id,
    'equipment', to_jsonb(equipment)
  ) into v_result
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'action', 'equipment_lifecycle_' || v_action,
    'action_group', 'equipment', 'action_kind', 'status_change',
    'target_type', 'equipment', 'target_id', p_equipment_id,
    'idempotency_key', v_request_key,
    'metadata', jsonb_build_object('command_receipt_id', v_receipt_id)
  ));
  return public._equipment_command_finish(v_tenant, v_receipt_id, v_result, 'equipment', p_equipment_id);
end;
$$;
comment on function public.equipment_master_transition_lifecycle(uuid, jsonb) is '{"version":2}';

create or replace function public.equipment_master_change_condition(
  p_equipment_id uuid,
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
  v_request_key text;
  v_payload_hash text;
  v_begin jsonb;
  v_receipt_id uuid;
  v_expected_version bigint;
  v_condition text;
  v_reason text;
  v_equipment public.mst_equipment%rowtype;
  v_result jsonb;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_expected_version := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  v_condition := lower(nullif(btrim(coalesce(p_doc ->> 'operational_condition', '')), ''));
  v_reason := coalesce(nullif(btrim(coalesce(p_doc ->> 'reason', '')), ''), 'equipment condition changed');
  if p_equipment_id is null or v_request_key is null or v_expected_version is null
     or v_condition not in ('serviceable','cleaning','maintenance','out_of_service') then
    raise exception 'EOMC001: equipment, request key, expected version, and valid condition are required';
  end if;

  v_payload_hash := md5(jsonb_build_object('equipment_id', p_equipment_id, 'doc', p_doc)::text);
  v_begin := public._equipment_command_begin(v_tenant, 'equipment_master_change_condition', v_request_key, v_payload_hash);
  if coalesce((v_begin ->> 'replay')::boolean, false) then return v_begin -> 'result'; end if;
  v_receipt_id := (v_begin ->> 'receipt_id')::uuid;

  perform public._equipment_operation_lock(array[p_equipment_id]);
  select equipment.* into v_equipment
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id
  for update;
  if not found then raise exception 'EOMC404: equipment not found'; end if;
  if v_equipment.row_version <> v_expected_version then raise exception 'EOMC409: stale equipment row version'; end if;
  if v_equipment.record_status <> 'active' or v_equipment.asset_lifecycle_status = 'retired' then
    raise exception 'EOMC002: archived or retired equipment condition cannot change';
  end if;
  if v_condition in ('cleaning','maintenance') and v_equipment.asset_lifecycle_status <> 'active' then
    raise exception 'EOMC003: cleaning or maintenance requires active equipment';
  end if;
  if v_condition <> 'serviceable' and exists (
    select 1
    from public.inv_inventory inventory
    where inventory.tenant_id = v_tenant
      and inventory.equipment_id = p_equipment_id
      and inventory.qty > 0
  ) then
    raise exception 'EOMC004: equipment with positive inventory cannot leave serviceable condition';
  end if;
  if v_condition <> 'serviceable' and exists (
    select 1
    from mes.equipment_material_allocation allocation
    where allocation.tenant_id = v_tenant
      and allocation.source_equipment_id = p_equipment_id
      and allocation.status = 'active'
      and (allocation.expires_at is null or allocation.expires_at > now())
  ) then
    raise exception 'EOMC005: equipment with an active material allocation cannot leave serviceable condition';
  end if;

  update public.mst_equipment equipment
  set operational_condition = v_condition
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;

  insert into mes.equipment_state_event (
    tenant_id, equipment_id, event_kind, command_code, from_code, to_code,
    reason, request_key, request_payload_hash, command_receipt_id, actor_user_id
  ) values (
    v_tenant, p_equipment_id, 'condition_change', 'equipment_master_change_condition',
    v_equipment.operational_condition, v_condition, v_reason,
    v_request_key, v_payload_hash, v_receipt_id, v_actor
  );

  select jsonb_build_object(
    'ok', true,
    'command_receipt_id', v_receipt_id,
    'equipment', to_jsonb(equipment)
  ) into v_result
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'action', 'equipment_condition_change',
    'action_group', 'equipment', 'action_kind', 'status_change',
    'target_type', 'equipment', 'target_id', p_equipment_id,
    'idempotency_key', v_request_key,
    'metadata', jsonb_build_object('command_receipt_id', v_receipt_id, 'condition', v_condition)
  ));
  return public._equipment_command_finish(v_tenant, v_receipt_id, v_result, 'equipment', p_equipment_id);
end;
$$;
comment on function public.equipment_master_change_condition(uuid, jsonb) is '{"version":2}';

create or replace function public.equipment_master_archive_preview(p_equipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_equipment public.mst_equipment%rowtype;
  v_blockers jsonb;
  v_can_archive boolean;
begin
  v_tenant := public._assert_tenant_admin();
  select equipment.* into v_equipment
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;
  if not found then raise exception 'EOMA404: equipment not found'; end if;

  v_blockers := public._equipment_master_blockers(v_tenant, p_equipment_id);
  v_can_archive := v_equipment.record_status = 'active'
    and v_equipment.asset_lifecycle_status = 'draft'
    and coalesce((v_blockers ->> 'positive_stock_count')::integer, 0) = 0
    and coalesce((v_blockers ->> 'active_reservation_count')::integer, 0) = 0
    and coalesce((v_blockers ->> 'assignment_count')::integer, 0) = 0
    and coalesce((v_blockers ->> 'active_material_allocation_count')::integer, 0) = 0
    and coalesce((v_blockers ->> 'movement_line_count')::integer, 0) = 0;

  return jsonb_build_object(
    'equipment_id', p_equipment_id,
    'row_version', v_equipment.row_version,
    'can_archive', v_can_archive,
    'blockers', v_blockers
  );
end;
$$;
comment on function public.equipment_master_archive_preview(uuid) is '{"version":2}';

create or replace function public.equipment_master_archive(
  p_equipment_id uuid,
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
  v_request_key text;
  v_payload_hash text;
  v_begin jsonb;
  v_receipt_id uuid;
  v_expected_version bigint;
  v_reason text;
  v_equipment public.mst_equipment%rowtype;
  v_blockers jsonb;
  v_result jsonb;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_expected_version := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  if p_equipment_id is null or v_request_key is null or v_expected_version is null or v_reason is null then
    raise exception 'EOMA001: equipment, request key, expected version, and reason are required';
  end if;

  v_payload_hash := md5(jsonb_build_object('equipment_id', p_equipment_id, 'doc', p_doc)::text);
  v_begin := public._equipment_command_begin(v_tenant, 'equipment_master_archive', v_request_key, v_payload_hash);
  if coalesce((v_begin ->> 'replay')::boolean, false) then return v_begin -> 'result'; end if;
  v_receipt_id := (v_begin ->> 'receipt_id')::uuid;

  perform public._equipment_operation_lock(array[p_equipment_id]);
  select equipment.* into v_equipment
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id
  for update;
  if not found then raise exception 'EOMA404: equipment not found'; end if;
  if v_equipment.row_version <> v_expected_version then raise exception 'EOMA409: stale equipment row version'; end if;
  if v_equipment.record_status <> 'active' or v_equipment.asset_lifecycle_status <> 'draft' then
    raise exception 'EOMA002: only an active-record draft can be archived';
  end if;
  v_blockers := public._equipment_master_blockers(v_tenant, p_equipment_id);
  if coalesce((v_blockers ->> 'positive_stock_count')::integer, 0) > 0
     or coalesce((v_blockers ->> 'active_reservation_count')::integer, 0) > 0
     or coalesce((v_blockers ->> 'assignment_count')::integer, 0) > 0
     or coalesce((v_blockers ->> 'active_material_allocation_count')::integer, 0) > 0
     or coalesce((v_blockers ->> 'movement_line_count')::integer, 0) > 0 then
    raise exception 'EOMA003: equipment has operational blockers';
  end if;

  update public.mst_equipment equipment
  set record_status = 'archived',
      archived_at = now(),
      archived_by = v_actor,
      archive_reason = v_reason
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;

  insert into mes.equipment_state_event (
    tenant_id, equipment_id, event_kind, command_code, from_code, to_code,
    reason, request_key, request_payload_hash, command_receipt_id, actor_user_id
  ) values (
    v_tenant, p_equipment_id, 'archive', 'equipment_master_archive',
    'active', 'archived', v_reason, v_request_key, v_payload_hash, v_receipt_id, v_actor
  );

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant,
    'action', 'equipment_master_archive',
    'action_group', 'equipment', 'action_kind', 'archive',
    'target_type', 'equipment', 'target_id', p_equipment_id,
    'idempotency_key', v_request_key,
    'metadata', jsonb_build_object(
      'command_receipt_id', v_receipt_id,
      'reason', v_reason,
      'blockers', v_blockers
    )
  ));

  select jsonb_build_object(
    'ok', true,
    'command_receipt_id', v_receipt_id,
    'equipment', to_jsonb(equipment)
  ) into v_result
  from public.mst_equipment equipment
  where equipment.tenant_id = v_tenant and equipment.id = p_equipment_id;

  return public._equipment_command_finish(v_tenant, v_receipt_id, v_result, 'equipment', p_equipment_id);
end;
$$;
comment on function public.equipment_master_archive(uuid, jsonb) is '{"version":2}';

create or replace function public._equipment_reservation_plan(
  p_tenant uuid,
  p_doc jsonb,
  p_exclude_reservation_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_site_id uuid;
  v_equipment_id uuid;
  v_type text;
  v_batch_id uuid;
  v_step_id uuid;
  v_step_ids uuid[] := '{}'::uuid[];
  v_requested_step_count integer := 0;
  v_matched_step_count integer := 0;
  v_min_step_no integer;
  v_max_step_no integer;
  v_start timestamptz;
  v_end timestamptz;
  v_equipment public.mst_equipment%rowtype;
  v_blockers jsonb := '[]'::jsonb;
  v_overlap_count integer := 0;
  v_assignment_overlap_count integer := 0;
begin
  v_site_id := nullif(btrim(coalesce(p_doc ->> 'site_id', '')), '')::uuid;
  v_equipment_id := nullif(btrim(coalesce(p_doc ->> 'equipment_id', '')), '')::uuid;
  v_type := lower(nullif(btrim(coalesce(p_doc ->> 'reservation_type', '')), ''));
  v_batch_id := nullif(btrim(coalesce(p_doc ->> 'batch_id', '')), '')::uuid;
  v_step_id := nullif(btrim(coalesce(p_doc ->> 'batch_step_id', '')), '')::uuid;
  if p_doc ? 'batch_step_ids' then
    if jsonb_typeof(p_doc -> 'batch_step_ids') <> 'array' then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'batch_step_ids_type'));
    else
      begin
        select coalesce(array_agg(item.value::uuid order by item.ordinality), '{}'::uuid[])
          into v_step_ids
        from jsonb_array_elements_text(p_doc -> 'batch_step_ids') with ordinality item(value, ordinality);
      exception
        when invalid_text_representation then
          v_step_ids := '{}'::uuid[];
          v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'batch_step_ids_invalid'));
      end;
    end if;
  elsif v_step_id is not null then
    v_step_ids := array[v_step_id];
  end if;
  v_requested_step_count := coalesce(array_length(v_step_ids, 1), 0);
  if v_requested_step_count > 0 then
    v_step_id := v_step_ids[1];
  end if;
  v_start := nullif(btrim(coalesce(p_doc ->> 'start_at', '')), '')::timestamptz;
  v_end := nullif(btrim(coalesce(p_doc ->> 'end_at', '')), '')::timestamptz;

  if v_site_id is null or v_equipment_id is null or v_type is null or v_start is null or v_end is null then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'required_fields'));
  end if;
  if v_type not in ('batch','maintenance','cip','manual_block') then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'reservation_type'));
  end if;
  if v_start is not null and v_end is not null and v_start >= v_end then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'time_range'));
  end if;
  if v_type = 'batch' and v_batch_id is null then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'batch_required'));
  end if;
  if v_type = 'batch' and v_batch_id is not null and not exists (
    select 1
    from public.mes_batches batch
    where batch.tenant_id = p_tenant
      and batch.id = v_batch_id
      and batch.archived_at is null
  ) then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'batch_not_active'));
  end if;

  select equipment.* into v_equipment
  from public.mst_equipment equipment
  where equipment.tenant_id = p_tenant and equipment.id = v_equipment_id;
  if not found then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'equipment_not_found'));
  else
    if v_equipment.site_id <> v_site_id then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'site_mismatch'));
    end if;
    if v_equipment.record_status <> 'active'
       or v_equipment.asset_lifecycle_status <> 'active'
       or v_equipment.legacy_state_review_required then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'equipment_lifecycle'));
    end if;
    if v_type = 'batch' and v_equipment.operational_condition <> 'serviceable' then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'equipment_condition'));
    end if;
  end if;

  if v_requested_step_count > 0 then
    with ordered_steps as (
      select
        step.id,
        row_number() over (order by step.step_no, step.id)::integer as step_position
      from mes.batch_step step
      where step.tenant_id = p_tenant
        and step.batch_id = v_batch_id
    ), selected_steps as (
      select ordered.id, ordered.step_position
      from ordered_steps ordered
      where ordered.id = any(v_step_ids)
    )
    select
      count(*),
      min(selected.step_position),
      max(selected.step_position),
      coalesce(array_agg(selected.id order by selected.step_position), '{}'::uuid[])
      into v_matched_step_count, v_min_step_no, v_max_step_no, v_step_ids
    from selected_steps selected;

    if v_matched_step_count > 0 then
      v_step_id := v_step_ids[1];
    end if;

    if v_matched_step_count <> v_requested_step_count then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'batch_step_mismatch'));
    elsif v_requested_step_count > 1
      and v_max_step_no - v_min_step_no + 1 <> v_requested_step_count then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'batch_steps_not_consecutive'));
    end if;
  end if;

  if v_equipment_id is not null and v_start is not null and v_end is not null then
    select count(*) into v_overlap_count
    from mes.equipment_reservation reservation
    where reservation.tenant_id = p_tenant
      and reservation.equipment_id = v_equipment_id
      and reservation.id is distinct from p_exclude_reservation_id
      and reservation.exclusive_use
      and reservation.status in ('reserved','confirmed','in_progress')
      and tstzrange(reservation.start_at, reservation.end_at, '[)')
          && tstzrange(v_start, v_end, '[)');
    if v_overlap_count > 0 then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object('code', 'overlap', 'count', v_overlap_count));
    end if;

    select count(*) into v_assignment_overlap_count
    from mes.batch_equipment_assignment assignment
    where assignment.tenant_id = p_tenant
      and assignment.equipment_id = v_equipment_id
      and assignment.status = 'in_use'
      and tstzrange(
            coalesce(assignment.assigned_at, assignment.updated_at),
            coalesce(assignment.released_at, 'infinity'::timestamptz),
            '[)'
          ) && tstzrange(v_start, v_end, '[)');
    if v_assignment_overlap_count > 0 then
      v_blockers := v_blockers || jsonb_build_array(
        jsonb_build_object('code', 'assignment_overlap', 'count', v_assignment_overlap_count)
      );
    end if;
  end if;

  return jsonb_build_object(
    'can_save', jsonb_array_length(v_blockers) = 0,
    'blockers', v_blockers,
    'site_id', v_site_id,
    'equipment_id', v_equipment_id,
    'reservation_type', v_type,
    'batch_id', v_batch_id,
    'batch_step_id', v_step_id,
    'batch_step_ids', to_jsonb(v_step_ids),
    'start_at', v_start,
    'end_at', v_end
  );
end;
$$;
comment on function public._equipment_reservation_plan(uuid, jsonb, uuid) is '{"version":4}';

create or replace function public.equipment_reservation_preview(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_reservation_id uuid;
begin
  v_tenant := public._assert_tenant();
  v_reservation_id := nullif(btrim(coalesce(p_doc ->> 'reservation_id', '')), '')::uuid;
  return public._equipment_reservation_plan(v_tenant, p_doc, v_reservation_id);
end;
$$;
comment on function public.equipment_reservation_preview(jsonb) is '{"version":5}';

create or replace function public.equipment_reservation_save(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_request_key text;
  v_payload_hash text;
  v_begin jsonb;
  v_receipt_id uuid;
  v_reservation_id uuid;
  v_expected_version bigint;
  v_existing mes.equipment_reservation%rowtype;
  v_plan jsonb;
  v_equipment_id uuid;
  v_old_equipment_id uuid;
  v_step_ids jsonb;
  v_reservation_meta jsonb;
  v_result jsonb;
begin
  v_tenant := public._assert_tenant();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_reservation_id := nullif(btrim(coalesce(p_doc ->> 'reservation_id', '')), '')::uuid;
  v_expected_version := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  v_equipment_id := nullif(btrim(coalesce(p_doc ->> 'equipment_id', '')), '')::uuid;
  if v_request_key is null then raise exception 'EORS001: request_key is required'; end if;
  if v_reservation_id is not null and v_expected_version is null then
    raise exception 'EORS002: expected_row_version is required for update';
  end if;

  v_payload_hash := md5(p_doc::text);
  v_begin := public._equipment_command_begin(v_tenant, 'equipment_reservation_save', v_request_key, v_payload_hash);
  if coalesce((v_begin ->> 'replay')::boolean, false) then return v_begin -> 'result'; end if;
  v_receipt_id := (v_begin ->> 'receipt_id')::uuid;

  if v_reservation_id is not null then
    select reservation.equipment_id into v_old_equipment_id
    from mes.equipment_reservation reservation
    where reservation.tenant_id = v_tenant and reservation.id = v_reservation_id;
    if not found then raise exception 'EORS404: reservation not found'; end if;
  end if;
  perform public._equipment_operation_lock(array[v_old_equipment_id, v_equipment_id]);

  if v_reservation_id is not null then
    select reservation.* into v_existing
    from mes.equipment_reservation reservation
    where reservation.tenant_id = v_tenant and reservation.id = v_reservation_id
    for update;
    if v_existing.equipment_id <> v_old_equipment_id then
      raise exception 'EORS410: reservation equipment changed while acquiring operation locks; retry';
    end if;
    if v_existing.row_version <> v_expected_version then raise exception 'EORS409: stale reservation row version'; end if;
    if v_existing.status not in ('draft','reserved','confirmed') then
      raise exception 'EORS003: terminal/in-progress reservation cannot be edited';
    end if;
  end if;

  v_plan := public._equipment_reservation_plan(v_tenant, p_doc, v_reservation_id);
  if not coalesce((v_plan ->> 'can_save')::boolean, false) then
    raise exception 'EORS004: reservation validation failed: %', v_plan -> 'blockers';
  end if;
  v_step_ids := coalesce(v_plan -> 'batch_step_ids', '[]'::jsonb);
  v_reservation_meta := case
    when jsonb_array_length(v_step_ids) > 0 then jsonb_build_object('batch_step_ids', v_step_ids)
    else '{}'::jsonb
  end;

  if v_reservation_id is null then
    insert into mes.equipment_reservation (
      tenant_id, site_id, equipment_id, reservation_type, batch_id, batch_step_id,
      start_at, end_at, status, priority, exclusive_use, note, meta_json, created_by, updated_by
    ) values (
      v_tenant,
      (v_plan ->> 'site_id')::uuid,
      (v_plan ->> 'equipment_id')::uuid,
      (v_plan ->> 'reservation_type')::mes.equipment_reservation_type,
      nullif(v_plan ->> 'batch_id', '')::uuid,
      nullif(v_plan ->> 'batch_step_id', '')::uuid,
      (v_plan ->> 'start_at')::timestamptz,
      (v_plan ->> 'end_at')::timestamptz,
      'draft',
      coalesce(nullif(p_doc ->> 'priority', '')::integer, 100),
      true,
      nullif(btrim(coalesce(p_doc ->> 'note', '')), ''),
      v_reservation_meta,
      v_actor,
      v_actor
    ) returning id into v_reservation_id;
  else
    update mes.equipment_reservation reservation
    set site_id = (v_plan ->> 'site_id')::uuid,
        equipment_id = (v_plan ->> 'equipment_id')::uuid,
        reservation_type = (v_plan ->> 'reservation_type')::mes.equipment_reservation_type,
        batch_id = nullif(v_plan ->> 'batch_id', '')::uuid,
        batch_step_id = nullif(v_plan ->> 'batch_step_id', '')::uuid,
        start_at = (v_plan ->> 'start_at')::timestamptz,
        end_at = (v_plan ->> 'end_at')::timestamptz,
        priority = coalesce(nullif(p_doc ->> 'priority', '')::integer, reservation.priority),
        note = nullif(btrim(coalesce(p_doc ->> 'note', '')), ''),
        meta_json = (coalesce(reservation.meta_json, '{}'::jsonb) - 'batch_step_ids') || v_reservation_meta,
        updated_by = v_actor
    where reservation.tenant_id = v_tenant and reservation.id = v_reservation_id;
  end if;

  select jsonb_build_object(
    'ok', true,
    'command_receipt_id', v_receipt_id,
    'reservation', to_jsonb(reservation)
  ) into v_result
  from mes.equipment_reservation reservation
  where reservation.tenant_id = v_tenant and reservation.id = v_reservation_id;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'action', 'equipment_reservation_save',
    'action_group', 'equipment', 'action_kind', 'write',
    'target_type', 'equipment_reservation', 'target_id', v_reservation_id,
    'idempotency_key', v_request_key,
    'metadata', jsonb_build_object('command_receipt_id', v_receipt_id)
  ));
  return public._equipment_command_finish(v_tenant, v_receipt_id, v_result, 'equipment_reservation', v_reservation_id);
end;
$$;
comment on function public.equipment_reservation_save(jsonb) is '{"version":5}';

create or replace function public._equipment_reservation_transition(
  p_reservation_id uuid,
  p_doc jsonb,
  p_action text
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_request_key text;
  v_payload_hash text;
  v_begin jsonb;
  v_receipt_id uuid;
  v_expected_version bigint;
  v_reason text;
  v_reservation mes.equipment_reservation%rowtype;
  v_locked_equipment_id uuid;
  v_target_status mes.equipment_reservation_status;
  v_plan jsonb;
  v_result jsonb;
  v_action text;
  v_command text;
begin
  v_tenant := public._assert_tenant();
  v_actor := auth.uid();
  v_action := lower(p_action);
  v_command := 'equipment_reservation_' || v_action;
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_expected_version := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  if p_reservation_id is null or v_request_key is null or v_expected_version is null then
    raise exception 'EORT001: reservation, request key, and expected version are required';
  end if;

  v_payload_hash := md5(jsonb_build_object('reservation_id', p_reservation_id, 'action', v_action, 'doc', p_doc)::text);
  v_begin := public._equipment_command_begin(v_tenant, v_command, v_request_key, v_payload_hash);
  if coalesce((v_begin ->> 'replay')::boolean, false) then return v_begin -> 'result'; end if;
  v_receipt_id := (v_begin ->> 'receipt_id')::uuid;

  select reservation.* into v_reservation
  from mes.equipment_reservation reservation
  where reservation.tenant_id = v_tenant and reservation.id = p_reservation_id;
  if not found then raise exception 'EORT404: reservation not found'; end if;
  v_locked_equipment_id := v_reservation.equipment_id;
  perform public._equipment_operation_lock(array[v_locked_equipment_id]);
  select reservation.* into v_reservation
  from mes.equipment_reservation reservation
  where reservation.tenant_id = v_tenant and reservation.id = p_reservation_id
  for update;
  if v_reservation.equipment_id <> v_locked_equipment_id then
    raise exception 'EORT410: reservation equipment changed while acquiring operation locks; retry';
  end if;
  if v_reservation.row_version <> v_expected_version then raise exception 'EORT409: stale reservation row version'; end if;

  if v_action = 'reserve' and v_reservation.status = 'draft' then
    v_target_status := 'reserved';
  elsif v_action = 'confirm' and v_reservation.status = 'reserved' then
    v_target_status := 'confirmed';
  elsif v_action = 'cancel' and v_reservation.status in ('draft','reserved','confirmed') and v_reason is not null then
    v_target_status := 'cancelled';
  else
    raise exception 'EORT002: invalid reservation transition or missing cancellation reason';
  end if;

  if v_target_status in ('reserved','confirmed') then
    v_plan := public._equipment_reservation_plan(
      v_tenant,
      jsonb_build_object(
        'site_id', v_reservation.site_id,
        'equipment_id', v_reservation.equipment_id,
        'reservation_type', v_reservation.reservation_type,
        'batch_id', v_reservation.batch_id,
        'batch_step_id', v_reservation.batch_step_id,
        'start_at', v_reservation.start_at,
        'end_at', v_reservation.end_at
      ),
      p_reservation_id
    );
    if not coalesce((v_plan ->> 'can_save')::boolean, false) then
      raise exception 'EORT003: reservation transition validation failed: %', v_plan -> 'blockers';
    end if;
  end if;

  update mes.equipment_reservation reservation
  set status = v_target_status,
      cancelled_at = case when v_target_status = 'cancelled' then now() else null end,
      cancelled_by = case when v_target_status = 'cancelled' then v_actor else null end,
      cancel_reason = case when v_target_status = 'cancelled' then v_reason else null end,
      updated_by = v_actor
  where reservation.tenant_id = v_tenant and reservation.id = p_reservation_id;

  select jsonb_build_object(
    'ok', true,
    'command_receipt_id', v_receipt_id,
    'reservation', to_jsonb(reservation)
  ) into v_result
  from mes.equipment_reservation reservation
  where reservation.tenant_id = v_tenant and reservation.id = p_reservation_id;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'action', v_command,
    'action_group', 'equipment', 'action_kind', 'status_change',
    'target_type', 'equipment_reservation', 'target_id', p_reservation_id,
    'idempotency_key', v_request_key,
    'metadata', jsonb_build_object('command_receipt_id', v_receipt_id, 'status', v_target_status)
  ));
  return public._equipment_command_finish(v_tenant, v_receipt_id, v_result, 'equipment_reservation', p_reservation_id);
end;
$$;
comment on function public._equipment_reservation_transition(uuid, jsonb, text) is '{"version":3}';

create or replace function public.equipment_reservation_reserve(p_reservation_id uuid, p_doc jsonb)
returns jsonb language sql security definer
set search_path = public, mes, audit_internal, pg_temp
as $$ select public._equipment_reservation_transition(p_reservation_id, p_doc, 'reserve') $$;
comment on function public.equipment_reservation_reserve(uuid, jsonb) is '{"version":3}';

create or replace function public.equipment_reservation_confirm(p_reservation_id uuid, p_doc jsonb)
returns jsonb language sql security definer
set search_path = public, mes, audit_internal, pg_temp
as $$ select public._equipment_reservation_transition(p_reservation_id, p_doc, 'confirm') $$;
comment on function public.equipment_reservation_confirm(uuid, jsonb) is '{"version":3}';

create or replace function public.equipment_reservation_cancel(p_reservation_id uuid, p_doc jsonb)
returns jsonb language sql security definer
set search_path = public, mes, audit_internal, pg_temp
as $$ select public._equipment_reservation_transition(p_reservation_id, p_doc, 'cancel') $$;
comment on function public.equipment_reservation_cancel(uuid, jsonb) is '{"version":2}';

revoke all on function public._equipment_command_begin(uuid, text, text, text) from public, anon, authenticated;
revoke all on function public._equipment_command_finish(uuid, uuid, jsonb, text, uuid) from public, anon, authenticated;
revoke all on function public._equipment_operation_lock(uuid[]) from public, anon, authenticated;
revoke all on function public._equipment_master_blockers(uuid, uuid) from public, anon, authenticated;
revoke all on function public._equipment_reservation_plan(uuid, jsonb, uuid) from public, anon, authenticated;
revoke all on function public._equipment_reservation_transition(uuid, jsonb, text) from public, anon, authenticated;

revoke all on function public.equipment_master_save(jsonb) from public, anon;
revoke all on function public.equipment_master_legacy_review_preview(uuid) from public, anon;
revoke all on function public.equipment_master_legacy_review_resolve(uuid, jsonb) from public, anon;
revoke all on function public.equipment_master_transition_lifecycle(uuid, jsonb) from public, anon;
revoke all on function public.equipment_master_change_condition(uuid, jsonb) from public, anon;
revoke all on function public.equipment_master_archive_preview(uuid) from public, anon;
revoke all on function public.equipment_master_archive(uuid, jsonb) from public, anon;
revoke all on function public.equipment_reservation_preview(jsonb) from public, anon;
revoke all on function public.equipment_reservation_save(jsonb) from public, anon;
revoke all on function public.equipment_reservation_reserve(uuid, jsonb) from public, anon;
revoke all on function public.equipment_reservation_confirm(uuid, jsonb) from public, anon;
revoke all on function public.equipment_reservation_cancel(uuid, jsonb) from public, anon;

grant execute on function public._equipment_command_begin(uuid, text, text, text) to service_role;
grant execute on function public._equipment_command_finish(uuid, uuid, jsonb, text, uuid) to service_role;
grant execute on function public._equipment_operation_lock(uuid[]) to service_role;
grant execute on function public._equipment_master_blockers(uuid, uuid) to service_role;
grant execute on function public._equipment_reservation_plan(uuid, jsonb, uuid) to service_role;
grant execute on function public._equipment_reservation_transition(uuid, jsonb, text) to service_role;

grant execute on function public.equipment_master_save(jsonb) to authenticated, service_role;
grant execute on function public.equipment_master_legacy_review_preview(uuid) to authenticated, service_role;
grant execute on function public.equipment_master_legacy_review_resolve(uuid, jsonb) to authenticated, service_role;
grant execute on function public.equipment_master_transition_lifecycle(uuid, jsonb) to authenticated, service_role;
grant execute on function public.equipment_master_change_condition(uuid, jsonb) to authenticated, service_role;
grant execute on function public.equipment_master_archive_preview(uuid) to authenticated, service_role;
grant execute on function public.equipment_master_archive(uuid, jsonb) to authenticated, service_role;
grant execute on function public.equipment_reservation_preview(jsonb) to authenticated, service_role;
grant execute on function public.equipment_reservation_save(jsonb) to authenticated, service_role;
grant execute on function public.equipment_reservation_reserve(uuid, jsonb) to authenticated, service_role;
grant execute on function public.equipment_reservation_confirm(uuid, jsonb) to authenticated, service_role;
grant execute on function public.equipment_reservation_cancel(uuid, jsonb) to authenticated, service_role;
