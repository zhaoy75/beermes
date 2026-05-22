create or replace function public.batch_delete_rollback_preview(
  p_batch_id uuid
)
returns jsonb
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
begin
  v_tenant := public._assert_tenant_admin();

  perform 1
  from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.id = p_batch_id
  for update;

  if not found then
    raise exception 'BAD002: batch not found';
  end if;

  return public._batch_delete_rollback_plan(p_batch_id);
end;
$$;
comment on function public.batch_delete_rollback_preview(uuid) is '{"version":1}';
