-- Row-versioned procurement commands and PO-aware receiving.

create or replace function public._proc_purchase_order_reconcile(
  p_tenant uuid,
  p_order_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes
as $$
declare
  v_order mes.proc_purchase_order%rowtype;
  v_open numeric;
  v_received numeric;
  v_cancelled numeric;
  v_line_count integer;
begin
  select * into v_order
  from mes.proc_purchase_order purchase_order
  where purchase_order.tenant_id = p_tenant
    and purchase_order.id = p_order_id
  for update;
  if not found then raise exception 'EPO404: purchase order not found'; end if;

  with receipt_totals as (
    select
      movement_line.purchase_order_line_id as line_id,
      sum(
        case when movement.reversal_of_movement_id is null then movement_line.qty else -movement_line.qty end
      ) as received_qty
    from public.inv_movement_lines movement_line
    join public.inv_movements movement
      on movement.tenant_id = movement_line.tenant_id
     and movement.id = movement_line.movement_id
    where movement_line.tenant_id = p_tenant
      and movement_line.purchase_order_line_id is not null
      and (
        movement.status = 'posted'
        or (
          movement.status = 'void'
          and movement.reversal_of_movement_id is null
          and exists (
            select 1 from public.inv_movements reversal
            where reversal.tenant_id = movement.tenant_id
              and reversal.reversal_of_movement_id = movement.id
              and reversal.status = 'posted'
          )
        )
      )
    group by movement_line.purchase_order_line_id
  ),
  balances as (
    select
      order_line.id,
      order_line.ordered_qty,
      order_line.cancelled_qty,
      coalesce(receipt.received_qty, 0) as received_qty,
      order_line.ordered_qty - order_line.cancelled_qty - coalesce(receipt.received_qty, 0) as open_qty
    from mes.proc_purchase_order_line order_line
    left join receipt_totals receipt on receipt.line_id = order_line.id
    where order_line.tenant_id = p_tenant
      and order_line.purchase_order_id = p_order_id
  )
  select
    count(*)::integer,
    coalesce(sum(balances.open_qty * order_line.base_qty_per_purchase_uom), 0),
    coalesce(sum(balances.received_qty * order_line.base_qty_per_purchase_uom), 0),
    coalesce(sum(balances.cancelled_qty * order_line.base_qty_per_purchase_uom), 0)
  into v_line_count, v_open, v_received, v_cancelled
  from balances
  join mes.proc_purchase_order_line order_line on order_line.id = balances.id;

  if v_line_count = 0 then raise exception 'EPO010: purchase order requires at least one line'; end if;
  if v_received < 0 or v_open < 0 then
    raise exception 'EPO901: purchase-order receipt reconciliation is negative';
  end if;

  with receipt_totals as (
    select
      movement_line.purchase_order_line_id as line_id,
      sum(case when movement.reversal_of_movement_id is null then movement_line.qty else -movement_line.qty end) as received_qty
    from public.inv_movement_lines movement_line
    join public.inv_movements movement
      on movement.tenant_id = movement_line.tenant_id
     and movement.id = movement_line.movement_id
    where movement_line.tenant_id = p_tenant
      and movement_line.purchase_order_line_id is not null
      and (
        movement.status = 'posted'
        or (
          movement.status = 'void'
          and movement.reversal_of_movement_id is null
          and exists (
            select 1 from public.inv_movements reversal
            where reversal.tenant_id = movement.tenant_id
              and reversal.reversal_of_movement_id = movement.id
              and reversal.status = 'posted'
          )
        )
      )
    group by movement_line.purchase_order_line_id
  )
  update mes.proc_purchase_order_line order_line
     set status = case
       when order_line.cancelled_qty = order_line.ordered_qty
        and coalesce(receipt.received_qty, 0) = 0 then 'cancelled'::mes.proc_purchase_order_line_status
       when coalesce(receipt.received_qty, 0) = order_line.ordered_qty
        and order_line.cancelled_qty = 0 then 'received'::mes.proc_purchase_order_line_status
       when coalesce(receipt.received_qty, 0) > 0 then 'partially_received'::mes.proc_purchase_order_line_status
       else 'open'::mes.proc_purchase_order_line_status
     end,
     updated_by = auth.uid()
    from receipt_totals receipt
   where order_line.tenant_id = p_tenant
     and order_line.purchase_order_id = p_order_id
     and receipt.line_id = order_line.id
     and order_line.status is distinct from case
       when order_line.cancelled_qty = order_line.ordered_qty
        and coalesce(receipt.received_qty, 0) = 0 then 'cancelled'::mes.proc_purchase_order_line_status
       when coalesce(receipt.received_qty, 0) = order_line.ordered_qty
        and order_line.cancelled_qty = 0 then 'received'::mes.proc_purchase_order_line_status
       when coalesce(receipt.received_qty, 0) > 0 then 'partially_received'::mes.proc_purchase_order_line_status
       else 'open'::mes.proc_purchase_order_line_status
     end;

  -- Lines without receipt rows still need cancellation/open reconciliation.
  update mes.proc_purchase_order_line order_line
     set status = case
       when order_line.cancelled_qty = order_line.ordered_qty
         then 'cancelled'::mes.proc_purchase_order_line_status
       else 'open'::mes.proc_purchase_order_line_status
     end,
     updated_by = auth.uid()
   where order_line.tenant_id = p_tenant
     and order_line.purchase_order_id = p_order_id
     and not exists (
       select 1
       from public.inv_movement_lines movement_line
       where movement_line.tenant_id = p_tenant
         and movement_line.purchase_order_line_id = order_line.id
     )
     and order_line.status is distinct from case
       when order_line.cancelled_qty = order_line.ordered_qty
         then 'cancelled'::mes.proc_purchase_order_line_status
       else 'open'::mes.proc_purchase_order_line_status
     end;

  update mes.proc_purchase_order purchase_order
     set status = case
       when v_open = 0 and v_received > 0 and v_cancelled = 0
         then 'received'::mes.proc_purchase_order_status
       when v_received > 0
         then 'partially_received'::mes.proc_purchase_order_status
       when v_open > 0 and purchase_order.status in ('confirmed', 'partially_received', 'received')
         then 'confirmed'::mes.proc_purchase_order_status
       else purchase_order.status
     end,
     closed_at = case
       when v_open = 0 then coalesce(purchase_order.closed_at, now())
       else null
     end,
     closed_by = case
       when v_open = 0 then coalesce(purchase_order.closed_by, auth.uid())
       else null
     end,
     closure_reason = case
       when v_open = 0 and v_received > 0 and v_cancelled = 0 then 'Fully received'
       when v_open = 0 and v_received > 0 then coalesce(purchase_order.closure_reason, 'Received quantity closed with cancelled remainder')
       when v_open > 0 then null
       else purchase_order.closure_reason
     end,
     updated_by = auth.uid()
   where purchase_order.tenant_id = p_tenant
     and purchase_order.id = p_order_id
     and (
       purchase_order.status is distinct from case
         when v_open = 0 and v_received > 0 and v_cancelled = 0 then 'received'::mes.proc_purchase_order_status
         when v_received > 0 then 'partially_received'::mes.proc_purchase_order_status
         when v_open > 0 and purchase_order.status in ('confirmed', 'partially_received', 'received') then 'confirmed'::mes.proc_purchase_order_status
         else purchase_order.status
       end
       or purchase_order.closed_at is distinct from case when v_open = 0 then coalesce(purchase_order.closed_at, now()) else null end
     );

  select * into v_order
  from mes.proc_purchase_order purchase_order
  where purchase_order.tenant_id = p_tenant and purchase_order.id = p_order_id;

  return jsonb_build_object(
    'order_id', p_order_id,
    'status', v_order.status,
    'row_version', v_order.row_version,
    'open_base_qty', round(v_open, 6)::text,
    'received_base_qty', round(v_received, 6)::text,
    'cancelled_base_qty', round(v_cancelled, 6)::text,
    'closed_at', v_order.closed_at
  );
end;
$$;
comment on function public._proc_purchase_order_reconcile(uuid, uuid) is '{"version":1}';

create or replace function public.purchase_order_save_command(
  p_order_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes, audit_internal
as $$
declare
  v_tenant uuid;
  v_actor uuid := auth.uid();
  v_request_key text;
  v_hash text;
  v_receipt jsonb;
  v_receipt_id uuid;
  v_order mes.proc_purchase_order%rowtype;
  v_supplier uuid;
  v_currency text;
  v_expected bigint;
  v_line jsonb;
  v_line_id uuid;
  v_line_expected bigint;
  v_material uuid;
  v_destination uuid;
  v_purchase_uom uuid;
  v_base_uom uuid;
  v_ordered_qty numeric;
  v_factor numeric;
  v_delivery date;
  v_line_count integer := 0;
  v_lines jsonb;
  v_result jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object'
     or jsonb_typeof(coalesce(p_doc -> 'lines', 'null'::jsonb)) <> 'array' then
    raise exception 'EPO001: order document with lines is required';
  end if;
  v_tenant := public._assert_tenant();
  v_request_key := nullif(btrim(p_doc ->> 'request_key'), '');
  if v_request_key is null then raise exception 'EPO002: request_key is required'; end if;
  v_hash := md5(p_doc::text);
  v_receipt := public._equipment_command_begin(v_tenant, 'purchase_order_save', v_request_key, v_hash);
  if coalesce((v_receipt ->> 'replay')::boolean, false) then return v_receipt -> 'result'; end if;
  v_receipt_id := (v_receipt ->> 'receipt_id')::uuid;

  v_supplier := nullif(p_doc ->> 'supplier_site_id', '')::uuid;
  v_currency := upper(nullif(btrim(p_doc ->> 'currency_code'), ''));
  v_expected := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  if v_supplier is null or v_currency is null then
    raise exception 'EPO003: supplier_site_id and currency_code are required';
  end if;
  if not exists (
    select 1
    from public.mst_sites supplier
    join public.registry_def definition on definition.def_id = supplier.site_type_id
    where supplier.tenant_id = v_tenant
      and supplier.id = v_supplier
      and supplier.active
      and definition.kind = 'site_type'
      and definition.def_key = 'supplier'
      and definition.is_active
      and (definition.scope = 'system' or (definition.scope = 'tenant' and definition.owner_id = v_tenant))
  ) then
    raise exception 'EPO004: supplier must be an active supplier site in the current tenant';
  end if;

  if p_order_id is null then
    insert into mes.proc_purchase_order (
      tenant_id, order_no, supplier_site_id, currency_code, ordered_on,
      supplier_snapshot_json, note, created_by, updated_by
    )
    select
      v_tenant,
      coalesce(nullif(btrim(p_doc ->> 'order_no'), ''),
        'PO-' || to_char((now() at time zone 'Asia/Tokyo')::date, 'YYYYMMDD') || '-' || upper(substr(md5(v_request_key), 1, 6))),
      supplier.id,
      v_currency,
      coalesce(nullif(p_doc ->> 'ordered_on', '')::date, (now() at time zone 'Asia/Tokyo')::date),
      jsonb_build_object('name', supplier.name, 'address', supplier.address, 'contact', supplier.contact),
      nullif(p_doc ->> 'note', ''),
      v_actor, v_actor
    from public.mst_sites supplier
    where supplier.tenant_id = v_tenant and supplier.id = v_supplier
    returning * into v_order;
  else
    select * into v_order
    from mes.proc_purchase_order purchase_order
    where purchase_order.tenant_id = v_tenant and purchase_order.id = p_order_id
    for update;
    if not found then raise exception 'EPO404: purchase order not found'; end if;
    if v_order.status <> 'draft' or v_order.closed_at is not null then
      raise exception 'EPO005: only an open draft order can be edited';
    end if;
    if v_expected is null or v_order.row_version <> v_expected then
      raise exception 'EPO409: purchase order row version changed';
    end if;
    update mes.proc_purchase_order purchase_order
       set order_no = coalesce(nullif(btrim(p_doc ->> 'order_no'), ''), purchase_order.order_no),
           supplier_site_id = v_supplier,
           currency_code = v_currency,
           ordered_on = coalesce(nullif(p_doc ->> 'ordered_on', '')::date, purchase_order.ordered_on),
           supplier_snapshot_json = (
             select jsonb_build_object('name', supplier.name, 'address', supplier.address, 'contact', supplier.contact)
             from public.mst_sites supplier where supplier.id = v_supplier
           ),
           note = nullif(p_doc ->> 'note', ''),
           updated_by = v_actor
     where purchase_order.id = p_order_id
     returning * into v_order;
  end if;

  -- Draft lines omitted by the complete desired set are removed.
  delete from mes.proc_purchase_order_line order_line
   where order_line.tenant_id = v_tenant
     and order_line.purchase_order_id = v_order.id
     and not exists (
       select 1 from jsonb_array_elements(p_doc -> 'lines') item
       where nullif(item ->> 'id', '')::uuid = order_line.id
     );

  for v_line in select value from jsonb_array_elements(p_doc -> 'lines') line(value)
  loop
    v_line_count := v_line_count + 1;
    v_line_id := nullif(v_line ->> 'id', '')::uuid;
    v_line_expected := nullif(v_line ->> 'expected_row_version', '')::bigint;
    v_material := nullif(v_line ->> 'material_id', '')::uuid;
    v_destination := nullif(v_line ->> 'destination_site_id', '')::uuid;
    v_purchase_uom := nullif(v_line ->> 'purchase_uom_id', '')::uuid;
    v_base_uom := nullif(v_line ->> 'base_uom_id', '')::uuid;
    v_ordered_qty := nullif(v_line ->> 'ordered_qty', '')::numeric;
    v_factor := nullif(v_line ->> 'base_qty_per_purchase_uom', '')::numeric;
    v_delivery := nullif(v_line ->> 'scheduled_delivery_date', '')::date;
    if v_material is null or v_destination is null or v_purchase_uom is null or v_base_uom is null
       or v_ordered_qty is null or v_ordered_qty <= 0 or v_factor is null or v_factor <= 0
       or v_delivery is null then
      raise exception 'EPO006: every line requires material, destination, UOMs, positive quantity/factor, and delivery date';
    end if;
    if nullif(v_line ->> 'unit_price', '')::numeric < 0 then
      raise exception 'EPO013: unit price must be non-negative';
    end if;
    if not exists (
      select 1 from mes.mst_material material
      where material.tenant_id = v_tenant and material.id = v_material
        and material.base_uom_id = v_base_uom
    ) then raise exception 'EPO007: material/base UOM mismatch'; end if;
    if not exists (
      select 1 from public.mst_sites site
      where site.tenant_id = v_tenant and site.id = v_destination and site.active
    ) then raise exception 'EPO008: active destination site not found'; end if;
    perform public._raw_material_assert_inventory_counting_site(v_tenant, v_destination, 'EPO012');
    if not exists (
      select 1 from public.mst_uom purchase_uom, public.mst_uom base_uom
      where purchase_uom.id = v_purchase_uom and base_uom.id = v_base_uom
        and (
          purchase_uom.scope = 'system'
          or (purchase_uom.scope = 'tenant' and purchase_uom.owner_id = v_tenant)
        )
        and (
          purchase_uom.id = base_uom.id
          or (
            purchase_uom.dimension = base_uom.dimension
            and lower(coalesce(purchase_uom.base_code, purchase_uom.code)) = lower(coalesce(base_uom.base_code, base_uom.code))
          )
        )
        and purchase_uom.base_factor > 0
        and base_uom.base_factor > 0
        and round(v_factor, 12) = round(purchase_uom.base_factor / base_uom.base_factor, 12)
    ) then raise exception 'EPO011: conversion factor must match the compatible UOM master conversion'; end if;

    if v_line_id is null then
      insert into mes.proc_purchase_order_line (
        tenant_id, purchase_order_id, line_no, material_id, destination_site_id,
        ordered_qty, purchase_uom_id, base_uom_id, base_qty_per_purchase_uom,
        scheduled_delivery_date, supplier_material_code, unit_price,
        policy_snapshot_json, note, created_by, updated_by
      ) values (
        v_tenant, v_order.id, coalesce(nullif(v_line ->> 'line_no', '')::integer, v_line_count),
        v_material, v_destination, v_ordered_qty, v_purchase_uom, v_base_uom, v_factor,
        v_delivery, nullif(v_line ->> 'supplier_material_code', ''),
        case
          when v_currency = 'JPY' then trunc(nullif(v_line ->> 'unit_price', '')::numeric)
          else nullif(v_line ->> 'unit_price', '')::numeric
        end,
        coalesce(v_line -> 'policy_snapshot_json', '{}'::jsonb),
        nullif(v_line ->> 'note', ''), v_actor, v_actor
      );
    else
      perform 1
      from mes.proc_purchase_order_line order_line
      where order_line.tenant_id = v_tenant
        and order_line.id = v_line_id
        and order_line.purchase_order_id = v_order.id
        and order_line.row_version = v_line_expected
      for update;
      if not found then raise exception 'EPO409: purchase-order line row version changed'; end if;
      update mes.proc_purchase_order_line order_line
         set line_no = coalesce(nullif(v_line ->> 'line_no', '')::integer, order_line.line_no),
             material_id = v_material,
             destination_site_id = v_destination,
             ordered_qty = v_ordered_qty,
             purchase_uom_id = v_purchase_uom,
             base_uom_id = v_base_uom,
             base_qty_per_purchase_uom = v_factor,
             scheduled_delivery_date = v_delivery,
             supplier_material_code = nullif(v_line ->> 'supplier_material_code', ''),
             unit_price = case
               when v_currency = 'JPY' then trunc(nullif(v_line ->> 'unit_price', '')::numeric)
               else nullif(v_line ->> 'unit_price', '')::numeric
             end,
             policy_snapshot_json = coalesce(v_line -> 'policy_snapshot_json', order_line.policy_snapshot_json),
             note = nullif(v_line ->> 'note', ''),
             updated_by = v_actor
       where order_line.id = v_line_id;
    end if;
  end loop;
  if v_line_count = 0 then raise exception 'EPO010: purchase order requires at least one line'; end if;

  select coalesce(jsonb_agg(to_jsonb(order_line) order by order_line.line_no), '[]'::jsonb)
  into v_lines
  from mes.proc_purchase_order_line order_line
  where order_line.tenant_id = v_tenant and order_line.purchase_order_id = v_order.id;
  select * into v_order from mes.proc_purchase_order where id = v_order.id;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'tenant_scope', 'tenant',
    'action', 'procurement.purchase_order.save', 'action_group', 'procurement',
    'action_kind', 'update', 'severity', 'info',
    'source_name', 'public.purchase_order_save_command', 'status', 'success',
    'target_type', 'proc_purchase_order', 'target_id', v_order.id::text,
    'target_label', v_order.order_no,
    'change_summary', jsonb_build_object('line_count', v_line_count)
  ));
  v_result := jsonb_build_object('order', to_jsonb(v_order), 'lines', v_lines);
  return public._equipment_command_finish(v_tenant, v_receipt_id, v_result, 'proc_purchase_order', v_order.id);
