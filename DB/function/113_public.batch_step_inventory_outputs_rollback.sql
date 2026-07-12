create or replace function public.batch_step_inventory_outputs_rollback(p_doc jsonb)
returns uuid
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_target_movement_id uuid;
  v_target_status text;
  v_target_meta jsonb;
  v_target_dest_site_id uuid;
  v_target_movement_at timestamptz;
  v_requested_movement_at timestamptz;
  v_movement_at timestamptz;
  v_movement_at_adjusted boolean := false;
  v_doc_no text;
  v_reason text;
  v_notes text;
  v_meta jsonb;
  v_idempotency_key text;
  v_rollback_movement_id uuid;
  v_rollback_line_id uuid;
  v_line_no integer := 0;
  v_output record;
  v_inventory_qty numeric;
  v_remaining_qty numeric;
begin
  if p_doc is null then
    raise exception 'BSOR001: p_doc is required';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_target_movement_id := nullif(btrim(coalesce(p_doc ->> 'intermediate_output_movement_id', '')), '')::uuid;
  v_doc_no := nullif(btrim(coalesce(p_doc ->> 'doc_no', '')), '');
  v_requested_movement_at := nullif(p_doc ->> 'movement_at', '')::timestamptz;
  v_movement_at := coalesce(v_requested_movement_at, now());
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  v_notes := nullif(btrim(coalesce(p_doc ->> 'notes', '')), '');
  v_meta := coalesce(p_doc -> 'meta', '{}'::jsonb);
  v_idempotency_key := nullif(btrim(coalesce(v_meta ->> 'idempotency_key', '')), '');

  if v_doc_no is null or v_target_movement_id is null then
    raise exception 'BSOR001: missing required field';
  end if;

  if v_idempotency_key is not null then
    select movement.id
      into v_rollback_movement_id
    from public.inv_movements movement
    where movement.tenant_id = v_tenant
      and movement.doc_type = 'adjustment'::public.inv_doc_type
      and movement.meta ->> 'idempotency_key' = v_idempotency_key
      and movement.meta ->> 'movement_intent' = 'BATCH_STEP_INTERMEDIATE_OUTPUT_ROLLBACK'
    order by movement.created_at desc, movement.id
    limit 1;

    if v_rollback_movement_id is not null then
      return v_rollback_movement_id;
    end if;
  end if;

  select movement.status, movement.meta, movement.dest_site_id, movement.movement_at
    into v_target_status, v_target_meta, v_target_dest_site_id, v_target_movement_at
  from public.inv_movements movement
  where movement.tenant_id = v_tenant
    and movement.id = v_target_movement_id
  for update;

  if not found then
    raise exception 'BSOR002: target intermediate-output movement not found';
  end if;
  if v_target_status <> 'posted' then
    raise exception 'BSOR003: target movement is not posted';
  end if;
  if v_target_meta ->> 'source' <> 'batch_step_intermediate_receipt' then
    raise exception 'BSOR003: target movement is not a batch-step intermediate receipt';
  end if;
  if nullif(v_target_meta ->> 'reversed_by_movement_id', '') is not null then
    raise exception 'BSOR003: target movement is already rolled back';
  end if;
  if v_target_dest_site_id is null then
    raise exception 'BSOR004: target destination site is missing';
  end if;

  if not exists (
    select 1
    from public.lot_edge edge
    where edge.tenant_id = v_tenant
      and edge.movement_id = v_target_movement_id
      and edge.edge_type = 'PRODUCE'::public.lot_edge_type
      and edge.from_lot_id is null
      and edge.to_lot_id is not null
  ) then
    raise exception 'BSOR004: target produced lots are missing';
  end if;

  perform public._equipment_operation_lock(array(
    select distinct line.dst_equipment_id
    from public.inv_movement_lines line
    where line.tenant_id = v_tenant
      and line.movement_id = v_target_movement_id
      and line.dst_equipment_id is not null
  ));

  perform public._lock_lots(array(
    select distinct edge.to_lot_id
    from public.lot_edge edge
    where edge.tenant_id = v_tenant
      and edge.movement_id = v_target_movement_id
      and edge.edge_type = 'PRODUCE'::public.lot_edge_type
      and edge.from_lot_id is null
      and edge.to_lot_id is not null
  ));

  if exists (
    select 1
    from public.lot_edge produced
    join public.lot_edge downstream_edge
      on downstream_edge.tenant_id = produced.tenant_id
     and downstream_edge.from_lot_id = produced.to_lot_id
     and downstream_edge.movement_id <> v_target_movement_id
    join public.inv_movements downstream_movement
      on downstream_movement.tenant_id = downstream_edge.tenant_id
     and downstream_movement.id = downstream_edge.movement_id
    where produced.tenant_id = v_tenant
      and produced.movement_id = v_target_movement_id
      and produced.edge_type = 'PRODUCE'::public.lot_edge_type
      and downstream_movement.status <> 'void'
  ) then
    raise exception 'BSOR005: rollback blocked by downstream movement';
  end if;

  if exists (
    select 1
    from public.lot_edge produced
    join public.inv_movement_lines downstream_line
      on downstream_line.tenant_id = produced.tenant_id
     and downstream_line.lot_id = produced.to_lot_id
     and downstream_line.movement_id <> v_target_movement_id
    join public.inv_movements downstream_movement
      on downstream_movement.tenant_id = downstream_line.tenant_id
     and downstream_movement.id = downstream_line.movement_id
    where produced.tenant_id = v_tenant
      and produced.movement_id = v_target_movement_id
      and produced.edge_type = 'PRODUCE'::public.lot_edge_type
      and downstream_movement.status <> 'void'
  ) then
    raise exception 'BSOR005: rollback blocked by downstream movement line';
  end if;

  for v_output in
    select
      edge.to_lot_id as lot_id,
      edge.qty,
      edge.uom_id,
      line.material_id,
      line.batch_id,
      line.dst_equipment_id,
      line.line_no,
      lot.qty as lot_qty
    from public.lot_edge edge
    join public.inv_movement_lines line
      on line.tenant_id = edge.tenant_id
     and line.id = edge.movement_line_id
     and line.movement_id = edge.movement_id
    join public.lot lot
      on lot.tenant_id = edge.tenant_id
     and lot.id = edge.to_lot_id
    where edge.tenant_id = v_tenant
      and edge.movement_id = v_target_movement_id
      and edge.edge_type = 'PRODUCE'::public.lot_edge_type
      and edge.from_lot_id is null
      and edge.to_lot_id is not null
    order by line.line_no, edge.id
  loop
    if v_output.material_id is null or v_output.qty <= 0 or v_output.lot_qty < v_output.qty then
      raise exception 'BSOR006: produced lot quantity or material is invalid for lot %', v_output.lot_id;
    end if;

    select coalesce(sum(inventory.qty), 0)
      into v_inventory_qty
    from public.inv_inventory inventory
    where inventory.tenant_id = v_tenant
      and inventory.site_id = v_target_dest_site_id
      and inventory.equipment_id is not distinct from v_output.dst_equipment_id
      and inventory.lot_id = v_output.lot_id
      and inventory.uom_id = v_output.uom_id;

    if v_inventory_qty < v_output.qty then
      raise exception 'BSOR006: produced lot inventory is insufficient for lot %', v_output.lot_id;
    end if;
  end loop;

  perform public.tax_report_mark_stale_for_movement(v_target_movement_id, true);

  if v_movement_at < v_target_movement_at then
    v_movement_at := v_target_movement_at;
    v_movement_at_adjusted := true;
  end if;

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at,
    src_site_id, dest_site_id, reason, meta, notes, created_by
  ) values (
    v_tenant,
    v_doc_no,
    'adjustment'::public.inv_doc_type,
    'posted',
    v_movement_at,
    v_target_dest_site_id,
    null,
    v_reason,
    v_meta || jsonb_strip_nulls(jsonb_build_object(
      'movement_intent', 'BATCH_STEP_INTERMEDIATE_OUTPUT_ROLLBACK',
      'rollback_of_movement_id', v_target_movement_id,
      'rollback_requested_movement_at', v_requested_movement_at,
      'rollback_effective_at_adjusted', case when v_movement_at_adjusted then true else null end
    )),
    v_notes,
    auth.uid()
  )
  returning id into v_rollback_movement_id;

  for v_output in
    select
      edge.to_lot_id as lot_id,
      edge.qty,
      edge.uom_id,
      line.material_id,
      line.batch_id,
      line.dst_equipment_id,
      line.line_no
    from public.lot_edge edge
    join public.inv_movement_lines line
      on line.tenant_id = edge.tenant_id
     and line.id = edge.movement_line_id
     and line.movement_id = edge.movement_id
    where edge.tenant_id = v_tenant
      and edge.movement_id = v_target_movement_id
      and edge.edge_type = 'PRODUCE'::public.lot_edge_type
      and edge.from_lot_id is null
      and edge.to_lot_id is not null
    order by line.line_no, edge.id
  loop
    v_line_no := v_line_no + 1;

    insert into public.inv_movement_lines (
      tenant_id, movement_id, line_no, material_id, batch_id, lot_id,
      src_equipment_id, qty, uom_id, notes, meta
    ) values (
      v_tenant, v_rollback_movement_id, v_line_no, v_output.material_id,
      v_output.batch_id, v_output.lot_id, v_output.dst_equipment_id,
      v_output.qty, v_output.uom_id, v_notes,
      jsonb_build_object(
        'line_role', 'ROLLBACK',
        'rollback_of_movement_id', v_target_movement_id,
        'rollback_of_lot_id', v_output.lot_id
      )
    )
    returning id into v_rollback_line_id;

    insert into public.lot_edge (
      tenant_id, movement_id, movement_line_id, edge_type,
      from_lot_id, to_lot_id, qty, uom_id, notes, meta
    ) values (
      v_tenant, v_rollback_movement_id, v_rollback_line_id,
      'CONSUME'::public.lot_edge_type, v_output.lot_id, null,
      v_output.qty, v_output.uom_id, v_notes,
      jsonb_build_object(
        'movement_intent', 'BATCH_STEP_INTERMEDIATE_OUTPUT_ROLLBACK',
        'rollback_of_movement_id', v_target_movement_id
      )
    );

    update public.lot lot
       set qty = lot.qty - v_output.qty,
           status = case when lot.qty - v_output.qty <= 0 then 'void' else lot.status end,
           updated_at = now()
     where lot.tenant_id = v_tenant
       and lot.id = v_output.lot_id
    returning lot.qty into v_remaining_qty;

    if v_remaining_qty < 0 then
      raise exception 'BSOR006: produced lot quantity is insufficient after update for lot %', v_output.lot_id;
    end if;

    perform public._assert_non_negative_lot_qty(v_output.lot_id);
  end loop;

  update public.inv_movements movement
     set status = 'void',
         reason = coalesce(v_reason, movement.reason),
         notes = coalesce(v_notes, movement.notes),
         meta = coalesce(movement.meta, '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object(
           'voided_at', now(),
           'void_reason', coalesce(v_reason, movement.reason),
           'reversed_by_movement_id', v_rollback_movement_id
         ))
   where movement.tenant_id = v_tenant
     and movement.id = v_target_movement_id;

  for v_output in
    select distinct edge.to_lot_id as lot_id
    from public.lot_edge edge
    where edge.tenant_id = v_tenant
      and edge.movement_id = v_target_movement_id
      and edge.edge_type = 'PRODUCE'::public.lot_edge_type
      and edge.to_lot_id is not null
  loop
    perform public._raw_material_refresh_projection_locked(v_tenant, v_output.lot_id);
  end loop;

  return v_rollback_movement_id;
exception
  when unique_violation then
    if strpos(sqlerrm, 'inv_movements_tenant_id_doc_no_key') > 0 then
      raise exception 'BSOR007: duplicate doc_no';
    end if;
    raise;
end;
$$;

revoke execute on function public.batch_step_inventory_outputs_rollback(jsonb) from public, anon;
grant execute on function public.batch_step_inventory_outputs_rollback(jsonb) to authenticated, service_role;
comment on function public.batch_step_inventory_outputs_rollback(jsonb) is '{"version":1}';
