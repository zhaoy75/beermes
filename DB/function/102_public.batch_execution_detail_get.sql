create or replace function public.batch_execution_detail_get(
  p_batch_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_result jsonb;
begin
  if p_batch_id is null then
    raise exception 'BEDG001: p_batch_id is required';
  end if;

  v_tenant := public._assert_tenant_admin();

  select jsonb_build_object(
    'batch', to_jsonb(b),
    'steps', coalesce((
      select jsonb_agg(
        to_jsonb(s)
        || jsonb_build_object(
          'material_plan_count', (
            select count(*)
            from mes.batch_material_plan p
            where p.tenant_id = v_tenant
              and p.batch_step_id = s.id
          ),
          'material_actual_count', (
            select count(*)
            from mes.batch_material_actual a
            where a.tenant_id = v_tenant
              and a.batch_step_id = s.id
          ),
          'equipment_assignment_count', (
            select count(*)
            from mes.batch_equipment_assignment e
            where e.tenant_id = v_tenant
              and e.batch_step_id = s.id
              and e.status::text <> 'cancelled'
          ),
          'open_deviation_count', (
            select count(*)
            from mes.batch_deviation d
            where d.tenant_id = v_tenant
              and d.batch_step_id = s.id
              and d.status::text = 'open'
          )
        )
        order by s.step_no
      )
      from mes.batch_step s
      where s.tenant_id = v_tenant
        and s.batch_id = b.id
    ), '[]'::jsonb),
    'relations', coalesce((
      select jsonb_agg(to_jsonb(r))
      from public.mes_batch_relation r
      where r.tenant_id = v_tenant
        and (r.src_batch_id = b.id or r.dst_batch_id = b.id)
    ), '[]'::jsonb),
    'inventory_movements', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', m.id,
          'doc_no', m.doc_no,
          'doc_type', m.doc_type,
          'status', m.status,
          'movement_at', m.movement_at,
          'source', m.meta ->> 'source',
          'batch_step_id', m.meta ->> 'batch_step_id'
        )
        order by m.movement_at desc, m.id desc
      )
      from public.inv_movements m
      where m.tenant_id = v_tenant
        and m.status = 'posted'
        and (
          m.meta ->> 'batch_id' = b.id::text
          or exists (
            select 1
            from mes.batch_step s
            where s.tenant_id = v_tenant
              and s.batch_id = b.id
              and m.meta ->> 'batch_step_id' = s.id::text
          )
        )
    ), '[]'::jsonb),
    'execution_summary', jsonb_build_object(
      'step_count', (
        select count(*)
        from mes.batch_step s
        where s.tenant_id = v_tenant
          and s.batch_id = b.id
      ),
      'completed_step_count', (
        select count(*)
        from mes.batch_step s
        where s.tenant_id = v_tenant
          and s.batch_id = b.id
          and s.status::text in ('completed', 'skipped')
      ),
      'current_step', (
        select to_jsonb(s)
        from mes.batch_step s
        where s.tenant_id = v_tenant
          and s.batch_id = b.id
          and s.status::text in ('ready', 'in_progress', 'hold')
        order by s.step_no
        limit 1
      ),
      'open_deviation_count', (
        select count(*)
        from mes.batch_deviation d
        where d.tenant_id = v_tenant
          and d.batch_id = b.id
          and d.status::text = 'open'
      ),
      'equipment_assignment_count', (
        select count(*)
        from mes.batch_equipment_assignment e
        where e.tenant_id = v_tenant
          and e.batch_id = b.id
          and e.status::text <> 'cancelled'
      ),
      'material_actual_count', (
        select count(*)
        from mes.batch_material_actual a
        where a.tenant_id = v_tenant
          and a.batch_id = b.id
      ),
      'inventory_movement_count', (
        select count(*)
        from public.inv_movements m
        where m.tenant_id = v_tenant
          and m.status = 'posted'
          and (
            m.meta ->> 'batch_id' = b.id::text
            or exists (
              select 1
              from mes.batch_step s
              where s.tenant_id = v_tenant
                and s.batch_id = b.id
                and m.meta ->> 'batch_step_id' = s.id::text
            )
          )
      )
    )
  )
    into v_result
  from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.id = p_batch_id;

  if v_result is null then
    raise exception 'BEDG002: batch not found';
  end if;

  return v_result;
end;
$$;
revoke execute on function public.batch_execution_detail_get(uuid) from public, anon;
grant execute on function public.batch_execution_detail_get(uuid) to authenticated, service_role;
comment on function public.batch_execution_detail_get(uuid) is '{"version":2}';
