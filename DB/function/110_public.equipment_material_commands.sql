create or replace function public._equipment_material_transfer_plan(
  p_tenant_id uuid,
  p_doc jsonb,
  p_lock boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_request_key text;
  v_lot_id uuid;
  v_source_site_id uuid;
  v_source_equipment_id uuid;
  v_destination_site_id uuid;
  v_destination_equipment_id uuid;
  v_uom_id uuid;
  v_qty numeric;
  v_movement_at timestamptz;
  v_reason text;
  v_notes text;
  v_material_id uuid;
  v_lot_uom_id uuid;
  v_lot_site_id uuid;
  v_lot_status text;
  v_source_availability jsonb;
  v_destination_availability jsonb;
  v_source_on_hand numeric;
  v_source_reserved numeric;
  v_source_available numeric;
  v_destination_on_hand numeric := 0;
  v_destination_total_ml numeric := 0;
  v_requested_ml numeric;
  v_capacity_value numeric;
  v_capacity_uom text;
  v_capacity_ml numeric;
  v_capacity_factor numeric;
  v_request_payload jsonb;
  v_request_payload_hash text;
  v_plan_payload jsonb;
  v_plan_hash text;
  v_blockers jsonb := '[]'::jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'EMT001: transfer document must be a JSON object';
  end if;

  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_lot_id := nullif(btrim(coalesce(p_doc ->> 'source_lot_id', '')), '')::uuid;
  v_source_site_id := nullif(btrim(coalesce(p_doc ->> 'source_site_id', '')), '')::uuid;
  v_source_equipment_id := nullif(btrim(coalesce(p_doc ->> 'source_equipment_id', '')), '')::uuid;
  v_destination_site_id := nullif(btrim(coalesce(p_doc ->> 'destination_site_id', '')), '')::uuid;
  v_destination_equipment_id := nullif(btrim(coalesce(p_doc ->> 'destination_equipment_id', '')), '')::uuid;
  v_uom_id := nullif(btrim(coalesce(p_doc ->> 'uom_id', '')), '')::uuid;
  v_qty := nullif(btrim(coalesce(p_doc ->> 'qty', '')), '')::numeric;
  v_movement_at := nullif(btrim(coalesce(p_doc ->> 'movement_at', '')), '')::timestamptz;
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  v_notes := nullif(btrim(coalesce(p_doc ->> 'notes', '')), '');

  if v_request_key is null
     or v_lot_id is null
     or v_source_site_id is null
     or v_source_equipment_id is null
     or v_destination_site_id is null
     or v_uom_id is null
     or v_qty is null
     or v_movement_at is null
     or v_reason is null then
    raise exception 'EMT002: request key, source position, destination site, quantity, UOM, movement time, and reason are required';
  end if;

  if v_qty <= 0 then
    raise exception 'EMT003: transfer quantity must be greater than zero';
  end if;

  if v_destination_site_id is distinct from v_source_site_id then
    raise exception 'EMT004: v1 equipment transfer must remain within one site';
  end if;

  if v_destination_equipment_id is not null
     and v_destination_equipment_id = v_source_equipment_id then
    raise exception 'EMT005: destination equipment must differ from source equipment';
  end if;

  select lot.material_id, lot.uom_id, lot.site_id, lot.status
    into v_material_id, v_lot_uom_id, v_lot_site_id, v_lot_status
  from public.lot lot
  where lot.tenant_id = p_tenant_id
    and lot.id = v_lot_id;

  if not found then
    raise exception 'EMT006: source lot not found';
  end if;

  if v_lot_status <> 'active'
     or v_lot_site_id is distinct from v_source_site_id
     or v_lot_uom_id is distinct from v_uom_id then
    raise exception 'EMT007: source lot status, site, or UOM does not match';
  end if;

  perform 1
  from public.mst_equipment equipment
  where equipment.tenant_id = p_tenant_id
    and equipment.id = v_source_equipment_id
    and equipment.site_id = v_source_site_id
    and equipment.is_active = true
    and equipment.equipment_status in ('available', 'in_use');
  if not found then
    raise exception 'EMT008: source equipment is not available at the source site';
  end if;

  if v_destination_equipment_id is not null then
    perform 1
    from public.mst_equipment equipment
    where equipment.tenant_id = p_tenant_id
      and equipment.id = v_destination_equipment_id
      and equipment.site_id = v_destination_site_id
      and equipment.is_active = true
      and equipment.equipment_status in ('available', 'in_use');
    if not found then
      raise exception 'EMT009: destination equipment is not available at the destination site';
    end if;
  end if;

  if p_lock then
    perform public._equipment_operation_lock(array[v_source_equipment_id, v_destination_equipment_id]);
    perform public._lock_lots(array[v_lot_id]);

    if v_destination_equipment_id is not null
       and v_destination_equipment_id::text < v_source_equipment_id::text then
      perform public._equipment_material_position_lock(
        p_tenant_id, v_lot_id, v_destination_site_id, v_destination_equipment_id, v_uom_id
      );
      perform public._equipment_material_position_lock(
        p_tenant_id, v_lot_id, v_source_site_id, v_source_equipment_id, v_uom_id
      );
    else
      perform public._equipment_material_position_lock(
        p_tenant_id, v_lot_id, v_source_site_id, v_source_equipment_id, v_uom_id
      );
      if v_destination_equipment_id is not null then
        perform public._equipment_material_position_lock(
          p_tenant_id, v_lot_id, v_destination_site_id, v_destination_equipment_id, v_uom_id
        );
      end if;
    end if;

    if v_destination_equipment_id is not null then
      perform pg_advisory_xact_lock(
        hashtext(p_tenant_id::text),
        hashtext('equipment-capacity:' || v_destination_equipment_id::text)
      );
    end if;
  end if;

  v_source_availability := public._equipment_material_position_availability(
    p_tenant_id, v_lot_id, v_source_site_id, v_source_equipment_id, v_uom_id
  );
  v_source_on_hand := (v_source_availability ->> 'on_hand_qty')::numeric;
  v_source_reserved := (v_source_availability ->> 'reserved_qty')::numeric;
  v_source_available := (v_source_availability ->> 'available_qty')::numeric;

  if v_source_on_hand < 0 or v_source_available < 0 then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
      'code', 'EMT010',
      'message', 'source position has an inventory/allocation integrity deficit'
    ));
  elsif v_qty > v_source_available then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
      'code', 'EMT011',
      'message', 'transfer quantity exceeds unreserved source availability'
    ));
  end if;

  if v_destination_equipment_id is not null then
    v_destination_availability := public._equipment_material_position_availability(
      p_tenant_id, v_lot_id, v_destination_site_id, v_destination_equipment_id, v_uom_id
    );
    v_destination_on_hand := (v_destination_availability ->> 'on_hand_qty')::numeric;

    if exists (
      select 1
      from public.inv_inventory inventory
      where inventory.tenant_id = p_tenant_id
        and inventory.site_id = v_destination_site_id
        and inventory.equipment_id = v_destination_equipment_id
        and inventory.qty > 0
        and inventory.lot_id <> v_lot_id
    ) then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'code', 'EMT012',
        'message', 'destination equipment contains a different active lot'
      ));
    end if;

    select coalesce(sum(inventory.qty * public._equipment_material_uom_to_ml(inventory.uom_id)), 0)
      into v_destination_total_ml
    from public.inv_inventory inventory
    where inventory.tenant_id = p_tenant_id
      and inventory.site_id = v_destination_site_id
      and inventory.equipment_id = v_destination_equipment_id
      and inventory.qty > 0;

    if exists (
      select 1
      from public.inv_inventory inventory
      where inventory.tenant_id = p_tenant_id
        and inventory.site_id = v_destination_site_id
        and inventory.equipment_id = v_destination_equipment_id
        and inventory.qty > 0
        and public._equipment_material_uom_to_ml(inventory.uom_id) is null
    ) then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'code', 'EMT013',
        'message', 'destination inventory UOM is not convertible to mL'
      ));
    end if;

    select
      coalesce(tank.max_work_volume, tank.capacity_volume),
      coalesce(tank.max_work_uom, tank.volume_uom)
      into v_capacity_value, v_capacity_uom
    from public.mst_equipment_tank tank
    where tank.equipment_id = v_destination_equipment_id;

    if not found then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'code', 'EMT019',
        'message', 'destination equipment is not configured as a tank'
      ));
    else
      select public._equipment_material_uom_to_ml(uom.id)
        into v_capacity_factor
      from public.mst_uom uom
      where uom.id::text = v_capacity_uom
         or lower(uom.code) = lower(v_capacity_uom)
      order by case when uom.tenant_id = p_tenant_id then 0 else 1 end
      limit 1;

      v_requested_ml := v_qty * public._equipment_material_uom_to_ml(v_uom_id);
      v_capacity_ml := v_capacity_value * v_capacity_factor;

      if v_requested_ml is null or v_capacity_ml is null then
        v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
          'code', 'EMT013',
          'message', 'destination capacity or transfer UOM is not convertible to mL'
        ));
      elsif v_destination_total_ml + v_requested_ml > v_capacity_ml then
        v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
          'code', 'EMT014',
          'message', 'destination working capacity would be exceeded'
        ));
      end if;
    end if;

    if exists (
      select 1
      from mes.equipment_reservation reservation
      where reservation.tenant_id = p_tenant_id
        and reservation.equipment_id = v_destination_equipment_id
        and reservation.exclusive_use = true
        and reservation.status in ('reserved', 'confirmed', 'in_progress')
        and reservation.start_at <= v_movement_at
        and reservation.end_at > v_movement_at
    ) then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'code', 'EMT020',
        'message', 'destination tank has a conflicting exclusive reservation'
      ));
    end if;
  end if;

  v_request_payload := jsonb_strip_nulls(jsonb_build_object(
    'source_lot_id', v_lot_id,
    'source_site_id', v_source_site_id,
    'source_equipment_id', v_source_equipment_id,
    'destination_site_id', v_destination_site_id,
    'destination_equipment_id', v_destination_equipment_id,
    'qty', round(v_qty, 6),
    'uom_id', v_uom_id,
    'movement_at', v_movement_at,
    'reason', v_reason,
    'notes', v_notes
  ));
  v_request_payload_hash := md5(v_request_payload::text);

  v_plan_payload := jsonb_build_object(
    'request_payload_hash', v_request_payload_hash,
    'source_on_hand_qty', round(v_source_on_hand, 6),
    'source_reserved_qty', round(v_source_reserved, 6),
    'source_available_qty', round(v_source_available, 6),
    'destination_on_hand_qty', round(v_destination_on_hand, 6),
    'destination_total_ml', round(v_destination_total_ml, 6),
    'destination_capacity_ml', case when v_capacity_ml is null then null else round(v_capacity_ml, 6) end,
    'blockers', v_blockers
  );
  v_plan_hash := md5(v_plan_payload::text);

  return jsonb_build_object(
    'can_post', jsonb_array_length(v_blockers) = 0,
    'plan_hash', v_plan_hash,
    'request_payload_hash', v_request_payload_hash,
    'normalized_request', v_request_payload,
    'source', jsonb_build_object(
      'lot_id', v_lot_id,
      'material_id', v_material_id,
      'site_id', v_source_site_id,
      'equipment_id', v_source_equipment_id,
      'uom_id', v_uom_id,
      'on_hand_qty', round(v_source_on_hand, 6),
      'reserved_qty', round(v_source_reserved, 6),
      'available_qty', round(v_source_available, 6),
      'after_qty', round(v_source_on_hand - v_qty, 6)
    ),
    'destination', jsonb_build_object(
      'site_id', v_destination_site_id,
      'equipment_id', v_destination_equipment_id,
      'on_hand_qty', round(v_destination_on_hand, 6),
      'after_qty', round(v_destination_on_hand + v_qty, 6),
      'total_ml', round(v_destination_total_ml, 6),
      'after_total_ml', case when v_requested_ml is null then null else round(v_destination_total_ml + v_requested_ml, 6) end,
      'capacity_ml', case when v_capacity_ml is null then null else round(v_capacity_ml, 6) end
    ),
    'blockers', v_blockers
  );
