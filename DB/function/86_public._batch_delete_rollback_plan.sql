create or replace function public._batch_delete_rollback_plan(
  p_batch_id uuid
)
returns jsonb
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_batch public.mes_batches%rowtype;
  v_movement_ref_count int := 0;
  v_related_movement_count int := 0;
  v_lot_ref_count int := 0;
  v_tax_ref_count int := 0;
  v_correction_count int := 0;
  v_mes_history_count int := 0;
  v_count int := 0;
  v_rollback_plan jsonb := '[]'::jsonb;
  v_already_reversed jsonb := '[]'::jsonb;
  v_unsupported_movements jsonb := '[]'::jsonb;
  v_blockers jsonb := '[]'::jsonb;
  v_affected_tax_reports jsonb := '[]'::jsonb;
  v_action text;
  v_plan_body jsonb;
begin
  if p_batch_id is null then
    raise exception 'BAD001: p_batch_id is required';
  end if;

  v_tenant := public._assert_tenant();

  select *
    into v_batch
  from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.id = p_batch_id;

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

  with related_lots as (
    select l.id
    from public.lot l
    where l.tenant_id = v_tenant
      and l.batch_id = p_batch_id
  ),
  related_movement_ids as (
    select ml.movement_id
    from public.inv_movement_lines ml
    where ml.tenant_id = v_tenant
      and ml.batch_id = p_batch_id
    union
    select e.movement_id
    from public.lot_edge e
    join related_lots l
      on l.id = e.from_lot_id
      or l.id = e.to_lot_id
    where e.tenant_id = v_tenant
    union
    select m.id
    from public.inv_movements m
    where m.tenant_id = v_tenant
      and (
        nullif(m.meta ->> 'batch_id', '') = p_batch_id::text
        or nullif(m.meta ->> 'related_batch_id', '') = p_batch_id::text
        or nullif(m.meta ->> 'batch_cancellation_batch_id', '') = p_batch_id::text
      )
  ),
  related_movements as (
    select distinct
      m.id,
      m.doc_no,
      m.status,
      coalesce(m.meta ->> 'movement_intent', '') as movement_intent,
      m.meta,
      m.movement_at,
      m.created_at
    from related_movement_ids r
    join public.inv_movements m
      on m.tenant_id = v_tenant
     and m.id = r.movement_id
  )
  select
    count(*),
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'movement_id', rm.id,
          'doc_no', rm.doc_no,
          'movement_intent', rm.movement_intent,
          'rollback_rpc',
            case rm.movement_intent
              when 'BREW_PRODUCE' then 'product_produce_rollback'
              when 'PACKAGE_FILL' then 'product_filling_rollback'
              else 'product_move_rollback'
            end,
          'order_no',
            case rm.movement_intent
              when 'BREW_PRODUCE' then 30
              when 'PACKAGE_FILL' then 20
              else 10
            end,
          'movement_at', rm.movement_at
        )
        order by
          case rm.movement_intent
            when 'BREW_PRODUCE' then 30
            when 'PACKAGE_FILL' then 20
            else 10
          end,
          rm.movement_at desc nulls last,
          rm.created_at desc nulls last,
          rm.id
      ) filter (
        where rm.status <> 'void'
          and nullif(rm.meta ->> 'reversed_by_movement_id', '') is null
          and rm.movement_intent not in (
            'BREW_PRODUCE_ROLLBACK',
            'PACKAGE_FILL_ROLLBACK',
            'PRODUCT_MOVE_ROLLBACK'
          )
          and rm.movement_intent <> 'PACKAGE_UNPACK'
      ),
      '[]'::jsonb
    ),
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'movement_id', rm.id,
          'doc_no', rm.doc_no,
          'movement_intent', rm.movement_intent,
          'status', rm.status
        )
        order by rm.movement_at desc nulls last, rm.created_at desc nulls last, rm.id
      ) filter (
        where rm.status = 'void'
          or nullif(rm.meta ->> 'reversed_by_movement_id', '') is not null
          or rm.movement_intent in (
            'BREW_PRODUCE_ROLLBACK',
            'PACKAGE_FILL_ROLLBACK',
            'PRODUCT_MOVE_ROLLBACK'
          )
      ),
      '[]'::jsonb
    ),
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'movement_id', rm.id,
          'doc_no', rm.doc_no,
          'movement_intent', rm.movement_intent,
          'reason', 'unsupported_movement_type'
        )
        order by rm.movement_at desc nulls last, rm.created_at desc nulls last, rm.id
      ) filter (
        where rm.status <> 'void'
          and nullif(rm.meta ->> 'reversed_by_movement_id', '') is null
          and rm.movement_intent = 'PACKAGE_UNPACK'
      ),
      '[]'::jsonb
    )
    into
      v_related_movement_count,
      v_rollback_plan,
      v_already_reversed,
      v_unsupported_movements
  from related_movements rm;

  v_blockers := v_unsupported_movements;

  with related_lots as (
    select l.id
    from public.lot l
    where l.tenant_id = v_tenant
      and l.batch_id = p_batch_id
  ),
  related_movement_ids as (
    select ml.movement_id
    from public.inv_movement_lines ml
    where ml.tenant_id = v_tenant
      and ml.batch_id = p_batch_id
    union
    select e.movement_id
    from public.lot_edge e
    join related_lots l
      on l.id = e.from_lot_id
      or l.id = e.to_lot_id
    where e.tenant_id = v_tenant
  ),
  affected as (
    select distinct
      r.id,
      r.tax_year,
      r.tax_month,
      r.status
    from public.tax_report_movement_refs ref
    join related_movement_ids rel
      on rel.movement_id = ref.movement_id
    join public.tax_reports r
      on r.tenant_id = ref.tenant_id
     and r.id = ref.tax_report_id
    where ref.tenant_id = v_tenant
      and r.status in ('submitted', 'approved')
  )
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'tax_report_id', a.id,
        'tax_year', a.tax_year,
        'tax_month', a.tax_month,
        'status', a.status
      )
      order by a.tax_year, a.tax_month, a.id
    ),
    '[]'::jsonb
  )
    into v_affected_tax_reports
  from affected a;

  select count(*)
    into v_tax_ref_count
  from jsonb_array_elements(v_affected_tax_reports);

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

  if v_batch.archived_at is not null then
    v_action := 'already_archived';
    v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
      'reason', 'batch_already_archived',
      'archived_at', v_batch.archived_at
    ));
  elsif v_related_movement_count = 0
        and v_movement_ref_count = 0
        and v_lot_ref_count = 0
        and v_tax_ref_count = 0
        and v_correction_count = 0
        and v_mes_history_count = 0 then
    v_action := 'delete';
  elsif jsonb_array_length(v_rollback_plan) > 0 then
    v_action := 'rollback_and_void';
  else
    v_action := 'archive_only';
  end if;

  v_plan_body := jsonb_build_object(
    'batch_id', p_batch_id,
    'batch_code', v_batch.batch_code,
    'batch_label', v_batch.batch_label,
    'action', v_action,
    'can_execute', jsonb_array_length(v_blockers) = 0,
    'counts', jsonb_build_object(
      'movement_ref_count', v_movement_ref_count,
      'related_movement_count', v_related_movement_count,
      'lot_ref_count', v_lot_ref_count,
      'tax_ref_count', v_tax_ref_count,
      'correction_count', v_correction_count,
      'mes_history_count', v_mes_history_count
    ),
    'rollback_plan', v_rollback_plan,
    'already_reversed_movements', v_already_reversed,
    'unsupported_movements', v_unsupported_movements,
    'affected_tax_reports', v_affected_tax_reports,
    'blockers', v_blockers
  );

  return v_plan_body || jsonb_build_object(
    'plan_hash',
    'md5:' || md5(v_plan_body::text)
  );
end;
$$;
comment on function public._batch_delete_rollback_plan(uuid) is '{"version":1}';
