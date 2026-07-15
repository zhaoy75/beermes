-- Raw-material stocktake, movement freeze, and durable material consumption.

create or replace function public._inventory_stocktake_site_snapshot(
  p_tenant uuid,
  p_site_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_positions jsonb;
  v_ledger_hash text;
  v_projection_hash text;
  v_reconciled boolean;
  v_lot_consistent boolean;
begin
  if p_tenant is null or p_site_id is null then
    raise exception 'IST003: tenant and site are required for stocktake snapshot';
  end if;
  if not exists (
    select 1
    from public.type_def type
    where type.tenant_id = p_tenant
      and type.domain = 'material_type'
      and type.code = 'RAW_MATERIAL'
      and type.is_active
  ) then
    raise exception 'IST004: active RAW_MATERIAL type root was not found';
  end if;

  with recursive raw_types as (
    select type.type_id
    from public.type_def type
    where type.tenant_id = p_tenant
      and type.domain = 'material_type'
      and type.code = 'RAW_MATERIAL'
      and type.is_active
    union all
    select child.type_id
    from public.type_def child
    join raw_types parent on parent.type_id = child.parent_type_id
    where child.tenant_id = p_tenant
      and child.domain = 'material_type'
      and child.is_active
  ), position_rows as (
    select inventory.lot_id,
           lot.material_id,
           inventory.uom_id,
           round(inventory.qty, 6) as qty,
           material.material_code,
           material.material_name,
           lot.lot_no,
           lot.expires_at,
           lot.status as lot_status,
           uom.code as uom_code,
           uom.name as uom_name,
           jsonb_build_object(
             'material_code', material.material_code,
             'material_name', material.material_name,
             'lot_no', lot.lot_no,
             'expires_at', lot.expires_at,
             'lot_status', lot.status,
             'lot_meta', coalesce(lot.meta, '{}'::jsonb),
             'uom_code', uom.code,
             'uom_name', uom.name
           ) as position_snapshot
    from public.inv_inventory inventory
    join public.lot lot
      on lot.tenant_id = inventory.tenant_id and lot.id = inventory.lot_id
    join mes.mst_material material
      on material.tenant_id = lot.tenant_id and material.id = lot.material_id
    join public.mst_uom uom on uom.id = inventory.uom_id
    where inventory.tenant_id = p_tenant
      and inventory.site_id = p_site_id
      and inventory.equipment_id is null
      and inventory.qty > 0
      and material.material_type_id in (select type_id from raw_types)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'lot_id', lot_id,
    'material_id', material_id,
    'uom_id', uom_id,
    'qty', qty,
    'position_snapshot', position_snapshot
  ) order by material_code, lot_no, lot_id, uom_id), '[]'::jsonb)
    into v_positions
  from position_rows;

  with ledger_sides as (
    select movement.id as movement_id,
           line.id as line_id,
           movement.status,
           movement.reversal_of_movement_id,
           'dest'::text as direction,
           line.lot_id,
           line.uom_id,
           round(line.qty, 6) as qty
    from public.inv_movements movement
    join public.inv_movement_lines line
      on line.tenant_id = movement.tenant_id and line.movement_id = movement.id
    where movement.tenant_id = p_tenant
      and movement.status = 'posted'
      and movement.dest_site_id = p_site_id
      and line.dst_equipment_id is null
    union all
    select movement.id,
           line.id,
           movement.status,
           movement.reversal_of_movement_id,
           'src'::text,
           line.lot_id,
           line.uom_id,
           round(line.qty, 6)
    from public.inv_movements movement
    join public.inv_movement_lines line
      on line.tenant_id = movement.tenant_id and line.movement_id = movement.id
    where movement.tenant_id = p_tenant
      and movement.status = 'posted'
      and movement.src_site_id = p_site_id
      and line.src_equipment_id is null
  ), canonical as (
    select coalesce(jsonb_agg(to_jsonb(ledger_sides)
      order by movement_id, line_id, direction, lot_id, uom_id), '[]'::jsonb) as payload
    from ledger_sides
  )
  select encode(extensions.digest(payload::text, 'sha256'), 'hex')
    into v_ledger_hash
  from canonical;

  with projection_rows as (
    select inventory.lot_id, inventory.uom_id, round(inventory.qty, 6) as qty
    from public.inv_inventory inventory
    where inventory.tenant_id = p_tenant
      and inventory.site_id = p_site_id
      and inventory.equipment_id is null
    order by inventory.lot_id, inventory.uom_id
  )
  select encode(extensions.digest(coalesce(jsonb_agg(to_jsonb(projection_rows)
    order by lot_id, uom_id), '[]'::jsonb)::text, 'sha256'), 'hex')
    into v_projection_hash
  from projection_rows;

  with ledger_balance as (
    select side.lot_id, side.uom_id, round(sum(side.delta_qty), 6) as qty
    from (
      select line.lot_id, line.uom_id, line.qty as delta_qty
      from public.inv_movements movement
      join public.inv_movement_lines line
        on line.tenant_id = movement.tenant_id and line.movement_id = movement.id
      where movement.tenant_id = p_tenant
        and movement.status = 'posted'
        and movement.dest_site_id is not null
        and movement.dest_site_id = p_site_id and line.dst_equipment_id is null
      union all
      select line.lot_id, line.uom_id, -line.qty
      from public.inv_movements movement
      join public.inv_movement_lines line
        on line.tenant_id = movement.tenant_id and line.movement_id = movement.id
      where movement.tenant_id = p_tenant
        and movement.status = 'posted'
        and movement.src_site_id is not null
        and movement.src_site_id = p_site_id and line.src_equipment_id is null
    ) side
    where side.lot_id is not null
    group by side.lot_id, side.uom_id
  ), projection_balance as (
    select inventory.lot_id, inventory.uom_id, round(sum(inventory.qty), 6) as qty
    from public.inv_inventory inventory
    where inventory.tenant_id = p_tenant
      and inventory.site_id = p_site_id
      and inventory.equipment_id is null
    group by inventory.lot_id, inventory.uom_id
  )
  select not exists (
    select 1
    from ledger_balance ledger
    full join projection_balance projection
      on projection.lot_id = ledger.lot_id and projection.uom_id = ledger.uom_id
    where coalesce(ledger.qty, 0) <> coalesce(projection.qty, 0)
  ) into v_reconciled;

  with affected_lots as (
    select distinct (position ->> 'lot_id')::uuid as lot_id
    from jsonb_array_elements(v_positions) position
  ), ledger_totals as (
    select side.lot_id, round(sum(side.delta_qty), 6) as qty
    from (
      select line.lot_id, line.qty as delta_qty
      from public.inv_movements movement
      join public.inv_movement_lines line
        on line.tenant_id = movement.tenant_id and line.movement_id = movement.id
      where movement.tenant_id = p_tenant
        and movement.status = 'posted'
        and movement.dest_site_id is not null
      union all
      select line.lot_id, -line.qty
      from public.inv_movements movement
      join public.inv_movement_lines line
        on line.tenant_id = movement.tenant_id and line.movement_id = movement.id
      where movement.tenant_id = p_tenant
        and movement.status = 'posted'
        and movement.src_site_id is not null
    ) side
    where side.lot_id in (select lot_id from affected_lots)
    group by side.lot_id
  )
  select not exists (
    select 1
    from affected_lots affected
    join public.lot lot on lot.tenant_id = p_tenant and lot.id = affected.lot_id
    left join ledger_totals ledger on ledger.lot_id = lot.id
    where round(lot.qty, 6) <> coalesce(ledger.qty, 0)
       or (lot.qty = 0 and lot.status <> 'consumed')
       or (lot.qty > 0 and lot.status <> 'active')
  ) into v_lot_consistent;

  return jsonb_build_object(
    'site_id', p_site_id,
    'positions', v_positions,
    'ledger_hash', v_ledger_hash,
    'projection_hash', v_projection_hash,
    'reconciled', coalesce(v_reconciled, false),
    'lot_consistent', coalesce(v_lot_consistent, true)
  );
end;
$$;
comment on function public._inventory_stocktake_site_snapshot(uuid, uuid) is '{"version":1}';

create or replace function public.trg_inventory_stocktake_freeze()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_sites uuid[] := '{}'::uuid[];
  v_movement public.inv_movements%rowtype;
begin
  if tg_table_name = 'inv_inventory' then
    v_tenant := case when tg_op = 'DELETE' then old.tenant_id else new.tenant_id end;
    if tg_op <> 'INSERT' and old.equipment_id is null then
      v_sites := array_append(v_sites, old.site_id);
    end if;
    if tg_op <> 'DELETE' and new.equipment_id is null then
      v_sites := array_append(v_sites, new.site_id);
    end if;
  elsif tg_table_name = 'inv_movement_lines' then
    v_tenant := case when tg_op = 'DELETE' then old.tenant_id else new.tenant_id end;
    if tg_op <> 'INSERT' then
      select * into v_movement
      from public.inv_movements movement
      where movement.id = old.movement_id;
      if found and v_movement.status = 'posted' and old.src_equipment_id is null then
        v_sites := array_append(v_sites, v_movement.src_site_id);
      end if;
      if found and v_movement.status = 'posted' and old.dst_equipment_id is null then
        v_sites := array_append(v_sites, v_movement.dest_site_id);
      end if;
    end if;
    if tg_op <> 'DELETE' then
      select * into v_movement
      from public.inv_movements movement
      where movement.id = new.movement_id;
      if found and v_movement.status = 'posted' and new.src_equipment_id is null then
        v_sites := array_append(v_sites, v_movement.src_site_id);
      end if;
      if found and v_movement.status = 'posted' and new.dst_equipment_id is null then
        v_sites := array_append(v_sites, v_movement.dest_site_id);
      end if;
    end if;
  else
    v_tenant := case when tg_op = 'DELETE' then old.tenant_id else new.tenant_id end;
    if tg_op <> 'INSERT' and old.status = 'posted' then
      select v_sites || coalesce(array_agg(distinct site_id), '{}'::uuid[])
        into v_sites
      from (
        select old.src_site_id as site_id
        from public.inv_movement_lines line
        where line.movement_id = old.id and line.src_equipment_id is null
        union all
        select old.dest_site_id
        from public.inv_movement_lines line
        where line.movement_id = old.id and line.dst_equipment_id is null
      ) sites
      where site_id is not null;
    end if;
    if tg_op <> 'DELETE' and new.status = 'posted' then
      select v_sites || coalesce(array_agg(distinct site_id), '{}'::uuid[])
        into v_sites
      from (
        select new.src_site_id as site_id
        from public.inv_movement_lines line
        where line.movement_id = new.id and line.src_equipment_id is null
        union all
        select new.dest_site_id
        from public.inv_movement_lines line
        where line.movement_id = new.id and line.dst_equipment_id is null
      ) sites
      where site_id is not null;
    end if;
  end if;

  if v_tenant is not null and coalesce(array_length(v_sites, 1), 0) > 0 then
    perform public._inventory_stocktake_lock_sites_shared(v_tenant, v_sites);
    perform public._inventory_assert_no_active_stocktake(v_tenant, v_sites, 'IST409');
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;
comment on function public.trg_inventory_stocktake_freeze() is '{"version":1}';

drop trigger if exists trg_inv_inventory_stocktake_freeze on public.inv_inventory;
create trigger trg_inv_inventory_stocktake_freeze
before insert or update or delete on public.inv_inventory
for each row execute function public.trg_inventory_stocktake_freeze();

drop trigger if exists trg_inv_movement_line_stocktake_freeze on public.inv_movement_lines;
create trigger trg_inv_movement_line_stocktake_freeze
before insert or update or delete on public.inv_movement_lines
for each row execute function public.trg_inventory_stocktake_freeze();

drop trigger if exists trg_inv_movement_header_stocktake_freeze on public.inv_movements;
create trigger trg_inv_movement_header_stocktake_freeze
before insert or update or delete on public.inv_movements
for each row execute function public.trg_inventory_stocktake_freeze();

