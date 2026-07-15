\set ON_ERROR_STOP on

begin;

\ir ../ddl/zz_raw_material_stocktake_consumption.sql

-- Seed valid, wrong-quantity, and wrong-identity legacy candidates between
-- migration replays so the second replay proves conservative backfill.
do $$
declare
  v_template record;
  v_valid_actual_id uuid := gen_random_uuid();
  v_qty_actual_id uuid := gen_random_uuid();
  v_identity_actual_id uuid := gen_random_uuid();
  v_valid_movement_id uuid := gen_random_uuid();
  v_qty_movement_id uuid := gen_random_uuid();
  v_identity_movement_id uuid := gen_random_uuid();
  v_key text := 'migration-contract-' || txid_current();
begin
  select actual.tenant_id, actual.batch_id, actual.batch_step_id,
         actual.material_id, actual.lot_id, actual.uom_id, actual.created_by
    into v_template
  from mes.batch_material_actual actual
  where actual.material_id is not null
    and actual.uom_id is not null
  order by actual.id
  limit 1;
  if not found then
    raise notice 'Legacy claim migration fixture skipped: material actual template not found';
    return;
  end if;

  insert into mes.batch_material_actual (
    id, tenant_id, batch_id, batch_step_id, material_id, lot_id,
    actual_qty, uom_id, consumed_at, snapshot_json, created_by,
    consumption_outcome, unplanned_reason
  ) values
    (v_valid_actual_id, v_template.tenant_id, v_template.batch_id, v_template.batch_step_id,
     v_template.material_id, v_template.lot_id, 2, v_template.uom_id, now(),
     jsonb_build_object('migration_contract_key', v_key, 'case', 'valid'),
     v_template.created_by, 'used', 'Legacy migration contract fixture'),
    (v_qty_actual_id, v_template.tenant_id, v_template.batch_id, v_template.batch_step_id,
     v_template.material_id, v_template.lot_id, 2, v_template.uom_id, now(),
     jsonb_build_object('migration_contract_key', v_key, 'case', 'wrong_quantity'),
     v_template.created_by, 'used', 'Legacy migration contract fixture'),
    (v_identity_actual_id, v_template.tenant_id, v_template.batch_id, v_template.batch_step_id,
     v_template.material_id, v_template.lot_id, 2, v_template.uom_id, now(),
     jsonb_build_object('migration_contract_key', v_key, 'case', 'wrong_identity'),
     v_template.created_by, 'used', 'Legacy migration contract fixture');

  insert into public.inv_movements (
    id, tenant_id, doc_no, doc_type, status, movement_at, meta, created_by
  ) values
    (v_valid_movement_id, v_template.tenant_id, 'MIG-VALID-' || txid_current(),
     'production_issue', 'posted', now(), jsonb_build_object('migration_contract_key', v_key), v_template.created_by),
    (v_qty_movement_id, v_template.tenant_id, 'MIG-QTY-' || txid_current(),
     'production_issue', 'posted', now(), jsonb_build_object('migration_contract_key', v_key), v_template.created_by),
    (v_identity_movement_id, v_template.tenant_id, 'MIG-ID-' || txid_current(),
     'production_issue', 'posted', now(), jsonb_build_object('migration_contract_key', v_key), v_template.created_by);

  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no, material_id, batch_id, lot_id, qty, uom_id, meta
  ) values
    (v_template.tenant_id, v_valid_movement_id, 1, v_template.material_id,
     v_template.batch_id, v_template.lot_id, 2, v_template.uom_id,
     jsonb_build_object('batch_material_actual_id', v_valid_actual_id)),
    (v_template.tenant_id, v_qty_movement_id, 1, v_template.material_id,
     v_template.batch_id, v_template.lot_id, 1, v_template.uom_id,
     jsonb_build_object('batch_material_actual_id', v_qty_actual_id)),
    (v_template.tenant_id, v_identity_movement_id, 1, v_template.material_id,
     null, v_template.lot_id, 2, v_template.uom_id,
     jsonb_build_object('batch_material_actual_id', v_identity_actual_id));

  if exists (
    select 1 from pg_trigger
    where tgrelid = 'mes.batch_material_actual'::regclass
      and tgname = 'trg_batch_material_actual_claim_deferred'
      and not tgisinternal
  ) then
    execute 'set constraints mes.trg_batch_material_actual_claim_deferred immediate';
    execute 'set constraints mes.trg_batch_material_actual_claim_deferred deferred';
  end if;
end;
$$;

-- Recovery and repair tooling may replay additive migrations.
\ir ../ddl/zz_raw_material_stocktake_consumption.sql
\ir ../function/06_public.raw_material_inventory_guards.sql
\ir ../function/72_public.batch_step_complete_backflush.sql
\ir ../function/94_public.raw_material_transactional_commands.sql
\ir ../function/97_public.batch_step_save_execution.sql
\ir ../function/98_public.batch_step_save_material_actuals.sql
\ir ../function/103_public.batch_step_complete_backflush_release.sql
\ir ../function/116_public.estimating_inventory.sql
\ir ../function/118_public.raw_material_stocktake_consumption.sql

do $$
declare
  v_table text;
  v_definition text;
