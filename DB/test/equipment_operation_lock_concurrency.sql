\set ON_ERROR_STOP on

\if :{?dblink_connstr}
\else
\set dblink_connstr 'host=127.0.0.1 port=5432 dbname=postgres user=supabase_admin password=postgres'
\endif

create extension if not exists dblink;
select set_config('equipment_test.dblink_connstr', :'dblink_connstr', false);

do $$
declare
  v_fixture record;
  v_claims text;
  v_holder_sql text;
  v_waiter_sql text;
  v_started_at timestamptz;
  v_elapsed interval;
begin
  select equipment.tenant_id, equipment.id as equipment_id, member.user_id
    into v_fixture
  from public.mst_equipment equipment
  join public.tenant_members member
    on member.tenant_id = equipment.tenant_id
  where equipment.record_status = 'active'
  order by equipment.tenant_id, equipment.id
  limit 1;

  if not found then
    raise notice 'equipment lock concurrency contract skipped: no committed equipment/member fixture';
    return;
  end if;

  v_claims := jsonb_build_object(
    'sub', v_fixture.user_id,
    'app_metadata', jsonb_build_object('tenant_id', v_fixture.tenant_id)
  )::text;
  v_holder_sql := format(
    'select public._equipment_operation_lock(array[%L::uuid]), pg_sleep(1.5) from (select set_config(''request.jwt.claims'', %L, false)) claims',
    v_fixture.equipment_id,
    v_claims
  );
  v_waiter_sql := format(
    'select public._equipment_operation_lock(array[%L::uuid]) from (select set_config(''request.jwt.claims'', %L, false)) claims',
    v_fixture.equipment_id,
    v_claims
  );

  perform dblink_connect('equipment_lock_holder', current_setting('equipment_test.dblink_connstr'));
  perform dblink_connect('equipment_lock_waiter', current_setting('equipment_test.dblink_connstr'));
  perform dblink_send_query('equipment_lock_holder', v_holder_sql);
  perform pg_sleep(0.25);

  v_started_at := clock_timestamp();
  perform *
  from dblink('equipment_lock_waiter', v_waiter_sql) as waiter(locked integer);
  v_elapsed := clock_timestamp() - v_started_at;

  while dblink_is_busy('equipment_lock_holder') = 1 loop
    perform pg_sleep(0.05);
  end loop;
  perform *
  from dblink_get_result('equipment_lock_holder') as holder(locked integer, slept text);
  perform dblink_disconnect('equipment_lock_holder');
  perform dblink_disconnect('equipment_lock_waiter');

  if v_elapsed < interval '1 second' then
    raise exception 'equipment operation lock did not serialize concurrent writers (elapsed %)', v_elapsed;
  end if;
end;
$$;
