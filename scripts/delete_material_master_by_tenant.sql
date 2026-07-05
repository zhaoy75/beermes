-- Delete material master rows for one tenant.
--
-- Operator-only psql script. This file does not create a database function,
-- so it is not callable through Supabase REST/RPC APIs.
--
-- Usage:
--   psql "$DATABASE_URL" \
--     -v ON_ERROR_STOP=1 \
--     -v tenant_id='<tenant-uuid>' \
--     -f scripts/delete_material_master_by_tenant.sql
--
-- Optional:
--   -v dry_run=true
--     Report counts and roll back without changing rows.
--
--   -v allow_reference_cleanup=true
--     Clear nullable references before deleting material master rows.
--
-- By default the script refuses to delete when tenant material rows are still
-- referenced by batch actuals, lots, or inventory movement lines.
--
-- This intentionally keeps material type definitions, UOMs, equipment,
-- recipes, batches, lots, inventory movements, and registry/template rows.

\set ON_ERROR_STOP on

\if :{?tenant_id}
\else
\echo 'ERROR: tenant_id psql variable is required. Example: -v tenant_id=''<tenant-uuid>'''
\quit 1
\endif

\if :{?dry_run}
\else
\set dry_run false
\endif

\if :{?allow_reference_cleanup}
\else
\set allow_reference_cleanup false
\endif

begin;

select set_config('app.delete_material_master.tenant_id', :'tenant_id', true);
select set_config('app.delete_material_master.dry_run', :'dry_run', true);
select set_config('app.delete_material_master.allow_reference_cleanup', :'allow_reference_cleanup', true);

do $$
declare
  v_tenant_id_text text;
  v_tenant_id uuid;
  v_dry_run_text text;
  v_allow_cleanup_text text;
  v_dry_run boolean;
  v_allow_cleanup boolean;
  v_tenant_exists boolean;
  v_material_count integer;
  v_batch_actual_refs integer;
  v_lot_refs integer;
  v_movement_line_refs integer;
  v_movement_line_blocking_refs integer;
  v_updated integer;
  v_deleted integer;