begin
  if exists (
    select 1
    from mes.batch_material_actual actual
    where actual.snapshot_json ? 'migration_contract_key'
      and (
        (actual.snapshot_json ->> 'case' = 'valid' and actual.inventory_issue_movement_id is null)
        or (actual.snapshot_json ->> 'case' in ('wrong_quantity', 'wrong_identity')
            and actual.inventory_issue_movement_id is not null)
      )
  ) then
    raise exception 'legacy issue migration accepted an invalid candidate or rejected a valid candidate';
  end if;
  if exists (
    select 1
    from mes.batch_material_actual actual
    where actual.inventory_issue_movement_id is not null
      and (
        coalesce((
          select round(sum(line.qty), 6)
          from public.inv_movement_lines line
          where line.tenant_id = actual.tenant_id
            and line.movement_id = actual.inventory_issue_movement_id
            and line.meta ->> 'batch_material_actual_id' = actual.id::text
        ), 0) <> round(actual.actual_qty, 6)
        or exists (
          select 1
          from public.inv_movement_lines line
          where line.tenant_id = actual.tenant_id
            and line.movement_id = actual.inventory_issue_movement_id
            and line.meta ->> 'batch_material_actual_id' = actual.id::text
            and (
              line.material_id is distinct from actual.material_id
              or line.uom_id is distinct from actual.uom_id
              or line.batch_id is distinct from actual.batch_id
            )
        )
      )
  ) then
    raise exception 'migration replay retained an invalid durable issue claim';
  end if;
  if exists (
    select 1
    from mes.batch_material_actual actual
    where actual.inventory_reversal_movement_id is not null
      and not exists (
        select 1
        from public.inv_movements issue
        join public.inv_movements reversal
          on reversal.tenant_id = issue.tenant_id
         and reversal.id = actual.inventory_reversal_movement_id
         and reversal.doc_type = 'adjustment'
         and reversal.status = 'posted'
         and reversal.reversal_of_movement_id = issue.id
        where issue.tenant_id = actual.tenant_id
          and issue.id = actual.inventory_issue_movement_id
          and issue.doc_type = 'production_issue'
          and issue.status = 'void'
      )
  ) then
    raise exception 'migration replay retained an invalid durable reversal claim';
  end if;

  foreach v_table in array array[
    'public.inv_stocktake',
    'public.inv_stocktake_line',
    'public.inv_stocktake_count_entry'
  ] loop
    if to_regclass(v_table) is null then
      raise exception 'required stocktake table is missing: %', v_table;
    end if;
    if has_table_privilege('authenticated', v_table, 'SELECT')
       or has_table_privilege('authenticated', v_table, 'INSERT')
       or has_table_privilege('authenticated', v_table, 'UPDATE')
       or has_table_privilege('authenticated', v_table, 'DELETE') then
      raise exception 'authenticated role has direct stocktake-table access: %', v_table;
    end if;
  end loop;

  if (select count(*) from pg_class class join pg_namespace ns on ns.oid = class.relnamespace
      where ns.nspname = 'public' and class.relname like 'inv_stocktake%' and class.relkind = 'r') <> 3 then
    raise exception 'stocktake must use exactly three public.inv_stocktake* tables';
  end if;

  if not exists (select 1 from pg_attribute where attrelid = 'mes.batch_material_actual'::regclass and attname = 'inventory_issue_movement_id' and not attisdropped)
     or not exists (select 1 from pg_attribute where attrelid = 'mes.batch_material_actual'::regclass and attname = 'inventory_reversal_movement_id' and not attisdropped)
     or not exists (select 1 from pg_attribute where attrelid = 'mes.batch_material_actual'::regclass and attname = 'consumption_outcome' and not attisdropped)
     or not exists (select 1 from pg_constraint where conrelid = 'mes.batch_material_actual'::regclass and conname = 'batch_material_actual_inventory_claim_ck' and convalidated)
     or not exists (select 1 from pg_constraint where conrelid = 'mes.batch_material_actual'::regclass and conname = 'batch_material_actual_consumption_outcome_ck' and convalidated) then
    raise exception 'durable material-consumption claim contract failed';
  end if;

  if not exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'inv_stocktake_one_active_site_uq')
     or not exists (select 1 from pg_trigger where tgrelid = 'public.inv_inventory'::regclass and tgname = 'trg_inv_inventory_stocktake_freeze' and not tgisinternal)
     or not exists (select 1 from pg_trigger where tgrelid = 'public.inv_movement_lines'::regclass and tgname = 'trg_inv_movement_line_stocktake_freeze' and not tgisinternal)
     or not exists (select 1 from pg_trigger where tgrelid = 'public.inv_movements'::regclass and tgname = 'trg_inv_movement_header_stocktake_freeze' and not tgisinternal) then
    raise exception 'stocktake active-scope/freeze contract failed';
  end if;

  if obj_description('public.inventory_stocktake_start(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.inventory_stocktake_count_save(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.inventory_stocktake_unexpected_add(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":3}'
     or obj_description('public.inventory_stocktake_submit(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public.inventory_stocktake_post(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":3}'
     or obj_description('public._inventory_stocktake_validate_new_lot_attrs(uuid,uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public._raw_material_validate_attr_values(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public._batch_step_material_consumption_assert_complete(uuid,uuid,text)'::regprocedure, 'pg_proc') <> '{"version":3}'
     or obj_description('public.batch_step_material_consumption_preview(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public.batch_step_material_consumption_post(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public.batch_step_material_consumption_reverse(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public.batch_step_material_consumption_correction_preview(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public.batch_step_material_consumption_correction_post(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public.batch_step_save_material_actuals(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":17}'
     or obj_description('public.batch_step_save_execution(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":6}'
     or obj_description('public.batch_step_complete_backflush_release(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":6}' then
    raise exception 'unexpected stocktake/material-consumption function version';
  end if;

  v_definition := lower(pg_get_functiondef('public.inventory_stocktake_detail_get(uuid)'::regprocedure));
  if position('v_header.status = ''counting''' in v_definition) = 0
     or position('inventory_stocktake_count_get' in v_definition) = 0 then
    raise exception 'server-side blind-count read contract failed';
  end if;

  v_definition := lower(pg_get_functiondef('public.inventory_stocktake_post(uuid,jsonb)'::regprocedure));
  if position('app.stocktake_post_id' in v_definition) = 0
     or position('_inventory_stocktake_lock_site_exclusive' in v_definition) = 0
     or position('snapshot_ledger_hash' in v_definition) = 0
     or position('snapshot_projection_hash' in v_definition) = 0
     or position('_inventory_stocktake_validate_new_lot_attrs' in v_definition) = 0
     or position('_raw_material_save_lot_attrs' in v_definition) = 0 then
    raise exception 'stocktake controlled-post/snapshot contract failed';
  end if;

  v_definition := lower(pg_get_functiondef('public.inventory_stocktake_unexpected_add(uuid,jsonb)'::regprocedure));
  if position('_inventory_stocktake_validate_new_lot_attrs' in v_definition) = 0
     or position('selected_uom.dimension = base_uom.dimension' in v_definition) = 0
     or position('lot_attrs' in v_definition) = 0 then
    raise exception 'unexpected stocktake UOM/new-lot attribute contract failed';
  end if;

  v_definition := lower(pg_get_functiondef('public.batch_step_material_consumption_correction_post(uuid,jsonb)'::regprocedure));
  if position('v_material_id := v_plan.material_id' in v_definition) = 0
     or position('v_uom_id := v_plan.uom_id' in v_definition) = 0
     or position('app.material_consumption_correction_step_id' in v_definition) = 0 then
    raise exception 'completed-step correction identity/authority contract failed';
  end if;

  v_definition := lower(pg_get_functiondef('public.batch_step_save_material_actuals(uuid,jsonb)'::regprocedure));
  if position('v_locked_batch := public._assert_live_batch_for_write' in v_definition) = 0
     or position('for update of s' in v_definition) = 0
     or position('v_batch_status := v_locked_batch.status::text' in v_definition) = 0
     or position('v_locked_batch := public._assert_live_batch_for_write' in v_definition)
        > position('for update of s' in v_definition) then
    raise exception 'material-actual save does not lock batch then step before terminal validation';
  end if;

  v_definition := lower(pg_get_functiondef('public.raw_material_inventory_move(uuid,jsonb)'::regprocedure));
  if position('_inventory_stocktake_lock_sites_shared' in v_definition) = 0
     or position('_inventory_assert_no_active_stocktake' in v_definition) = 0 then
    raise exception 'ordinary inventory writer does not join the stocktake lock protocol';
  end if;

  v_definition := lower(pg_get_functiondef('public.batch_step_save_execution(uuid,jsonb)'::regprocedure));
  if position('_batch_step_material_consumption_assert_complete' in v_definition) = 0 then
    raise exception 'ordinary terminal step transition can bypass material-consumption completion checks';
  end if;

  v_definition := lower(pg_get_functiondef('public.batch_step_complete_backflush_release(uuid,jsonb)'::regprocedure));
  if position('expected_batch_row_version' in v_definition) = 0
     or position('inventory_issue_movement_id' in v_definition) = 0 then
    raise exception 'backflush batch-version/durable-claim contract failed';
  end if;

  v_definition := lower(pg_get_functiondef('public.raw_material_supply_projection_get(jsonb)'::regprocedure));
  if position('actual.inventory_issue_movement_id' in v_definition) = 0
     or position('actual.inventory_reversal_movement_id is null' in v_definition) = 0
     or position('(''completed'', ''skipped'', ''cancelled'')' in v_definition) = 0 then
    raise exception 'projection does not use durable claims and terminal-step demand eligibility';
  end if;
end;
$$;

do $$
declare
  v_fixture record;
  v_site_id uuid;
  v_created jsonb;
  v_lot_id uuid;
  v_movement_id uuid;
  v_stocktake jsonb;
  v_stocktake_id uuid;
  v_header_version bigint;
  v_count_expected_version bigint;
  v_detail jsonb;
  v_line jsonb;
  v_unexpected_line jsonb;
  v_result jsonb;
  v_preview jsonb;
  v_blocked boolean := false;
  v_incompatible_uom_rejected boolean := false;
  v_final_qty numeric;
  v_unexpected_qty numeric;
  v_incompatible_uom_id uuid;
  v_attr_id bigint;
  v_number_attr_id bigint;
  v_date_attr_id bigint;
  v_timestamp_attr_id bigint;
  v_bool_attr_id bigint;
  v_json_attr_id bigint;
  v_type_ref_attr_id bigint;
  v_registry_ref_attr_id bigint;
  v_attr_set_id bigint;
  v_new_lot_attrs jsonb;
  v_unexpected_lot_id uuid;
  v_unexpected_lot_no text;
  v_attr_type_rejected boolean := false;
  v_attr_constraint_rejected boolean := false;
  v_attr_text_rejected boolean := false;
  v_attr_uom_rejected boolean := false;
  v_attr_date_rejected boolean := false;
  v_attr_timestamp_rejected boolean := false;
  v_attr_type_reference_rejected boolean := false;
  v_attr_reference_rejected boolean := false;
begin
  with recursive raw_types as (
    select type.tenant_id, type.type_id
    from public.type_def type
    where type.domain = 'material_type'
      and type.code = 'RAW_MATERIAL'
      and type.is_active
    union all
    select child.tenant_id, child.type_id
    from public.type_def child
    join raw_types parent
      on parent.tenant_id = child.tenant_id
     and parent.type_id = child.parent_type_id
    where child.domain = 'material_type' and child.is_active
  )
  select member.tenant_id,
         member.user_id,
         site.id as existing_site_id,
         site.site_type_id,
         material.id as material_id,
         material.material_type_id,
         material.base_uom_id
    into v_fixture
  from public.tenant_members member
  join public.mst_sites site
    on site.tenant_id = member.tenant_id and site.active
  join public.registry_def site_type
    on site_type.def_id = site.site_type_id
   and site_type.kind = 'site_type'
   and site_type.is_active
   and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true)
  join mes.mst_material material
    on material.tenant_id = member.tenant_id
   and material.status = 'active'
   and material.base_uom_id is not null
   and material.material_type_id in (
     select type_id from raw_types where tenant_id = member.tenant_id
   )
  where member.role::text in ('owner', 'admin')
  order by member.tenant_id, material.id
  limit 1;

  if not found then
    raise notice 'Stocktake runtime contract skipped: admin/raw-material fixture not found';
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

  insert into public.mst_sites (
    tenant_id, name, site_type_id, active, node_kind, owner_type
  ) values (
    v_fixture.tenant_id,
    'Stocktake contract ' || txid_current(),
    v_fixture.site_type_id,
    true,
    'SITE',
    'OWN'
  ) returning id into v_site_id;

  v_created := public.raw_material_inventory_create(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_site_id,
    'uom_id', v_fixture.base_uom_id,
    'qty', '10',
    'lot_no', 'STK-CONTRACT-' || txid_current()
  ));
  v_lot_id := (v_created ->> 'lot_id')::uuid;
  v_movement_id := (v_created ->> 'movement_id')::uuid;

  v_stocktake := public.inventory_stocktake_create(jsonb_build_object(
    'site_id', v_site_id,
    'stocktake_no', 'STK-TEST-' || txid_current()
  ));
  v_stocktake_id := (v_stocktake ->> 'id')::uuid;
  v_header_version := (v_stocktake ->> 'row_version')::bigint;
  v_result := public.inventory_stocktake_start(v_stocktake_id, jsonb_build_object(
    'expected_row_version', v_header_version
  ));
  v_header_version := (v_result -> 'stocktake' ->> 'row_version')::bigint;

  v_detail := public.inventory_stocktake_detail_get(v_stocktake_id);
  if v_detail -> 'rows' -> 0 ? 'expected_qty' then
    raise exception 'admin counter received expected quantity during blind count';
  end if;
  v_line := v_detail -> 'rows' -> 0;

  select uom.id into v_incompatible_uom_id
  from public.mst_uom uom
  join public.mst_uom base_uom on base_uom.id = v_fixture.base_uom_id
  where uom.id <> base_uom.id
    and uom.dimension is distinct from base_uom.dimension
  order by uom.id
  limit 1;
  if v_incompatible_uom_id is not null then
    begin
      perform public.inventory_stocktake_unexpected_add(v_stocktake_id, jsonb_build_object(
        'expected_row_version', v_header_version,
        'material_id', v_fixture.material_id,
        'uom_id', v_incompatible_uom_id,
        'new_lot_doc', jsonb_build_object(
          'lot_no', 'STK-BAD-UOM-' || txid_current(),
          'attr_values', '[]'::jsonb
        )
      ));
    exception when others then
      v_incompatible_uom_rejected := position('IST210' in sqlerrm) > 0;
    end;
    if not v_incompatible_uom_rejected then
      raise exception 'unexpected stocktake line accepted an incompatible UOM';
    end if;
  end if;

  update public.entity_attr_set
     set is_active = false
   where tenant_id = v_fixture.tenant_id
     and entity_type = 'material_type'
     and entity_id = v_fixture.material_type_id
     and is_active;

  insert into public.attr_def (
    tenant_id, domain, scope, owner_id, code, name, data_type,
    required, text_regex, allowed_values
  ) values (
    v_fixture.tenant_id, 'lot', 'tenant', v_fixture.tenant_id,
    'STK_TEXT_' || txid_current(), 'Stocktake text attribute', 'string',
    true, '^ALLOWED$', '["ALLOWED"]'::jsonb
  ) returning attr_id into v_attr_id;
  insert into public.attr_def (
    tenant_id, domain, scope, owner_id, code, name, data_type,
    uom_id, num_min, num_max
  ) values (
    v_fixture.tenant_id, 'lot', 'tenant', v_fixture.tenant_id,
    'STK_NUMBER_' || txid_current(), 'Stocktake number attribute', 'number',
    v_fixture.base_uom_id, 1, 10
  ) returning attr_id into v_number_attr_id;
  insert into public.attr_def (
    tenant_id, domain, scope, owner_id, code, name, data_type
  ) values
    (v_fixture.tenant_id, 'lot', 'tenant', v_fixture.tenant_id,
     'STK_DATE_' || txid_current(), 'Stocktake date attribute', 'date')
  returning attr_id into v_date_attr_id;
  insert into public.attr_def (
    tenant_id, domain, scope, owner_id, code, name, data_type
  ) values
    (v_fixture.tenant_id, 'lot', 'tenant', v_fixture.tenant_id,
     'STK_TIMESTAMP_' || txid_current(), 'Stocktake timestamp attribute', 'timestamp')
  returning attr_id into v_timestamp_attr_id;
  insert into public.attr_def (
    tenant_id, domain, scope, owner_id, code, name, data_type
  ) values
    (v_fixture.tenant_id, 'lot', 'tenant', v_fixture.tenant_id,
     'STK_BOOL_' || txid_current(), 'Stocktake boolean attribute', 'boolean')
  returning attr_id into v_bool_attr_id;
  insert into public.attr_def (
    tenant_id, domain, scope, owner_id, code, name, data_type
  ) values
    (v_fixture.tenant_id, 'lot', 'tenant', v_fixture.tenant_id,
     'STK_JSON_' || txid_current(), 'Stocktake JSON attribute', 'json')
  returning attr_id into v_json_attr_id;
  insert into public.attr_def (
    tenant_id, domain, scope, owner_id, code, name, data_type, ref_kind, ref_domain
  ) values
    (v_fixture.tenant_id, 'lot', 'tenant', v_fixture.tenant_id,
     'STK_TYPE_REF_' || txid_current(), 'Stocktake type reference', 'ref',
     'type_def', 'material_type')
  returning attr_id into v_type_ref_attr_id;
  insert into public.attr_def (
    tenant_id, domain, scope, owner_id, code, name, data_type, ref_kind, ref_domain
  ) values
    (v_fixture.tenant_id, 'lot', 'tenant', v_fixture.tenant_id,
     'STK_REG_REF_' || txid_current(), 'Stocktake registry reference', 'ref',
     'registry_def', 'site_type')
  returning attr_id into v_registry_ref_attr_id;
  insert into public.attr_set (
    tenant_id, domain, scope, owner_id, code, name
  ) values (
    v_fixture.tenant_id, 'lot', 'tenant', v_fixture.tenant_id,
    'STK_CONTRACT_' || txid_current(), 'Stocktake contract set'
  ) returning attr_set_id into v_attr_set_id;
  insert into public.attr_set_rule (
    tenant_id, attr_set_id, attr_id, required
  ) values
    (v_fixture.tenant_id, v_attr_set_id, v_attr_id, true),
    (v_fixture.tenant_id, v_attr_set_id, v_number_attr_id, false),
    (v_fixture.tenant_id, v_attr_set_id, v_date_attr_id, false),
    (v_fixture.tenant_id, v_attr_set_id, v_timestamp_attr_id, false),
    (v_fixture.tenant_id, v_attr_set_id, v_bool_attr_id, false),
    (v_fixture.tenant_id, v_attr_set_id, v_json_attr_id, false),
    (v_fixture.tenant_id, v_attr_set_id, v_type_ref_attr_id, false),
    (v_fixture.tenant_id, v_attr_set_id, v_registry_ref_attr_id, false);
  insert into public.entity_attr_set (
    tenant_id, entity_type, entity_id, attr_set_id, created_by
  ) values (
    v_fixture.tenant_id, 'material_type', v_fixture.material_type_id,
    v_attr_set_id, v_fixture.user_id
  );

  v_new_lot_attrs := jsonb_build_array(
    jsonb_build_object('attr_id', v_attr_id, 'value_text', 'ALLOWED'),
    jsonb_build_object('attr_id', v_number_attr_id, 'value_num', 5, 'uom_id', v_fixture.base_uom_id),
    jsonb_build_object('attr_id', v_date_attr_id, 'value_date', '2026-07-15'),
    jsonb_build_object('attr_id', v_timestamp_attr_id, 'value_ts', '2026-07-15T12:34:56+09:00'),
    jsonb_build_object('attr_id', v_bool_attr_id, 'value_bool', true),
    jsonb_build_object('attr_id', v_json_attr_id, 'value_json', jsonb_build_object('source', 'contract')),
    jsonb_build_object('attr_id', v_type_ref_attr_id, 'value_ref_type_id', v_fixture.material_type_id),
    jsonb_build_object(
      'attr_id', v_registry_ref_attr_id,
      'value_json', jsonb_build_object('def_id', v_fixture.site_type_id, 'kind', 'site_type')
    )
  );

  begin
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_fixture.tenant_id,
      v_fixture.material_type_id,
      jsonb_build_array(
        jsonb_build_object('attr_id', v_attr_id, 'value_text', 'ALLOWED'),
        jsonb_build_object('attr_id', v_number_attr_id, 'value_text', '5', 'uom_id', v_fixture.base_uom_id)
      )
    );
  exception when others then
    v_attr_type_rejected := position('IST250' in sqlerrm) > 0;
  end;
  if not v_attr_type_rejected then
    raise exception 'stocktake accepted an attribute value column that disagrees with data_type';
  end if;

  begin
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_fixture.tenant_id,
      v_fixture.material_type_id,
      jsonb_build_array(
        jsonb_build_object('attr_id', v_attr_id, 'value_text', 'ALLOWED'),
        jsonb_build_object('attr_id', v_number_attr_id, 'value_num', 99, 'uom_id', v_fixture.base_uom_id)
      )
    );
  exception when others then
    v_attr_constraint_rejected := position('IST250' in sqlerrm) > 0;
  end;
  if not v_attr_constraint_rejected then
    raise exception 'stocktake accepted an attribute outside its configured numeric range';
  end if;

  begin
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_fixture.tenant_id,
      v_fixture.material_type_id,
      jsonb_build_array(jsonb_build_object('attr_id', v_attr_id, 'value_text', 'NOT-ALLOWED'))
    );
  exception when others then
    v_attr_text_rejected := position('IST250' in sqlerrm) > 0;
  end;
  if not v_attr_text_rejected then
    raise exception 'stocktake accepted text outside its regex/allowed-values contract';
  end if;

  begin
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_fixture.tenant_id,
      v_fixture.material_type_id,
      jsonb_build_array(
        jsonb_build_object('attr_id', v_attr_id, 'value_text', 'ALLOWED'),
        jsonb_build_object('attr_id', v_number_attr_id, 'value_num', 5)
      )
    );
  exception when others then
    v_attr_uom_rejected := position('IST250' in sqlerrm) > 0;
  end;
  if not v_attr_uom_rejected then
    raise exception 'stocktake accepted an attribute UOM inconsistent with its definition';
  end if;

  begin
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_fixture.tenant_id,
      v_fixture.material_type_id,
      jsonb_build_array(
        jsonb_build_object('attr_id', v_attr_id, 'value_text', 'ALLOWED'),
        jsonb_build_object('attr_id', v_date_attr_id, 'value_date', '2026-02-30')
      )
    );
  exception when others then
    v_attr_date_rejected := position('IST250' in sqlerrm) > 0;
  end;
  if not v_attr_date_rejected then
    raise exception 'stocktake accepted an invalid date attribute';
  end if;

  begin
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_fixture.tenant_id,
      v_fixture.material_type_id,
      jsonb_build_array(
        jsonb_build_object('attr_id', v_attr_id, 'value_text', 'ALLOWED'),
        jsonb_build_object('attr_id', v_timestamp_attr_id, 'value_ts', '2026-07-15T12:34:56')
      )
    );
  exception when others then
    v_attr_timestamp_rejected := position('IST250' in sqlerrm) > 0;
  end;
  if not v_attr_timestamp_rejected then
    raise exception 'stocktake accepted a timestamp attribute without an explicit timezone';
  end if;

  begin
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_fixture.tenant_id,
      v_fixture.material_type_id,
      jsonb_build_array(
        jsonb_build_object('attr_id', v_attr_id, 'value_text', 'ALLOWED'),
        jsonb_build_object('attr_id', v_type_ref_attr_id, 'value_ref_type_id', gen_random_uuid())
      )
    );
  exception when others then
    v_attr_type_reference_rejected := position('IST250' in sqlerrm) > 0;
  end;
  if not v_attr_type_reference_rejected then
    raise exception 'stocktake accepted an inactive or wrong-domain type reference';
  end if;

  begin
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_fixture.tenant_id,
      v_fixture.material_type_id,
      jsonb_build_array(
        jsonb_build_object('attr_id', v_attr_id, 'value_text', 'ALLOWED'),
        jsonb_build_object(
          'attr_id', v_registry_ref_attr_id,
          'value_json', jsonb_build_object('def_id', v_fixture.site_type_id, 'kind', 'wrong_kind')
        )
      )
    );
  exception when others then
    v_attr_reference_rejected := position('IST250' in sqlerrm) > 0;
  end;
  if not v_attr_reference_rejected then
    raise exception 'stocktake accepted a registry reference outside its configured kind';
  end if;

  v_unexpected_lot_no := 'STK-UNEXPECTED-' || txid_current();
  v_result := public.inventory_stocktake_unexpected_add(v_stocktake_id, jsonb_build_object(
    'expected_row_version', v_header_version,
    'material_id', v_fixture.material_id,
    'uom_id', v_fixture.base_uom_id,
    'new_lot_doc', jsonb_build_object(
      'lot_no', v_unexpected_lot_no,
      'attr_values', v_new_lot_attrs
    )
  ));
  v_header_version := (v_result ->> 'row_version')::bigint;
  v_unexpected_line := v_result -> 'line';

  begin
    perform public.raw_material_inventory_adjust(v_lot_id, jsonb_build_object('next_qty', '9'));
  exception when others then
    v_blocked := position('RMINVA409' in sqlerrm) > 0 or position('IST409' in sqlerrm) > 0;
  end;
  if not v_blocked then
    raise exception 'inventory mutation was not blocked by active stocktake';
  end if;

  v_blocked := false;
  begin
    update public.inv_movements
       set status = 'void'
     where tenant_id = v_fixture.tenant_id and id = v_movement_id;
  exception when others then
    v_blocked := position('IST409' in sqlerrm) > 0;
  end;
  if not v_blocked then
    raise exception 'posted-to-void movement update bypassed active stocktake';
  end if;

  v_blocked := false;
  begin
    update public.inv_movements
       set dest_site_id = v_fixture.existing_site_id
     where tenant_id = v_fixture.tenant_id and id = v_movement_id;
  exception when others then
    v_blocked := position('IST409' in sqlerrm) > 0;
  end;
  if not v_blocked then
    raise exception 'movement site update bypassed the frozen old site';
  end if;

  v_count_expected_version := v_header_version;
  v_result := public.inventory_stocktake_count_save(v_stocktake_id, jsonb_build_object(
    'expected_row_version', v_header_version,
    'rows', jsonb_build_array(
      jsonb_build_object(
        'line_id', v_line ->> 'id',
        'counted_qty', '8',
        'expected_line_row_version', v_line ->> 'row_version',
        'request_key', 'stocktake-count-' || txid_current()
      ),
      jsonb_build_object(
        'line_id', v_unexpected_line ->> 'id',
        'counted_qty', '3',
        'expected_line_row_version', v_unexpected_line ->> 'row_version',
        'request_key', 'stocktake-count-unexpected-' || txid_current()
      )
    )
  ));
  v_header_version := (v_result ->> 'row_version')::bigint;
  v_result := public.inventory_stocktake_count_save(v_stocktake_id, jsonb_build_object(
    'expected_row_version', v_count_expected_version,
    'rows', jsonb_build_array(
      jsonb_build_object(
        'line_id', v_line ->> 'id',
        'counted_qty', '8',
        'expected_line_row_version', v_line ->> 'row_version',
        'request_key', 'stocktake-count-' || txid_current()
      ),
      jsonb_build_object(
        'line_id', v_unexpected_line ->> 'id',
        'counted_qty', '3',
        'expected_line_row_version', v_unexpected_line ->> 'row_version',
        'request_key', 'stocktake-count-unexpected-' || txid_current()
      )
    )
  ));
  if (v_result ->> 'row_version')::bigint <> v_header_version
     or (
       select count(*)
       from public.inv_stocktake_count_entry entry
       join public.inv_stocktake_line line on line.id = entry.stocktake_line_id
       where line.stocktake_id = v_stocktake_id
     ) <> 2 then
    raise exception 'count request-key replay was not idempotent';
  end if;
  v_result := public.inventory_stocktake_submit(v_stocktake_id, jsonb_build_object(
    'expected_row_version', v_header_version
  ));
  v_header_version := (v_result -> 'stocktake' ->> 'row_version')::bigint;

  v_detail := public.inventory_stocktake_detail_get(v_stocktake_id);
  v_line := v_detail -> 'rows' -> 0;
  v_unexpected_line := v_detail -> 'rows' -> 1;
  if not (v_line ? 'expected_qty') or (v_line ->> 'expected_qty')::numeric <> 10 then
    raise exception 'reviewer did not receive expected stocktake quantity';
  end if;
  v_result := public.inventory_stocktake_review_save(v_stocktake_id, jsonb_build_object(
    'expected_row_version', v_header_version,
    'rows', jsonb_build_array(
      jsonb_build_object(
        'line_id', v_line ->> 'id',
        'expected_line_row_version', v_line ->> 'row_version',
        'reason_code', 'entry_error'
      ),
      jsonb_build_object(
        'line_id', v_unexpected_line ->> 'id',
        'expected_line_row_version', v_unexpected_line ->> 'row_version',
        'reason_code', 'found_stock'
      )
    )
  ));
  v_header_version := (v_result ->> 'row_version')::bigint;
  v_preview := public.inventory_stocktake_post_preview(v_stocktake_id, '{}'::jsonb);
  v_result := public.inventory_stocktake_post(v_stocktake_id, jsonb_build_object(
    'expected_row_version', v_header_version,
    'preview_hash', v_preview ->> 'preview_hash',
    'request_key', 'stocktake-post-' || txid_current()
  ));

  select inventory.qty into v_final_qty
  from public.inv_inventory inventory
  where inventory.tenant_id = v_fixture.tenant_id
    and inventory.site_id = v_site_id
    and inventory.equipment_id is null
    and inventory.lot_id = v_lot_id
    and inventory.uom_id = v_fixture.base_uom_id;
  if v_final_qty <> 8
     or v_result -> 'stocktake' ->> 'status' <> 'posted' then
    raise exception 'stocktake posting did not produce the reviewed quantity: %, %', v_final_qty, v_result;
  end if;

  select line.lot_id into v_unexpected_lot_id
  from public.inv_stocktake_line line
  where line.tenant_id = v_fixture.tenant_id
    and line.stocktake_id = v_stocktake_id
    and line.id = (v_unexpected_line ->> 'id')::uuid;
  select inventory.qty into v_unexpected_qty
  from public.inv_inventory inventory
  where inventory.tenant_id = v_fixture.tenant_id
    and inventory.site_id = v_site_id
    and inventory.equipment_id is null
    and inventory.lot_id = v_unexpected_lot_id
    and inventory.uom_id = v_fixture.base_uom_id;
  if v_unexpected_qty <> 3
     or not exists (
       select 1
       from public.lot lot
       join public.entity_attr attr
         on attr.tenant_id = lot.tenant_id
        and attr.entity_type = 'lot'
        and attr.entity_id = lot.id
        and attr.attr_id = v_attr_id
        and attr.value_text = 'ALLOWED'
       where lot.tenant_id = v_fixture.tenant_id
         and lot.id = v_unexpected_lot_id
         and lot.lot_no = v_unexpected_lot_no
     )
     or not exists (
       select 1
       from public.entity_attr attr
       where attr.tenant_id = v_fixture.tenant_id
         and attr.entity_type = 'lot'
         and attr.entity_id = v_unexpected_lot_id
         and attr.attr_id = v_number_attr_id
         and attr.value_num = 5
         and attr.uom_id = v_fixture.base_uom_id
     ) then
    raise exception 'unexpected stocktake lot did not persist quantity and assigned attributes';
  end if;
