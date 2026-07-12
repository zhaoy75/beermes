\set ON_ERROR_STOP on

begin;

\ir ../function/102_public.batch_execution_detail_get.sql

do $$
declare
  v_definition text;
begin
  select lower(pg_get_functiondef('public.batch_execution_detail_get(uuid)'::regprocedure))
    into v_definition;

  if position('v_tenant := public._assert_tenant();' in v_definition) = 0
     or position('public._assert_tenant_admin()' in v_definition) > 0 then
    raise exception 'batch execution detail tenant-user read authorization contract failed';
  end if;

  if obj_description(
    'public.batch_execution_detail_get(uuid)'::regprocedure,
    'pg_proc'
  ) <> '{"version":3}' then
    raise exception 'unexpected batch_execution_detail_get function version';
  end if;

  if has_function_privilege('anon', 'public.batch_execution_detail_get(uuid)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.batch_execution_detail_get(uuid)', 'EXECUTE') then
    raise exception 'batch execution detail execute privilege contract failed';
  end if;

  if position('where b.tenant_id = v_tenant' in v_definition) = 0
     or position('and b.id = p_batch_id' in v_definition) = 0 then
    raise exception 'batch execution detail tenant scoping contract failed';
  end if;
end;
$$;

rollback;
