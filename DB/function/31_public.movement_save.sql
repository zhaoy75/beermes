create or replace function public.movement_save(
  p_movement_id uuid,
  p_doc jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_current_status text;
  v_next_status text;
  v_line jsonb;
begin
  if p_movement_id is null then
    raise exception 'p_movement_id is required';
  end if;
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'MS001: p_doc object is required';
  end if;

  v_tenant := public._assert_tenant();

  select m.status
    into v_current_status
  from public.inv_movements m
  where m.id = p_movement_id
    and m.tenant_id = v_tenant
  for update;

  if not found then
    raise exception 'Movement not found: %', p_movement_id;
  end if;

  if v_current_status <> 'open' then
    raise exception 'MS003: only open movements can be changed by movement_save';
  end if;

  v_next_status := coalesce(nullif(p_doc ->> 'status', ''), v_current_status);
  if v_next_status <> 'open' then
    raise exception 'MS004: movement_save cannot post or void movements';
  end if;

  if nullif(p_doc -> 'meta' ->> 'lot_id', '') is not null
     or nullif(p_doc -> 'meta' ->> 'src_lot_id', '') is not null
     or nullif(p_doc -> 'meta' ->> 'source_lot_id', '') is not null
     or nullif(p_doc -> 'meta' ->> 'from_lot_id', '') is not null
     or nullif(p_doc -> 'meta' ->> 'to_lot_id', '') is not null then
    raise exception 'MS005: movement_save cannot mutate lot-specific movements';
  end if;

  perform public.tax_report_mark_stale_for_movement(p_movement_id);

  update public.inv_movements m
     set doc_no = coalesce(p_doc ->> 'doc_no', m.doc_no),
         doc_type = coalesce((p_doc ->> 'doc_type')::inv_doc_type, m.doc_type),
         status = v_next_status,
         movement_at = coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, m.movement_at),
         src_site_id = coalesce(nullif(p_doc ->> 'src_site_id', '')::uuid, m.src_site_id),
         dest_site_id = coalesce(nullif(p_doc ->> 'dest_site_id', '')::uuid, m.dest_site_id),
         address = case when p_doc ? 'address' then p_doc -> 'address' else m.address end,
         contact = case when p_doc ? 'contact' then p_doc -> 'contact' else m.contact end,
         external_ref = coalesce(p_doc ->> 'external_ref', m.external_ref),
         reason = coalesce(p_doc ->> 'reason', m.reason),
         meta = coalesce(p_doc -> 'meta', m.meta),
         notes = coalesce(p_doc ->> 'notes', m.notes)
   where m.id = p_movement_id
     and m.tenant_id = v_tenant;

  if p_doc ? 'lines' then
    if jsonb_typeof(p_doc -> 'lines') <> 'array' then
      raise exception 'p_doc.lines must be a JSON array';
    end if;

    delete from public.inv_movement_lines l
    where l.tenant_id = v_tenant
      and l.movement_id = p_movement_id;

    for v_line in select value from jsonb_array_elements(p_doc -> 'lines')
    loop
      if nullif(v_line ->> 'lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'src_lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'source_lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'from_lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'to_lot_id', '') is not null then
        raise exception 'MS006: movement_save cannot save lot-specific movement lines';
      end if;

      insert into public.inv_movement_lines (
        tenant_id, movement_id, line_no,
        material_id, package_id, batch_id, lot_id,
        qty, unit, tax_rate, uom_id, notes, meta
      ) values (
        v_tenant,
        p_movement_id,
        coalesce((v_line ->> 'line_no')::int, 0),
        nullif(v_line ->> 'material_id', '')::uuid,
        nullif(v_line ->> 'package_id', '')::uuid,
        nullif(v_line ->> 'batch_id', '')::uuid,
        nullif(v_line ->> 'lot_id', '')::uuid,
        coalesce((v_line ->> 'qty')::numeric, 0),
        nullif(btrim(coalesce(v_line ->> 'unit', '')), '')::numeric,
        nullif(btrim(coalesce(v_line ->> 'tax_rate', v_line -> 'meta' ->> 'tax_rate', '')), '')::numeric,
        (v_line ->> 'uom_id')::uuid,
        v_line ->> 'notes',
        coalesce(v_line -> 'meta', '{}'::jsonb)
      );
    end loop;
  end if;

  return p_movement_id;
end;
$$;
comment on function public.movement_save(uuid, jsonb) is '{"version":3}';

