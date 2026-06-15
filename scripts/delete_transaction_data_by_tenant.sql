-- Delete transaction data for one tenant.
--
-- Operator-only psql script. This file does not create a database function,
-- so it is not callable through Supabase REST/RPC APIs.
--
-- Usage:
--   psql "$DATABASE_URL" \
--     -v ON_ERROR_STOP=1 \
--     -v tenant_id='<tenant-uuid>' \
--     -f scripts/delete_transaction_data_by_tenant.sql
--
-- Review the NOTICE row counts after execution.
-- Run with a role that can delete the target tenant rows if RLS applies.
--
-- This intentionally keeps tenant master/configuration data:
-- tenants, tenant_members, mst_sites, mst_package, mst_equipment, mst_uom,
-- recipes, registry_def, attr_def, attr_set, type_def, and industry rows.
--
-- This does not delete Supabase Storage objects referenced by tax report file metadata.

\if :{?tenant_id}
\else
\echo 'ERROR: tenant_id psql variable is required. Example: -v tenant_id=''<tenant-uuid>'''
\quit 1
\endif

begin;

select set_config('app.delete_transaction_data.tenant_id', :'tenant_id', true);

do $$
declare
  v_tenant_id_text text;
  v_tenant_id uuid;
  v_table_name text;
  v_table_regclass regclass;
  v_deleted integer;
  v_tenant_exists boolean;
  v_transaction_tables text[] := array[
    -- Tax report children must go before tax reports, batches, and movements.
    'public.tax_report_cumulative_amount_audit',
    'public.tax_batch_corrections',
    'public.tax_report_movement_refs',
    'public.tax_reports',

    -- MES execution children must go before public.mes_batches.
    'mes.batch_equipment_assignment',
    'mes.batch_material_actual',
    'mes.batch_material_plan',
    'mes.batch_execution_log',
    'mes.batch_deviation',
    'mes.batch_step',
    'public.mes_batch_steps',
    'public.mes_batch_relation',

    -- Lot and movement graph children must go before lots and movements.
    'public.lot_edge',
    'public.inv_movement_lines',
    'public.inv_movements',
    'public.inv_inventory'
  ];
  v_parent_tables text[] := array[
    'public.lot',
    'public.mes_batches'
  ];
begin
  v_tenant_id_text := nullif(current_setting('app.delete_transaction_data.tenant_id', true), '');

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
    raise exception 'Refusing to delete transaction data for the all-zero tenant id.';
  end if;

  if to_regclass('public.tenants') is not null then
    execute 'select exists (select 1 from public.tenants where id = $1)'
      into v_tenant_exists
      using v_tenant_id;

    if not v_tenant_exists then
      raise exception 'Tenant % does not exist.', v_tenant_id;
    end if;
  end if;

  raise notice 'Deleting transaction data for tenant_id=%', v_tenant_id;

  -- Keep maintenance, CIP, and manual-block schedule reservations. Only
  -- delete reservations tied to batches being removed.
  v_table_regclass := to_regclass('mes.equipment_reservation');
  if v_table_regclass is null then
    raise notice 'Skipped mes.equipment_reservation, table does not exist';
  else
    delete from mes.equipment_reservation
    where tenant_id = v_tenant_id
      and (batch_id is not null or batch_step_id is not null);
    get diagnostics v_deleted = row_count;
    raise notice 'Deleted % batch-linked row(s) from mes.equipment_reservation', v_deleted;
  end if;

  foreach v_table_name in array v_transaction_tables loop
    v_table_regclass := to_regclass(v_table_name);

    if v_table_regclass is null then
      raise notice 'Skipped %, table does not exist', v_table_name;
    else
      execute format('delete from %s where tenant_id = $1', v_table_regclass)
        using v_tenant_id;
      get diagnostics v_deleted = row_count;
      raise notice 'Deleted % row(s) from %', v_deleted, v_table_name;
    end if;
  end loop;

  -- Entity attributes do not have foreign keys to batch/lot parents, so clean
  -- transaction entity attributes explicitly before deleting the parent rows.
  v_table_regclass := to_regclass('public.entity_attr');
  if v_table_regclass is null then
    raise notice 'Skipped public.entity_attr, table does not exist';
  else
    delete from public.entity_attr
    where tenant_id = v_tenant_id
      and entity_type in ('batch', 'lot');
    get diagnostics v_deleted = row_count;
    raise notice 'Deleted % row(s) from public.entity_attr', v_deleted;
  end if;

  v_table_regclass := to_regclass('public.entity_attr_set');
  if v_table_regclass is null then
    raise notice 'Skipped public.entity_attr_set, table does not exist';
  else
    delete from public.entity_attr_set
    where tenant_id = v_tenant_id
      and entity_type in ('batch', 'lot');
    get diagnostics v_deleted = row_count;
    raise notice 'Deleted % row(s) from public.entity_attr_set', v_deleted;
  end if;

  foreach v_table_name in array v_parent_tables loop
    v_table_regclass := to_regclass(v_table_name);

    if v_table_regclass is null then
      raise notice 'Skipped %, table does not exist', v_table_name;
    else
      execute format('delete from %s where tenant_id = $1', v_table_regclass)
        using v_tenant_id;
      get diagnostics v_deleted = row_count;
      raise notice 'Deleted % row(s) from %', v_deleted, v_table_name;
    end if;
  end loop;

  raise notice 'Transaction data delete completed for tenant_id=%', v_tenant_id;
end $$;

commit;
