create or replace function public.create_batch_from_recipe_release(
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_doc jsonb;
  v_recipe_id uuid;
  v_batch_code text;
  v_planned_start timestamptz;
  v_process_version integer;
  v_notes text;
  v_allow_draft boolean;
  v_scale_factor numeric := 1;
  v_manufacturing_site_id uuid;
  v_selected_version_id uuid;
  v_selected_version_no integer;
  v_selected_version_status text;
  v_batch_id uuid;
  v_first_step_id uuid;
begin
  v_tenant := public._assert_tenant();
  v_doc := coalesce(p_doc, '{}'::jsonb);

  if jsonb_typeof(v_doc) <> 'object' then
    raise exception 'CBFR001: p_doc must be a JSON object';
  end if;

  v_recipe_id := nullif(btrim(coalesce(v_doc ->> 'recipe_id', '')), '')::uuid;
  v_batch_code := nullif(btrim(coalesce(v_doc ->> 'batch_code', '')), '');
  v_planned_start := case
    when nullif(btrim(coalesce(v_doc ->> 'planned_start', '')), '') is null then null
    else (v_doc ->> 'planned_start')::timestamptz
  end;
  v_process_version := case
    when nullif(btrim(coalesce(v_doc ->> 'process_version', '')), '') is null then null
    else (v_doc ->> 'process_version')::integer
  end;
  v_notes := nullif(v_doc ->> 'notes', '');
  v_allow_draft := coalesce((v_doc ->> 'allow_draft')::boolean, false);
  v_scale_factor := coalesce(nullif(btrim(coalesce(v_doc ->> 'scale_factor', '')), '')::numeric, 1);
  begin
    v_manufacturing_site_id := nullif(btrim(coalesce(
      v_doc ->> 'manufacturing_site_id',
      v_doc ->> 'source_site_id',
      ''
    )), '')::uuid;
  exception
    when invalid_text_representation then
      raise exception 'CBFR007: manufacturing_site_id is invalid';
  end;

  if v_allow_draft then
    perform public._assert_tenant_admin();
  end if;

  if v_recipe_id is null then
    raise exception 'CBFR002: recipe_id is required';
  end if;

  if v_batch_code is null then
    raise exception 'CBFR003: batch_code is required';
  end if;

  if v_scale_factor <= 0 then
    raise exception 'CBFR006: scale_factor must be greater than 0';
  end if;

  if v_manufacturing_site_id is not null and not exists (
    select 1
    from public.mst_sites s
    where s.id = v_manufacturing_site_id
      and s.tenant_id = v_tenant
      and s.active = true
  ) then
    raise exception 'CBFR008: manufacturing_site_id must reference an active tenant site';
  end if;

  select rv.id, rv.version_no, rv.status::text
    into v_selected_version_id, v_selected_version_no, v_selected_version_status
  from mes.mst_recipe r
  join mes.mst_recipe_version rv
    on rv.tenant_id = r.tenant_id
   and rv.recipe_id = r.id
  where r.tenant_id = v_tenant
    and r.id = v_recipe_id
    and (
      (v_process_version is not null and rv.version_no = v_process_version)
      or (v_process_version is null and rv.id = r.current_version_id)
      or (
        v_process_version is null
        and r.current_version_id is null
        and rv.id = (
          select rv2.id
          from mes.mst_recipe_version rv2
          where rv2.tenant_id = r.tenant_id
            and rv2.recipe_id = r.id
          order by
            case when rv2.status = 'approved' then 0 else 1 end,
            rv2.version_no desc
          limit 1
        )
      )
    )
  order by rv.version_no desc
  limit 1
  for share of r, rv;

  if v_selected_version_id is null then
    raise exception 'CBFR004: recipe version not found';
  end if;

  if not v_allow_draft and v_selected_version_status <> 'approved' then
    raise exception 'CBFR005: selected recipe version must be approved';
  end if;

  v_batch_id := public.create_batch_from_recipe(
    v_tenant,
    v_recipe_id::text,
    v_batch_code,
    v_planned_start,
    v_selected_version_no,
    v_notes
  );

  if v_scale_factor is distinct from 1 then
    update public.mes_batches b
       set scale_factor = v_scale_factor,
           released_reference_json = coalesce(b.released_reference_json, '{}'::jsonb)
             || jsonb_build_object('scale_factor', v_scale_factor)
     where b.tenant_id = v_tenant
       and b.id = v_batch_id;

    update mes.batch_material_plan p
       set planned_qty = p.planned_qty * v_scale_factor,
           requirement_json = coalesce(p.requirement_json, '{}'::jsonb)
             || jsonb_build_object(
               'scale_factor', v_scale_factor,
               'recipe_qty', p.planned_qty,
               'scaled_qty', p.planned_qty * v_scale_factor
             ),
           snapshot_json = coalesce(p.snapshot_json, '{}'::jsonb)
             || jsonb_build_object(
               'scale_factor', v_scale_factor,
               'recipe_qty', p.planned_qty,
               'scaled_qty', p.planned_qty * v_scale_factor
             )
     where p.tenant_id = v_tenant
       and p.batch_id = v_batch_id;
  else
    update public.mes_batches b
       set scale_factor = v_scale_factor
     where b.tenant_id = v_tenant
       and b.id = v_batch_id;
  end if;

  update public.mes_batches b
     set manufacturing_site_id = v_manufacturing_site_id,
         meta = case
           when v_manufacturing_site_id is null then coalesce(b.meta, '{}'::jsonb)
           else coalesce(b.meta, '{}'::jsonb) || jsonb_build_object(
             'manufacturing_site_id', v_manufacturing_site_id,
             'source_site_id', v_manufacturing_site_id
           )
         end
   where b.tenant_id = v_tenant
     and b.id = v_batch_id;

  select s.id
    into v_first_step_id
  from mes.batch_step s
  where s.tenant_id = v_tenant
    and s.batch_id = v_batch_id
  order by s.step_no
  limit 1;

  if v_first_step_id is not null then
    update mes.batch_step s
       set status = 'ready',
           updated_by = auth.uid(),
           updated_at = now()
     where s.tenant_id = v_tenant
       and s.id = v_first_step_id
       and s.status = 'open';

    update public.mes_batches b
       set status = 'ready'
     where b.tenant_id = v_tenant
       and b.id = v_batch_id
       and b.status = 'planned';
  end if;

  return jsonb_build_object(
    'batch_id', v_batch_id,
    'recipe_id', v_recipe_id,
    'recipe_version_id', v_selected_version_id,
    'first_step_id', v_first_step_id
  );
end;
$$;
revoke execute on function public.create_batch_from_recipe_release(jsonb) from public, anon;
grant execute on function public.create_batch_from_recipe_release(jsonb) to authenticated, service_role;
comment on function public.create_batch_from_recipe_release(jsonb) is '{"version":6}';
