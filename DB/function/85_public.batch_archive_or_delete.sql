create or replace function public.batch_archive_or_delete(
  p_batch_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_batch public.mes_batches%rowtype;
  v_movement_ref_count int := 0;
  v_lot_ref_count int := 0;
  v_tax_ref_count int := 0;
  v_correction_count int := 0;
  v_mes_history_count int := 0;
  v_count int := 0;
  v_should_archive boolean;
begin
  if p_batch_id is null then
    raise exception 'BAD001: p_batch_id is required';
  end if;

  v_tenant := public._assert_tenant();

  select *
    into v_batch
  from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.id = p_batch_id
  for update;

  if not found then
    raise exception 'BAD002: batch not found';
  end if;

  select count(*)
    into v_movement_ref_count
  from public.inv_movement_lines ml
  where ml.tenant_id = v_tenant
    and ml.batch_id = p_batch_id;

  select count(*)
    into v_lot_ref_count
  from public.lot l
  where l.tenant_id = v_tenant
    and l.batch_id = p_batch_id;

  select count(*)
    into v_tax_ref_count
  from public.tax_report_movement_refs ref
  join public.inv_movement_lines ml
    on ml.tenant_id = ref.tenant_id
   and ml.id = ref.movement_line_id
  join public.tax_reports r
    on r.tenant_id = ref.tenant_id
   and r.id = ref.tax_report_id
  where ref.tenant_id = v_tenant
    and ml.batch_id = p_batch_id
    and r.status in ('submitted', 'approved');

  select count(*)
    into v_correction_count
  from public.tax_batch_corrections c
  where c.tenant_id = v_tenant
    and c.batch_id = p_batch_id
    and c.status <> 'void';

  if to_regclass('mes.batch_step') is not null then
    execute $sql$
      select count(*)
      from mes.batch_step s
      where s.tenant_id = $1
        and s.batch_id = $2
        and (
          s.status::text <> 'open'
          or s.started_at is not null
          or s.ended_at is not null
          or coalesce(s.actual_params, '{}'::jsonb) <> '{}'::jsonb
          or coalesce(s.quality_checks_json, '[]'::jsonb) <> '[]'::jsonb
          or nullif(btrim(coalesce(s.notes, '')), '') is not null
        )
    $sql$
    into v_count
    using v_tenant, p_batch_id;

    v_mes_history_count := v_mes_history_count + coalesce(v_count, 0);
  end if;

  if to_regclass('mes.batch_material_actual') is not null then
    execute $sql$
      select count(*)
      from mes.batch_material_actual a
      where a.tenant_id = $1
        and a.batch_id = $2
    $sql$
    into v_count
    using v_tenant, p_batch_id;

    v_mes_history_count := v_mes_history_count + coalesce(v_count, 0);
  end if;

  if to_regclass('mes.batch_equipment_assignment') is not null then
    execute $sql$
      select count(*)
      from mes.batch_equipment_assignment a
      where a.tenant_id = $1
        and a.batch_id = $2
    $sql$
    into v_count
    using v_tenant, p_batch_id;

    v_mes_history_count := v_mes_history_count + coalesce(v_count, 0);
  end if;

  if to_regclass('mes.equipment_reservation') is not null then
    execute $sql$
      select count(*)
      from mes.equipment_reservation r
      where r.tenant_id = $1
        and r.batch_id = $2
    $sql$
    into v_count
    using v_tenant, p_batch_id;

    v_mes_history_count := v_mes_history_count + coalesce(v_count, 0);
  end if;

  if to_regclass('mes.batch_execution_log') is not null then
    execute $sql$
      select count(*)
      from mes.batch_execution_log l
      where l.tenant_id = $1
        and l.batch_id = $2
    $sql$
    into v_count
    using v_tenant, p_batch_id;

    v_mes_history_count := v_mes_history_count + coalesce(v_count, 0);
  end if;

  if to_regclass('mes.batch_deviation') is not null then
    execute $sql$
      select count(*)
      from mes.batch_deviation d
      where d.tenant_id = $1
        and d.batch_id = $2
    $sql$
    into v_count
    using v_tenant, p_batch_id;

    v_mes_history_count := v_mes_history_count + coalesce(v_count, 0);
  end if;

  v_should_archive := v_movement_ref_count > 0
    or v_lot_ref_count > 0
    or v_tax_ref_count > 0
    or v_correction_count > 0
    or v_mes_history_count > 0;

  if v_should_archive then
    perform public._assert_tenant_admin();
    raise exception 'BAD005: history-bearing batches must be cancelled with batch_delete_rollback_execute';
  end if;

  delete from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.id = p_batch_id;

  begin
    perform audit_internal.record_business_event(jsonb_build_object(
      'tenant_id', v_tenant,
      'tenant_scope', 'tenant',
      'action', 'batch.delete',
      'action_group', 'batch',
      'action_kind', 'delete',
      'severity', 'warning',
      'source_name', 'public.batch_archive_or_delete',
      'status', 'success',
      'target_type', 'mes_batch',
      'target_id', p_batch_id::text,
      'target_label', v_batch.batch_code,
      'business_date', coalesce(v_batch.actual_start::date::text, v_batch.planned_start::date::text),
      'change_summary', jsonb_build_object(
        'reason', p_reason,
        'movement_ref_count', v_movement_ref_count,
        'lot_ref_count', v_lot_ref_count,
        'tax_ref_count', v_tax_ref_count,
        'correction_count', v_correction_count,
        'mes_history_count', v_mes_history_count
      )
    ));
  exception
    when others then null;
  end;

  return jsonb_build_object(
    'action', 'deleted',
    'batch_id', p_batch_id,
    'movement_ref_count', v_movement_ref_count,
    'lot_ref_count', v_lot_ref_count,
    'tax_ref_count', v_tax_ref_count,
    'correction_count', v_correction_count,
    'mes_history_count', v_mes_history_count
  );
end;
$$;
comment on function public.batch_archive_or_delete(uuid, text) is '{"version":4}';