begin
  v_tenant_id_text := nullif(current_setting('app.delete_material_master.tenant_id', true), '');
  v_dry_run_text := lower(coalesce(nullif(current_setting('app.delete_material_master.dry_run', true), ''), 'false'));
  v_allow_cleanup_text := lower(coalesce(nullif(current_setting('app.delete_material_master.allow_reference_cleanup', true), ''), 'false'));

  if v_tenant_id_text is null then
    raise exception 'tenant_id psql variable is required.';
  end if;

  begin
    v_tenant_id := v_tenant_id_text::uuid;
  exception
    when invalid_text_representation then
      raise exception 'tenant_id must be a valid UUID, got "%".', v_tenant_id_text;
  end;

  if v_tenant_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Refusing to delete material master rows for the all-zero tenant id.';
  end if;

  if v_dry_run_text not in ('1', 'true', 'yes', 'on', '0', 'false', 'no', 'off') then
    raise exception 'dry_run must be a boolean value, got "%".', v_dry_run_text;
  end if;

  if v_allow_cleanup_text not in ('1', 'true', 'yes', 'on', '0', 'false', 'no', 'off') then
    raise exception 'allow_reference_cleanup must be a boolean value, got "%".', v_allow_cleanup_text;
  end if;

  v_dry_run := v_dry_run_text in ('1', 'true', 'yes', 'on');
  v_allow_cleanup := v_allow_cleanup_text in ('1', 'true', 'yes', 'on');

  if to_regclass('public.tenants') is not null then
    execute 'select exists (select 1 from public.tenants where id = $1)'
      into v_tenant_exists
      using v_tenant_id;

    if not v_tenant_exists then
      raise exception 'Tenant % does not exist.', v_tenant_id;
    end if;
  end if;

  select count(*)
    into v_material_count
  from mes.mst_material
  where tenant_id = v_tenant_id;

  select count(*)
    into v_batch_actual_refs
  from mes.batch_material_actual actual
  where actual.tenant_id = v_tenant_id
    and exists (
      select 1
      from mes.mst_material material
      where material.tenant_id = v_tenant_id
        and material.id = actual.material_id
    );

  select count(*)
    into v_lot_refs
  from public.lot lot
  where lot.tenant_id = v_tenant_id
    and exists (
      select 1
      from mes.mst_material material
      where material.tenant_id = v_tenant_id
        and material.id = lot.material_id
    );

  select count(*)
    into v_movement_line_refs
  from public.inv_movement_lines line
  where line.tenant_id = v_tenant_id
    and exists (
      select 1
      from mes.mst_material material
      where material.tenant_id = v_tenant_id
        and material.id = line.material_id
    );

  select count(*)
    into v_movement_line_blocking_refs
  from public.inv_movement_lines line
  where line.tenant_id = v_tenant_id
    and line.package_id is null
    and exists (
      select 1
      from mes.mst_material material
      where material.tenant_id = v_tenant_id
        and material.id = line.material_id
    );

  raise notice 'Tenant % has % material master row(s).', v_tenant_id, v_material_count;
  raise notice 'Reference counts: batch actuals=%, lots=%, inventory movement lines=%.',
    v_batch_actual_refs, v_lot_refs, v_movement_line_refs;

  if v_material_count = 0 then
    raise notice 'No material master rows found for tenant_id=%.', v_tenant_id;
    return;
  end if;

  if v_dry_run then
    if not v_allow_cleanup
       and (v_batch_actual_refs > 0 or v_lot_refs > 0 or v_movement_line_refs > 0) then
      raise notice 'A real run would refuse without allow_reference_cleanup=true because references exist.';
    end if;

    if v_allow_cleanup and v_movement_line_blocking_refs > 0 then
      raise notice 'A real cleanup run would refuse because % inventory movement line material reference(s) cannot be cleared without violating inv_mov_line_has_item.',
        v_movement_line_blocking_refs;
    end if;

    raise notice 'Dry run requested. No rows will be changed.';
    return;
  end if;

  if not v_allow_cleanup
     and (v_batch_actual_refs > 0 or v_lot_refs > 0 or v_movement_line_refs > 0) then
    raise exception using
      message = format(
        'Refusing to delete %s material row(s) for tenant %s because references exist: batch actuals=%s, lots=%s, inventory movement lines=%s.',
        v_material_count,
        v_tenant_id,
        v_batch_actual_refs,
        v_lot_refs,
        v_movement_line_refs
      ),
      hint = 'Review the rows first. Re-run with -v allow_reference_cleanup=true only when clearing nullable references is intended.';
  end if;

  if v_allow_cleanup and v_movement_line_blocking_refs > 0 then
    raise exception using
      message = format(
        'Cannot clear %s inventory movement line material reference(s) for tenant %s because package_id is null and inv_mov_line_has_item would fail.',
        v_movement_line_blocking_refs,
        v_tenant_id
      ),
      hint = 'Delete or migrate tenant transaction data first, then re-run this script.';
  end if;

  if v_allow_cleanup then
    update mes.batch_material_actual actual
    set material_id = null
    where actual.tenant_id = v_tenant_id
      and exists (
        select 1
        from mes.mst_material material
        where material.tenant_id = v_tenant_id
          and material.id = actual.material_id
      );
    get diagnostics v_updated = row_count;
    raise notice 'Cleared % mes.batch_material_actual.material_id reference(s).', v_updated;

    update public.lot lot
    set material_id = null
    where lot.tenant_id = v_tenant_id
      and exists (
        select 1
        from mes.mst_material material
        where material.tenant_id = v_tenant_id
          and material.id = lot.material_id
      );
    get diagnostics v_updated = row_count;
    raise notice 'Cleared % public.lot.material_id reference(s).', v_updated;

    update public.inv_movement_lines line
    set material_id = null
    where line.tenant_id = v_tenant_id
      and line.package_id is not null
      and exists (
        select 1
        from mes.mst_material material
        where material.tenant_id = v_tenant_id
          and material.id = line.material_id
      );
    get diagnostics v_updated = row_count;
    raise notice 'Cleared % public.inv_movement_lines.material_id reference(s).', v_updated;
  end if;

  delete from mes.mst_material material
  where material.tenant_id = v_tenant_id;
  get diagnostics v_deleted = row_count;

  raise notice 'Deleted % mes.mst_material row(s) for tenant_id=%.', v_deleted, v_tenant_id;
end $$;

\if :dry_run
rollback;
\else
commit;
\endif