end;
$$;
comment on function public.purchase_order_save_command(uuid, jsonb) is '{"version":1}';

create or replace function public.purchase_order_transition_command(
  p_order_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes, audit_internal
as $$
declare
  v_tenant uuid;
  v_actor uuid := auth.uid();
  v_order mes.proc_purchase_order%rowtype;
  v_transition text;
  v_reason text;
  v_request_key text;
  v_expected bigint;
  v_hash text;
  v_receipt jsonb;
  v_receipt_id uuid;
  v_received numeric;
  v_reconciliation_error boolean;
  v_order_line record;
  v_result jsonb;
begin
  if p_order_id is null or p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'EPT001: order and transition document are required';
  end if;
  v_tenant := public._assert_tenant_admin();
  v_transition := lower(nullif(btrim(p_doc ->> 'transition'), ''));
  v_reason := nullif(btrim(p_doc ->> 'reason'), '');
  v_request_key := nullif(btrim(p_doc ->> 'request_key'), '');
  v_expected := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  if v_transition not in ('submit', 'confirm', 'cancel') or v_request_key is null or v_expected is null then
    raise exception 'EPT002: transition, request_key, and expected_row_version are required';
  end if;
  if v_transition = 'cancel' and v_reason is null then raise exception 'EPT003: cancellation reason is required'; end if;
  v_hash := md5(p_doc::text || p_order_id::text);
  v_receipt := public._equipment_command_begin(v_tenant, 'purchase_order_transition', v_request_key, v_hash);
  if coalesce((v_receipt ->> 'replay')::boolean, false) then return v_receipt -> 'result'; end if;
  v_receipt_id := (v_receipt ->> 'receipt_id')::uuid;

  select * into v_order
  from mes.proc_purchase_order purchase_order
  where purchase_order.tenant_id = v_tenant and purchase_order.id = p_order_id
  for update;
  if not found then raise exception 'EPO404: purchase order not found'; end if;
  if v_order.row_version <> v_expected then raise exception 'EPO409: purchase order row version changed'; end if;
  if v_order.closed_at is not null then raise exception 'EPT004: closed order cannot transition'; end if;
  perform 1 from mes.proc_purchase_order_line
  where tenant_id = v_tenant and purchase_order_id = p_order_id
  order by id for update;

  if v_transition = 'submit' then
    if v_order.status <> 'draft' then raise exception 'EPT005: only draft order can be submitted'; end if;
    if not exists (
      select 1
      from public.mst_sites supplier
      join public.registry_def definition on definition.def_id = supplier.site_type_id
      where supplier.tenant_id = v_tenant
        and supplier.id = v_order.supplier_site_id
        and supplier.active
        and definition.kind = 'site_type'
        and definition.def_key = 'supplier'
        and definition.is_active
        and (definition.scope = 'system' or (definition.scope = 'tenant' and definition.owner_id = v_tenant))
    ) then
      raise exception 'EPT008: supplier is no longer an active supplier site';
    end if;
    if not exists (
      select 1 from mes.proc_purchase_order_line order_line
      where order_line.tenant_id = v_tenant and order_line.purchase_order_id = p_order_id
    ) then
      raise exception 'EPO010: purchase order requires at least one line';
    end if;
    for v_order_line in
      select order_line.*
      from mes.proc_purchase_order_line order_line
      where order_line.tenant_id = v_tenant and order_line.purchase_order_id = p_order_id
      order by order_line.id
    loop
      if not exists (
        select 1 from public.mst_sites site
        where site.tenant_id = v_tenant
          and site.id = v_order_line.destination_site_id
          and site.active
      ) then
        raise exception 'EPT009: destination site is no longer active';
      end if;
      perform public._raw_material_assert_inventory_counting_site(
        v_tenant, v_order_line.destination_site_id, 'EPT009'
      );
      if not exists (
        select 1
        from mes.mst_material material
        join public.mst_uom base_uom on base_uom.id = material.base_uom_id
        join public.mst_uom purchase_uom on purchase_uom.id = v_order_line.purchase_uom_id
        where material.tenant_id = v_tenant
          and material.id = v_order_line.material_id
          and material.base_uom_id = v_order_line.base_uom_id
          and purchase_uom.base_factor > 0
          and base_uom.base_factor > 0
          and purchase_uom.dimension = base_uom.dimension
          and lower(coalesce(purchase_uom.base_code, purchase_uom.code)) = lower(coalesce(base_uom.base_code, base_uom.code))
          and round(v_order_line.base_qty_per_purchase_uom, 12) = round(purchase_uom.base_factor / base_uom.base_factor, 12)
      ) then
        raise exception 'EPT010: purchase-order UOM conversion is no longer valid';
      end if;
    end loop;
    update mes.proc_purchase_order
       set status = 'submitted', submitted_at = now(), submitted_by = v_actor, updated_by = v_actor
     where id = p_order_id returning * into v_order;
  elsif v_transition = 'confirm' then
    if v_order.status <> 'submitted' then raise exception 'EPT006: only submitted order can be confirmed'; end if;
    if not exists (
      select 1
      from public.mst_sites supplier
      join public.registry_def definition on definition.def_id = supplier.site_type_id
      where supplier.tenant_id = v_tenant
        and supplier.id = v_order.supplier_site_id
        and supplier.active
        and definition.kind = 'site_type'
        and definition.def_key = 'supplier'
        and definition.is_active
        and (definition.scope = 'system' or (definition.scope = 'tenant' and definition.owner_id = v_tenant))
    ) then
      raise exception 'EPT008: supplier is no longer an active supplier site';
    end if;
    for v_order_line in
      select order_line.*
      from mes.proc_purchase_order_line order_line
      where order_line.tenant_id = v_tenant and order_line.purchase_order_id = p_order_id
      order by order_line.id
    loop
      if not exists (
        select 1 from public.mst_sites site
        where site.tenant_id = v_tenant
          and site.id = v_order_line.destination_site_id
          and site.active
      ) then
        raise exception 'EPT009: destination site is no longer active';
      end if;
      perform public._raw_material_assert_inventory_counting_site(
        v_tenant, v_order_line.destination_site_id, 'EPT009'
      );
    end loop;
    update mes.proc_purchase_order
       set status = 'confirmed', confirmed_at = now(), confirmed_by = v_actor, updated_by = v_actor
     where id = p_order_id returning * into v_order;
  else
    if v_order.status not in ('draft', 'submitted', 'confirmed', 'partially_received') then
      raise exception 'EPT007: order cannot be cancelled from its current status';
    end if;

    select exists (
      select 1
      from mes.proc_purchase_order_line order_line
      where order_line.tenant_id = v_tenant
        and order_line.purchase_order_id = p_order_id
        and (
          select coalesce(sum(
            case when movement.reversal_of_movement_id is null then movement_line.qty else -movement_line.qty end
          ), 0)
          from public.inv_movement_lines movement_line
          join public.inv_movements movement
            on movement.tenant_id = movement_line.tenant_id
           and movement.id = movement_line.movement_id
          where movement_line.tenant_id = v_tenant
            and movement_line.purchase_order_line_id = order_line.id
            and (
              movement.status = 'posted'
              or (
                movement.status = 'void'
                and movement.reversal_of_movement_id is null
                and exists (
                  select 1 from public.inv_movements reversal
                  where reversal.tenant_id = movement.tenant_id
                    and reversal.reversal_of_movement_id = movement.id
                    and reversal.status = 'posted'
                )
              )
            )
        ) not between 0 and (order_line.ordered_qty - order_line.cancelled_qty)
    ) into v_reconciliation_error;
    if v_reconciliation_error then
      raise exception 'EPO901: purchase-order receipt reconciliation is negative';
    end if;

    with received as (
      select
        movement_line.purchase_order_line_id as line_id,
        coalesce(sum(case when movement.reversal_of_movement_id is null then movement_line.qty else -movement_line.qty end), 0) as qty
      from public.inv_movement_lines movement_line
      join public.inv_movements movement
        on movement.tenant_id = movement_line.tenant_id and movement.id = movement_line.movement_id
      where movement_line.tenant_id = v_tenant
        and movement_line.purchase_order_line_id in (
          select id from mes.proc_purchase_order_line where purchase_order_id = p_order_id
        )
        and (
          movement.status = 'posted'
          or (movement.status = 'void' and movement.reversal_of_movement_id is null and exists (
            select 1 from public.inv_movements reversal
            where reversal.tenant_id = movement.tenant_id
              and reversal.reversal_of_movement_id = movement.id and reversal.status = 'posted'
          ))
        )
      group by movement_line.purchase_order_line_id
    )
    update mes.proc_purchase_order_line order_line
       set cancelled_qty = order_line.ordered_qty - coalesce(received.qty, 0),
           cancelled_at = case when order_line.ordered_qty - coalesce(received.qty, 0) > 0 then now() else null end,
           cancelled_by = case when order_line.ordered_qty - coalesce(received.qty, 0) > 0 then v_actor else null end,
           cancellation_reason = case when order_line.ordered_qty - coalesce(received.qty, 0) > 0 then v_reason else null end,
           status = case
             when coalesce(received.qty, 0) = 0 then 'cancelled'::mes.proc_purchase_order_line_status
             when coalesce(received.qty, 0) = order_line.ordered_qty then 'received'::mes.proc_purchase_order_line_status
             else 'partially_received'::mes.proc_purchase_order_line_status
           end,
           updated_by = v_actor
      from (select order_line_inner.id, coalesce(received_inner.qty, 0) as qty
            from mes.proc_purchase_order_line order_line_inner
            left join received received_inner on received_inner.line_id = order_line_inner.id
            where order_line_inner.purchase_order_id = p_order_id) received
     where order_line.id = received.id;

    select coalesce(sum(
      case when movement.reversal_of_movement_id is null then movement_line.qty else -movement_line.qty end
    ), 0) into v_received
    from public.inv_movement_lines movement_line
    join public.inv_movements movement
      on movement.tenant_id = movement_line.tenant_id and movement.id = movement_line.movement_id
    where movement_line.tenant_id = v_tenant
      and movement_line.purchase_order_line_id in (
        select id from mes.proc_purchase_order_line where purchase_order_id = p_order_id
      )
      and (
        movement.status = 'posted'
        or (
          movement.status = 'void'
          and movement.reversal_of_movement_id is null
          and exists (
            select 1 from public.inv_movements reversal
            where reversal.tenant_id = movement.tenant_id
              and reversal.reversal_of_movement_id = movement.id
              and reversal.status = 'posted'
          )
        )
      );

    update mes.proc_purchase_order
       set status = case
             when v_received > 0 then 'partially_received'::mes.proc_purchase_order_status
             else 'cancelled'::mes.proc_purchase_order_status
           end,
           cancelled_at = now(), cancelled_by = v_actor, cancellation_reason = v_reason,
           closed_at = now(), closed_by = v_actor, closure_reason = v_reason,
           updated_by = v_actor
     where id = p_order_id returning * into v_order;
  end if;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'tenant_scope', 'tenant',
    'action', 'procurement.purchase_order.' || v_transition,
    'action_group', 'procurement', 'action_kind', 'transition',
    'severity', case when v_transition = 'cancel' then 'warning' else 'info' end,
    'source_name', 'public.purchase_order_transition_command', 'status', 'success',
    'target_type', 'proc_purchase_order', 'target_id', p_order_id::text,
    'target_label', v_order.order_no,
    'change_summary', jsonb_build_object('transition', v_transition, 'reason', v_reason)
  ));
  v_result := jsonb_build_object('order', to_jsonb(v_order));
  return public._equipment_command_finish(v_tenant, v_receipt_id, v_result, 'proc_purchase_order', p_order_id);
