create or replace function public.batch_save(
  p_batch_id uuid,
  p_patch jsonb
)
returns uuid
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_batch public.mes_batches%rowtype;
begin
  if p_batch_id is null then
    raise exception 'p_batch_id is required';
  end if;
  if p_patch is null then
    raise exception 'p_patch is required';
  end if;
  if p_patch ? 'batch_code' and nullif(btrim(p_patch ->> 'batch_code'), '') is null then
    raise exception 'batch_code is required';
  end if;

  v_tenant := public._assert_tenant();

  update public.mes_batches b
     set batch_code = case
           when p_patch ? 'batch_code' then btrim(p_patch ->> 'batch_code')
           else b.batch_code
         end,
         batch_label = coalesce(p_patch ->> 'batch_label', b.batch_label),
         scale_factor = coalesce(nullif(p_patch ->> 'scale_factor','')::numeric, b.scale_factor),
         planned_start = coalesce(nullif(p_patch ->> 'planned_start','')::date::timestamptz, b.planned_start),
         planned_end = coalesce(nullif(p_patch ->> 'planned_end','')::date::timestamptz, b.planned_end),
         actual_start = coalesce(nullif(p_patch ->> 'actual_start','')::date::timestamptz, b.actual_start),
         actual_end = coalesce(nullif(p_patch ->> 'actual_end','')::date::timestamptz, b.actual_end),
         notes = coalesce(p_patch ->> 'notes', b.notes),
         meta = coalesce(p_patch -> 'meta', b.meta),
         status = coalesce((p_patch ->> 'status')::mes_batch_status, b.status),
         product_name = coalesce(p_patch ->> 'product_name', b.product_name),
         actual_yield = coalesce(nullif(p_patch ->> 'actual_yield','')::numeric, b.actual_yield),
         actual_yield_uom = coalesce(nullif(p_patch ->> 'actual_yield_uom','')::uuid, b.actual_yield_uom)
   where b.id = p_batch_id
     and b.tenant_id = v_tenant
   returning * into v_batch;

  if not found then
    raise exception 'Batch not found: %', p_batch_id;
  end if;

  begin
    perform audit_internal.record_business_event(jsonb_build_object(
      'tenant_id', v_tenant,
      'tenant_scope', 'tenant',
      'action', 'batch.update',
      'action_group', 'batch',
      'action_kind', 'update',
      'severity', 'info',
      'source_name', 'public.batch_save',
      'status', 'success',
      'target_type', 'mes_batch',
      'target_id', p_batch_id::text,
      'target_label', v_batch.batch_code,
      'business_date', coalesce(v_batch.actual_start::date::text, v_batch.planned_start::date::text),
      'change_summary', jsonb_build_object(
        'changed_fields', coalesce(
          (select jsonb_agg(key order by key) from jsonb_object_keys(p_patch) as key),
          '[]'::jsonb
        ),
        'status', v_batch.status::text,
        'batch_code', v_batch.batch_code
      )
    ));
  exception
    when others then null;
  end;

  return p_batch_id;
end;
$$;
comment on function public.batch_save(uuid, jsonb) is '{"version":3}';
