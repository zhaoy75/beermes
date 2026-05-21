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
  v_reason text;
  v_movement_ref_count int := 0;
  v_tax_ref_count int := 0;
  v_correction_count int := 0;
  v_should_archive boolean;
begin
  if p_batch_id is null then
    raise exception 'BAD001: p_batch_id is required';
  end if;

  v_reason := nullif(btrim(coalesce(p_reason, '')), '');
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

  v_should_archive := v_movement_ref_count > 0 or v_tax_ref_count > 0 or v_correction_count > 0;

  if v_should_archive then
    if v_reason is null then
      raise exception 'BAD003: archive reason is required for referenced batches';
    end if;

    update public.mes_batches b
       set archived_at = coalesce(b.archived_at, now()),
           archived_by = coalesce(b.archived_by, auth.uid()),
           archive_reason = v_reason
     where b.tenant_id = v_tenant
       and b.id = p_batch_id;

    return jsonb_build_object(
      'action', 'archived',
      'batch_id', p_batch_id,
      'movement_ref_count', v_movement_ref_count,
      'tax_ref_count', v_tax_ref_count,
      'correction_count', v_correction_count
    );
  end if;

  delete from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.id = p_batch_id;

  return jsonb_build_object(
    'action', 'deleted',
    'batch_id', p_batch_id,
    'movement_ref_count', v_movement_ref_count,
    'tax_ref_count', v_tax_ref_count,
    'correction_count', v_correction_count
  );
end;
$$;
comment on function public.batch_archive_or_delete(uuid, text) is '{"version":1}';
