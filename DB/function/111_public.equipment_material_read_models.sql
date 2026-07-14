create or replace function public.equipment_material_inventory_get(p_filter jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_lot_id uuid;
  v_site_id uuid;
  v_equipment_id uuid;
  v_uom_id uuid;
  v_keyword text;
  v_allocated_only boolean;
  v_limit integer;
  v_offset integer;
  v_rows jsonb;
  v_total integer;
begin
  v_tenant := public._assert_tenant();
  p_filter := coalesce(p_filter, '{}'::jsonb);
  v_lot_id := nullif(btrim(coalesce(p_filter ->> 'lot_id', '')), '')::uuid;
  v_site_id := nullif(btrim(coalesce(p_filter ->> 'site_id', '')), '')::uuid;
  v_equipment_id := nullif(btrim(coalesce(p_filter ->> 'equipment_id', '')), '')::uuid;
  v_uom_id := nullif(btrim(coalesce(p_filter ->> 'uom_id', '')), '')::uuid;
  v_keyword := lower(nullif(btrim(coalesce(p_filter ->> 'keyword', '')), ''));
  v_allocated_only := coalesce((p_filter ->> 'allocated_only')::boolean, false);
  v_limit := least(greatest(coalesce((p_filter ->> 'limit')::integer, 200), 1), 500);
  v_offset := greatest(coalesce((p_filter ->> 'offset')::integer, 0), 0);

  with allocation_consumption as (
    select
      allocation.id,
      allocation.source_lot_id,
      allocation.source_site_id,
      allocation.source_equipment_id,
      allocation.uom_id,
      greatest(allocation.allocated_qty - coalesce(sum(
        case line.meta ->> 'allocation_effect'
          when 'consume' then line.qty
          when 'reverse_consume' then -line.qty
          else 0
        end
      ) filter (where movement.status = 'posted'), 0), 0) as remaining_qty
    from mes.equipment_material_allocation allocation
    left join public.inv_movement_lines line
      on line.tenant_id = allocation.tenant_id
     and line.meta ->> 'allocation_id' = allocation.id::text
    left join public.inv_movements movement
      on movement.tenant_id = line.tenant_id
     and movement.id = line.movement_id
    where allocation.tenant_id = v_tenant
      and allocation.status = 'active'
      and (allocation.expires_at is null or allocation.expires_at > now())
    group by allocation.id
  ),
  reserved as (
    select
      source_lot_id,
      source_site_id,
      source_equipment_id,
      uom_id,
      sum(remaining_qty) as reserved_qty,
      count(*) filter (where remaining_qty > 0) as allocation_count
    from allocation_consumption
    group by source_lot_id, source_site_id, source_equipment_id, uom_id
  ),
  base as (
    select
      inventory.lot_id,
      inventory.site_id,
      inventory.equipment_id,
      inventory.uom_id,
      round(inventory.qty, 6) as on_hand_qty,
      round(coalesce(reserved.reserved_qty, 0), 6) as reserved_qty,
      round(inventory.qty - coalesce(reserved.reserved_qty, 0), 6) as available_qty,
      greatest(round(inventory.qty - coalesce(reserved.reserved_qty, 0), 6), 0) as available_for_new_request,
      greatest(-round(inventory.qty - coalesce(reserved.reserved_qty, 0), 6), 0) as availability_deficit,
      coalesce(reserved.allocation_count, 0) as allocation_count,
      lot.lot_no,
      lot.material_id,
      lot.batch_id as producing_batch_id,
      material.material_code,
      material.material_name,
      batch.batch_code as producing_batch_code,
      site.name as site_name,
      equipment.equipment_code,
      equipment.name_i18n as equipment_name_i18n,
      equipment.equipment_kind,
      equipment.equipment_status,
      uom.code as uom_code,
      tank.capacity_volume,
      tank.volume_uom as capacity_uom,
      tank.max_work_volume,
      tank.max_work_uom
    from public.inv_inventory inventory
    join public.lot lot
      on lot.tenant_id = inventory.tenant_id
     and lot.id = inventory.lot_id
    join public.mst_equipment equipment
      on equipment.tenant_id = inventory.tenant_id
     and equipment.id = inventory.equipment_id
    join public.mst_sites site
      on site.id = inventory.site_id
     and site.tenant_id = inventory.tenant_id
    join public.mst_uom uom
      on uom.id = inventory.uom_id
    left join mes.mst_material material
      on material.tenant_id = inventory.tenant_id
     and material.id = lot.material_id
    left join public.mes_batches batch
      on batch.tenant_id = inventory.tenant_id
     and batch.id = lot.batch_id
    left join public.mst_equipment_tank tank
      on tank.equipment_id = inventory.equipment_id
    left join reserved
      on reserved.source_lot_id = inventory.lot_id
     and reserved.source_site_id = inventory.site_id
     and reserved.source_equipment_id = inventory.equipment_id
     and reserved.uom_id = inventory.uom_id
    where inventory.tenant_id = v_tenant
      and inventory.equipment_id is not null
      and inventory.qty > 0
      and (v_lot_id is null or inventory.lot_id = v_lot_id)
      and (v_site_id is null or inventory.site_id = v_site_id)
      and (v_equipment_id is null or inventory.equipment_id = v_equipment_id)
      and (v_uom_id is null or inventory.uom_id = v_uom_id)
      and (not v_allocated_only or coalesce(reserved.reserved_qty, 0) > 0)
      and (
        v_keyword is null
        or lower(coalesce(lot.lot_no, '')) like '%' || v_keyword || '%'
        or lower(coalesce(material.material_code, '')) like '%' || v_keyword || '%'
        or lower(coalesce(material.material_name, '')) like '%' || v_keyword || '%'
        or lower(coalesce(equipment.equipment_code, '')) like '%' || v_keyword || '%'
        or lower(coalesce(site.name, '')) like '%' || v_keyword || '%'
        or lower(coalesce(batch.batch_code, '')) like '%' || v_keyword || '%'
      )
  ),
  counted as (
    select count(*)::integer as total from base
  ),
  paged as (
    select *
    from base
    order by site_name, equipment_code, material_code, lot_no, lot_id
    limit v_limit offset v_offset
  )
  select
    coalesce((select total from counted), 0),
    coalesce(jsonb_agg(to_jsonb(paged) order by site_name, equipment_code, material_code, lot_no), '[]'::jsonb)
    into v_total, v_rows
  from paged;

  return jsonb_build_object('rows', v_rows, 'total', v_total, 'limit', v_limit, 'offset', v_offset);
end;
$$;
comment on function public.equipment_material_inventory_get(jsonb) is '{"version":2}';

create or replace function public.equipment_material_allocation_get(p_filter jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_source_equipment_id uuid;
  v_source_lot_id uuid;
  v_source_site_id uuid;
  v_uom_id uuid;
  v_target_batch_id uuid;
  v_target_step_id uuid;
  v_status text;
  v_rows jsonb;
begin
  v_tenant := public._assert_tenant();
  p_filter := coalesce(p_filter, '{}'::jsonb);
  v_source_equipment_id := nullif(btrim(coalesce(p_filter ->> 'source_equipment_id', '')), '')::uuid;
  v_source_lot_id := nullif(btrim(coalesce(p_filter ->> 'source_lot_id', '')), '')::uuid;
  v_source_site_id := nullif(btrim(coalesce(p_filter ->> 'source_site_id', '')), '')::uuid;
  v_uom_id := nullif(btrim(coalesce(p_filter ->> 'uom_id', '')), '')::uuid;
  v_target_batch_id := nullif(btrim(coalesce(p_filter ->> 'target_batch_id', '')), '')::uuid;
  v_target_step_id := nullif(btrim(coalesce(p_filter ->> 'target_batch_step_id', '')), '')::uuid;
  v_status := nullif(lower(btrim(coalesce(p_filter ->> 'status', ''))), '');

  select coalesce(jsonb_agg(row_json order by created_at desc), '[]'::jsonb)
    into v_rows
  from (
    select
      allocation.created_at,
      jsonb_build_object(
        'id', allocation.id,
        'allocation_code', allocation.allocation_code,
        'allocation_kind', allocation.allocation_kind,
        'status', case
          when allocation.status = 'active' and allocation.expires_at is not null and allocation.expires_at <= now()
            then 'expired'
          else allocation.status
        end,
        'source_lot_id', allocation.source_lot_id,
        'source_lot_no', lot.lot_no,
        'source_site_id', allocation.source_site_id,
        'source_site_name', site.name,
        'source_equipment_id', allocation.source_equipment_id,
        'source_equipment_code', equipment.equipment_code,
        'material_id', lot.material_id,
        'material_code', material.material_code,
        'material_name', material.material_name,
        'uom_id', allocation.uom_id,
        'uom_code', uom.code,
        'allocated_qty', round(allocation.allocated_qty, 6),
        'consumed_qty', round(coalesce(consumption.consumed_qty, 0), 6),
        'remaining_qty', round(greatest(allocation.allocated_qty - coalesce(consumption.consumed_qty, 0), 0), 6),
        'target_batch_id', allocation.target_batch_id,
        'target_batch_code', batch.batch_code,
        'target_batch_step_id', allocation.target_batch_step_id,
        'target_step_no', step.step_no,
        'target_step_code', step.step_code,
        'target_material_plan_id', allocation.target_material_plan_id,
        'expires_at', allocation.expires_at,
        'notes', allocation.notes,
        'created_at', allocation.created_at
      ) as row_json
    from mes.equipment_material_allocation allocation
    join public.lot lot
      on lot.tenant_id = allocation.tenant_id
     and lot.id = allocation.source_lot_id
    join public.mst_sites site
      on site.tenant_id = allocation.tenant_id
     and site.id = allocation.source_site_id
    join public.mst_equipment equipment
      on equipment.tenant_id = allocation.tenant_id
     and equipment.id = allocation.source_equipment_id
    join public.mst_uom uom
      on uom.id = allocation.uom_id
    left join mes.mst_material material
      on material.tenant_id = allocation.tenant_id
     and material.id = lot.material_id
    left join public.mes_batches batch
      on batch.tenant_id = allocation.tenant_id
     and batch.id = allocation.target_batch_id
    left join mes.batch_step step
      on step.tenant_id = allocation.tenant_id
     and step.id = allocation.target_batch_step_id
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
      where line.tenant_id = allocation.tenant_id
        and movement.status = 'posted'
        and line.meta ->> 'allocation_id' = allocation.id::text
    ) consumption on true
    where allocation.tenant_id = v_tenant
      and (v_source_equipment_id is null or allocation.source_equipment_id = v_source_equipment_id)
      and (v_source_lot_id is null or allocation.source_lot_id = v_source_lot_id)
      and (v_source_site_id is null or allocation.source_site_id = v_source_site_id)
      and (v_uom_id is null or allocation.uom_id = v_uom_id)
      and (v_target_batch_id is null or allocation.target_batch_id = v_target_batch_id)
      and (v_target_step_id is null or allocation.target_batch_step_id = v_target_step_id)
      and (
        v_status is null
        or (
          v_status = 'open'
          and allocation.status = 'active'
        )
        or case
          when allocation.status = 'active' and allocation.expires_at is not null and allocation.expires_at <= now()
            then 'expired'
          else allocation.status
        end = v_status
      )
  ) rows;

  return jsonb_build_object('rows', v_rows);
end;
$$;
comment on function public.equipment_material_allocation_get(jsonb) is '{"version":3}';

create or replace function public.equipment_material_movement_get(p_filter jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_equipment_id uuid;
  v_site_id uuid;
  v_keyword text;
  v_start_at timestamptz;
  v_end_at timestamptz;
  v_limit integer;
  v_offset integer;
  v_rows jsonb;
  v_total integer;
begin
  v_tenant := public._assert_tenant();
  p_filter := coalesce(p_filter, '{}'::jsonb);
  v_equipment_id := nullif(btrim(coalesce(p_filter ->> 'equipment_id', '')), '')::uuid;
  v_site_id := nullif(btrim(coalesce(p_filter ->> 'site_id', '')), '')::uuid;
  v_keyword := lower(nullif(btrim(coalesce(p_filter ->> 'keyword', '')), ''));
  v_start_at := nullif(btrim(coalesce(p_filter ->> 'start_at', '')), '')::timestamptz;
  v_end_at := nullif(btrim(coalesce(p_filter ->> 'end_at', '')), '')::timestamptz;
  v_limit := least(greatest(coalesce((p_filter ->> 'limit')::integer, 200), 1), 500);
  v_offset := greatest(coalesce((p_filter ->> 'offset')::integer, 0), 0);

  with base as (
    select
      movement.id as movement_id,
      movement.doc_no,
      movement.doc_type::text as doc_type,
      movement.status,
      movement.movement_at,
      movement.src_site_id,
      source_site.name as source_site_name,
      movement.dest_site_id as destination_site_id,
      destination_site.name as destination_site_name,
      movement.reason,
      movement.notes,
      movement.meta,
      line.id as movement_line_id,
      line.lot_id,
      lot.lot_no,
      line.material_id,
      material.material_code,
      material.material_name,
      line.batch_id,
      batch.batch_code,
      line.src_equipment_id as source_equipment_id,
      source_equipment.equipment_code as source_equipment_code,
      line.dst_equipment_id as destination_equipment_id,
      destination_equipment.equipment_code as destination_equipment_code,
      round(line.qty, 6) as qty,
      line.uom_id,
      uom.code as uom_code,
      line.meta as line_meta
    from public.inv_movement_lines line
    join public.inv_movements movement
      on movement.tenant_id = line.tenant_id
     and movement.id = line.movement_id
    left join public.lot lot
      on lot.tenant_id = line.tenant_id
     and lot.id = line.lot_id
    left join mes.mst_material material
      on material.tenant_id = line.tenant_id
     and material.id = line.material_id
    left join public.mes_batches batch
      on batch.tenant_id = line.tenant_id
     and batch.id = line.batch_id
    left join public.mst_sites source_site
      on source_site.tenant_id = line.tenant_id
     and source_site.id = movement.src_site_id
    left join public.mst_sites destination_site
      on destination_site.tenant_id = line.tenant_id
     and destination_site.id = movement.dest_site_id
    left join public.mst_equipment source_equipment
      on source_equipment.tenant_id = line.tenant_id
     and source_equipment.id = line.src_equipment_id
    left join public.mst_equipment destination_equipment
      on destination_equipment.tenant_id = line.tenant_id
     and destination_equipment.id = line.dst_equipment_id
    join public.mst_uom uom
      on uom.id = line.uom_id
    where line.tenant_id = v_tenant
      and (line.src_equipment_id is not null or line.dst_equipment_id is not null)
      and (v_equipment_id is null or line.src_equipment_id = v_equipment_id or line.dst_equipment_id = v_equipment_id)
      and (v_site_id is null or movement.src_site_id = v_site_id or movement.dest_site_id = v_site_id)
      and (v_start_at is null or movement.movement_at >= v_start_at)
      and (v_end_at is null or movement.movement_at < v_end_at)
      and (
        v_keyword is null
        or lower(coalesce(movement.doc_no, '')) like '%' || v_keyword || '%'
        or lower(coalesce(lot.lot_no, '')) like '%' || v_keyword || '%'
        or lower(coalesce(material.material_code, '')) like '%' || v_keyword || '%'
        or lower(coalesce(material.material_name, '')) like '%' || v_keyword || '%'
        or lower(coalesce(batch.batch_code, '')) like '%' || v_keyword || '%'
      )
  ),
  counted as (
    select count(*)::integer as total from base
  ),
  paged as (
    select * from base
    order by movement_at desc, movement_id, movement_line_id
    limit v_limit offset v_offset
  )
  select
    coalesce((select total from counted), 0),
    coalesce(jsonb_agg(to_jsonb(paged) order by movement_at desc, movement_id, movement_line_id), '[]'::jsonb)
    into v_total, v_rows
  from paged;

  return jsonb_build_object('rows', v_rows, 'total', v_total, 'limit', v_limit, 'offset', v_offset);
end;
$$;
comment on function public.equipment_material_movement_get(jsonb) is '{"version":1}';

revoke execute on function public.equipment_material_inventory_get(jsonb) from public, anon;
revoke execute on function public.equipment_material_allocation_get(jsonb) from public, anon;
revoke execute on function public.equipment_material_movement_get(jsonb) from public, anon;

grant execute on function public.equipment_material_inventory_get(jsonb) to authenticated, service_role;
grant execute on function public.equipment_material_allocation_get(jsonb) to authenticated, service_role;
grant execute on function public.equipment_material_movement_get(jsonb) to authenticated, service_role;
