create or replace function public.inventory_reconciliation_preview(p_filter jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_filter jsonb;
  v_normalized_filter jsonb;
  v_report jsonb;
  v_hash_payload jsonb;
  v_preview_hash text;
begin
  v_filter := coalesce(p_filter, '{}'::jsonb);
  if jsonb_typeof(v_filter) <> 'object' then
    raise exception 'INVRC101: p_filter must be an object';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_normalized_filter := jsonb_strip_nulls(jsonb_build_object(
    'lot_id', nullif(btrim(coalesce(v_filter ->> 'lot_id', '')), ''),
    'site_id', nullif(btrim(coalesce(v_filter ->> 'site_id', '')), '')
  ));
  v_report := public.inventory_reconciliation_get(
    v_normalized_filter || jsonb_build_object('limit', 5000)
  );

  if coalesce((v_report ->> 'mismatch_count')::integer, 0)
     <> jsonb_array_length(coalesce(v_report -> 'rows', '[]'::jsonb)) then
    raise exception 'INVRC102: reconciliation preview exceeds 5000 positions; narrow the filter';
  end if;

  v_hash_payload := jsonb_build_object(
    'tenant_id', v_tenant,
    'filter', v_normalized_filter,
    'rows', coalesce(v_report -> 'rows', '[]'::jsonb)
  );
  v_preview_hash := encode(extensions.digest(v_hash_payload::text, 'sha256'), 'hex');

  return v_report || jsonb_build_object(
    'filter', v_normalized_filter,
    'preview_hash', v_preview_hash
  );
end;
$$;
comment on function public.inventory_reconciliation_preview(jsonb) is '{"version":1}';

create or replace function public.inventory_reconciliation_execute(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_filter jsonb;
  v_request_key text;
  v_reason text;
  v_expected_hash text;
  v_preview jsonb;
  v_post_report jsonb;
  v_lot_ids uuid[];
  v_row jsonb;
  v_lot_id uuid;
  v_site_id uuid;
  v_equipment_id uuid;
  v_uom_id uuid;
  v_material_id uuid;
  v_difference_qty numeric;
  v_movement_id uuid;
  v_doc_no text;
  v_src_site_id uuid;
  v_dest_site_id uuid;
  v_src_equipment_id uuid;
  v_dst_equipment_id uuid;
  v_direction text;
  v_existing_count integer;
  v_existing_matches boolean;
  v_created_ids jsonb := '[]'::jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'INVRC101: p_doc must be an object';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_filter := coalesce(p_doc -> 'filter', '{}'::jsonb);
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  v_expected_hash := nullif(btrim(coalesce(p_doc ->> 'preview_hash', '')), '');

  if jsonb_typeof(v_filter) <> 'object'
     or v_request_key is null
     or v_reason is null
     or v_expected_hash is null then
    raise exception 'INVRC103: filter, request_key, reason, and preview_hash are required';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(v_tenant::text || ':inventory-reconciliation:' || v_request_key, 0)
  );

  select
    count(*)::integer,
    coalesce(bool_and(
      movement.meta ->> 'preview_hash' = v_expected_hash
      and movement.meta ->> 'reason' = v_reason
    ), false)
    into v_existing_count, v_existing_matches
  from public.inv_movements movement
  where movement.tenant_id = v_tenant
    and movement.meta ->> 'movement_intent' = 'INVENTORY_RECONCILIATION'
    and movement.meta ->> 'request_key' = v_request_key;

  if v_existing_count > 0 then
    if not v_existing_matches then
      raise exception 'INVRC105: request_key was already used with a different payload';
    end if;

    return jsonb_build_object(
      'replayed', true,
      'request_key', v_request_key,
      'preview_hash', v_expected_hash,
      'created_movement_ids', (
        select coalesce(jsonb_agg(movement.id order by movement.id), '[]'::jsonb)
        from public.inv_movements movement
        where movement.tenant_id = v_tenant
          and movement.meta ->> 'movement_intent' = 'INVENTORY_RECONCILIATION'
          and movement.meta ->> 'request_key' = v_request_key
      ),
      'reconciliation', public.inventory_reconciliation_get(v_filter || jsonb_build_object('limit', 5000))
    );
  end if;

  v_preview := public.inventory_reconciliation_preview(v_filter);
  if v_preview ->> 'preview_hash' <> v_expected_hash then
    raise exception 'INVRC104: reconciliation preview is stale';
  end if;
  if coalesce((v_preview ->> 'mismatch_count')::integer, 0) = 0 then
    raise exception 'INVRC106: reconciliation preview contains no mismatches';
  end if;

  select array_agg(distinct (item ->> 'lot_id')::uuid order by (item ->> 'lot_id')::uuid)
    into v_lot_ids
  from jsonb_array_elements(v_preview -> 'rows') item;

  perform public._lock_lots(v_lot_ids);

  perform 1
  from public.inv_inventory inventory
  join jsonb_array_elements(v_preview -> 'rows') item
    on inventory.tenant_id = v_tenant
   and inventory.lot_id = (item ->> 'lot_id')::uuid
   and inventory.site_id = (item ->> 'site_id')::uuid
   and inventory.equipment_id is not distinct from nullif(item ->> 'equipment_id', '')::uuid
   and inventory.uom_id = (item ->> 'uom_id')::uuid
  order by inventory.lot_id, inventory.site_id, inventory.equipment_id, inventory.uom_id
  for update of inventory;

  v_preview := public.inventory_reconciliation_preview(v_filter);
  if v_preview ->> 'preview_hash' <> v_expected_hash then
    raise exception 'INVRC104: reconciliation preview changed while positions were being locked';
  end if;

  for v_row in
    select item
    from jsonb_array_elements(v_preview -> 'rows') item
    order by (item ->> 'lot_id')::uuid,
             (item ->> 'site_id')::uuid,
             nullif(item ->> 'equipment_id', '')::uuid nulls first,
             (item ->> 'uom_id')::uuid
  loop
    v_lot_id := (v_row ->> 'lot_id')::uuid;
    v_site_id := (v_row ->> 'site_id')::uuid;
    v_equipment_id := nullif(v_row ->> 'equipment_id', '')::uuid;
    v_uom_id := (v_row ->> 'uom_id')::uuid;
    v_difference_qty := (v_row ->> 'difference_qty')::numeric;

    select lot.material_id
      into v_material_id
    from public.lot lot
    where lot.tenant_id = v_tenant
      and lot.id = v_lot_id;

    if v_material_id is null or v_difference_qty = 0 then
      raise exception 'INVRC107: reconciliation row has invalid lot or quantity';
    end if;

    if v_difference_qty > 0 then
      v_src_site_id := null;
      v_dest_site_id := v_site_id;
      v_src_equipment_id := null;
      v_dst_equipment_id := v_equipment_id;
      v_direction := 'destination_only';
    else
      v_src_site_id := v_site_id;
      v_dest_site_id := null;
      v_src_equipment_id := v_equipment_id;
      v_dst_equipment_id := null;
      v_direction := 'source_only';
    end if;

    v_doc_no := 'INVREC-' || upper(substr(md5(
      v_tenant::text || ':' || v_request_key || ':' || v_lot_id::text || ':'
      || v_site_id::text || ':' || coalesce(v_equipment_id::text, '-') || ':' || v_uom_id::text
    ), 1, 24));

    insert into public.inv_movements (
      tenant_id, doc_no, doc_type, status, movement_at,
      src_site_id, dest_site_id, reason, meta, created_by
    ) values (
      v_tenant, v_doc_no, 'adjustment'::public.inv_doc_type, 'posted', now(),
      v_src_site_id, v_dest_site_id, v_reason,
      jsonb_build_object(
        'movement_intent', 'INVENTORY_RECONCILIATION',
        'request_key', v_request_key,
        'preview_hash', v_expected_hash,
        'reason', v_reason,
        'projection_qty', (v_row ->> 'projection_qty')::numeric,
        'ledger_qty_before', (v_row ->> 'ledger_qty')::numeric,
        'difference_qty', v_difference_qty
      ),
      auth.uid()
    )
    returning id into v_movement_id;

    insert into public.inv_movement_lines (
      tenant_id, movement_id, line_no, material_id, lot_id,
      src_equipment_id, dst_equipment_id, qty, uom_id, notes, meta
    ) values (
      v_tenant, v_movement_id, 1, v_material_id, v_lot_id,
      v_src_equipment_id, v_dst_equipment_id, abs(v_difference_qty), v_uom_id, v_reason,
      jsonb_strip_nulls(jsonb_build_object(
        'lot_id', v_lot_id,
        'src_lot_id', case when v_direction = 'source_only' then v_lot_id else null end,
        'dst_lot_id', case when v_direction = 'destination_only' then v_lot_id else null end,
        'inventory_direction', v_direction,
        'reconciliation_request_key', v_request_key
      ))
    );

    v_created_ids := v_created_ids || jsonb_build_array(v_movement_id);
  end loop;

  v_post_report := public.inventory_reconciliation_get(v_filter || jsonb_build_object('limit', 5000));
  if coalesce((v_post_report ->> 'mismatch_count')::integer, 0) <> 0 then
    raise exception 'INVRC108: reconciliation adjustments did not clear the reviewed positions';
  end if;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant,
    'event_type', 'inventory.reconciliation.executed',
    'entity_type', 'inventory_reconciliation',
    'entity_id', v_request_key,
    'idempotency_key', v_request_key,
    'reason', v_reason,
    'metadata', jsonb_build_object(
      'preview_hash', v_expected_hash,
      'movement_ids', v_created_ids
    )
  ));

  return jsonb_build_object(
    'replayed', false,
    'request_key', v_request_key,
    'preview_hash', v_expected_hash,
    'created_movement_ids', v_created_ids,
    'reconciliation', v_post_report
  );
end;
$$;
comment on function public.inventory_reconciliation_execute(jsonb) is '{"version":1}';

revoke execute on function public.inventory_reconciliation_preview(jsonb) from public, anon;
revoke execute on function public.inventory_reconciliation_execute(jsonb) from public, anon;

grant execute on function public.inventory_reconciliation_preview(jsonb) to authenticated, service_role;
grant execute on function public.inventory_reconciliation_execute(jsonb) to authenticated, service_role;
