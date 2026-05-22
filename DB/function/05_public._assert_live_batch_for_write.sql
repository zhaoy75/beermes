create or replace function public._assert_live_batch_for_write(
  p_batch_id uuid
)
returns public.mes_batches
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_batch public.mes_batches%rowtype;
begin
  if p_batch_id is null then
    raise exception 'BLB001: batch_id is required';
  end if;

  v_tenant := public._assert_tenant();

  select *
    into v_batch
  from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.id = p_batch_id
  for update;

  if not found then
    raise exception 'BLB002: batch not found';
  end if;

  if v_batch.archived_at is not null then
    raise exception 'BLB003: archived batch cannot accept new history';
  end if;

  return v_batch;
end;
$$;
comment on function public._assert_live_batch_for_write(uuid) is '{"version":1}';