end;
$$;
comment on function public.purchase_order_transition_command(uuid, jsonb) is '{"version":1}';

create or replace function public.purchase_order_receipt_preview(
  p_order_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes
as $$
declare
  v_tenant uuid;
  v_order mes.proc_purchase_order%rowtype;
  v_destination uuid;
  v_expected bigint;
  v_line jsonb;
  v_order_line mes.proc_purchase_order_line%rowtype;
  v_qty numeric;
  v_received numeric;
  v_open numeric;
  v_result_lines jsonb := '[]'::jsonb;
begin
  if p_order_id is null or p_doc is null or jsonb_typeof(p_doc) <> 'object'
     or jsonb_typeof(coalesce(p_doc -> 'lines', 'null'::jsonb)) <> 'array' then
    raise exception 'EPR001: order and receipt lines are required';
  end if;
  v_tenant := public._assert_tenant();
  v_destination := nullif(p_doc ->> 'destination_site_id', '')::uuid;
  v_expected := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  if v_destination is null or v_expected is null then
    raise exception 'EPR002: destination_site_id and expected_row_version are required';
  end if;
  select * into v_order from mes.proc_purchase_order purchase_order
  where purchase_order.tenant_id = v_tenant and purchase_order.id = p_order_id;
  if not found then raise exception 'EPO404: purchase order not found'; end if;
  if v_order.row_version <> v_expected then raise exception 'EPO409: purchase order row version changed'; end if;
  if v_order.status not in ('confirmed', 'partially_received') or v_order.closed_at is not null then
    raise exception 'EPR003: order is not open for receiving';
  end if;
  if not exists (
    select 1 from public.mst_sites site
    where site.tenant_id = v_tenant and site.id = v_destination and site.active
  ) then
    raise exception 'EPR010: destination site is no longer active';
  end if;
  perform public._raw_material_assert_inventory_counting_site(v_tenant, v_destination, 'EPR010');

  for v_line in select value from jsonb_array_elements(p_doc -> 'lines') line(value)
  loop
    v_qty := nullif(v_line ->> 'qty', '')::numeric;
    select * into v_order_line
    from mes.proc_purchase_order_line order_line
    where order_line.tenant_id = v_tenant
      and order_line.id = nullif(v_line ->> 'order_line_id', '')::uuid
      and order_line.purchase_order_id = p_order_id;
    if not found then raise exception 'EPR004: receipt line does not belong to order'; end if;
    if v_order_line.destination_site_id <> v_destination then
      raise exception 'EPR005: receipt contains mixed or incorrect destination sites';
    end if;
    if v_order_line.row_version <> nullif(v_line ->> 'expected_row_version', '')::bigint then
      raise exception 'EPO409: purchase-order line row version changed';
    end if;
    if v_qty is null or v_qty <= 0 then raise exception 'EPR006: receipt quantity must be positive'; end if;

    select coalesce(sum(case when movement.reversal_of_movement_id is null then movement_line.qty else -movement_line.qty end), 0)
    into v_received
    from public.inv_movement_lines movement_line
    join public.inv_movements movement
      on movement.tenant_id = movement_line.tenant_id and movement.id = movement_line.movement_id
    where movement_line.tenant_id = v_tenant
      and movement_line.purchase_order_line_id = v_order_line.id
      and (
        movement.status = 'posted'
        or (movement.status = 'void' and movement.reversal_of_movement_id is null and exists (
          select 1 from public.inv_movements reversal
          where reversal.tenant_id = movement.tenant_id
            and reversal.reversal_of_movement_id = movement.id and reversal.status = 'posted'
        ))
      );
    v_open := v_order_line.ordered_qty - v_order_line.cancelled_qty - v_received;
    if v_received < 0 or v_open < 0 then raise exception 'EPO901: purchase-order receipt reconciliation is negative'; end if;
    if v_qty > v_open then raise exception 'EPR007: receipt quantity exceeds open quantity'; end if;

    if nullif(v_line ->> 'existing_lot_id', '') is not null and not exists (
      select 1 from public.lot lot
      where lot.tenant_id = v_tenant
        and lot.id = (v_line ->> 'existing_lot_id')::uuid
        and lot.material_id = v_order_line.material_id
        and lot.site_id = v_destination
        and lot.uom_id = v_order_line.purchase_uom_id
        and lot.status = 'active'
    ) then raise exception 'EPR008: existing lot is not compatible'; end if;

    v_result_lines := v_result_lines || jsonb_build_array(jsonb_build_object(
      'order_line_id', v_order_line.id,
      'line_no', v_order_line.line_no,
      'material_id', v_order_line.material_id,
      'destination_site_id', v_destination,
      'qty', v_qty::text,
      'uom_id', v_order_line.purchase_uom_id,
      'open_qty_before', v_open::text,
      'open_qty_after', (v_open - v_qty)::text,
      'existing_lot_id', nullif(v_line ->> 'existing_lot_id', '')::uuid,
      'lot_no', nullif(v_line ->> 'lot_no', ''),
      'expires_at', nullif(v_line ->> 'expires_at', '')::timestamptz,
      'attr_values', coalesce(v_line -> 'attr_values', '[]'::jsonb),
      'notes', nullif(v_line ->> 'notes', '')
    ));
  end loop;
  if jsonb_array_length(v_result_lines) = 0 then raise exception 'EPR009: at least one receipt line is required'; end if;
  return jsonb_build_object(
    'order_id', p_order_id,
    'order_no', v_order.order_no,
    'supplier_site_id', v_order.supplier_site_id,
    'destination_site_id', v_destination,
    'lines', v_result_lines
  );
end;
$$;
comment on function public.purchase_order_receipt_preview(uuid, jsonb) is '{"version":1}';

create or replace function public.purchase_order_receipt_post(
  p_order_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes, audit_internal
as $$
declare
  v_tenant uuid;
  v_request_key text;
  v_hash text;
  v_command_receipt jsonb;
  v_command_receipt_id uuid;
  v_order mes.proc_purchase_order%rowtype;
  v_plan jsonb;
  v_line jsonb;
  v_saved jsonb;
  v_posted jsonb;
  v_movement_id uuid;
  v_movement_line record;
  v_lot_id uuid;
  v_existing boolean;
  v_reconcile jsonb;
  v_result jsonb;
begin
  if p_order_id is null or p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'EPP001: order and receipt document are required';
  end if;
  v_tenant := public._assert_tenant_admin();
  v_request_key := nullif(btrim(p_doc ->> 'request_key'), '');
  if v_request_key is null then raise exception 'EPP002: request_key is required'; end if;
  if nullif(p_doc ->> 'movement_at', '') is not null
     and (p_doc ->> 'movement_at') !~ '(Z|[+-][0-9]{2}:[0-9]{2})$' then
    raise exception 'EPP003: movement_at must include an explicit UTC offset';
  end if;
  v_hash := md5(p_doc::text || p_order_id::text);
  v_command_receipt := public._equipment_command_begin(v_tenant, 'purchase_order_receipt_post', v_request_key, v_hash);
  if coalesce((v_command_receipt ->> 'replay')::boolean, false) then return v_command_receipt -> 'result'; end if;
  v_command_receipt_id := (v_command_receipt ->> 'receipt_id')::uuid;

  select * into v_order from mes.proc_purchase_order purchase_order
  where purchase_order.tenant_id = v_tenant and purchase_order.id = p_order_id
  for update;
  if not found then raise exception 'EPO404: purchase order not found'; end if;
  perform 1 from mes.proc_purchase_order_line order_line
  where order_line.tenant_id = v_tenant and order_line.purchase_order_id = p_order_id
  order by order_line.id for update;
  v_plan := public.purchase_order_receipt_preview(p_order_id, p_doc);

  v_saved := public.raw_material_receipt_save(jsonb_build_object(
    'doc_no', 'PO-RCV-' || upper(substr(md5(v_tenant::text || ':' || v_request_key), 1, 18)),
    'movement_at', coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, now()),
    'src_site_id', v_order.supplier_site_id,
    'dest_site_id', v_plan ->> 'destination_site_id',
    'notes', nullif(p_doc ->> 'notes', ''),
    'meta', jsonb_build_object('purchase_order_id', p_order_id, 'request_key', v_request_key),
    'lines', (
      select jsonb_agg(jsonb_build_object(
        'line_no', (line ->> 'line_no')::integer,
        'material_id', line ->> 'material_id',
        'qty', line ->> 'qty',
        'uom_id', line ->> 'uom_id',
        'notes', line ->> 'notes',
        'meta', jsonb_build_object('purchase_order_line_id', line ->> 'order_line_id')
      )) from jsonb_array_elements(v_plan -> 'lines') line
    )
  ));
  v_movement_id := (v_saved ->> 'movement_id')::uuid;

  update public.inv_movement_lines movement_line
     set purchase_order_line_id = (plan_line.value ->> 'order_line_id')::uuid,
         lot_id = nullif(plan_line.value ->> 'existing_lot_id', '')::uuid,
         meta = coalesce(movement_line.meta, '{}'::jsonb)
           || jsonb_build_object(
             'purchase_order_id', p_order_id,
             'purchase_order_line_id', plan_line.value ->> 'order_line_id',
             'purchase_uom_id', order_line.purchase_uom_id,
             'base_uom_id', order_line.base_uom_id,
             'base_qty_per_purchase_uom', order_line.base_qty_per_purchase_uom::text
           )
    from jsonb_array_elements(v_plan -> 'lines') plan_line(value)
    join mes.proc_purchase_order_line order_line
      on order_line.tenant_id = v_tenant
     and order_line.id = (plan_line.value ->> 'order_line_id')::uuid
   where movement_line.tenant_id = v_tenant
     and movement_line.movement_id = v_movement_id
     and movement_line.line_no = (plan_line.value ->> 'line_no')::integer;

  v_posted := public.raw_material_receipt_post(v_movement_id);

  for v_movement_line in
    select movement_line.*, plan_line.value as plan_line
    from public.inv_movement_lines movement_line
    join lateral jsonb_array_elements(v_plan -> 'lines') plan_line(value)
      on (plan_line.value ->> 'line_no')::integer = movement_line.line_no
    where movement_line.tenant_id = v_tenant and movement_line.movement_id = v_movement_id
    order by movement_line.line_no
  loop
    v_lot_id := v_movement_line.lot_id;
    v_existing := nullif(v_movement_line.plan_line ->> 'existing_lot_id', '') is not null;
    if v_existing then
      update public.lot lot
         set qty = lot.qty + v_movement_line.qty, updated_at = now()
       where lot.tenant_id = v_tenant and lot.id = v_lot_id;
    end if;
    update public.lot lot
       set lot_no = coalesce(nullif(v_movement_line.plan_line ->> 'lot_no', ''), lot.lot_no),
           expires_at = coalesce(nullif(v_movement_line.plan_line ->> 'expires_at', '')::timestamptz, lot.expires_at),
           updated_at = now()
     where lot.tenant_id = v_tenant and lot.id = v_lot_id;
    perform public._raw_material_save_lot_attrs(
      v_tenant, v_lot_id, coalesce(v_movement_line.plan_line -> 'attr_values', '[]'::jsonb), '[]'::jsonb
    );
    perform public._raw_material_refresh_projection_locked(v_tenant, v_lot_id);
  end loop;

  v_reconcile := public._proc_purchase_order_reconcile(v_tenant, p_order_id);
  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'tenant_scope', 'tenant',
    'action', 'procurement.receipt.post', 'action_group', 'procurement',
    'action_kind', 'create', 'severity', 'info',
    'source_name', 'public.purchase_order_receipt_post', 'status', 'success',
    'target_type', 'inv_movement', 'target_id', v_movement_id::text,
    'parent_type', 'proc_purchase_order', 'parent_id', p_order_id::text,
    'idempotency_key', v_request_key,
    'change_summary', jsonb_build_object('line_count', jsonb_array_length(v_plan -> 'lines'))
  ));
  v_result := jsonb_build_object(
    'order_id', p_order_id,
    'movement_id', v_movement_id,
    'lot_ids', v_posted -> 'lot_ids',
    'reconciliation', v_reconcile
  );
  return public._equipment_command_finish(v_tenant, v_command_receipt_id, v_result, 'inv_movement', v_movement_id);
