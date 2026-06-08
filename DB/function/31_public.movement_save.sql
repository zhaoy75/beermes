create or replace function public.movement_save(
  p_movement_id uuid,
  p_doc jsonb
)
returns uuid
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_line jsonb;
begin
  if p_movement_id is null then
    raise exception 'p_movement_id is required';
  end if;

  v_tenant := public._assert_tenant();
  perform public.tax_report_mark_stale_for_movement(p_movement_id);

  update public.inv_movements m
     set doc_no = coalesce(p_doc ->> 'doc_no', m.doc_no),
         doc_type = coalesce((p_doc ->> 'doc_type')::inv_doc_type, m.doc_type),
         status = coalesce(p_doc ->> 'status', m.status),
         movement_at = coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, m.movement_at),
         src_site_id = coalesce(nullif(p_doc ->> 'src_site_id', '')::uuid, m.src_site_id),
         dest_site_id = coalesce(nullif(p_doc ->> 'dest_site_id', '')::uuid, m.dest_site_id),
         external_ref = coalesce(p_doc ->> 'external_ref', m.external_ref),
         reason = coalesce(p_doc ->> 'reason', m.reason),
         meta = coalesce(p_doc -> 'meta', m.meta),
         notes = coalesce(p_doc ->> 'notes', m.notes)
   where m.id = p_movement_id
     and m.tenant_id = v_tenant;

  if not found then
    raise exception 'Movement not found: %', p_movement_id;
  end if;

  if p_doc ? 'lines' then
    if jsonb_typeof(p_doc -> 'lines') <> 'array' then
      raise exception 'p_doc.lines must be a JSON array';
    end if;

    delete from public.inv_movement_lines l
    where l.tenant_id = v_tenant
      and l.movement_id = p_movement_id;

    for v_line in select value from jsonb_array_elements(p_doc -> 'lines')
    loop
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
comment on function public.movement_save(uuid, jsonb) is '{"version":2}';
