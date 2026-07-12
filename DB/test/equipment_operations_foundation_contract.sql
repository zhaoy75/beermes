\set ON_ERROR_STOP on

begin;

\ir ../function/112_public.equipment_operations_foundation.sql

do $$
declare
  v_signature text;
  v_definition text;
  v_version text;
  v_expected_version text;
begin
  foreach v_signature in array array[
    'public._equipment_command_begin(uuid,text,text,text)',
    'public._equipment_command_finish(uuid,uuid,jsonb,text,uuid)',
    'public._equipment_operation_lock(uuid[])',
    'public._equipment_master_blockers(uuid,uuid)',
    'public.equipment_master_save(jsonb)',
    'public.equipment_master_legacy_review_preview(uuid)',
    'public.equipment_master_legacy_review_resolve(uuid,jsonb)',
    'public.equipment_master_transition_lifecycle(uuid,jsonb)',
    'public.equipment_master_change_condition(uuid,jsonb)',
    'public.equipment_master_archive_preview(uuid)',
    'public.equipment_master_archive(uuid,jsonb)',
    'public._equipment_reservation_plan(uuid,jsonb,uuid)',
    'public.equipment_reservation_preview(jsonb)',
    'public.equipment_reservation_save(jsonb)',
    'public._equipment_reservation_transition(uuid,jsonb,text)',
    'public.equipment_reservation_reserve(uuid,jsonb)',
    'public.equipment_reservation_confirm(uuid,jsonb)',
    'public.equipment_reservation_cancel(uuid,jsonb)'
  ] loop
    select obj_description(v_signature::regprocedure, 'pg_proc') into v_version;
    v_expected_version := case
      when v_signature in (
        'public._equipment_command_begin(uuid,text,text,text)',
        'public._equipment_command_finish(uuid,uuid,jsonb,text,uuid)',
        'public._equipment_operation_lock(uuid[])'
      ) then '{"version":1}'
      when v_signature in (
        'public.equipment_reservation_preview(jsonb)',
        'public.equipment_reservation_save(jsonb)'
      ) then '{"version":4}'
      when v_signature in (
        'public._equipment_reservation_plan(uuid,jsonb,uuid)',
        'public._equipment_reservation_transition(uuid,jsonb,text)',
        'public.equipment_reservation_reserve(uuid,jsonb)',
        'public.equipment_reservation_confirm(uuid,jsonb)'
      ) then '{"version":3}'
      else '{"version":2}'
    end;
    if v_version <> v_expected_version then
      raise exception 'unexpected function version for %: %', v_signature, v_version;
    end if;
  end loop;

  select pg_get_functiondef('public._equipment_operation_lock(uuid[])'::regprocedure)
    into v_definition;
  if position('order by equipment.id' in lower(v_definition)) = 0
     or position('for update of equipment' in lower(v_definition)) = 0 then
    raise exception 'equipment operation lock ordering contract failed';
  end if;

  select pg_get_functiondef('public._equipment_command_begin(uuid,text,text,text)'::regprocedure)
    into v_definition;
  if position('pg_advisory_xact_lock' in lower(v_definition)) = 0
     or position('request key was already used with a different payload' in lower(v_definition)) = 0 then
    raise exception 'equipment command receipt replay/conflict contract failed';
  end if;

  select pg_get_functiondef('public.equipment_master_save(jsonb)'::regprocedure)
    into v_definition;
  if position('insert into public.mst_equipment_tank' in lower(v_definition)) = 0
     or position('expected_row_version' in lower(v_definition)) = 0
     or position('equipment code is immutable' in lower(v_definition)) = 0 then
    raise exception 'atomic equipment master/version contract failed';
  end if;

  if position('tank working capacity cannot be lower than current contents' in lower(v_definition)) = 0
     or position('tank capacity uom cannot change after material history' in lower(v_definition)) = 0 then
    raise exception 'tank capacity/UOM amendment contract failed';
  end if;

  select pg_get_functiondef('public.equipment_master_archive(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('''tenant_id'', v_tenant' in lower(v_definition)) = 0
     or position('''action'', ''equipment_master_archive''' in lower(v_definition)) = 0 then
    raise exception 'equipment archive audit payload contract failed';
  end if;

  select pg_get_functiondef('public._equipment_reservation_plan(uuid,jsonb,uuid)'::regprocedure)
    into v_definition;
  if position('assignment.status = ''in_use''' in lower(v_definition)) = 0
     or position('assignment.status in (''assigned'',''in_use'')' in lower(v_definition)) > 0
     or position('batch_steps_not_consecutive' in lower(v_definition)) = 0
     or position('batch.archived_at is null' in lower(v_definition)) = 0
     or position('batch_step_ids' in lower(v_definition)) = 0 then
    raise exception 'assignment selection/actual occupancy contract failed';
  end if;

  select pg_get_functiondef('public.equipment_reservation_save(jsonb)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_operation_lock' in lower(v_definition)) = 0
     or position('''draft''' in lower(v_definition)) = 0
     or position('expected_row_version' in lower(v_definition)) = 0
     or position('meta_json = (coalesce(reservation.meta_json' in lower(v_definition)) = 0 then
    raise exception 'reservation save lock/draft/version contract failed';
  end if;

  select pg_get_functiondef('public._equipment_reservation_transition(uuid,jsonb,text)'::regprocedure)
    into v_definition;
  if position('v_reservation.status = ''draft''' in lower(v_definition)) = 0
     or position('v_reservation.status = ''reserved''' in lower(v_definition)) = 0
     or position('cancel_reason' in lower(v_definition)) = 0 then
    raise exception 'reservation transition contract failed';
  end if;

  select pg_get_functiondef('public.batch_step_save_equipment_assignments(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_operation_lock' in lower(v_definition)) = 0
     or position('input_row.status_text = ''in_use''' in lower(v_definition)) = 0
     or position('v_tenant := public._assert_tenant()' in lower(v_definition)) = 0
     or position('public._assert_tenant_admin()' in lower(v_definition)) > 0
     or obj_description('public.batch_step_save_equipment_assignments(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":5}' then
    raise exception 'assignment shared-lock/actual-usage contract failed';
  end if;

  select pg_get_functiondef('public._equipment_material_position_lock_only(uuid,uuid,uuid,uuid,uuid)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_operation_lock' in lower(v_definition)) = 0
     or position('pg_advisory_xact_lock' in lower(v_definition)) = 0
     or obj_description('public._equipment_material_position_lock_only(uuid,uuid,uuid,uuid,uuid)'::regprocedure, 'pg_proc') <> '{"version":1}' then
    raise exception 'material position lock-only contract failed';
  end if;

  select pg_get_functiondef('public._equipment_material_position_lock(uuid,uuid,uuid,uuid,uuid)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_material_position_lock_only' in lower(v_definition)) = 0
     or position('equipment position is not active and serviceable' in lower(v_definition)) = 0
     or obj_description('public._equipment_material_position_lock(uuid,uuid,uuid,uuid,uuid)'::regprocedure, 'pg_proc') <> '{"version":3}' then
    raise exception 'material position shared-lock contract failed';
  end if;

  select pg_get_functiondef('public.equipment_master_change_condition(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('equipment with positive inventory cannot leave serviceable condition' in lower(v_definition)) = 0
     or position('equipment with an active material allocation cannot leave serviceable condition' in lower(v_definition)) = 0
     or obj_description('public.equipment_master_change_condition(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":2}' then
    raise exception 'condition material blocker contract failed';
  end if;

  select pg_get_functiondef('public.batch_step_post_inventory_outputs(uuid,jsonb)'::regprocedure)
    into v_definition;
  if position('perform public._equipment_operation_lock' in lower(v_definition)) = 0
     or obj_description('public.batch_step_post_inventory_outputs(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":7}' then
    raise exception 'equipment output shared-lock contract failed';
  end if;
end;
$$;

do $$
begin
  if not exists (
    select 1
    from pg_indexes
    where schemaname = 'audit_internal'
      and tablename = 'equipment_command_receipt'
      and indexdef ilike '%tenant_id, command_code, request_key%'
  ) then
    raise exception 'command receipt unique request contract failed';
  end if;

  if not exists (
    select 1
    from pg_indexes
    where schemaname = 'public'
      and tablename = 'mst_equipment'
      and indexname = 'ux_mst_equipment_tenant_normalized_code'
  ) then
    raise exception 'tenant normalized equipment code contract failed';
  end if;

  if not exists (
    select 1
    from pg_attribute
    where attrelid = 'mes.equipment_reservation'::regclass
      and attname = 'row_version'
      and not attisdropped
  ) then
    raise exception 'reservation row version contract failed';
  end if;

  if has_function_privilege('anon', 'public.equipment_master_save(jsonb)', 'EXECUTE')
     or has_function_privilege('anon', 'public.equipment_master_legacy_review_resolve(uuid,jsonb)', 'EXECUTE')
     or has_function_privilege('anon', 'public.equipment_reservation_save(jsonb)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public._equipment_operation_lock(uuid[])', 'EXECUTE') then
    raise exception 'equipment function privilege boundary failed';
  end if;

  if not has_function_privilege('authenticated', 'public.equipment_master_save(jsonb)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.equipment_master_legacy_review_resolve(uuid,jsonb)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.equipment_reservation_save(jsonb)', 'EXECUTE') then
    raise exception 'equipment command wrapper grant contract failed';
  end if;

  if has_table_privilege('authenticated', 'mes.equipment_reservation', 'INSERT')
     or has_table_privilege('authenticated', 'mes.equipment_reservation', 'UPDATE')
     or has_table_privilege('authenticated', 'mes.equipment_reservation', 'DELETE')
     or has_table_privilege('anon', 'mes.equipment_reservation', 'INSERT')
     or has_table_privilege('authenticated', 'mes.batch_equipment_assignment', 'INSERT')
     or has_table_privilege('authenticated', 'mes.batch_equipment_assignment', 'UPDATE')
     or has_table_privilege('authenticated', 'mes.batch_equipment_assignment', 'DELETE')
     or has_table_privilege('authenticated', 'public.mst_equipment', 'UPDATE')
     or has_table_privilege('authenticated', 'public.mst_equipment_tank', 'UPDATE') then
    raise exception 'direct reservation DML privilege cutover failed';
  end if;
end;
$$;

do $$
declare
  v_fixture record;
  v_master jsonb;
  v_master_id uuid;
  v_master_version bigint;
  v_archive_key text := 'contract-equipment-archive-' || txid_current();
  v_reservation_doc jsonb;
  v_reservation_result jsonb;
  v_reservation_id uuid;
  v_reservation_version bigint;
  v_batch_id uuid;
  v_step_ids uuid[];
  v_multi_step_plan jsonb;
  v_conflict_seen boolean := false;
  v_stale_seen boolean := false;
begin
  select
    member.tenant_id,
    member.user_id,
    site.id as site_id,
    equipment.id as equipment_id
    into v_fixture
  from public.tenant_members member
  join public.mst_sites site
    on site.tenant_id = member.tenant_id
   and site.active
  join public.mst_equipment equipment
    on equipment.tenant_id = member.tenant_id
   and equipment.site_id = site.id
   and equipment.record_status = 'active'
   and equipment.asset_lifecycle_status = 'active'
  where member.role::text in ('owner', 'admin')
    and not exists (
      select 1
      from mes.batch_equipment_assignment assignment
      where assignment.tenant_id = equipment.tenant_id
        and assignment.equipment_id = equipment.id
        and assignment.status = 'in_use'
        and assignment.released_at is null
    )
  order by member.tenant_id, site.id, equipment.id
  limit 1;

  if not found then
    raise notice 'equipment operations runtime contract skipped: suitable administrator/equipment fixture not found';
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

  v_master := public.equipment_master_save(jsonb_build_object(
    'request_key', 'contract-equipment-master-' || txid_current(),
    'equipment', jsonb_build_object(
      'equipment_code', 'CONTRACT-' || txid_current(),
      'name_i18n', jsonb_build_object('en', 'Rollback contract equipment'),
      'equipment_kind', 'other',
      'site_id', v_fixture.site_id,
      'sort_order', 99999
    ),
    'tank_profile', null
  ));
  v_master_id := (v_master -> 'equipment' ->> 'id')::uuid;
  v_master_version := (v_master -> 'equipment' ->> 'row_version')::bigint;

  perform public.equipment_master_archive(v_master_id, jsonb_build_object(
    'request_key', v_archive_key,
    'expected_row_version', v_master_version,
    'reason', 'rollback contract archive'
  ));
  if not exists (
    select 1 from public.audit_logs audit
    where audit.tenant_id = v_fixture.tenant_id
      and audit.action = 'equipment_master_archive'
      and audit.idempotency_key = v_archive_key
  ) then
    raise exception 'archive runtime audit contract failed';
  end if;

  v_reservation_doc := jsonb_build_object(
    'request_key', 'contract-reservation-save-' || txid_current(),
    'site_id', v_fixture.site_id,
    'equipment_id', v_fixture.equipment_id,
    'reservation_type', 'manual_block',
    'start_at', now() + interval '100 years',
    'end_at', now() + interval '100 years 1 hour',
    'note', 'rollback contract reservation'
  );
  v_reservation_result := public.equipment_reservation_save(v_reservation_doc);
  v_reservation_id := (v_reservation_result -> 'reservation' ->> 'id')::uuid;
  v_reservation_version := (v_reservation_result -> 'reservation' ->> 'row_version')::bigint;

  if (public.equipment_reservation_save(v_reservation_doc) -> 'reservation' ->> 'id')::uuid <> v_reservation_id then
    raise exception 'reservation same-key replay contract failed';
  end if;

  begin
    perform public.equipment_reservation_save(v_reservation_doc || jsonb_build_object('note', 'changed payload'));
  exception when others then
    v_conflict_seen := position('EOC409' in sqlerrm) > 0;
  end;
  if not v_conflict_seen then raise exception 'reservation changed-payload conflict contract failed'; end if;

  v_reservation_result := public.equipment_reservation_reserve(v_reservation_id, jsonb_build_object(
    'request_key', 'contract-reservation-reserve-' || txid_current(),
    'expected_row_version', v_reservation_version
  ));
  v_reservation_version := (v_reservation_result -> 'reservation' ->> 'row_version')::bigint;

  begin
    perform public.equipment_reservation_confirm(v_reservation_id, jsonb_build_object(
      'request_key', 'contract-reservation-stale-' || txid_current(),
      'expected_row_version', v_reservation_version - 1
    ));
  exception when others then
    v_stale_seen := position('EORT409' in sqlerrm) > 0;
  end;
  if not v_stale_seen then raise exception 'reservation stale-version contract failed'; end if;

  v_reservation_result := public.equipment_reservation_confirm(v_reservation_id, jsonb_build_object(
    'request_key', 'contract-reservation-confirm-' || txid_current(),
    'expected_row_version', v_reservation_version
  ));
  v_reservation_version := (v_reservation_result -> 'reservation' ->> 'row_version')::bigint;
  v_reservation_result := public.equipment_reservation_cancel(v_reservation_id, jsonb_build_object(
    'request_key', 'contract-reservation-cancel-' || txid_current(),
    'expected_row_version', v_reservation_version,
    'reason', 'rollback contract cancellation'
  ));

  if v_reservation_result -> 'reservation' ->> 'status' <> 'cancelled'
     or nullif(v_reservation_result -> 'reservation' ->> 'cancelled_at', '') is null
     or not exists (select 1 from mes.equipment_reservation where id = v_reservation_id) then
    raise exception 'reservation cancellation retention contract failed';
  end if;

  select batch.id, steps.ids
    into v_batch_id, v_step_ids
  from public.mes_batches batch
  join lateral (
    select array[first_step.id, second_step.id, third_step.id] as ids
    from mes.batch_step first_step
    join mes.batch_step second_step
      on second_step.tenant_id = first_step.tenant_id
     and second_step.batch_id = first_step.batch_id
     and second_step.step_no = first_step.step_no + 1
    join mes.batch_step third_step
      on third_step.tenant_id = first_step.tenant_id
     and third_step.batch_id = first_step.batch_id
     and third_step.step_no = first_step.step_no + 2
    where first_step.tenant_id = batch.tenant_id
      and first_step.batch_id = batch.id
    order by first_step.step_no
    limit 1
  ) steps on true
  where batch.tenant_id = v_fixture.tenant_id
    and batch.archived_at is null
  order by batch.created_at desc
  limit 1;

  if v_batch_id is null then
    insert into public.mes_batches (tenant_id, batch_code, batch_label, status)
    values (
      v_fixture.tenant_id,
      'CONTRACT-MULTI-STEP-' || txid_current(),
      'Rollback contract multi-step batch',
      'planned'
    )
    returning id into v_batch_id;

    insert into mes.batch_step (tenant_id, batch_id, step_no, step_code, step_name)
    values
      (v_fixture.tenant_id, v_batch_id, 1, 'CONTRACT-STEP-1', 'Contract step 1'),
      (v_fixture.tenant_id, v_batch_id, 2, 'CONTRACT-STEP-2', 'Contract step 2'),
      (v_fixture.tenant_id, v_batch_id, 3, 'CONTRACT-STEP-3', 'Contract step 3');

    select array_agg(step.id order by step.step_no)
      into v_step_ids
    from mes.batch_step step
    where step.tenant_id = v_fixture.tenant_id
      and step.batch_id = v_batch_id;
  end if;

  v_multi_step_plan := public.equipment_reservation_preview(jsonb_build_object(
      'site_id', v_fixture.site_id,
      'equipment_id', v_fixture.equipment_id,
      'reservation_type', 'batch',
      'batch_id', v_batch_id,
      'batch_step_ids', to_jsonb(v_step_ids),
      'start_at', now() + interval '101 years',
      'end_at', now() + interval '101 years 1 hour'
    ));
  if not coalesce((v_multi_step_plan ->> 'can_save')::boolean, false)
     or v_multi_step_plan -> 'batch_step_ids' <> to_jsonb(v_step_ids) then
    raise exception 'consecutive multi-step reservation preview contract failed: %', v_multi_step_plan;
  end if;

    v_reservation_result := public.equipment_reservation_save(jsonb_build_object(
      'request_key', 'contract-multi-step-reservation-' || txid_current(),
      'site_id', v_fixture.site_id,
      'equipment_id', v_fixture.equipment_id,
      'reservation_type', 'batch',
      'batch_id', v_batch_id,
      'batch_step_ids', to_jsonb(v_step_ids),
      'start_at', now() + interval '101 years',
      'end_at', now() + interval '101 years 1 hour'
    ));
  if v_reservation_result -> 'reservation' -> 'meta_json' -> 'batch_step_ids' <> to_jsonb(v_step_ids)
     or (v_reservation_result -> 'reservation' ->> 'batch_step_id')::uuid <> v_step_ids[1] then
    raise exception 'multi-step reservation persistence contract failed: %', v_reservation_result;
  end if;

    v_multi_step_plan := public.equipment_reservation_preview(jsonb_build_object(
      'site_id', v_fixture.site_id,
      'equipment_id', v_fixture.equipment_id,
      'reservation_type', 'batch',
      'batch_id', v_batch_id,
      'batch_step_ids', jsonb_build_array(v_step_ids[1], v_step_ids[3]),
      'start_at', now() + interval '102 years',
      'end_at', now() + interval '102 years 1 hour'
    ));
  if not exists (
    select 1
    from jsonb_array_elements(v_multi_step_plan -> 'blockers') blocker(value)
    where blocker.value ->> 'code' = 'batch_steps_not_consecutive'
  ) then
    raise exception 'non-consecutive step reservation was accepted: %', v_multi_step_plan;
  end if;
end;
$$;

rollback;
