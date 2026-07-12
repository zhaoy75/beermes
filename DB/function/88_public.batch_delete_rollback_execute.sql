create or replace function public.batch_delete_rollback_execute(
  p_batch_id uuid,
  p_reason text,
  p_expected_plan_hash text
)
returns jsonb
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_reason text;
  v_batch public.mes_batches%rowtype;
  v_plan jsonb;
  v_action text;
  v_plan_hash text;
  v_rollback_plan jsonb;
  v_blockers jsonb;
  v_rollback_movement_ids jsonb := '[]'::jsonb;
  v_item record;
  v_rollback_movement_id uuid;
  v_idx int := 0;
  v_doc_no text;
  v_meta jsonb;
  v_result jsonb;
begin
  if p_batch_id is null then
    raise exception 'BAD001: p_batch_id is required';
  end if;

  v_reason := nullif(btrim(coalesce(p_reason, '')), '');
  v_tenant := public._assert_tenant_admin();

  select *
    into v_batch
  from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.id = p_batch_id
  for update;

  if not found then
    raise exception 'BAD002: batch not found';
  end if;

  v_plan := public._batch_delete_rollback_plan(p_batch_id);
  v_action := v_plan ->> 'action';
  v_plan_hash := v_plan ->> 'plan_hash';
  v_rollback_plan := coalesce(v_plan -> 'rollback_plan', '[]'::jsonb);
  v_blockers := coalesce(v_plan -> 'blockers', '[]'::jsonb);

  if v_action <> 'delete' and v_reason is null then
    raise exception 'BAD003: cancellation reason is required';
  end if;

  if v_action <> 'delete'
     and nullif(btrim(coalesce(p_expected_plan_hash, '')), '') is null then
    raise exception 'BAD006: expected plan hash is required for history-bearing batch cancellation';
  end if;

  if nullif(btrim(coalesce(p_expected_plan_hash, '')), '') is not null
     and p_expected_plan_hash <> v_plan_hash then
    return v_plan || jsonb_build_object('action', 'plan_changed');
  end if;

  if jsonb_array_length(v_blockers) > 0 then
    return v_plan || jsonb_build_object('action', 'blocked');
  end if;

  if v_action = 'delete' then
    delete from public.mes_batches b
    where b.tenant_id = v_tenant
      and b.id = p_batch_id;

    v_result := v_plan || jsonb_build_object(
      'action', 'deleted',
      'rollback_movement_ids', v_rollback_movement_ids,
      'notification_count', 0,
      'notification_ids', '[]'::jsonb
    );

    begin
      perform audit_internal.record_business_event(jsonb_build_object(
        'tenant_id', v_tenant,
        'tenant_scope', 'tenant',
        'action', 'batch.delete_rollback_execute',
        'action_group', 'batch',
        'action_kind', 'delete',
        'severity', 'warning',
        'source_name', 'public.batch_delete_rollback_execute',
        'status', 'success',
        'target_type', 'mes_batch',
        'target_id', p_batch_id::text,
        'target_label', v_batch.batch_code,
        'business_date', coalesce(v_batch.actual_start::date::text, v_batch.planned_start::date::text),
        'change_summary', jsonb_build_object(
          'result_action', v_result ->> 'action',
          'planned_action', v_action,
          'reason', v_reason,
          'rollback_target_count', jsonb_array_length(v_rollback_plan),
          'rollback_movement_ids', v_rollback_movement_ids,
          'affected_tax_report_count', jsonb_array_length(coalesce(v_plan -> 'affected_tax_reports', '[]'::jsonb))
        )
      ));
    exception
      when others then null;
    end;

    return v_result;
  end if;

  -- The preview plan is already dependency-ordered; execute by array ordinality.
  for v_item in
    select
      (plan_item.value ->> 'movement_id')::uuid as movement_id,
      plan_item.value ->> 'movement_intent' as movement_intent,
      plan_item.value ->> 'rollback_rpc' as rollback_rpc,
      (plan_item.value ->> 'order_no')::int as order_no,
      plan_item.ordinality
    from jsonb_array_elements(v_rollback_plan) with ordinality as plan_item(value, ordinality)
    order by plan_item.ordinality
  loop
    v_idx := v_idx + 1;
    v_doc_no := format(
      'BDEL-%s-%s-%s',
      substr(replace(p_batch_id::text, '-', ''), 1, 8),
      to_char(clock_timestamp(), 'YYYYMMDDHH24MISSMS'),
      v_idx
    );
    v_meta := jsonb_build_object(
      'idempotency_key', format('batch-delete:%s:%s', p_batch_id, v_item.movement_id),
      'batch_cancellation_batch_id', p_batch_id,
      'batch_cancellation_plan_hash', v_plan_hash
    );

    if v_item.rollback_rpc = 'product_produce_rollback' then
      v_rollback_movement_id := public.product_produce_rollback(jsonb_build_object(
        'doc_no', v_doc_no,
        'produce_movement_id', v_item.movement_id,
        'reason', v_reason,
        'notes', 'Batch cancellation rollback',
        'meta', v_meta
      ));
    elsif v_item.rollback_rpc = 'batch_step_inventory_outputs_rollback' then
      v_rollback_movement_id := public.batch_step_inventory_outputs_rollback(jsonb_build_object(
        'doc_no', v_doc_no,
        'intermediate_output_movement_id', v_item.movement_id,
        'reason', v_reason,
        'notes', 'Batch cancellation rollback',
        'meta', v_meta
      ));
    elsif v_item.rollback_rpc = 'product_filling_rollback' then
      v_rollback_movement_id := public.product_filling_rollback(jsonb_build_object(
        'doc_no', v_doc_no,
        'filling_movement_id', v_item.movement_id,
        'reason', v_reason,
        'notes', 'Batch cancellation rollback',
        'meta', v_meta
      ));
    else
      v_rollback_movement_id := public.product_move_rollback(jsonb_build_object(
        'doc_no', v_doc_no,
        'product_movement_id', v_item.movement_id,
        'reason', v_reason,
        'notes', 'Batch cancellation rollback',
        'meta', v_meta
      ));
    end if;

    v_rollback_movement_ids := v_rollback_movement_ids || jsonb_build_array(v_rollback_movement_id);
  end loop;

  update public.mes_batches b
     set archived_at = coalesce(b.archived_at, now()),
         archived_by = coalesce(b.archived_by, auth.uid()),
         archive_reason = v_reason,
         meta = coalesce(b.meta, '{}'::jsonb) || jsonb_build_object(
           'batch_cancellation',
           jsonb_build_object(
             'cancelled_at', now(),
             'cancelled_by', auth.uid(),
             'reason', v_reason,
             'plan_hash', v_plan_hash,
             'action', v_action,
             'rollback_target_count', jsonb_array_length(v_rollback_plan),
             'rollback_movement_ids', v_rollback_movement_ids,
             'preserved_movements', coalesce(v_plan -> 'preserved_movements', '[]'::jsonb),
             'affected_tax_reports', coalesce(v_plan -> 'affected_tax_reports', '[]'::jsonb),
             'tax_report_notifications', coalesce(v_plan -> 'affected_tax_reports', '[]'::jsonb)
           )
         )
   where b.tenant_id = v_tenant
     and b.id = p_batch_id;

  v_result := v_plan || jsonb_build_object(
    'action', case when v_action = 'archive_only' then 'archived' else 'rollback_and_voided' end,
    'rollback_movement_ids', v_rollback_movement_ids,
    'notification_count', jsonb_array_length(coalesce(v_plan -> 'affected_tax_reports', '[]'::jsonb)),
    'notification_ids', '[]'::jsonb
  );

  begin
    perform audit_internal.record_business_event(jsonb_build_object(
      'tenant_id', v_tenant,
      'tenant_scope', 'tenant',
      'action', 'batch.delete_rollback_execute',
      'action_group', 'batch',
      'action_kind', case when v_action = 'archive_only' then 'archive' else 'rollback' end,
      'severity', 'critical',
      'source_name', 'public.batch_delete_rollback_execute',
      'status', 'success',
      'target_type', 'mes_batch',
      'target_id', p_batch_id::text,
      'target_label', v_batch.batch_code,
      'business_date', coalesce(v_batch.actual_start::date::text, v_batch.planned_start::date::text),
      'change_summary', jsonb_build_object(
        'result_action', v_result ->> 'action',
        'planned_action', v_action,
        'reason', v_reason,
        'rollback_target_count', jsonb_array_length(v_rollback_plan),
        'rollback_movement_ids', v_rollback_movement_ids,
        'preserved_movement_count', jsonb_array_length(coalesce(v_plan -> 'preserved_movements', '[]'::jsonb)),
        'affected_tax_report_count', jsonb_array_length(coalesce(v_plan -> 'affected_tax_reports', '[]'::jsonb))
      )
    ));
  exception
    when others then null;
  end;

  return v_result;
end;
$$;
comment on function public.batch_delete_rollback_execute(uuid, text, text) is '{"version":4}';
