create or replace function public._site_delete_plan(p_site_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
declare
  v_tenant uuid;
  v_exists boolean := false;
  v_target_count int := 0;
  v_lot_active int := 0;
  v_inventory_nonzero int := 0;
  v_movement_open int := 0;
  v_batch_active int := 0;
  v_tax_report_active int := 0;
  v_tax_correction_active int := 0;
  v_lot_historical int := 0;
  v_inventory_zero int := 0;
  v_movement_historical int := 0;
  v_batch_historical int := 0;
  v_tax_report_historical int := 0;
  v_tax_correction_historical int := 0;
  v_equipment_refs int := 0;
  v_equipment_reservation_refs int := 0;
  v_action text;
  v_blocker_total int;
  v_reference_total int;
  v_historical_references jsonb;
  v_blockers jsonb;
  v_target_site_ids jsonb;
begin
  if p_site_id is null then
    raise exception 'SDE001: p_site_id is required';
  end if;

  v_tenant := public._assert_tenant();

  select exists (
    select 1
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
  )
  into v_exists;

  if not v_exists then
    raise exception 'SDE002: site not found';
  end if;

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  )
  select count(*), coalesce(jsonb_agg(id order by id), '[]'::jsonb)
    into v_target_count, v_target_site_ids
  from target_sites;

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  )
  select count(*)
    into v_lot_active
  from public.lot l
  where l.tenant_id = v_tenant
    and l.site_id in (select id from target_sites)
    and (l.status = 'active' or l.qty > 0);

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  )
  select count(*)
    into v_inventory_nonzero
  from public.inv_inventory i
  where i.tenant_id = v_tenant
    and i.site_id in (select id from target_sites)
    and i.qty > 0;

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  )
  select count(*)
    into v_movement_open
  from public.inv_movements m
  where m.tenant_id = v_tenant
    and (m.src_site_id in (select id from target_sites) or m.dest_site_id in (select id from target_sites))
    and m.status = 'open';

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  ),
  affected_batches as (
    select distinct l.batch_id as id
    from public.lot l
    where l.tenant_id = v_tenant
      and l.site_id in (select id from target_sites)
      and l.batch_id is not null
    union
    select distinct ml.batch_id as id
    from public.inv_movement_lines ml
    join public.inv_movements m
      on m.tenant_id = ml.tenant_id
     and m.id = ml.movement_id
    where ml.tenant_id = v_tenant
      and ml.batch_id is not null
      and (m.src_site_id in (select id from target_sites) or m.dest_site_id in (select id from target_sites))
    union
    select distinct l.batch_id as id
    from public.inv_movement_lines ml
    join public.lot l
      on l.tenant_id = ml.tenant_id
     and l.id = ml.lot_id
    where ml.tenant_id = v_tenant
      and l.batch_id is not null
      and l.site_id in (select id from target_sites)
  )
  select count(distinct b.id)
    into v_batch_active
  from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.archived_at is null
    and b.id in (select id from affected_batches where id is not null);

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  ),
  linked_reports as (
    select distinct r.id
    from public.tax_report_movement_refs ref
    join public.tax_reports r
      on r.tenant_id = ref.tenant_id
     and r.id = ref.tax_report_id
    join public.inv_movements m
      on m.tenant_id = ref.tenant_id
     and m.id = ref.movement_id
    left join public.inv_movement_lines ml
      on ml.tenant_id = ref.tenant_id
     and ml.id = ref.movement_line_id
    left join public.lot l
      on l.tenant_id = ref.tenant_id
     and l.id = ml.lot_id
    where ref.tenant_id = v_tenant
      and (
        m.src_site_id in (select id from target_sites)
        or m.dest_site_id in (select id from target_sites)
        or l.site_id in (select id from target_sites)
      )
  )
  select count(*)
    into v_tax_report_active
  from public.tax_reports r
  where r.tenant_id = v_tenant
    and r.id in (select id from linked_reports)
    and r.status in ('draft', 'stale', 'submitted', 'approved');

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  ),
  affected_batches as (
    select distinct l.batch_id as id
    from public.lot l
    where l.tenant_id = v_tenant
      and l.site_id in (select id from target_sites)
      and l.batch_id is not null
    union
    select distinct ml.batch_id as id
    from public.inv_movement_lines ml
    join public.inv_movements m
      on m.tenant_id = ml.tenant_id
     and m.id = ml.movement_id
    where ml.tenant_id = v_tenant
      and ml.batch_id is not null
      and (m.src_site_id in (select id from target_sites) or m.dest_site_id in (select id from target_sites))
    union
    select distinct l.batch_id as id
    from public.inv_movement_lines ml
    join public.lot l
      on l.tenant_id = ml.tenant_id
     and l.id = ml.lot_id
    where ml.tenant_id = v_tenant
      and l.batch_id is not null
      and l.site_id in (select id from target_sites)
  ),
  linked_reports as (
    select distinct r.id
    from public.tax_report_movement_refs ref
    join public.tax_reports r
      on r.tenant_id = ref.tenant_id
     and r.id = ref.tax_report_id
    join public.inv_movements m
      on m.tenant_id = ref.tenant_id
     and m.id = ref.movement_id
    left join public.inv_movement_lines ml
      on ml.tenant_id = ref.tenant_id
     and ml.id = ref.movement_line_id
    left join public.lot l
      on l.tenant_id = ref.tenant_id
     and l.id = ml.lot_id
    where ref.tenant_id = v_tenant
      and (
        m.src_site_id in (select id from target_sites)
        or m.dest_site_id in (select id from target_sites)
        or l.site_id in (select id from target_sites)
      )
  )
  select count(*)
    into v_tax_correction_active
  from public.tax_batch_corrections c
  where c.tenant_id = v_tenant
    and c.status in ('draft', 'approved')
    and (
      c.batch_id in (select id from affected_batches where id is not null)
      or c.comparison_report_id in (select id from linked_reports)
      or c.used_report_id in (select id from linked_reports)
    );

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  )
  select count(*)
    into v_lot_historical
  from public.lot l
  where l.tenant_id = v_tenant
    and l.site_id in (select id from target_sites)
    and l.status in ('consumed', 'void')
    and l.qty = 0;

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  )
  select count(*)
    into v_inventory_zero
  from public.inv_inventory i
  where i.tenant_id = v_tenant
    and i.site_id in (select id from target_sites)
    and i.qty = 0;

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  )
  select count(*)
    into v_movement_historical
  from public.inv_movements m
  where m.tenant_id = v_tenant
    and (m.src_site_id in (select id from target_sites) or m.dest_site_id in (select id from target_sites))
    and m.status in ('posted', 'void');

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  ),
  affected_batches as (
    select distinct l.batch_id as id
    from public.lot l
    where l.tenant_id = v_tenant
      and l.site_id in (select id from target_sites)
      and l.batch_id is not null
    union
    select distinct ml.batch_id as id
    from public.inv_movement_lines ml
    join public.inv_movements m
      on m.tenant_id = ml.tenant_id
     and m.id = ml.movement_id
    where ml.tenant_id = v_tenant
      and ml.batch_id is not null
      and (m.src_site_id in (select id from target_sites) or m.dest_site_id in (select id from target_sites))
    union
    select distinct l.batch_id as id
    from public.inv_movement_lines ml
    join public.lot l
      on l.tenant_id = ml.tenant_id
     and l.id = ml.lot_id
    where ml.tenant_id = v_tenant
      and l.batch_id is not null
      and l.site_id in (select id from target_sites)
  )
  select count(distinct b.id)
    into v_batch_historical
  from public.mes_batches b
  where b.tenant_id = v_tenant
    and b.archived_at is not null
    and b.id in (select id from affected_batches where id is not null);

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  ),
  linked_reports as (
    select distinct r.id
    from public.tax_report_movement_refs ref
    join public.tax_reports r
      on r.tenant_id = ref.tenant_id
     and r.id = ref.tax_report_id
    join public.inv_movements m
      on m.tenant_id = ref.tenant_id
     and m.id = ref.movement_id
    left join public.inv_movement_lines ml
      on ml.tenant_id = ref.tenant_id
     and ml.id = ref.movement_line_id
    left join public.lot l
      on l.tenant_id = ref.tenant_id
     and l.id = ml.lot_id
    where ref.tenant_id = v_tenant
      and (
        m.src_site_id in (select id from target_sites)
        or m.dest_site_id in (select id from target_sites)
        or l.site_id in (select id from target_sites)
      )
  )
  select count(*)
    into v_tax_report_historical
  from public.tax_reports r
  where r.tenant_id = v_tenant
    and r.id in (select id from linked_reports)
    and r.status = 'voided';

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  ),
  affected_batches as (
    select distinct l.batch_id as id
    from public.lot l
    where l.tenant_id = v_tenant
      and l.site_id in (select id from target_sites)
      and l.batch_id is not null
    union
    select distinct ml.batch_id as id
    from public.inv_movement_lines ml
    join public.inv_movements m
      on m.tenant_id = ml.tenant_id
     and m.id = ml.movement_id
    where ml.tenant_id = v_tenant
      and ml.batch_id is not null
      and (m.src_site_id in (select id from target_sites) or m.dest_site_id in (select id from target_sites))
    union
    select distinct l.batch_id as id
    from public.inv_movement_lines ml
    join public.lot l
      on l.tenant_id = ml.tenant_id
     and l.id = ml.lot_id
    where ml.tenant_id = v_tenant
      and l.batch_id is not null
      and l.site_id in (select id from target_sites)
  ),
  linked_reports as (
    select distinct r.id
    from public.tax_report_movement_refs ref
    join public.tax_reports r
      on r.tenant_id = ref.tenant_id
     and r.id = ref.tax_report_id
    join public.inv_movements m
      on m.tenant_id = ref.tenant_id
     and m.id = ref.movement_id
    left join public.inv_movement_lines ml
      on ml.tenant_id = ref.tenant_id
     and ml.id = ref.movement_line_id
    left join public.lot l
      on l.tenant_id = ref.tenant_id
     and l.id = ml.lot_id
    where ref.tenant_id = v_tenant
      and (
        m.src_site_id in (select id from target_sites)
        or m.dest_site_id in (select id from target_sites)
        or l.site_id in (select id from target_sites)
      )
  )
  select count(*)
    into v_tax_correction_historical
  from public.tax_batch_corrections c
  where c.tenant_id = v_tenant
    and c.status in ('used', 'void')
    and (
      c.batch_id in (select id from affected_batches where id is not null)
      or c.comparison_report_id in (select id from linked_reports)
      or c.used_report_id in (select id from linked_reports)
    );

  if to_regclass('public.mst_equipment') is not null then
    with recursive target_sites as (
      select s.id
      from public.mst_sites s
      where s.tenant_id = v_tenant
        and s.id = p_site_id
      union all
      select child.id
      from public.mst_sites child
      join target_sites parent on parent.id = child.parent_site_id
      where child.tenant_id = v_tenant
    )
    select count(*)
      into v_equipment_refs
    from public.mst_equipment e
    where e.tenant_id = v_tenant
      and e.site_id in (select id from target_sites);
  end if;

  if to_regclass('mes.equipment_reservation') is not null then
    with recursive target_sites as (
      select s.id
      from public.mst_sites s
      where s.tenant_id = v_tenant
        and s.id = p_site_id
      union all
      select child.id
      from public.mst_sites child
      join target_sites parent on parent.id = child.parent_site_id
      where child.tenant_id = v_tenant
    )
    select count(*)
      into v_equipment_reservation_refs
    from mes.equipment_reservation r
    where r.tenant_id = v_tenant
      and r.site_id in (select id from target_sites);
  end if;

  v_blockers := jsonb_build_object(
    'lot_active', v_lot_active,
    'inventory_nonzero', v_inventory_nonzero,
    'movement_open', v_movement_open,
    'batch_active', v_batch_active,
    'tax_report_active', v_tax_report_active,
    'tax_correction_active', v_tax_correction_active
  );
  v_historical_references := jsonb_build_object(
    'lot_historical', v_lot_historical,
    'inventory_zero', v_inventory_zero,
    'movement_historical', v_movement_historical,
    'batch_historical', v_batch_historical,
    'tax_report_historical', v_tax_report_historical,
    'tax_correction_historical', v_tax_correction_historical,
    'equipment_refs', v_equipment_refs,
    'equipment_reservation_refs', v_equipment_reservation_refs
  );
  v_blocker_total := v_lot_active
    + v_inventory_nonzero
    + v_movement_open
    + v_batch_active
    + v_tax_report_active
    + v_tax_correction_active;
  v_reference_total := v_blocker_total
    + v_lot_historical
    + v_inventory_zero
    + v_movement_historical
    + v_batch_historical
    + v_tax_report_historical
    + v_tax_correction_historical
    + v_equipment_refs
    + v_equipment_reservation_refs;

  if v_blocker_total > 0 then
    v_action := 'blocked';
  elsif v_reference_total > 0 then
    v_action := 'logical_delete';
  else
    v_action := 'physical_delete';
  end if;

  return jsonb_build_object(
    'action', v_action,
    'site_id', p_site_id,
    'target_site_ids', v_target_site_ids,
    'target_count', v_target_count,
    'blockers', v_blockers,
    'historical_references', v_historical_references,
    'blocker_total', v_blocker_total,
    'reference_total', v_reference_total
  );