end;
$$;
comment on function public.purchase_order_receipt_post(uuid, jsonb) is '{"version":1}';

create or replace function public.purchase_order_receipt_reverse(
  p_movement_id uuid,
  p_reason text,
  p_request_key text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes, audit_internal
as $$
declare
  v_tenant uuid;
  v_reason text := nullif(btrim(p_reason), '');
  v_request_key text := nullif(btrim(p_request_key), '');
  v_hash text;
  v_command_receipt jsonb;
  v_command_receipt_id uuid;
  v_original public.inv_movements%rowtype;
  v_reversal_id uuid;
  v_line record;
  v_reversal_line_id uuid;
  v_order_id uuid;
  v_order_ids uuid[] := '{}'::uuid[];
  v_total_line_count integer;
  v_invalid_line_count integer;
  v_result jsonb;
begin
  if p_movement_id is null or v_reason is null or v_request_key is null then
    raise exception 'EPRV001: movement, reason, and request_key are required';
  end if;
  v_tenant := public._assert_tenant_admin();
  v_hash := md5(p_movement_id::text || ':' || v_reason);
  v_command_receipt := public._equipment_command_begin(v_tenant, 'purchase_order_receipt_reverse', v_request_key, v_hash);
  if coalesce((v_command_receipt ->> 'replay')::boolean, false) then return v_command_receipt -> 'result'; end if;
  v_command_receipt_id := (v_command_receipt ->> 'receipt_id')::uuid;

  select * into v_original
  from public.inv_movements movement
  where movement.tenant_id = v_tenant
    and movement.id = p_movement_id
    and movement.doc_type = 'purchase'
    and movement.status = 'posted'
    and movement.reversal_of_movement_id is null
  for update;
  if not found then raise exception 'EPRV002: posted purchase receipt not found'; end if;
  if exists (
    select 1 from public.inv_movements reversal
    where reversal.tenant_id = v_tenant and reversal.reversal_of_movement_id = p_movement_id
  ) then raise exception 'EPRV003: receipt already has a reversal'; end if;

  select
    count(*)::integer,
    count(*) filter (
      where movement_line.purchase_order_line_id is null or order_line.id is null
    )::integer,
    coalesce(
      array_agg(distinct order_line.purchase_order_id) filter (where order_line.id is not null),
      '{}'::uuid[]
    )
  into v_total_line_count, v_invalid_line_count, v_order_ids
  from public.inv_movement_lines movement_line
  left join mes.proc_purchase_order_line order_line
    on order_line.tenant_id = movement_line.tenant_id
   and order_line.id = movement_line.purchase_order_line_id
  where movement_line.tenant_id = v_tenant
    and movement_line.movement_id = p_movement_id;
  if v_total_line_count = 0 or v_invalid_line_count > 0 then
    raise exception 'EPRV007: receipt reversal requires only valid purchase-order lines';
  end if;
  if cardinality(v_order_ids) <> 1 then
    raise exception 'EPRV008: receipt reversal cannot span multiple purchase orders';
  end if;
  v_order_id := v_order_ids[1];
  if coalesce(v_original.meta ->> 'purchase_order_id', '') <> v_order_id::text then
    raise exception 'EPRV008: receipt header purchase order does not match its lines';
  end if;
  perform public._lock_lots(array(
    select distinct movement_line.lot_id
    from public.inv_movement_lines movement_line
    where movement_line.tenant_id = v_tenant
      and movement_line.movement_id = p_movement_id
      and movement_line.lot_id is not null
    order by movement_line.lot_id
  ));

  for v_line in
    select movement_line.*
    from public.inv_movement_lines movement_line
    where movement_line.tenant_id = v_tenant
      and movement_line.movement_id = p_movement_id
    order by movement_line.id
    for update
  loop
    if v_line.lot_id is null then raise exception 'EPRV004: receipt line has no durable lot'; end if;
    if exists (
      select 1 from public.lot_edge edge
      where edge.tenant_id = v_tenant
        and edge.from_lot_id = v_line.lot_id
        and edge.movement_id <> p_movement_id
    ) then raise exception 'EPRV005: downstream lot use blocks exact receipt reversal'; end if;
    if exists (
      select 1
      from mes.equipment_material_allocation allocation
      where allocation.tenant_id = v_tenant
        and allocation.source_lot_id = v_line.lot_id
        and allocation.status = 'active'
        and (allocation.expires_at is null or allocation.expires_at > now())
    ) then raise exception 'EPRV009: active lot allocation blocks exact receipt reversal'; end if;
    if coalesce((select sum(qty) from public.inv_inventory inventory
                 where inventory.tenant_id = v_tenant
                   and inventory.lot_id = v_line.lot_id
                   and inventory.site_id = v_original.dest_site_id
                   and inventory.uom_id = v_line.uom_id), 0) < v_line.qty then
      raise exception 'EPRV006: current lot balance is below receipt quantity';
    end if;
    if coalesce((select lot.qty from public.lot lot
                 where lot.tenant_id = v_tenant and lot.id = v_line.lot_id), 0) < v_line.qty then
      raise exception 'EPRV010: durable lot quantity is below receipt quantity';
    end if;
  end loop;

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at, src_site_id,
    reason, notes, meta, reversal_of_movement_id, created_by
  ) values (
    v_tenant,
    'PO-REV-' || upper(substr(md5(v_tenant::text || ':' || v_request_key), 1, 18)),
    'adjustment', 'open', now(), v_original.dest_site_id,
    v_reason, 'Purchase receipt reversal',
    jsonb_build_object('reversal_of_movement_id', p_movement_id, 'request_key', v_request_key),
    p_movement_id, auth.uid()
  ) returning id into v_reversal_id;

  for v_line in
    select movement_line.*
    from public.inv_movement_lines movement_line
    where movement_line.tenant_id = v_tenant
      and movement_line.movement_id = p_movement_id
    order by movement_line.line_no, movement_line.id
  loop
    insert into public.inv_movement_lines (
      tenant_id, movement_id, line_no, material_id, lot_id, qty, uom_id,
      purchase_order_line_id, notes, meta
    ) values (
      v_tenant, v_reversal_id, v_line.line_no, v_line.material_id, v_line.lot_id,
      v_line.qty, v_line.uom_id, v_line.purchase_order_line_id,
      v_reason,
      jsonb_build_object(
        'inventory_direction', 'source_only',
        'reversal_of_movement_line_id', v_line.id,
        'purchase_order_line_id', v_line.purchase_order_line_id
      )
    ) returning id into v_reversal_line_id;

    insert into public.lot_edge (
      tenant_id, movement_id, movement_line_id, edge_type, from_lot_id,
      to_lot_id, qty, uom_id, meta
    ) values (
      v_tenant, v_reversal_id, v_reversal_line_id, 'CONSUME', v_line.lot_id,
      null, v_line.qty, v_line.uom_id,
      jsonb_build_object('source', 'purchase_order_receipt_reverse', 'reversal_of_movement_id', p_movement_id)
    );

    update public.lot lot
       set qty = lot.qty - v_line.qty,
           status = case when lot.qty - v_line.qty <= 0 then 'consumed' else lot.status end,
           updated_at = now()
     where lot.tenant_id = v_tenant and lot.id = v_line.lot_id;

    select order_line.purchase_order_id into v_order_id
    from mes.proc_purchase_order_line order_line
    where order_line.tenant_id = v_tenant and order_line.id = v_line.purchase_order_line_id;
    if v_order_id is not null and not v_order_id = any(v_order_ids) then
      v_order_ids := array_append(v_order_ids, v_order_id);
    end if;
  end loop;

  update public.inv_movements
     set status = 'posted', meta = coalesce(meta, '{}'::jsonb) || jsonb_build_object('posted_by_rpc', true)
   where tenant_id = v_tenant and id = v_reversal_id;
  update public.inv_movements
     set status = 'void',
         meta = coalesce(meta, '{}'::jsonb) || jsonb_build_object('reversed_by_movement_id', v_reversal_id, 'reversal_reason', v_reason)
   where tenant_id = v_tenant and id = p_movement_id;

  for v_line in
    select distinct movement_line.lot_id
    from public.inv_movement_lines movement_line
    where movement_line.tenant_id = v_tenant and movement_line.movement_id = p_movement_id
      and movement_line.lot_id is not null
  loop
    perform public._raw_material_refresh_projection_locked(v_tenant, v_line.lot_id);
  end loop;
  foreach v_order_id in array v_order_ids loop
    perform public._proc_purchase_order_reconcile(v_tenant, v_order_id);
  end loop;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'tenant_scope', 'tenant',
    'action', 'procurement.receipt.reverse', 'action_group', 'procurement',
    'action_kind', 'reverse', 'severity', 'warning',
    'source_name', 'public.purchase_order_receipt_reverse', 'status', 'success',
    'target_type', 'inv_movement', 'target_id', v_reversal_id::text,
    'parent_type', 'inv_movement', 'parent_id', p_movement_id::text,
    'idempotency_key', v_request_key,
    'change_summary', jsonb_build_object('reason', v_reason)
  ));
  v_result := jsonb_build_object(
    'original_movement_id', p_movement_id,
    'reversal_movement_id', v_reversal_id,
    'order_ids', to_jsonb(v_order_ids)
  );
  return public._equipment_command_finish(v_tenant, v_command_receipt_id, v_result, 'inv_movement', v_reversal_id);
