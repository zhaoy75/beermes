create or replace function public.shubo_receive(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_material_id uuid;
  v_site_id uuid;
  v_uom_id uuid;
  v_result jsonb;
  v_lot_id uuid;
  v_movement_id uuid;
  v_lot_meta jsonb;
  v_movement_meta jsonb;
  v_line_meta jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'SHR001: p_doc object is required';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_material_id := nullif(p_doc ->> 'material_id', '')::uuid;
  v_site_id := nullif(p_doc ->> 'site_id', '')::uuid;
  v_uom_id := nullif(p_doc ->> 'uom_id', '')::uuid;

  if v_material_id is null or v_site_id is null or v_uom_id is null then
    raise exception 'SHR002: material_id, site_id, and uom_id are required';
  end if;

  if nullif(p_doc ->> 'movement_at', '') is null then
    raise exception 'SHR006: movement_at is required for SHUBO receipt';
  end if;

  if nullif(btrim(coalesce(p_doc ->> 'shubo_generation', p_doc #>> '{lot_meta,shubo_generation}')), '') is null then
    raise exception 'SHR007: shubo_generation is required for SHUBO receipt';
  end if;

  if nullif(btrim(p_doc ->> 'reason'), '') is null then
    raise exception 'SHR008: reason is required for SHUBO receipt';
  end if;

  if not exists (
    with recursive shubo_type as (
      select td.type_id
      from public.type_def td
      where td.tenant_id = v_tenant
        and td.domain = 'material_type'
        and td.is_active = true
        and td.code = 'SHUBO'

      union all

      select child.type_id
      from public.type_def child
      join shubo_type parent
        on parent.type_id = child.parent_type_id
      where child.tenant_id = v_tenant
        and child.domain = 'material_type'
        and child.is_active = true
    )
    select 1
    from mes.mst_material mat
    where mat.tenant_id = v_tenant
      and mat.id = v_material_id
      and mat.material_type_id in (select type_id from shubo_type)
  ) then
    raise exception 'SHR003: material_id must belong to SHUBO material type';
  end if;

  if not exists (
    select 1
    from public.mst_uom uom
    where uom.id = v_uom_id
      and upper(uom.code) = 'L'
  ) then
    raise exception 'SHR004: SHUBO stock must use L uom';
  end if;

  if not exists (
    select 1
    from public.mst_sites site
    join public.registry_def site_type
      on site_type.def_id = site.site_type_id
     and site_type.kind = 'site_type'
     and site_type.is_active = true
    where site.tenant_id = v_tenant
      and site.id = v_site_id
      and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true) = true
  ) then
    raise exception 'SHR005: destination site must be inventory-counting';
  end if;

  v_lot_meta := coalesce(
    case when jsonb_typeof(p_doc -> 'lot_meta') = 'object' then p_doc -> 'lot_meta' else '{}'::jsonb end,
    '{}'::jsonb
  ) || jsonb_strip_nulls(jsonb_build_object(
    'source', 'shubo_receive',
    'shubo_generation', coalesce(p_doc -> 'shubo_generation', p_doc #> '{lot_meta,shubo_generation}'),
    'source_kind', coalesce(p_doc -> 'source_kind', p_doc #> '{lot_meta,source_kind}'),
    'source_text', coalesce(p_doc -> 'source_text', p_doc #> '{lot_meta,source_text}'),
    'source_batch_id', coalesce(p_doc -> 'source_batch_id', p_doc #> '{lot_meta,source_batch_id}'),
    'source_batch_code', coalesce(p_doc -> 'source_batch_code', p_doc #> '{lot_meta,source_batch_code}'),
    'source_equipment_id', coalesce(p_doc -> 'source_equipment_id', p_doc #> '{lot_meta,source_equipment_id}'),
    'source_equipment_code', coalesce(p_doc -> 'source_equipment_code', p_doc #> '{lot_meta,source_equipment_code}'),
    'container_text', coalesce(p_doc -> 'container_text', p_doc #> '{lot_meta,container_text}'),
    'quality_status', coalesce(p_doc -> 'quality_status', p_doc #> '{lot_meta,quality_status}', '"available"'::jsonb),
    'seed_source', coalesce(p_doc -> 'seed_source', p_doc #> '{lot_meta,seed_source}'),
    'source_file', coalesce(p_doc -> 'source_file', p_doc #> '{lot_meta,source_file}'),
    'source_page', coalesce(p_doc -> 'source_page', p_doc #> '{lot_meta,source_page}'),
    'source_row_no', coalesce(p_doc -> 'source_row_no', p_doc #> '{lot_meta,source_row_no}'),
    'source_starter_name', coalesce(p_doc -> 'source_starter_name', p_doc #> '{lot_meta,source_starter_name}'),
    'source_hash', coalesce(p_doc -> 'source_hash', p_doc #> '{lot_meta,source_hash}')
  ));

  v_result := public.raw_material_inventory_create(p_doc || jsonb_build_object('lot_meta', v_lot_meta));
  v_lot_id := (v_result ->> 'lot_id')::uuid;
  v_movement_id := (v_result ->> 'movement_id')::uuid;

  v_movement_meta := jsonb_strip_nulls(jsonb_build_object(
    'source', 'shubo_receive',
    'movement_intent', 'SHUBO_RECEIVE',
    'lot_id', v_lot_id,
    'source_file', p_doc -> 'source_file',
    'source_page', p_doc -> 'source_page',
    'source_row_no', p_doc -> 'source_row_no',
    'source_starter_name', p_doc -> 'source_starter_name',
    'source_hash', p_doc -> 'source_hash'
  ));

  v_line_meta := jsonb_strip_nulls(jsonb_build_object(
    'source', 'shubo_receive',
    'lot_id', v_lot_id,
    'ledger_receipt_source', coalesce(p_doc -> 'ledger_receipt_source', p_doc -> 'source_text'),
    'ledger_receipt_generation', coalesce(p_doc -> 'ledger_receipt_generation', p_doc -> 'shubo_generation'),
    'ledger_receipt_container', coalesce(p_doc -> 'ledger_receipt_container', p_doc -> 'container_text'),
    'ledger_note', coalesce(p_doc -> 'ledger_note', p_doc -> 'notes')
  ));

  update public.lot lot
     set meta = coalesce(lot.meta, '{}'::jsonb) || v_lot_meta,
         updated_at = now()
   where lot.tenant_id = v_tenant
     and lot.id = v_lot_id;

  update public.inv_movements mov
     set reason = nullif(btrim(p_doc ->> 'reason'), ''),
         meta = coalesce(mov.meta, '{}'::jsonb) || v_movement_meta
   where mov.tenant_id = v_tenant
     and mov.id = v_movement_id;

  update public.inv_movement_lines line
     set meta = coalesce(line.meta, '{}'::jsonb) || v_line_meta
   where line.tenant_id = v_tenant
     and line.movement_id = v_movement_id;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant,
    'tenant_scope', 'tenant',
    'action', 'shubo.receive',
    'action_group', 'inventory',
    'action_kind', 'create',
    'severity', 'info',
    'source_name', 'public.shubo_receive',
    'status', 'success',
    'target_type', 'inv_movement',
    'target_id', v_movement_id::text,
    'target_label', p_doc ->> 'doc_no',
    'change_summary', jsonb_build_object('lot_id', v_lot_id, 'movement_id', v_movement_id)
  ));

  return v_result || jsonb_build_object('movement_intent', 'SHUBO_RECEIVE');
end;
$$;

comment on function public.shubo_receive(jsonb) is '{"version":1}';

create or replace function public.shubo_dispose(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_lot_id uuid;
  v_lot record;
  v_uom_id uuid;
  v_result jsonb;
  v_movement_id uuid;
  v_remaining_qty numeric;
  v_movement_meta jsonb;
  v_line_meta jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'SHD001: p_doc object is required';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_lot_id := nullif(p_doc ->> 'lot_id', '')::uuid;
  if v_lot_id is null then
    raise exception 'SHD002: lot_id is required';
  end if;

  if nullif(p_doc ->> 'movement_at', '') is null then
    raise exception 'SHD006: movement_at is required for SHUBO disposal';
  end if;

  if nullif(p_doc ->> 'qty', '') is null then
    raise exception 'SHD007: qty is required for SHUBO disposal';
  end if;

  if nullif(btrim(p_doc ->> 'reason'), '') is null then
    raise exception 'SHD008: reason is required for SHUBO disposal';
  end if;

  select lot.id, lot.uom_id, mat.material_type_id
    into v_lot
  from public.lot lot
  join mes.mst_material mat
    on mat.tenant_id = lot.tenant_id
   and mat.id = lot.material_id
  where lot.tenant_id = v_tenant
    and lot.id = v_lot_id
  for update;

  if not found then
    raise exception 'SHD003: SHUBO lot not found';
  end if;

  if not exists (
    with recursive shubo_type as (
      select td.type_id
      from public.type_def td
      where td.tenant_id = v_tenant
        and td.domain = 'material_type'
        and td.is_active = true
        and td.code = 'SHUBO'

      union all

      select child.type_id
      from public.type_def child
      join shubo_type parent
        on parent.type_id = child.parent_type_id
      where child.tenant_id = v_tenant
        and child.domain = 'material_type'
        and child.is_active = true
    )
    select 1
    where v_lot.material_type_id in (select type_id from shubo_type)
  ) then
    raise exception 'SHD004: lot material must belong to SHUBO material type';
  end if;

  v_uom_id := coalesce(nullif(p_doc ->> 'uom_id', '')::uuid, v_lot.uom_id);
  if not exists (
    select 1
    from public.mst_uom uom
    where uom.id = v_uom_id
      and upper(uom.code) = 'L'
  ) then
    raise exception 'SHD005: SHUBO disposal must use L uom';
  end if;

  v_result := public.raw_material_inventory_dispose(v_lot_id, p_doc || jsonb_build_object('uom_id', v_uom_id));
  v_movement_id := (v_result ->> 'movement_id')::uuid;
  v_remaining_qty := nullif(v_result ->> 'remaining_qty', '')::numeric;

  v_movement_meta := jsonb_strip_nulls(jsonb_build_object(
    'source', 'shubo_dispose',
    'movement_intent', 'SHUBO_DISPOSE',
    'lot_id', v_lot_id,
    'source_file', p_doc -> 'source_file',
    'source_page', p_doc -> 'source_page',
    'source_row_no', p_doc -> 'source_row_no',
    'source_starter_name', p_doc -> 'source_starter_name',
    'source_hash', p_doc -> 'source_hash'
  ));

  v_line_meta := jsonb_strip_nulls(jsonb_build_object(
    'source', 'shubo_dispose',
    'lot_id', v_lot_id,
    'ledger_issue_destination', coalesce(p_doc -> 'ledger_issue_destination', '"廃棄"'::jsonb),
    'ledger_issue_batch_code', p_doc -> 'ledger_issue_batch_code',
    'ledger_balance_after_l', to_jsonb(v_remaining_qty),
    'ledger_note', coalesce(p_doc -> 'ledger_note', p_doc -> 'notes')
  ));

  update public.inv_movements mov
     set reason = coalesce(nullif(p_doc ->> 'reason', ''), mov.reason),
         meta = coalesce(mov.meta, '{}'::jsonb) || v_movement_meta
   where mov.tenant_id = v_tenant
     and mov.id = v_movement_id;

  update public.inv_movement_lines line
     set meta = coalesce(line.meta, '{}'::jsonb) || v_line_meta
   where line.tenant_id = v_tenant
     and line.movement_id = v_movement_id;

  update public.lot lot
     set meta = case
           when coalesce(v_remaining_qty, 0) <= 0
             then coalesce(lot.meta, '{}'::jsonb) || jsonb_build_object('quality_status', 'disposed')
           when p_doc ? 'quality_status'
             then coalesce(lot.meta, '{}'::jsonb) || jsonb_build_object('quality_status', p_doc ->> 'quality_status')
           else coalesce(lot.meta, '{}'::jsonb)
         end,
         updated_at = now()
   where lot.tenant_id = v_tenant
     and lot.id = v_lot_id;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant,
    'tenant_scope', 'tenant',
    'action', 'shubo.dispose',
    'action_group', 'inventory',
    'action_kind', 'delete',
    'severity', 'warning',
    'source_name', 'public.shubo_dispose',
    'status', 'success',
    'target_type', 'inv_movement',
    'target_id', v_movement_id::text,
    'target_label', p_doc ->> 'doc_no',
    'change_summary', jsonb_build_object('lot_id', v_lot_id, 'movement_id', v_movement_id, 'qty', v_result -> 'qty')
  ));

  return v_result || jsonb_build_object('movement_intent', 'SHUBO_DISPOSE');
end;
$$;

comment on function public.shubo_dispose(jsonb) is '{"version":1}';

create or replace function public.shubo_ledger_get(p_filter jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_filter jsonb;
  v_base jsonb;
  v_rows jsonb;
begin
  v_filter := coalesce(p_filter, '{}'::jsonb);
  if jsonb_typeof(v_filter) <> 'object' then
    raise exception 'SHL001: p_filter must be an object';
  end if;

  perform public._assert_tenant();

  v_base := public.inventory_movement_ledger_get(v_filter || jsonb_build_object('material_type_root_code', 'SHUBO'));

  select coalesce(jsonb_agg(
    row_value || jsonb_build_object(
      'shubo_intent',
      coalesce(
        row_value #>> '{movement_meta,movement_intent}',
        case
          when row_value ->> 'doc_type' = 'production_issue'
           and row_value #>> '{movement_meta,source}' = 'batch_step_backflush'
            then 'SHUBO_PITCH'
          when row_value ->> 'doc_type' = 'production_receipt'
           and row_value #>> '{movement_meta,source}' = 'batch_step_intermediate_receipt'
            then coalesce(row_value #>> '{line_meta,shubo_output_intent}', row_value #>> '{movement_meta,shubo_output_intent}', 'SHUBO_CREATE')
          when row_value ->> 'doc_type' = 'waste'
            then 'SHUBO_DISPOSE'
          when row_value ->> 'doc_type' = 'adjustment'
           and coalesce((row_value ->> 'receipt_qty')::numeric, 0) > 0
            then 'SHUBO_RECEIVE'
          else null
        end
      ),
      'receipt_source', row_value #> '{line_meta,ledger_receipt_source}',
      'receipt_generation', row_value #> '{line_meta,ledger_receipt_generation}',
      'receipt_container', row_value #> '{line_meta,ledger_receipt_container}',
      'issue_destination', row_value #> '{line_meta,ledger_issue_destination}',
      'issue_batch_code', row_value #> '{line_meta,ledger_issue_batch_code}',
      'balance_after_l', row_value -> 'balance_after',
      'ledger_note', row_value #> '{line_meta,ledger_note}'
    )
    order by row_ord
  ), '[]'::jsonb)
    into v_rows
  from jsonb_array_elements(coalesce(v_base -> 'rows', '[]'::jsonb)) with ordinality as rows(row_value, row_ord);

  return jsonb_build_object('rows', v_rows);
end;
$$;

comment on function public.shubo_ledger_get(jsonb) is '{"version":1}';

revoke execute on function public.shubo_receive(jsonb) from public, anon;
revoke execute on function public.shubo_dispose(jsonb) from public, anon;
revoke execute on function public.shubo_ledger_get(jsonb) from public, anon;

grant execute on function public.shubo_receive(jsonb) to authenticated, service_role;
grant execute on function public.shubo_dispose(jsonb) to authenticated, service_role;
grant execute on function public.shubo_ledger_get(jsonb) to authenticated, service_role;
