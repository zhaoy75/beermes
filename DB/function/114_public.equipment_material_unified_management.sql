create or replace function public._equipment_material_dispose_plan(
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
  v_site_id uuid;
  v_equipment_id uuid;
  v_uom_id uuid;
  v_qty numeric;
  v_movement_at timestamptz;
  v_reason_code text;
  v_reason text;
  v_notes text;
  v_material_id uuid;
  v_batch_id uuid;
  v_lot_uom_id uuid;
  v_lot_site_id uuid;
  v_lot_status text;
  v_lot_qty numeric;
  v_lot_effective_at timestamptz;
  v_availability jsonb;
  v_on_hand numeric;
  v_reserved numeric;
  v_available numeric;
  v_request_payload jsonb;
  v_request_payload_hash text;
  v_plan_payload jsonb;
  v_plan_hash text;
  v_blockers jsonb := '[]'::jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'EMD001: disposal document must be a JSON object';
  end if;

  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_lot_id := nullif(btrim(coalesce(p_doc ->> 'source_lot_id', '')), '')::uuid;
  v_site_id := nullif(btrim(coalesce(p_doc ->> 'source_site_id', '')), '')::uuid;
  v_equipment_id := nullif(btrim(coalesce(p_doc ->> 'source_equipment_id', '')), '')::uuid;
  v_uom_id := nullif(btrim(coalesce(p_doc ->> 'uom_id', '')), '')::uuid;
  v_qty := nullif(btrim(coalesce(p_doc ->> 'qty', '')), '')::numeric;
  v_movement_at := nullif(btrim(coalesce(p_doc ->> 'movement_at', '')), '')::timestamptz;
  v_reason_code := lower(nullif(btrim(coalesce(p_doc ->> 'reason_code', '')), ''));
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  v_notes := nullif(btrim(coalesce(p_doc ->> 'notes', '')), '');

  if v_request_key is null
     or v_lot_id is null
     or v_site_id is null
     or v_equipment_id is null
     or v_uom_id is null
     or v_qty is null
     or v_movement_at is null
     or v_reason_code is null
     or v_reason is null then
    raise exception 'EMD002: request key, source position, quantity, UOM, movement time, reason code, and reason are required';
  end if;

  if v_qty <= 0 then
    raise exception 'EMD003: disposal quantity must be greater than zero';
  end if;

  if v_qty <> round(v_qty, 6) then
    raise exception 'EMD017: disposal quantity supports at most six fractional digits';
  end if;
  v_qty := round(v_qty, 6);

  if v_reason_code not in (
    'quality_failure', 'contamination', 'expired', 'process_loss',
    'spill', 'sampling_loss', 'other'
  ) then
    raise exception 'EMD004: unsupported disposal reason code';
  end if;

  if p_lock then
    perform public._equipment_operation_lock(array[v_equipment_id]);
    perform public._lock_lots(array[v_lot_id]);
    perform public._equipment_material_position_lock(
      p_tenant_id, v_lot_id, v_site_id, v_equipment_id, v_uom_id
    );
  end if;

  select
    lot.material_id,
    lot.batch_id,
    lot.uom_id,
    lot.site_id,
    lot.status,
    round(lot.qty, 6)
    into
      v_material_id,
      v_batch_id,
      v_lot_uom_id,
      v_lot_site_id,
      v_lot_status,
      v_lot_qty
  from public.lot lot
  where lot.tenant_id = p_tenant_id
    and lot.id = v_lot_id;

  if not found then
    raise exception 'EMD005: source lot not found';
  end if;

  if v_lot_status <> 'active'
     or v_lot_site_id is distinct from v_site_id
     or v_lot_uom_id is distinct from v_uom_id then
    raise exception 'EMD006: source lot status, site, or UOM does not match';
  end if;

  perform 1
  from public.mst_equipment equipment
  where equipment.tenant_id = p_tenant_id
    and equipment.id = v_equipment_id
    and equipment.site_id = v_site_id
    and equipment.is_active = true
    and equipment.equipment_status in ('available', 'in_use')
    and equipment.record_status = 'active'
    and equipment.asset_lifecycle_status = 'active'
    and equipment.operational_condition = 'serviceable'
    and not equipment.legacy_state_review_required;
  if not found then
    raise exception 'EMD007: source equipment is not active and serviceable at the source site';
  end if;

  v_availability := public._equipment_material_position_availability(
    p_tenant_id, v_lot_id, v_site_id, v_equipment_id, v_uom_id
  );
  v_on_hand := (v_availability ->> 'on_hand_qty')::numeric;
  v_reserved := (v_availability ->> 'reserved_qty')::numeric;
  v_available := (v_availability ->> 'available_qty')::numeric;

  if (v_availability ->> 'integrity_ok')::boolean <> true then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
      'code', 'EMD008',
      'message', 'source position has an inventory/allocation integrity deficit'
    ));
  elsif v_qty > v_available then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
      'code', 'EMD009',
      'message', 'disposal quantity exceeds unreserved source availability'
    ));
  end if;

  if v_qty > v_lot_qty then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
      'code', 'EMD010',
      'message', 'disposal quantity exceeds the lot quantity'
    ));
  end if;

  v_lot_effective_at := public.lot_effective_created_at(v_lot_id);
  if date_trunc('minute', v_lot_effective_at) > date_trunc('minute', v_movement_at) then
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
      'code', 'EMD011',
      'message', 'movement time is before the source lot effective start time'
    ));
  end if;

  v_request_payload := jsonb_strip_nulls(jsonb_build_object(
    'source_lot_id', v_lot_id,
    'source_site_id', v_site_id,
    'source_equipment_id', v_equipment_id,
    'qty', v_qty,
    'uom_id', v_uom_id,
    'movement_at', v_movement_at,
    'reason_code', v_reason_code,
    'reason', v_reason,
    'notes', v_notes
  ));
  v_request_payload_hash := md5(v_request_payload::text);

  v_plan_payload := jsonb_build_object(
    'request_payload_hash', v_request_payload_hash,
    'source_on_hand_qty', round(v_on_hand, 6),
    'source_reserved_qty', round(v_reserved, 6),
    'source_available_qty', round(v_available, 6),
    'lot_qty', v_lot_qty,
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
      'batch_id', v_batch_id,
      'site_id', v_site_id,
      'equipment_id', v_equipment_id,
      'uom_id', v_uom_id,
      'on_hand_qty', round(v_on_hand, 6),
      'reserved_qty', round(v_reserved, 6),
      'available_qty', round(v_available, 6),
      'after_qty', round(v_on_hand - v_qty, 6)
    ),
    'lot', jsonb_build_object(
      'before_qty', v_lot_qty,
      'after_qty', round(v_lot_qty - v_qty, 6),
      'after_status', case when round(v_lot_qty - v_qty, 6) = 0 then 'consumed' else 'active' end
    ),
    'blockers', v_blockers
  );
