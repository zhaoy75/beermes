\set ON_ERROR_STOP on

begin;

-- Replay with the deployed immutable-claim triggers present. The migration must
-- own its narrow trigger-safe backfill boundary rather than relying on callers
-- to weaken application integrity first.
\ir ../ddl/zz_estimating_inventory.sql
-- Deployment migration must be safe when replayed by recovery/repair tooling.
\ir ../ddl/zz_estimating_inventory.sql
\ir ../ddl/zz_raw_material_stocktake_consumption.sql
\ir ../function/116_public.estimating_inventory.sql
\ir ../function/117_public.procurement_commands.sql

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'mes.proc_material_replenishment_policy',
    'mes.proc_purchase_order',
    'mes.proc_purchase_order_line'
  ] loop
    if to_regclass(v_table) is null then
      raise exception 'required procurement table is missing: %', v_table;
    end if;
    if not has_table_privilege('authenticated', v_table, 'SELECT')
       or has_table_privilege('authenticated', v_table, 'INSERT')
       or has_table_privilege('authenticated', v_table, 'UPDATE')
       or has_table_privilege('authenticated', v_table, 'DELETE') then
      raise exception 'unexpected authenticated privilege on %', v_table;
    end if;
    if not (select relrowsecurity and relforcerowsecurity from pg_class where oid = v_table::regclass) then
      raise exception 'forced RLS is missing on %', v_table;
    end if;
  end loop;

  if not exists (select 1 from pg_attribute where attrelid = 'public.mes_batches'::regclass and attname = 'row_version' and not attisdropped)
     or not exists (select 1 from pg_trigger where tgrelid = 'public.mes_batches'::regclass and tgname = 'trg_mes_batch_increment_row_version' and not tgisinternal) then
    raise exception 'batch row-version contract failed';
  end if;

  if not exists (select 1 from pg_attribute where attrelid = 'mes.batch_material_plan'::regclass and attname = 'material_id' and not attisdropped)
     or not exists (select 1 from pg_attribute where attrelid = 'mes.batch_material_plan'::regclass and attname = 'demand_site_id' and not attisdropped)
     or not exists (select 1 from pg_attribute where attrelid = 'mes.batch_material_plan'::regclass and attname = 'planned_use_at' and not attisdropped)
     or not exists (select 1 from pg_trigger where tgrelid = 'mes.batch_material_plan'::regclass and tgname = 'trg_batch_material_plan_increment_row_version' and not tgisinternal) then
    raise exception 'typed material-plan/version contract failed';
  end if;

  if not exists (select 1 from pg_constraint where conrelid = 'mes.batch_material_actual'::regclass and conname = 'batch_material_actual_plan_classification_ck' and convalidated)
     or not exists (select 1 from pg_constraint where conrelid = 'mes.batch_material_actual'::regclass and conname = 'batch_material_actual_plan_id_fkey' and convalidated)
     or not exists (select 1 from pg_constraint where conrelid = 'mes.batch_material_plan'::regclass and conname = 'batch_material_plan_lifecycle_ck' and convalidated) then
    raise exception 'material plan/actual integrity constraints are not validated';
  end if;

  if not exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'ux_inv_movements_one_reversal')
     or not exists (select 1 from pg_attribute where attrelid = 'public.inv_movement_lines'::regclass and attname = 'purchase_order_line_id' and not attisdropped) then
    raise exception 'receipt/reversal linkage contract failed';
  end if;

  if obj_description('public.raw_material_supply_projection_get(jsonb)'::regprocedure, 'pg_proc') <> '{"version":3}'
     or obj_description('public.raw_material_supply_timeline_get(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":3}'
     or obj_description('public.batch_material_plan_save_command(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.replenishment_policy_save_command(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.purchase_order_save_command(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.purchase_order_transition_command(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.purchase_order_receipt_preview(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.purchase_order_receipt_post(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.purchase_order_receipt_reverse(uuid,text,text)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.batch_delete_rollback_execute_v2(uuid,text,text,bigint)'::regprocedure, 'pg_proc') <> '{"version":1}' then
    raise exception 'unexpected estimating-inventory function version';
  end if;

  if position('equipment_material_allocation' in pg_get_functiondef(
       'public.purchase_order_receipt_reverse(uuid,text,text)'::regprocedure
     )) = 0
     or position('EPRV007' in pg_get_functiondef(
       'public.purchase_order_receipt_reverse(uuid,text,text)'::regprocedure
     )) = 0
     or not exists (
       select 1 from pg_trigger
       where tgrelid = 'mes.batch_material_plan'::regclass
         and tgname = 'trg_batch_material_plan_guard_references'
         and not tgisinternal
     )
     or not exists (
       select 1 from pg_trigger
       where tgrelid = 'mes.batch_material_actual'::regclass
         and tgname = 'trg_batch_material_actual_guard_posted'
         and not tgisinternal
     ) then
    raise exception 'plan-reference/reversal protection contract failed';
  end if;
end;
$$;

-- The remaining legacy fixture deliberately moves one material actual through
-- otherwise immutable claimed/unclaimed states to exercise both projections.
-- Keep that test-only bypass after migration replay/trigger assertions; the
-- enclosing transaction rollback restores the deployed triggers.
drop trigger if exists trg_batch_material_actual_claim_deferred
  on mes.batch_material_actual;
drop trigger if exists trg_batch_material_actual_inventory_claim
  on mes.batch_material_actual;

do $$
declare
  v_fixture record;
  v_supplier_type uuid;
  v_supplier uuid;
  v_order_result jsonb;
  v_order_id uuid;
  v_order_version bigint;
  v_line_id uuid;
  v_line_version bigint;
  v_line2_id uuid;
  v_projection jsonb;
  v_receipt jsonb;
  v_movement_id uuid;
  v_detail jsonb;
  v_reversal jsonb;
  v_historical_rejected boolean := false;
  v_batch_id uuid;
  v_batch_version bigint;
  v_plan_result jsonb;
  v_plan_id uuid;
  v_plan_version bigint;
  v_forecast_before numeric;
  v_forecast_after numeric;
  v_alt_uom_id uuid;
  v_actual_id uuid;
  v_actual_movement_id uuid;
  v_fake_movement_id uuid;
  v_timeline jsonb;
  v_timeline_delta numeric;
  v_plan_identity_rejected boolean := false;
  v_posted_actual_delete_rejected boolean := false;
  v_bad_factor_rejected boolean := false;
  v_noninventory_destination_rejected boolean := false;
  v_non_po_reversal_rejected boolean := false;
  v_naive_timestamp_rejected boolean := false;
begin
  select
    member.tenant_id,
    member.user_id,
    site.id as site_id,
    material.id as material_id,
    material.base_uom_id,
    base_uom.code as base_uom_code
  into v_fixture
  from public.tenant_members member
  join public.mst_sites site
    on site.tenant_id = member.tenant_id
   and site.active
  join public.registry_def site_type
    on site_type.def_id = site.site_type_id
   and site_type.kind = 'site_type'
   and site_type.is_active
   and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true)
  join mes.mst_material material
    on material.tenant_id = member.tenant_id
   and material.status = 'active'
   and material.base_uom_id is not null
  join public.mst_uom base_uom on base_uom.id = material.base_uom_id
  where member.role::text in ('owner', 'admin')
    and base_uom.dimension is not null
    and base_uom.base_factor > 0
  order by member.tenant_id, site.id, material.id
  limit 1;

  if not found then
    raise notice 'Estimating-inventory runtime contract skipped: suitable admin/site/material fixture not found';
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

  insert into public.registry_def (kind, def_key, scope, owner_id, is_active, spec)
  values ('site_type', 'supplier', 'tenant', v_fixture.tenant_id, true, '{"inventory_count_flg":false}'::jsonb)
  returning def_id into v_supplier_type;

  insert into public.mst_sites (tenant_id, name, site_type_id, active, node_kind, owner_type)
  values (v_fixture.tenant_id, 'Estimating inventory contract supplier', v_supplier_type, true, 'SITE', 'OUTSIDE')
  returning id into v_supplier;

  -- The current JST date is the only accepted phase-1 opening date.
  v_projection := public.raw_material_supply_projection_get(jsonb_build_object('page_size', 1));
  if v_projection ->> 'as_of_date' <> ((now() at time zone 'Asia/Tokyo')::date)::text
     or not (v_projection ? 'projection_complete')
     or not (v_projection ? 'suggestions_enabled') then
    raise exception 'projection envelope contract failed: %', v_projection;
  end if;
  begin
    perform public.raw_material_supply_projection_get(jsonb_build_object(
      'as_of_date', ((now() at time zone 'Asia/Tokyo')::date - 1)::text
    ));
  exception when others then
    v_historical_rejected := position('EIP002' in sqlerrm) > 0;
  end;
  if not v_historical_rejected then raise exception 'historical as_of_date was accepted'; end if;

  -- Database triggers advance versions even for compatibility writers.
  insert into public.mes_batches (tenant_id, batch_code, status, meta)
  values (v_fixture.tenant_id, 'EIP-VERSION-' || txid_current(), 'planned', '{}'::jsonb)
  returning id, row_version into v_batch_id, v_batch_version;
  update public.mes_batches set notes = 'version contract' where id = v_batch_id;
  if (select row_version from public.mes_batches where id = v_batch_id) <> v_batch_version + 1 then
    raise exception 'batch row version did not advance exactly once';
  end if;
  select row_version into v_batch_version from public.mes_batches where id = v_batch_id;

  v_projection := public.raw_material_supply_projection_get(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_fixture.site_id,
    'page_size', 1
  ));
  v_forecast_before := coalesce((v_projection -> 'rows' -> 0 ->> 'forecast_demand_qty')::numeric, 0);

  v_plan_result := public.batch_material_plan_save_command(v_batch_id, jsonb_build_object(
    'expected_row_version', v_batch_version,
    'lines', jsonb_build_array(jsonb_build_object(
      'material_id', v_fixture.material_id,
      'demand_site_id', v_fixture.site_id,
      'planned_use_at', now() + interval '3 days',
      'planned_qty', '7',
      'uom_id', v_fixture.base_uom_id,
      'material_role', 'contract'
    ))
  ));
  v_batch_version := (v_plan_result ->> 'batch_row_version')::bigint;
  v_plan_id := (v_plan_result -> 'lines' -> 0 ->> 'id')::uuid;
  v_plan_version := (v_plan_result -> 'lines' -> 0 ->> 'row_version')::bigint;
  v_projection := public.raw_material_supply_projection_get(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_fixture.site_id,
    'page_size', 1
  ));
  v_forecast_after := coalesce((v_projection -> 'rows' -> 0 ->> 'forecast_demand_qty')::numeric, 0);
  if v_forecast_after <> v_forecast_before + 7 then
    raise exception 'batch-plan create did not add projection demand exactly once: %, %', v_forecast_before, v_forecast_after;
  end if;

  -- Summary and timeline use the same base-UOM arithmetic for actual consumption.
  insert into public.mst_uom (
    scope, tenant_id, owner_id, code, name, dimension, base_factor, base_code, is_base_unit
  )
  select
    'tenant', v_fixture.tenant_id, v_fixture.tenant_id,
    'EIP-' || txid_current(), 'Estimating inventory conversion contract',
    base_uom.dimension, base_uom.base_factor * 2,
    coalesce(base_uom.base_code, base_uom.code), false
  from public.mst_uom base_uom
  where base_uom.id = v_fixture.base_uom_id
  returning id into v_alt_uom_id;

  v_plan_result := public.batch_material_plan_save_command(v_batch_id, jsonb_build_object(
    'expected_row_version', v_batch_version,
    'lines', jsonb_build_array(jsonb_build_object(
      'id', v_plan_id,
      'expected_row_version', v_plan_version,
      'material_id', v_fixture.material_id,
      'demand_site_id', v_fixture.site_id,
      'planned_use_at', now() + interval '3 days',
      'planned_qty', '7',
      'uom_id', v_alt_uom_id,
      'material_role', 'contract'
    ))
  ));
  v_batch_version := (v_plan_result ->> 'batch_row_version')::bigint;
  v_plan_version := (v_plan_result -> 'lines' -> 0 ->> 'row_version')::bigint;
  v_projection := public.raw_material_supply_projection_get(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_fixture.site_id,
    'page_size', 1
  ));
  v_forecast_after := coalesce((v_projection -> 'rows' -> 0 ->> 'forecast_demand_qty')::numeric, 0);
  if v_forecast_after <> v_forecast_before + 14 then
    raise exception 'converted plan quantity did not use base-UOM arithmetic: %, %', v_forecast_before, v_forecast_after;
  end if;

  insert into mes.batch_material_actual (
    tenant_id, batch_id, material_id, actual_qty, uom_id,
    batch_material_plan_id, consumption_outcome, snapshot_json, created_by
  ) values (
    v_fixture.tenant_id, v_batch_id, v_fixture.material_id, 1, v_alt_uom_id,
    v_plan_id, 'used', '{}'::jsonb, v_fixture.user_id
  ) returning id into v_actual_id;

  v_projection := public.raw_material_supply_projection_get(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_fixture.site_id,
    'page_size', 1
  ));
  v_forecast_after := coalesce((v_projection -> 'rows' -> 0 ->> 'forecast_demand_qty')::numeric, 0);
  if v_forecast_after <> v_forecast_before + 14 then
    raise exception 'unposted material actual changed projected demand: %, %', v_forecast_before, v_forecast_after;
  end if;

  begin
    perform public.batch_material_plan_save_command(v_batch_id, jsonb_build_object(
      'expected_row_version', v_batch_version,
      'lines', jsonb_build_array(jsonb_build_object(
        'id', v_plan_id,
        'expected_row_version', v_plan_version,
        'material_id', v_fixture.material_id,
        'demand_site_id', v_fixture.site_id,
        'planned_use_at', now() + interval '3 days',
        'planned_qty', '7',
        'uom_id', v_fixture.base_uom_id,
        'material_role', 'contract'
      ))
    ));
  exception when others then
    v_plan_identity_rejected := position('EIP214' in sqlerrm) > 0
      or position('EIP032' in sqlerrm) > 0;
  end;
  if not v_plan_identity_rejected then
    raise exception 'actual-linked material plan identity/UOM change was accepted';
  end if;

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at, src_site_id, meta, created_by
  ) values (
    v_fixture.tenant_id, 'EIP-ACTUAL-' || txid_current(), 'production_issue', 'posted',
    now(), v_fixture.site_id, jsonb_build_object('batch_id', v_batch_id), v_fixture.user_id
  ) returning id into v_actual_movement_id;
  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no, material_id, batch_id, qty, uom_id, meta
  ) values (
    v_fixture.tenant_id, v_actual_movement_id, 1, v_fixture.material_id, v_batch_id,
    1, v_alt_uom_id, jsonb_build_object('batch_material_actual_id', v_actual_id)
  );

  v_projection := public.raw_material_supply_projection_get(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_fixture.site_id,
    'page_size', 1
  ));
  if coalesce((v_projection ->> 'projection_complete')::boolean, true)
     or coalesce((v_projection ->> 'suggestions_enabled')::boolean, true) then
    raise exception 'ambiguous legacy production-issue linkage did not fail projection completeness: %',
      v_projection;
  end if;

  update mes.batch_material_actual
     set inventory_issue_movement_id = v_actual_movement_id,
         inventory_posted_at = now()
   where id = v_actual_id;

  v_projection := public.raw_material_supply_projection_get(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_fixture.site_id,
    'page_size', 1
  ));
  v_forecast_after := coalesce((v_projection -> 'rows' -> 0 ->> 'forecast_demand_qty')::numeric, 0);
  if v_forecast_after <> v_forecast_before + 12 then
    raise exception 'posted converted consumption did not reduce summary demand: %, %', v_forecast_before, v_forecast_after;
  end if;

  v_timeline := public.raw_material_supply_timeline_get(v_fixture.material_id, jsonb_build_object(
    'site_id', v_fixture.site_id,
    'horizon_end_date', ((now() at time zone 'Asia/Tokyo')::date + 30)::text
  ));
  select (event.value ->> 'qty_delta')::numeric
  into v_timeline_delta
  from jsonb_array_elements(v_timeline -> 'events') event(value)
  where event.value ->> 'source_id' = v_plan_id::text;
  if v_timeline_delta <> -12 then
    raise exception 'timeline demand does not reconcile to converted summary demand: %, %', v_timeline_delta, v_timeline;
  end if;

  begin
    delete from mes.batch_material_actual where id = v_actual_id;
  exception when others then
    v_posted_actual_delete_rejected := position('EIP035' in sqlerrm) > 0;
  end;
  if not v_posted_actual_delete_rejected then
    raise exception 'posted material actual deletion was accepted';
  end if;

  update mes.batch_material_actual
     set inventory_issue_movement_id = null,
         inventory_posted_at = null
   where id = v_actual_id;
  delete from public.inv_movements where id = v_actual_movement_id;
  delete from mes.batch_material_actual where id = v_actual_id;
  v_plan_result := public.batch_material_plan_save_command(v_batch_id, jsonb_build_object(
    'expected_row_version', v_batch_version,
    'lines', jsonb_build_array(jsonb_build_object(
      'id', v_plan_id,
      'expected_row_version', v_plan_version,
      'material_id', v_fixture.material_id,
      'demand_site_id', v_fixture.site_id,
      'planned_use_at', now() + interval '3 days',
      'planned_qty', '7',
      'uom_id', v_fixture.base_uom_id,
      'material_role', 'contract'
    ))
  ));
  v_batch_version := (v_plan_result ->> 'batch_row_version')::bigint;
  v_plan_version := (v_plan_result -> 'lines' -> 0 ->> 'row_version')::bigint;
  delete from public.mst_uom where id = v_alt_uom_id;

  v_plan_result := public.batch_material_plan_save_command(v_batch_id, jsonb_build_object(
    'expected_row_version', v_batch_version,
    'lines', jsonb_build_array(jsonb_build_object(
      'id', v_plan_id,
      'expected_row_version', v_plan_version,
      'material_id', v_fixture.material_id,
      'demand_site_id', v_fixture.site_id,
      'planned_use_at', now() + interval '3 days',
      'planned_qty', '9',
      'uom_id', v_fixture.base_uom_id,
      'material_role', 'contract'
    ))
  ));
  v_batch_version := (v_plan_result ->> 'batch_row_version')::bigint;
  v_projection := public.raw_material_supply_projection_get(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_fixture.site_id,
    'page_size', 1
  ));
  v_forecast_after := coalesce((v_projection -> 'rows' -> 0 ->> 'forecast_demand_qty')::numeric, 0);
  if v_forecast_after <> v_forecast_before + 9 then
    raise exception 'batch-plan edit did not replace projection demand atomically: %, %', v_forecast_before, v_forecast_after;
  end if;

  perform public.batch_archive_or_delete_v2(
    v_batch_id,
    'Contract no-history delete',
    v_batch_version
  );
  v_projection := public.raw_material_supply_projection_get(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_fixture.site_id,
    'page_size', 1
  ));
  v_forecast_after := coalesce((v_projection -> 'rows' -> 0 ->> 'forecast_demand_qty')::numeric, 0);
  if v_forecast_after <> v_forecast_before then
    raise exception 'batch delete did not remove projection demand: %, %', v_forecast_before, v_forecast_after;
  end if;

  begin
    perform public.purchase_order_save_command(null, jsonb_build_object(
      'request_key', 'eip-order-bad-factor-' || txid_current(),
      'supplier_site_id', v_supplier,
      'currency_code', 'JPY',
      'lines', jsonb_build_array(jsonb_build_object(
        'material_id', v_fixture.material_id,
        'destination_site_id', v_fixture.site_id,
        'ordered_qty', '1',
        'purchase_uom_id', v_fixture.base_uom_id,
        'base_uom_id', v_fixture.base_uom_id,
        'base_qty_per_purchase_uom', '2',
        'scheduled_delivery_date', ((now() at time zone 'Asia/Tokyo')::date + 1)::text
      ))
    ));
  exception when others then
    v_bad_factor_rejected := position('EPO011' in sqlerrm) > 0;
  end;
  if not v_bad_factor_rejected then
    raise exception 'arbitrary purchase UOM conversion factor was accepted';
  end if;

  begin
    perform public.purchase_order_save_command(null, jsonb_build_object(
      'request_key', 'eip-order-noninventory-' || txid_current(),
      'supplier_site_id', v_supplier,
      'currency_code', 'JPY',
      'lines', jsonb_build_array(jsonb_build_object(
        'material_id', v_fixture.material_id,
        'destination_site_id', v_supplier,
        'ordered_qty', '1',
        'purchase_uom_id', v_fixture.base_uom_id,
        'base_uom_id', v_fixture.base_uom_id,
        'base_qty_per_purchase_uom', '1',
        'scheduled_delivery_date', ((now() at time zone 'Asia/Tokyo')::date + 1)::text
      ))
    ));
  exception when others then
    v_noninventory_destination_rejected := position('EPO012' in sqlerrm) > 0;
  end;
  if not v_noninventory_destination_rejected then
    raise exception 'non-inventory purchase-order destination was accepted';
  end if;

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at, src_site_id, dest_site_id, meta, created_by
  ) values (
    v_fixture.tenant_id, 'EIP-NON-PO-' || txid_current(), 'purchase', 'posted', now(),
    v_supplier, v_fixture.site_id, '{}'::jsonb, v_fixture.user_id
  ) returning id into v_fake_movement_id;
  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no, material_id, qty, uom_id, meta
  ) values (
    v_fixture.tenant_id, v_fake_movement_id, 1, v_fixture.material_id, 1,
    v_fixture.base_uom_id, '{}'::jsonb
  );
  begin
    perform public.purchase_order_receipt_reverse(
      v_fake_movement_id, 'Non-PO reversal must fail', 'eip-non-po-reversal-' || txid_current()
    );
  exception when others then
    v_non_po_reversal_rejected := position('EPRV007' in sqlerrm) > 0;
  end;
  if not v_non_po_reversal_rejected then
    raise exception 'non-purchase-order movement was accepted by PO receipt reversal';
  end if;
  delete from public.inv_movements where id = v_fake_movement_id;

  v_order_result := public.purchase_order_save_command(null, jsonb_build_object(
    'request_key', 'eip-order-save-' || txid_current(),
    'supplier_site_id', v_supplier,
    'currency_code', 'JPY',
    'ordered_on', ((now() at time zone 'Asia/Tokyo')::date)::text,
    'lines', jsonb_build_array(jsonb_build_object(
      'line_no', 1,
      'material_id', v_fixture.material_id,
      'destination_site_id', v_fixture.site_id,
      'ordered_qty', '10',
      'purchase_uom_id', v_fixture.base_uom_id,
      'base_uom_id', v_fixture.base_uom_id,
      'base_qty_per_purchase_uom', '1',
      'scheduled_delivery_date', ((now() at time zone 'Asia/Tokyo')::date + 5)::text,
      'unit_price', '100.9'
    ))
  ));
  v_order_id := (v_order_result -> 'order' ->> 'id')::uuid;
  v_order_version := (v_order_result -> 'order' ->> 'row_version')::bigint;
  v_line_id := (v_order_result -> 'lines' -> 0 ->> 'id')::uuid;
  v_line_version := (v_order_result -> 'lines' -> 0 ->> 'row_version')::bigint;
  if v_order_id is null or v_line_id is null then raise exception 'purchase-order save contract failed: %', v_order_result; end if;
  if (v_order_result -> 'lines' -> 0 ->> 'unit_price')::numeric <> 100 then
    raise exception 'fractional JPY unit price was not truncated: %', v_order_result;
  end if;

  perform public.purchase_order_transition_command(v_order_id, jsonb_build_object(
    'request_key', 'eip-order-submit-' || txid_current(),
    'expected_row_version', v_order_version,
    'transition', 'submit'
  ));
  select row_version into v_order_version from mes.proc_purchase_order where id = v_order_id;
  perform public.purchase_order_transition_command(v_order_id, jsonb_build_object(
    'request_key', 'eip-order-confirm-' || txid_current(),
    'expected_row_version', v_order_version,
    'transition', 'confirm'
  ));
  select row_version into v_order_version from mes.proc_purchase_order where id = v_order_id;
  select row_version into v_line_version from mes.proc_purchase_order_line where id = v_line_id;

  begin
    perform public.purchase_order_receipt_post(v_order_id, jsonb_build_object(
      'request_key', 'eip-receipt-naive-time-' || txid_current(),
      'expected_row_version', v_order_version,
      'destination_site_id', v_fixture.site_id,
      'movement_at', to_char(now() at time zone 'Asia/Tokyo', 'YYYY-MM-DD"T"HH24:MI'),
      'lines', jsonb_build_array(jsonb_build_object(
        'order_line_id', v_line_id,
        'expected_row_version', v_line_version,
        'qty', '1'
      ))
    ));
  exception when others then
    v_naive_timestamp_rejected := position('EPP003' in sqlerrm) > 0;
  end;
  if not v_naive_timestamp_rejected then
    raise exception 'offset-free receipt timestamp was accepted';
  end if;

  v_receipt := public.purchase_order_receipt_post(v_order_id, jsonb_build_object(
    'request_key', 'eip-receipt-' || txid_current(),
    'expected_row_version', v_order_version,
    'destination_site_id', v_fixture.site_id,
    'movement_at', now(),
    'lines', jsonb_build_array(jsonb_build_object(
      'order_line_id', v_line_id,
      'expected_row_version', v_line_version,
      'qty', '4'
    ))
  ));
  v_movement_id := (v_receipt ->> 'movement_id')::uuid;
  v_detail := public.purchase_order_detail_get(v_order_id);
  if (v_detail -> 'lines' -> 0 ->> 'received_qty')::numeric <> 4
     or (v_detail -> 'lines' -> 0 ->> 'open_qty')::numeric <> 6
     or v_detail -> 'order' ->> 'status' <> 'partially_received' then
    raise exception 'partial receipt reconciliation failed: %', v_detail;
  end if;

  v_reversal := public.purchase_order_receipt_reverse(
    v_movement_id,
    'Estimating inventory contract reversal',
    'eip-reversal-' || txid_current()
  );
  v_detail := public.purchase_order_detail_get(v_order_id);
  if (v_detail -> 'lines' -> 0 ->> 'received_qty')::numeric <> 0
     or (v_detail -> 'lines' -> 0 ->> 'open_qty')::numeric <> 10
     or v_detail -> 'order' ->> 'status' <> 'confirmed'
     or nullif(v_reversal ->> 'reversal_movement_id', '') is null then
    raise exception 'receipt reversal reconciliation failed: %, %', v_detail, v_reversal;
  end if;

  if not exists (
    select 1 from public.inv_movements reversal
    where reversal.tenant_id = v_fixture.tenant_id
      and reversal.reversal_of_movement_id = v_movement_id
      and reversal.status = 'posted'
  ) then raise exception 'typed one-to-one reversal linkage was not written'; end if;

  select row_version into v_order_version
  from mes.proc_purchase_order where id = v_order_id;
  perform public.purchase_order_transition_command(v_order_id, jsonb_build_object(
    'request_key', 'eip-order-cancel-' || txid_current(),
    'expected_row_version', v_order_version,
    'transition', 'cancel',
    'reason', 'Contract cancellation after reversal'
  ));
  v_detail := public.purchase_order_detail_get(v_order_id);
  if v_detail -> 'order' ->> 'status' <> 'cancelled'
     or v_detail -> 'order' ->> 'closed_at' is null
     or (v_detail -> 'lines' -> 0 ->> 'cancelled_qty')::numeric <> 10
     or (v_detail -> 'lines' -> 0 ->> 'open_qty')::numeric <> 0 then
    raise exception 'order cancellation reconciliation failed: %', v_detail;
  end if;

  -- Cancelling a multi-line order preserves a line that was already fully received.
  v_order_result := public.purchase_order_save_command(null, jsonb_build_object(
    'request_key', 'eip-order-multiline-' || txid_current(),
    'supplier_site_id', v_supplier,
    'currency_code', 'JPY',
    'lines', jsonb_build_array(
      jsonb_build_object(
        'line_no', 1, 'material_id', v_fixture.material_id,
        'destination_site_id', v_fixture.site_id, 'ordered_qty', '2',
        'purchase_uom_id', v_fixture.base_uom_id, 'base_uom_id', v_fixture.base_uom_id,
        'base_qty_per_purchase_uom', '1',
        'scheduled_delivery_date', ((now() at time zone 'Asia/Tokyo')::date + 2)::text
      ),
      jsonb_build_object(
        'line_no', 2, 'material_id', v_fixture.material_id,
        'destination_site_id', v_fixture.site_id, 'ordered_qty', '3',
        'purchase_uom_id', v_fixture.base_uom_id, 'base_uom_id', v_fixture.base_uom_id,
        'base_qty_per_purchase_uom', '1',
        'scheduled_delivery_date', ((now() at time zone 'Asia/Tokyo')::date + 2)::text
      )
    )
  ));
  v_order_id := (v_order_result -> 'order' ->> 'id')::uuid;
  v_order_version := (v_order_result -> 'order' ->> 'row_version')::bigint;
  v_line_id := (v_order_result -> 'lines' -> 0 ->> 'id')::uuid;
  v_line_version := (v_order_result -> 'lines' -> 0 ->> 'row_version')::bigint;
  v_line2_id := (v_order_result -> 'lines' -> 1 ->> 'id')::uuid;

  perform public.purchase_order_transition_command(v_order_id, jsonb_build_object(
    'request_key', 'eip-order-multiline-submit-' || txid_current(),
    'expected_row_version', v_order_version, 'transition', 'submit'
  ));
  select row_version into v_order_version from mes.proc_purchase_order where id = v_order_id;
  perform public.purchase_order_transition_command(v_order_id, jsonb_build_object(
    'request_key', 'eip-order-multiline-confirm-' || txid_current(),
    'expected_row_version', v_order_version, 'transition', 'confirm'
  ));
  select row_version into v_order_version from mes.proc_purchase_order where id = v_order_id;
  select row_version into v_line_version from mes.proc_purchase_order_line where id = v_line_id;
  perform public.purchase_order_receipt_post(v_order_id, jsonb_build_object(
    'request_key', 'eip-order-multiline-receipt-' || txid_current(),
    'expected_row_version', v_order_version,
    'destination_site_id', v_fixture.site_id,
    'movement_at', now(),
    'lines', jsonb_build_array(jsonb_build_object(
      'order_line_id', v_line_id, 'expected_row_version', v_line_version, 'qty', '2'
    ))
  ));
  select row_version into v_order_version from mes.proc_purchase_order where id = v_order_id;
  perform public.purchase_order_transition_command(v_order_id, jsonb_build_object(
    'request_key', 'eip-order-multiline-cancel-' || txid_current(),
    'expected_row_version', v_order_version,
    'transition', 'cancel', 'reason', 'Close remaining second line'
  ));
  if (select status from mes.proc_purchase_order_line where id = v_line_id) <> 'received'
     or (select status from mes.proc_purchase_order_line where id = v_line2_id) <> 'cancelled' then
    raise exception 'multi-line cancellation degraded a fully received line';
  end if;
end;
$$;

rollback;
