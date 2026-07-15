\set ON_ERROR_STOP on

begin;

\ir ../ddl/lot.sql
\ir ../function/73_public.batch_step_save_equipment_assignments.sql
\ir ../function/97_public.batch_step_save_execution.sql
\ir ../function/98_public.batch_step_save_material_actuals.sql
\ir ../function/106_public.inventory_read_models.sql
\ir ../function/108_public.batch_step_manual_create.sql
\ir ../function/114_public.batch_step_save_supporting_records.sql

do $$
declare
  v_table text;
begin
  if not exists (
    select 1
    from pg_attribute
    where attrelid = 'mes.batch_step'::regclass
      and attname = 'row_version'
      and not attisdropped
  ) then
    raise exception 'batch step row_version column is missing';
  end if;

  if not exists (
    select 1
    from pg_trigger
    where tgrelid = 'mes.batch_step'::regclass
      and tgname = 'trg_batch_step_bump_version'
      and not tgisinternal
  ) then
    raise exception 'batch step row-version trigger is missing';
  end if;

  foreach v_table in array array[
    'mes.batch_step',
    'mes.batch_material_plan',
    'mes.batch_material_actual',
    'mes.batch_equipment_assignment',
    'mes.equipment_reservation',
    'mes.batch_execution_log',
    'mes.batch_deviation'
  ] loop
    if has_table_privilege('authenticated', v_table, 'INSERT')
       or has_table_privilege('authenticated', v_table, 'UPDATE')
       or has_table_privilege('authenticated', v_table, 'DELETE')
       or not has_table_privilege('authenticated', v_table, 'SELECT') then
      raise exception 'unexpected authenticated privilege on %', v_table;
    end if;
  end loop;

  if obj_description('public.batch_step_save_execution(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":6}'
     or obj_description('public.batch_step_save_material_actuals(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":17}'
     or obj_description('public.batch_step_save_equipment_assignments(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":6}'
     or obj_description('public.inventory_reconciliation_get(jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public.inventory_cutover_assert_reconciled()'::regprocedure, 'pg_proc') <> '{"version":2}'
     or obj_description('public.batch_step_save_execution_logs(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.batch_step_save_deviations(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}'
     or obj_description('public.batch_step_manual_delete(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":1}' then
    raise exception 'unexpected optimistic-write function version';
  end if;
end;
$$;

do $$
declare
  v_fixture record;
  v_batch_id uuid;
  v_step_ids uuid[];
  v_versions bigint[];
  v_result jsonb;
  v_boundary_start timestamptz := now() + interval '90 years';
  v_stale_seen boolean := false;
  v_reconciliation jsonb;
  v_cutover_blocked boolean := false;
  v_delete_step_id uuid;
begin
  select
    member.tenant_id,
    member.user_id,
    equipment.id as equipment_id
    into v_fixture
  from public.tenant_members member
  join public.mst_equipment equipment
    on equipment.tenant_id = member.tenant_id
   and equipment.record_status = 'active'
   and equipment.asset_lifecycle_status = 'active'
   and equipment.operational_condition = 'serviceable'
   and not equipment.legacy_state_review_required
  where member.role::text in ('owner', 'admin')
  order by member.tenant_id, equipment.id
  limit 1;

  if not found then
    raise notice 'Phase 2 runtime blocker contract skipped: suitable administrator/equipment fixture not found';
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

  v_reconciliation := public.inventory_reconciliation_get(jsonb_build_object('limit', 1));
  if not (v_reconciliation ? 'reconciled') or not (v_reconciliation ? 'mismatch_count') then
    raise exception 'inventory reconciliation result contract failed: %', v_reconciliation;
  end if;
  if (v_reconciliation ->> 'mismatch_count')::integer > 0 then
    begin
      perform public.inventory_cutover_assert_reconciled();
    exception when others then
      v_cutover_blocked := position('INVRC409' in sqlerrm) > 0;
    end;
    if not v_cutover_blocked then
      raise exception 'inventory cutover assertion accepted unreconciled balances';
    end if;
  else
    perform public.inventory_cutover_assert_reconciled();
  end if;

  insert into public.mes_batches (tenant_id, batch_code, batch_label, status)
  values (
    v_fixture.tenant_id,
    'CONTRACT-PHASE2-' || txid_current(),
    'Phase 2 blocker contract',
    'planned'
  ) returning id into v_batch_id;

  insert into mes.batch_step (tenant_id, batch_id, step_no, step_code, step_name, status)
  values
    (v_fixture.tenant_id, v_batch_id, 10, 'P2-10', 'Phase 2 step 10', 'ready'),
    (v_fixture.tenant_id, v_batch_id, 20, 'P2-20', 'Phase 2 step 20', 'open'),
    (v_fixture.tenant_id, v_batch_id, 30, 'P2-30', 'Phase 2 step 30', 'open');

  select array_agg(step.id order by step.step_no), array_agg(step.row_version order by step.step_no)
    into v_step_ids, v_versions
  from mes.batch_step step
  where step.batch_id = v_batch_id;

  insert into mes.batch_step (tenant_id, batch_id, step_no, step_code, step_name, status)
  values (v_fixture.tenant_id, v_batch_id, 40, 'P2-40', 'Phase 2 deletable step 40', 'open')
  returning id into v_delete_step_id;
  perform public.batch_step_manual_delete(v_delete_step_id, jsonb_build_object('expected_row_version', 1));
  if exists (select 1 from mes.batch_step where id = v_delete_step_id) then
    raise exception 'command-only batch-step deletion failed';
  end if;

  v_result := public.batch_step_save_equipment_assignments(
    v_step_ids[1],
    jsonb_build_object(
      'expected_row_version', v_versions[1],
      'rows', jsonb_build_array(jsonb_build_object(
        'equipment_id', v_fixture.equipment_id,
        'status', 'in_use',
        'assigned_at', v_boundary_start,
        'released_at', v_boundary_start + interval '1 hour'
      ))
    )
  );
  v_versions[1] := (v_result ->> 'row_version')::bigint;

  begin
    perform public.batch_step_save_equipment_assignments(
      v_step_ids[1],
      jsonb_build_object('expected_row_version', v_versions[1] - 1, 'rows', '[]'::jsonb)
    );
  exception when others then
    v_stale_seen := position('BSEA409' in sqlerrm) > 0;
  end;
  if not v_stale_seen then
    raise exception 'stale equipment-assignment replacement was accepted';
  end if;
  v_stale_seen := false;

  v_result := public.batch_step_save_equipment_assignments(
    v_step_ids[2],
    jsonb_build_object(
      'expected_row_version', v_versions[2],
      'rows', jsonb_build_array(jsonb_build_object(
        'equipment_id', v_fixture.equipment_id,
        'status', 'in_use',
        'assigned_at', v_boundary_start + interval '1 hour',
        'released_at', v_boundary_start + interval '2 hours'
      ))
    )
  );
  v_versions[2] := (v_result ->> 'row_version')::bigint;

  v_result := public.batch_step_save_material_actuals(
    v_step_ids[3],
    jsonb_build_object('expected_row_version', v_versions[3], 'rows', '[]'::jsonb)
  );
  v_versions[3] := (v_result ->> 'row_version')::bigint;

  begin
    perform public.batch_step_save_material_actuals(
      v_step_ids[3],
      jsonb_build_object('expected_row_version', v_versions[3] - 1, 'rows', '[]'::jsonb)
    );
  exception when others then
    v_stale_seen := position('BSSMA409' in sqlerrm) > 0;
  end;
  if not v_stale_seen then
    raise exception 'stale material replacement was accepted';
  end if;

  v_result := public.batch_step_save_execution_logs(
    v_step_ids[3],
    jsonb_build_object(
      'expected_row_version', v_versions[3],
      'rows', jsonb_build_array(jsonb_build_object(
        'event_type', 'comment',
        'event_at', now(),
        'event_data', jsonb_build_object('source', 'phase2_contract'),
        'comment', 'Phase 2 contract log'
      ))
    )
  );
  v_versions[3] := (v_result ->> 'row_version')::bigint;

  v_result := public.batch_step_save_deviations(
    v_step_ids[3],
    jsonb_build_object(
      'expected_row_version', v_versions[3],
      'rows', jsonb_build_array(jsonb_build_object(
        'summary', 'Phase 2 contract deviation',
        'severity', 'minor',
        'status', 'open',
        'opened_at', now(),
        'detail_json', '{}'::jsonb
      ))
    )
  );
  v_versions[3] := (v_result ->> 'row_version')::bigint;

  if not exists (select 1 from mes.batch_execution_log where batch_step_id = v_step_ids[3] and comment = 'Phase 2 contract log')
     or not exists (select 1 from mes.batch_deviation where batch_step_id = v_step_ids[3] and summary = 'Phase 2 contract deviation') then
    raise exception 'supporting-record RPC persistence contract failed';
  end if;

  v_result := public.batch_step_save_execution(
    v_step_ids[1],
    jsonb_build_object('status', 'cancelled', 'expected_row_version', v_versions[1])
  );
  v_versions[1] := (v_result ->> 'row_version')::bigint;

  v_versions[2] := (select row_version from mes.batch_step where id = v_step_ids[2]);
  if (select status::text from mes.batch_step where id = v_step_ids[2]) <> 'ready' then
    raise exception 'cancelling a step did not ready the next ordered step';
  end if;

  v_result := public.batch_step_save_execution(
    v_step_ids[2],
    jsonb_build_object('status', 'cancelled', 'expected_row_version', v_versions[2])
  );
  v_versions[3] := (select row_version from mes.batch_step where id = v_step_ids[3]);
  v_result := public.batch_step_save_execution(
    v_step_ids[3],
    jsonb_build_object('status', 'cancelled', 'expected_row_version', v_versions[3])
  );

  if (select status::text from public.mes_batches where id = v_batch_id) <> 'finished' then
    raise exception 'all-terminal cancellation did not finish the batch';
  end if;

  v_stale_seen := false;
  begin
    perform public.batch_step_save_execution(
      v_step_ids[1],
      jsonb_build_object('status', 'cancelled', 'expected_row_version', v_versions[1] - 1)
    );
  exception when others then
    v_stale_seen := position('BSSE409' in sqlerrm) > 0;
  end;
  if not v_stale_seen then
    raise exception 'stale execution save was accepted';
  end if;
end;
$$;

rollback;
