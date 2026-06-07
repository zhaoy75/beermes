create or replace function public.batch_create(p_doc jsonb)
returns uuid
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_batch_id uuid;
begin
  if p_doc is null then
    raise exception 'p_doc is required';
  end if;

  v_tenant := public._assert_tenant();

  insert into public.mes_batches (
    tenant_id, batch_code, batch_label, recipe_id, scale_factor,
    recipe_json, planned_start, planned_end, actual_start, actual_end, notes, meta,
    status, product_name, actual_yield, actual_yield_uom
  ) values (
    v_tenant,
    p_doc ->> 'batch_code',
    p_doc ->> 'batch_label',
    nullif(p_doc ->> 'recipe_id', '')::uuid,
    nullif(p_doc ->> 'scale_factor', '')::numeric,
    coalesce(p_doc -> 'recipe_json', 'null'::jsonb),
    nullif(p_doc ->> 'planned_start', '')::date::timestamptz,
    nullif(p_doc ->> 'planned_end', '')::date::timestamptz,
    nullif(p_doc ->> 'actual_start', '')::date::timestamptz,
    nullif(p_doc ->> 'actual_end', '')::date::timestamptz,
    p_doc ->> 'notes',
    coalesce(p_doc -> 'meta', '{}'::jsonb),
    coalesce((p_doc ->> 'status')::mes_batch_status, 'planned'::mes_batch_status),
    p_doc ->> 'product_name',
    nullif(p_doc ->> 'actual_yield', '')::numeric,
    nullif(p_doc ->> 'actual_yield_uom', '')::uuid
  ) returning id into v_batch_id;

  begin
    perform audit_internal.record_business_event(jsonb_build_object(
      'tenant_id', v_tenant,
      'tenant_scope', 'tenant',
      'action', 'batch.create',
      'action_group', 'batch',
      'action_kind', 'create',
      'severity', 'info',
      'source_name', 'public.batch_create',
      'status', 'success',
      'target_type', 'mes_batch',
      'target_id', v_batch_id::text,
      'target_label', p_doc ->> 'batch_code',
      'business_date', coalesce(nullif(p_doc ->> 'planned_start', ''), nullif(p_doc ->> 'actual_start', '')),
      'change_summary', jsonb_build_object(
        'batch_code', p_doc ->> 'batch_code',
        'batch_label', p_doc ->> 'batch_label',
        'status', coalesce(p_doc ->> 'status', 'planned'),
        'product_name', p_doc ->> 'product_name'
      )
    ));
  exception
    when others then null;
  end;

  return v_batch_id;
end;
$$;
comment on function public.batch_create(jsonb) is '{"version":2}';