end;
$$;
comment on function public.purchase_order_receipt_reverse(uuid, text, text) is '{"version":1}';

create or replace function public.purchase_order_list_get(
  p_filter jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes
as $$
declare
  v_tenant uuid;
  v_filter jsonb := coalesce(p_filter, '{}'::jsonb);
  v_status text;
  v_supplier uuid;
  v_rows jsonb;
begin
  if jsonb_typeof(v_filter) <> 'object' then raise exception 'EPL001: filter must be an object'; end if;
  v_tenant := public._assert_tenant();
  v_status := nullif(v_filter ->> 'status', '');
  v_supplier := nullif(v_filter ->> 'supplier_site_id', '')::uuid;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', purchase_order.id,
    'order_no', purchase_order.order_no,
    'supplier_site_id', purchase_order.supplier_site_id,
    'supplier_name', supplier.name,
    'status', purchase_order.status,
    'currency_code', purchase_order.currency_code,
    'ordered_on', purchase_order.ordered_on,
    'next_delivery_date', summary.next_delivery_date,
    'line_count', summary.line_count,
    'total_amount', summary.total_amount::text,
    'row_version', purchase_order.row_version,
    'closed_at', purchase_order.closed_at,
    'updated_at', purchase_order.updated_at
  ) order by purchase_order.updated_at desc, purchase_order.id), '[]'::jsonb)
  into v_rows
  from mes.proc_purchase_order purchase_order
  join public.mst_sites supplier
    on supplier.tenant_id = purchase_order.tenant_id and supplier.id = purchase_order.supplier_site_id
  join lateral (
    select count(*)::integer as line_count,
      min(order_line.scheduled_delivery_date) as next_delivery_date,
      coalesce(sum(order_line.ordered_qty * coalesce(order_line.unit_price, 0)), 0) as total_amount
    from mes.proc_purchase_order_line order_line
    where order_line.tenant_id = purchase_order.tenant_id
      and order_line.purchase_order_id = purchase_order.id
  ) summary on true
  where purchase_order.tenant_id = v_tenant
    and (v_status is null or purchase_order.status::text = v_status)
    and (v_supplier is null or purchase_order.supplier_site_id = v_supplier);
  return jsonb_build_object('rows', v_rows, 'total', jsonb_array_length(v_rows));
