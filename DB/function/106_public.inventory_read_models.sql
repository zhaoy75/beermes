create or replace function public.inventory_lot_balance_search(p_filter jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_filter jsonb;
  v_material_type_root_code text;
  v_material_type_id uuid;
  v_material_id uuid;
  v_lot_id uuid;
  v_site_id uuid;
  v_equipment_id uuid;
  v_keyword text;
  v_include_zero boolean;
  v_rows jsonb;
begin
  v_filter := coalesce(p_filter, '{}'::jsonb);
  if jsonb_typeof(v_filter) <> 'object' then
    raise exception 'INVBR001: p_filter must be an object';
  end if;

  v_tenant := public._assert_tenant();
  v_material_type_root_code := nullif(btrim(v_filter ->> 'material_type_root_code'), '');
  v_material_type_id := nullif(v_filter ->> 'material_type_id', '')::uuid;
  v_material_id := nullif(v_filter ->> 'material_id', '')::uuid;
  v_lot_id := nullif(v_filter ->> 'lot_id', '')::uuid;
  v_site_id := nullif(v_filter ->> 'site_id', '')::uuid;
  v_equipment_id := nullif(v_filter ->> 'equipment_id', '')::uuid;
  v_keyword := lower(nullif(btrim(v_filter ->> 'keyword'), ''));
  v_include_zero := coalesce((v_filter ->> 'include_zero')::boolean, false);

  with recursive type_roots as (
    select td.type_id
    from public.type_def td
    where td.tenant_id = v_tenant
      and td.domain = 'material_type'
      and td.is_active = true
      and (
        (v_material_type_id is not null and td.type_id = v_material_type_id)
        or (v_material_type_id is null and v_material_type_root_code is not null and td.code = v_material_type_root_code)
      )
  ),
  type_tree as (
    select tr.type_id
    from type_roots tr

    union all

    select child.type_id
    from public.type_def child
    join type_tree parent
      on parent.type_id = child.parent_type_id
    where child.tenant_id = v_tenant
      and child.domain = 'material_type'
      and child.is_active = true
  ),
  movement_deltas as (
    select
      coalesce(
        line.lot_id,
        case
          when line.meta ->> 'lot_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            then (line.meta ->> 'lot_id')::uuid
          else null
        end
      ) as lot_id,
      mov.dest_site_id as site_id,
      line.dst_equipment_id as equipment_id,
      line.uom_id,
      line.qty as delta_qty
    from public.inv_movement_lines line
    join public.inv_movements mov
      on mov.tenant_id = line.tenant_id
     and mov.id = line.movement_id
    where line.tenant_id = v_tenant
      and mov.status = 'posted'
      and mov.dest_site_id is not null

    union all

    select
      coalesce(
        line.lot_id,
        case
          when line.meta ->> 'lot_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            then (line.meta ->> 'lot_id')::uuid
          else null
        end
      ) as lot_id,
      mov.src_site_id as site_id,
      line.src_equipment_id as equipment_id,
      line.uom_id,
      -line.qty as delta_qty
    from public.inv_movement_lines line
    join public.inv_movements mov
      on mov.tenant_id = line.tenant_id
     and mov.id = line.movement_id
    where line.tenant_id = v_tenant
      and mov.status = 'posted'
      and mov.src_site_id is not null
  ),
  balances as (
    select
      md.lot_id,
      md.site_id,
      md.equipment_id,
      md.uom_id,
      round(sum(md.delta_qty), 6) as qty
    from movement_deltas md
    join public.mst_sites inventory_site
      on inventory_site.tenant_id = v_tenant
     and inventory_site.id = md.site_id
    join public.registry_def site_type
      on site_type.def_id = inventory_site.site_type_id
     and site_type.kind = 'site_type'
     and site_type.is_active = true
    where md.lot_id is not null
      and md.site_id is not null
      and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true) = true
    group by md.lot_id, md.site_id, md.equipment_id, md.uom_id
    having v_include_zero or round(sum(md.delta_qty), 6) > 0
  ),
  filtered as (
    select
      b.lot_id,
      lot.lot_no,
      lot.status as lot_status,
      b.site_id,
      site.name as site_name,
      b.equipment_id,
      equipment.equipment_code,
      equipment.name_i18n as equipment_name_i18n,
      mat.id as material_id,
      mat.material_code,
      mat.material_name,
      mat.material_type_id,
      mt.code as material_type_code,
      mt.name as material_type_name,
      mt.name_i18n as material_type_name_i18n,
      b.qty,
      b.uom_id,
      uom.code as uom_code,
      uom.name as uom_name,
      lot.meta as lot_meta
    from balances b
    join public.lot lot
      on lot.tenant_id = v_tenant
     and lot.id = b.lot_id
    join mes.mst_material mat
      on mat.tenant_id = lot.tenant_id
     and mat.id = lot.material_id
    left join public.type_def mt
      on mt.tenant_id = mat.tenant_id
     and mt.type_id = mat.material_type_id
     and mt.domain = 'material_type'
    left join public.mst_sites site
      on site.tenant_id = v_tenant
     and site.id = b.site_id
    left join public.mst_equipment equipment
      on equipment.tenant_id = v_tenant
     and equipment.id = b.equipment_id
    left join public.mst_uom uom
      on uom.id = b.uom_id
    where (v_material_id is null or mat.id = v_material_id)
      and (v_lot_id is null or b.lot_id = v_lot_id)
      and (v_site_id is null or b.site_id = v_site_id)
      and (v_equipment_id is null or b.equipment_id = v_equipment_id)
      and (
        (v_material_type_id is null and v_material_type_root_code is null)
        or mat.material_type_id in (select type_id from type_tree)
      )
      and (
        v_keyword is null
        or lower(mat.material_code) like '%' || v_keyword || '%'
        or lower(mat.material_name) like '%' || v_keyword || '%'
        or lower(lot.lot_no) like '%' || v_keyword || '%'
      )
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'lot_id', lot_id,
    'lot_no', lot_no,
    'lot_status', lot_status,
    'site_id', site_id,
    'site_name', site_name,
    'equipment_id', equipment_id,
    'equipment_code', equipment_code,
    'equipment_name_i18n', equipment_name_i18n,
    'material_id', material_id,
    'material_code', material_code,
    'material_name', material_name,
    'material_type_id', material_type_id,
    'material_type_code', material_type_code,
    'material_type_name', material_type_name,
    'material_type_name_i18n', material_type_name_i18n,
    'qty', qty,
    'uom_id', uom_id,
    'uom_code', uom_code,
    'uom_name', uom_name,
    'lot_meta', lot_meta
  ) order by material_name, material_code, site_name, equipment_code, lot_no, lot_id), '[]'::jsonb)
    into v_rows
  from filtered;

  return jsonb_build_object('rows', v_rows);
