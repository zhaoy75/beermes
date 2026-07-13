\set ON_ERROR_STOP on

begin;

\ir ../ddl/lot.sql
\ir ../ddl/mes_equipment_material_allocation.sql
\ir ../function/44_public.product_move.sql
\ir ../function/48_public.product_move_rollback.sql
\ir ../function/67_public.inventory_lot_void.sql
\ir ../function/72_public.batch_step_complete_backflush.sql
\ir ../function/86_public._batch_delete_rollback_plan.sql
\ir ../function/94_public.raw_material_transactional_commands.sql
\ir ../function/98_public.batch_step_save_material_actuals.sql
\ir ../function/100_public.batch_step_post_inventory_outputs.sql
\ir ../function/109_public.equipment_material_position.sql
\ir ../function/110_public.equipment_material_commands.sql
\ir ../function/111_public.equipment_material_read_models.sql
\ir ../function/112_public.equipment_operations_foundation.sql
\ir ../function/113_public.batch_step_inventory_outputs_rollback.sql
\ir ../function/88_public.batch_delete_rollback_execute.sql

do $$
declare
  v_definition text;
begin
  select pg_get_functiondef('public.product_move(jsonb)'::regprocedure)
    into v_definition;
  if position('equipment_id is null' in lower(v_definition)) = 0 then
    raise exception 'equipment compatibility contract failed for product_move';
  end if;

  select pg_get_functiondef('public.product_move_rollback(jsonb)'::regprocedure)
    into v_definition;
  if position('equipment_id is null' in lower(v_definition)) = 0
     or position('equipment_material_movement_v1' in v_definition) = 0 then
    raise exception 'equipment compatibility contract failed for product_move_rollback';
  end if;

  if obj_description('public.product_move(jsonb)'::regprocedure, 'pg_proc') <> '{"version":11}' then
    raise exception 'unexpected product_move function version';
  end if;
  if obj_description('public.product_move_rollback(jsonb)'::regprocedure, 'pg_proc') <> '{"version":5}' then
    raise exception 'unexpected product_move_rollback function version';
  end if;

  select pg_get_functiondef('public._equipment_material_transfer_plan(uuid,jsonb,boolean)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_operation_lock' in lower(v_definition)) = 0
     or position('perform public._equipment_operation_lock' in lower(v_definition)) > position('perform public._lock_lots' in lower(v_definition))
     or position('perform public._lock_lots' in lower(v_definition)) = 0
     or position('perform public._lock_lots' in lower(v_definition)) > position('perform public._equipment_material_position_lock' in lower(v_definition)) then
    raise exception 'transfer lock-order contract failed';
  end if;

  select pg_get_functiondef('public.equipment_material_allocation_release(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_operation_lock' in lower(v_definition)) = 0
     or position('perform public._equipment_operation_lock' in lower(v_definition)) > position('perform public._lock_lots' in lower(v_definition))
     or position('perform public._lock_lots' in lower(v_definition)) = 0
     or position('perform public._lock_lots' in lower(v_definition)) > position('perform public._equipment_material_position_lock_only' in lower(v_definition))
     or position('perform public._equipment_material_position_lock_only' in lower(v_definition)) > position('for update' in lower(v_definition))
     or obj_description('public.equipment_material_allocation_release(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":4}' then
    raise exception 'allocation release lock-order contract failed';
  end if;

  select pg_get_functiondef('public.equipment_material_movement_reverse(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_operation_lock' in lower(v_definition)) = 0
     or position('perform public._equipment_operation_lock' in lower(v_definition)) > position('perform public._lock_lots' in lower(v_definition))
     or position('perform public._lock_lots' in lower(v_definition)) = 0
     or position('perform public._lock_lots' in lower(v_definition)) > position('perform public._equipment_material_position_lock' in lower(v_definition)) then
    raise exception 'reversal lock-order contract failed';
  end if;

  if not exists (
    select 1
    from pg_indexes
    where schemaname = 'mes'
      and tablename = 'equipment_material_allocation'
      and indexname = 'equipment_material_allocation_terminal_request_uq'
  ) then
    raise exception 'allocation terminal request uniqueness contract failed';
  end if;

  select pg_get_functiondef('public.batch_step_post_inventory_outputs(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('BSIO019:' in v_definition) = 0
     or position('BSIO020:' in v_definition) = 0
     or position('BSIO022:' in v_definition) = 0 then
    raise exception 'equipment-required output policy contract failed';
  end if;

  select pg_get_functiondef('public._batch_delete_rollback_plan(uuid)'::regprocedure)
    into v_definition;
  if position('batch_step_intermediate_receipt' in v_definition) = 0
     or position('batch_step_inventory_outputs_rollback' in v_definition) = 0
     or position('missing_intermediate_output_lot_edge' in v_definition) = 0
     or obj_description('public._batch_delete_rollback_plan(uuid)'::regprocedure, 'pg_proc') <> '{"version":8}' then
    raise exception 'intermediate-output batch-delete classification contract failed';
  end if;

  select pg_get_functiondef('public.batch_step_inventory_outputs_rollback(jsonb)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_operation_lock' in lower(v_definition)) = 0
     or position('perform public._lock_lots' in lower(v_definition)) = 0
     or position('rollback blocked by downstream movement' in lower(v_definition)) = 0
     or position('produced lot inventory is insufficient' in lower(v_definition)) = 0
     or position('src_equipment_id' in lower(v_definition)) = 0
     or position('for v_output in' in lower(v_definition)) = 0
     or obj_description('public.batch_step_inventory_outputs_rollback(jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}' then
    raise exception 'intermediate-output multi-lot rollback contract failed';
  end if;

  select pg_get_functiondef('public.batch_delete_rollback_execute(uuid,text,text)'::regprocedure)
    into v_definition;
  if position('batch_step_inventory_outputs_rollback' in v_definition) = 0
     or obj_description('public.batch_delete_rollback_execute(uuid,text,text)'::regprocedure, 'pg_proc') <> '{"version":4}' then
    raise exception 'intermediate-output batch-delete execution contract failed';
  end if;

  select pg_get_functiondef('public._equipment_material_transfer_plan(uuid,jsonb,boolean)'::regprocedure)
    into v_definition;
  if position('EMT019' in v_definition) = 0
     or position('EMT020' in v_definition) = 0 then
    raise exception 'tank type/reservation transfer policy contract failed';
  end if;

  select pg_get_functiondef('public._assert_equipment_material_decrease(uuid,uuid,uuid,uuid,uuid,numeric,uuid,uuid,uuid,uuid)'::regprocedure)
    into v_definition;
  if position('EMP013:' in v_definition) = 0
     or position('equipment_status' in v_definition) = 0 then
    raise exception 'source equipment lifecycle guard contract failed';
  end if;

  select pg_get_functiondef('public.equipment_material_movement_reverse(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('EMR013' in v_definition) = 0
     or position('EMR014' in v_definition) = 0
     or position('EMR015' in v_definition) = 0 then
    raise exception 'reversal return equipment policy contract failed';
  end if;
end;
$$;

do $$
declare
  v_fixture record;
  v_initial_on_hand numeric;
  v_allocation_result jsonb;
  v_allocation_id uuid;
  v_expired_allocation_id uuid;
  v_batch_delete_plan jsonb;
  v_transfer_doc jsonb;
  v_transfer_preview jsonb;
  v_transfer_result jsonb;
  v_transfer_id uuid;
  v_blocked_preview jsonb;
  v_reservation_id uuid;
  v_reverse_preview jsonb;
  v_reverse_doc jsonb;
  v_reverse_result jsonb;
  v_after jsonb;
begin
  select
    inventory.tenant_id,
    member.user_id,
    inventory.lot_id,
    inventory.site_id,
    inventory.equipment_id as source_equipment_id,
    inventory.uom_id,
    inventory.qty,
    source_lot.batch_id as source_batch_id,
    source_equipment.equipment_status as source_equipment_status,
    target_step.batch_id as target_batch_id,
    target_step.id as target_step_id,
    destination.id as destination_equipment_id
    into v_fixture
  from public.inv_inventory inventory
  join public.lot source_lot
    on source_lot.tenant_id = inventory.tenant_id
   and source_lot.id = inventory.lot_id
   and source_lot.batch_id is not null
  join public.mst_equipment source_equipment
    on source_equipment.tenant_id = inventory.tenant_id
   and source_equipment.id = inventory.equipment_id
   and source_equipment.site_id = inventory.site_id
   and source_equipment.is_active = true
   and source_equipment.equipment_status in ('available', 'in_use')
  join public.mst_equipment_tank source_tank
    on source_tank.equipment_id = source_equipment.id
  join public.tenant_members member
    on member.tenant_id = inventory.tenant_id
   and member.role::text in ('owner', 'admin')
  join lateral (
    select step.id, step.batch_id
    from mes.batch_step step
    join public.mes_batches target_batch
      on target_batch.tenant_id = step.tenant_id
     and target_batch.id = step.batch_id
     and target_batch.archived_at is null
     and target_batch.id <> source_lot.batch_id
    where step.tenant_id = inventory.tenant_id
    order by step.step_no, step.id
    limit 1
  ) target_step on true
  join lateral (
    select equipment.id
    from public.mst_equipment equipment
    join public.mst_equipment_tank tank
      on tank.equipment_id = equipment.id
    where equipment.tenant_id = inventory.tenant_id
      and equipment.site_id = inventory.site_id
      and equipment.id <> inventory.equipment_id
      and equipment.is_active = true
      and equipment.equipment_status in ('available', 'in_use')
      and not exists (
        select 1
        from public.inv_inventory occupied
        where occupied.tenant_id = equipment.tenant_id
          and occupied.site_id = equipment.site_id
          and occupied.equipment_id = equipment.id
          and occupied.qty > 0
      )
    order by equipment.id
    limit 1
  ) destination on true
  where inventory.equipment_id is not null
    and inventory.qty >= 2
    and not exists (
      select 1
      from mes.equipment_reservation reservation
      where reservation.tenant_id = inventory.tenant_id
        and reservation.equipment_id = inventory.equipment_id
        and reservation.exclusive_use = true
        and reservation.status in ('reserved', 'confirmed', 'in_progress')
        and reservation.start_at <= now()
        and reservation.end_at > now()
    )
  order by inventory.qty desc
  limit 1;

  if not found then
    raise notice 'equipment material runtime contract skipped: suitable local fixture not found';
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
  v_initial_on_hand := v_fixture.qty;

  v_allocation_result := public.equipment_material_allocation_save(jsonb_build_object(
    'request_key', 'contract-allocation-' || txid_current(),
    'allocation_kind', 'next_step',
    'source_lot_id', v_fixture.lot_id,
    'source_site_id', v_fixture.site_id,
    'source_equipment_id', v_fixture.source_equipment_id,
    'uom_id', v_fixture.uom_id,
    'qty', 1,
    'target_batch_id', v_fixture.target_batch_id,
    'target_batch_step_id', v_fixture.target_step_id,
    'notes', 'rollback-only contract test'
  ));
  v_allocation_id := (v_allocation_result -> 'allocation' ->> 'id')::uuid;
  if v_allocation_id is null or coalesce((v_allocation_result ->> 'reused_existing_request')::boolean, true) then
    raise exception 'allocation create contract failed';
  end if;

  v_allocation_result := public.equipment_material_allocation_save(jsonb_build_object(
    'request_key', 'contract-allocation-' || txid_current(),
    'allocation_kind', 'next_step',
    'source_lot_id', v_fixture.lot_id,
    'source_site_id', v_fixture.site_id,
    'source_equipment_id', v_fixture.source_equipment_id,
    'uom_id', v_fixture.uom_id,
    'qty', 1,
    'target_batch_id', v_fixture.target_batch_id,
    'target_batch_step_id', v_fixture.target_step_id,
    'notes', 'rollback-only contract test'
  ));
  if coalesce((v_allocation_result ->> 'reused_existing_request')::boolean, false) <> true then
    raise exception 'allocation idempotency contract failed';
  end if;

  v_batch_delete_plan := public._batch_delete_rollback_plan(v_fixture.source_batch_id);
  if not exists (
    select 1
    from jsonb_array_elements(coalesce(v_batch_delete_plan -> 'blockers', '[]'::jsonb)) blocker(value)
    where blocker.value ->> 'reason' = 'active_equipment_material_allocations'
  ) then
    raise exception 'source allocation batch-delete blocker contract failed';
  end if;

  update public.mst_equipment
     set equipment_status = 'cleaning'
   where tenant_id = v_fixture.tenant_id
     and id = v_fixture.source_equipment_id;
  begin
    perform public._assert_equipment_material_decrease(
      v_fixture.tenant_id,
      v_fixture.lot_id,
      v_fixture.site_id,
      v_fixture.source_equipment_id,
      v_fixture.uom_id,
      0.1,
      null,
      null,
      null,
      null
    );
    raise exception 'cleaning source equipment was accepted';
  exception
    when others then
      if position('EMP013:' in sqlerrm) = 0 then
        raise;
      end if;
  end;
  update public.mst_equipment
     set equipment_status = v_fixture.source_equipment_status
   where tenant_id = v_fixture.tenant_id
     and id = v_fixture.source_equipment_id;

  begin
    update public.mes_batches
       set archived_at = now(),
           archive_reason = 'rollback-only contract test'
     where tenant_id = v_fixture.tenant_id
       and id = v_fixture.target_batch_id;
    perform public.equipment_material_allocation_save(jsonb_build_object(
      'request_key', 'contract-archived-target-' || txid_current(),
      'allocation_kind', 'next_step',
      'source_lot_id', v_fixture.lot_id,
      'source_site_id', v_fixture.site_id,
      'source_equipment_id', v_fixture.source_equipment_id,
      'uom_id', v_fixture.uom_id,
      'qty', 0.1,
      'target_batch_id', v_fixture.target_batch_id,
      'target_batch_step_id', v_fixture.target_step_id
    ));
    raise exception 'archived allocation target was accepted';
  exception
    when others then
      if position('BLB003:' in sqlerrm) = 0 then
        raise;
      end if;
  end;

  v_batch_delete_plan := public._batch_delete_rollback_plan(v_fixture.target_batch_id);
  if not exists (
    select 1
    from jsonb_array_elements(coalesce(v_batch_delete_plan -> 'blockers', '[]'::jsonb)) blocker(value)
    where blocker.value ->> 'reason' = 'active_equipment_material_allocations'
  ) then
    raise exception 'active allocation batch-delete blocker contract failed';
  end if;

  v_transfer_doc := jsonb_build_object(
    'request_key', 'contract-transfer-' || txid_current(),
    'source_lot_id', v_fixture.lot_id,
    'source_site_id', v_fixture.site_id,
    'source_equipment_id', v_fixture.source_equipment_id,
    'destination_site_id', v_fixture.site_id,
    'destination_equipment_id', v_fixture.destination_equipment_id,
    'uom_id', v_fixture.uom_id,
    'qty', 1,
    'movement_at', clock_timestamp(),
    'reason', 'rollback-only contract test'
  );
  v_transfer_preview := public.equipment_material_transfer_preview(v_transfer_doc);
  if coalesce((v_transfer_preview ->> 'can_post')::boolean, false) <> true then
    raise exception 'transfer preview contract failed: %', v_transfer_preview -> 'blockers';
  end if;

  insert into mes.equipment_reservation (
    tenant_id,
    site_id,
    equipment_id,
    reservation_type,
    start_at,
    end_at,
    status,
    exclusive_use,
    note
  ) values (
    v_fixture.tenant_id,
    v_fixture.site_id,
    v_fixture.destination_equipment_id,
    'maintenance',
    now() - interval '1 hour',
    now() + interval '1 hour',
    'reserved',
    true,
    'rollback-only contract test'
  )
  returning id into v_reservation_id;

  v_blocked_preview := public.equipment_material_transfer_preview(v_transfer_doc);
  if not exists (
    select 1
    from jsonb_array_elements(coalesce(v_blocked_preview -> 'blockers', '[]'::jsonb)) blocker(value)
    where blocker.value ->> 'code' = 'EMT020'
  ) then
    raise exception 'exclusive reservation blocker contract failed: %', v_blocked_preview;
  end if;

  delete from mes.equipment_reservation
  where id = v_reservation_id;

  v_blocked_preview := public.equipment_material_transfer_preview(
    v_transfer_doc || jsonb_build_object(
      'request_key', 'contract-capacity-' || txid_current(),
      'qty', v_fixture.qty * 100000
    )
  );
  if not exists (
    select 1
    from jsonb_array_elements(coalesce(v_blocked_preview -> 'blockers', '[]'::jsonb)) blocker(value)
    where blocker.value ->> 'code' = 'EMT014'
  ) then
    raise exception 'tank capacity blocker contract failed: %', v_blocked_preview;
  end if;

  begin
    perform public.equipment_material_transfer_post(
      v_transfer_doc || jsonb_build_object('expected_plan_hash', 'stale-contract-plan')
    );
    raise exception 'stale transfer preview was accepted';
  exception
    when others then
      if position('EMT018:' in sqlerrm) = 0 then
        raise;
      end if;
  end;

  v_transfer_result := public.equipment_material_transfer_post(
    v_transfer_doc || jsonb_build_object('expected_plan_hash', v_transfer_preview ->> 'plan_hash')
  );
  v_transfer_id := (v_transfer_result ->> 'movement_id')::uuid;
  if v_transfer_id is null or coalesce((v_transfer_result ->> 'reused_existing_request')::boolean, true) then
    raise exception 'transfer post contract failed';
  end if;

  v_transfer_result := public.equipment_material_transfer_post(
    v_transfer_doc || jsonb_build_object('expected_plan_hash', v_transfer_preview ->> 'plan_hash')
  );
  if coalesce((v_transfer_result ->> 'reused_existing_request')::boolean, false) <> true then
    raise exception 'transfer idempotency contract failed';
  end if;

  update public.mst_equipment
     set equipment_status = 'cleaning'
   where tenant_id = v_fixture.tenant_id
     and id = v_fixture.source_equipment_id;
  v_blocked_preview := public.equipment_material_movement_reverse(v_transfer_id, '{}'::jsonb);
  if not exists (
    select 1
    from jsonb_array_elements(coalesce(v_blocked_preview -> 'blockers', '[]'::jsonb)) blocker(value)
    where blocker.value ->> 'code' = 'EMR013'
  ) then
    raise exception 'reversal equipment status blocker contract failed: %', v_blocked_preview;
  end if;
  update public.mst_equipment
     set equipment_status = v_fixture.source_equipment_status
   where tenant_id = v_fixture.tenant_id
     and id = v_fixture.source_equipment_id;

  begin
    delete from public.mst_equipment_tank
    where equipment_id = v_fixture.source_equipment_id;
    v_blocked_preview := public.equipment_material_movement_reverse(v_transfer_id, '{}'::jsonb);
    if not exists (
      select 1
      from jsonb_array_elements(coalesce(v_blocked_preview -> 'blockers', '[]'::jsonb)) blocker(value)
      where blocker.value ->> 'code' = 'EMR014'
    ) then
      raise exception 'reversal non-tank blocker contract failed: %', v_blocked_preview;
    end if;
    raise exception 'rollback non-tank contract fixture';
  exception
    when others then
      if sqlerrm <> 'rollback non-tank contract fixture' then
        raise;
      end if;
  end;

  insert into mes.equipment_reservation (
    tenant_id, site_id, equipment_id, reservation_type,
    start_at, end_at, status, exclusive_use, note
  ) values (
    v_fixture.tenant_id, v_fixture.site_id, v_fixture.source_equipment_id, 'maintenance',
    now() - interval '1 hour', now() + interval '1 hour', 'reserved', true,
    'rollback-only reversal contract test'
  )
  returning id into v_reservation_id;
  v_blocked_preview := public.equipment_material_movement_reverse(v_transfer_id, '{}'::jsonb);
  if not exists (
    select 1
    from jsonb_array_elements(coalesce(v_blocked_preview -> 'blockers', '[]'::jsonb)) blocker(value)
    where blocker.value ->> 'code' = 'EMR015'
  ) then
    raise exception 'reversal reservation blocker contract failed: %', v_blocked_preview;
  end if;
  delete from mes.equipment_reservation where id = v_reservation_id;

  v_reverse_preview := public.equipment_material_movement_reverse(v_transfer_id, '{}'::jsonb);
  if coalesce((v_reverse_preview ->> 'can_reverse')::boolean, false) <> true then
    raise exception 'reversal preview contract failed: %', v_reverse_preview -> 'blockers';
  end if;

  v_reverse_doc := jsonb_build_object(
    'request_key', 'contract-reversal-' || txid_current(),
    'expected_plan_hash', v_reverse_preview ->> 'plan_hash',
    'reason', 'rollback-only contract test'
  );
  v_reverse_result := public.equipment_material_movement_reverse(v_transfer_id, v_reverse_doc);
  if coalesce((v_reverse_result ->> 'reused_existing_request')::boolean, true) then
    raise exception 'reversal execution contract failed';
  end if;

  v_reverse_result := public.equipment_material_movement_reverse(v_transfer_id, v_reverse_doc);
  if coalesce((v_reverse_result ->> 'reused_existing_request')::boolean, false) <> true then
    raise exception 'reversal idempotency contract failed';
  end if;

  v_allocation_result := public.equipment_material_allocation_release(
    v_allocation_id,
    jsonb_build_object(
      'request_key', 'contract-release-' || txid_current(),
      'action', 'released',
      'reason', 'rollback-only contract test'
    )
  );
  if (v_allocation_result -> 'allocation' ->> 'status') <> 'released' then
    raise exception 'allocation release contract failed';
  end if;

  v_allocation_result := public.equipment_material_allocation_release(
    v_allocation_id,
    jsonb_build_object(
      'request_key', 'contract-release-' || txid_current(),
      'action', 'released',
      'reason', 'rollback-only contract test'
    )
  );
  if coalesce((v_allocation_result ->> 'reused_existing_request')::boolean, false) <> true then
    raise exception 'allocation release idempotency contract failed';
  end if;

  v_allocation_result := public.equipment_material_allocation_save(jsonb_build_object(
    'request_key', 'contract-expired-allocation-' || txid_current(),
    'allocation_kind', 'next_step',
    'source_lot_id', v_fixture.lot_id,
    'source_site_id', v_fixture.site_id,
    'source_equipment_id', v_fixture.source_equipment_id,
    'uom_id', v_fixture.uom_id,
    'qty', 0.5,
    'target_batch_id', v_fixture.target_batch_id,
    'target_batch_step_id', v_fixture.target_step_id,
    'expires_at', now() + interval '1 hour'
  ));
  v_expired_allocation_id := (v_allocation_result -> 'allocation' ->> 'id')::uuid;
  update mes.equipment_material_allocation
     set expires_at = now() - interval '1 minute'
   where id = v_expired_allocation_id;

  v_allocation_result := public.equipment_material_allocation_get(jsonb_build_object(
    'source_equipment_id', v_fixture.source_equipment_id,
    'status', 'open'
  ));
  if not exists (
    select 1
    from jsonb_array_elements(coalesce(v_allocation_result -> 'rows', '[]'::jsonb)) allocation(value)
    where allocation.value ->> 'id' = v_expired_allocation_id::text
      and allocation.value ->> 'status' = 'expired'
  ) then
    raise exception 'expired allocation visibility contract failed';
  end if;

  begin
    perform public.equipment_material_allocation_release(
      v_expired_allocation_id,
      jsonb_build_object(
        'request_key', 'contract-release-' || txid_current(),
        'action', 'released',
        'reason', 'conflicting release payload'
      )
    );
    raise exception 'duplicate terminal request key was accepted';
  exception
    when others then
      if position('EMA018:' in sqlerrm) = 0 then
        raise;
      end if;
  end;

  v_batch_delete_plan := public._batch_delete_rollback_plan(v_fixture.target_batch_id);
  if exists (
    select 1
    from jsonb_array_elements(coalesce(v_batch_delete_plan -> 'blockers', '[]'::jsonb)) blocker(value)
    where blocker.value ->> 'reason' = 'active_equipment_material_allocations'
  ) then
    raise exception 'released allocation still blocks batch deletion contract';
  end if;

  perform public.equipment_material_allocation_release(
    v_expired_allocation_id,
    jsonb_build_object(
      'request_key', 'contract-expired-release-' || txid_current(),
      'action', 'released',
      'reason', 'rollback-only expired allocation cleanup'
    )
  );

  v_after := public._equipment_material_position_availability(
    v_fixture.tenant_id,
    v_fixture.lot_id,
    v_fixture.site_id,
    v_fixture.source_equipment_id,
    v_fixture.uom_id
  );
  if (v_after ->> 'on_hand_qty')::numeric <> v_initial_on_hand
     or (v_after ->> 'reserved_qty')::numeric <> 0 then
    raise exception 'transfer/reversal inventory restoration contract failed: %', v_after;
  end if;
end;
$$;

rollback;