end;
$$;
comment on function public.purchase_order_list_get(jsonb) is '{"version":1}';

create or replace function public.purchase_order_detail_get(
  p_order_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes
as $$
declare
  v_tenant uuid;
  v_order jsonb;
  v_lines jsonb;
begin
  v_tenant := public._assert_tenant();
  select to_jsonb(purchase_order) || jsonb_build_object('supplier_name', supplier.name)
  into v_order
  from mes.proc_purchase_order purchase_order
  join public.mst_sites supplier
    on supplier.tenant_id = purchase_order.tenant_id and supplier.id = purchase_order.supplier_site_id
  where purchase_order.tenant_id = v_tenant and purchase_order.id = p_order_id;
  if v_order is null then raise exception 'EPO404: purchase order not found'; end if;

  with received as (
    select movement_line.purchase_order_line_id as line_id,
      sum(case when movement.reversal_of_movement_id is null then movement_line.qty else -movement_line.qty end) as qty
    from public.inv_movement_lines movement_line
    join public.inv_movements movement
      on movement.tenant_id = movement_line.tenant_id and movement.id = movement_line.movement_id
    where movement_line.tenant_id = v_tenant
      and (
        movement.status = 'posted'
        or (movement.status = 'void' and movement.reversal_of_movement_id is null and exists (
          select 1 from public.inv_movements reversal
          where reversal.tenant_id = movement.tenant_id
            and reversal.reversal_of_movement_id = movement.id and reversal.status = 'posted'
        ))
      )
    group by movement_line.purchase_order_line_id
  )
  select coalesce(jsonb_agg(to_jsonb(order_line) || jsonb_build_object(
    'material_code', material.material_code,
    'material_name', material.material_name,
    'destination_site_name', site.name,
    'purchase_uom_code', uom.code,
    'received_qty', round(coalesce(received.qty, 0), 6)::text,
    'open_qty', round(order_line.ordered_qty - order_line.cancelled_qty - coalesce(received.qty, 0), 6)::text
  ) order by order_line.line_no), '[]'::jsonb)
  into v_lines
  from mes.proc_purchase_order_line order_line
  join mes.mst_material material
    on material.tenant_id = order_line.tenant_id and material.id = order_line.material_id
  join public.mst_sites site
    on site.tenant_id = order_line.tenant_id and site.id = order_line.destination_site_id
  join public.mst_uom uom on uom.id = order_line.purchase_uom_id
  left join received on received.line_id = order_line.id
  where order_line.tenant_id = v_tenant and order_line.purchase_order_id = p_order_id;
  return jsonb_build_object('order', v_order, 'lines', v_lines);
end;
$$;
comment on function public.purchase_order_detail_get(uuid) is '{"version":1}';

revoke all on function public._proc_purchase_order_reconcile(uuid, uuid) from public, anon, authenticated;
revoke all on function public.purchase_order_save_command(uuid, jsonb) from public, anon;
revoke all on function public.purchase_order_transition_command(uuid, jsonb) from public, anon;
revoke all on function public.purchase_order_receipt_preview(uuid, jsonb) from public, anon;
revoke all on function public.purchase_order_receipt_post(uuid, jsonb) from public, anon;
revoke all on function public.purchase_order_receipt_reverse(uuid, text, text) from public, anon;
revoke all on function public.purchase_order_list_get(jsonb) from public, anon;
revoke all on function public.purchase_order_detail_get(uuid) from public, anon;

grant execute on function public.purchase_order_save_command(uuid, jsonb) to authenticated, service_role;
grant execute on function public.purchase_order_transition_command(uuid, jsonb) to authenticated, service_role;
grant execute on function public.purchase_order_receipt_preview(uuid, jsonb) to authenticated, service_role;
grant execute on function public.purchase_order_receipt_post(uuid, jsonb) to authenticated, service_role;
grant execute on function public.purchase_order_receipt_reverse(uuid, text, text) to authenticated, service_role;
grant execute on function public.purchase_order_list_get(jsonb) to authenticated, service_role;
grant execute on function public.purchase_order_detail_get(uuid) to authenticated, service_role;
grant execute on function public._proc_purchase_order_reconcile(uuid, uuid) to service_role;