end;
$$;
comment on function public._equipment_material_dispose_plan(uuid, jsonb, boolean) is '{"version":1}';

create or replace function public.equipment_material_dispose_preview(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
begin
  v_tenant := public._assert_tenant_admin();
  return public._equipment_material_dispose_plan(v_tenant, p_doc, false);
end;
$$;
comment on function public.equipment_material_dispose_preview(jsonb) is '{"version":1}';

create or replace function public.equipment_material_dispose_post(p_doc jsonb)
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
  v_request_payload jsonb;
  v_request_hash text;
  v_doc_no text;
  v_existing_id uuid;
  v_existing_hash text;
  v_plan jsonb;
  v_lot_id uuid;
  v_site_id uuid;
  v_equipment_id uuid;
  v_uom_id uuid;
  v_qty numeric;
  v_movement_at timestamptz;
  v_reason_code text;
  v_reason text;
  v_notes text;
  v_material_id uuid;
  v_batch_id uuid;
  v_lot_qty numeric;
  v_lot_status text;
  v_movement_id uuid;
  v_line_id uuid;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'EMD001: disposal document must be a JSON object';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_expected_plan_hash := nullif(btrim(coalesce(p_doc ->> 'expected_plan_hash', '')), '');
  v_lot_id := nullif(btrim(coalesce(p_doc ->> 'source_lot_id', '')), '')::uuid;
  v_site_id := nullif(btrim(coalesce(p_doc ->> 'source_site_id', '')), '')::uuid;
  v_equipment_id := nullif(btrim(coalesce(p_doc ->> 'source_equipment_id', '')), '')::uuid;
  v_uom_id := nullif(btrim(coalesce(p_doc ->> 'uom_id', '')), '')::uuid;
  v_qty := nullif(btrim(coalesce(p_doc ->> 'qty', '')), '')::numeric;
  v_movement_at := nullif(btrim(coalesce(p_doc ->> 'movement_at', '')), '')::timestamptz;
  v_reason_code := lower(nullif(btrim(coalesce(p_doc ->> 'reason_code', '')), ''));
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  v_notes := nullif(btrim(coalesce(p_doc ->> 'notes', '')), '');

  if v_request_key is null or v_expected_plan_hash is null then
    raise exception 'EMD012: request key and expected plan hash are required';
  end if;

  if v_qty is not null and v_qty <> round(v_qty, 6) then
    raise exception 'EMD017: disposal quantity supports at most six fractional digits';
  end if;
  v_qty := case when v_qty is null then null else round(v_qty, 6) end;

  v_request_payload := jsonb_strip_nulls(jsonb_build_object(
    'source_lot_id', v_lot_id,
    'source_site_id', v_site_id,
    'source_equipment_id', v_equipment_id,
    'qty', v_qty,
    'uom_id', v_uom_id,
    'movement_at', v_movement_at,
    'reason_code', v_reason_code,
    'reason', v_reason,
    'notes', v_notes
  ));
  v_request_hash := md5(v_request_payload::text);
  v_doc_no := 'EMD-' || upper(substr(md5(v_tenant::text || ':' || v_request_key), 1, 24));

  select movement.id, movement.meta ->> 'request_payload_hash'
    into v_existing_id, v_existing_hash
  from public.inv_movements movement
  where movement.tenant_id = v_tenant
    and movement.doc_no = v_doc_no;

  if found then
    if v_existing_hash is distinct from v_request_hash then
      raise exception 'EMD013: request key was already used with a different disposal payload';
    end if;
    return jsonb_build_object(
      'movement_id', v_existing_id,
      'doc_no', v_doc_no,
      'reused_existing_request', true
    );
  end if;

  v_plan := public._equipment_material_dispose_plan(v_tenant, p_doc, true);
  if (v_plan ->> 'can_post')::boolean <> true then
    raise exception 'EMD014: disposal preview contains blockers: %', v_plan -> 'blockers';
  end if;
  if v_plan ->> 'plan_hash' <> v_expected_plan_hash then
    raise exception 'EMD015: disposal preview is stale';
  end if;

  perform public._assert_equipment_material_decrease(
    v_tenant, v_lot_id, v_site_id, v_equipment_id, v_uom_id, v_qty,
    null, null, null, null
  );
  perform public._assert_source_lot_not_after_movement(
    v_movement_at, array[v_lot_id], 'equipment_material_dispose_post'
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
    v_tenant, v_doc_no, 'waste', 'posted', v_movement_at,
    v_site_id, null, v_reason,
    jsonb_strip_nulls(jsonb_build_object(
      'schema_code', 'equipment_material_disposal_v1',
      'intent', 'dispose',
      'reason_code', v_reason_code,
      'request_key', v_request_key,
      'request_payload_hash', v_request_hash,
      'source', 'equipment_material_dispose_post'
    )),
    v_notes,
    v_actor
  )
  returning id into v_movement_id;

  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no, material_id, batch_id, lot_id,
    src_equipment_id, dst_equipment_id, qty, uom_id, notes, meta
  ) values (
    v_tenant, v_movement_id, 1, v_material_id, null, v_lot_id,
    v_equipment_id, null, v_qty, v_uom_id, v_notes,
    jsonb_strip_nulls(jsonb_build_object(
      'schema_code', 'equipment_material_movement_line_v1',
      'allocation_effect', 'none',
      'source_equipment_id', v_equipment_id,
      'source_batch_id', v_batch_id,
      'reason_code', v_reason_code
    ))
  )
  returning id into v_line_id;

  insert into public.lot_edge (
    tenant_id, movement_id, movement_line_id, edge_type,
    from_lot_id, to_lot_id, qty, uom_id, meta
  ) values (
    v_tenant, v_movement_id, v_line_id, 'CONSUME'::public.lot_edge_type,
    v_lot_id, null, v_qty, v_uom_id,
    jsonb_build_object(
      'source', 'equipment_material_dispose_post',
      'reason_code', v_reason_code
    )
  );

  update public.lot lot
     set qty = round(lot.qty - v_qty, 6),
         status = case when round(lot.qty - v_qty, 6) = 0 then 'consumed' else 'active' end,
         updated_at = now()
   where lot.tenant_id = v_tenant
     and lot.id = v_lot_id
     and lot.status = 'active'
     and lot.qty >= v_qty
  returning lot.qty, lot.status into v_lot_qty, v_lot_status;

  if not found then
    raise exception 'EMD016: lot quantity changed before disposal was posted';
  end if;

  perform public._assert_non_negative_lot_qty(v_lot_id);
  perform public._raw_material_refresh_projection_locked(v_tenant, v_lot_id);

  return jsonb_build_object(
    'movement_id', v_movement_id,
    'doc_no', v_doc_no,
    'reused_existing_request', false,
    'lot', jsonb_build_object('qty', v_lot_qty, 'status', v_lot_status),
    'source', public._equipment_material_position_availability(
      v_tenant, v_lot_id, v_site_id, v_equipment_id, v_uom_id
    )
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
comment on function public.equipment_material_dispose_post(jsonb) is '{"version":1}';

create or replace function public.batch_step_material_source_get(
  p_batch_step_id uuid,
  p_filter jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_batch_id uuid;
  v_batch_site_id uuid;
  v_existing_site_id uuid;
  v_existing_site_count integer;
  v_site_id uuid;
  v_plan_id uuid;
  v_plan_material_type_id uuid;
  v_plan_material_id uuid;
  v_plan_uom_id uuid;
  v_plan_qty numeric;
  v_plan_uom_base_factor numeric;
  v_material_id uuid;
  v_material_type_id uuid;
  v_uom_id uuid;
  v_match_uom_dimension text;
  v_match_uom_base_code text;
  v_match_uom_base_factor numeric;
  v_source_kind text;
  v_keyword text;
  v_limit integer;
  v_offset integer;
  v_rows jsonb;
  v_total integer;
begin
  v_tenant := public._assert_tenant();
  if p_batch_step_id is null then
    raise exception 'BSSRC001: batch step id is required';
  end if;
  if p_filter is null then
    p_filter := '{}'::jsonb;
  elsif jsonb_typeof(p_filter) <> 'object' then
    raise exception 'BSSRC002: source filter must be a JSON object';
  end if;

  select step.batch_id, batch.manufacturing_site_id
    into v_batch_id, v_batch_site_id
  from mes.batch_step step
  join public.mes_batches batch
    on batch.tenant_id = step.tenant_id
   and batch.id = step.batch_id
   and batch.archived_at is null
  where step.tenant_id = v_tenant
    and step.id = p_batch_step_id;
  if not found then
    raise exception 'BSSRC003: live batch step not found';
  end if;

  select
    count(distinct nullif(actual.snapshot_json ->> 'source_site_id', '')),
    (array_agg(distinct nullif(actual.snapshot_json ->> 'source_site_id', '')::uuid)
      filter (where nullif(actual.snapshot_json ->> 'source_site_id', '') is not null))[1]
    into v_existing_site_count, v_existing_site_id
  from mes.batch_material_actual actual
  where actual.tenant_id = v_tenant
    and actual.batch_step_id = p_batch_step_id
    and nullif(actual.snapshot_json ->> 'source_site_id', '') is not null;

  if v_existing_site_count > 1 then
    raise exception 'BSSRC004: existing material actuals contain multiple source sites';
  end if;

  v_site_id := coalesce(
    nullif(btrim(coalesce(p_filter ->> 'site_id', '')), '')::uuid,
    v_existing_site_id,
    v_batch_site_id
  );
  if v_site_id is null then
    raise exception 'BSSRC005: source site is required';
  end if;
  if v_existing_site_id is not null and v_site_id is distinct from v_existing_site_id then
    raise exception 'BSSRC006: all material actuals for one step must use one source site';
  end if;

  perform 1
  from public.mst_sites site
  where site.tenant_id = v_tenant
    and site.id = v_site_id
    and site.active = true;
  if not found then
    raise exception 'BSSRC007: source site is not active for the tenant';
  end if;

  v_plan_id := nullif(btrim(coalesce(p_filter ->> 'material_plan_id', '')), '')::uuid;
  v_material_id := nullif(btrim(coalesce(p_filter ->> 'material_id', '')), '')::uuid;
  v_material_type_id := nullif(btrim(coalesce(p_filter ->> 'material_type_id', '')), '')::uuid;
  v_uom_id := nullif(btrim(coalesce(p_filter ->> 'uom_id', '')), '')::uuid;
  v_source_kind := lower(nullif(btrim(coalesce(p_filter ->> 'source_kind', '')), ''));
  v_keyword := lower(nullif(btrim(coalesce(p_filter ->> 'keyword', '')), ''));
  v_limit := least(greatest(coalesce((p_filter ->> 'limit')::integer, 200), 1), 500);
  v_offset := greatest(coalesce((p_filter ->> 'offset')::integer, 0), 0);

  if v_source_kind is not null and v_source_kind not in ('site', 'equipment', 'allocated') then
    raise exception 'BSSRC008: unsupported source kind';
  end if;

  if v_plan_id is not null then
    select
      plan.material_type_id,
      coalesce(
        nullif(plan.requirement_json ->> 'material_id', '')::uuid,
        nullif(plan.snapshot_json ->> 'material_id', '')::uuid
      ),
      plan.uom_id,
      plan.planned_qty,
      plan_uom.base_factor
      into v_plan_material_type_id, v_plan_material_id, v_plan_uom_id,
        v_plan_qty, v_plan_uom_base_factor
    from mes.batch_material_plan plan
    join public.mst_uom plan_uom
      on plan_uom.id = plan.uom_id
    where plan.tenant_id = v_tenant
      and plan.id = v_plan_id
      and plan.batch_id = v_batch_id
      and (plan.batch_step_id = p_batch_step_id or plan.batch_step_id is null);
    if not found then
      raise exception 'BSSRC009: material plan does not belong to the batch step';
    end if;
  end if;

  if v_material_id is not null and v_plan_material_id is not null
     and v_material_id is distinct from v_plan_material_id then
    raise exception 'BSSRC010: selected material does not match the material plan';
  end if;
  if v_material_type_id is not null and v_plan_material_type_id is not null
     and v_material_type_id is distinct from v_plan_material_type_id then
    raise exception 'BSSRC011: selected material type does not match the material plan';
  end if;
  if v_uom_id is not null and v_plan_uom_id is not null
     and v_uom_id is distinct from v_plan_uom_id
     and not exists (
       select 1
       from public.mst_uom requested_uom
       join public.mst_uom plan_uom
         on plan_uom.id = v_plan_uom_id
       where requested_uom.id = v_uom_id
         and requested_uom.dimension is not null
         and requested_uom.dimension = plan_uom.dimension
         and lower(coalesce(requested_uom.base_code, '')) = lower(coalesce(plan_uom.base_code, ''))
         and requested_uom.base_factor > 0
         and plan_uom.base_factor > 0
     ) then
    raise exception 'BSSRC012: selected UOM is not compatible with the material plan';
  end if;

  v_material_id := coalesce(v_material_id, v_plan_material_id);
  v_material_type_id := coalesce(v_material_type_id, v_plan_material_type_id);
  v_uom_id := coalesce(v_uom_id, v_plan_uom_id);

  if v_uom_id is not null then
    select uom.dimension::text, lower(coalesce(uom.base_code, '')), uom.base_factor
      into v_match_uom_dimension, v_match_uom_base_code, v_match_uom_base_factor
    from public.mst_uom uom
    where uom.id = v_uom_id;
    if not found then
      raise exception 'BSSRC012: selected UOM is invalid';
    end if;
  end if;

  with allocation_consumption as (
    select
      allocation.id,
      allocation.allocation_code,
      allocation.source_lot_id,
      allocation.source_site_id,
      allocation.source_equipment_id,
      allocation.uom_id,
      allocation.target_batch_id,
      allocation.target_batch_step_id,
      allocation.target_material_plan_id,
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
      sum(remaining_qty) as reserved_qty
    from allocation_consumption
    group by source_lot_id, source_site_id, source_equipment_id, uom_id
  ),
  positions as (
    select
      inventory.lot_id,
      inventory.site_id,
      inventory.equipment_id,
      inventory.uom_id,
      round(inventory.qty, 6) as on_hand_qty,
      round(case when inventory.equipment_id is null then 0 else coalesce(reserved.reserved_qty, 0) end, 6) as reserved_qty,
      round(case
        when inventory.equipment_id is null then inventory.qty
        else inventory.qty - coalesce(reserved.reserved_qty, 0)
      end, 6) as unallocated_qty,
      lot.lot_no,
      lot.material_id,
      material.material_code,
      material.material_name,
      material.material_type_id,
      site.name as site_name,
      equipment.equipment_code,
      equipment.name_i18n as equipment_name_i18n,
      uom.code as uom_code,
      case
        when v_plan_qty is null then null
        when inventory.uom_id = v_plan_uom_id then round(v_plan_qty, 6)
        when v_plan_uom_base_factor > 0 and uom.base_factor > 0
          then round(v_plan_qty * v_plan_uom_base_factor / uom.base_factor, 6)
        else null
      end as suggested_qty
    from public.inv_inventory inventory
    join public.lot lot
      on lot.tenant_id = inventory.tenant_id
     and lot.id = inventory.lot_id
     and lot.status = 'active'
    join mes.mst_material material
      on material.tenant_id = inventory.tenant_id
     and material.id = lot.material_id
     and material.status = 'active'
    join public.mst_sites site
      on site.tenant_id = inventory.tenant_id
     and site.id = inventory.site_id
     and site.active = true
    join public.mst_uom uom
      on uom.id = inventory.uom_id
    left join public.mst_equipment equipment
      on equipment.tenant_id = inventory.tenant_id
     and equipment.id = inventory.equipment_id
    left join reserved
      on reserved.source_lot_id = inventory.lot_id
     and reserved.source_site_id = inventory.site_id
     and reserved.source_equipment_id = inventory.equipment_id
     and reserved.uom_id = inventory.uom_id
    where inventory.tenant_id = v_tenant
      and inventory.site_id = v_site_id
      and inventory.qty > 0
      and (v_material_id is null or lot.material_id = v_material_id)
      and (v_material_type_id is null or material.material_type_id = v_material_type_id)
      and (
        v_uom_id is null
        or inventory.uom_id = v_uom_id
        or (
          uom.dimension::text = v_match_uom_dimension
          and lower(coalesce(uom.base_code, '')) = v_match_uom_base_code
          and uom.base_factor > 0
          and v_match_uom_base_factor > 0
        )
      )
      and (
        inventory.equipment_id is null
        or (
          equipment.is_active = true
          and equipment.equipment_status in ('available', 'in_use')
          and equipment.record_status = 'active'
          and equipment.asset_lifecycle_status = 'active'
          and equipment.operational_condition = 'serviceable'
          and not equipment.legacy_state_review_required
        )
      )
      and (
        v_keyword is null
        or lower(coalesce(lot.lot_no, '')) like '%' || v_keyword || '%'
        or lower(coalesce(material.material_code, '')) like '%' || v_keyword || '%'
        or lower(coalesce(material.material_name, '')) like '%' || v_keyword || '%'
        or lower(coalesce(equipment.equipment_code, '')) like '%' || v_keyword || '%'
      )
  ),
  candidates as (
    select
      concat_ws(':', 'stock', position.lot_id, position.site_id, coalesce(position.equipment_id::text, 'site'), position.uom_id) as candidate_key,
      case when position.equipment_id is null then 'site_stock' else 'equipment_unallocated' end as candidate_kind,
      position.*,
      null::uuid as allocation_id,
      null::text as allocation_code,
      greatest(position.unallocated_qty, 0) as max_selectable_qty
    from positions position
    where position.unallocated_qty > 0
      and (v_source_kind is null
        or (v_source_kind = 'site' and position.equipment_id is null)
        or (v_source_kind = 'equipment' and position.equipment_id is not null))

    union all

    select
      concat_ws(':', 'allocation', allocation.id) as candidate_key,
      'equipment_allocation' as candidate_kind,
      position.*,
      allocation.id as allocation_id,
      allocation.allocation_code,
      least(allocation.remaining_qty, position.on_hand_qty) as max_selectable_qty
    from positions position
    join allocation_consumption allocation
      on allocation.source_lot_id = position.lot_id
     and allocation.source_site_id = position.site_id
     and allocation.source_equipment_id = position.equipment_id
     and allocation.uom_id = position.uom_id
     and allocation.remaining_qty > 0
     and allocation.target_batch_id = v_batch_id
     and (allocation.target_batch_step_id is null or allocation.target_batch_step_id = p_batch_step_id)
     and (allocation.target_material_plan_id is null or allocation.target_material_plan_id = v_plan_id)
    where position.unallocated_qty >= 0
      and (v_source_kind is null or v_source_kind in ('equipment', 'allocated'))
  ),
  counted as (
    select count(*)::integer as total from candidates
  ),
  paged as (
    select *
    from candidates
    order by
      case candidate_kind when 'equipment_allocation' then 0 when 'site_stock' then 1 else 2 end,
      material_code,
      lot_no,
      equipment_code,
      allocation_code,
      candidate_key
    limit v_limit offset v_offset
  )
  select
    coalesce((select total from counted), 0),
    coalesce(jsonb_agg(to_jsonb(paged) order by
      case candidate_kind when 'equipment_allocation' then 0 when 'site_stock' then 1 else 2 end,
      material_code, lot_no, equipment_code, allocation_code, candidate_key
    ), '[]'::jsonb)
    into v_total, v_rows
  from paged;

  return jsonb_build_object(
    'rows', v_rows,
    'total', v_total,
    'limit', v_limit,
    'offset', v_offset,
    'source_site_id', v_site_id,
    'source_site_locked', v_existing_site_id is not null
  );
end;
$$;
comment on function public.batch_step_material_source_get(uuid, jsonb) is '{"version":1}';

revoke execute on function public._equipment_material_dispose_plan(uuid, jsonb, boolean) from public, anon, authenticated;
revoke execute on function public.equipment_material_dispose_preview(jsonb) from public, anon;
revoke execute on function public.equipment_material_dispose_post(jsonb) from public, anon;
revoke execute on function public.batch_step_material_source_get(uuid, jsonb) from public, anon;

grant execute on function public._equipment_material_dispose_plan(uuid, jsonb, boolean) to service_role;
grant execute on function public.equipment_material_dispose_preview(jsonb) to authenticated, service_role;
grant execute on function public.equipment_material_dispose_post(jsonb) to authenticated, service_role;
grant execute on function public.batch_step_material_source_get(uuid, jsonb) to authenticated, service_role;
