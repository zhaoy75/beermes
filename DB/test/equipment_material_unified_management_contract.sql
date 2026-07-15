\set ON_ERROR_STOP on

begin;

\ir ../function/98_public.batch_step_save_material_actuals.sql
\ir ../function/111_public.equipment_material_read_models.sql
\ir ../function/114_public.equipment_material_unified_management.sql

do $$
declare
  v_definition text;
begin
  if obj_description('public._equipment_material_dispose_plan(uuid,jsonb,boolean)'::regprocedure, 'pg_proc') <> '{"version":1}' then
    raise exception 'unexpected equipment disposal plan version';
  end if;
  if obj_description('public.equipment_material_dispose_preview(jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.equipment_material_dispose_post(jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}' then
    raise exception 'unexpected equipment disposal command version';
  end if;
  if obj_description('public.batch_step_material_source_get(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}' then
    raise exception 'unexpected batch-step material source read-model version';
  end if;
  if obj_description('public.batch_step_save_material_actuals(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":17}'
     or obj_description('public.equipment_material_inventory_get(jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}' then
    raise exception 'unexpected material save/inventory read-model version';
  end if;

  select pg_get_functiondef('public._equipment_material_dispose_plan(uuid,jsonb,boolean)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_operation_lock' in lower(v_definition)) = 0
     or position('perform public._equipment_operation_lock' in lower(v_definition)) > position('perform public._lock_lots' in lower(v_definition))
     or position('perform public._lock_lots' in lower(v_definition)) = 0
     or position('perform public._lock_lots' in lower(v_definition)) > position('perform public._equipment_material_position_lock' in lower(v_definition)) then
    raise exception 'equipment disposal lock-order contract failed';
  end if;
  if position('disposal quantity exceeds unreserved source availability' in v_definition) = 0
     or position('movement time is before the source lot effective start time' in v_definition) = 0
     or position('disposal quantity supports at most six fractional digits' in v_definition) = 0 then
    raise exception 'equipment disposal preview blocker contract failed';
  end if;

  select pg_get_functiondef('public.equipment_material_dispose_post(jsonb)'::regprocedure)
    into v_definition;
  if position('''waste''' in v_definition) = 0
     or position('''CONSUME''::public.lot_edge_type' in v_definition) = 0
     or position('perform public._assert_equipment_material_decrease' in lower(v_definition)) = 0
     or position('perform public._raw_material_refresh_projection_locked' in lower(v_definition)) = 0
     or position('status = case when round(lot.qty - v_qty, 6) = 0 then ''consumed'' else ''active'' end' in v_definition) = 0 then
    raise exception 'equipment disposal ledger/lot reconciliation contract failed';
  end if;
  if position('request key was already used with a different disposal payload' in v_definition) = 0
     or position('disposal preview is stale' in v_definition) = 0
     or position('''source_batch_id'', v_batch_id' in v_definition) = 0 then
    raise exception 'equipment disposal idempotency contract failed';
  end if;

  select pg_get_functiondef('public.batch_step_material_source_get(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('''site_stock''' in v_definition) = 0
     or position('''equipment_unallocated''' in v_definition) = 0
     or position('''equipment_allocation''' in v_definition) = 0
     or position('all material actuals for one step must use one source site' in v_definition) = 0
     or position('selected UOM is not compatible with the material plan' in v_definition) = 0
     or position('suggested_qty' in v_definition) = 0
     or position('allocation.target_material_plan_id is null or allocation.target_material_plan_id = v_plan_id' in v_definition) = 0 then
    raise exception 'batch-step source candidate contract failed';
  end if;

  select pg_get_functiondef('public.batch_step_save_material_actuals(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('perform public._assert_equipment_material_decrease' in lower(v_definition)) = 0 then
    raise exception 'material-actual allocation-aware availability contract failed';
  end if;

  select pg_get_functiondef('public.equipment_material_inventory_get(jsonb)'::regprocedure)
    into v_definition;
  if position('p_filter ->> ''lot_id''' in v_definition) = 0
     or position('p_filter ->> ''uom_id''' in v_definition) = 0 then
    raise exception 'exact inventory-position filter contract failed';
  end if;

  if has_function_privilege('anon', 'public.equipment_material_dispose_post(jsonb)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.equipment_material_dispose_post(jsonb)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public._equipment_material_dispose_plan(uuid,jsonb,boolean)', 'EXECUTE') then
    raise exception 'equipment disposal function grants contract failed';
  end if;
end;
$$;

do $$
declare
  v_fixture record;
  v_qty numeric;
  v_preview jsonb;
  v_result jsonb;
  v_retry jsonb;
  v_lot_after numeric;
  v_lot_status text;
  v_position_after numeric;
begin
  select
    inventory.tenant_id,
    member.user_id,
    inventory.lot_id,
    inventory.site_id,
    inventory.equipment_id,
    inventory.uom_id,
    inventory.qty as position_qty,
    lot.qty as lot_qty,
    lot.batch_id as source_batch_id,
    coalesce(reserved.reserved_qty, 0) as reserved_qty
    into v_fixture
  from public.inv_inventory inventory
  join public.lot lot
    on lot.tenant_id = inventory.tenant_id
   and lot.id = inventory.lot_id
   and lot.status = 'active'
   and lot.qty > 0
   and coalesce(lot.produced_at, lot.created_at) <= now()
  join public.mst_equipment equipment
    on equipment.tenant_id = inventory.tenant_id
   and equipment.id = inventory.equipment_id
   and equipment.site_id = inventory.site_id
   and equipment.is_active = true
   and equipment.equipment_status in ('available', 'in_use')
   and equipment.record_status = 'active'
   and equipment.asset_lifecycle_status = 'active'
   and equipment.operational_condition = 'serviceable'
   and not equipment.legacy_state_review_required
  join public.tenant_members member
    on member.tenant_id = inventory.tenant_id
   and member.role::text in ('owner', 'admin')
  left join lateral (
    select coalesce(sum(greatest(allocation.allocated_qty - coalesce(consumption.consumed_qty, 0), 0)), 0) as reserved_qty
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
       and movement.status = 'posted'
      where line.tenant_id = allocation.tenant_id
        and line.meta ->> 'allocation_id' = allocation.id::text
    ) consumption on true
    where allocation.tenant_id = inventory.tenant_id
      and allocation.source_lot_id = inventory.lot_id
      and allocation.source_site_id = inventory.site_id
      and allocation.source_equipment_id = inventory.equipment_id
      and allocation.uom_id = inventory.uom_id
      and allocation.status = 'active'
      and (allocation.expires_at is null or allocation.expires_at > now())
  ) reserved on true
  where inventory.equipment_id is not null
    and inventory.qty - coalesce(reserved.reserved_qty, 0) > 0
  order by inventory.qty desc
  limit 1;

  if not found then
    raise notice 'equipment material disposal runtime contract skipped: suitable local fixture not found';
    return;
  end if;

  perform set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', v_fixture.user_id,
      'app_metadata', jsonb_build_object('tenant_id', v_fixture.tenant_id)
    )::text,
    true
  );

  v_qty := round(least(v_fixture.position_qty - v_fixture.reserved_qty, v_fixture.lot_qty, 0.001), 6);
  if v_qty <= 0 then
    raise notice 'equipment material disposal runtime contract skipped: fixture quantity is below canonical precision';
    return;
  end if;

  begin
    perform public.equipment_material_dispose_preview(jsonb_build_object(
      'request_key', 'contract-disposal-precision-' || txid_current(),
      'source_lot_id', v_fixture.lot_id,
      'source_site_id', v_fixture.site_id,
      'source_equipment_id', v_fixture.equipment_id,
      'uom_id', v_fixture.uom_id,
      'qty', 0.0000001,
      'movement_at', now(),
      'reason_code', 'process_loss',
      'reason', 'precision rejection contract test'
    ));
    raise exception 'equipment disposal accepted more than six fractional digits';
  exception
    when others then
      if position('EMD017' in sqlerrm) = 0 then
        raise;
      end if;
  end;

  if not exists (
    select 1
    from jsonb_array_elements(coalesce((public.equipment_material_inventory_get(jsonb_build_object(
      'lot_id', v_fixture.lot_id,
      'site_id', v_fixture.site_id,
      'equipment_id', v_fixture.equipment_id,
      'uom_id', v_fixture.uom_id,
      'limit', 1
    ))) -> 'rows', '[]'::jsonb)) row_value
    where row_value ->> 'lot_id' = v_fixture.lot_id::text
      and row_value ->> 'site_id' = v_fixture.site_id::text
      and row_value ->> 'equipment_id' = v_fixture.equipment_id::text
      and row_value ->> 'uom_id' = v_fixture.uom_id::text
  ) then
    raise exception 'exact equipment inventory position lookup contract failed';
  end if;
  v_preview := public.equipment_material_dispose_preview(jsonb_build_object(
    'request_key', 'contract-disposal-' || txid_current(),
    'source_lot_id', v_fixture.lot_id,
    'source_site_id', v_fixture.site_id,
    'source_equipment_id', v_fixture.equipment_id,
    'uom_id', v_fixture.uom_id,
    'qty', v_qty,
    'movement_at', now(),
    'reason_code', 'process_loss',
    'reason', 'rollback-only contract test'
  ));
  if coalesce((v_preview ->> 'can_post')::boolean, false) <> true then
    raise exception 'equipment disposal preview unexpectedly blocked: %', v_preview -> 'blockers';
  end if;

  v_result := public.equipment_material_dispose_post(
    (v_preview -> 'normalized_request') || jsonb_build_object(
      'request_key', 'contract-disposal-' || txid_current(),
      'expected_plan_hash', v_preview ->> 'plan_hash'
    )
  );

  select lot.qty, lot.status
    into v_lot_after, v_lot_status
  from public.lot lot
  where lot.tenant_id = v_fixture.tenant_id
    and lot.id = v_fixture.lot_id;
  if v_lot_after <> round(v_fixture.lot_qty - v_qty, 6)
     or v_lot_status <> (case when round(v_fixture.lot_qty - v_qty, 6) = 0 then 'consumed' else 'active' end) then
    raise exception 'equipment disposal lot quantity/status contract failed';
  end if;

  select coalesce(sum(inventory.qty), 0)
    into v_position_after
  from public.inv_inventory inventory
  where inventory.tenant_id = v_fixture.tenant_id
    and inventory.lot_id = v_fixture.lot_id
    and inventory.site_id = v_fixture.site_id
    and inventory.equipment_id = v_fixture.equipment_id
    and inventory.uom_id = v_fixture.uom_id;
  if v_position_after <> round(v_fixture.position_qty - v_qty, 6) then
    raise exception 'equipment disposal projection reconciliation contract failed';
  end if;

  if not exists (
    select 1
    from public.inv_movements movement
    join public.lot_edge edge
      on edge.tenant_id = movement.tenant_id
     and edge.movement_id = movement.id
    where movement.tenant_id = v_fixture.tenant_id
      and movement.id = (v_result ->> 'movement_id')::uuid
      and movement.doc_type = 'waste'
      and movement.meta ->> 'schema_code' = 'equipment_material_disposal_v1'
      and edge.edge_type = 'CONSUME'
      and edge.from_lot_id = v_fixture.lot_id
      and edge.to_lot_id is null
      and exists (
        select 1
        from public.inv_movement_lines line
        where line.tenant_id = movement.tenant_id
          and line.movement_id = movement.id
          and line.batch_id is null
          and line.qty = v_qty
          and line.meta ->> 'source_batch_id' is not distinct from v_fixture.source_batch_id::text
      )
  ) then
    raise exception 'equipment disposal movement/edge contract failed';
  end if;

  v_retry := public.equipment_material_dispose_post(
    (v_preview -> 'normalized_request') || jsonb_build_object(
      'request_key', 'contract-disposal-' || txid_current(),
      'expected_plan_hash', v_preview ->> 'plan_hash'
    )
  );
  if coalesce((v_retry ->> 'reused_existing_request')::boolean, false) <> true
     or v_retry ->> 'movement_id' <> v_result ->> 'movement_id' then
    raise exception 'equipment disposal retry contract failed';
  end if;
end;
$$;

rollback;
