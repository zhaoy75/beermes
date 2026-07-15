\set ON_ERROR_STOP on

begin;

\ir ../function/73_public.batch_step_save_equipment_assignments.sql
\ir ../function/97_public.batch_step_save_execution.sql
\ir ../function/98_public.batch_step_save_material_actuals.sql
\ir ../function/100_public.batch_step_post_inventory_outputs.sql
\ir ../function/103_public.batch_step_complete_backflush_release.sql
\ir ../function/108_public.batch_step_manual_create.sql
\ir ../function/112_public.equipment_operations_foundation.sql
\ir ../function/114_public.batch_step_save_supporting_records.sql

do $$
declare
  v_signature text;
  v_definition text;
  v_expected_version text;
begin
  for v_signature, v_expected_version in
    select *
    from (values
      ('public.batch_step_save_equipment_assignments(uuid,jsonb)', '{"version":6}'),
      ('public.batch_step_save_execution(uuid,jsonb)', '{"version":6}'),
      ('public.batch_step_save_material_actuals(uuid,jsonb)', '{"version":17}'),
      ('public.batch_step_post_inventory_outputs(uuid,jsonb)', '{"version":8}'),
      ('public.batch_step_complete_backflush_release(uuid,jsonb)', '{"version":6}'),
      ('public.equipment_reservation_preview(jsonb)', '{"version":5}'),
      ('public.equipment_reservation_save(jsonb)', '{"version":5}'),
      ('public._equipment_reservation_transition(uuid,jsonb,text)', '{"version":3}'),
      ('public.equipment_reservation_reserve(uuid,jsonb)', '{"version":3}'),
      ('public.equipment_reservation_confirm(uuid,jsonb)', '{"version":3}'),
      ('public.equipment_reservation_cancel(uuid,jsonb)', '{"version":2}'),
      ('public.batch_step_save_execution_logs(uuid,jsonb)', '{"version":1}'),
      ('public.batch_step_save_deviations(uuid,jsonb)', '{"version":1}')
    ) expected(signature, version)
  loop
    select lower(pg_get_functiondef(v_signature::regprocedure))
      into v_definition;

    if position('public._assert_tenant_admin()' in v_definition) > 0 then
      raise exception 'unexpected tenant-admin assertion in operational RPC: %', v_signature;
    end if;

    if v_signature not in (
      'public.equipment_reservation_reserve(uuid,jsonb)',
      'public.equipment_reservation_confirm(uuid,jsonb)',
      'public.equipment_reservation_cancel(uuid,jsonb)'
    ) and position('public._assert_tenant()' in v_definition) = 0 then
      raise exception 'tenant assertion missing from operational RPC: %', v_signature;
    end if;

    if obj_description(v_signature::regprocedure, 'pg_proc') <> v_expected_version then
      raise exception 'unexpected operational RPC version for %', v_signature;
    end if;
  end loop;

  foreach v_signature in array array[
    'public.batch_step_save_equipment_assignments(uuid,jsonb)',
    'public.batch_step_save_execution(uuid,jsonb)',
    'public.batch_step_save_material_actuals(uuid,jsonb)',
    'public.batch_step_post_inventory_outputs(uuid,jsonb)',
    'public.batch_step_complete_backflush_release(uuid,jsonb)',
    'public.equipment_reservation_preview(jsonb)',
    'public.equipment_reservation_save(jsonb)',
    'public.equipment_reservation_reserve(uuid,jsonb)',
    'public.equipment_reservation_confirm(uuid,jsonb)',
    'public.equipment_reservation_cancel(uuid,jsonb)',
    'public.batch_step_save_execution_logs(uuid,jsonb)',
    'public.batch_step_save_deviations(uuid,jsonb)'
  ] loop
    if has_function_privilege('anon', v_signature, 'EXECUTE')
       or not has_function_privilege('authenticated', v_signature, 'EXECUTE') then
      raise exception 'unexpected operational RPC execute grants for %', v_signature;
    end if;
  end loop;

  foreach v_signature in array array[
    'public.equipment_master_save(jsonb)',
    'public.batch_step_manual_create(jsonb)',
    'public.batch_step_manual_delete(uuid,jsonb)',
    'public.batch_delete_rollback_preview(uuid)',
    'public.batch_delete_rollback_execute(uuid,text,text)',
    'public.batch_step_inventory_outputs_rollback(jsonb)',
    'public.equipment_material_movement_reverse(uuid,jsonb)'
  ] loop
    select lower(pg_get_functiondef(v_signature::regprocedure))
      into v_definition;
    if position('public._assert_tenant_admin()' in v_definition) = 0 then
      raise exception 'administrative RPC lost tenant-admin assertion: %', v_signature;
    end if;
  end loop;
end;
$$;

rollback;