create or replace function public.movement_create(p_doc jsonb)
returns uuid
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_movement_id uuid;
  v_status text;
  v_line jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'p_doc object is required';
  end if;

  v_tenant := public._assert_tenant();
  v_status := coalesce(nullif(p_doc ->> 'status', ''), 'open');

  if v_status <> 'open' then
    raise exception 'MC001: movement_create can only create open movements';
  end if;

  if nullif(p_doc -> 'meta' ->> 'lot_id', '') is not null
     or nullif(p_doc -> 'meta' ->> 'src_lot_id', '') is not null
     or nullif(p_doc -> 'meta' ->> 'source_lot_id', '') is not null
     or nullif(p_doc -> 'meta' ->> 'from_lot_id', '') is not null
     or nullif(p_doc -> 'meta' ->> 'to_lot_id', '') is not null then
    raise exception 'MC002: movement_create cannot create lot-specific movements';
  end if;

  insert into public.inv_movements (
    tenant_id,
    doc_no,
    doc_type,
    status,
    movement_at,
    src_site_id,
    dest_site_id,
    address,
    contact,
    external_ref,
    reason,
    meta,
    notes,
    created_by
  ) values (
    v_tenant,
    nullif(p_doc ->> 'doc_no', ''),
    (p_doc ->> 'doc_type')::public.inv_doc_type,
    v_status,
    coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, now()),
    nullif(p_doc ->> 'src_site_id', '')::uuid,
    nullif(p_doc ->> 'dest_site_id', '')::uuid,
    case when p_doc ? 'address' then p_doc -> 'address' else null end,
    case when p_doc ? 'contact' then p_doc -> 'contact' else null end,
    nullif(p_doc ->> 'external_ref', ''),
    nullif(p_doc ->> 'reason', ''),
    coalesce(p_doc -> 'meta', '{}'::jsonb),
    nullif(p_doc ->> 'notes', ''),
    auth.uid()
  )
  returning id into v_movement_id;

  if p_doc ? 'lines' then
    if jsonb_typeof(p_doc -> 'lines') <> 'array' then
      raise exception 'p_doc.lines must be a JSON array';
    end if;

    for v_line in select value from jsonb_array_elements(p_doc -> 'lines')
    loop
      if nullif(v_line ->> 'lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'src_lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'source_lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'from_lot_id', '') is not null
         or nullif(v_line -> 'meta' ->> 'to_lot_id', '') is not null then
        raise exception 'MC003: movement_create cannot create lot-specific movement lines';
      end if;

      insert into public.inv_movement_lines (
        tenant_id, movement_id, line_no,
        material_id, package_id, batch_id, lot_id,
        qty, unit, tax_rate, uom_id, notes, meta
      ) values (
        v_tenant,
        v_movement_id,
        coalesce((v_line ->> 'line_no')::int, 0),
        nullif(v_line ->> 'material_id', '')::uuid,
        nullif(v_line ->> 'package_id', '')::uuid,
        nullif(v_line ->> 'batch_id', '')::uuid,
        nullif(v_line ->> 'lot_id', '')::uuid,
        coalesce((v_line ->> 'qty')::numeric, 0),
        nullif(btrim(coalesce(v_line ->> 'unit', '')), '')::numeric,
        nullif(btrim(coalesce(v_line ->> 'tax_rate', v_line -> 'meta' ->> 'tax_rate', '')), '')::numeric,
        (v_line ->> 'uom_id')::uuid,
        v_line ->> 'notes',
        coalesce(v_line -> 'meta', '{}'::jsonb)
      );
    end loop;
  end if;

  return v_movement_id;
end;
$$;
comment on function public.movement_create(jsonb) is '{"version":2}';

create or replace function public.movement_delete(p_movement_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_current_status text;
begin
  if p_movement_id is null then
    raise exception 'p_movement_id is required';
  end if;

  v_tenant := public._assert_tenant();

  select m.status
    into v_current_status
  from public.inv_movements m
  where m.id = p_movement_id
    and m.tenant_id = v_tenant
  for update;

  if not found then
    raise exception 'Movement not found: %', p_movement_id;
  end if;

  if v_current_status <> 'open' then
    raise exception 'MD001: only open movements can be deleted by movement_delete';
  end if;

  perform public.tax_report_mark_stale_for_movement(p_movement_id);

  delete from public.inv_movements m
  where m.id = p_movement_id
    and m.tenant_id = v_tenant;

  return p_movement_id;
end;
$$;
comment on function public.movement_delete(uuid) is '{"version":2}';

revoke execute on function public.movement_save(uuid, jsonb) from public, anon;
revoke execute on function public.movement_create(jsonb) from public, anon;
revoke execute on function public.movement_delete(uuid) from public, anon;
grant execute on function public.movement_save(uuid, jsonb) to authenticated, service_role;
grant execute on function public.movement_create(jsonb) to authenticated, service_role;
grant execute on function public.movement_delete(uuid) to authenticated, service_role;
