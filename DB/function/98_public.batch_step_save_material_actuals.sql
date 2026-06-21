create or replace function public.batch_step_save_material_actuals(
  p_batch_step_id uuid,
  p_rows jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor_user_id uuid;
  v_batch_id uuid;
  v_deleted_count integer := 0;
  v_saved_count integer := 0;
begin
  if p_batch_step_id is null then
    raise exception 'BSSMA001: p_batch_step_id is required';
  end if;

  v_tenant := public._assert_tenant_admin();
  v_actor_user_id := auth.uid();
  p_rows := coalesce(p_rows, '[]'::jsonb);

  if jsonb_typeof(p_rows) <> 'array' then
    raise exception 'BSSMA002: p_rows must be a JSON array';
  end if;

  select s.batch_id
    into v_batch_id
  from mes.batch_step s
  where s.tenant_id = v_tenant
    and s.id = p_batch_step_id;

  if v_batch_id is null then
    raise exception 'BSSMA003: batch step not found';
  end if;

  perform public._assert_live_batch_for_write(v_batch_id);

  select s.batch_id
    into v_batch_id
  from mes.batch_step s
  where s.tenant_id = v_tenant
    and s.id = p_batch_step_id
  for update of s;

  if exists (
    select 1
    from jsonb_array_elements(p_rows) as elem(value)
    where jsonb_typeof(elem.value) <> 'object'
  ) then
    raise exception 'BSSMA004: each material actual row must be a JSON object';
  end if;

  drop table if exists pg_temp.batch_step_material_actual_input;
  create temporary table batch_step_material_actual_input (
    sort_order integer not null,
    id uuid null,
    material_id uuid null,
    lot_id uuid null,
    actual_qty numeric null,
    uom_id uuid null,
    consumed_at timestamptz null,
    snapshot_json jsonb not null default '{}'::jsonb,
    note text null
  ) on commit drop;

  insert into batch_step_material_actual_input (
    sort_order,
    id,
    material_id,
    lot_id,
    actual_qty,
    uom_id,
    consumed_at,
    snapshot_json,
    note
  )
  select
    elem.ord::integer,
    nullif(btrim(coalesce(elem.value ->> 'id', '')), '')::uuid,
    nullif(btrim(coalesce(elem.value ->> 'material_id', '')), '')::uuid,
    nullif(btrim(coalesce(elem.value ->> 'lot_id', '')), '')::uuid,
    nullif(btrim(coalesce(elem.value ->> 'actual_qty', '')), '')::numeric,
    nullif(btrim(coalesce(elem.value ->> 'uom_id', '')), '')::uuid,
    coalesce(
      nullif(btrim(coalesce(elem.value ->> 'consumed_at', '')), '')::timestamptz,
      now()
    ),
    case
      when elem.value ? 'snapshot_json' then elem.value -> 'snapshot_json'
      else '{}'::jsonb
    end,
    nullif(elem.value ->> 'note', '')
  from jsonb_array_elements(p_rows) with ordinality as elem(value, ord);

  if exists (
    select 1
    from batch_step_material_actual_input
    where actual_qty is null
  ) then
    raise exception 'BSSMA005: actual_qty is required';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where actual_qty < 0
  ) then
    raise exception 'BSSMA006: actual_qty must be greater than or equal to zero';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where uom_id is null
  ) then
    raise exception 'BSSMA007: uom_id is required';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where material_id is null
      and lot_id is null
  ) then
    raise exception 'BSSMA008: material_id or lot_id is required';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input
    where jsonb_typeof(snapshot_json) <> 'object'
  ) then
    raise exception 'BSSMA009: snapshot_json must be a JSON object';
  end if;

  if exists (
    select 1
    from (
      select id
      from batch_step_material_actual_input
      where id is not null
      group by id
      having count(*) > 1
    ) duplicated
  ) then
    raise exception 'BSSMA010: duplicate material actual ids are not allowed';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join mes.batch_material_actual existing
      on existing.tenant_id = v_tenant
     and existing.batch_step_id = p_batch_step_id
     and existing.id = i.id
    where i.id is not null
      and existing.id is null
  ) then
    raise exception 'BSSMA011: material actual id does not belong to the selected batch step';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join mes.mst_material m
      on m.tenant_id = v_tenant
     and m.id = i.material_id
    where i.material_id is not null
      and m.id is null
  ) then
    raise exception 'BSSMA012: material_id does not belong to the current tenant';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join public.mst_uom u
      on u.id = i.uom_id
     and (u.tenant_id = v_tenant or u.tenant_id is null)
    where u.id is null
  ) then
    raise exception 'BSSMA013: uom_id is invalid';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    left join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and l.id is null
  ) then
    raise exception 'BSSMA014: lot_id does not belong to the current tenant';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and i.material_id is not null
      and l.material_id is distinct from i.material_id
  ) then
    raise exception 'BSSMA015: lot material does not match material_id';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and l.uom_id is distinct from i.uom_id
  ) then
    raise exception 'BSSMA016: lot UOM does not match uom_id';
  end if;

  if exists (
    select 1
    from batch_step_material_actual_input i
    join public.lot l
      on l.tenant_id = v_tenant
     and l.id = i.lot_id
    where i.lot_id is not null
      and public.lot_effective_created_at(l.id) > i.consumed_at
  ) then
    raise exception 'BSSMA017: lot cannot be consumed before its effective creation timestamp';
  end if;

  delete from mes.batch_material_actual actual_row
  where actual_row.tenant_id = v_tenant
    and actual_row.batch_step_id = p_batch_step_id
    and not exists (
      select 1
      from batch_step_material_actual_input input_row
      where input_row.id = actual_row.id
    );
  get diagnostics v_deleted_count = row_count;

  update mes.batch_material_actual actual_row
     set material_id = coalesce(input_row.material_id, lot_row.material_id),
         lot_id = input_row.lot_id,
         actual_qty = input_row.actual_qty,
         uom_id = input_row.uom_id,
         consumed_at = input_row.consumed_at,
         snapshot_json = input_row.snapshot_json,
         note = input_row.note
    from batch_step_material_actual_input input_row
    left join public.lot lot_row
      on lot_row.tenant_id = v_tenant
     and lot_row.id = input_row.lot_id
   where actual_row.tenant_id = v_tenant
     and actual_row.batch_step_id = p_batch_step_id
     and actual_row.id = input_row.id;

  insert into mes.batch_material_actual (
    tenant_id,
    batch_id,
    batch_step_id,
    material_id,
    lot_id,
    actual_qty,
    uom_id,
    consumed_at,
    snapshot_json,
    note,
    created_by
  )
  select
    v_tenant,
    v_batch_id,
    p_batch_step_id,
    coalesce(input_row.material_id, lot_row.material_id),
    input_row.lot_id,
    input_row.actual_qty,
    input_row.uom_id,
    input_row.consumed_at,
    input_row.snapshot_json,
    input_row.note,
    v_actor_user_id
  from batch_step_material_actual_input input_row
  left join public.lot lot_row
    on lot_row.tenant_id = v_tenant
   and lot_row.id = input_row.lot_id
  where input_row.id is null;

  select count(*)
    into v_saved_count
  from batch_step_material_actual_input;

  return jsonb_build_object(
    'batch_id', v_batch_id,
    'batch_step_id', p_batch_step_id,
    'saved_count', v_saved_count,
    'deleted_count', v_deleted_count
  );
end;
$$;
revoke execute on function public.batch_step_save_material_actuals(uuid, jsonb) from public, anon;
grant execute on function public.batch_step_save_material_actuals(uuid, jsonb) to authenticated, service_role;
comment on function public.batch_step_save_material_actuals(uuid, jsonb) is '{"version":2}';