end;
$$;
comment on function public._equipment_material_transfer_plan(uuid, jsonb, boolean) is '{"version":3}';

create or replace function public.equipment_material_allocation_save(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_request_key text;
  v_kind text;
  v_lot_id uuid;
  v_site_id uuid;
  v_equipment_id uuid;
  v_uom_id uuid;
  v_qty numeric;
  v_target_batch_id uuid;
  v_target_step_id uuid;
  v_target_plan_id uuid;
  v_expires_at timestamptz;
  v_notes text;
  v_payload jsonb;
  v_payload_hash text;
  v_existing mes.equipment_material_allocation%rowtype;
  v_result mes.equipment_material_allocation%rowtype;
  v_availability jsonb;
  v_producing_batch_id uuid;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'EMA001: allocation document must be a JSON object';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_kind := lower(nullif(btrim(coalesce(p_doc ->> 'allocation_kind', '')), ''));
  v_lot_id := nullif(btrim(coalesce(p_doc ->> 'source_lot_id', '')), '')::uuid;
  v_site_id := nullif(btrim(coalesce(p_doc ->> 'source_site_id', '')), '')::uuid;
  v_equipment_id := nullif(btrim(coalesce(p_doc ->> 'source_equipment_id', '')), '')::uuid;
  v_uom_id := nullif(btrim(coalesce(p_doc ->> 'uom_id', '')), '')::uuid;
  v_qty := nullif(btrim(coalesce(p_doc ->> 'qty', '')), '')::numeric;
  v_target_batch_id := nullif(btrim(coalesce(p_doc ->> 'target_batch_id', '')), '')::uuid;
  v_target_step_id := nullif(btrim(coalesce(p_doc ->> 'target_batch_step_id', '')), '')::uuid;
  v_target_plan_id := nullif(btrim(coalesce(p_doc ->> 'target_material_plan_id', '')), '')::uuid;
  v_expires_at := nullif(btrim(coalesce(p_doc ->> 'expires_at', '')), '')::timestamptz;
  v_notes := nullif(btrim(coalesce(p_doc ->> 'notes', '')), '');

  if v_request_key is null
     or v_kind not in ('next_step', 'cross_batch')
     or v_lot_id is null
     or v_site_id is null
     or v_equipment_id is null
     or v_uom_id is null
     or v_qty is null
     or v_target_batch_id is null then
    raise exception 'EMA002: request, kind, source position, quantity, UOM, and target batch are required';
  end if;

  if v_qty <= 0 then
    raise exception 'EMA003: allocation quantity must be greater than zero';
  end if;

  if v_kind = 'next_step' and v_target_step_id is null then
    raise exception 'EMA004: next-step allocation requires a target step';
  end if;

  if v_expires_at is not null and v_expires_at <= now() then
    raise exception 'EMA005: allocation expiry must be in the future';
  end if;

  v_payload := jsonb_strip_nulls(jsonb_build_object(
    'allocation_kind', v_kind,
    'source_lot_id', v_lot_id,
    'source_site_id', v_site_id,
    'source_equipment_id', v_equipment_id,
    'uom_id', v_uom_id,
    'allocated_qty', round(v_qty, 6),
    'target_batch_id', v_target_batch_id,
    'target_batch_step_id', v_target_step_id,
    'target_material_plan_id', v_target_plan_id,
    'expires_at', v_expires_at,
    'notes', v_notes
  ));
  v_payload_hash := md5(v_payload::text);

  select allocation.*
    into v_existing
  from mes.equipment_material_allocation allocation
  where allocation.tenant_id = v_tenant
    and allocation.request_key = v_request_key;

  if found then
    if v_existing.request_payload_hash <> v_payload_hash then
      raise exception 'EMA006: request key was already used with a different allocation payload';
    end if;
    return jsonb_build_object(
      'allocation', to_jsonb(v_existing),
      'reused_existing_request', true,
      'availability', public._equipment_material_position_availability(
        v_tenant, v_existing.source_lot_id, v_existing.source_site_id,
        v_existing.source_equipment_id, v_existing.uom_id
      )
    );
  end if;

  select lot.batch_id
    into v_producing_batch_id
  from public.lot lot
  join public.mst_equipment equipment
    on equipment.tenant_id = lot.tenant_id
   and equipment.id = v_equipment_id
   and equipment.site_id = v_site_id
   and equipment.is_active = true
   and equipment.equipment_status in ('available', 'in_use')
  where lot.tenant_id = v_tenant
    and lot.id = v_lot_id
    and lot.site_id = v_site_id
    and lot.uom_id = v_uom_id
    and lot.status = 'active';

  if not found then
    raise exception 'EMA007: source lot/equipment position is invalid';
  end if;

  perform public._assert_live_batch_for_write(v_target_batch_id);

  if v_target_step_id is not null then
    perform 1
    from mes.batch_step step
    where step.tenant_id = v_tenant
      and step.id = v_target_step_id
      and step.batch_id = v_target_batch_id;
    if not found then
      raise exception 'EMA009: target step does not belong to target batch';
    end if;
  end if;

  if v_target_plan_id is not null then
    perform 1
    from mes.batch_material_plan plan
    where plan.tenant_id = v_tenant
      and plan.id = v_target_plan_id
      and plan.batch_id = v_target_batch_id
      and plan.batch_step_id = v_target_step_id;
    if not found then
      raise exception 'EMA010: target material plan does not belong to target step';
    end if;
  end if;

  if v_kind = 'cross_batch' and v_producing_batch_id = v_target_batch_id then
    raise exception 'EMA011: cross-batch allocation target must differ from the producing batch';
  end if;

  perform public._equipment_operation_lock(array[v_equipment_id]);
  perform public._lock_lots(array[v_lot_id]);
  perform public._equipment_material_position_lock(v_tenant, v_lot_id, v_site_id, v_equipment_id, v_uom_id);
  v_availability := public._equipment_material_position_availability(
    v_tenant, v_lot_id, v_site_id, v_equipment_id, v_uom_id
  );

  if (v_availability ->> 'integrity_ok')::boolean <> true then
    raise exception 'EMA012: source position has an inventory/allocation integrity deficit';
  end if;
  if v_qty > (v_availability ->> 'available_qty')::numeric then
    raise exception 'EMA013: allocation quantity exceeds unreserved available quantity';
  end if;

  insert into mes.equipment_material_allocation (
    tenant_id, allocation_code, request_key, request_payload_hash, allocation_kind,
    source_lot_id, source_site_id, source_equipment_id, uom_id, allocated_qty,
    target_batch_id, target_batch_step_id, target_material_plan_id,
    expires_at, notes, meta, created_by, updated_by
  ) values (
    v_tenant,
    'EMA-' || upper(substr(md5(v_tenant::text || ':' || v_request_key), 1, 20)),
    v_request_key,
    v_payload_hash,
    v_kind,
    v_lot_id,
    v_site_id,
    v_equipment_id,
    v_uom_id,
    round(v_qty, 6),
    v_target_batch_id,
    v_target_step_id,
    v_target_plan_id,
    v_expires_at,
    v_notes,
    jsonb_build_object('schema_code', 'equipment_material_allocation_v1'),
    v_actor,
    v_actor
  )
  returning * into v_result;

  return jsonb_build_object(
    'allocation', to_jsonb(v_result),
    'reused_existing_request', false,
    'availability', public._equipment_material_position_availability(
      v_tenant, v_lot_id, v_site_id, v_equipment_id, v_uom_id
    )
  );
exception
  when unique_violation then
    select allocation.*
      into v_existing
    from mes.equipment_material_allocation allocation
    where allocation.tenant_id = v_tenant
      and allocation.request_key = v_request_key;
    if found and v_existing.request_payload_hash = v_payload_hash then
      return jsonb_build_object(
        'allocation', to_jsonb(v_existing),
        'reused_existing_request', true,
        'availability', public._equipment_material_position_availability(
          v_tenant, v_existing.source_lot_id, v_existing.source_site_id,
          v_existing.source_equipment_id, v_existing.uom_id
        )
      );
    end if;
    raise;
end;
$$;
comment on function public.equipment_material_allocation_save(jsonb) is '{"version":3}';

create or replace function public.equipment_material_allocation_release(
  p_allocation_id uuid,
  p_doc jsonb default '{}'::jsonb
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
  v_action text;
  v_reason text;
  v_allocation mes.equipment_material_allocation%rowtype;
begin
  if p_allocation_id is null then
    raise exception 'EMA014: allocation id is required';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_action := lower(coalesce(nullif(btrim(coalesce(p_doc ->> 'action', '')), ''), 'released'));
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');

  if v_request_key is null or v_action not in ('released', 'cancelled') or v_reason is null then
    raise exception 'EMA015: request key, released/cancelled action, and reason are required';
  end if;

  select allocation.*
    into v_allocation
  from mes.equipment_material_allocation allocation
  where allocation.tenant_id = v_tenant
    and allocation.meta ->> 'terminal_request_key' = v_request_key
  order by allocation.updated_at desc
  limit 1;

  if found then
    if v_allocation.id = p_allocation_id
       and v_allocation.status = v_action
       and v_allocation.meta ->> 'terminal_reason' = v_reason then
      return jsonb_build_object('allocation', to_jsonb(v_allocation), 'reused_existing_request', true);
    end if;
    raise exception 'EMA018: request key was already used with a different allocation release payload';
  end if;

  select allocation.*
    into v_allocation
  from mes.equipment_material_allocation allocation
  where allocation.tenant_id = v_tenant
    and allocation.id = p_allocation_id;

  if not found then
    raise exception 'EMA016: allocation not found';
  end if;

  perform public._equipment_operation_lock(array[v_allocation.source_equipment_id]);
  perform public._lock_lots(array[v_allocation.source_lot_id]);
  perform public._equipment_material_position_lock_only(
    v_tenant,
    v_allocation.source_lot_id,
    v_allocation.source_site_id,
    v_allocation.source_equipment_id,
    v_allocation.uom_id
  );

  select allocation.*
    into v_allocation
  from mes.equipment_material_allocation allocation
  where allocation.tenant_id = v_tenant
    and allocation.id = p_allocation_id
  for update;

  if not found then
    raise exception 'EMA016: allocation not found';
  end if;

  if v_allocation.status <> 'active' then
    if v_allocation.meta ->> 'terminal_request_key' = v_request_key then
      return jsonb_build_object('allocation', to_jsonb(v_allocation), 'reused_existing_request', true);
    end if;
    raise exception 'EMA017: allocation is already terminal';
  end if;

  update mes.equipment_material_allocation allocation
     set status = v_action,
         released_at = case when v_action = 'released' then now() else null end,
         cancelled_at = case when v_action = 'cancelled' then now() else null end,
         notes = coalesce(v_reason, allocation.notes),
         meta = allocation.meta || jsonb_build_object(
           'terminal_request_key', v_request_key,
           'terminal_reason', v_reason
         ),
         updated_by = v_actor,
         updated_at = now()
   where allocation.tenant_id = v_tenant
     and allocation.id = p_allocation_id
  returning * into v_allocation;

  return jsonb_build_object('allocation', to_jsonb(v_allocation), 'reused_existing_request', false);
exception
  when unique_violation then
    select allocation.*
      into v_allocation
    from mes.equipment_material_allocation allocation
    where allocation.tenant_id = v_tenant
      and allocation.meta ->> 'terminal_request_key' = v_request_key
    limit 1;
    if found
       and v_allocation.id = p_allocation_id
       and v_allocation.status = v_action
       and v_allocation.meta ->> 'terminal_reason' = v_reason then
      return jsonb_build_object('allocation', to_jsonb(v_allocation), 'reused_existing_request', true);
    end if;
    raise exception 'EMA018: request key was already used with a different allocation release payload';
end;
$$;
comment on function public.equipment_material_allocation_release(uuid, jsonb) is '{"version":4}';

create or replace function public.equipment_material_transfer_preview(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
begin
  v_tenant := public._assert_tenant_admin();
  return public._equipment_material_transfer_plan(v_tenant, p_doc, false);
end;
$$;
comment on function public.equipment_material_transfer_preview(jsonb) is '{"version":2}';

create or replace function public.equipment_material_transfer_post(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_request_key text;
  v_expected_plan_hash text;
  v_plan jsonb;
  v_request_hash text;
  v_doc_no text;
  v_existing_id uuid;
  v_existing_hash text;
  v_lot_id uuid;
  v_source_site_id uuid;
  v_source_equipment_id uuid;
  v_destination_site_id uuid;
  v_destination_equipment_id uuid;
  v_uom_id uuid;
  v_qty numeric;
  v_movement_at timestamptz;
  v_reason text;
  v_notes text;
  v_material_id uuid;
  v_batch_id uuid;
  v_movement_id uuid;
  v_line_id uuid;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_expected_plan_hash := nullif(btrim(coalesce(p_doc ->> 'expected_plan_hash', '')), '');

  if v_request_key is null or v_expected_plan_hash is null then
    raise exception 'EMT015: request key and expected plan hash are required';
  end if;

  v_doc_no := 'EMT-' || upper(substr(md5(v_tenant::text || ':' || v_request_key), 1, 24));

  select movement.id, movement.meta ->> 'request_payload_hash'
    into v_existing_id, v_existing_hash
  from public.inv_movements movement
  where movement.tenant_id = v_tenant
    and movement.doc_no = v_doc_no;

  if v_existing_id is not null then
    v_plan := public._equipment_material_transfer_plan(v_tenant, p_doc, false);
    if v_existing_hash is distinct from v_plan ->> 'request_payload_hash' then
      raise exception 'EMT016: request key was already used with a different transfer payload';
    end if;
    return jsonb_build_object(
      'movement_id', v_existing_id,
      'doc_no', v_doc_no,
      'reused_existing_request', true
    );
  end if;

  v_plan := public._equipment_material_transfer_plan(v_tenant, p_doc, true);
  if (v_plan ->> 'can_post')::boolean <> true then
    raise exception 'EMT017: transfer preview contains blockers: %', v_plan -> 'blockers';
  end if;
  if v_plan ->> 'plan_hash' <> v_expected_plan_hash then
    raise exception 'EMT018: transfer preview is stale';
  end if;

  v_request_hash := v_plan ->> 'request_payload_hash';
  v_lot_id := (v_plan -> 'source' ->> 'lot_id')::uuid;
  v_source_site_id := (v_plan -> 'source' ->> 'site_id')::uuid;
  v_source_equipment_id := (v_plan -> 'source' ->> 'equipment_id')::uuid;
  v_destination_site_id := (v_plan -> 'destination' ->> 'site_id')::uuid;
  v_destination_equipment_id := nullif(v_plan -> 'destination' ->> 'equipment_id', '')::uuid;
  v_uom_id := (v_plan -> 'source' ->> 'uom_id')::uuid;
  v_qty := nullif(btrim(coalesce(p_doc ->> 'qty', '')), '')::numeric;
  v_movement_at := coalesce(nullif(btrim(coalesce(p_doc ->> 'movement_at', '')), '')::timestamptz, now());
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  v_notes := nullif(btrim(coalesce(p_doc ->> 'notes', '')), '');

  perform public._assert_equipment_material_decrease(
    v_tenant, v_lot_id, v_source_site_id, v_source_equipment_id, v_uom_id, v_qty,
    null, null, null, null
  );

  select lot.material_id, lot.batch_id
    into v_material_id, v_batch_id
  from public.lot lot
  where lot.tenant_id = v_tenant
    and lot.id = v_lot_id;

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at,
    src_site_id, dest_site_id, reason, meta, notes, created_by
  ) values (
    v_tenant, v_doc_no, 'transfer', 'posted', v_movement_at,
    v_source_site_id, v_destination_site_id, v_reason,
    jsonb_strip_nulls(jsonb_build_object(
      'schema_code', 'equipment_material_movement_v1',
      'intent', case when v_destination_equipment_id is null then 'move_to_site_stock' else 'tank_transfer' end,
      'request_key', v_request_key,
      'request_payload_hash', v_request_hash,
      'source', 'equipment_material_transfer_post'
    )),
    v_notes,
    v_actor
  )
  returning id into v_movement_id;

  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no, material_id, batch_id, lot_id,
    src_equipment_id, dst_equipment_id, qty, uom_id, notes, meta
  ) values (
    v_tenant, v_movement_id, 1, v_material_id, v_batch_id, v_lot_id,
    v_source_equipment_id, v_destination_equipment_id, v_qty, v_uom_id, v_notes,
    jsonb_strip_nulls(jsonb_build_object(
      'schema_code', 'equipment_material_movement_line_v1',
      'allocation_effect', 'none',
      'source_equipment_id', v_source_equipment_id,
      'destination_equipment_id', v_destination_equipment_id
    ))
  )
  returning id into v_line_id;

  insert into public.lot_edge (
    tenant_id, movement_id, movement_line_id, edge_type,
    from_lot_id, to_lot_id, qty, uom_id, meta
  ) values (
    v_tenant, v_movement_id, v_line_id, 'MOVE'::public.lot_edge_type,
    v_lot_id, v_lot_id, v_qty, v_uom_id,
    jsonb_build_object('source', 'equipment_material_transfer_post')
  );

  perform public._raw_material_refresh_projection_locked(v_tenant, v_lot_id);

  return jsonb_build_object(
    'movement_id', v_movement_id,
    'doc_no', v_doc_no,
    'reused_existing_request', false,
    'source', public._equipment_material_position_availability(
      v_tenant, v_lot_id, v_source_site_id, v_source_equipment_id, v_uom_id
    ),
    'destination', case
      when v_destination_equipment_id is null then null
      else public._equipment_material_position_availability(
        v_tenant, v_lot_id, v_destination_site_id, v_destination_equipment_id, v_uom_id
      )
    end
  );
exception
  when unique_violation then
    select movement.id, movement.meta ->> 'request_payload_hash'
      into v_existing_id, v_existing_hash
    from public.inv_movements movement
    where movement.tenant_id = v_tenant
      and movement.doc_no = v_doc_no;
    if v_existing_id is not null and v_existing_hash = v_request_hash then
      return jsonb_build_object(
        'movement_id', v_existing_id,
        'doc_no', v_doc_no,
        'reused_existing_request', true
      );
    end if;
    raise;
end;
$$;
comment on function public.equipment_material_transfer_post(jsonb) is '{"version":3}';

create or replace function public.equipment_material_movement_reverse(
  p_movement_id uuid,
  p_doc jsonb default '{}'::jsonb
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
  v_expected_plan_hash text;
  v_reason text;
  v_target record;
  v_destination_available numeric;
  v_return_total_ml numeric := 0;
  v_return_qty_ml numeric;
  v_return_capacity_value numeric;
  v_return_capacity_uom text;
  v_return_capacity_factor numeric;
  v_return_capacity_ml numeric;
  v_blockers jsonb := '[]'::jsonb;
  v_plan_hash text;
  v_doc_no text;
  v_request_hash text;
  v_existing_id uuid;
  v_existing_hash text;
  v_reversal_id uuid;
  v_reversal_line_id uuid;
begin
  if p_movement_id is null then
    raise exception 'EMR001: target movement id is required';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_expected_plan_hash := nullif(btrim(coalesce(p_doc ->> 'expected_plan_hash', '')), '');
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');

  if v_expected_plan_hash is not null and v_request_key is not null and v_reason is not null then
    v_request_hash := md5(jsonb_build_object(
      'target_movement_id', p_movement_id,
      'reason', v_reason
    )::text);
    v_doc_no := 'EMR-' || upper(substr(md5(v_tenant::text || ':' || v_request_key), 1, 24));

    select movement.id, movement.meta ->> 'request_payload_hash'
      into v_existing_id, v_existing_hash
    from public.inv_movements movement
    where movement.tenant_id = v_tenant
      and movement.doc_no = v_doc_no;

    if found then
      if v_existing_hash is distinct from v_request_hash then
        raise exception 'EMR007: request key was already used with a different reversal payload';
      end if;
      return jsonb_build_object('movement_id', v_existing_id, 'doc_no', v_doc_no, 'reused_existing_request', true);
    end if;
  end if;

  select
    movement.id,
    movement.doc_no,
    movement.status,
    movement.movement_at,
    movement.src_site_id,
    movement.dest_site_id,
    movement.meta,
    line.id as line_id,
    line.material_id,
    line.batch_id,
    line.lot_id,
    line.src_equipment_id,
    line.dst_equipment_id,
    line.qty,
    line.uom_id
    into v_target
  from public.inv_movements movement
  join public.inv_movement_lines line
    on line.tenant_id = movement.tenant_id
   and line.movement_id = movement.id
   and line.line_no = 1
  where movement.tenant_id = v_tenant
    and movement.id = p_movement_id
  for update of movement, line;

  if not found
     or v_target.meta ->> 'schema_code' <> 'equipment_material_movement_v1'
     or v_target.status <> 'posted' then
    raise exception 'EMR002: reversible equipment movement not found';
  end if;

  if nullif(v_target.meta ->> 'reversed_by_movement_id', '') is not null then
    raise exception 'EMR003: target movement is already reversed';
  end if;

  perform public._equipment_operation_lock(array[v_target.src_equipment_id, v_target.dst_equipment_id]);
  perform public._lock_lots(array[v_target.lot_id]);

  if v_target.dst_equipment_id is not null then
    perform public._equipment_material_position_lock(
      v_tenant, v_target.lot_id, v_target.dest_site_id, v_target.dst_equipment_id, v_target.uom_id
    );
    v_destination_available := (
      public._equipment_material_position_availability(
        v_tenant, v_target.lot_id, v_target.dest_site_id, v_target.dst_equipment_id, v_target.uom_id
      ) ->> 'available_qty'
    )::numeric;
  else
    select coalesce(inventory.qty, 0)
      into v_destination_available
    from public.inv_inventory inventory
    where inventory.tenant_id = v_tenant
      and inventory.site_id = v_target.dest_site_id
      and inventory.equipment_id is null
      and inventory.lot_id = v_target.lot_id
      and inventory.uom_id = v_target.uom_id
    for update;
    v_destination_available := coalesce(v_destination_available, 0);
  end if;

  if v_destination_available < v_target.qty then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
      'code', 'EMR004',
      'message', 'destination stock is insufficient'
    ));
  end if;

  if v_target.src_equipment_id is not null then
    perform pg_advisory_xact_lock(
      hashtext(v_tenant::text),
      hashtext('equipment-capacity:' || v_target.src_equipment_id::text)
    );

    perform 1
    from public.mst_equipment equipment
    where equipment.tenant_id = v_tenant
      and equipment.id = v_target.src_equipment_id
      and equipment.site_id = v_target.src_site_id
      and equipment.is_active = true
      and equipment.equipment_status in ('available', 'in_use')
    for share;
    if not found then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'code', 'EMR013',
        'message', 'original source equipment is not active and available or in use'
      ));
    end if;

    if exists (
      select 1
      from public.inv_inventory inventory
      where inventory.tenant_id = v_tenant
        and inventory.site_id = v_target.src_site_id
        and inventory.equipment_id = v_target.src_equipment_id
        and inventory.qty > 0
        and inventory.lot_id <> v_target.lot_id
    ) then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'code', 'EMR008',
        'message', 'original source equipment now contains a different lot'
      ));
    end if;

    select coalesce(sum(inventory.qty * public._equipment_material_uom_to_ml(inventory.uom_id)), 0)
      into v_return_total_ml
    from public.inv_inventory inventory
    where inventory.tenant_id = v_tenant
      and inventory.site_id = v_target.src_site_id
      and inventory.equipment_id = v_target.src_equipment_id
      and inventory.qty > 0;

    if exists (
      select 1
      from public.inv_inventory inventory
      where inventory.tenant_id = v_tenant
        and inventory.site_id = v_target.src_site_id
        and inventory.equipment_id = v_target.src_equipment_id
        and inventory.qty > 0
        and public._equipment_material_uom_to_ml(inventory.uom_id) is null
    ) then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'code', 'EMR009',
        'message', 'original source equipment contains a UOM that is not convertible to mL'
      ));
    end if;

    select
      coalesce(tank.max_work_volume, tank.capacity_volume),
      coalesce(tank.max_work_uom, tank.volume_uom)
      into v_return_capacity_value, v_return_capacity_uom
    from public.mst_equipment_tank tank
    where tank.equipment_id = v_target.src_equipment_id;

    if not found then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'code', 'EMR014',
        'message', 'original source equipment is no longer configured as a tank'
      ));
    else
      select public._equipment_material_uom_to_ml(uom.id)
        into v_return_capacity_factor
      from public.mst_uom uom
      where uom.id::text = v_return_capacity_uom
         or lower(uom.code) = lower(v_return_capacity_uom)
      order by case when uom.tenant_id = v_tenant then 0 else 1 end
      limit 1;

      v_return_qty_ml := v_target.qty * public._equipment_material_uom_to_ml(v_target.uom_id);
      v_return_capacity_ml := v_return_capacity_value * v_return_capacity_factor;
      if v_return_qty_ml is null or v_return_capacity_ml is null then
        v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
          'code', 'EMR010',
          'message', 'return quantity or tank capacity UOM is not convertible to mL'
        ));
      elsif v_return_total_ml + v_return_qty_ml > v_return_capacity_ml then
        v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
          'code', 'EMR011',
          'message', 'reversal would exceed the original source tank working capacity'
        ));
      end if;
    end if;

    if exists (
      select 1
      from mes.equipment_reservation reservation
      where reservation.tenant_id = v_tenant
        and reservation.equipment_id = v_target.src_equipment_id
        and reservation.exclusive_use = true
        and reservation.status in ('reserved', 'confirmed', 'in_progress')
        and reservation.start_at <= now()
        and reservation.end_at > now()
        and reservation.batch_id is distinct from v_target.batch_id
    ) then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'code', 'EMR015',
        'message', 'original source tank has a conflicting exclusive reservation'
      ));
    end if;
  end if;

  v_plan_hash := md5(jsonb_build_object(
    'target_movement_id', p_movement_id,
    'target_status', v_target.status,
    'destination_available_qty', round(v_destination_available, 6),
    'reverse_qty', round(v_target.qty, 6),
    'return_total_ml', round(v_return_total_ml, 6),
    'return_capacity_ml', case when v_return_capacity_ml is null then null else round(v_return_capacity_ml, 6) end,
    'blockers', v_blockers
  )::text);

  if v_expected_plan_hash is null then
    return jsonb_build_object(
      'can_reverse', jsonb_array_length(v_blockers) = 0,
      'plan_hash', v_plan_hash,
      'target_movement_id', p_movement_id,
      'destination_available_qty', round(v_destination_available, 6),
      'reverse_qty', round(v_target.qty, 6),
      'blockers', v_blockers
    );
  end if;

  if v_request_key is null or v_reason is null then
    raise exception 'EMR005: request key and reason are required to execute reversal';
  end if;
  if v_expected_plan_hash <> v_plan_hash then
    raise exception 'EMR006: reversal preview is stale';
  end if;
  if jsonb_array_length(v_blockers) > 0 then
    raise exception 'EMR012: reversal preview contains blockers: %', v_blockers;
  end if;

  v_request_hash := md5(jsonb_build_object(
    'target_movement_id', p_movement_id,
    'reason', v_reason
  )::text);
  v_doc_no := 'EMR-' || upper(substr(md5(v_tenant::text || ':' || v_request_key), 1, 24));

  select movement.id, movement.meta ->> 'request_payload_hash'
    into v_existing_id, v_existing_hash
  from public.inv_movements movement
  where movement.tenant_id = v_tenant
    and movement.doc_no = v_doc_no;
  if found then
    if v_existing_hash is distinct from v_request_hash then
      raise exception 'EMR007: request key was already used with a different reversal payload';
    end if;
    return jsonb_build_object('movement_id', v_existing_id, 'doc_no', v_doc_no, 'reused_existing_request', true);
  end if;

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at,
    src_site_id, dest_site_id, reason, meta, notes, created_by
  ) values (
    v_tenant, v_doc_no, 'transfer', 'posted', now(),
    v_target.dest_site_id, v_target.src_site_id, v_reason,
    jsonb_build_object(
      'schema_code', 'equipment_material_movement_v1',
      'intent', 'reversal',
      'request_key', v_request_key,
      'request_payload_hash', v_request_hash,
      'source', 'equipment_material_movement_reverse',
      'reversal_of_movement_id', p_movement_id
    ),
    v_reason,
    v_actor
  ) returning id into v_reversal_id;

  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no, material_id, batch_id, lot_id,
    src_equipment_id, dst_equipment_id, qty, uom_id, notes, meta
  ) values (
    v_tenant, v_reversal_id, 1, v_target.material_id, v_target.batch_id, v_target.lot_id,
    v_target.dst_equipment_id, v_target.src_equipment_id, v_target.qty, v_target.uom_id, v_reason,
    jsonb_build_object(
      'schema_code', 'equipment_material_movement_line_v1',
      'allocation_effect', 'none',
      'reversal_of_movement_line_id', v_target.line_id
    )
  ) returning id into v_reversal_line_id;

  insert into public.lot_edge (
    tenant_id, movement_id, movement_line_id, edge_type,
    from_lot_id, to_lot_id, qty, uom_id, meta
  ) values (
    v_tenant, v_reversal_id, v_reversal_line_id, 'MOVE'::public.lot_edge_type,
    v_target.lot_id, v_target.lot_id, v_target.qty, v_target.uom_id,
    jsonb_build_object('source', 'equipment_material_movement_reverse', 'reversal_of_movement_id', p_movement_id)
  );

  update public.inv_movements movement
     set meta = movement.meta || jsonb_build_object('reversed_by_movement_id', v_reversal_id)
   where movement.tenant_id = v_tenant
     and movement.id = p_movement_id;

  perform public._raw_material_refresh_projection_locked(v_tenant, v_target.lot_id);

  return jsonb_build_object(
    'movement_id', v_reversal_id,
    'doc_no', v_doc_no,
    'reused_existing_request', false
  );
end;
$$;
comment on function public.equipment_material_movement_reverse(uuid, jsonb) is '{"version":4}';

revoke execute on function public._equipment_material_transfer_plan(uuid, jsonb, boolean) from public, anon, authenticated;
grant execute on function public._equipment_material_transfer_plan(uuid, jsonb, boolean) to service_role;

revoke execute on function public.equipment_material_allocation_save(jsonb) from public, anon;
revoke execute on function public.equipment_material_allocation_release(uuid, jsonb) from public, anon;
revoke execute on function public.equipment_material_transfer_preview(jsonb) from public, anon;
revoke execute on function public.equipment_material_transfer_post(jsonb) from public, anon;
revoke execute on function public.equipment_material_movement_reverse(uuid, jsonb) from public, anon;

grant execute on function public.equipment_material_allocation_save(jsonb) to authenticated, service_role;
grant execute on function public.equipment_material_allocation_release(uuid, jsonb) to authenticated, service_role;
grant execute on function public.equipment_material_transfer_preview(jsonb) to authenticated, service_role;
grant execute on function public.equipment_material_transfer_post(jsonb) to authenticated, service_role;
grant execute on function public.equipment_material_movement_reverse(uuid, jsonb) to authenticated, service_role;