end;
$$;
comment on function public._site_delete_plan(uuid) is '{"version":1}';

create or replace function public.site_delete_preview(p_site_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
begin
  return public._site_delete_plan(p_site_id);
end;
$$;
comment on function public.site_delete_preview(uuid) is '{"version":1}';

create or replace function public.site_archive_or_delete(
  p_site_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_plan jsonb;
  v_action text;
  v_target_ids uuid[];
  v_site public.mst_sites%rowtype;
begin
  if p_site_id is null then
    raise exception 'SDE001: p_site_id is required';
  end if;

  v_tenant := public._assert_tenant();

  with recursive target_sites as (
    select s.id
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = p_site_id
    union all
    select child.id
    from public.mst_sites child
    join target_sites parent on parent.id = child.parent_site_id
    where child.tenant_id = v_tenant
  )
  select coalesce(array_agg(id), array[]::uuid[])
    into v_target_ids
  from target_sites;

  if coalesce(array_length(v_target_ids, 1), 0) = 0 then
    raise exception 'SDE002: site not found';
  end if;

  select *
    into v_site
  from public.mst_sites s
  where s.tenant_id = v_tenant
    and s.id = p_site_id
  for update;

  perform 1
  from public.mst_sites s
  where s.tenant_id = v_tenant
    and s.id = any(v_target_ids)
  for update;

  v_plan := public._site_delete_plan(p_site_id);
  v_action := v_plan ->> 'action';

  if v_action = 'blocked' then
    raise exception 'SDE003: site delete is blocked by active references';
  end if;

  if v_action = 'physical_delete' then
    delete from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = any(v_target_ids);
  elsif v_action = 'logical_delete' then
    update public.mst_sites s
       set active = false,
           deactivated_at = coalesce(s.deactivated_at, now()),
           deactivated_by = coalesce(s.deactivated_by, auth.uid()),
           deactivation_reason = nullif(btrim(coalesce(p_reason, s.deactivation_reason, '')), '')
     where s.tenant_id = v_tenant
       and s.id = any(v_target_ids);
  else
    raise exception 'SDE004: unexpected site delete action %', v_action;
  end if;

  begin
    perform audit_internal.record_business_event(jsonb_build_object(
      'tenant_id', v_tenant,
      'tenant_scope', 'tenant',
      'action', case when v_action = 'physical_delete' then 'site.delete' else 'site.archive' end,
      'action_group', 'site',
      'action_kind', case when v_action = 'physical_delete' then 'delete' else 'archive' end,
      'severity', 'warning',
      'source_name', 'public.site_archive_or_delete',
      'status', 'success',
      'target_type', 'mst_site',
      'target_id', p_site_id::text,
      'target_label', v_site.name,
      'change_summary', v_plan || jsonb_build_object('reason', p_reason)
    ));
  exception
    when others then null;
  end;

  return v_plan || jsonb_build_object('executed', true);
end;
$$;
comment on function public.site_archive_or_delete(uuid, text) is '{"version":1}';

create or replace function public.site_tree_reorder(p_doc jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_move_site_id uuid;
  v_target_site_id uuid;
  v_drop_mode text;
  v_move public.mst_sites%rowtype;
  v_target public.mst_sites%rowtype;
  v_new_parent_id uuid;
  v_ordered_ids uuid[];
  v_affected_parent_ids uuid[];
  v_index int;
begin
  v_tenant := public._assert_tenant();
  v_move_site_id := nullif(p_doc ->> 'move_site_id', '')::uuid;
  v_target_site_id := nullif(p_doc ->> 'target_site_id', '')::uuid;
  v_drop_mode := btrim(coalesce(p_doc ->> 'drop_mode', ''));

  if v_move_site_id is null then
    raise exception 'SRE001: move_site_id is required';
  end if;
  if v_drop_mode not in ('inside', 'before', 'after') then
    raise exception 'SRE002: drop_mode must be inside, before, or after';
  end if;
  if v_drop_mode in ('before', 'after') and v_target_site_id is null then
    raise exception 'SRE003: target_site_id is required for before/after drops';
  end if;
  if v_move_site_id = v_target_site_id then
    raise exception 'SRE004: site cannot be dropped onto itself';
  end if;

  select *
    into v_move
  from public.mst_sites s
  where s.tenant_id = v_tenant
    and s.id = v_move_site_id
  for update;

  if not found then
    raise exception 'SRE005: move site not found';
  end if;

  if v_target_site_id is not null then
    select *
      into v_target
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.id = v_target_site_id
    for update;

    if not found then
      raise exception 'SRE006: target site not found';
    end if;
  end if;

  if v_drop_mode = 'inside' then
    v_new_parent_id := v_target_site_id;
    if v_target_site_id is not null and v_target.node_kind <> 'LOCATION' then
      raise exception 'SRE007: SITE nodes cannot contain child nodes';
    end if;
  else
    v_new_parent_id := v_target.parent_site_id;
  end if;

  if v_new_parent_id is not null then
    if exists (
      with recursive descendants as (
        select s.id
        from public.mst_sites s
        where s.tenant_id = v_tenant
          and s.id = v_move_site_id
        union all
        select child.id
        from public.mst_sites child
        join descendants parent on parent.id = child.parent_site_id
        where child.tenant_id = v_tenant
      )
      select 1
      from descendants
      where id = v_new_parent_id
    ) then
      raise exception 'SRE008: site cannot be moved into itself or its descendants';
    end if;
  end if;

  if v_target_site_id is not null then
    if exists (
      with recursive descendants as (
        select s.id
        from public.mst_sites s
        where s.tenant_id = v_tenant
          and s.id = v_move_site_id
        union all
        select child.id
        from public.mst_sites child
        join descendants parent on parent.id = child.parent_site_id
        where child.tenant_id = v_tenant
      )
      select 1
      from descendants
      where id = v_target_site_id
    ) then
      raise exception 'SRE008: site cannot be moved into itself or its descendants';
    end if;
  end if;

  perform 1
  from public.mst_sites s
  where s.tenant_id = v_tenant
    and (
      s.parent_site_id is not distinct from v_move.parent_site_id
      or s.parent_site_id is not distinct from v_new_parent_id
      or s.id in (v_move_site_id, v_target_site_id)
    )
  for update;

  with siblings as (
    select s.id, s.sort_order, s.name
    from public.mst_sites s
    where s.tenant_id = v_tenant
      and s.parent_site_id is not distinct from v_new_parent_id
      and s.id <> v_move_site_id
  ),
  ordered as (
    select id, row_number() over (order by sort_order, name, id) as rn
    from siblings
  ),
  positioned as (
    select id,
           case
             when v_drop_mode = 'inside' then rn
             when v_drop_mode = 'before' and id = v_target_site_id then rn + 1
             when v_drop_mode = 'after' and rn <= (select rn from ordered where id = v_target_site_id) then rn
             when v_drop_mode = 'after' and rn > (select rn from ordered where id = v_target_site_id) then rn + 1
             else rn
           end as pos
    from ordered
    union all
    select v_move_site_id,
           case
             when v_drop_mode = 'inside' then coalesce((select max(rn) from ordered), 0) + 1
             when v_drop_mode = 'before' then (select rn from ordered where id = v_target_site_id)
             when v_drop_mode = 'after' then (select rn from ordered where id = v_target_site_id) + 1
           end
  )
  select array_agg(id order by pos, id)
    into v_ordered_ids
  from positioned;

  update public.mst_sites s
     set parent_site_id = case when s.id = v_move_site_id then v_new_parent_id else s.parent_site_id end,
         sort_order = (array_position(v_ordered_ids, s.id) * 10)
   where s.tenant_id = v_tenant
     and s.id = any(v_ordered_ids);

  v_affected_parent_ids := array_remove(array[v_move.parent_site_id, v_new_parent_id], null);

  return jsonb_build_object(
    'status', 'success',
    'move_site_id', v_move_site_id,
    'target_site_id', v_target_site_id,
    'drop_mode', v_drop_mode,
    'parent_site_id', v_new_parent_id,
    'ordered_site_ids', v_ordered_ids,
    'affected_parent_ids', v_affected_parent_ids
  );
end;
$$;
comment on function public.site_tree_reorder(jsonb) is '{"version":1}';

revoke execute on function public._site_delete_plan(uuid) from public, anon, authenticated;
revoke execute on function public.site_delete_preview(uuid) from public, anon;
revoke execute on function public.site_archive_or_delete(uuid, text) from public, anon;
revoke execute on function public.site_tree_reorder(jsonb) from public, anon;

grant execute on function public.site_delete_preview(uuid) to authenticated, service_role;
grant execute on function public.site_archive_or_delete(uuid, text) to authenticated, service_role;
grant execute on function public.site_tree_reorder(jsonb) to authenticated, service_role;
