\set ON_ERROR_STOP on

begin;

\ir ../ddl/lot.sql
\ir ../function/42_public.product_produce.sql
\ir ../function/43_public.product_filling.sql
\ir ../function/44_public.product_move.sql
\ir ../function/45_public.product_produce_rollback.sql
\ir ../function/47_public.product_filling_rollback.sql
\ir ../function/48_public.product_move_rollback.sql
\ir ../function/106_public.inventory_read_models.sql
\ir ../function/115_public.inventory_reconciliation_commands.sql

do $$
declare
  v_definition text;
begin
  if obj_description('public.product_produce(jsonb)'::regprocedure, 'pg_proc') <> '{"version":5}'
     or obj_description('public.product_filling(jsonb)'::regprocedure, 'pg_proc') <> '{"version":6}'
     or obj_description('public.product_move(jsonb)'::regprocedure, 'pg_proc') <> '{"version":11}'
     or obj_description('public.product_produce_rollback(jsonb)'::regprocedure, 'pg_proc') <> '{"version":4}'
     or obj_description('public.product_filling_rollback(jsonb)'::regprocedure, 'pg_proc') <> '{"version":4}'
     or obj_description('public.product_move_rollback(jsonb)'::regprocedure, 'pg_proc') <> '{"version":5}'
     or obj_description('public.inventory_lot_balance_search(jsonb)'::regprocedure, 'pg_proc') <> '{"version":5}'
     or obj_description('public.inventory_reconciliation_get(jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public.inventory_movement_ledger_get(jsonb)'::regprocedure, 'pg_proc') <> '{"version":4}'
     or obj_description('public.inventory_reconciliation_preview(jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.inventory_reconciliation_execute(jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}' then
    raise exception 'unexpected inventory-lineage function version';
  end if;

  v_definition := pg_get_functiondef('public.inventory_reconciliation_execute(jsonb)'::regprocedure);
  if position('public._assert_tenant_admin()' in v_definition) = 0
     or position('preview_hash' in v_definition) = 0
     or position('request_key' in v_definition) = 0
     or position('public._lock_lots' in v_definition) = 0 then
    raise exception 'reconciliation execution safety guards are missing';
  end if;
end;
$$;

do $$
declare
  v_fixture record;
  v_lot_id uuid;
  v_destination_lot_id uuid;
  v_legacy_movement_id uuid;
  v_legacy_line_id uuid;
  v_reversal_movement_id uuid;
  v_preview jsonb;
  v_result jsonb;
  v_balance jsonb;
  v_ledger jsonb;
  v_stale_seen boolean := false;
  v_request_key text := 'inventory-reconciliation-contract-' || txid_current();
begin
  select
    member.tenant_id,
    member.user_id,
    site.id as site_id,
    material.id as material_id,
    uom.id as uom_id
    into v_fixture
  from public.tenant_members member
  join public.mst_sites site
    on site.tenant_id = member.tenant_id
  join public.registry_def site_type
    on site_type.def_id = site.site_type_id
   and site_type.kind = 'site_type'
   and site_type.is_active = true
   and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true) = true
  join mes.mst_material material
    on material.tenant_id = member.tenant_id
  cross join lateral (
    select id from public.mst_uom order by id limit 1
  ) uom
  where member.role::text in ('owner', 'admin')
  order by member.tenant_id, site.id, material.id
  limit 1;

  if not found then
    raise notice 'Inventory reconciliation runtime contract skipped: suitable administrator/site/material fixture not found';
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

  insert into public.lot (
    tenant_id, lot_no, material_id, site_id, produced_at, qty, uom_id, status, meta
  ) values (
    v_fixture.tenant_id,
    'INVREC-CONTRACT-' || txid_current(),
    v_fixture.material_id,
    v_fixture.site_id,
    now(),
    12.5,
    v_fixture.uom_id,
    'active',
    jsonb_build_object('source', 'inventory_reconciliation_contract')
  ) returning id into v_lot_id;

  insert into public.inv_inventory (tenant_id, site_id, lot_id, qty, uom_id)
  values (v_fixture.tenant_id, v_fixture.site_id, v_lot_id, 12.5, v_fixture.uom_id);

  v_preview := public.inventory_reconciliation_preview(jsonb_build_object('lot_id', v_lot_id));
  if (v_preview ->> 'mismatch_count')::integer <> 1
     or (v_preview -> 'rows' -> 0 ->> 'difference_qty')::numeric <> 12.5
     or nullif(v_preview ->> 'preview_hash', '') is null then
    raise exception 'reconciliation preview contract failed: %', v_preview;
  end if;

  begin
    perform public.inventory_reconciliation_execute(jsonb_build_object(
      'filter', jsonb_build_object('lot_id', v_lot_id),
      'request_key', v_request_key,
      'reason', 'contract stale-preview check',
      'preview_hash', repeat('0', 64)
    ));
  exception when others then
    v_stale_seen := position('INVRC104' in sqlerrm) > 0;
  end;
  if not v_stale_seen then
    raise exception 'stale reconciliation preview was accepted';
  end if;

  v_result := public.inventory_reconciliation_execute(jsonb_build_object(
    'filter', jsonb_build_object('lot_id', v_lot_id),
    'request_key', v_request_key,
    'reason', 'contract projection repair',
    'preview_hash', v_preview ->> 'preview_hash'
  ));
  if coalesce((v_result ->> 'replayed')::boolean, true)
     or (v_result -> 'reconciliation' ->> 'mismatch_count')::integer <> 0
     or jsonb_array_length(v_result -> 'created_movement_ids') <> 1 then
    raise exception 'reconciliation execution contract failed: %', v_result;
  end if;

  if (select qty from public.inv_inventory where lot_id = v_lot_id) <> 12.5 then
    raise exception 'reconciliation execution changed the inventory projection';
  end if;
  if not exists (
    select 1
    from public.inv_movements movement
    join public.inv_movement_lines line on line.movement_id = movement.id
    where movement.tenant_id = v_fixture.tenant_id
      and movement.meta ->> 'request_key' = v_request_key
      and movement.dest_site_id = v_fixture.site_id
      and movement.src_site_id is null
      and line.lot_id = v_lot_id
      and line.meta ->> 'dst_lot_id' = v_lot_id::text
      and line.meta ->> 'inventory_direction' = 'destination_only'
  ) then
    raise exception 'reconciliation adjustment lineage is incomplete';
  end if;

  v_result := public.inventory_reconciliation_execute(jsonb_build_object(
    'filter', jsonb_build_object('lot_id', v_lot_id),
    'request_key', v_request_key,
    'reason', 'contract projection repair',
    'preview_hash', v_preview ->> 'preview_hash'
  ));
  if not coalesce((v_result ->> 'replayed')::boolean, false) then
    raise exception 'reconciliation request replay was not idempotent: %', v_result;
  end if;

  v_balance := public.inventory_lot_balance_search(jsonb_build_object(
    'lot_id', v_lot_id,
    'include_zero', true
  ));
  if jsonb_array_length(v_balance -> 'rows') <> 1
     or (v_balance -> 'rows' -> 0 ->> 'qty')::numeric <> 12.5 then
    raise exception 'movement-derived balance does not include reconciliation adjustment: %', v_balance;
  end if;

  v_ledger := public.inventory_movement_ledger_get(jsonb_build_object('lot_id', v_lot_id));
  if jsonb_array_length(v_ledger -> 'rows') <> 1
     or v_ledger -> 'rows' -> 0 ->> 'inventory_side' <> 'destination'
     or (v_ledger -> 'rows' -> 0 ->> 'signed_qty')::numeric <> 12.5 then
    raise exception 'movement ledger side-lineage contract failed: %', v_ledger;
  end if;

  insert into public.lot (
    tenant_id, lot_no, material_id, site_id, produced_at, qty, uom_id, status, meta
  ) values (
    v_fixture.tenant_id,
    'INVREC-EDGE-CONTRACT-' || txid_current(),
    v_fixture.material_id,
    v_fixture.site_id,
    now(),
    2,
    v_fixture.uom_id,
    'active',
    jsonb_build_object('source', 'inventory_reconciliation_contract')
  ) returning id into v_destination_lot_id;

  update public.inv_inventory
     set qty = qty - 2
   where tenant_id = v_fixture.tenant_id
     and lot_id = v_lot_id;
  insert into public.inv_inventory (tenant_id, site_id, lot_id, qty, uom_id)
  values (v_fixture.tenant_id, v_fixture.site_id, v_destination_lot_id, 2, v_fixture.uom_id);

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at, src_site_id, dest_site_id, meta
  ) values (
    v_fixture.tenant_id,
    'INVREC-EDGE-' || txid_current(),
    'transfer'::public.inv_doc_type,
    'posted',
    now(),
    v_fixture.site_id,
    v_fixture.site_id,
    jsonb_build_object('source', 'inventory_reconciliation_contract')
  ) returning id into v_legacy_movement_id;

  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no, material_id, qty, uom_id, meta
  ) values (
    v_fixture.tenant_id,
    v_legacy_movement_id,
    1,
    v_fixture.material_id,
    2,
    v_fixture.uom_id,
    jsonb_build_object('src_lot_id', v_lot_id)
  ) returning id into v_legacy_line_id;

  insert into public.lot_edge (
    tenant_id, movement_id, movement_line_id, edge_type,
    from_lot_id, to_lot_id, qty, uom_id, meta
  ) values (
    v_fixture.tenant_id,
    v_legacy_movement_id,
    v_legacy_line_id,
    'MOVE'::public.lot_edge_type,
    v_lot_id,
    v_destination_lot_id,
    2,
    v_fixture.uom_id,
    jsonb_build_object('source', 'inventory_reconciliation_contract')
  );

  if (public.inventory_reconciliation_get(jsonb_build_object('lot_id', v_lot_id)) ->> 'mismatch_count')::integer <> 0
     or (public.inventory_reconciliation_get(jsonb_build_object('lot_id', v_destination_lot_id)) ->> 'mismatch_count')::integer <> 0 then
    raise exception 'legacy lot-edge lineage did not reconcile both movement sides';
  end if;

  v_ledger := public.inventory_movement_ledger_get(jsonb_build_object('lot_id', v_destination_lot_id));
  if jsonb_array_length(v_ledger -> 'rows') <> 1
     or v_ledger -> 'rows' -> 0 ->> 'inventory_side' <> 'destination'
     or (v_ledger -> 'rows' -> 0 ->> 'signed_qty')::numeric <> 2 then
    raise exception 'legacy lot-edge destination was not exposed in the ledger: %', v_ledger;
  end if;

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at, src_site_id, dest_site_id, meta
  ) values (
    v_fixture.tenant_id,
    'INVREC-REVERSAL-' || txid_current(),
    'adjustment'::public.inv_doc_type,
    'posted',
    now(),
    v_fixture.site_id,
    v_fixture.site_id,
    jsonb_build_object('movement_intent', 'PRODUCT_MOVE_ROLLBACK')
  ) returning id into v_reversal_movement_id;

  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no, material_id, qty, uom_id, meta
  ) values (
    v_fixture.tenant_id,
    v_reversal_movement_id,
    1,
    v_fixture.material_id,
    2,
    v_fixture.uom_id,
    jsonb_build_object(
      'line_role', 'PRODUCT_MOVE_ROLLBACK',
      'rollback_of_from_lot_id', v_lot_id,
      'rollback_of_to_lot_id', v_destination_lot_id
    )
  );

  update public.inv_movements
     set status = 'void',
         meta = coalesce(meta, '{}'::jsonb) || jsonb_build_object(
           'reversed_by_movement_id', v_reversal_movement_id
         )
   where tenant_id = v_fixture.tenant_id
     and id = v_legacy_movement_id;
  update public.inv_inventory set qty = qty + 2
   where tenant_id = v_fixture.tenant_id and lot_id = v_lot_id;
  update public.inv_inventory set qty = qty - 2
   where tenant_id = v_fixture.tenant_id and lot_id = v_destination_lot_id;

  if (public.inventory_reconciliation_get(jsonb_build_object('lot_id', v_lot_id)) ->> 'mismatch_count')::integer <> 0
     or (public.inventory_reconciliation_get(jsonb_build_object('lot_id', v_destination_lot_id)) ->> 'mismatch_count')::integer <> 0 then
    raise exception 'void original plus posted reversal did not reconcile';
  end if;

  v_ledger := public.inventory_movement_ledger_get(jsonb_build_object('lot_id', v_destination_lot_id));
  if jsonb_array_length(v_ledger -> 'rows') <> 2
     or (select sum((item ->> 'signed_qty')::numeric) from jsonb_array_elements(v_ledger -> 'rows') item) <> 0 then
    raise exception 'reversed-void ledger pair was not retained: %', v_ledger;
  end if;
end;
$$;

rollback;