create or replace function public.inventory_stocktake_list_get(
  p_filter jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
stable
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_site_id uuid;
  v_limit integer;
  v_rows jsonb;
begin
  v_tenant := public._assert_tenant();
  v_site_id := nullif(btrim(coalesce(p_filter ->> 'site_id', '')), '')::uuid;
  v_limit := least(greatest(coalesce(nullif(p_filter ->> 'limit', '')::integer, 50), 1), 200);

  select coalesce(jsonb_agg(to_jsonb(result_row) order by result_row.updated_at desc), '[]'::jsonb)
    into v_rows
  from (
    select stocktake.id,
           stocktake.stocktake_no,
           stocktake.site_id,
           null::text as site_code,
           site.name as site_name,
           stocktake.status,
           stocktake.blind_count,
           stocktake.snapshot_at,
           stocktake.freeze_started_at,
           stocktake.submitted_at,
           stocktake.posted_at,
           stocktake.cancelled_at,
           stocktake.row_version,
           stocktake.updated_at,
           count(line.id)::integer as line_count,
           count(line.id) filter (where line.latest_count_entry_id is not null)::integer as counted_count,
           count(line.id) filter (where line.count_status = 'accepted')::integer as accepted_count
    from public.inv_stocktake stocktake
    join public.mst_sites site
      on site.tenant_id = stocktake.tenant_id and site.id = stocktake.site_id
    left join public.inv_stocktake_line line
      on line.tenant_id = stocktake.tenant_id and line.stocktake_id = stocktake.id
    where stocktake.tenant_id = v_tenant
      and (v_site_id is null or stocktake.site_id = v_site_id)
    group by stocktake.id, site.name
    order by stocktake.updated_at desc
    limit v_limit
  ) result_row;

  return jsonb_build_object('rows', v_rows);
end;
$$;
comment on function public.inventory_stocktake_list_get(jsonb) is '{"version":1}';

create or replace function public.inventory_stocktake_count_get(
  p_stocktake_id uuid,
  p_filter jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
stable
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_header record;
  v_limit integer;
  v_offset integer;
  v_rows jsonb;
begin
  v_tenant := public._assert_tenant();
  v_limit := least(greatest(coalesce(nullif(p_filter ->> 'limit', '')::integer, 100), 1), 500);
  v_offset := greatest(coalesce(nullif(p_filter ->> 'offset', '')::integer, 0), 0);

  select stocktake.id, stocktake.stocktake_no, stocktake.site_id, stocktake.status,
         stocktake.freeze_started_at, stocktake.row_version
    into v_header
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id;
  if not found then
    raise exception 'IST101: stocktake not found';
  end if;
  if v_header.status not in ('counting', 'review') then
    raise exception 'IST102: stocktake is not available for count entry';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', line.id,
    'line_no', line.line_no,
    'count_key', line.count_key,
    'line_kind', line.line_kind,
    'material_id', line.material_id,
    'uom_id', line.uom_id,
    'lot_id', line.lot_id,
    'site_id', line.site_id,
    'position_snapshot', line.position_snapshot,
    'latest_counted_qty', line.latest_counted_qty,
    'count_status', line.count_status,
    'row_version', line.row_version
  ) order by line.line_no), '[]'::jsonb)
    into v_rows
  from (
    select stocktake_line.*
    from public.inv_stocktake_line stocktake_line
    where stocktake_line.tenant_id = v_tenant
      and stocktake_line.stocktake_id = p_stocktake_id
      and (
        coalesce((p_filter ->> 'unentered_only')::boolean, false) = false
        or stocktake_line.latest_count_entry_id is null
        or stocktake_line.count_status = 'recount_required'
      )
    order by stocktake_line.line_no
    limit v_limit offset v_offset
  ) line;

  return jsonb_build_object(
    'stocktake', jsonb_build_object(
      'id', v_header.id,
      'stocktake_no', v_header.stocktake_no,
      'site_id', v_header.site_id,
      'status', v_header.status,
      'freeze_started_at', v_header.freeze_started_at,
      'row_version', v_header.row_version
    ),
    'rows', v_rows,
    'limit', v_limit,
    'offset', v_offset
  );
end;
$$;
comment on function public.inventory_stocktake_count_get(uuid, jsonb) is '{"version":1}';

create or replace function public.inventory_stocktake_detail_get(p_stocktake_id uuid)
returns jsonb
language plpgsql
security definer
stable
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_is_admin boolean;
  v_header public.inv_stocktake%rowtype;
  v_rows jsonb;
begin
  v_tenant := public._assert_tenant();
  v_is_admin := public.app_is_tenant_admin(v_tenant);
  select * into v_header
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id;
  if not found then
    raise exception 'IST103: stocktake not found';
  end if;

  if v_header.status = 'counting' or not v_is_admin then
    return public.inventory_stocktake_count_get(p_stocktake_id, '{}'::jsonb);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', line.id,
    'line_no', line.line_no,
    'line_kind', line.line_kind,
    'material_id', line.material_id,
    'uom_id', line.uom_id,
    'lot_id', line.lot_id,
    'site_id', line.site_id,
    'position_snapshot', line.position_snapshot,
    'expected_qty', line.expected_qty,
    'latest_counted_qty', line.latest_counted_qty,
    'final_counted_qty', line.final_counted_qty,
    'variance_qty', line.variance_qty,
    'count_status', line.count_status,
    'variance_reason_code', line.variance_reason_code,
    'variance_reason', line.variance_reason,
    'new_lot_doc', line.new_lot_doc,
    'adjustment_movement_line_id', line.adjustment_movement_line_id,
    'row_version', line.row_version,
    'count_entries', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', entry.id,
        'count_round', entry.count_round,
        'counted_qty', entry.counted_qty,
        'counted_at', entry.counted_at,
        'counted_by', entry.counted_by,
        'note', entry.note
      ) order by entry.count_round)
      from public.inv_stocktake_count_entry entry
      where entry.tenant_id = v_tenant and entry.stocktake_line_id = line.id
    ), '[]'::jsonb)
  ) order by line.line_no), '[]'::jsonb)
    into v_rows
  from public.inv_stocktake_line line
  where line.tenant_id = v_tenant and line.stocktake_id = p_stocktake_id;

  return jsonb_build_object('stocktake', to_jsonb(v_header), 'rows', v_rows);
end;
$$;
comment on function public.inventory_stocktake_detail_get(uuid) is '{"version":1}';

create or replace function public.inventory_stocktake_create(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_id uuid;
  v_site_id uuid;
  v_expected bigint;
  v_stocktake public.inv_stocktake%rowtype;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'IST201: stocktake document is required';
  end if;
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_id := nullif(btrim(coalesce(p_doc ->> 'id', '')), '')::uuid;
  v_site_id := nullif(btrim(coalesce(p_doc ->> 'site_id', '')), '')::uuid;
  v_expected := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;

  if v_site_id is null then
    raise exception 'IST202: site_id is required';
  end if;
  perform public._raw_material_assert_inventory_counting_site(v_tenant, v_site_id, 'IST203');

  if v_id is null then
    insert into public.inv_stocktake (
      tenant_id, stocktake_no, site_id, notes, created_by, updated_by
    ) values (
      v_tenant,
      coalesce(nullif(btrim(p_doc ->> 'stocktake_no'), ''),
        public._raw_material_generate_doc_no('STK', now())),
      v_site_id,
      nullif(btrim(p_doc ->> 'notes'), ''),
      v_actor,
      v_actor
    ) returning * into v_stocktake;
  else
    select * into v_stocktake
    from public.inv_stocktake stocktake
    where stocktake.tenant_id = v_tenant and stocktake.id = v_id
    for update;
    if not found or v_stocktake.status <> 'draft' then
      raise exception 'IST204: editable draft stocktake not found';
    end if;
    if v_expected is null or v_stocktake.row_version <> v_expected then
      raise exception 'IST409: stale stocktake row version';
    end if;
    update public.inv_stocktake
       set site_id = v_site_id,
           notes = nullif(btrim(p_doc ->> 'notes'), ''),
           updated_by = v_actor
     where id = v_id and tenant_id = v_tenant
    returning * into v_stocktake;
  end if;

  return to_jsonb(v_stocktake);
end;
$$;
comment on function public.inventory_stocktake_create(jsonb) is '{"version":1}';

create or replace function public.inventory_stocktake_start(
  p_stocktake_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_expected bigint;
  v_stocktake public.inv_stocktake%rowtype;
  v_snapshot jsonb;
  v_position jsonb;
  v_line_no integer := 0;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_expected := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;

  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id;
  if not found then
    raise exception 'IST205: stocktake not found';
  end if;
  perform public._inventory_stocktake_lock_site_exclusive(v_tenant, v_stocktake.site_id);
  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id
  for update;
  if v_stocktake.status <> 'draft' then
    raise exception 'IST206: only a draft stocktake can start';
  end if;
  if v_expected is null or v_stocktake.row_version <> v_expected then
    raise exception 'IST409: stale stocktake row version';
  end if;
  if exists (
    select 1 from public.inv_stocktake other
    where other.tenant_id = v_tenant
      and other.site_id = v_stocktake.site_id
      and other.id <> p_stocktake_id
      and other.status in ('counting', 'review', 'posting')
  ) then
    raise exception 'IST207: another stocktake is already active at this site';
  end if;

  v_snapshot := public._inventory_stocktake_site_snapshot(v_tenant, v_stocktake.site_id);
  if not coalesce((v_snapshot ->> 'reconciled')::boolean, false)
     or not coalesce((v_snapshot ->> 'lot_consistent')::boolean, false) then
    raise exception 'IST208: inventory reconciliation must be repaired before stocktake start';
  end if;

  delete from public.inv_stocktake_line
  where tenant_id = v_tenant and stocktake_id = p_stocktake_id;

  for v_position in select value from jsonb_array_elements(v_snapshot -> 'positions')
  loop
    v_line_no := v_line_no + 1;
    insert into public.inv_stocktake_line (
      tenant_id, stocktake_id, line_no, line_kind, material_id, uom_id,
      lot_id, site_id, position_snapshot, expected_qty, created_by, updated_by
    ) values (
      v_tenant, p_stocktake_id, v_line_no, 'expected',
      (v_position ->> 'material_id')::uuid,
      (v_position ->> 'uom_id')::uuid,
      (v_position ->> 'lot_id')::uuid,
      v_stocktake.site_id,
      v_position -> 'position_snapshot',
      round((v_position ->> 'qty')::numeric, 6),
      v_actor, v_actor
    );
  end loop;

  update public.inv_stocktake
     set status = 'counting',
         snapshot_at = now(),
         freeze_started_at = now(),
         snapshot_ledger_hash = v_snapshot ->> 'ledger_hash',
         snapshot_projection_hash = v_snapshot ->> 'projection_hash',
         updated_by = v_actor
   where tenant_id = v_tenant and id = p_stocktake_id
  returning * into v_stocktake;

  return jsonb_build_object(
    'stocktake', to_jsonb(v_stocktake),
    'line_count', v_line_no
  );
end;
$$;
comment on function public.inventory_stocktake_start(uuid, jsonb) is '{"version":1}';

create or replace function public._inventory_stocktake_validate_new_lot_attrs(
  p_tenant uuid,
  p_material_type_id uuid,
  p_attr_values jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if coalesce(jsonb_typeof(p_attr_values), 'null') <> 'array' then
    raise exception 'IST246: new-lot attr_values must be an array';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(p_attr_values) attr(value)
    where jsonb_typeof(attr.value) <> 'object'
       or nullif(attr.value ->> 'attr_id', '')::bigint is null
  ) then
    raise exception 'IST246: every new-lot attribute requires attr_id';
  end if;
  if (
    select count(*)
    from jsonb_array_elements(p_attr_values)
  ) <> (
    select count(distinct (attr.value ->> 'attr_id')::bigint)
    from jsonb_array_elements(p_attr_values) attr(value)
  ) then
    raise exception 'IST246: duplicate new-lot attributes are not allowed';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(p_attr_values) attr(value)
    where not exists (
      select 1
      from public.entity_attr_set assignment
      join public.attr_set_rule rule
        on rule.tenant_id = assignment.tenant_id
       and rule.attr_set_id = assignment.attr_set_id
       and rule.is_active
      join public.attr_def definition
        on definition.tenant_id = rule.tenant_id
       and definition.attr_id = rule.attr_id
       and definition.is_active
      where assignment.tenant_id = p_tenant
        and assignment.entity_type = 'material_type'
        and assignment.entity_id = p_material_type_id
        and assignment.is_active
        and rule.attr_id = (attr.value ->> 'attr_id')::bigint
    )
  ) then
    raise exception 'IST247: new-lot attribute is not assigned to the material type';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(p_attr_values) attr(value)
    where (
      case when nullif(btrim(coalesce(attr.value ->> 'value_text', '')), '') is null then 0 else 1 end
      + case when attr.value ? 'value_num' and attr.value -> 'value_num' <> 'null'::jsonb then 1 else 0 end
      + case when attr.value ? 'value_bool' and attr.value -> 'value_bool' <> 'null'::jsonb then 1 else 0 end
      + case when attr.value ? 'value_date' and attr.value -> 'value_date' <> 'null'::jsonb then 1 else 0 end
      + case when attr.value ? 'value_ts' and attr.value -> 'value_ts' <> 'null'::jsonb then 1 else 0 end
      + case when attr.value ? 'value_json' and attr.value -> 'value_json' <> 'null'::jsonb then 1 else 0 end
      + case when nullif(btrim(coalesce(attr.value ->> 'value_ref_type_id', '')), '') is null then 0 else 1 end
    ) <> 1
  ) then
    raise exception 'IST248: every new-lot attribute requires exactly one value';
  end if;
  begin
    perform public._raw_material_validate_attr_values(p_tenant, p_attr_values);
  exception when others then
    raise exception 'IST250: new-lot attribute violates its definition: %', sqlerrm;
  end;
  if exists (
    select 1
    from (
      select distinct rule.attr_id
      from public.entity_attr_set assignment
      join public.attr_set_rule rule
        on rule.tenant_id = assignment.tenant_id
       and rule.attr_set_id = assignment.attr_set_id
       and rule.is_active
      join public.attr_def definition
        on definition.tenant_id = rule.tenant_id
       and definition.attr_id = rule.attr_id
       and definition.is_active
      where assignment.tenant_id = p_tenant
        and assignment.entity_type = 'material_type'
        and assignment.entity_id = p_material_type_id
        and assignment.is_active
        and (rule.required or definition.required)
    ) required_attr
    where not exists (
      select 1
      from jsonb_array_elements(p_attr_values) attr(value)
      where (attr.value ->> 'attr_id')::bigint = required_attr.attr_id
    )
  ) then
    raise exception 'IST249: all required new-lot attributes must be supplied';
  end if;
end;
$$;
comment on function public._inventory_stocktake_validate_new_lot_attrs(uuid, uuid, jsonb) is '{"version":2}';

