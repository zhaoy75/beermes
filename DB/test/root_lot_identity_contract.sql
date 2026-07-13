\set ON_ERROR_STOP on

begin;

\ir ../ddl/lot.sql
\set skip_root_lot_concurrent_index 1
\ir ../ddl/lot_root_lot_index.sql
\unset skip_root_lot_concurrent_index
\ir ../function/43_public.product_filling.sql
\ir ../function/44_public.product_move.sql
\ir ../function/71_public.product_unpacking.sql
\ir ../function/106_public.inventory_read_models.sql

do $$
declare
  v_definition text;
begin
  if not exists (
    select 1 from pg_attribute
    where attrelid = 'public.lot'::regclass
      and attname = 'root_lot_id'
      and not attisdropped
  ) then
    raise exception 'lot.root_lot_id is missing';
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.lot'::regclass
      and conname = 'lot_root_lot_id_fkey'
  ) then
    raise exception 'root lot foreign key is missing';
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.lot'::regclass
      and conname = 'lot_root_lot_not_self'
  ) then
    raise exception 'root lot self-reference check is missing';
  end if;
  if not exists (
    select 1 from pg_trigger
    where tgrelid = 'public.lot'::regclass
      and tgname = 'trg_lot_validate_root_lot'
      and not tgisinternal
  ) then
    raise exception 'root lot validation trigger is missing';
  end if;
  if not exists (
    select 1
    from pg_class index_relation
    join pg_index index_state on index_state.indexrelid = index_relation.oid
    where index_relation.oid = to_regclass('public.idx_lot_tenant_root_lot')
      and index_state.indisready
      and index_state.indisvalid
  ) then
    raise exception 'root lot lookup index is missing or invalid';
  end if;

  if obj_description('public.product_filling(jsonb)'::regprocedure, 'pg_proc') <> '{"version":6}'
     or obj_description('public.product_move(jsonb)'::regprocedure, 'pg_proc') <> '{"version":11}'
     or obj_description('public.product_unpacking(jsonb)'::regprocedure, 'pg_proc') <> '{"version":4}'
     or obj_description('public.inventory_lot_balance_search(jsonb)'::regprocedure, 'pg_proc') <> '{"version":5}' then
    raise exception 'unexpected root-lot function version';
  end if;

  foreach v_definition in array array[
    pg_get_functiondef('public.product_filling(jsonb)'::regprocedure),
    pg_get_functiondef('public.product_move(jsonb)'::regprocedure),
    pg_get_functiondef('public.product_unpacking(jsonb)'::regprocedure)
  ] loop
    if position('root_lot_id' in v_definition) = 0 then
      raise exception 'child-lot writer does not propagate root_lot_id';
    end if;
  end loop;
end;
$$;

