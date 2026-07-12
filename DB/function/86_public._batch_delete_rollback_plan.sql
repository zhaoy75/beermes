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
  v_allocation_count int := 0;
  v_active_allocation_count int := 0;
  v_active_allocation_ids jsonb := '[]'::jsonb;
  v_count int := 0;
  v_rollback_plan jsonb := '[]'::jsonb;
  v_already_reversed jsonb := '[]'::jsonb;
  v_preserved_movements jsonb := '[]'::jsonb;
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

  with recursive related_lots as (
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
    select line.movement_id
    from public.inv_movement_lines line
    join related_lots l
      on line.meta ->> 'src_lot_id' = l.id::text
      or line.meta ->> 'source_lot_id' = l.id::text
      or line.meta ->> 'lot_id' = l.id::text
    where line.tenant_id = v_tenant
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
      m.doc_type,
      m.status,
      case
        when m.doc_type::text = 'production_receipt'
          and m.meta ->> 'source' = 'batch_step_intermediate_receipt'
          then 'BATCH_STEP_INTERMEDIATE_OUTPUT'
        else coalesce(m.meta ->> 'movement_intent', '')
      end as movement_intent,
      m.meta,
      m.movement_at,
      m.created_at
    from related_movement_ids r
    join public.inv_movements m
      on m.tenant_id = v_tenant
     and m.id = r.movement_id
  ),
  supported_product_move_intents as (
    select unnest(array[
      'INTERNAL_TRANSFER',
      'SHIP_DOMESTIC',
      'SHIP_EXPORT',
      'RETURN_FROM_CUSTOMER',
      'LOSS',
      'DISPOSE'
    ]) as movement_intent
  ),
  preserved_movement_candidates as (
    select rm.*
    from related_movements rm
    where rm.status <> 'void'
      and nullif(rm.meta ->> 'reversed_by_movement_id', '') is null
      and rm.doc_type::text = 'production_issue'
      and rm.meta ->> 'source' = 'batch_step_backflush'
  ),
  rollback_candidates as (
    select
      rm.*,
      case rm.movement_intent
        when 'BREW_PRODUCE' then 'product_produce_rollback'
        when 'PACKAGE_FILL' then 'product_filling_rollback'
        when 'BATCH_STEP_INTERMEDIATE_OUTPUT' then 'batch_step_inventory_outputs_rollback'
        else 'product_move_rollback'
      end as rollback_rpc,
      case rm.movement_intent
        when 'BREW_PRODUCE' then 30
        when 'PACKAGE_FILL' then 20
        when 'BATCH_STEP_INTERMEDIATE_OUTPUT' then 30
        else 10
      end as order_no
    from related_movements rm
    where rm.status <> 'void'
      and nullif(rm.meta ->> 'reversed_by_movement_id', '') is null
      and rm.movement_intent not in (
        'BREW_PRODUCE_ROLLBACK',
        'PACKAGE_FILL_ROLLBACK',
        'PRODUCT_MOVE_ROLLBACK',
        'BATCH_STEP_INTERMEDIATE_OUTPUT_ROLLBACK'
      )
      and rm.movement_intent <> 'PACKAGE_UNPACK'
      and not (
        rm.doc_type::text = 'production_issue'
        and rm.meta ->> 'source' = 'batch_step_backflush'
      )
      and (
        (
          rm.movement_intent = 'BREW_PRODUCE'
          and exists (
            select 1
            from public.lot_edge e
            where e.tenant_id = v_tenant
              and e.movement_id = rm.id
              and e.edge_type = 'PRODUCE'::public.lot_edge_type
              and e.from_lot_id is null
              and e.to_lot_id is not null
          )
        )
        or (
          rm.movement_intent = 'PACKAGE_FILL'
          and exists (
            select 1
            from public.lot_edge e
            where e.tenant_id = v_tenant
              and e.movement_id = rm.id
              and e.edge_type = 'SPLIT'::public.lot_edge_type
              and e.from_lot_id is not null
              and e.to_lot_id is not null
          )
        )
        or (
          rm.movement_intent = 'BATCH_STEP_INTERMEDIATE_OUTPUT'
          and exists (
            select 1
            from public.lot_edge e
            where e.tenant_id = v_tenant
              and e.movement_id = rm.id
              and e.edge_type = 'PRODUCE'::public.lot_edge_type
              and e.from_lot_id is null
              and e.to_lot_id is not null
          )
        )
        or (
          rm.movement_intent in (
            select movement_intent
            from supported_product_move_intents
          )
          and exists (
            select 1
            from public.lot_edge e
            where e.tenant_id = v_tenant
              and e.movement_id = rm.id
              and e.from_lot_id is not null
              and e.edge_type in (
                'MOVE'::public.lot_edge_type,
                'CONSUME'::public.lot_edge_type,
                'SPLIT'::public.lot_edge_type,
                'MERGE'::public.lot_edge_type
              )
          )
        )
      )
  ),
  candidate_edges as (
    select distinct
      producer.movement_id as upstream_movement_id,
      consumer.movement_id as downstream_movement_id
    from public.lot_edge producer
    join public.lot_edge consumer
      on consumer.tenant_id = producer.tenant_id
     and consumer.from_lot_id = producer.to_lot_id
    join rollback_candidates upstream
      on upstream.id = producer.movement_id
    join rollback_candidates downstream
      on downstream.id = consumer.movement_id
    where producer.tenant_id = v_tenant
      and producer.to_lot_id is not null
      and consumer.movement_id <> producer.movement_id
    union
    select distinct
      producer.movement_id as upstream_movement_id,
      line.movement_id as downstream_movement_id
    from public.lot_edge producer
    join public.inv_movement_lines line
      on line.tenant_id = producer.tenant_id
     and line.movement_id <> producer.movement_id
     and (
       line.meta ->> 'src_lot_id' = producer.to_lot_id::text
       or line.meta ->> 'source_lot_id' = producer.to_lot_id::text
       or line.meta ->> 'lot_id' = producer.to_lot_id::text
     )
    join rollback_candidates upstream
      on upstream.id = producer.movement_id
    join rollback_candidates downstream
      on downstream.id = line.movement_id
    where producer.tenant_id = v_tenant
      and producer.to_lot_id is not null
  ),
  dependency_walk as (
    select c.id as movement_id, 0 as depth, array[c.id] as path
    from rollback_candidates c
    union all
    select e.upstream_movement_id, w.depth + 1, w.path || e.upstream_movement_id
    from dependency_walk w
    join candidate_edges e
      on e.downstream_movement_id = w.movement_id
    where w.depth < 100
      and not e.upstream_movement_id = any(w.path)
  ),
  candidate_order as (
    select movement_id, max(depth) as dependency_depth
    from dependency_walk
    group by movement_id
  )
  select
    count(distinct rm.id),
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'movement_id', rm.id,
          'doc_no', rm.doc_no,
          'doc_type', rm.doc_type::text,
          'movement_intent', rm.movement_intent,
          'rollback_rpc', rc.rollback_rpc,
          'order_no', rc.order_no,
          'dependency_depth', coalesce(co.dependency_depth, 0),
          'movement_at', rm.movement_at
        )
        order by
          coalesce(co.dependency_depth, 0),
          rc.order_no,
          rm.movement_at desc nulls last,
          rm.created_at desc nulls last,
          rm.id
      ) filter (
        where rc.id is not null
      ),
      '[]'::jsonb
    ),
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'movement_id', rm.id,
          'doc_no', rm.doc_no,
          'doc_type', rm.doc_type::text,
          'movement_intent', rm.movement_intent,
          'preserve_reason', 'posted_backflush_material_issue',
          'movement_at', rm.movement_at
        )
        order by rm.movement_at desc nulls last, rm.created_at desc nulls last, rm.id
      ) filter (
        where pm.id is not null
      ),
      '[]'::jsonb
    ),
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'movement_id', rm.id,
          'doc_no', rm.doc_no,
          'doc_type', rm.doc_type::text,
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
            'PRODUCT_MOVE_ROLLBACK',
            'BATCH_STEP_INTERMEDIATE_OUTPUT_ROLLBACK'
          )
      ),
      '[]'::jsonb
    ),
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'movement_id', rm.id,
          'doc_no', rm.doc_no,
          'doc_type', rm.doc_type::text,
          'movement_intent', rm.movement_intent,
          'reason', case
            when rm.movement_intent = 'PACKAGE_UNPACK' then 'unsupported_movement_type'
            when rm.movement_intent = 'BREW_PRODUCE' then 'missing_produce_lot_edge'
            when rm.movement_intent = 'PACKAGE_FILL' then 'missing_filling_lot_edge'
            when rm.doc_type::text = 'production_receipt'
              and rm.meta ->> 'source' = 'batch_step_intermediate_receipt'
              then 'missing_intermediate_output_lot_edge'
            when rm.movement_intent in (
              select movement_intent
              from supported_product_move_intents
            ) then 'missing_product_move_lot_edge'
            else 'unsupported_movement_type'
          end
        )
        order by rm.movement_at desc nulls last, rm.created_at desc nulls last, rm.id
      ) filter (
        where rm.status <> 'void'
          and nullif(rm.meta ->> 'reversed_by_movement_id', '') is null
          and rm.movement_intent not in (
            'BREW_PRODUCE_ROLLBACK',
            'PACKAGE_FILL_ROLLBACK',
            'PRODUCT_MOVE_ROLLBACK',
            'BATCH_STEP_INTERMEDIATE_OUTPUT_ROLLBACK'
          )
          and pm.id is null
          and rc.id is null
      ),
      '[]'::jsonb
    )
    into
      v_related_movement_count,
      v_rollback_plan,
      v_preserved_movements,
      v_already_reversed,
      v_unsupported_movements
  from related_movements rm
  left join rollback_candidates rc
    on rc.id = rm.id
  left join preserved_movement_candidates pm
    on pm.id = rm.id
  left join candidate_order co
    on co.movement_id = rm.id;

  v_blockers := v_unsupported_movements;

  with rollback_movement_ids as (
    select distinct (item.value ->> 'movement_id')::uuid as movement_id
    from jsonb_array_elements(v_rollback_plan) item(value)
    where nullif(item.value ->> 'movement_id', '') is not null
  ),
  affected as (
    select distinct
      r.id,
      r.tax_year,
      r.tax_month,
      r.status
    from public.tax_report_movement_refs ref
    join rollback_movement_ids rel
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

  if to_regclass('mes.equipment_material_allocation') is not null then
    execute $sql$
      select
        count(*)::int,
        count(*) filter (
          where status = 'active'
            and (expires_at is null or expires_at > now())
        )::int,
        coalesce(
          jsonb_agg(id order by created_at) filter (
            where status = 'active'
              and (expires_at is null or expires_at > now())
          ),
          '[]'::jsonb
        )
      from mes.equipment_material_allocation allocation
      where allocation.tenant_id = $1
        and (
          allocation.target_batch_id = $2
          or exists (
            select 1
            from public.lot source_lot
            where source_lot.tenant_id = allocation.tenant_id
              and source_lot.id = allocation.source_lot_id
              and source_lot.batch_id = $2
          )
        )
    $sql$
    into v_allocation_count, v_active_allocation_count, v_active_allocation_ids
    using v_tenant, p_batch_id;

    v_mes_history_count := v_mes_history_count + coalesce(v_allocation_count, 0);
    if v_active_allocation_count > 0 then
      v_blockers := v_blockers || jsonb_build_array(jsonb_build_object(
        'reason', 'active_equipment_material_allocations',
        'count', v_active_allocation_count,
        'allocation_ids', v_active_allocation_ids
      ));
    end if;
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
      'preserved_movement_count', jsonb_array_length(v_preserved_movements),
      'lot_ref_count', v_lot_ref_count,
      'tax_ref_count', v_tax_ref_count,
      'correction_count', v_correction_count,
      'mes_history_count', v_mes_history_count
    ),
    'rollback_plan', v_rollback_plan,
    'already_reversed_movements', v_already_reversed,
    'preserved_movements', v_preserved_movements,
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
comment on function public._batch_delete_rollback_plan(uuid) is '{"version":8}';
