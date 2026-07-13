\set ON_ERROR_STOP on

begin;

do $$
begin
  if not exists (
    select 1
    from pg_attribute
    where attrelid = 'public.mes_batches'::regclass
      and attname = 'manufacturing_site_id'
      and atttypid = 'uuid'::regtype
      and not attisdropped
  ) then
    raise exception 'mes_batches.manufacturing_site_id column contract failed';
  end if;

  if not exists (
    select 1
    from pg_constraint
    where conrelid = 'public.mes_batches'::regclass
      and conname = 'mes_batches_manufacturing_site_id_fkey'
      and contype = 'f'
  ) then
    raise exception 'batch manufacturing-site foreign-key contract failed';
  end if;

  if not exists (
    select 1
    from pg_indexes
    where schemaname = 'public'
      and tablename = 'mes_batches'
      and indexname = 'idx_mes_batches_tenant_manufacturing_site'
  ) then
    raise exception 'batch manufacturing-site lookup-index contract failed';
  end if;
end;
$$;

do $$
declare
  v_fixture record;
  v_saved_id uuid;
  v_saved_meta jsonb;
begin
  select
    b.id as batch_id,
    b.tenant_id,
    b.manufacturing_site_id,
    b.meta,
    s.id as site_id,
    member.user_id
  into v_fixture
  from public.mes_batches b
  join public.mst_sites s
    on s.tenant_id = b.tenant_id
   and s.active = true
  join public.tenant_members member
    on member.tenant_id = b.tenant_id
  order by b.created_at desc nulls last, b.id, s.id, member.user_id
  limit 1;

  if not found then
    raise notice 'Batch manufacturing-site runtime contract skipped: suitable batch/site/member fixture not found';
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

  perform public.batch_save(
    v_fixture.batch_id,
    jsonb_build_object('manufacturing_site_id', v_fixture.site_id)
  );

  select b.manufacturing_site_id, b.meta
    into v_saved_id, v_saved_meta
  from public.mes_batches b
  where b.id = v_fixture.batch_id;

  if v_saved_id is distinct from v_fixture.site_id
     or v_saved_meta ->> 'manufacturing_site_id' is distinct from v_fixture.site_id::text
     or v_saved_meta ->> 'source_site_id' is distinct from v_fixture.site_id::text then
    raise exception 'batch manufacturing-site persistence contract failed';
  end if;

  perform public.batch_save(
    v_fixture.batch_id,
    jsonb_build_object('manufacturing_site_id', null)
  );

  select b.manufacturing_site_id, b.meta
    into v_saved_id, v_saved_meta
  from public.mes_batches b
  where b.id = v_fixture.batch_id;

  if v_saved_id is not null
     or v_saved_meta ? 'manufacturing_site_id'
     or v_saved_meta ? 'source_site_id' then
    raise exception 'batch manufacturing-site clear contract failed';
  end if;
end;
$$;

rollback;