do $$
declare
  v_fixture record;
  v_root_lot_id uuid;
  v_child_lot_id uuid;
  v_self_lot_id uuid := gen_random_uuid();
  v_alternate_root_lot_id uuid;
  v_other_tenant_root_lot_id uuid;
  v_movement_id uuid;
  v_result jsonb;
  v_error_seen boolean := false;
  v_root_lot_no text := 'ROOT-LOT-CONTRACT-' || txid_current();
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
    raise notice 'Root-lot runtime contract skipped: suitable administrator/site/material fixture not found';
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
    tenant_id, lot_no, material_id, site_id, produced_at, qty, uom_id, status
  ) values (
    v_fixture.tenant_id, v_root_lot_no, v_fixture.material_id,
    v_fixture.site_id, now(), 10, v_fixture.uom_id, 'active'
  ) returning id into v_root_lot_id;

  insert into public.lot (
    tenant_id, lot_no, root_lot_id, material_id, site_id, produced_at, qty, uom_id, status
  ) values (
    v_fixture.tenant_id, 'CHILD-LOT-CONTRACT-' || txid_current(), v_root_lot_id,
    v_fixture.material_id, v_fixture.site_id, now(), 3, v_fixture.uom_id, 'active'
  ) returning id into v_child_lot_id;

  insert into public.lot (
    tenant_id, lot_no, material_id, site_id, produced_at, qty, uom_id, status
  ) values (
    v_fixture.tenant_id, 'ALTERNATE-ROOT-CONTRACT-' || txid_current(), v_fixture.material_id,
    v_fixture.site_id, now(), 1, v_fixture.uom_id, 'active'
  ) returning id into v_alternate_root_lot_id;

  begin
    update public.lot set root_lot_id = null where id = v_child_lot_id;
  exception when others then
    v_error_seen := position('LROOT001' in sqlerrm) > 0;
  end;
  if not v_error_seen then
    raise exception 'assigned root_lot_id was mutable';
  end if;

  v_error_seen := false;
  begin
    update public.lot
       set root_lot_id = v_alternate_root_lot_id
     where id = v_root_lot_id;
  exception when others then
    v_error_seen := position('LROOT006' in sqlerrm) > 0;
  end;
  if not v_error_seen then
    raise exception 'a referenced root lot was allowed to become a descendant';
  end if;

  v_error_seen := false;
  begin
    insert into public.lot (
      id, tenant_id, lot_no, root_lot_id, material_id, site_id, qty, uom_id, status
    ) values (
      v_self_lot_id, v_fixture.tenant_id, 'SELF-ROOT-' || txid_current(), v_self_lot_id,
      v_fixture.material_id, v_fixture.site_id, 1, v_fixture.uom_id, 'active'
    );
  exception when others then
    v_error_seen := position('LROOT002' in sqlerrm) > 0;
  end;
  if not v_error_seen then
    raise exception 'self-referencing root lot was accepted';
  end if;

  v_error_seen := false;
  begin
    insert into public.lot (
      tenant_id, lot_no, root_lot_id, material_id, site_id, qty, uom_id, status
    ) values (
      v_fixture.tenant_id, 'MISSING-ROOT-' || txid_current(), gen_random_uuid(),
      v_fixture.material_id, v_fixture.site_id, 1, v_fixture.uom_id, 'active'
    );
  exception when others then
    v_error_seen := position('LROOT003' in sqlerrm) > 0;
  end;
  if not v_error_seen then
    raise exception 'missing root lot was accepted';
  end if;

  insert into public.lot (
    tenant_id, lot_no, material_id, site_id, qty, uom_id, status
  ) values (
    gen_random_uuid(), 'OTHER-TENANT-ROOT-' || txid_current(),
    v_fixture.material_id, v_fixture.site_id, 1, v_fixture.uom_id, 'active'
  ) returning id into v_other_tenant_root_lot_id;

  v_error_seen := false;
  begin
    insert into public.lot (
      tenant_id, lot_no, root_lot_id, material_id, site_id, qty, uom_id, status
    ) values (
      v_fixture.tenant_id, 'CROSS-TENANT-ROOT-' || txid_current(), v_other_tenant_root_lot_id,
      v_fixture.material_id, v_fixture.site_id, 1, v_fixture.uom_id, 'active'
    );
  exception when others then
    v_error_seen := position('LROOT004' in sqlerrm) > 0;
  end;
  if not v_error_seen then
    raise exception 'cross-tenant root lot was accepted';
  end if;

  v_error_seen := false;
  begin
    insert into public.lot (
      tenant_id, lot_no, root_lot_id, material_id, site_id, qty, uom_id, status
    ) values (
      v_fixture.tenant_id, 'NONROOT-REF-' || txid_current(), v_child_lot_id,
      v_fixture.material_id, v_fixture.site_id, 1, v_fixture.uom_id, 'active'
    );
  exception when others then
    v_error_seen := position('LROOT005' in sqlerrm) > 0;
  end;
  if not v_error_seen then
    raise exception 'root_lot_id accepted a non-root ancestor';
  end if;

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at, dest_site_id, meta
  ) values (
    v_fixture.tenant_id, 'ROOT-LOT-SEARCH-' || txid_current(),
    'adjustment'::public.inv_doc_type, 'posted', now(), v_fixture.site_id,
    jsonb_build_object('source', 'root_lot_identity_contract')
  ) returning id into v_movement_id;

  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no, material_id, lot_id, qty, uom_id, meta
  ) values (
    v_fixture.tenant_id, v_movement_id, 1, v_fixture.material_id,
    v_child_lot_id, 3, v_fixture.uom_id,
    jsonb_build_object(
      'dst_lot_id', v_child_lot_id,
      'inventory_direction', 'destination_only'
    )
  );

  v_result := public.inventory_lot_balance_search(jsonb_build_object(
    'keyword', v_root_lot_no,
    'include_zero', true
  ));
  if jsonb_array_length(v_result -> 'rows') <> 1
     or v_result -> 'rows' -> 0 ->> 'lot_id' <> v_child_lot_id::text
     or v_result -> 'rows' -> 0 ->> 'root_lot_id' <> v_root_lot_id::text
     or v_result -> 'rows' -> 0 ->> 'root_lot_no' <> v_root_lot_no then
    raise exception 'root-lot keyword search contract failed: %', v_result;
  end if;
end;
$$;

rollback;
