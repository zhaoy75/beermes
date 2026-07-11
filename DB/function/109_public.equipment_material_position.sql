create or replace function public._equipment_material_position_lock_only(
  p_tenant_id uuid,
  p_lot_id uuid,
  p_site_id uuid,
  p_equipment_id uuid,
  p_uom_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
begin
  if p_tenant_id is null
     or p_lot_id is null
     or p_site_id is null
     or p_equipment_id is null
     or p_uom_id is null then
    raise exception 'EMP001: complete equipment position is required';
  end if;

  perform public._equipment_operation_lock(array[p_equipment_id]);
  perform 1
  from public.mst_equipment equipment
  where equipment.tenant_id = p_tenant_id
    and equipment.id = p_equipment_id
    and equipment.site_id = p_site_id;
  if not found then
    raise exception 'EMP015: equipment position does not belong to the requested tenant and site';
  end if;

  perform pg_advisory_xact_lock(
    hashtext(p_tenant_id::text || ':' || p_lot_id::text),
    hashtext(p_site_id::text || ':' || p_equipment_id::text || ':' || p_uom_id::text)
  );
end;
$$;
comment on function public._equipment_material_position_lock_only(uuid, uuid, uuid, uuid, uuid) is '{"version":1}';

create or replace function public._equipment_material_position_lock(
  p_tenant_id uuid,
  p_lot_id uuid,
  p_site_id uuid,
  p_equipment_id uuid,
  p_uom_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
begin
  perform public._equipment_material_position_lock_only(
    p_tenant_id, p_lot_id, p_site_id, p_equipment_id, p_uom_id
  );

  perform 1
  from public.mst_equipment equipment
  where equipment.tenant_id = p_tenant_id
    and equipment.id = p_equipment_id
    and equipment.site_id = p_site_id
    and equipment.record_status = 'active'
    and equipment.asset_lifecycle_status = 'active'
    and equipment.operational_condition = 'serviceable'
    and not equipment.legacy_state_review_required;
  if not found then
    raise exception 'EMP014: equipment position is not active and serviceable';
  end if;
end;
$$;
comment on function public._equipment_material_position_lock(uuid, uuid, uuid, uuid, uuid) is '{"version":3}';

create or replace function public._equipment_material_position_availability(
  p_tenant_id uuid,
  p_lot_id uuid,
  p_site_id uuid,
  p_equipment_id uuid,
  p_uom_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_on_hand numeric := 0;
  v_reserved numeric := 0;
  v_available numeric := 0;
begin
  if p_tenant_id is null
     or p_lot_id is null
     or p_site_id is null
     or p_equipment_id is null
     or p_uom_id is null then
    raise exception 'EMP001: complete equipment position is required';
  end if;

  select coalesce(sum(delta_qty), 0)
    into v_on_hand
  from (
    select line.qty as delta_qty
    from public.inv_movement_lines line
    join public.inv_movements movement
      on movement.tenant_id = line.tenant_id
     and movement.id = line.movement_id
    where line.tenant_id = p_tenant_id
      and movement.status = 'posted'
      and movement.dest_site_id = p_site_id
      and line.lot_id = p_lot_id
      and line.dst_equipment_id = p_equipment_id
      and line.uom_id = p_uom_id

    union all

    select -line.qty as delta_qty
    from public.inv_movement_lines line
    join public.inv_movements movement
      on movement.tenant_id = line.tenant_id
     and movement.id = line.movement_id
    where line.tenant_id = p_tenant_id
      and movement.status = 'posted'
      and movement.src_site_id = p_site_id
      and line.lot_id = p_lot_id
      and line.src_equipment_id = p_equipment_id
      and line.uom_id = p_uom_id
  ) deltas;

  select coalesce(sum(greatest(allocation.allocated_qty - coalesce(consumption.consumed_qty, 0), 0)), 0)
    into v_reserved
  from mes.equipment_material_allocation allocation
  left join lateral (
    select coalesce(sum(
      case line.meta ->> 'allocation_effect'
        when 'consume' then line.qty
        when 'reverse_consume' then -line.qty
        else 0
      end
    ), 0) as consumed_qty
    from public.inv_movement_lines line
    join public.inv_movements movement
      on movement.tenant_id = line.tenant_id
     and movement.id = line.movement_id
    where line.tenant_id = p_tenant_id
      and movement.status = 'posted'
      and line.meta ->> 'allocation_id' = allocation.id::text
  ) consumption on true
  where allocation.tenant_id = p_tenant_id
    and allocation.source_lot_id = p_lot_id
    and allocation.source_site_id = p_site_id
    and allocation.source_equipment_id = p_equipment_id
    and allocation.uom_id = p_uom_id
    and allocation.status = 'active'
    and (allocation.expires_at is null or allocation.expires_at > now());

  v_on_hand := round(v_on_hand, 6);
  v_reserved := round(v_reserved, 6);
  v_available := round(v_on_hand - v_reserved, 6);

  return jsonb_build_object(
    'tenant_id', p_tenant_id,
    'lot_id', p_lot_id,
    'site_id', p_site_id,
    'equipment_id', p_equipment_id,
    'uom_id', p_uom_id,
    'on_hand_qty', v_on_hand,
    'reserved_qty', v_reserved,
    'available_qty', v_available,
    'available_for_new_request', greatest(v_available, 0),
    'availability_deficit', greatest(-v_available, 0),
    'integrity_ok', v_on_hand >= 0 and v_available >= 0
  );
end;
$$;
comment on function public._equipment_material_position_availability(uuid, uuid, uuid, uuid, uuid) is '{"version":1}';

create or replace function public._assert_equipment_material_decrease(
  p_tenant_id uuid,
  p_lot_id uuid,
  p_site_id uuid,
  p_equipment_id uuid,
  p_uom_id uuid,
  p_qty numeric,
  p_allocation_id uuid default null,
  p_target_batch_id uuid default null,
  p_target_batch_step_id uuid default null,
  p_target_material_plan_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_availability jsonb;
  v_on_hand numeric;
  v_available numeric;
  v_allocation mes.equipment_material_allocation%rowtype;
  v_consumed numeric := 0;
  v_remaining numeric := 0;
begin
  if p_qty is null or p_qty <= 0 then
    raise exception 'EMP002: decrease quantity must be greater than zero';
  end if;

  perform 1
  from public.mst_equipment equipment
  where equipment.tenant_id = p_tenant_id
    and equipment.id = p_equipment_id
    and equipment.site_id = p_site_id
    and equipment.is_active = true
    and equipment.equipment_status in ('available', 'in_use')
  for share;
  if not found then
    raise exception 'EMP013: source equipment must be active and available or in use at the source site';
  end if;

  perform public._equipment_material_position_lock(
    p_tenant_id,
    p_lot_id,
    p_site_id,
    p_equipment_id,
    p_uom_id
  );

  v_availability := public._equipment_material_position_availability(
    p_tenant_id,
    p_lot_id,
    p_site_id,
    p_equipment_id,
    p_uom_id
  );
  v_on_hand := (v_availability ->> 'on_hand_qty')::numeric;
  v_available := (v_availability ->> 'available_qty')::numeric;

  if v_on_hand < 0 or v_available < 0 then
    raise exception 'EMP003: equipment position has an inventory/allocation integrity deficit';
  end if;

  if p_allocation_id is null then
    if p_qty > v_available then
      raise exception 'EMP004: requested quantity exceeds unreserved available quantity';
    end if;

    return v_availability || jsonb_build_object(
      'allocation_id', null,
      'own_remaining_qty', 0,
      'post_on_hand_qty', round(v_on_hand - p_qty, 6)
    );
  end if;

  select allocation.*
    into v_allocation
  from mes.equipment_material_allocation allocation
  where allocation.tenant_id = p_tenant_id
    and allocation.id = p_allocation_id
  for update;

  if not found then
    raise exception 'EMP005: allocation not found';
  end if;

  if v_allocation.status <> 'active'
     or (v_allocation.expires_at is not null and v_allocation.expires_at <= now()) then
    raise exception 'EMP006: allocation is not active';
  end if;

  if v_allocation.source_lot_id is distinct from p_lot_id
     or v_allocation.source_site_id is distinct from p_site_id
     or v_allocation.source_equipment_id is distinct from p_equipment_id
     or v_allocation.uom_id is distinct from p_uom_id then
    raise exception 'EMP007: allocation source position does not match the decrease request';
  end if;

  if v_allocation.target_batch_id is not null
     and v_allocation.target_batch_id is distinct from p_target_batch_id then
    raise exception 'EMP008: allocation target batch does not match';
  end if;

  if v_allocation.target_batch_step_id is not null
     and v_allocation.target_batch_step_id is distinct from p_target_batch_step_id then
    raise exception 'EMP009: allocation target step does not match';
  end if;

  if v_allocation.target_material_plan_id is not null
     and v_allocation.target_material_plan_id is distinct from p_target_material_plan_id then
    raise exception 'EMP010: allocation target material plan does not match';
  end if;

  select coalesce(sum(
    case line.meta ->> 'allocation_effect'
      when 'consume' then line.qty
      when 'reverse_consume' then -line.qty
      else 0
    end
  ), 0)
    into v_consumed
  from public.inv_movement_lines line
  join public.inv_movements movement
    on movement.tenant_id = line.tenant_id
   and movement.id = line.movement_id
  where line.tenant_id = p_tenant_id
    and movement.status = 'posted'
    and line.meta ->> 'allocation_id' = p_allocation_id::text;

  v_remaining := greatest(v_allocation.allocated_qty - v_consumed, 0);

  if p_qty > v_remaining then
    raise exception 'EMP011: requested quantity exceeds the linked allocation remaining quantity';
  end if;

  if p_qty > v_on_hand then
    raise exception 'EMP012: requested quantity exceeds equipment on-hand quantity';
  end if;

  return v_availability || jsonb_build_object(
    'allocation_id', p_allocation_id,
    'own_consumed_qty', round(v_consumed, 6),
    'own_remaining_qty', round(v_remaining, 6),
    'post_on_hand_qty', round(v_on_hand - p_qty, 6)
  );
end;
$$;
comment on function public._assert_equipment_material_decrease(uuid, uuid, uuid, uuid, uuid, numeric, uuid, uuid, uuid, uuid) is '{"version":2}';

create or replace function public._equipment_material_allocation_refresh_status(
  p_tenant_id uuid,
  p_allocation_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_allocated numeric;
  v_consumed numeric;
begin
  if p_allocation_id is null then
    return;
  end if;

  select allocation.allocated_qty
    into v_allocated
  from mes.equipment_material_allocation allocation
  where allocation.tenant_id = p_tenant_id
    and allocation.id = p_allocation_id
    and allocation.status = 'active'
  for update;

  if not found then
    return;
  end if;

  select coalesce(sum(
    case line.meta ->> 'allocation_effect'
      when 'consume' then line.qty
      when 'reverse_consume' then -line.qty
      else 0
    end
  ), 0)
    into v_consumed
  from public.inv_movement_lines line
  join public.inv_movements movement
    on movement.tenant_id = line.tenant_id
   and movement.id = line.movement_id
  where line.tenant_id = p_tenant_id
    and movement.status = 'posted'
    and line.meta ->> 'allocation_id' = p_allocation_id::text;

  if v_consumed >= v_allocated then
    update mes.equipment_material_allocation
       set status = 'fulfilled',
           fulfilled_at = now(),
           updated_at = now()
     where tenant_id = p_tenant_id
       and id = p_allocation_id
       and status = 'active';
  end if;
end;
$$;
comment on function public._equipment_material_allocation_refresh_status(uuid, uuid) is '{"version":1}';

create or replace function public._equipment_material_uom_to_ml(p_uom_id uuid)
returns numeric
language sql
security definer
set search_path = public, pg_temp
as $$
  select case
    when u.dimension = 'volume'::public.uom_type
      and lower(coalesce(u.base_code, '')) = 'l'
      and u.base_factor is not null
      then u.base_factor * 1000
    else null
  end
  from public.mst_uom u
  where u.id = p_uom_id
  limit 1
$$;
comment on function public._equipment_material_uom_to_ml(uuid) is '{"version":1}';

revoke execute on function public._equipment_material_position_lock_only(uuid, uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public._equipment_material_position_lock(uuid, uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public._equipment_material_position_availability(uuid, uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public._assert_equipment_material_decrease(uuid, uuid, uuid, uuid, uuid, numeric, uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public._equipment_material_allocation_refresh_status(uuid, uuid) from public, anon, authenticated;
revoke execute on function public._equipment_material_uom_to_ml(uuid) from public, anon, authenticated;

grant execute on function public._equipment_material_position_lock_only(uuid, uuid, uuid, uuid, uuid) to service_role;
grant execute on function public._equipment_material_position_lock(uuid, uuid, uuid, uuid, uuid) to service_role;
grant execute on function public._equipment_material_position_availability(uuid, uuid, uuid, uuid, uuid) to service_role;
grant execute on function public._assert_equipment_material_decrease(uuid, uuid, uuid, uuid, uuid, numeric, uuid, uuid, uuid, uuid) to service_role;
grant execute on function public._equipment_material_allocation_refresh_status(uuid, uuid) to service_role;
grant execute on function public._equipment_material_uom_to_ml(uuid) to service_role;