create or replace function public.inventory_stocktake_unexpected_add(
  p_stocktake_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_stocktake public.inv_stocktake%rowtype;
  v_material mes.mst_material%rowtype;
  v_lot public.lot%rowtype;
  v_material_id uuid;
  v_uom_id uuid;
  v_lot_id uuid;
  v_expected bigint;
  v_line_no integer;
  v_snapshot jsonb;
  v_attr_values jsonb;
  v_line public.inv_stocktake_line%rowtype;
begin
  v_tenant := public._assert_tenant();
  v_actor := auth.uid();
  v_material_id := nullif(btrim(coalesce(p_doc ->> 'material_id', '')), '')::uuid;
  v_uom_id := nullif(btrim(coalesce(p_doc ->> 'uom_id', '')), '')::uuid;
  v_lot_id := nullif(btrim(coalesce(p_doc ->> 'lot_id', '')), '')::uuid;
  v_expected := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;

  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id
  for update;
  if not found or v_stocktake.status <> 'counting' then
    raise exception 'IST209: active counting stocktake not found';
  end if;
  if v_expected is null or v_stocktake.row_version <> v_expected then
    raise exception 'IST409: stale stocktake row version';
  end if;
  if v_material_id is null or v_uom_id is null then
    raise exception 'IST210: material_id and uom_id are required';
  end if;

  with recursive raw_types as (
    select type.type_id
    from public.type_def type
    where type.tenant_id = v_tenant
      and type.domain = 'material_type'
      and type.code = 'RAW_MATERIAL'
      and type.is_active
    union all
    select child.type_id
    from public.type_def child
    join raw_types parent on parent.type_id = child.parent_type_id
    where child.tenant_id = v_tenant
      and child.domain = 'material_type'
      and child.is_active
  )
  select material.* into v_material
  from mes.mst_material material
  where material.tenant_id = v_tenant
    and material.id = v_material_id
    and material.status = 'active'
    and material.material_type_id in (select type_id from raw_types);
  if not found then
    raise exception 'IST211: active raw material not found';
  end if;

  if not exists (
    select 1
    from public.mst_uom selected_uom
    join public.mst_uom base_uom on base_uom.id = v_material.base_uom_id
    where selected_uom.id = v_uom_id
      and selected_uom.base_factor > 0
      and base_uom.base_factor > 0
      and (
        selected_uom.scope = 'system'
        or (
          selected_uom.scope = 'tenant'
          and selected_uom.tenant_id = v_tenant
          and selected_uom.owner_id = v_tenant
        )
      )
      and (
        selected_uom.id = base_uom.id
        or (
          selected_uom.dimension = base_uom.dimension
          and lower(coalesce(selected_uom.base_code, selected_uom.code))
            = lower(coalesce(base_uom.base_code, base_uom.code))
        )
      )
  ) then
    raise exception 'IST210: UOM must be compatible with the material base UOM';
  end if;

  if v_lot_id is not null then
    select * into v_lot
    from public.lot lot
    where lot.tenant_id = v_tenant and lot.id = v_lot_id;
    if not found
       or v_lot.material_id is distinct from v_material_id
       or v_lot.uom_id is distinct from v_uom_id then
      raise exception 'IST212: existing lot does not match material and UOM';
    end if;
    if exists (
      select 1 from public.inv_stocktake_line line
      where line.stocktake_id = p_stocktake_id
        and line.lot_id = v_lot_id and line.uom_id = v_uom_id
    ) then
      raise exception 'IST213: stocktake already contains this lot position';
    end if;
    v_snapshot := jsonb_build_object(
      'material_code', v_material.material_code,
      'material_name', v_material.material_name,
      'lot_no', v_lot.lot_no,
      'expires_at', v_lot.expires_at,
      'lot_status', v_lot.status,
      'lot_meta', coalesce(v_lot.meta, '{}'::jsonb),
      'uom_id', v_uom_id
    );
  else
    if coalesce(jsonb_typeof(p_doc -> 'new_lot_doc'), 'null') <> 'object'
       or nullif(btrim(coalesce(p_doc #>> '{new_lot_doc,lot_no}', '')), '') is null then
      raise exception 'IST214: new lot number and attributes are required';
    end if;
    v_attr_values := coalesce(p_doc #> '{new_lot_doc,attr_values}', '[]'::jsonb);
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_tenant,
      v_material.material_type_id,
      v_attr_values
    );
    v_snapshot := jsonb_build_object(
      'material_code', v_material.material_code,
      'material_name', v_material.material_name,
      'lot_no', p_doc #>> '{new_lot_doc,lot_no}',
      'expires_at', p_doc #>> '{new_lot_doc,expires_at}',
      'lot_status', 'new',
      'lot_meta', coalesce(p_doc #> '{new_lot_doc,meta}', '{}'::jsonb),
      'lot_attrs', v_attr_values,
      'uom_id', v_uom_id
    );
  end if;

  select coalesce(max(line_no), 0) + 1 into v_line_no
  from public.inv_stocktake_line
  where stocktake_id = p_stocktake_id;

  insert into public.inv_stocktake_line (
    tenant_id, stocktake_id, line_no, line_kind, material_id, uom_id,
    lot_id, site_id, position_snapshot, expected_qty, new_lot_doc,
    created_by, updated_by
  ) values (
    v_tenant, p_stocktake_id, v_line_no, 'unexpected', v_material_id, v_uom_id,
    v_lot_id, v_stocktake.site_id, v_snapshot, 0,
    case when v_lot_id is null then p_doc -> 'new_lot_doc' else null end,
    v_actor, v_actor
  ) returning * into v_line;

  update public.inv_stocktake set updated_by = v_actor
  where tenant_id = v_tenant and id = p_stocktake_id
  returning row_version into v_expected;

  return jsonb_build_object('line', to_jsonb(v_line), 'row_version', v_expected);
end;
$$;
comment on function public.inventory_stocktake_unexpected_add(uuid, jsonb) is '{"version":3}';

create or replace function public.inventory_stocktake_count_save(
  p_stocktake_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_stocktake public.inv_stocktake%rowtype;
  v_expected bigint;
  v_row jsonb;
  v_line public.inv_stocktake_line%rowtype;
  v_entry public.inv_stocktake_count_entry%rowtype;
  v_qty numeric;
  v_request_key text;
  v_round integer;
  v_results jsonb := '[]'::jsonb;
begin
  v_tenant := public._assert_tenant();
  v_actor := auth.uid();
  v_expected := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  if coalesce(jsonb_typeof(p_doc -> 'rows'), 'null') <> 'array' then
    raise exception 'IST215: rows array is required';
  end if;

  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id
  for update;
  if not found or v_stocktake.status <> 'counting' then
    raise exception 'IST216: stocktake is not accepting counts';
  end if;
  if v_expected is null then
    raise exception 'IST409: stale stocktake row version';
  end if;
  if v_stocktake.row_version <> v_expected then
    for v_row in select value from jsonb_array_elements(p_doc -> 'rows')
    loop
      v_qty := nullif(btrim(coalesce(v_row ->> 'counted_qty', '')), '')::numeric;
      v_request_key := nullif(btrim(coalesce(v_row ->> 'request_key', '')), '');
      select * into v_entry
      from public.inv_stocktake_count_entry entry
      where entry.tenant_id = v_tenant and entry.request_key = v_request_key;
      if not found
         or v_qty is null
         or v_entry.stocktake_line_id is distinct from (v_row ->> 'line_id')::uuid
         or v_entry.counted_qty is distinct from round(v_qty, 6) then
        raise exception 'IST409: stale stocktake row version';
      end if;
      v_results := v_results || jsonb_build_array(to_jsonb(v_entry));
    end loop;
    return jsonb_build_object('entries', v_results, 'row_version', v_stocktake.row_version);
  end if;

  for v_row in select value from jsonb_array_elements(p_doc -> 'rows')
  loop
    v_qty := nullif(btrim(coalesce(v_row ->> 'counted_qty', '')), '')::numeric;
    v_request_key := nullif(btrim(coalesce(v_row ->> 'request_key', '')), '');
    if v_qty is null or v_qty < 0 or v_request_key is null then
      raise exception 'IST217: non-negative counted_qty and request_key are required';
    end if;

    select * into v_entry
    from public.inv_stocktake_count_entry entry
    where entry.tenant_id = v_tenant and entry.request_key = v_request_key;
    if found then
      if v_entry.stocktake_line_id is distinct from (v_row ->> 'line_id')::uuid
         or v_entry.counted_qty is distinct from round(v_qty, 6) then
        raise exception 'IST218: count request key was reused with different data';
      end if;
      v_results := v_results || jsonb_build_array(to_jsonb(v_entry));
      continue;
    end if;

    select * into v_line
    from public.inv_stocktake_line line
    where line.tenant_id = v_tenant
      and line.stocktake_id = p_stocktake_id
      and line.id = (v_row ->> 'line_id')::uuid
    for update;
    if not found then
      raise exception 'IST219: stocktake line not found';
    end if;
    if v_line.row_version <> nullif(btrim(coalesce(v_row ->> 'expected_line_row_version', '')), '')::bigint then
      raise exception 'IST409: stale stocktake line row version';
    end if;
    if v_line.count_status = 'accepted' then
      raise exception 'IST220: accepted line requires recount before another count';
    end if;
    if v_line.line_kind = 'unexpected' and v_line.lot_id is null and v_qty <= 0 then
      raise exception 'IST221: a new unexpected lot requires positive quantity';
    end if;

    select coalesce(max(count_round), 0) + 1 into v_round
    from public.inv_stocktake_count_entry
    where stocktake_line_id = v_line.id;

    insert into public.inv_stocktake_count_entry (
      tenant_id, stocktake_line_id, count_round, counted_qty,
      counted_by, note, request_key
    ) values (
      v_tenant, v_line.id, v_round, round(v_qty, 6), v_actor,
      nullif(btrim(v_row ->> 'note'), ''), v_request_key
    ) returning * into v_entry;

    update public.inv_stocktake_line
       set latest_count_entry_id = v_entry.id,
           latest_counted_qty = v_entry.counted_qty,
           count_status = 'counted',
           updated_by = v_actor
     where tenant_id = v_tenant and id = v_line.id;

    v_results := v_results || jsonb_build_array(to_jsonb(v_entry));
  end loop;

  update public.inv_stocktake set updated_by = v_actor
  where tenant_id = v_tenant and id = p_stocktake_id
  returning row_version into v_expected;

  return jsonb_build_object('entries', v_results, 'row_version', v_expected);
end;
$$;
comment on function public.inventory_stocktake_count_save(uuid, jsonb) is '{"version":1}';

create or replace function public.inventory_stocktake_submit(
  p_stocktake_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_expected bigint;
  v_stocktake public.inv_stocktake%rowtype;
begin
  v_tenant := public._assert_tenant();
  v_actor := auth.uid();
  v_expected := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id
  for update;
  if not found or v_stocktake.status <> 'counting' then
    raise exception 'IST222: counting stocktake not found';
  end if;
  if v_expected is null or v_stocktake.row_version <> v_expected then
    raise exception 'IST409: stale stocktake row version';
  end if;
  if exists (
    select 1 from public.inv_stocktake_line line
    where line.stocktake_id = p_stocktake_id
      and (line.latest_count_entry_id is null or line.latest_counted_qty is null)
  ) then
    raise exception 'IST223: every stocktake line requires an explicit count';
  end if;
  if exists (
    select 1
    from public.inv_stocktake_line line
    where line.stocktake_id = p_stocktake_id
      and line.line_kind = 'unexpected'
      and line.lot_id is null
      and coalesce(line.latest_counted_qty, 0) <= 0
  ) then
    raise exception 'IST250: an unexpected new lot requires a positive count';
  end if;

  update public.inv_stocktake_line
     set accepted_count_entry_id = latest_count_entry_id,
         final_counted_qty = latest_counted_qty,
         variance_qty = 0,
         count_status = 'accepted',
         updated_by = v_actor
   where tenant_id = v_tenant
     and stocktake_id = p_stocktake_id
     and latest_counted_qty = expected_qty;

  update public.inv_stocktake
     set status = 'review',
         submitted_at = now(),
         submitted_by = v_actor,
         updated_by = v_actor
   where tenant_id = v_tenant and id = p_stocktake_id
  returning * into v_stocktake;

  return jsonb_build_object('stocktake', to_jsonb(v_stocktake));
end;
$$;
comment on function public.inventory_stocktake_submit(uuid, jsonb) is '{"version":2}';

create or replace function public.inventory_stocktake_review_save(
  p_stocktake_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_expected bigint;
  v_stocktake public.inv_stocktake%rowtype;
  v_row jsonb;
  v_line public.inv_stocktake_line%rowtype;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_expected := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  if coalesce(jsonb_typeof(p_doc -> 'rows'), 'null') <> 'array' then
    raise exception 'IST224: review rows array is required';
  end if;
  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id
  for update;
  if not found or v_stocktake.status <> 'review' then
    raise exception 'IST225: review stocktake not found';
  end if;
  if v_expected is null or v_stocktake.row_version <> v_expected then
    raise exception 'IST409: stale stocktake row version';
  end if;

  for v_row in select value from jsonb_array_elements(p_doc -> 'rows')
  loop
    select * into v_line
    from public.inv_stocktake_line line
    where line.tenant_id = v_tenant
      and line.stocktake_id = p_stocktake_id
      and line.id = (v_row ->> 'line_id')::uuid
    for update;
    if not found or v_line.latest_count_entry_id is null then
      raise exception 'IST226: counted stocktake line not found';
    end if;
    if v_line.row_version <> nullif(btrim(coalesce(v_row ->> 'expected_line_row_version', '')), '')::bigint then
      raise exception 'IST409: stale stocktake line row version';
    end if;
    if v_line.latest_counted_qty <> v_line.expected_qty
       and nullif(btrim(coalesce(v_row ->> 'reason_code', '')), '') is null then
      raise exception 'IST227: a variance reason is required';
    end if;
    if (v_row ->> 'reason_code') in ('不明', 'その他', 'unknown', 'other')
       and nullif(btrim(coalesce(v_row ->> 'reason', '')), '') is null then
      raise exception 'IST228: variance reason detail is required';
    end if;
    update public.inv_stocktake_line
       set accepted_count_entry_id = latest_count_entry_id,
           final_counted_qty = latest_counted_qty,
           variance_qty = latest_counted_qty - expected_qty,
           count_status = 'accepted',
           variance_reason_code = nullif(btrim(v_row ->> 'reason_code'), ''),
           variance_reason = nullif(btrim(v_row ->> 'reason'), ''),
           updated_by = v_actor
     where tenant_id = v_tenant and id = v_line.id;
  end loop;

  update public.inv_stocktake set updated_by = v_actor
  where tenant_id = v_tenant and id = p_stocktake_id
  returning row_version into v_expected;
  return jsonb_build_object('row_version', v_expected);
end;
$$;
comment on function public.inventory_stocktake_review_save(uuid, jsonb) is '{"version":1}';

create or replace function public.inventory_stocktake_recount(
  p_stocktake_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_expected bigint;
  v_line_id uuid;
  v_stocktake public.inv_stocktake%rowtype;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_expected := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  if nullif(btrim(coalesce(p_doc ->> 'reason', '')), '') is null
     or coalesce(jsonb_typeof(p_doc -> 'line_ids'), 'null') <> 'array' then
    raise exception 'IST229: recount line IDs and reason are required';
  end if;
  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id
  for update;
  if not found or v_stocktake.status <> 'review' then
    raise exception 'IST230: review stocktake not found';
  end if;
  if v_expected is null or v_stocktake.row_version <> v_expected then
    raise exception 'IST409: stale stocktake row version';
  end if;

  for v_line_id in
    select value::uuid from jsonb_array_elements_text(p_doc -> 'line_ids') value
  loop
    update public.inv_stocktake_line
       set accepted_count_entry_id = null,
           final_counted_qty = null,
           variance_qty = null,
           count_status = 'recount_required',
           variance_reason_code = 'recount',
           variance_reason = p_doc ->> 'reason',
           updated_by = v_actor
     where tenant_id = v_tenant and stocktake_id = p_stocktake_id and id = v_line_id;
    if not found then
      raise exception 'IST231: recount line not found';
    end if;
  end loop;

  update public.inv_stocktake
     set status = 'counting', updated_by = v_actor
   where tenant_id = v_tenant and id = p_stocktake_id
  returning * into v_stocktake;
  return jsonb_build_object('stocktake', to_jsonb(v_stocktake));
end;
$$;
comment on function public.inventory_stocktake_recount(uuid, jsonb) is '{"version":1}';

create or replace function public.inventory_stocktake_post_preview(
  p_stocktake_id uuid,
  p_doc jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
stable
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_stocktake public.inv_stocktake%rowtype;
  v_rows jsonb;
  v_hash text;
  v_increase numeric;
  v_decrease numeric;
begin
  v_tenant := public._assert_tenant_admin();
  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id;
  if not found or v_stocktake.status <> 'review' then
    raise exception 'IST232: review stocktake not found';
  end if;
  if exists (
    select 1 from public.inv_stocktake_line line
    where line.stocktake_id = p_stocktake_id and line.count_status <> 'accepted'
  ) then
    raise exception 'IST233: every line must be accepted before posting';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'line_id', line.id,
    'line_no', line.line_no,
    'material_id', line.material_id,
    'lot_id', line.lot_id,
    'uom_id', line.uom_id,
    'expected_qty', line.expected_qty,
    'counted_qty', line.final_counted_qty,
    'variance_qty', line.variance_qty,
    'reason_code', line.variance_reason_code,
    'reason', line.variance_reason,
    'new_lot_doc', line.new_lot_doc,
    'row_version', line.row_version
  ) order by line.line_no), '[]'::jsonb),
  coalesce(sum(greatest(line.variance_qty, 0)), 0),
  coalesce(sum(abs(least(line.variance_qty, 0))), 0)
    into v_rows, v_increase, v_decrease
  from public.inv_stocktake_line line
  where line.tenant_id = v_tenant and line.stocktake_id = p_stocktake_id;

  v_hash := encode(extensions.digest(jsonb_build_object(
    'stocktake_id', p_stocktake_id,
    'row_version', v_stocktake.row_version,
    'rows', v_rows
  )::text, 'sha256'), 'hex');

  return jsonb_build_object(
    'stocktake_id', p_stocktake_id,
    'row_version', v_stocktake.row_version,
    'increase_qty', round(v_increase, 6),
    'decrease_qty', round(v_decrease, 6),
    'rows', v_rows,
    'preview_hash', v_hash
  );
end;
$$;
comment on function public.inventory_stocktake_post_preview(uuid, jsonb) is '{"version":1}';

create or replace function public.inventory_stocktake_post(
  p_stocktake_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_stocktake public.inv_stocktake%rowtype;
  v_expected bigint;
  v_request_key text;
  v_preview_hash text;
  v_preview jsonb;
  v_snapshot jsonb;
  v_command jsonb;
  v_receipt_id uuid;
  v_line public.inv_stocktake_line%rowtype;
  v_lot public.lot%rowtype;
  v_lot_id uuid;
  v_material_type_id uuid;
  v_delta numeric;
  v_increase_movement_id uuid;
  v_decrease_movement_id uuid;
  v_movement_id uuid;
  v_movement_line_id uuid;
  v_increase_line_no integer := 0;
  v_decrease_line_no integer := 0;
  v_position_qty numeric;
  v_result jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'IST234: posting document is required';
  end if;
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_expected := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_preview_hash := nullif(btrim(coalesce(p_doc ->> 'preview_hash', '')), '');
  if v_expected is null or v_request_key is null or v_preview_hash is null then
    raise exception 'IST235: row version, request key, and preview hash are required';
  end if;

  v_command := public._equipment_command_begin(
    v_tenant,
    'inventory_stocktake_post',
    v_request_key,
    encode(extensions.digest(p_doc::text, 'sha256'), 'hex')
  );
  if coalesce((v_command ->> 'replay')::boolean, false) then
    return v_command -> 'result';
  end if;
  v_receipt_id := (v_command ->> 'receipt_id')::uuid;

  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id;
  if not found then
    raise exception 'IST236: stocktake not found';
  end if;
  perform public._inventory_stocktake_lock_site_exclusive(v_tenant, v_stocktake.site_id);
  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id
  for update;
  if v_stocktake.status <> 'review' then
    raise exception 'IST237: stocktake is not ready to post';
  end if;
  if v_stocktake.row_version <> v_expected then
    raise exception 'IST409: stale stocktake row version';
  end if;

  perform 1 from public.inv_stocktake_line line
  where line.tenant_id = v_tenant and line.stocktake_id = p_stocktake_id
  order by line.id for update;
  perform 1 from public.inv_stocktake_count_entry entry
  where entry.tenant_id = v_tenant
    and entry.stocktake_line_id in (
      select id from public.inv_stocktake_line where stocktake_id = p_stocktake_id
    )
  order by entry.id for update;

  v_preview := public.inventory_stocktake_post_preview(p_stocktake_id, '{}'::jsonb);
  if v_preview ->> 'preview_hash' <> v_preview_hash then
    raise exception 'IST238: stocktake preview is stale';
  end if;
  v_snapshot := public._inventory_stocktake_site_snapshot(v_tenant, v_stocktake.site_id);
  if v_snapshot ->> 'ledger_hash' is distinct from v_stocktake.snapshot_ledger_hash
     or v_snapshot ->> 'projection_hash' is distinct from v_stocktake.snapshot_projection_hash
     or not coalesce((v_snapshot ->> 'reconciled')::boolean, false)
     or not coalesce((v_snapshot ->> 'lot_consistent')::boolean, false) then
    raise exception 'IST239: inventory changed after stocktake start';
  end if;

  -- Attribute definitions can change during a long-running count. Revalidate
  -- every lot that this post will create while the stocktake rows are locked.
  for v_line in
    select *
    from public.inv_stocktake_line line
    where line.tenant_id = v_tenant
      and line.stocktake_id = p_stocktake_id
      and line.lot_id is null
      and line.variance_qty > 0
    order by line.line_no
  loop
    select material.material_type_id into v_material_type_id
    from mes.mst_material material
    where material.tenant_id = v_tenant
      and material.id = v_line.material_id
      and material.status = 'active';
    if not found or v_material_type_id is null then
      raise exception 'IST250: new-lot material type is unavailable';
    end if;
    perform public._inventory_stocktake_validate_new_lot_attrs(
      v_tenant,
      v_material_type_id,
      coalesce(v_line.new_lot_doc -> 'attr_values', '[]'::jsonb)
    );
  end loop;

  update public.inv_stocktake
     set status = 'posting', updated_by = v_actor
   where tenant_id = v_tenant and id = p_stocktake_id
  returning * into v_stocktake;
  perform set_config('app.stocktake_post_id', p_stocktake_id::text, true);

  if exists (
    select 1 from public.inv_stocktake_line
    where stocktake_id = p_stocktake_id and variance_qty > 0
  ) then
    v_increase_movement_id := public._raw_material_posted_movement(
      v_tenant,
      v_stocktake.stocktake_no || '-INC',
      'adjustment',
      now(),
      null,
      v_stocktake.site_id,
      'stocktake_increase',
      v_stocktake.notes,
      jsonb_build_object('source', 'inventory_stocktake_post', 'stocktake_id', p_stocktake_id)
    );
  end if;
  if exists (
    select 1 from public.inv_stocktake_line
    where stocktake_id = p_stocktake_id and variance_qty < 0
  ) then
    v_decrease_movement_id := public._raw_material_posted_movement(
      v_tenant,
      v_stocktake.stocktake_no || '-DEC',
      'adjustment',
      now(),
      v_stocktake.site_id,
      null,
      'stocktake_decrease',
      v_stocktake.notes,
      jsonb_build_object('source', 'inventory_stocktake_post', 'stocktake_id', p_stocktake_id)
    );
  end if;

  for v_line in
    select * from public.inv_stocktake_line line
    where line.tenant_id = v_tenant and line.stocktake_id = p_stocktake_id
    order by line.line_no
  loop
    v_delta := round(v_line.variance_qty, 6);
    if v_delta = 0 then
      continue;
    end if;
    v_lot_id := v_line.lot_id;
    if v_lot_id is null then
      insert into public.lot (
        tenant_id, lot_no, material_id, site_id, expires_at,
        qty, uom_id, status, meta, notes
      ) values (
        v_tenant,
        v_line.new_lot_doc ->> 'lot_no',
        v_line.material_id,
        v_stocktake.site_id,
        nullif(v_line.new_lot_doc ->> 'expires_at', '')::timestamptz,
        0,
        v_line.uom_id,
        'consumed',
        coalesce(v_line.new_lot_doc -> 'meta', '{}'::jsonb)
          || jsonb_build_object('source', 'inventory_stocktake_post', 'stocktake_id', p_stocktake_id),
        nullif(v_line.new_lot_doc ->> 'notes', '')
      ) returning * into v_lot;
      v_lot_id := v_lot.id;
      perform public._raw_material_save_lot_attrs(
        v_tenant,
        v_lot_id,
        coalesce(v_line.new_lot_doc -> 'attr_values', '[]'::jsonb),
        '[]'::jsonb
      );
      update public.inv_stocktake_line
         set lot_id = v_lot_id,
             position_snapshot = position_snapshot || jsonb_build_object('lot_id', v_lot_id),
             updated_by = v_actor
       where id = v_line.id;
    else
      perform public._lock_lots(array[v_lot_id]);
      select * into v_lot
      from public.lot lot
      where lot.tenant_id = v_tenant and lot.id = v_lot_id
      for update;
      if not found or v_lot.material_id is distinct from v_line.material_id
         or v_lot.uom_id is distinct from v_line.uom_id then
        raise exception 'IST240: stocktake lot identity changed';
      end if;
    end if;

    if v_delta > 0 then
      v_movement_id := v_increase_movement_id;
      v_increase_line_no := v_increase_line_no + 1;
      insert into public.inv_movement_lines (
        tenant_id, movement_id, line_no, material_id, lot_id, qty, uom_id, meta
      ) values (
        v_tenant, v_movement_id, v_increase_line_no, v_line.material_id,
        v_lot_id, v_delta, v_line.uom_id,
        jsonb_build_object('stocktake_id', p_stocktake_id, 'stocktake_line_id', v_line.id, 'lot_id', v_lot_id)
      ) returning id into v_movement_line_id;
      insert into public.lot_edge (
        tenant_id, movement_id, movement_line_id, edge_type,
        from_lot_id, to_lot_id, qty, uom_id, meta
      ) values (
        v_tenant, v_movement_id, v_movement_line_id, 'PRODUCE',
        null, v_lot_id, v_delta, v_line.uom_id,
        jsonb_build_object('source', 'inventory_stocktake_post', 'stocktake_id', p_stocktake_id)
      );
      insert into public.inv_inventory (
        tenant_id, site_id, equipment_id, lot_id, qty, uom_id
      ) values (
        v_tenant, v_stocktake.site_id, null, v_lot_id, v_delta, v_line.uom_id
      ) on conflict (
        tenant_id, lot_id, site_id,
        (coalesce(equipment_id, '00000000-0000-0000-0000-000000000000'::uuid)), uom_id
      ) do update set qty = public.inv_inventory.qty + excluded.qty;
    else
      v_movement_id := v_decrease_movement_id;
      v_decrease_line_no := v_decrease_line_no + 1;
      update public.inv_inventory inventory
         set qty = inventory.qty + v_delta
       where inventory.tenant_id = v_tenant
         and inventory.site_id = v_stocktake.site_id
         and inventory.equipment_id is null
         and inventory.lot_id = v_lot_id
         and inventory.uom_id = v_line.uom_id
      returning qty into v_position_qty;
      if not found or v_position_qty < 0 then
        raise exception 'IST241: stocktake decrease would make site inventory negative';
      end if;
      insert into public.inv_movement_lines (
        tenant_id, movement_id, line_no, material_id, lot_id, qty, uom_id, meta
      ) values (
        v_tenant, v_movement_id, v_decrease_line_no, v_line.material_id,
        v_lot_id, abs(v_delta), v_line.uom_id,
        jsonb_build_object('stocktake_id', p_stocktake_id, 'stocktake_line_id', v_line.id, 'lot_id', v_lot_id)
      ) returning id into v_movement_line_id;
      insert into public.lot_edge (
        tenant_id, movement_id, movement_line_id, edge_type,
        from_lot_id, to_lot_id, qty, uom_id, meta
      ) values (
        v_tenant, v_movement_id, v_movement_line_id, 'CONSUME',
        v_lot_id, null, abs(v_delta), v_line.uom_id,
        jsonb_build_object('source', 'inventory_stocktake_post', 'stocktake_id', p_stocktake_id)
      );
    end if;

    update public.lot lot
       set qty = lot.qty + v_delta,
           status = case when lot.qty + v_delta = 0 then 'consumed' else 'active' end,
           updated_at = now()
     where lot.tenant_id = v_tenant and lot.id = v_lot_id
    returning qty into v_position_qty;
    if not found or v_position_qty < 0 then
      raise exception 'IST242: stocktake adjustment would make lot total negative';
    end if;
    update public.inv_stocktake_line
       set adjustment_movement_line_id = v_movement_line_id,
           updated_by = v_actor
     where id = v_line.id;
  end loop;

  delete from public.inv_inventory inventory
  where inventory.tenant_id = v_tenant
    and inventory.site_id = v_stocktake.site_id
    and inventory.equipment_id is null
    and inventory.qty = 0;

  update public.inv_stocktake
     set status = 'posted',
         increase_movement_id = v_increase_movement_id,
         decrease_movement_id = v_decrease_movement_id,
         approved_at = now(), approved_by = v_actor,
         posted_at = now(), posted_by = v_actor,
         updated_by = v_actor
   where tenant_id = v_tenant and id = p_stocktake_id
  returning * into v_stocktake;

  v_result := jsonb_build_object(
    'stocktake', to_jsonb(v_stocktake),
    'increase_movement_id', v_increase_movement_id,
    'decrease_movement_id', v_decrease_movement_id
  );
  return public._equipment_command_finish(
    v_tenant, v_receipt_id, v_result, 'inv_stocktake', p_stocktake_id
  );
end;
$$;
comment on function public.inventory_stocktake_post(uuid, jsonb) is '{"version":3}';

create or replace function public.inventory_stocktake_cancel(
  p_stocktake_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_expected bigint;
  v_reason text;
  v_stocktake public.inv_stocktake%rowtype;
begin
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_expected := nullif(btrim(coalesce(p_doc ->> 'expected_row_version', '')), '')::bigint;
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  if v_expected is null or v_reason is null then
    raise exception 'IST243: row version and cancellation reason are required';
  end if;
  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id;
  if not found then
    raise exception 'IST244: stocktake not found';
  end if;
  perform public._inventory_stocktake_lock_site_exclusive(v_tenant, v_stocktake.site_id);
  select * into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = v_tenant and stocktake.id = p_stocktake_id
  for update;
  if v_stocktake.status not in ('draft', 'counting', 'review') then
    raise exception 'IST245: stocktake cannot be cancelled in status %', v_stocktake.status;
  end if;
  if v_stocktake.row_version <> v_expected then
    raise exception 'IST409: stale stocktake row version';
  end if;
  update public.inv_stocktake
     set status = 'cancelled',
         cancelled_at = now(), cancelled_by = v_actor,
         cancel_reason = v_reason, updated_by = v_actor
   where tenant_id = v_tenant and id = p_stocktake_id
  returning * into v_stocktake;
  return to_jsonb(v_stocktake);
end;
$$;
comment on function public.inventory_stocktake_cancel(uuid, jsonb) is '{"version":1}';

create or replace function mes.trg_batch_material_actual_inventory_claim()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, mes
as $$
declare
  v_step_status text;
begin
  if tg_op = 'DELETE' then
    select step.status::text into v_step_status
    from mes.batch_step step
    where step.tenant_id = old.tenant_id and step.id = old.batch_step_id;
    if old.inventory_issue_movement_id is not null
       or old.inventory_reversal_movement_id is not null
       or old.inventory_correction_of_movement_id is not null
       or (old.consumption_outcome = 'no_use' and v_step_status in ('completed', 'skipped', 'cancelled')) then
      raise exception 'BMC001: inventory-effective or terminal material actual history cannot be deleted';
    end if;
    return old;
  end if;

  if new.actual_qty > 0 then
    if new.consumption_outcome is distinct from 'used'
       or nullif(btrim(coalesce(new.no_use_reason, '')), '') is not null then
      raise exception 'BMC002: positive material actual requires used outcome and no no-use reason';
    end if;
  elsif new.actual_qty = 0 then
    if new.consumption_outcome is distinct from 'no_use'
       or new.batch_material_plan_id is null
       or nullif(btrim(coalesce(new.no_use_reason, '')), '') is null
       or new.inventory_issue_movement_id is not null
       or new.inventory_reversal_movement_id is not null then
      raise exception 'BMC003: zero actual requires typed plan, no-use outcome/reason, and no movement claim';
    end if;
  else
    raise exception 'BMC004: material actual quantity cannot be negative';
  end if;

  if tg_op = 'UPDATE' then
    if old.inventory_issue_movement_id is not null
       and new.inventory_issue_movement_id is distinct from old.inventory_issue_movement_id then
      raise exception 'BMC005: issue movement claim is immutable';
    end if;
    if old.inventory_reversal_movement_id is not null
       and new.inventory_reversal_movement_id is distinct from old.inventory_reversal_movement_id then
      raise exception 'BMC006: reversal movement claim is immutable';
    end if;
    if old.inventory_correction_of_movement_id is not null
       and new.inventory_correction_of_movement_id is distinct from old.inventory_correction_of_movement_id then
      raise exception 'BMC007: correction reference is immutable';
    end if;
    if old.inventory_issue_movement_id is not null
       or old.inventory_correction_of_movement_id is not null then
      if new.batch_id is distinct from old.batch_id
         or new.batch_step_id is distinct from old.batch_step_id
         or new.material_id is distinct from old.material_id
         or new.lot_id is distinct from old.lot_id
         or new.actual_qty is distinct from old.actual_qty
         or new.uom_id is distinct from old.uom_id
         or new.consumed_at is distinct from old.consumed_at
         or new.batch_material_plan_id is distinct from old.batch_material_plan_id
         or new.snapshot_json is distinct from old.snapshot_json
         or new.consumption_outcome is distinct from old.consumption_outcome
         or new.no_use_reason is distinct from old.no_use_reason then
        raise exception 'BMC008: claimed material actual identity is immutable';
      end if;
    end if;
  end if;

  if new.inventory_issue_movement_id is not null and not exists (
    select 1 from public.inv_movements movement
    where movement.id = new.inventory_issue_movement_id
      and movement.tenant_id = new.tenant_id
      and movement.doc_type = 'production_issue'
      and movement.status in ('open', 'posted', 'void')
  ) then
    raise exception 'BMC009: issue claim must name a same-tenant production issue';
  end if;
  if new.inventory_reversal_movement_id is not null and not exists (
    select 1 from public.inv_movements movement
    where movement.id = new.inventory_reversal_movement_id
      and movement.tenant_id = new.tenant_id
      and movement.doc_type = 'adjustment'
      and movement.status in ('open', 'posted')
  ) then
    raise exception 'BMC010: reversal claim must name a same-tenant adjustment';
  end if;
  if new.inventory_correction_of_movement_id is not null and not exists (
    select 1 from public.inv_movements movement
    where movement.id = new.inventory_correction_of_movement_id
      and movement.tenant_id = new.tenant_id
      and movement.doc_type = 'production_issue'
  ) then
    raise exception 'BMC011: correction reference must name a same-tenant production issue';
  end if;
  if new.batch_material_plan_id is not null and not exists (
    select 1
    from mes.batch_material_plan plan
    where plan.tenant_id = new.tenant_id
      and plan.id = new.batch_material_plan_id
      and plan.batch_id = new.batch_id
      and (plan.batch_step_id is null or plan.batch_step_id = new.batch_step_id)
      and plan.material_id = new.material_id
      and plan.uom_id = new.uom_id
  ) then
    raise exception 'BMC016: material actual does not match its linked material plan';
  end if;
  return new;
end;
$$;
comment on function mes.trg_batch_material_actual_inventory_claim() is '{"version":2}';

drop trigger if exists trg_batch_material_actual_inventory_claim on mes.batch_material_actual;
create trigger trg_batch_material_actual_inventory_claim
before insert or update or delete on mes.batch_material_actual
for each row execute function mes.trg_batch_material_actual_inventory_claim();

create or replace function mes.trg_batch_material_actual_claim_deferred()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, mes
as $$
begin
  if new.inventory_issue_movement_id is not null then
    if not exists (
      select 1
      from public.inv_movements movement
      where movement.tenant_id = new.tenant_id
        and movement.id = new.inventory_issue_movement_id
        and movement.doc_type = 'production_issue'
        and (
          movement.status = 'posted'
          or (
            movement.status = 'void'
            and new.inventory_reversal_movement_id is not null
          )
        )
    ) or not exists (
      select 1
      from public.inv_movement_lines line
      where line.tenant_id = new.tenant_id
        and line.movement_id = new.inventory_issue_movement_id
        and line.meta ->> 'batch_material_actual_id' = new.id::text
    ) or round(new.actual_qty, 6) <> coalesce((
      select round(sum(line.qty), 6)
      from public.inv_movement_lines line
      where line.tenant_id = new.tenant_id
        and line.movement_id = new.inventory_issue_movement_id
        and line.meta ->> 'batch_material_actual_id' = new.id::text
    ), 0) then
      raise exception 'BMC012: issue claim has no effective matching movement line';
    end if;
  end if;
  if new.inventory_reversal_movement_id is not null and not exists (
    select 1
    from public.inv_movements reversal
    where reversal.tenant_id = new.tenant_id
      and reversal.id = new.inventory_reversal_movement_id
      and reversal.doc_type = 'adjustment'
      and reversal.status = 'posted'
      and reversal.reversal_of_movement_id = new.inventory_issue_movement_id
  ) then
    raise exception 'BMC013: reversal claim is not an effective inverse of the issue';
  end if;
  return null;
end;
$$;
comment on function mes.trg_batch_material_actual_claim_deferred() is '{"version":2}';

drop trigger if exists trg_batch_material_actual_claim_deferred on mes.batch_material_actual;
create constraint trigger trg_batch_material_actual_claim_deferred
after insert or update on mes.batch_material_actual
deferrable initially deferred
for each row execute function mes.trg_batch_material_actual_claim_deferred();

create or replace function public.batch_step_material_consumption_preview(
  p_batch_step_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
stable
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_step record;
  v_actual mes.batch_material_actual%rowtype;
  v_actual_id uuid;
  v_actual_ids uuid[];
  v_actual_id_count integer;
  v_distinct_actual_id_count integer;
  v_mode text;
  v_source_site_id uuid;
  v_common_site_id uuid;
  v_source_equipment_id uuid;
  v_allocation_id uuid;
  v_remaining numeric;
  v_take numeric;
  v_candidate record;
  v_allocations jsonb := '[]'::jsonb;
  v_actuals jsonb := '[]'::jsonb;
  v_hash text;
  v_correction_mode boolean;
begin
  if p_batch_step_id is null or p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'BMC101: batch step and preview document are required';
  end if;
  if coalesce(jsonb_typeof(p_doc -> 'actual_ids'), 'null') <> 'array' then
    raise exception 'BMC102: actual_ids array is required';
  end if;
  select coalesce(array_agg(value::uuid order by value), '{}'::uuid[]),
         count(*)::integer,
         count(distinct value::uuid)::integer
    into v_actual_ids, v_actual_id_count, v_distinct_actual_id_count
  from jsonb_array_elements_text(p_doc -> 'actual_ids') value;
  if coalesce(array_length(v_actual_ids, 1), 0) = 0 then
    raise exception 'BMC103: at least one material actual is required';
  end if;
  if v_actual_id_count <> v_distinct_actual_id_count then
    raise exception 'BMC122: duplicate material actual IDs are not allowed';
  end if;

  v_tenant := public._assert_tenant();
  v_correction_mode := coalesce(
    current_setting('app.material_consumption_correction_step_id', true),
    ''
  ) = p_batch_step_id::text;
  if coalesce((p_doc ->> 'correction_mode')::boolean, false) and not v_correction_mode then
    raise exception 'BMC123: correction mode is internal-only';
  end if;
  select step.id, step.batch_id, step.status::text as step_status,
         step.row_version as step_row_version,
         batch.row_version as batch_row_version,
         batch.manufacturing_site_id,
         batch.status::text as batch_status,
         batch.archived_at
    into v_step
  from mes.batch_step step
  join public.mes_batches batch
    on batch.tenant_id = step.tenant_id and batch.id = step.batch_id
  where step.tenant_id = v_tenant and step.id = p_batch_step_id;
  if not found then
    raise exception 'BMC104: batch step not found';
  end if;
  if not v_correction_mode and (
    v_step.archived_at is not null or v_step.batch_status = 'finished'
    or v_step.step_status in ('completed', 'skipped', 'cancelled')
  ) then
    raise exception 'BMC105: batch step is not open for material consumption';
  end if;
  if v_correction_mode and not public.app_is_tenant_admin(v_tenant) then
    raise exception 'BMC105: completed-step correction requires tenant admin';
  end if;

  foreach v_actual_id in array v_actual_ids
  loop
    select * into v_actual
    from mes.batch_material_actual actual
    where actual.tenant_id = v_tenant
      and actual.batch_step_id = p_batch_step_id
      and actual.id = v_actual_id;
    if not found then
      raise exception 'BMC106: material actual % not found', v_actual_id;
    end if;
    if v_actual.actual_qty <= 0 or v_actual.consumption_outcome <> 'used'
       or v_actual.inventory_issue_movement_id is not null then
      raise exception 'BMC107: material actual % is not eligible to post', v_actual_id;
    end if;

    select lower(coalesce(
      plan.requirement_json #>> '{execution,consumption_mode}',
      plan.requirement_json ->> 'consumption_mode',
      plan.snapshot_json #>> '{execution,consumption_mode}',
      plan.snapshot_json ->> 'consumption_mode',
      v_actual.snapshot_json ->> 'consumption_mode',
      case when v_actual.lot_id is null then 'estimate' else 'exact' end
    )) into v_mode
    from mes.batch_material_plan plan
    where plan.tenant_id = v_tenant and plan.id = v_actual.batch_material_plan_id;
    v_mode := coalesce(v_mode, case when v_actual.lot_id is null then 'estimate' else 'exact' end);
    if v_mode = 'backflush' then
      raise exception 'BMC108: backflush actuals post only with step completion';
    end if;
    if v_mode not in ('exact', 'estimate') then
      raise exception 'BMC109: unsupported consumption mode %', v_mode;
    end if;
    if v_mode = 'exact' and v_actual.lot_id is null then
      raise exception 'BMC110: exact consumption requires a selected lot';
    end if;

    v_source_site_id := nullif(btrim(coalesce(v_actual.snapshot_json ->> 'source_site_id', '')), '')::uuid;
    v_source_equipment_id := nullif(btrim(coalesce(v_actual.snapshot_json ->> 'source_equipment_id', '')), '')::uuid;
    v_allocation_id := nullif(btrim(coalesce(v_actual.snapshot_json ->> 'allocation_id', '')), '')::uuid;
    if v_source_site_id is null and v_source_equipment_id is not null then
      select equipment.site_id into v_source_site_id
      from public.mst_equipment equipment
      where equipment.tenant_id = v_tenant and equipment.id = v_source_equipment_id;
    end if;
    v_source_site_id := coalesce(v_source_site_id, v_step.manufacturing_site_id);
    if v_source_site_id is null then
      raise exception 'BMC111: source site cannot be resolved for actual %', v_actual_id;
    end if;
    if v_common_site_id is null then
      v_common_site_id := v_source_site_id;
    elsif v_common_site_id is distinct from v_source_site_id then
      raise exception 'BMC112: one posting event cannot mix source sites';
    end if;

    v_remaining := round(v_actual.actual_qty, 6);
    for v_candidate in
      select inventory.id as inventory_id,
             inventory.lot_id,
             inventory.qty as inventory_qty,
             lot.qty as lot_qty,
             lot.lot_no,
             lot.expires_at,
             lot.created_at
      from public.inv_inventory inventory
      join public.lot lot
        on lot.tenant_id = inventory.tenant_id and lot.id = inventory.lot_id
      where inventory.tenant_id = v_tenant
        and inventory.site_id = v_source_site_id
        and inventory.equipment_id is not distinct from v_source_equipment_id
        and inventory.uom_id = v_actual.uom_id
        and inventory.qty > 0
        and lot.material_id = v_actual.material_id
        and lot.status = 'active'
        and (v_actual.lot_id is null or inventory.lot_id = v_actual.lot_id)
        and public.lot_effective_created_at(lot.id) <= v_actual.consumed_at
      order by
        case when v_actual.lot_id is not null then 0 else 1 end,
        lot.expires_at nulls last,
        public.lot_effective_created_at(lot.id),
        lot.id
    loop
      exit when v_remaining <= 0;
      v_take := least(v_remaining, least(v_candidate.inventory_qty, v_candidate.lot_qty));
      continue when v_take <= 0;
      v_allocations := v_allocations || jsonb_build_array(jsonb_build_object(
        'actual_id', v_actual.id,
        'plan_id', v_actual.batch_material_plan_id,
        'material_id', v_actual.material_id,
        'lot_id', v_candidate.lot_id,
        'lot_no', v_candidate.lot_no,
        'inventory_id', v_candidate.inventory_id,
        'source_site_id', v_source_site_id,
        'source_equipment_id', v_source_equipment_id,
        'allocation_id', v_allocation_id,
        'qty', round(v_take, 6),
        'uom_id', v_actual.uom_id,
        'mode', v_mode
      ));
      v_remaining := round(v_remaining - v_take, 6);
    end loop;
    if v_remaining > 0 then
      raise exception 'BMC113: insufficient inventory for material actual %', v_actual_id;
    end if;
    v_actuals := v_actuals || jsonb_build_array(jsonb_build_object(
      'actual_id', v_actual.id,
      'material_id', v_actual.material_id,
      'requested_qty', v_actual.actual_qty,
      'uom_id', v_actual.uom_id,
      'mode', v_mode
    ));
  end loop;

  v_hash := encode(extensions.digest(jsonb_build_object(
    'batch_step_id', p_batch_step_id,
    'batch_row_version', v_step.batch_row_version,
    'step_row_version', v_step.step_row_version,
    'actuals', v_actuals,
    'allocations', v_allocations
  )::text, 'sha256'), 'hex');
  return jsonb_build_object(
    'batch_id', v_step.batch_id,
    'batch_step_id', p_batch_step_id,
    'batch_row_version', v_step.batch_row_version,
    'step_row_version', v_step.step_row_version,
    'source_site_id', v_common_site_id,
    'actuals', v_actuals,
    'allocations', v_allocations,
    'preview_hash', v_hash
  );
end;
$$;
comment on function public.batch_step_material_consumption_preview(uuid, jsonb) is '{"version":2}';

create or replace function public.batch_step_material_consumption_post(
  p_batch_step_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_request_key text;
  v_preview_hash text;
  v_expected_batch bigint;
  v_expected_step bigint;
  v_command jsonb;
  v_receipt_id uuid;
  v_preview jsonb;
  v_batch record;
  v_step record;
  v_actual_id uuid;
  v_lot_ids uuid[];
  v_allocation jsonb;
  v_actual record;
  v_movement_id uuid;
  v_movement_at timestamptz;
  v_line_id uuid;
  v_line_no integer := 0;
  v_remaining numeric;
  v_new_step_version bigint;
  v_result jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'BMC114: posting document is required';
  end if;
  v_tenant := public._assert_tenant();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_preview_hash := nullif(btrim(coalesce(p_doc ->> 'preview_hash', '')), '');
  v_expected_batch := nullif(btrim(coalesce(p_doc ->> 'expected_batch_row_version', '')), '')::bigint;
  v_expected_step := nullif(btrim(coalesce(p_doc ->> 'expected_step_row_version', '')), '')::bigint;
  if v_request_key is null or v_preview_hash is null
     or v_expected_batch is null or v_expected_step is null then
    raise exception 'BMC115: request key, preview hash, and batch/step versions are required';
  end if;

  v_command := public._equipment_command_begin(
    v_tenant, 'batch_step_material_consumption_post', v_request_key,
    encode(extensions.digest(p_doc::text, 'sha256'), 'hex')
  );
  if coalesce((v_command ->> 'replay')::boolean, false) then
    return v_command -> 'result';
  end if;
  v_receipt_id := (v_command ->> 'receipt_id')::uuid;

  select batch.id, batch.row_version into v_batch
  from public.mes_batches batch
  join mes.batch_step step
    on step.tenant_id = batch.tenant_id and step.batch_id = batch.id
  where batch.tenant_id = v_tenant and step.id = p_batch_step_id
  for update of batch;
  if not found or v_batch.row_version <> v_expected_batch then
    raise exception 'BMC409: stale batch row version';
  end if;
  select step.id, step.row_version, step.status::text into v_step
  from mes.batch_step step
  where step.tenant_id = v_tenant and step.id = p_batch_step_id
  for update;
  if not found or v_step.row_version <> v_expected_step then
    raise exception 'BMC409: stale batch step row version';
  end if;

  for v_actual_id in
    select value::uuid from jsonb_array_elements_text(p_doc -> 'actual_ids') value order by value
  loop
    perform 1 from mes.batch_material_actual actual
    where actual.tenant_id = v_tenant
      and actual.batch_step_id = p_batch_step_id and actual.id = v_actual_id
    for update;
    if not found then
      raise exception 'BMC116: selected material actual not found';
    end if;
  end loop;

  v_preview := public.batch_step_material_consumption_preview(p_batch_step_id, p_doc);
  if v_preview ->> 'preview_hash' <> v_preview_hash then
    raise exception 'BMC117: material consumption preview is stale';
  end if;
  perform public._inventory_stocktake_lock_sites_shared(
    v_tenant, array[(v_preview ->> 'source_site_id')::uuid]
  );
  perform public._inventory_assert_no_active_stocktake(
    v_tenant, array[(v_preview ->> 'source_site_id')::uuid], 'BMC118'
  );
  select coalesce(array_agg(distinct (value ->> 'lot_id')::uuid order by (value ->> 'lot_id')::uuid), '{}'::uuid[])
    into v_lot_ids
  from jsonb_array_elements(v_preview -> 'allocations');
  perform public._lock_lots(v_lot_ids);
  perform 1
  from public.inv_inventory inventory
  where inventory.tenant_id = v_tenant
    and inventory.id in (
      select (value ->> 'inventory_id')::uuid
      from jsonb_array_elements(v_preview -> 'allocations')
    )
  order by inventory.id
  for update;

  v_preview := public.batch_step_material_consumption_preview(p_batch_step_id, p_doc);
  if v_preview ->> 'preview_hash' <> v_preview_hash then
    raise exception 'BMC117: material consumption preview is stale';
  end if;

  v_movement_at := coalesce(nullif(p_doc ->> 'consumed_at', '')::timestamptz, now());
  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at, src_site_id,
    reason, notes, meta, created_by
  ) values (
    v_tenant,
    'RMUSE-' || left(replace(p_batch_step_id::text, '-', ''), 8)
      || '-' || upper(left(encode(extensions.digest(v_request_key, 'sha256'), 'hex'), 6)),
    'production_issue', 'open', v_movement_at,
    (v_preview ->> 'source_site_id')::uuid,
    nullif(btrim(p_doc ->> 'reason'), ''),
    nullif(btrim(p_doc ->> 'notes'), ''),
    jsonb_build_object(
      'source', 'batch_step_material_consumption_post',
      'batch_step_id', p_batch_step_id,
      'request_key', v_request_key
    ),
    v_actor
  ) returning id into v_movement_id;

  update mes.batch_material_actual actual
     set inventory_issue_movement_id = v_movement_id,
         inventory_posted_at = v_movement_at
   where actual.tenant_id = v_tenant
     and actual.batch_step_id = p_batch_step_id
     and actual.id in (
       select value::uuid from jsonb_array_elements_text(p_doc -> 'actual_ids') value
     )
     and actual.inventory_issue_movement_id is null;
  if not found then
    raise exception 'BMC119: material actual claim could not be reserved';
  end if;
  if exists (
    select 1 from mes.batch_material_actual actual
    where actual.tenant_id = v_tenant
      and actual.id in (
        select value::uuid from jsonb_array_elements_text(p_doc -> 'actual_ids') value
      )
      and actual.inventory_issue_movement_id is distinct from v_movement_id
  ) then
    raise exception 'BMC119: not every material actual claim could be reserved';
  end if;

  for v_allocation in select value from jsonb_array_elements(v_preview -> 'allocations')
  loop
    select actual.batch_id, actual.batch_material_plan_id into v_actual
    from mes.batch_material_actual actual
    where actual.tenant_id = v_tenant and actual.id = (v_allocation ->> 'actual_id')::uuid;

    if nullif(v_allocation ->> 'source_equipment_id', '') is not null then
      perform public._assert_equipment_material_decrease(
        v_tenant,
        (v_allocation ->> 'lot_id')::uuid,
        (v_allocation ->> 'source_site_id')::uuid,
        (v_allocation ->> 'source_equipment_id')::uuid,
        (v_allocation ->> 'uom_id')::uuid,
        (v_allocation ->> 'qty')::numeric,
        nullif(v_allocation ->> 'allocation_id', '')::uuid,
        v_actual.batch_id,
        p_batch_step_id,
        v_actual.batch_material_plan_id
      );
    end if;

    v_line_no := v_line_no + 1;
    insert into public.inv_movement_lines (
      tenant_id, movement_id, line_no, material_id, batch_id, lot_id,
      src_equipment_id, qty, uom_id, meta
    ) values (
      v_tenant, v_movement_id, v_line_no,
      (v_allocation ->> 'material_id')::uuid,
      v_actual.batch_id,
      (v_allocation ->> 'lot_id')::uuid,
      nullif(v_allocation ->> 'source_equipment_id', '')::uuid,
      (v_allocation ->> 'qty')::numeric,
      (v_allocation ->> 'uom_id')::uuid,
      jsonb_strip_nulls(jsonb_build_object(
        'source', 'batch_step_material_consumption_post',
        'batch_material_actual_id', v_allocation ->> 'actual_id',
        'target_material_plan_id', v_allocation ->> 'plan_id',
        'allocation_id', v_allocation ->> 'allocation_id',
        'allocation_effect', case when nullif(v_allocation ->> 'allocation_id', '') is null then 'none' else 'consume' end,
        'allocation_mode', v_allocation ->> 'mode',
        'lot_id', v_allocation ->> 'lot_id'
      ))
    ) returning id into v_line_id;
    insert into public.lot_edge (
      tenant_id, movement_id, movement_line_id, edge_type,
      from_lot_id, to_lot_id, qty, uom_id, meta
    ) values (
      v_tenant, v_movement_id, v_line_id, 'CONSUME',
      (v_allocation ->> 'lot_id')::uuid, null,
      (v_allocation ->> 'qty')::numeric,
      (v_allocation ->> 'uom_id')::uuid,
      jsonb_build_object('source', 'batch_step_material_consumption_post')
    );

    update public.inv_inventory inventory
       set qty = inventory.qty - (v_allocation ->> 'qty')::numeric
     where inventory.tenant_id = v_tenant
       and inventory.id = (v_allocation ->> 'inventory_id')::uuid
    returning qty into v_remaining;
    if not found or v_remaining < 0 then
      raise exception 'BMC120: source inventory became negative';
    end if;
    update public.lot lot
       set qty = lot.qty - (v_allocation ->> 'qty')::numeric,
           status = case when lot.qty - (v_allocation ->> 'qty')::numeric = 0 then 'consumed' else 'active' end,
           updated_at = now()
     where lot.tenant_id = v_tenant and lot.id = (v_allocation ->> 'lot_id')::uuid
    returning qty into v_remaining;
    if not found or v_remaining < 0 then
      raise exception 'BMC121: lot quantity became negative';
    end if;
    perform public._equipment_material_allocation_refresh_status(
      v_tenant, nullif(v_allocation ->> 'allocation_id', '')::uuid
    );
  end loop;

  update public.inv_movements
     set status = 'posted'
   where tenant_id = v_tenant and id = v_movement_id;
  update mes.batch_step
     set updated_at = now(), updated_by = v_actor
   where tenant_id = v_tenant and id = p_batch_step_id
  returning row_version into v_new_step_version;

  v_result := jsonb_build_object(
    'batch_id', v_batch.id,
    'batch_step_id', p_batch_step_id,
    'movement_id', v_movement_id,
    'batch_row_version', v_batch.row_version,
    'step_row_version', v_new_step_version,
    'allocations', v_preview -> 'allocations'
  );
  return public._equipment_command_finish(
    v_tenant, v_receipt_id, v_result, 'inv_movements', v_movement_id
  );
end;
$$;
comment on function public.batch_step_material_consumption_post(uuid, jsonb) is '{"version":2}';

create or replace function public._batch_step_material_consumption_reverse_event(
  p_tenant uuid,
  p_issue_movement_id uuid,
  p_reason text,
  p_source text
)
returns uuid
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_issue public.inv_movements%rowtype;
  v_reversal_id uuid;
  v_line public.inv_movement_lines%rowtype;
  v_reverse_line_id uuid;
  v_line_no integer := 0;
  v_allocation_id uuid;
begin
  select * into v_issue
  from public.inv_movements movement
  where movement.tenant_id = p_tenant and movement.id = p_issue_movement_id
  for update;
  if not found or v_issue.doc_type <> 'production_issue' then
    raise exception 'BMC201: production issue not found';
  end if;

  select movement.id into v_reversal_id
  from public.inv_movements movement
  where movement.tenant_id = p_tenant
    and movement.reversal_of_movement_id = p_issue_movement_id
    and movement.status = 'posted';
  if found then
    raise exception 'BMC202: production issue was already reversed';
  end if;
  if v_issue.status <> 'posted' then
    raise exception 'BMC202: only an effective posted issue can be reversed';
  end if;

  perform public._inventory_stocktake_lock_sites_shared(p_tenant, array[v_issue.src_site_id]);
  perform public._inventory_assert_no_active_stocktake(p_tenant, array[v_issue.src_site_id], 'BMC203');
  perform public._lock_lots(array(
    select distinct line.lot_id
    from public.inv_movement_lines line
    where line.tenant_id = p_tenant and line.movement_id = p_issue_movement_id
      and line.lot_id is not null
  ));

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at, dest_site_id,
    reversal_of_movement_id, reason, notes, meta, created_by
  ) values (
    p_tenant,
    'RMREV-' || left(replace(p_issue_movement_id::text, '-', ''), 12),
    'adjustment', 'open', now(), v_issue.src_site_id,
    p_issue_movement_id, p_reason, p_reason,
    jsonb_build_object('source', p_source, 'reversal_of_movement_id', p_issue_movement_id),
    auth.uid()
  ) returning id into v_reversal_id;

  for v_line in
    select * from public.inv_movement_lines line
    where line.tenant_id = p_tenant and line.movement_id = p_issue_movement_id
    order by line.line_no, line.id
  loop
    v_line_no := v_line_no + 1;
    v_allocation_id := nullif(v_line.meta ->> 'allocation_id', '')::uuid;
    insert into public.inv_movement_lines (
      tenant_id, movement_id, line_no, material_id, batch_id, lot_id,
      dst_equipment_id, qty, uom_id, meta
    ) values (
      p_tenant, v_reversal_id, v_line_no, v_line.material_id, v_line.batch_id,
      v_line.lot_id, v_line.src_equipment_id, v_line.qty, v_line.uom_id,
      jsonb_strip_nulls(jsonb_build_object(
        'source', p_source,
        'reversal_of_movement_line_id', v_line.id,
        'batch_material_actual_id', v_line.meta ->> 'batch_material_actual_id',
        'target_material_plan_id', v_line.meta ->> 'target_material_plan_id',
        'allocation_id', v_allocation_id,
        'allocation_effect', case when v_allocation_id is null then 'none' else 'reverse_consume' end,
        'lot_id', v_line.lot_id
      ))
    ) returning id into v_reverse_line_id;
    insert into public.lot_edge (
      tenant_id, movement_id, movement_line_id, edge_type,
      from_lot_id, to_lot_id, qty, uom_id, meta
    ) values (
      p_tenant, v_reversal_id, v_reverse_line_id, 'PRODUCE',
      null, v_line.lot_id, v_line.qty, v_line.uom_id,
      jsonb_build_object('source', p_source, 'reversal_of_movement_id', p_issue_movement_id)
    );
    insert into public.inv_inventory (
      tenant_id, site_id, equipment_id, lot_id, qty, uom_id
    ) values (
      p_tenant, v_issue.src_site_id, v_line.src_equipment_id,
      v_line.lot_id, v_line.qty, v_line.uom_id
    ) on conflict (
      tenant_id, lot_id, site_id,
      (coalesce(equipment_id, '00000000-0000-0000-0000-000000000000'::uuid)), uom_id
    ) do update set qty = public.inv_inventory.qty + excluded.qty;
    update public.lot lot
       set qty = lot.qty + v_line.qty,
           status = 'active',
           updated_at = now()
     where lot.tenant_id = p_tenant and lot.id = v_line.lot_id;
    if v_allocation_id is not null then
      update mes.equipment_material_allocation allocation
         set status = 'active', fulfilled_at = null, updated_at = now()
       where allocation.tenant_id = p_tenant
         and allocation.id = v_allocation_id
         and allocation.status = 'fulfilled';
      perform public._equipment_material_allocation_refresh_status(p_tenant, v_allocation_id);
    end if;
  end loop;

  update public.inv_movements set status = 'posted'
  where tenant_id = p_tenant and id = v_reversal_id;
  update public.inv_movements set status = 'void'
  where tenant_id = p_tenant and id = p_issue_movement_id;
  update mes.batch_material_actual actual
     set inventory_reversal_movement_id = v_reversal_id,
         inventory_reversed_at = now()
   where actual.tenant_id = p_tenant
     and actual.inventory_issue_movement_id = p_issue_movement_id
     and actual.inventory_reversal_movement_id is null;
  return v_reversal_id;
end;
$$;
comment on function public._batch_step_material_consumption_reverse_event(uuid, uuid, text, text) is '{"version":2}';

create or replace function public.batch_step_material_consumption_correction_preview(
  p_movement_id uuid,
  p_doc jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
stable
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_issue record;
  v_lines jsonb;
  v_replacements jsonb;
  v_hash text;
begin
  v_tenant := public._assert_tenant();
  select movement.id, movement.status, movement.src_site_id,
         actual.batch_id, actual.batch_step_id,
         batch.row_version as batch_row_version,
         step.row_version as step_row_version,
         step.status::text as step_status,
         movement.meta ->> 'source' as issue_source
    into v_issue
  from public.inv_movements movement
  join lateral (
    select actual.batch_id, actual.batch_step_id
    from mes.batch_material_actual actual
    where actual.tenant_id = movement.tenant_id
      and actual.inventory_issue_movement_id = movement.id
    order by actual.id limit 1
  ) actual on true
  join public.mes_batches batch
    on batch.tenant_id = movement.tenant_id and batch.id = actual.batch_id
  join mes.batch_step step
    on step.tenant_id = movement.tenant_id and step.id = actual.batch_step_id
  where movement.tenant_id = v_tenant
    and movement.id = p_movement_id
    and movement.doc_type = 'production_issue';
  if not found then
    raise exception 'BMC204: claimed production issue not found';
  end if;
  if v_issue.status <> 'posted'
     or exists (
       select 1
       from public.inv_movements reversal
       where reversal.tenant_id = v_tenant
         and reversal.reversal_of_movement_id = p_movement_id
         and reversal.status = 'posted'
     )
     or exists (
       select 1
       from mes.batch_material_actual correction
       where correction.tenant_id = v_tenant
         and correction.inventory_correction_of_movement_id = p_movement_id
     ) then
    raise exception 'BMC216: production issue was already reversed or corrected';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'line_id', line.id,
    'material_id', line.material_id,
    'lot_id', line.lot_id,
    'source_equipment_id', line.src_equipment_id,
    'qty', line.qty,
    'uom_id', line.uom_id,
    'actual_id', line.meta ->> 'batch_material_actual_id',
    'plan_id', line.meta ->> 'target_material_plan_id',
    'allocation_id', line.meta ->> 'allocation_id'
  ) order by line.line_no, line.id), '[]'::jsonb)
    into v_lines
  from public.inv_movement_lines line
  where line.tenant_id = v_tenant and line.movement_id = p_movement_id;
  v_replacements := coalesce(p_doc -> 'replacement_rows', '[]'::jsonb);
  if jsonb_typeof(v_replacements) <> 'array' then
    raise exception 'BMC205: replacement_rows must be an array';
  end if;
  v_hash := encode(extensions.digest(jsonb_build_object(
    'movement_id', p_movement_id,
    'movement_status', v_issue.status,
    'batch_row_version', v_issue.batch_row_version,
    'step_row_version', v_issue.step_row_version,
    'lines', v_lines,
    'replacement_rows', v_replacements,
    'reason', p_doc ->> 'reason'
  )::text, 'sha256'), 'hex');
  return jsonb_build_object(
    'movement_id', p_movement_id,
    'batch_id', v_issue.batch_id,
    'batch_step_id', v_issue.batch_step_id,
    'batch_row_version', v_issue.batch_row_version,
    'step_row_version', v_issue.step_row_version,
    'step_status', v_issue.step_status,
    'issue_source', v_issue.issue_source,
    'lines', v_lines,
    'replacement_rows', v_replacements,
    'preview_hash', v_hash
  );
end;
$$;
comment on function public.batch_step_material_consumption_correction_preview(uuid, jsonb) is '{"version":2}';

create or replace function public.batch_step_material_consumption_reverse(
  p_movement_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_request_key text;
  v_reason text;
  v_preview jsonb;
  v_command jsonb;
  v_receipt_id uuid;
  v_reversal_id uuid;
  v_result jsonb;
  v_new_step_version bigint;
begin
  v_tenant := public._assert_tenant();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  if v_request_key is null or v_reason is null or nullif(p_doc ->> 'preview_hash', '') is null then
    raise exception 'BMC206: request key, reason, and preview hash are required';
  end if;
  v_command := public._equipment_command_begin(
    v_tenant, 'batch_step_material_consumption_reverse', v_request_key,
    encode(extensions.digest(p_doc::text, 'sha256'), 'hex')
  );
  if coalesce((v_command ->> 'replay')::boolean, false) then
    return v_command -> 'result';
  end if;
  v_receipt_id := (v_command ->> 'receipt_id')::uuid;
  v_preview := public.batch_step_material_consumption_correction_preview(p_movement_id, p_doc);
  if v_preview ->> 'preview_hash' <> p_doc ->> 'preview_hash' then
    raise exception 'BMC207: reversal preview is stale';
  end if;
  if v_preview ->> 'step_status' in ('completed', 'skipped', 'cancelled')
     or v_preview ->> 'issue_source' = 'batch_step_backflush' then
    raise exception 'BMC208: completed or backflush consumption requires atomic correction';
  end if;
  if (v_preview ->> 'batch_row_version')::bigint
       <> nullif(p_doc ->> 'expected_batch_row_version', '')::bigint
     or (v_preview ->> 'step_row_version')::bigint
       <> nullif(p_doc ->> 'expected_step_row_version', '')::bigint then
    raise exception 'BMC409: stale batch or step row version';
  end if;
  v_reversal_id := public._batch_step_material_consumption_reverse_event(
    v_tenant, p_movement_id, v_reason, 'batch_step_material_consumption_reverse'
  );
  update mes.batch_step set updated_at = now(), updated_by = auth.uid()
  where tenant_id = v_tenant and id = (v_preview ->> 'batch_step_id')::uuid
  returning row_version into v_new_step_version;
  v_result := jsonb_build_object(
    'movement_id', p_movement_id,
    'reversal_movement_id', v_reversal_id,
    'batch_step_id', v_preview ->> 'batch_step_id',
    'step_row_version', v_new_step_version
  );
  return public._equipment_command_finish(
    v_tenant, v_receipt_id, v_result, 'inv_movements', v_reversal_id
  );
end;
$$;
comment on function public.batch_step_material_consumption_reverse(uuid, jsonb) is '{"version":2}';

create or replace function public.batch_step_material_consumption_correction_post(
  p_movement_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_actor uuid;
  v_request_key text;
  v_reason text;
  v_preview jsonb;
  v_command jsonb;
  v_receipt_id uuid;
  v_reversal_id uuid;
  v_row jsonb;
  v_plan mes.batch_material_plan%rowtype;
  v_plan_id uuid;
  v_material_id uuid;
  v_uom_id uuid;
  v_lot_id uuid;
  v_actual_id uuid;
  v_positive_actual_ids jsonb := '[]'::jsonb;
  v_created_actual_ids jsonb := '[]'::jsonb;
  v_qty numeric;
  v_outcome text;
  v_inner_doc jsonb;
  v_inner_preview jsonb;
  v_inner_result jsonb;
  v_locked_batch_version bigint;
  v_locked_step_version bigint;
  v_step_version bigint;
  v_result jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object'
     or coalesce(jsonb_typeof(p_doc -> 'replacement_rows'), 'null') <> 'array' then
    raise exception 'BMC209: correction document and replacement_rows are required';
  end if;
  v_tenant := public._assert_tenant_admin();
  v_actor := auth.uid();
  v_request_key := nullif(btrim(coalesce(p_doc ->> 'request_key', '')), '');
  v_reason := nullif(btrim(coalesce(p_doc ->> 'reason', '')), '');
  if v_request_key is null or v_reason is null or nullif(p_doc ->> 'preview_hash', '') is null then
    raise exception 'BMC210: request key, reason, and preview hash are required';
  end if;
  v_command := public._equipment_command_begin(
    v_tenant, 'batch_step_material_consumption_correction_post', v_request_key,
    encode(extensions.digest(p_doc::text, 'sha256'), 'hex')
  );
  if coalesce((v_command ->> 'replay')::boolean, false) then
    return v_command -> 'result';
  end if;
  v_receipt_id := (v_command ->> 'receipt_id')::uuid;
  v_preview := public.batch_step_material_consumption_correction_preview(p_movement_id, p_doc);
  if v_preview ->> 'preview_hash' <> p_doc ->> 'preview_hash' then
    raise exception 'BMC211: correction preview is stale';
  end if;
  if v_preview ->> 'step_status' <> 'completed'
     and v_preview ->> 'issue_source' <> 'batch_step_backflush' then
    raise exception 'BMC212: use pre-completion reversal for this issue';
  end if;
  if (v_preview ->> 'batch_row_version')::bigint
       <> nullif(p_doc ->> 'expected_batch_row_version', '')::bigint
     or (v_preview ->> 'step_row_version')::bigint
       <> nullif(p_doc ->> 'expected_step_row_version', '')::bigint then
    raise exception 'BMC409: stale batch or step row version';
  end if;

  select batch.row_version into v_locked_batch_version
  from public.mes_batches batch
  where batch.tenant_id = v_tenant and batch.id = (v_preview ->> 'batch_id')::uuid
  for update;
  select step.row_version into v_locked_step_version
  from mes.batch_step step
  where step.tenant_id = v_tenant and step.id = (v_preview ->> 'batch_step_id')::uuid
  for update;
  if v_locked_batch_version is distinct from (v_preview ->> 'batch_row_version')::bigint
     or v_locked_step_version is distinct from (v_preview ->> 'step_row_version')::bigint then
    raise exception 'BMC409: stale batch or step row version';
  end if;
  perform 1
  from public.inv_movements movement
  where movement.tenant_id = v_tenant and movement.id = p_movement_id
  for update;

  v_preview := public.batch_step_material_consumption_correction_preview(p_movement_id, p_doc);
  if v_preview ->> 'preview_hash' <> p_doc ->> 'preview_hash' then
    raise exception 'BMC211: correction preview is stale';
  end if;

  v_reversal_id := public._batch_step_material_consumption_reverse_event(
    v_tenant, p_movement_id, v_reason, 'batch_step_material_consumption_correction_post'
  );

  for v_row in select value from jsonb_array_elements(p_doc -> 'replacement_rows')
  loop
    if jsonb_typeof(v_row) <> 'object' then
      raise exception 'BMC213: every correction replacement must be an object';
    end if;
    v_qty := round(coalesce(nullif(v_row ->> 'actual_qty', '')::numeric, 0), 6);
    if v_qty < 0 then
      raise exception 'BMC215: correction quantity cannot be negative';
    end if;
    v_outcome := lower(coalesce(nullif(v_row ->> 'consumption_outcome', ''),
      case when v_qty = 0 then 'no_use' else 'used' end));
    v_plan_id := nullif(v_row ->> 'batch_material_plan_id', '')::uuid;
    v_material_id := nullif(v_row ->> 'material_id', '')::uuid;
    v_uom_id := nullif(v_row ->> 'uom_id', '')::uuid;
    v_lot_id := nullif(v_row ->> 'lot_id', '')::uuid;
    v_plan := null;
    if v_plan_id is not null then
      select * into v_plan
      from mes.batch_material_plan plan
      where plan.tenant_id = v_tenant
        and plan.id = v_plan_id
        and plan.batch_id = (v_preview ->> 'batch_id')::uuid
        and (plan.batch_step_id is null or plan.batch_step_id = (v_preview ->> 'batch_step_id')::uuid);
      if not found then
        raise exception 'BMC213: correction material plan is invalid';
      end if;
      if (v_material_id is not null and v_material_id is distinct from v_plan.material_id)
         or (v_uom_id is not null and v_uom_id is distinct from v_plan.uom_id) then
        raise exception 'BMC217: correction material and UOM must match the linked plan';
      end if;
      v_material_id := v_plan.material_id;
      v_uom_id := v_plan.uom_id;
    end if;
    if v_qty = 0 and (
      v_outcome <> 'no_use' or v_plan_id is null
      or nullif(btrim(coalesce(v_row ->> 'no_use_reason', '')), '') is null
    ) then
      raise exception 'BMC214: zero correction requires plan and no-use reason';
    end if;
    if v_qty > 0 and (
      v_material_id is null
      or v_uom_id is null
    ) then
      raise exception 'BMC215: positive correction requires material, quantity, and UOM';
    end if;
    if v_lot_id is not null and not exists (
      select 1
      from public.lot lot
      where lot.tenant_id = v_tenant
        and lot.id = v_lot_id
        and lot.material_id = v_material_id
        and lot.uom_id = v_uom_id
    ) then
      raise exception 'BMC217: correction lot does not match material and UOM';
    end if;

    v_actual_id := gen_random_uuid();
    insert into mes.batch_material_actual (
      id, tenant_id, batch_id, batch_step_id, material_id, lot_id,
      batch_material_plan_id, unplanned_reason, actual_qty, uom_id,
      consumed_at, snapshot_json, note, created_by,
      inventory_correction_of_movement_id, consumption_outcome, no_use_reason
    ) values (
      v_actual_id, v_tenant,
      (v_preview ->> 'batch_id')::uuid,
      (v_preview ->> 'batch_step_id')::uuid,
      v_material_id,
      v_lot_id,
      v_plan_id,
      case when v_plan_id is null then coalesce(nullif(v_row ->> 'unplanned_reason', ''), v_reason) else null end,
      v_qty,
      v_uom_id,
      coalesce(nullif(v_row ->> 'consumed_at', '')::timestamptz, now()),
      jsonb_strip_nulls(coalesce(v_row -> 'snapshot_json', '{}'::jsonb) || jsonb_build_object(
        'source_site_id', nullif(v_row ->> 'source_site_id', '')::uuid,
        'source_equipment_id', nullif(v_row ->> 'source_equipment_id', '')::uuid,
        'allocation_id', nullif(v_row ->> 'allocation_id', '')::uuid,
        'plan_id', v_plan_id,
        'consumption_mode', coalesce(v_row ->> 'consumption_mode', case when nullif(v_row ->> 'lot_id', '') is null then 'estimate' else 'exact' end),
        'correction_reason', v_reason
      )),
      nullif(v_row ->> 'note', ''),
      v_actor,
      p_movement_id,
      v_outcome,
      case when v_outcome = 'no_use' then v_row ->> 'no_use_reason' else null end
    );
    v_created_actual_ids := v_created_actual_ids || jsonb_build_array(v_actual_id);
    if v_qty > 0 then
      v_positive_actual_ids := v_positive_actual_ids || jsonb_build_array(v_actual_id);
    end if;
  end loop;

  if jsonb_array_length(v_positive_actual_ids) > 0 then
    perform set_config(
      'app.material_consumption_correction_step_id',
      v_preview ->> 'batch_step_id',
      true
    );
    v_inner_doc := jsonb_build_object(
      'actual_ids', v_positive_actual_ids,
      'expected_batch_row_version', v_preview -> 'batch_row_version',
      'expected_step_row_version', v_preview -> 'step_row_version',
      'request_key', v_request_key || ':replacement',
      'reason', v_reason
    );
    v_inner_preview := public.batch_step_material_consumption_preview(
      (v_preview ->> 'batch_step_id')::uuid, v_inner_doc
    );
    v_inner_doc := v_inner_doc || jsonb_build_object(
      'preview_hash', v_inner_preview ->> 'preview_hash'
    );
    v_inner_result := public.batch_step_material_consumption_post(
      (v_preview ->> 'batch_step_id')::uuid, v_inner_doc
    );
    v_step_version := (v_inner_result ->> 'step_row_version')::bigint;
  else
    update mes.batch_step
       set updated_at = now(), updated_by = v_actor
     where tenant_id = v_tenant and id = (v_preview ->> 'batch_step_id')::uuid
    returning row_version into v_step_version;
  end if;

  perform public._batch_step_material_consumption_assert_complete(
    v_tenant, (v_preview ->> 'batch_step_id')::uuid, 'completed'
  );
  v_result := jsonb_build_object(
    'movement_id', p_movement_id,
    'reversal_movement_id', v_reversal_id,
    'replacement_movement_id', v_inner_result ->> 'movement_id',
    'replacement_actual_ids', v_created_actual_ids,
    'batch_step_id', v_preview ->> 'batch_step_id',
    'step_row_version', v_step_version
  );
  return public._equipment_command_finish(
    v_tenant, v_receipt_id, v_result, 'inv_movements', p_movement_id
  );
end;
$$;
comment on function public.batch_step_material_consumption_correction_post(uuid, jsonb) is '{"version":2}';

revoke all on function public._inventory_stocktake_lock_sites_shared(uuid, uuid[]) from public, anon, authenticated;
revoke all on function public._inventory_stocktake_lock_site_exclusive(uuid, uuid) from public, anon, authenticated;
revoke all on function public._inventory_stocktake_internal_bypass(uuid, uuid) from public, anon, authenticated;
revoke all on function public._inventory_assert_no_active_stocktake(uuid, uuid[], text) from public, anon, authenticated;
revoke all on function public._inventory_stocktake_site_snapshot(uuid, uuid) from public, anon, authenticated;
revoke all on function public._batch_step_material_consumption_assert_complete(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public._inventory_stocktake_validate_new_lot_attrs(uuid, uuid, jsonb) from public, anon, authenticated;
revoke all on function public._batch_step_material_consumption_reverse_event(uuid, uuid, text, text) from public, anon, authenticated;

grant execute on function public._inventory_stocktake_lock_sites_shared(uuid, uuid[]) to service_role;
grant execute on function public._inventory_stocktake_lock_site_exclusive(uuid, uuid) to service_role;
grant execute on function public._inventory_stocktake_internal_bypass(uuid, uuid) to service_role;
grant execute on function public._inventory_assert_no_active_stocktake(uuid, uuid[], text) to service_role;
grant execute on function public._inventory_stocktake_site_snapshot(uuid, uuid) to service_role;
grant execute on function public._batch_step_material_consumption_assert_complete(uuid, uuid, text) to service_role;
grant execute on function public._inventory_stocktake_validate_new_lot_attrs(uuid, uuid, jsonb) to service_role;
grant execute on function public._batch_step_material_consumption_reverse_event(uuid, uuid, text, text) to service_role;

revoke all on function public.inventory_stocktake_list_get(jsonb) from public, anon;
revoke all on function public.inventory_stocktake_count_get(uuid, jsonb) from public, anon;
revoke all on function public.inventory_stocktake_detail_get(uuid) from public, anon;
revoke all on function public.inventory_stocktake_create(jsonb) from public, anon;
revoke all on function public.inventory_stocktake_start(uuid, jsonb) from public, anon;
revoke all on function public.inventory_stocktake_unexpected_add(uuid, jsonb) from public, anon;
revoke all on function public.inventory_stocktake_count_save(uuid, jsonb) from public, anon;
revoke all on function public.inventory_stocktake_submit(uuid, jsonb) from public, anon;
revoke all on function public.inventory_stocktake_review_save(uuid, jsonb) from public, anon;
revoke all on function public.inventory_stocktake_recount(uuid, jsonb) from public, anon;
revoke all on function public.inventory_stocktake_post_preview(uuid, jsonb) from public, anon;
revoke all on function public.inventory_stocktake_post(uuid, jsonb) from public, anon;
revoke all on function public.inventory_stocktake_cancel(uuid, jsonb) from public, anon;
revoke all on function public.batch_step_material_consumption_preview(uuid, jsonb) from public, anon;
revoke all on function public.batch_step_material_consumption_post(uuid, jsonb) from public, anon;
revoke all on function public.batch_step_material_consumption_reverse(uuid, jsonb) from public, anon;
revoke all on function public.batch_step_material_consumption_correction_preview(uuid, jsonb) from public, anon;
revoke all on function public.batch_step_material_consumption_correction_post(uuid, jsonb) from public, anon;

grant execute on function public.inventory_stocktake_list_get(jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_count_get(uuid, jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_detail_get(uuid) to authenticated, service_role;
grant execute on function public.inventory_stocktake_create(jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_start(uuid, jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_unexpected_add(uuid, jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_count_save(uuid, jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_submit(uuid, jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_review_save(uuid, jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_recount(uuid, jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_post_preview(uuid, jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_post(uuid, jsonb) to authenticated, service_role;
grant execute on function public.inventory_stocktake_cancel(uuid, jsonb) to authenticated, service_role;
grant execute on function public.batch_step_material_consumption_preview(uuid, jsonb) to authenticated, service_role;
grant execute on function public.batch_step_material_consumption_post(uuid, jsonb) to authenticated, service_role;
grant execute on function public.batch_step_material_consumption_reverse(uuid, jsonb) to authenticated, service_role;
grant execute on function public.batch_step_material_consumption_correction_preview(uuid, jsonb) to authenticated, service_role;
grant execute on function public.batch_step_material_consumption_correction_post(uuid, jsonb) to authenticated, service_role;