end;
$$;

comment on function public.inventory_lot_balance_search(jsonb) is '{"version":3}';

create or replace function public.inventory_movement_ledger_get(p_filter jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_filter jsonb;
  v_material_type_root_code text;
  v_material_type_id uuid;
  v_material_id uuid;
  v_lot_id uuid;
  v_site_id uuid;
  v_equipment_id uuid;
  v_start_date date;
  v_end_date date;
  v_start_at timestamptz;
  v_end_at timestamptz;
  v_rows jsonb;
begin
  v_filter := coalesce(p_filter, '{}'::jsonb);
  if jsonb_typeof(v_filter) <> 'object' then
    raise exception 'INVLG001: p_filter must be an object';
  end if;

  v_tenant := public._assert_tenant();
  v_material_type_root_code := nullif(btrim(v_filter ->> 'material_type_root_code'), '');
  v_material_type_id := nullif(v_filter ->> 'material_type_id', '')::uuid;
  v_material_id := nullif(v_filter ->> 'material_id', '')::uuid;
  v_lot_id := nullif(v_filter ->> 'lot_id', '')::uuid;
  v_site_id := nullif(v_filter ->> 'site_id', '')::uuid;
  v_equipment_id := nullif(v_filter ->> 'equipment_id', '')::uuid;
  v_start_date := nullif(v_filter ->> 'start_date', '')::date;
  v_end_date := nullif(v_filter ->> 'end_date', '')::date;

  if v_start_date is not null then
    v_start_at := v_start_date::timestamp at time zone 'Asia/Tokyo';
  end if;
  if v_end_date is not null then
    v_end_at := (v_end_date + 1)::timestamp at time zone 'Asia/Tokyo';
  end if;

  with recursive type_roots as (
    select td.type_id
    from public.type_def td
    where td.tenant_id = v_tenant
      and td.domain = 'material_type'
      and td.is_active = true
      and (
        (v_material_type_id is not null and td.type_id = v_material_type_id)
        or (v_material_type_id is null and v_material_type_root_code is not null and td.code = v_material_type_root_code)
      )
  ),
  type_tree as (
    select tr.type_id
    from type_roots tr

    union all

    select child.type_id
    from public.type_def child
    join type_tree parent
      on parent.type_id = child.parent_type_id
    where child.tenant_id = v_tenant
      and child.domain = 'material_type'
      and child.is_active = true
  ),
  base_lines as (
    select
      line.id as movement_line_id,
      mov.id as movement_id,
      mov.doc_no,
      mov.doc_type::text as doc_type,
      mov.status,
      mov.movement_at,
      (mov.movement_at at time zone 'Asia/Tokyo')::date as business_date,
      mov.src_site_id,
      src_site.name as src_site_name,
      line.src_equipment_id,
      src_equipment.equipment_code as src_equipment_code,
      src_equipment.name_i18n as src_equipment_name_i18n,
      mov.dest_site_id,
      dest_site.name as dest_site_name,
      line.dst_equipment_id,
      dst_equipment.equipment_code as dst_equipment_code,
      dst_equipment.name_i18n as dst_equipment_name_i18n,
      mov.reason,
      mov.notes as movement_notes,
      mov.meta as movement_meta,
      line.line_no,
      line.material_id,
      mat.material_code,
      mat.material_name,
      mat.material_type_id,
      mt.code as material_type_code,
      mt.name as material_type_name,
      coalesce(
        line.lot_id,
        case
          when line.meta ->> 'lot_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            then (line.meta ->> 'lot_id')::uuid
          else null
        end
      ) as lot_id,
      line.qty,
      line.uom_id,
      uom.code as uom_code,
      uom.name as uom_name,
      line.notes as line_notes,
      line.meta as line_meta
    from public.inv_movement_lines line
    join public.inv_movements mov
      on mov.tenant_id = line.tenant_id
     and mov.id = line.movement_id
    join mes.mst_material mat
      on mat.tenant_id = line.tenant_id
     and mat.id = line.material_id
    left join public.type_def mt
      on mt.tenant_id = mat.tenant_id
     and mt.type_id = mat.material_type_id
     and mt.domain = 'material_type'
    left join public.mst_sites src_site
      on src_site.tenant_id = v_tenant
     and src_site.id = mov.src_site_id
    left join public.mst_equipment src_equipment
      on src_equipment.tenant_id = v_tenant
     and src_equipment.id = line.src_equipment_id
    left join public.mst_sites dest_site
      on dest_site.tenant_id = v_tenant
     and dest_site.id = mov.dest_site_id
    left join public.mst_equipment dst_equipment
      on dst_equipment.tenant_id = v_tenant
     and dst_equipment.id = line.dst_equipment_id
    left join public.mst_uom uom
      on uom.id = line.uom_id
    where line.tenant_id = v_tenant
      and mov.status = 'posted'
      and (v_start_at is null or mov.movement_at >= v_start_at)
      and (v_end_at is null or mov.movement_at < v_end_at)
      and (v_material_id is null or line.material_id = v_material_id)
      and (
        (v_material_type_id is null and v_material_type_root_code is null)
        or mat.material_type_id in (select type_id from type_tree)
      )
  ),
  filtered_lines as (
    select
      bl.*,
      lot.lot_no,
      case
        when bl.dest_site_id is not null
         and (v_site_id is null or bl.dest_site_id = v_site_id)
         and (v_site_id is not null or bl.src_site_id is null)
          then bl.qty
        else 0
      end as receipt_qty,
      case
        when bl.src_site_id is not null
         and (v_site_id is null or bl.src_site_id = v_site_id)
         and (v_site_id is not null or bl.dest_site_id is null)
          then bl.qty
        else 0
      end as issue_qty,
      (
        case when bl.dest_site_id is not null and (v_site_id is null or bl.dest_site_id = v_site_id) then bl.qty else 0 end
        -
        case when bl.src_site_id is not null and (v_site_id is null or bl.src_site_id = v_site_id) then bl.qty else 0 end
      ) as signed_qty
    from base_lines bl
    left join public.lot lot
      on lot.tenant_id = v_tenant
     and lot.id = bl.lot_id
    where (v_lot_id is null or bl.lot_id = v_lot_id)
      and (
        v_site_id is null
        or bl.src_site_id = v_site_id
        or bl.dest_site_id = v_site_id
      )
      and (
        v_equipment_id is null
        or bl.src_equipment_id = v_equipment_id
        or bl.dst_equipment_id = v_equipment_id
      )
  ),
  ledger as (
    select
      fl.*,
      round(sum(fl.signed_qty) over (
        partition by fl.material_id, fl.uom_id
        order by fl.movement_at, fl.movement_id, fl.line_no, fl.movement_line_id
        rows between unbounded preceding and current row
      ), 6) as balance_after
    from filtered_lines fl
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'movement_id', movement_id,
    'movement_line_id', movement_line_id,
    'doc_no', doc_no,
    'doc_type', doc_type,
    'movement_at', movement_at,
    'business_date', business_date,
    'src_site_id', src_site_id,
    'src_site_name', src_site_name,
    'src_equipment_id', src_equipment_id,
    'src_equipment_code', src_equipment_code,
    'src_equipment_name_i18n', src_equipment_name_i18n,
    'dest_site_id', dest_site_id,
    'dest_site_name', dest_site_name,
    'dst_equipment_id', dst_equipment_id,
    'dst_equipment_code', dst_equipment_code,
    'dst_equipment_name_i18n', dst_equipment_name_i18n,
    'reason', reason,
    'movement_notes', movement_notes,
    'movement_meta', movement_meta,
    'line_no', line_no,
    'material_id', material_id,
    'material_code', material_code,
    'material_name', material_name,
    'material_type_id', material_type_id,
    'material_type_code', material_type_code,
    'material_type_name', material_type_name,
    'lot_id', lot_id,
    'lot_no', lot_no,
    'qty', qty,
    'receipt_qty', receipt_qty,
    'issue_qty', issue_qty,
    'signed_qty', signed_qty,
    'balance_after', balance_after,
    'uom_id', uom_id,
    'uom_code', uom_code,
    'uom_name', uom_name,
    'line_notes', line_notes,
    'line_meta', line_meta
  ) order by movement_at, movement_id, line_no, movement_line_id), '[]'::jsonb)
    into v_rows
  from ledger;

  return jsonb_build_object('rows', v_rows);
end;
$$;

comment on function public.inventory_movement_ledger_get(jsonb) is '{"version":3}';

revoke execute on function public.inventory_lot_balance_search(jsonb) from public, anon;
revoke execute on function public.inventory_movement_ledger_get(jsonb) from public, anon;

grant execute on function public.inventory_lot_balance_search(jsonb) to authenticated, service_role;
grant execute on function public.inventory_movement_ledger_get(jsonb) to authenticated, service_role;