end;
$$;

do $$
declare
  v_fixture record;
  v_site_id uuid;
  v_created jsonb;
  v_actual_id uuid;
  v_preview jsonb;
  v_reverse_preview jsonb;
  v_result jsonb;
  v_remaining numeric;
  v_step_version bigint;
  v_duplicate_rejected boolean := false;
  v_external_correction_rejected boolean := false;
  v_plan_mismatch_rejected boolean := false;
  v_repeat_reversal_rejected boolean := false;
  v_terminal_save_rejected boolean := false;
  v_terminal_post_rejected boolean := false;
  v_plan_mismatch_error text;
begin
  select plan.tenant_id,
         member.user_id,
         site.site_type_id,
         plan.id as plan_id,
         plan.batch_id,
         plan.batch_step_id,
         plan.material_id,
         plan.uom_id
    into v_fixture
  from mes.batch_material_plan plan
  join mes.batch_step step
    on step.tenant_id = plan.tenant_id and step.id = plan.batch_step_id
  join public.mes_batches batch
    on batch.tenant_id = plan.tenant_id and batch.id = plan.batch_id
  join public.tenant_members member
    on member.tenant_id = plan.tenant_id and member.role::text in ('owner', 'admin')
  join public.mst_sites site
    on site.tenant_id = plan.tenant_id and site.active
  join public.registry_def site_type
    on site_type.def_id = site.site_type_id
   and site_type.kind = 'site_type'
   and site_type.is_active
   and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true)
  where plan.is_active
    and plan.material_id is not null
    and plan.uom_id is not null
    and step.status::text in ('open', 'ready', 'in_progress')
    and batch.status::text <> 'finished'
    and coalesce(
      plan.requirement_json #>> '{execution,consumption_mode}',
      plan.requirement_json ->> 'consumption_mode',
      plan.snapshot_json #>> '{execution,consumption_mode}',
      plan.snapshot_json ->> 'consumption_mode'
    ) is null
  order by plan.tenant_id, plan.id
  limit 1;

  if not found then
    raise notice 'Material consumption runtime contract skipped: compatible open plan not found';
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

  -- Local fixtures may keep all open steps in archived batches. Reopen one only
  -- inside this rollback-only contract so the public preview/post lifecycle runs.
  update public.mes_batches
     set archived_at = null
   where tenant_id = v_fixture.tenant_id and id = v_fixture.batch_id;

  insert into public.mst_sites (
    tenant_id, name, site_type_id, active, node_kind, owner_type
  ) values (
    v_fixture.tenant_id,
    'Consumption contract ' || txid_current(),
    v_fixture.site_type_id,
    true,
    'SITE',
    'OWN'
  ) returning id into v_site_id;

  v_created := public.raw_material_inventory_create(jsonb_build_object(
    'material_id', v_fixture.material_id,
    'site_id', v_site_id,
    'uom_id', v_fixture.uom_id,
    'qty', '10',
    'lot_no', 'BMC-CONTRACT-' || txid_current()
  ));

  insert into mes.batch_material_actual (
    tenant_id, batch_id, batch_step_id, material_id, lot_id,
    actual_qty, uom_id, consumed_at, snapshot_json,
    batch_material_plan_id, consumption_outcome
  ) values (
    v_fixture.tenant_id,
    v_fixture.batch_id,
    v_fixture.batch_step_id,
    v_fixture.material_id,
    (v_created ->> 'lot_id')::uuid,
    2,
    v_fixture.uom_id,
    now(),
    jsonb_build_object('source_site_id', v_site_id, 'consumption_mode', 'exact'),
    v_fixture.plan_id,
    'used'
  ) returning id into v_actual_id;

  begin
    insert into mes.batch_material_actual (
      tenant_id, batch_id, batch_step_id, material_id, lot_id,
      actual_qty, uom_id, consumed_at, snapshot_json,
      batch_material_plan_id, consumption_outcome
    ) values (
      v_fixture.tenant_id,
      v_fixture.batch_id,
      v_fixture.batch_step_id,
      gen_random_uuid(),
      (v_created ->> 'lot_id')::uuid,
      1,
      v_fixture.uom_id,
      now(),
      jsonb_build_object('source_site_id', v_site_id, 'consumption_mode', 'exact'),
      v_fixture.plan_id,
      'used'
    );
  exception when others then
    v_plan_mismatch_error := sqlerrm;
    v_plan_mismatch_rejected := position('BMC016' in sqlerrm) > 0
      or position('EIP031' in sqlerrm) > 0
      or position('EIP032' in sqlerrm) > 0
      or position('EIP214' in sqlerrm) > 0;
  end;
  if not v_plan_mismatch_rejected then
    raise exception 'linked-plan material identity mismatch rejection was unexpected: %',
      coalesce(v_plan_mismatch_error, 'no error');
  end if;

  begin
    perform public.batch_step_material_consumption_preview(
      v_fixture.batch_step_id,
      jsonb_build_object('actual_ids', jsonb_build_array(v_actual_id, v_actual_id))
    );
  exception when others then
    v_duplicate_rejected := position('BMC122' in sqlerrm) > 0;
  end;
  if not v_duplicate_rejected then
    raise exception 'duplicate material actual IDs were accepted';
  end if;

  begin
    perform public.batch_step_material_consumption_preview(
      v_fixture.batch_step_id,
      jsonb_build_object(
        'actual_ids', jsonb_build_array(v_actual_id),
        'correction_mode', true
      )
    );
  exception when others then
    v_external_correction_rejected := position('BMC123' in sqlerrm) > 0;
  end;
  if not v_external_correction_rejected then
    raise exception 'external correction mode was accepted';
  end if;

  v_preview := public.batch_step_material_consumption_preview(
    v_fixture.batch_step_id,
    jsonb_build_object('actual_ids', jsonb_build_array(v_actual_id))
  );
  v_result := public.batch_step_material_consumption_post(
    v_fixture.batch_step_id,
    jsonb_build_object(
      'actual_ids', jsonb_build_array(v_actual_id),
      'expected_batch_row_version', v_preview ->> 'batch_row_version',
      'expected_step_row_version', v_preview ->> 'step_row_version',
      'preview_hash', v_preview ->> 'preview_hash',
      'request_key', 'material-consumption-post-' || txid_current()
    )
  );

  select inventory.qty into v_remaining
  from public.inv_inventory inventory
  where inventory.tenant_id = v_fixture.tenant_id
    and inventory.site_id = v_site_id
    and inventory.equipment_id is null
    and inventory.lot_id = (v_created ->> 'lot_id')::uuid
    and inventory.uom_id = v_fixture.uom_id;
  if v_remaining <> 8
     or not exists (
       select 1
       from mes.batch_material_actual actual
       join public.inv_movements movement
         on movement.tenant_id = actual.tenant_id
        and movement.id = actual.inventory_issue_movement_id
        and movement.status = 'posted'
        and movement.doc_type = 'production_issue'
       where actual.tenant_id = v_fixture.tenant_id and actual.id = v_actual_id
     )
     or v_result ->> 'movement_id' is null then
    raise exception 'exact material consumption did not claim one posted issue and reduce stock: %, %',
      v_remaining, v_result;
  end if;

  v_reverse_preview := public.batch_step_material_consumption_correction_preview(
    (v_result ->> 'movement_id')::uuid,
    jsonb_build_object('replacement_rows', '[]'::jsonb, 'reason', 'contract reversal')
  );
  v_result := public.batch_step_material_consumption_reverse(
    (v_result ->> 'movement_id')::uuid,
    jsonb_build_object(
      'replacement_rows', '[]'::jsonb,
      'reason', 'contract reversal',
      'expected_batch_row_version', v_reverse_preview ->> 'batch_row_version',
      'expected_step_row_version', v_reverse_preview ->> 'step_row_version',
      'preview_hash', v_reverse_preview ->> 'preview_hash',
      'request_key', 'material-consumption-reverse-' || txid_current()
    )
  );
  begin
    perform public.batch_step_material_consumption_correction_preview(
      (v_result ->> 'movement_id')::uuid,
      jsonb_build_object('replacement_rows', '[]'::jsonb, 'reason', 'repeat reversal')
    );
  exception when others then
    v_repeat_reversal_rejected := position('BMC216' in sqlerrm) > 0;
  end;
  if not v_repeat_reversal_rejected then
    raise exception 'already reversed production issue remained correction-eligible';
  end if;

  update mes.batch_step
     set status = 'completed'
   where tenant_id = v_fixture.tenant_id and id = v_fixture.batch_step_id
  returning row_version into v_step_version;
  begin
    perform public.batch_step_save_material_actuals(
      v_fixture.batch_step_id,
      jsonb_build_object('expected_row_version', v_step_version, 'rows', '[]'::jsonb)
    );
  exception when others then
    v_terminal_save_rejected := position('BSSMA036' in sqlerrm) > 0;
  end;
  if not v_terminal_save_rejected then
    raise exception 'terminal batch step accepted ordinary material-actual save';
  end if;

  begin
    perform public.batch_step_material_consumption_preview(
      v_fixture.batch_step_id,
      jsonb_build_object('actual_ids', jsonb_build_array(v_actual_id))
    );
  exception when others then
    v_terminal_post_rejected := position('BMC105' in sqlerrm) > 0;
  end;
  if not v_terminal_post_rejected then
    raise exception 'terminal batch step accepted ordinary material-consumption preview';
  end if;
end;
$$;

rollback;
