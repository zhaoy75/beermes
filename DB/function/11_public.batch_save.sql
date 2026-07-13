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
  v_manufacturing_site_id uuid;
  v_next_meta jsonb;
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

  select b.*
    into v_batch
  from public.mes_batches b
  where b.id = p_batch_id
    and b.tenant_id = v_tenant
  for update;

  if not found then
    raise exception 'Batch not found: %', p_batch_id;
  end if;

  v_next_meta := coalesce(p_patch -> 'meta', v_batch.meta, '{}'::jsonb);
  if jsonb_typeof(v_next_meta) <> 'object' then
    raise exception 'meta must be a JSON object';
  end if;

  if p_patch ? 'manufacturing_site_id' then
    begin
      v_manufacturing_site_id := nullif(btrim(coalesce(p_patch ->> 'manufacturing_site_id', '')), '')::uuid;
    exception
      when invalid_text_representation then
        raise exception 'manufacturing_site_id is invalid';
    end;

    if v_manufacturing_site_id is not null
       and v_manufacturing_site_id is distinct from v_batch.manufacturing_site_id
       and not exists (
      select 1
      from public.mst_sites s
      where s.id = v_manufacturing_site_id
        and s.tenant_id = v_tenant
        and s.active = true
    ) then
      raise exception 'manufacturing_site_id must reference an active tenant site';
    end if;

    if v_manufacturing_site_id is null then
      v_next_meta := v_next_meta - 'manufacturing_site_id' - 'source_site_id';
    else
      v_next_meta := v_next_meta || jsonb_build_object(
        'manufacturing_site_id', v_manufacturing_site_id,
        'source_site_id', v_manufacturing_site_id
      );
    end if;
  else
    v_manufacturing_site_id := v_batch.manufacturing_site_id;
  end if;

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
         meta = v_next_meta,
         manufacturing_site_id = v_manufacturing_site_id,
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
comment on function public.batch_save(uuid, jsonb) is '{"version":4}';

create or replace function public.batch_attr_save(
  p_batch_id uuid,
  p_attr_values jsonb default '[]'::jsonb,
  p_delete_attr_ids jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_attr jsonb;
  v_attr_id bigint;
begin
  if p_batch_id is null then
    raise exception 'BAS001: p_batch_id is required';
  end if;
  if p_attr_values is null then
    p_attr_values := '[]'::jsonb;
  end if;
  if p_delete_attr_ids is null then
    p_delete_attr_ids := '[]'::jsonb;
  end if;
  if jsonb_typeof(p_attr_values) <> 'array' then
    raise exception 'BAS002: p_attr_values must be an array';
  end if;
  if jsonb_typeof(p_delete_attr_ids) <> 'array' then
    raise exception 'BAS003: p_delete_attr_ids must be an array';
  end if;

  v_tenant := public._assert_tenant();

  perform 1
  from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.id = p_batch_id
  for update;

  if not found then
    raise exception 'BAS004: batch not found: %', p_batch_id;
  end if;

  delete from public.entity_attr ea
  where ea.tenant_id = v_tenant
    and ea.entity_type = 'batch'
    and ea.entity_id = p_batch_id
    and ea.attr_id in (
      select value::bigint
      from jsonb_array_elements_text(p_delete_attr_ids)
      where nullif(value, '') is not null
    );

  for v_attr in select value from jsonb_array_elements(p_attr_values)
  loop
    v_attr_id := nullif(v_attr ->> 'attr_id', '')::bigint;
    if v_attr_id is null then
      raise exception 'BAS005: attr_id is required';
    end if;

    insert into public.entity_attr (
      tenant_id,
      entity_type,
      entity_id,
      attr_id,
      value_text,
      value_num,
      value_bool,
      value_date,
      value_ts,
      value_json,
      value_ref_type_id,
      uom_id,
      updated_at,
      updated_by
    ) values (
      v_tenant,
      'batch',
      p_batch_id,
      v_attr_id,
      nullif(v_attr ->> 'value_text', ''),
      nullif(v_attr ->> 'value_num', '')::numeric,
      nullif(v_attr ->> 'value_bool', '')::boolean,
      nullif(v_attr ->> 'value_date', '')::date,
      nullif(v_attr ->> 'value_ts', '')::timestamptz,
      case when v_attr ? 'value_json' then v_attr -> 'value_json' else null end,
      nullif(v_attr ->> 'value_ref_type_id', '')::uuid,
      nullif(v_attr ->> 'uom_id', '')::uuid,
      now(),
      auth.uid()
    )
    on conflict (tenant_id, entity_type, entity_id, attr_id)
    do update set
      value_text = excluded.value_text,
      value_num = excluded.value_num,
      value_bool = excluded.value_bool,
      value_date = excluded.value_date,
      value_ts = excluded.value_ts,
      value_json = excluded.value_json,
      value_ref_type_id = excluded.value_ref_type_id,
      uom_id = excluded.uom_id,
      updated_at = now(),
      updated_by = auth.uid();
  end loop;

  return p_batch_id;
end;
$$;
comment on function public.batch_attr_save(uuid, jsonb, jsonb) is '{"version":1}';

revoke execute on function public.batch_attr_save(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.batch_attr_save(uuid, jsonb, jsonb) to authenticated, service_role;
