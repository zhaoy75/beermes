create or replace function public.batch_step_save_material_actuals(
  p_batch_step_id uuid,
  p_rows jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor_user_id uuid;
  v_batch_id uuid;
  v_locked_batch public.mes_batches%rowtype;
  v_batch_meta jsonb;
  v_batch_status text;
  v_batch_manufacturing_site_id uuid;
  v_step_status text;
  v_source_site_id uuid;
  v_payload_source_site_id uuid;
  v_equipment_source_site_id uuid;
  v_deleted_count integer := 0;
  v_saved_count integer := 0;
  v_payload jsonb;
  v_expected_row_version bigint;
  v_current_row_version bigint;
  v_new_row_version bigint;
  v_source_validation record;
  v_position_validation record;
  v_position_availability jsonb;
  v_remaining_required_qty numeric;
  v_position_take_qty numeric;
begin
  if p_batch_step_id is null then
    raise exception 'BSSMA001: p_batch_step_id is required';
  end if;

  v_tenant := public._assert_tenant();
  v_actor_user_id := auth.uid();
  v_payload := coalesce(p_rows, '{}'::jsonb);

  if jsonb_typeof(v_payload) <> 'object' then
    raise exception 'BSSMA002: p_rows must be an object containing expected_row_version and rows';
  end if;

  v_expected_row_version := nullif(btrim(coalesce(v_payload ->> 'expected_row_version', '')), '')::bigint;
  p_rows := coalesce(v_payload -> 'rows', '[]'::jsonb);

  if v_expected_row_version is null then
    raise exception 'BSSMA030: expected_row_version is required';
  end if;
  if jsonb_typeof(p_rows) <> 'array' then
    raise exception 'BSSMA002: rows must be a JSON array';
  end if;

  select s.batch_id
    into v_batch_id
  from mes.batch_step s
  where s.tenant_id = v_tenant
    and s.id = p_batch_step_id;

  if v_batch_id is null then
    raise exception 'BSSMA003: batch step not found';
  end if;

  -- Batch-first lock order serializes this draft save with batch terminal
  -- transitions. Read all guarded state only after the locks are held.
  v_locked_batch := public._assert_live_batch_for_write(v_batch_id);
  v_batch_manufacturing_site_id := v_locked_batch.manufacturing_site_id;
  v_batch_status := v_locked_batch.status::text;
  v_batch_meta := coalesce(v_locked_batch.meta, '{}'::jsonb);

  select s.status::text, s.row_version
    into v_step_status, v_current_row_version
  from mes.batch_step s
  where s.tenant_id = v_tenant
    and s.id = p_batch_step_id
    and s.batch_id = v_batch_id
  for update of s;

  if not found then
    raise exception 'BSSMA003: batch step not found';
  end if;

  if v_step_status in ('completed', 'skipped', 'cancelled')
     or v_batch_status = 'finished' then
    raise exception 'BSSMA036: terminal batch step material actuals require the correction command';
  end if;

  if v_current_row_version <> v_expected_row_version then
    raise exception 'BSSMA409: stale batch step row version';
  end if;

  v_source_site_id := coalesce(
    v_batch_manufacturing_site_id,
    nullif(btrim(coalesce(v_batch_meta ->> 'manufacturing_site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'manufacture_site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'brew_site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'source_site_id', '')), '')::uuid,
    nullif(btrim(coalesce(v_batch_meta ->> 'movement_site_id', '')), '')::uuid
  );

  if exists (
    select 1
    from jsonb_array_elements(p_rows) as elem(value)
    where jsonb_typeof(elem.value) <> 'object'
  ) then
    raise exception 'BSSMA004: each material actual row must be a JSON object';
  end if;

  drop table if exists pg_temp.batch_step_material_actual_input;
  create temporary table batch_step_material_actual_input (
    sort_order integer not null,
    id uuid null,
    material_id uuid null,
    lot_id uuid null,
    actual_qty numeric null,
    uom_id uuid null,
    consumed_at timestamptz null,
    source_site_id uuid null,
    source_equipment_id uuid null,
    allocation_id uuid null,
    planned_plan_id uuid null,
    consumption_outcome text null,
    no_use_reason text null,
    snapshot_json jsonb not null default '{}'::jsonb,
    note text null
  ) on commit drop;

  insert into batch_step_material_actual_input (
    sort_order,
    id,
    material_id,
    lot_id,
    actual_qty,
    uom_id,
    consumed_at,
    source_site_id,
    source_equipment_id,
    allocation_id,
    planned_plan_id,
    consumption_outcome,
    no_use_reason,
    snapshot_json,
    note
  )
  select
    elem.ord::integer,
    nullif(btrim(coalesce(elem.value ->> 'id', '')), '')::uuid,
    nullif(btrim(coalesce(elem.value ->> 'material_id', '')), '')::uuid,
    nullif(btrim(coalesce(elem.value ->> 'lot_id', '')), '')::uuid,
    nullif(btrim(coalesce(elem.value ->> 'actual_qty', '')), '')::numeric,
    nullif(btrim(coalesce(elem.value ->> 'uom_id', '')), '')::uuid,
    coalesce(
      nullif(btrim(coalesce(elem.value ->> 'consumed_at', '')), '')::timestamptz,
      now()
    ),
    nullif(btrim(coalesce(elem.value ->> 'source_site_id', elem.value -> 'snapshot_json' ->> 'source_site_id', '')), '')::uuid,
    nullif(btrim(coalesce(elem.value ->> 'source_equipment_id', elem.value -> 'snapshot_json' ->> 'source_equipment_id', '')), '')::uuid,
    nullif(btrim(coalesce(elem.value ->> 'allocation_id', elem.value -> 'snapshot_json' ->> 'allocation_id', '')), '')::uuid,
    nullif(btrim(coalesce(elem.value ->> 'planned_plan_id', elem.value -> 'snapshot_json' ->> 'plan_id', '')), '')::uuid,
    lower(coalesce(
      nullif(btrim(elem.value ->> 'consumption_outcome'), ''),
      case when nullif(btrim(coalesce(elem.value ->> 'actual_qty', '')), '')::numeric = 0 then 'no_use' else 'used' end
    )),
    nullif(btrim(coalesce(elem.value ->> 'no_use_reason', elem.value -> 'snapshot_json' ->> 'no_use_reason', '')), ''),
    case
      when elem.value ? 'snapshot_json' then elem.value -> 'snapshot_json'
      else '{}'::jsonb
    end,
    nullif(elem.value ->> 'note', '')
  from jsonb_array_elements(p_rows) with ordinality as elem(value, ord);

  if exists (
    select 1
    from batch_step_material_actual_input
    where actual_qty is null
  ) then
    raise exception 'BSSMA005: actual_qty is required';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where actual_qty < 0
  ) then
    raise exception 'BSSMA006: actual_qty cannot be negative';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where actual_qty > 0
      and (consumption_outcome <> 'used' or no_use_reason is not null)
  ) then
    raise exception 'BSSMA034: positive actual requires used outcome without a no-use reason';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where actual_qty = 0 and (
         consumption_outcome <> 'no_use'
         or planned_plan_id is null
         or no_use_reason is null
       )
  ) then
    raise exception 'BSSMA035: zero actual requires a planned no-use outcome and reason';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where uom_id is null
  ) then
    raise exception 'BSSMA007: uom_id is required';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where material_id is null
      and lot_id is null
  ) then
    raise exception 'BSSMA008: material_id or lot_id is required';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where jsonb_typeof(snapshot_json) <> 'object'
  ) then
    raise exception 'BSSMA009: snapshot_json must be a JSON object';
  end if;

  if exists (
    select 1
    from (
      select id
      from batch_step_material_actual_input
      where id is not null
      group by id
      having count(*) > 1
    ) duplicated
  ) then
    raise exception 'BSSMA010: duplicate material actual ids are not allowed';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join mes.batch_material_actual existing
      on existing.tenant_id = v_tenant
     and existing.batch_step_id = p_batch_step_id
     and existing.id = i.id
    where i.id is not null
      and existing.id is null
  ) then
    raise exception 'BSSMA011: material actual id does not belong to the selected batch step';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join mes.mst_material m
      on m.tenant_id = v_tenant
     and m.id = i.material_id
    where i.material_id is not null
      and m.id is null
  ) then
    raise exception 'BSSMA012: material_id does not belong to the current tenant';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join public.mst_uom u
      on u.id = i.uom_id
     and (u.tenant_id = v_tenant or u.tenant_id is null)
    where u.id is null
  ) then
    raise exception 'BSSMA013: uom_id is invalid';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and l.id is null
  ) then
    raise exception 'BSSMA014: lot_id does not belong to the current tenant';
  end if;

  select i.source_site_id
    into v_payload_source_site_id
  from batch_step_material_actual_input i
  where i.source_site_id is not null
  limit 1;

  if exists (
    select 1
    from batch_step_material_actual_input i
    where i.source_site_id is not null
      and i.source_site_id is distinct from v_payload_source_site_id
  ) then
    raise exception 'BSSMA026: material actual rows contain multiple source sites';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join public.mst_equipment e
      on e.tenant_id = v_tenant
     and e.id = i.source_equipment_id
    where i.source_equipment_id is not null
      and (
        e.id is null
        or e.site_id is null
        or coalesce(e.is_active, true) <> true
        or coalesce(e.equipment_status::text, '') not in ('available', 'in_use')
      )
  ) then
    raise exception 'BSSMA025: source equipment is invalid or does not belong to the batch source site';
  end if;

  if exists (
    select 1
    from (
      select e.site_id
      from batch_step_material_actual_input i
      join public.mst_equipment e
        on e.tenant_id = v_tenant
       and e.id = i.source_equipment_id
      where i.source_equipment_id is not null
      group by e.site_id
      having e.site_id is not null
      offset 1
    ) multiple_source_equipment_sites
  ) then
    raise exception 'BSSMA028: source equipment rows contain multiple source sites';
  end if;

  select e.site_id
    into v_equipment_source_site_id
  from batch_step_material_actual_input i
  join public.mst_equipment e
    on e.tenant_id = v_tenant
   and e.id = i.source_equipment_id
  where i.source_equipment_id is not null
    and e.site_id is not null
  group by e.site_id
  limit 1;

  v_source_site_id := coalesce(v_payload_source_site_id, v_source_site_id, v_equipment_source_site_id);

  if exists (
    select 1
    from batch_step_material_actual_input
    where actual_qty > 0
  ) and v_source_site_id is null then
    raise exception 'BSSMA018: source site could not be resolved from batch metadata';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join public.mst_equipment e
      on e.tenant_id = v_tenant
     and e.id = i.source_equipment_id
    where i.source_equipment_id is not null
      and (
        e.id is null
        or e.site_id is distinct from v_source_site_id
        or coalesce(e.is_active, true) <> true
        or coalesce(e.equipment_status::text, '') not in ('available', 'in_use')
      )
  ) then
    raise exception 'BSSMA025: source equipment is invalid or does not belong to the batch source site';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join mes.batch_material_plan p
      on p.tenant_id = v_tenant
     and p.batch_step_id = p_batch_step_id
     and p.id = i.planned_plan_id
    where i.planned_plan_id is not null
      and p.id is null
  ) then
    raise exception 'BSSMA019: planned material row does not belong to the selected batch step';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join mes.equipment_material_allocation allocation
      on allocation.tenant_id = v_tenant
     and allocation.id = i.allocation_id
     and allocation.status = 'active'
     and (allocation.expires_at is null or allocation.expires_at > now())
     and allocation.source_lot_id = i.lot_id
     and allocation.source_site_id = v_source_site_id
     and allocation.source_equipment_id = i.source_equipment_id
     and allocation.uom_id = i.uom_id
     and allocation.target_batch_id = v_batch_id
     and (allocation.target_batch_step_id is null or allocation.target_batch_step_id = p_batch_step_id)
     and (allocation.target_material_plan_id is null or allocation.target_material_plan_id = i.planned_plan_id)
    where i.allocation_id is not null
      and allocation.id is null
  ) then
    raise exception 'BSSMA029: allocation does not match the selected material actual source and target';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    join mes.batch_material_plan p
      on p.tenant_id = v_tenant
     and p.batch_step_id = p_batch_step_id
     and p.id = i.planned_plan_id
    left join public.lot lot_row
      on lot_row.tenant_id = v_tenant
     and lot_row.id = i.lot_id
    left join mes.mst_material mat
      on mat.tenant_id = v_tenant
     and mat.id = coalesce(i.material_id, lot_row.material_id)
    where i.planned_plan_id is not null
      and p.material_type_id is not null
      and mat.material_type_id is distinct from p.material_type_id
  ) then
    raise exception 'BSSMA020: material does not belong to the planned material type';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join public.lot lot_row
      on lot_row.tenant_id = v_tenant
     and lot_row.id = i.lot_id
    left join mes.mst_material mat
      on mat.tenant_id = v_tenant
     and mat.id = coalesce(i.material_id, lot_row.material_id)
    where not exists (
      select 1
      from mes.batch_material_plan p
      where p.tenant_id = v_tenant
        and p.batch_id = v_batch_id
        and (p.batch_step_id = p_batch_step_id or p.batch_step_id is null)
        and p.material_type_id is not null
        and p.material_type_id = mat.material_type_id
    )
  ) then
    raise exception 'BSSMA027: material does not belong to an allowed recipe material type for this step';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and l.site_id is distinct from v_source_site_id
  ) then
    raise exception 'BSSMA021: lot does not belong to the batch source site';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and l.status <> 'active'
  ) then
    raise exception 'BSSMA022: lot is not active';
  end if;

  if exists (
    select 1
    from (
      select
        i.lot_id,
        i.source_equipment_id,
        i.uom_id,
        sum(i.actual_qty) as required_qty
      from batch_step_material_actual_input i
      where i.lot_id is not null
      group by i.lot_id, i.source_equipment_id, i.uom_id
    ) required
    join public.lot l
      on l.tenant_id = v_tenant
     and l.id = required.lot_id
    left join public.inv_inventory inv
      on inv.tenant_id = v_tenant
     and inv.site_id = v_source_site_id
     and inv.equipment_id is not distinct from required.source_equipment_id
     and inv.lot_id = required.lot_id
     and inv.uom_id = required.uom_id
    where coalesce(l.qty, 0) < required.required_qty
       or coalesce(inv.qty, 0) < required.required_qty
  ) then
    raise exception 'BSSMA023: selected lot does not have enough source stock';
  end if;

  if exists (
    select 1
    from (
      select
        coalesce(i.material_id, l.material_id) as material_id,
        i.source_equipment_id,
        i.uom_id,
        sum(i.actual_qty) as required_qty
      from batch_step_material_actual_input i
      left join public.lot l
        on l.tenant_id = v_tenant
       and l.id = i.lot_id
      where i.lot_id is null
      group by coalesce(i.material_id, l.material_id), i.source_equipment_id, i.uom_id
    ) required
    left join (
      select
        lot.material_id,
        inv.equipment_id,
        inv.uom_id,
        sum(inv.qty) as available_qty
      from public.inv_inventory inv
      join public.lot lot
        on lot.tenant_id = inv.tenant_id
       and lot.id = inv.lot_id
      where inv.tenant_id = v_tenant
        and inv.site_id = v_source_site_id
        and lot.status = 'active'
      group by lot.material_id, inv.equipment_id, inv.uom_id
    ) available
      on available.material_id = required.material_id
     and available.equipment_id is not distinct from required.source_equipment_id
     and available.uom_id = required.uom_id
    where coalesce(available.available_qty, 0) < required.required_qty
  ) then
    raise exception 'BSSMA024: material does not have enough source stock';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and i.material_id is not null
      and l.material_id is distinct from i.material_id
  ) then
    raise exception 'BSSMA015: lot material does not match material_id';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and l.uom_id is distinct from i.uom_id
  ) then
    raise exception 'BSSMA016: lot UOM does not match uom_id';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and public.lot_effective_created_at(l.id) > i.consumed_at
  ) then
    raise exception 'BSSMA017: lot cannot be consumed before its effective creation timestamp';
  end if;

  for v_source_validation in
    select
      i.lot_id,
      i.source_equipment_id,
      i.uom_id,
      i.allocation_id,
      sum(i.actual_qty) as requested_qty,
      (array_agg(i.planned_plan_id order by i.sort_order)
        filter (where i.planned_plan_id is not null))[1] as planned_plan_id
    from batch_step_material_actual_input i
    where i.lot_id is not null
      and i.source_equipment_id is not null
    group by i.lot_id, i.source_equipment_id, i.uom_id, i.allocation_id
    order by i.source_equipment_id::text, i.lot_id::text, i.uom_id::text,
      coalesce(i.allocation_id::text, '')
  loop
    perform public._assert_equipment_material_decrease(
      v_tenant,
      v_source_validation.lot_id,
      v_source_site_id,
      v_source_validation.source_equipment_id,
      v_source_validation.uom_id,
      v_source_validation.requested_qty,
      v_source_validation.allocation_id,
      v_batch_id,
      p_batch_step_id,
      v_source_validation.planned_plan_id
    );
  end loop;

  for v_source_validation in
    select
      coalesce(i.material_id, lot_row.material_id) as material_id,
      i.source_equipment_id,
      i.uom_id,
      sum(i.actual_qty) as requested_qty
    from batch_step_material_actual_input i
    left join public.lot lot_row
      on lot_row.tenant_id = v_tenant
     and lot_row.id = i.lot_id
    where i.lot_id is null
      and i.source_equipment_id is not null
    group by coalesce(i.material_id, lot_row.material_id), i.source_equipment_id, i.uom_id
    order by i.source_equipment_id::text,
      coalesce(i.material_id, lot_row.material_id)::text,
      i.uom_id::text
  loop
    v_remaining_required_qty := v_source_validation.requested_qty;

    for v_position_validation in
      select inventory.lot_id
      from public.inv_inventory inventory
      join public.lot lot_row
        on lot_row.tenant_id = inventory.tenant_id
       and lot_row.id = inventory.lot_id
       and lot_row.status = 'active'
      where inventory.tenant_id = v_tenant
        and inventory.site_id = v_source_site_id
        and inventory.equipment_id = v_source_validation.source_equipment_id
        and inventory.uom_id = v_source_validation.uom_id
        and inventory.qty > 0
        and lot_row.material_id = v_source_validation.material_id
      order by public.lot_effective_created_at(inventory.lot_id), inventory.lot_id::text
    loop
      v_position_availability := public._equipment_material_position_availability(
        v_tenant,
        v_position_validation.lot_id,
        v_source_site_id,
        v_source_validation.source_equipment_id,
        v_source_validation.uom_id
      );
      v_position_take_qty := least(
        v_remaining_required_qty,
        greatest((v_position_availability ->> 'available_qty')::numeric, 0)
      );

      if v_position_take_qty > 0 then
        perform public._assert_equipment_material_decrease(
          v_tenant,
          v_position_validation.lot_id,
          v_source_site_id,
          v_source_validation.source_equipment_id,
          v_source_validation.uom_id,
          v_position_take_qty,
          null,
          v_batch_id,
          p_batch_step_id,
          null
        );
        v_remaining_required_qty := v_remaining_required_qty - v_position_take_qty;
      end if;

      exit when v_remaining_required_qty <= 0;
    end loop;

    if v_remaining_required_qty > 0 then
      raise exception 'BSSMA031: material actual quantity exceeds unreserved equipment availability';
    end if;
  end loop;

  if exists (
    select 1
    from mes.batch_material_actual actual_row
    join public.inv_movement_lines movement_line
      on movement_line.tenant_id = actual_row.tenant_id
     and movement_line.meta ->> 'batch_material_actual_id' = actual_row.id::text
    join public.inv_movements movement
      on movement.tenant_id = movement_line.tenant_id
     and movement.id = movement_line.movement_id
     and movement.status = 'posted'
     and movement.doc_type = 'production_issue'
    where actual_row.tenant_id = v_tenant
      and actual_row.batch_step_id = p_batch_step_id
      and not exists (
        select 1
        from batch_step_material_actual_input input_row
        where input_row.id = actual_row.id
      )
  ) then
    raise exception 'BSSMA032: posted material actual rows cannot be deleted';
  end if;

  if exists (
    select 1
    from mes.batch_material_actual actual_row
    join batch_step_material_actual_input input_row on input_row.id = actual_row.id
    join public.inv_movement_lines movement_line
      on movement_line.tenant_id = actual_row.tenant_id
     and movement_line.meta ->> 'batch_material_actual_id' = actual_row.id::text
    join public.inv_movements movement
      on movement.tenant_id = movement_line.tenant_id
     and movement.id = movement_line.movement_id
     and movement.status = 'posted'
     and movement.doc_type = 'production_issue'
    where actual_row.tenant_id = v_tenant
      and actual_row.batch_step_id = p_batch_step_id
      and (
        input_row.lot_id is distinct from actual_row.lot_id
        or input_row.actual_qty is distinct from actual_row.actual_qty
        or input_row.uom_id is distinct from actual_row.uom_id
        or input_row.planned_plan_id is distinct from actual_row.batch_material_plan_id
        or (input_row.material_id is not null and input_row.material_id is distinct from actual_row.material_id)
      )
  ) then
    raise exception 'BSSMA033: posted material actual inventory fields and plan link are immutable';
  end if;

  delete from mes.batch_material_actual actual_row
  where actual_row.tenant_id = v_tenant
    and actual_row.batch_step_id = p_batch_step_id
    and not exists (
      select 1
      from batch_step_material_actual_input input_row
      where input_row.id = actual_row.id
    );
  get diagnostics v_deleted_count = row_count;

  update mes.batch_material_actual actual_row
     set material_id = coalesce(input_row.material_id, lot_row.material_id),
         lot_id = input_row.lot_id,
         batch_material_plan_id = input_row.planned_plan_id,
         unplanned_reason = case
           when input_row.planned_plan_id is null
             then coalesce(input_row.note, 'Unplanned material consumption recorded by batch step')
           else null
         end,
         actual_qty = input_row.actual_qty,
         consumption_outcome = input_row.consumption_outcome,
         no_use_reason = input_row.no_use_reason,
         uom_id = input_row.uom_id,
         consumed_at = input_row.consumed_at,
         snapshot_json = jsonb_strip_nulls(input_row.snapshot_json || jsonb_build_object(
           'source_site_id', v_source_site_id,
           'source_equipment_id', input_row.source_equipment_id,
           'allocation_id', input_row.allocation_id,
           'plan_id', input_row.planned_plan_id,
           'consumption_class', case when input_row.planned_plan_id is null then 'unplanned' else 'planned' end
         )),
         note = input_row.note
    from batch_step_material_actual_input input_row
    left join public.lot lot_row
      on lot_row.tenant_id = v_tenant
     and lot_row.id = input_row.lot_id
   where actual_row.tenant_id = v_tenant
     and actual_row.batch_step_id = p_batch_step_id
     and actual_row.id = input_row.id;

  insert into mes.batch_material_actual (
    tenant_id,
    batch_id,
    batch_step_id,
    material_id,
    lot_id,
    batch_material_plan_id,
    unplanned_reason,
    actual_qty,
    consumption_outcome,
    no_use_reason,
    uom_id,
    consumed_at,
    snapshot_json,
    note,
    created_by
  )
  select
    v_tenant,
    v_batch_id,
    p_batch_step_id,
    coalesce(input_row.material_id, lot_row.material_id),
    input_row.lot_id,
    input_row.planned_plan_id,
    case
      when input_row.planned_plan_id is null
        then coalesce(input_row.note, 'Unplanned material consumption recorded by batch step')
      else null
    end,
    input_row.actual_qty,
    input_row.consumption_outcome,
    input_row.no_use_reason,
    input_row.uom_id,
    input_row.consumed_at,
    jsonb_strip_nulls(input_row.snapshot_json || jsonb_build_object(
      'source_site_id', v_source_site_id,
      'source_equipment_id', input_row.source_equipment_id,
      'allocation_id', input_row.allocation_id,
      'plan_id', input_row.planned_plan_id,
      'consumption_class', case when input_row.planned_plan_id is null then 'unplanned' else 'planned' end
    )),
    input_row.note,
    v_actor_user_id
  from batch_step_material_actual_input input_row
  left join public.lot lot_row
    on lot_row.tenant_id = v_tenant
   and lot_row.id = input_row.lot_id
  where input_row.id is null;

  select count(*)
    into v_saved_count
  from batch_step_material_actual_input;

  update mes.batch_step step
     set updated_by = v_actor_user_id,
         updated_at = now()
   where step.tenant_id = v_tenant
     and step.id = p_batch_step_id
  returning step.row_version into v_new_row_version;

  return jsonb_build_object(
    'batch_id', v_batch_id,
    'batch_step_id', p_batch_step_id,
    'saved_count', v_saved_count,
    'deleted_count', v_deleted_count,
    'row_version', v_new_row_version
  );
end;
$$;
revoke execute on function public.batch_step_save_material_actuals(uuid, jsonb) from public, anon;
grant execute on function public.batch_step_save_material_actuals(uuid, jsonb) to authenticated, service_role;
comment on function public.batch_step_save_material_actuals(uuid, jsonb) is '{"version":17}';
