create or replace function public.product_move(p_doc jsonb)
returns uuid
language plpgsql
security definer
set search_path = public, mes, audit_internal, pg_temp
as $$
declare
  v_tenant uuid;
  v_movement_id uuid;
  v_movement_line_id uuid;
  v_to_lot_id uuid;
  v_dest_inv_id uuid;
  v_source_inv_id uuid;
  v_remaining_qty numeric;

  v_doc_no text;
  v_doc_type_text text;
  v_business_timezone constant text := 'Asia/Tokyo';
  v_movement_at timestamptz;
  v_movement_business_date date;
  v_src_site_id uuid;
  v_dst_site_id uuid;
  v_src_lot_id uuid;
  v_qty numeric;
  v_unit numeric;
  v_tax_rate numeric;
  v_beer_category text;
  v_beer_category_type_id uuid;
  v_beer_abv numeric;
  v_tax_category_code text;
  v_tax_category_match_count int;
  v_uom_id uuid;
  v_movement_intent text;
  v_tax_decision_code text;
  v_reason text;
  v_notes text;
  v_meta jsonb;
  v_idempotency_key text;

  v_src_site_type text;
  v_dst_site_type text;

  v_rules jsonb;
  v_intent_rule jsonb;
  v_transform_rule jsonb;
  v_decision_rule jsonb;
  v_decision_definition jsonb;
  v_line_rules jsonb;
  v_required_meta_field jsonb;
  v_required_meta_key text;
  v_required_meta_label text;
  v_required_meta_value text;
  v_required_meta_max_length int;

  v_edge_type text;
  v_tax_event text;
  v_effective_lot_tax_type text;
  v_result_lot_tax_type text;
  v_allow_partial_quantity boolean;
  v_require_full_lot boolean;

  v_source_lot_qty numeric;
  v_source_lot_unit numeric;
  v_source_lot_uom uuid;
  v_source_lot_site uuid;
  v_source_lot_tax_type text;
  v_source_lot_status text;
  v_source_lot_no text;
  v_source_root_lot_id uuid;
  v_source_material_id uuid;
  v_source_package_id uuid;
  v_source_batch_id uuid;
  v_source_meta jsonb;
  v_source_produced_at timestamptz;
  v_source_expires_at timestamptz;
  v_source_inv_qty numeric;
  v_remaining_unit numeric;
  v_source_package_unit_volume numeric;
  v_source_package_volume_uom text;
  v_source_package_volume_fix boolean;
  v_package_uom_to_liters numeric;
  v_source_uom_to_liters numeric;
  v_expected_qty numeric;
  v_qty_tolerance numeric;

  v_dest_lot_no text;
  v_lot_no_base text;
  v_next_lot_seq int;
  v_zero_material_id uuid := '00000000-0000-0000-0000-000000000000'::uuid;
begin
  if p_doc is null then
    raise exception 'PM001: p_doc is required';
  end if;

  v_tenant := public._assert_tenant();

  v_doc_no := nullif(btrim(coalesce(p_doc ->> 'doc_no', '')), '');
  v_movement_at := coalesce(nullif(p_doc ->> 'movement_at', '')::timestamptz, now());
  v_movement_business_date := (v_movement_at at time zone v_business_timezone)::date;
  v_movement_intent := nullif(btrim(coalesce(p_doc ->> 'movement_intent', '')), '');
  v_src_site_id := nullif(p_doc ->> 'src_site', '')::uuid;
  v_dst_site_id := nullif(p_doc ->> 'dst_site', '')::uuid;
  v_src_lot_id := nullif(p_doc ->> 'src_lot_id', '')::uuid;
  v_qty := coalesce((p_doc ->> 'qty')::numeric, 0);
  v_unit := nullif(btrim(coalesce(p_doc ->> 'unit', '')), '')::numeric;
  v_meta := coalesce(p_doc -> 'meta', '{}'::jsonb);
  v_uom_id := nullif(p_doc ->> 'uom_id', '')::uuid;
  v_tax_decision_code := nullif(btrim(coalesce(p_doc ->> 'tax_decision_code', '')), '');
  v_reason := nullif(p_doc ->> 'reason', '');
  v_notes := nullif(p_doc ->> 'notes', '');
  v_idempotency_key := nullif(btrim(coalesce(v_meta ->> 'idempotency_key', '')), '');

  if v_movement_intent is null
     or v_src_site_id is null
     or v_dst_site_id is null
     or v_src_lot_id is null
     or v_uom_id is null
     or v_tax_decision_code is null then
    raise exception 'PM001: missing required input';
  end if;

  if v_qty <= 0 then
    raise exception 'PM002: qty must be greater than 0';
  end if;

  if v_unit is not null and v_unit <= 0 then
    raise exception 'PM002: unit must be greater than 0';
  end if;

  select r.spec
    into v_rules
  from public.registry_def r
  where r.kind = 'ruleengine'
    and r.def_key = 'beer_movement_rule'
    and r.is_active = true
    and (
      (r.scope = 'tenant' and r.owner_id = v_tenant)
      or r.scope = 'system'
    )
  order by
    case when r.scope = 'tenant' and r.owner_id = v_tenant then 0 else 1 end,
    r.updated_at desc
  limit 1;

  if v_rules is null then
    raise exception 'PM003: rule definition not found (ruleengine/beer_movement_rule)';
  end if;

  if not exists (
    select 1
    from jsonb_array_elements_text(coalesce(v_rules -> 'enums' -> 'movement_intent', '[]'::jsonb)) e(v)
    where e.v = v_movement_intent
  ) then
    raise exception 'PM004: invalid movement_intent: %', v_movement_intent;
  end if;

  if not exists (
    select 1
    from jsonb_array_elements_text(coalesce(v_rules -> 'enums' -> 'tax_decision_code', '[]'::jsonb)) e(v)
    where e.v = v_tax_decision_code
  ) then
    raise exception 'PM005: invalid tax_decision_code: %', v_tax_decision_code;
  end if;

  v_doc_type_text := case v_movement_intent
    when 'INTERNAL_TRANSFER' then 'transfer'
    when 'SHIP_DOMESTIC' then 'sale'
    when 'SHIP_EXPORT' then 'sale'
    when 'RETURN_FROM_CUSTOMER' then 'return'
    when 'LOSS' then 'adjustment'
    when 'DISPOSE' then 'waste'
    when 'PACKAGE_FILL' then 'production_receipt'
    when 'BREW_PRODUCE' then 'production_receipt'
    else 'transfer'
  end;

  if v_idempotency_key is not null then
    select m.id
      into v_movement_id
    from public.inv_movements m
    where m.tenant_id = v_tenant
      and m.meta ->> 'idempotency_key' = v_idempotency_key
      and m.doc_type = v_doc_type_text::public.inv_doc_type
    order by m.created_at desc
    limit 1;

    if v_movement_id is not null then
      return v_movement_id;
    end if;
  end if;

  select
    case lower(coalesce(rd.def_key, ''))
      when 'brewery' then 'BREWERY_MANUFACTUR'
      when 'brewery_manufactur' then 'BREWERY_MANUFACTUR'
      when 'brewery_storage' then 'BREWERY_STORAGE'
      when 'tax_storage' then 'TAX_STORAGE'
      when 'bonded_area' then 'TAX_STORAGE'
      when 'domestic_customer' then 'DOMESTIC_CUSTOMER'
      when 'oversea_customer' then 'OVERSEA_CUSTOMER'
      when 'other_brewery' then 'OTHER_BREWERY'
      when 'disposal_facility' then 'DISPOSAL_FACILITY'
      when 'direct_sales_shop' then 'DIRECT_SALES_SHOP'
      else upper(replace(coalesce(rd.def_key, ''), '-', '_'))
    end
    into v_src_site_type
  from public.mst_sites s
  left join public.registry_def rd
    on rd.def_id = s.site_type_id
   and rd.kind = 'site_type'
   and rd.is_active = true
  where s.tenant_id = v_tenant
    and s.id = v_src_site_id;

  if v_src_site_type is null then
    raise exception 'PM001: src_site not found or site_type is invalid';
  end if;

  select
    case lower(coalesce(rd.def_key, ''))
      when 'brewery' then 'BREWERY_MANUFACTUR'
      when 'brewery_manufactur' then 'BREWERY_MANUFACTUR'
      when 'brewery_storage' then 'BREWERY_STORAGE'
      when 'tax_storage' then 'TAX_STORAGE'
      when 'bonded_area' then 'TAX_STORAGE'
      when 'domestic_customer' then 'DOMESTIC_CUSTOMER'
      when 'oversea_customer' then 'OVERSEA_CUSTOMER'
      when 'other_brewery' then 'OTHER_BREWERY'
      when 'disposal_facility' then 'DISPOSAL_FACILITY'
      when 'direct_sales_shop' then 'DIRECT_SALES_SHOP'
      else upper(replace(coalesce(rd.def_key, ''), '-', '_'))
    end
    into v_dst_site_type
  from public.mst_sites s
  left join public.registry_def rd
    on rd.def_id = s.site_type_id
   and rd.kind = 'site_type'
   and rd.is_active = true
  where s.tenant_id = v_tenant
    and s.id = v_dst_site_id;

  if v_dst_site_type is null then
    raise exception 'PM001: dst_site not found or site_type is invalid';
  end if;

  select i.item
    into v_intent_rule
  from jsonb_array_elements(coalesce(v_rules -> 'movement_intent_rules', '[]'::jsonb)) i(item)
  where i.item ->> 'movement_intent' = v_movement_intent
    and exists (
      select 1
      from jsonb_array_elements_text(coalesce(i.item -> 'allowed_src_site_types', '[]'::jsonb)) s(v)
      where s.v = v_src_site_type
    )
    and exists (
      select 1
      from jsonb_array_elements_text(coalesce(i.item -> 'allowed_dst_site_types', '[]'::jsonb)) d(v)
      where d.v = v_dst_site_type
    )
  limit 1;

  if v_intent_rule is null then
    raise exception 'PM004: movement_intent/site_type combination is not allowed';
  end if;

  v_edge_type := coalesce(v_intent_rule ->> 'edge_type', 'MOVE');
  if v_edge_type not in ('MOVE', 'CONSUME', 'SPLIT', 'MERGE') then
    raise exception 'PM004: unsupported edge_type for product_move: %', v_edge_type;
  end if;

  select l.batch_id
    into v_source_batch_id
  from public.lot l
  where l.tenant_id = v_tenant
    and l.id = v_src_lot_id;

  if not found then
    raise exception 'PM006: source lot not found';
  end if;

  if v_source_batch_id is not null then
    perform public._assert_live_batch_for_write(v_source_batch_id);
  end if;

  select
    l.qty,
    l.unit,
    l.uom_id,
    l.site_id,
    l.lot_tax_type,
    l.status,
    l.lot_no,
    l.root_lot_id,
    l.material_id,
    l.package_id,
    l.batch_id,
    l.meta,
    l.produced_at,
    l.expires_at
    into
      v_source_lot_qty,
      v_source_lot_unit,
      v_source_lot_uom,
      v_source_lot_site,
      v_source_lot_tax_type,
      v_source_lot_status,
      v_source_lot_no,
      v_source_root_lot_id,
      v_source_material_id,
      v_source_package_id,
      v_source_batch_id,
      v_source_meta,
      v_source_produced_at,
      v_source_expires_at
  from public.lot l
  where l.tenant_id = v_tenant
    and l.id = v_src_lot_id
  for update;

  if not found then
    raise exception 'PM006: source lot not found';
  end if;

  perform public._assert_source_lot_not_after_movement(
    v_movement_at,
    array[v_src_lot_id],
    'product_move'
  );

  if v_source_lot_status <> 'active' then
    raise exception 'PM006: source lot is not movable. status=%', v_source_lot_status;
  end if;

  if v_movement_intent <> 'RETURN_FROM_CUSTOMER'
     and v_source_lot_site is not null
     and v_source_lot_site <> v_src_site_id then
    raise exception 'PM006: source lot site mismatch';
  end if;

  if v_source_lot_uom is distinct from v_uom_id then
    raise exception 'PM006: uom_id mismatch with source lot';
  end if;

  if v_source_lot_qty < v_qty then
    raise exception 'PM007: source lot insufficient quantity';
  end if;

  if v_unit is not null and coalesce(v_source_lot_unit, 0) < v_unit then
    raise exception 'PM007: source lot insufficient unit';
  end if;

  v_effective_lot_tax_type := coalesce(v_source_lot_tax_type, 'OUT_OF_SCOPE');

  select t.item
    into v_transform_rule
  from jsonb_array_elements(coalesce(v_rules -> 'tax_transformation_rules', '[]'::jsonb)) t(item)
  where t.item ->> 'movement_intent' = v_movement_intent
    and t.item ->> 'src_site_type' = v_src_site_type
    and t.item ->> 'dst_site_type' = v_dst_site_type
    and t.item ->> 'lot_tax_type' = v_effective_lot_tax_type
  limit 1;

  if v_transform_rule is null then
    raise exception 'PM005: no transformation rule for movement context';
  end if;

  select d.item
    into v_decision_rule
  from jsonb_array_elements(coalesce(v_transform_rule -> 'allowed_tax_decisions', '[]'::jsonb)) d(item)
  where d.item ->> 'tax_decision_code' = v_tax_decision_code
  limit 1;

  if v_decision_rule is null then
    raise exception 'PM005: tax_decision_code is not allowed for movement context';
  end if;

  select d.item
    into v_decision_definition
  from jsonb_array_elements(coalesce(v_rules -> 'tax_decision_definitions', '[]'::jsonb)) d(item)
  where d.item ->> 'tax_decision_code' = v_tax_decision_code
  limit 1;

  for v_required_meta_field in
    select f.item
    from jsonb_array_elements(
      case
        when jsonb_typeof(v_decision_rule -> 'required_movement_meta_fields') = 'array' then
          v_decision_rule -> 'required_movement_meta_fields'
        else
          coalesce(v_decision_definition -> 'required_movement_meta_fields', '[]'::jsonb)
      end
    ) f(item)
  loop
    v_required_meta_key := nullif(btrim(coalesce(v_required_meta_field ->> 'key', '')), '');
    if v_required_meta_key is null then
      continue;
    end if;

    v_required_meta_label := coalesce(
      nullif(btrim(coalesce(v_required_meta_field ->> 'label_ja', '')), ''),
      nullif(btrim(coalesce(v_required_meta_field ->> 'label_en', '')), ''),
      v_required_meta_key
    );
    v_required_meta_value := nullif(btrim(coalesce(v_meta ->> v_required_meta_key, '')), '');
    v_required_meta_max_length := case
      when nullif(btrim(coalesce(v_required_meta_field ->> 'max_length', '')), '') ~ '^[0-9]+$' then
        nullif(btrim(coalesce(v_required_meta_field ->> 'max_length', '')), '')::int
      else null
    end;

    if coalesce((v_required_meta_field ->> 'required')::boolean, true)
       and v_required_meta_value is null then
      raise exception 'PM001: required movement meta field is missing: %', v_required_meta_label;
    end if;

    if v_required_meta_value is not null
       and v_required_meta_max_length is not null
       and v_required_meta_max_length > 0
       and char_length(v_required_meta_value) > v_required_meta_max_length then
      raise exception 'PM002: movement meta field % exceeds max length %',
        v_required_meta_label,
        v_required_meta_max_length;
    end if;
  end loop;

  v_tax_event := coalesce(nullif(v_decision_rule ->> 'tax_event', ''), 'NONE');
  v_result_lot_tax_type := nullif(v_decision_rule ->> 'result_lot_tax_type', '');
  v_line_rules := coalesce(v_decision_rule -> 'lines_rules', '{}'::jsonb);
  v_allow_partial_quantity := coalesce((v_line_rules ->> 'allow_partial_quantity')::boolean, true);
  v_require_full_lot := coalesce((v_line_rules ->> 'require_full_lot')::boolean, false);

  if v_require_full_lot and v_qty <> v_source_lot_qty then
    raise exception 'PM008: full-lot movement required by rule';
  end if;

  if not v_allow_partial_quantity and v_qty < v_source_lot_qty then
    raise exception 'PM008: partial quantity is not allowed by rule';
  end if;

  if v_source_package_id is not null then
    select p.unit_volume, p.volume_uom, p.volume_fix_flg
      into v_source_package_unit_volume, v_source_package_volume_uom, v_source_package_volume_fix
    from public.mst_package p
    where p.tenant_id = v_tenant
      and p.id = v_source_package_id;

    if found and coalesce(v_source_package_volume_fix, true) then
      if v_unit is null then
        raise exception 'PM008: fixed-volume package movement requires package unit';
      end if;

      if abs(v_unit - round(v_unit)) > 0.000001 then
        raise exception 'PM008: fixed-volume package movement requires whole package unit';
      end if;

      select coalesce(
        case lower(btrim(coalesce(u.code, '')))
          when 'l' then 1
          when 'ml' then 0.001
          when 'kl' then 1000
          when 'gal_us' then 3.78541
          else null
        end,
        case lower(btrim(coalesce(u.base_code, '')))
          when 'l' then u.base_factor
          when 'ml' then u.base_factor * 0.001
          when 'kl' then u.base_factor * 1000
          when 'gal_us' then u.base_factor * 3.78541
          else null
        end
      )
        into v_source_uom_to_liters
      from public.mst_uom u
      where u.id = v_source_lot_uom;

      with normalized as (
        select lower(btrim(coalesce(v_source_package_volume_uom, ''))) as code
      ),
      uom_match as (
        select u.*
        from public.mst_uom u
        cross join normalized n
        where lower(u.id::text) = n.code
           or lower(u.code) = n.code
        order by
          case
            when u.owner_id = v_tenant or u.tenant_id = v_tenant then 0
            when u.scope = 'system' then 1
            else 2
          end,
          u.created_at desc
        limit 1
      )
      select coalesce(
        case n.code
          when 'l' then 1
          when 'ml' then 0.001
          when 'kl' then 1000
          when 'gal_us' then 3.78541
          else null
        end,
        case lower(btrim(coalesce(u.base_code, '')))
          when 'l' then u.base_factor
          when 'ml' then u.base_factor * 0.001
          when 'kl' then u.base_factor * 1000
          when 'gal_us' then u.base_factor * 3.78541
          else null
        end
      )
        into v_package_uom_to_liters
      from normalized n
      left join uom_match u on true;

      if v_source_uom_to_liters is null
         or v_source_uom_to_liters <= 0
         or v_package_uom_to_liters is null
         or v_package_uom_to_liters <= 0 then
        raise exception 'PM008: fixed-volume package unit conversion is unavailable';
      end if;

      v_expected_qty := v_unit * v_source_package_unit_volume * v_package_uom_to_liters / v_source_uom_to_liters;
      v_qty_tolerance := greatest(0.000001, 0.001 / v_source_uom_to_liters);

      if abs(v_qty - v_expected_qty) > v_qty_tolerance then
        raise exception 'PM008: fixed-volume package qty does not match package unit';
      end if;
    end if;
  end if;

  if v_movement_intent <> 'RETURN_FROM_CUSTOMER' then
    select i.id, i.qty
      into v_source_inv_id, v_source_inv_qty
    from public.inv_inventory i
    where i.tenant_id = v_tenant
      and i.site_id = v_src_site_id
      and i.equipment_id is null
      and i.lot_id = v_src_lot_id
      and i.uom_id = v_uom_id
    order by i.created_at, i.id
    limit 1
    for update;

    if not found or coalesce(v_source_inv_qty, 0) < v_qty then
      raise exception 'PM007: source inventory insufficient quantity';
    end if;
  end if;

  v_tax_rate := 0;
  v_tax_category_code := null;
  v_beer_category := null;
  v_beer_category_type_id := null;
  v_beer_abv := null;

  if v_tax_event in ('TAXABLE_REMOVAL', 'NON_TAXABLE_REMOVAL', 'EXPORT_EXEMPT', 'RETURN_TO_FACTORY') then
    if v_source_batch_id is null then
      if v_tax_event = 'TAXABLE_REMOVAL' then
        raise exception 'PM010: source beer category or tax category code could not be resolved for taxable movement';
      end if;
    else
      select
        coalesce(
          nullif(btrim(coalesce(v_batch_attr.value_json ->> 'def_id', '')), ''),
          nullif(btrim(coalesce(v_batch_attr.value_text, '')), '')
        ),
        v_batch_attr.value_ref_type_id,
        v_abv_attr.value_num
        into
          v_beer_category,
          v_beer_category_type_id,
          v_beer_abv
      from public.mes_batches b
      left join lateral (
        select ea.value_text, ea.value_json, ea.value_ref_type_id
        from public.entity_attr ea
        join public.attr_def ad
          on ad.attr_id = ea.attr_id
        where ea.tenant_id = v_tenant
          and ea.entity_type = 'batch'
          and ea.entity_id = b.id
          and ad.domain = 'batch'
          and ad.code = 'beer_category'
          and ad.is_active = true
        order by ea.updated_at desc
        limit 1
      ) v_batch_attr on true
      left join lateral (
        select ea.value_num
        from public.entity_attr ea
        join public.attr_def ad
          on ad.attr_id = ea.attr_id
        where ea.tenant_id = v_tenant
          and ea.entity_type = 'batch'
          and ea.entity_id = b.id
          and ad.domain = 'batch'
          and ad.code in ('actual_abv', 'target_abv')
          and ad.is_active = true
        order by case when ad.code = 'actual_abv' then 0 else 1 end, ea.updated_at desc
        limit 1
      ) v_abv_attr on true
      where b.tenant_id = v_tenant
        and b.id = v_source_batch_id
      limit 1;
    end if;

    if v_beer_category is null and v_beer_category_type_id is null then
      if v_tax_event = 'TAXABLE_REMOVAL' then
        raise exception 'PM010: source beer category or tax category code could not be resolved for taxable movement';
      end if;
    else
      v_tax_category_match_count := 0;

      if v_beer_category is not null then
        select count(*), max(v.key)
          into v_tax_category_match_count, v_tax_category_code
        from public.v_alcohol_type_options v
        where
          v.def_id::text = v_beer_category
          or v.def_key = v_beer_category
          or lower(coalesce(v.spec ->> 'name', '')) = lower(v_beer_category)
          or v.key = v_beer_category
          or v.value = v_beer_category;
      end if;

      if v_tax_category_match_count > 1 then
        if v_tax_event = 'TAXABLE_REMOVAL' then
          raise exception 'PM010: source beer category or tax category code could not be resolved for taxable movement';
        end if;
        v_tax_category_code := null;
      end if;

      if v_tax_category_code is null and v_beer_category_type_id is not null then
        select nullif(btrim(coalesce(td.meta ->> 'tax_category_code', '')), '')
          into v_tax_category_code
        from public.type_def td
        where td.tenant_id = v_tenant
          and td.type_id = v_beer_category_type_id
          and td.is_active = true
        limit 1;
      end if;

      if v_tax_category_code is null
         and v_beer_category is not null
         and btrim(v_beer_category) ~ '^[0-9]+(\.[0-9]+)?$' then
        v_tax_category_code := btrim(v_beer_category);
      end if;

      if v_tax_category_code is null then
        if v_tax_event = 'TAXABLE_REMOVAL' then
          raise exception 'PM010: source beer category or tax category code could not be resolved for taxable movement';
        end if;
      else
        begin
          v_tax_rate := public.get_current_tax_rate(v_tax_category_code, v_movement_business_date);
        exception
          when others then
            if v_tax_event = 'TAXABLE_REMOVAL' then
              raise exception 'PM011: %', sqlerrm;
            end if;
            v_tax_rate := 0;
        end;
      end if;
    end if;
  end if;

  if v_doc_no is null then
    v_doc_no := format(
      'PM-%s-%s',
      to_char(v_movement_at, 'YYYYMMDDHH24MISSMS'),
      substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)
    );
  end if;

  v_lot_no_base := coalesce(v_source_lot_no, 'LOT');
  perform pg_advisory_xact_lock(hashtext(v_tenant::text), hashtext(v_lot_no_base));

  insert into public.inv_movements (
    tenant_id, doc_no, doc_type, status, movement_at,
    src_site_id, dest_site_id, reason, meta, notes
  ) values (
    v_tenant,
    v_doc_no,
    v_doc_type_text::public.inv_doc_type,
    'posted',
    v_movement_at,
    v_src_site_id,
    v_dst_site_id,
    v_reason,
    v_meta || jsonb_build_object(
      'movement_intent', v_movement_intent,
      'tax_decision_code', v_tax_decision_code,
      'tax_event', v_tax_event,
      'tax_rate', v_tax_rate,
      'beer_category', v_beer_category,
      'tax_category_code', v_tax_category_code,
      'abv', v_beer_abv
    ),
    v_notes
  )
  returning id into v_movement_id;

  insert into public.inv_movement_lines (
    tenant_id, movement_id, line_no,
    material_id, package_id, batch_id, qty, unit, tax_rate, uom_id, notes, meta
  ) values (
    v_tenant,
    v_movement_id,
    1,
    coalesce(v_source_material_id, v_zero_material_id),
    v_source_package_id,
    v_source_batch_id,
    v_qty,
    v_unit,
    v_tax_rate,
    v_uom_id,
    v_notes,
    jsonb_build_object(
      'src_lot_id', v_src_lot_id,
      'movement_intent', v_movement_intent,
      'tax_decision_code', v_tax_decision_code,
      'tax_event', v_tax_event,
      'tax_rate', v_tax_rate,
      'rule_version', v_rules ->> 'version',
      'src_site_type', v_src_site_type,
      'dst_site_type', v_dst_site_type,
      'src_lot_tax_type', v_effective_lot_tax_type,
      'beer_category', v_beer_category,
      'tax_category_code', v_tax_category_code,
      'abv', v_beer_abv
    )
  )
  returning id into v_movement_line_id;

  if v_edge_type <> 'CONSUME' then
    -- Reuse previously mapped destination lot for this source lot/site when possible.
    select l.id
      into v_to_lot_id
    from public.lot l
    where l.tenant_id = v_tenant
      and l.site_id = v_dst_site_id
      and l.status = 'active'
      and l.uom_id = v_uom_id
      and l.meta ->> 'from_lot_id' = v_src_lot_id::text
    order by l.created_at desc, l.id desc
    limit 1
    for update;

    if v_to_lot_id is null then
      -- Prefer source lot_no. Fall back to suffixed lot_no only when uniqueness requires it.
      v_dest_lot_no := v_lot_no_base;
      if exists (
        select 1
        from public.lot l
        where l.tenant_id = v_tenant
          and l.lot_no = v_dest_lot_no
      ) then
        select coalesce(max(sub.seq), 0) + 1
          into v_next_lot_seq
        from (
          select case
                   when l.lot_no like v_lot_no_base || '\_%' escape '\'
                        and substring(l.lot_no from char_length(v_lot_no_base) + 2) ~ '^[0-9]+$'
                     then substring(l.lot_no from char_length(v_lot_no_base) + 2)::int
                   else null
                 end as seq
          from public.lot l
          where l.tenant_id = v_tenant
        ) sub;

        v_dest_lot_no := format('%s_%s', v_lot_no_base, lpad(v_next_lot_seq::text, 3, '0'));
      end if;

      insert into public.lot (
        tenant_id, lot_no, root_lot_id, material_id, package_id, batch_id, lot_tax_type, site_id,
        produced_at, expires_at, qty, unit, uom_id, status, meta, notes
      ) values (
        v_tenant,
        v_dest_lot_no,
        coalesce(v_source_root_lot_id, v_src_lot_id),
        coalesce(v_source_material_id, v_zero_material_id),
        v_source_package_id,
        v_source_batch_id,
        coalesce(v_result_lot_tax_type, v_effective_lot_tax_type),
        v_dst_site_id,
        v_source_produced_at,
        v_source_expires_at,
        v_qty,
        v_unit,
        v_uom_id,
        'active',
        coalesce(v_source_meta, '{}'::jsonb) || jsonb_build_object(
          'source_movement_id', v_movement_id,
          'from_lot_id', v_src_lot_id,
          'movement_intent', v_movement_intent,
          'tax_decision_code', v_tax_decision_code,
          'tax_event', v_tax_event
        ),
        v_notes
      )
      returning id into v_to_lot_id;
    else
      update public.lot l
         set qty = l.qty + v_qty,
             root_lot_id = coalesce(l.root_lot_id, v_source_root_lot_id, v_src_lot_id),
             unit = case
               when v_unit is not null then coalesce(l.unit, 0) + v_unit
               else l.unit
             end,
             lot_tax_type = coalesce(v_result_lot_tax_type, l.lot_tax_type),
             updated_at = now(),
             meta = coalesce(l.meta, '{}'::jsonb) || jsonb_build_object(
               'source_movement_id', v_movement_id,
               'movement_intent', v_movement_intent,
               'tax_decision_code', v_tax_decision_code,
               'tax_event', v_tax_event
             )
       where l.id = v_to_lot_id;
    end if;
  end if;

  update public.inv_movement_lines line
     set lot_id = case when v_edge_type = 'CONSUME' then v_src_lot_id else v_to_lot_id end,
         meta = coalesce(line.meta, '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object(
           'src_lot_id', v_src_lot_id,
           'dst_lot_id', case when v_edge_type = 'CONSUME' then null else v_to_lot_id end,
           'inventory_direction', case when v_edge_type = 'CONSUME' then 'source_only' else null end
         ))
   where line.tenant_id = v_tenant
     and line.id = v_movement_line_id;

  insert into public.lot_edge (
    tenant_id, movement_id, movement_line_id, edge_type,
    from_lot_id, to_lot_id, qty, uom_id, notes, meta
  ) values (
    v_tenant,
    v_movement_id,
    v_movement_line_id,
    v_edge_type::public.lot_edge_type,
    v_src_lot_id,
    case when v_edge_type = 'CONSUME' then null else v_to_lot_id end,
    v_qty,
    v_uom_id,
    v_notes,
    jsonb_build_object(
      'movement_intent', v_movement_intent,
      'tax_decision_code', v_tax_decision_code,
      'tax_event', v_tax_event
    )
  );

  if v_source_inv_id is not null then
    update public.inv_inventory i
       set qty = i.qty - v_qty
     where i.id = v_source_inv_id;
  end if;

  if v_edge_type <> 'CONSUME' then
    select i.id
      into v_dest_inv_id
    from public.inv_inventory i
    where i.tenant_id = v_tenant
      and i.site_id = v_dst_site_id
      and i.equipment_id is null
      and i.lot_id = v_to_lot_id
      and i.uom_id = v_uom_id
    order by i.created_at, i.id
    limit 1
    for update;

    if v_dest_inv_id is null then
      insert into public.inv_inventory (
        tenant_id, site_id, equipment_id, lot_id, qty, uom_id
      ) values (
        v_tenant, v_dst_site_id, null, v_to_lot_id, v_qty, v_uom_id
      );
    else
      update public.inv_inventory i
         set qty = i.qty + v_qty
       where i.id = v_dest_inv_id;
    end if;

    if v_movement_intent = 'RETURN_FROM_CUSTOMER'
       and not exists (
         select 1
         from public.inv_inventory i
         where i.tenant_id = v_tenant
           and i.site_id = v_dst_site_id
           and i.equipment_id is null
           and i.lot_id = v_to_lot_id
           and i.uom_id = v_uom_id
       ) then
      raise exception
        'PM012: RETURN_FROM_CUSTOMER must land in inv_inventory. dst_site_type=%',
        v_dst_site_type;
    end if;
  end if;

  update public.lot l
     set qty = l.qty - v_qty,
         unit = case
           when v_unit is not null then coalesce(l.unit, 0) - v_unit
           else l.unit
         end,
         status = case when l.qty - v_qty <= 0 then 'consumed' else l.status end,
         updated_at = now()
   where l.tenant_id = v_tenant
     and l.id = v_src_lot_id
  returning qty, unit into v_remaining_qty, v_remaining_unit;

  if v_remaining_qty < 0 then
    raise exception 'PM007: source lot insufficient quantity after update';
  end if;

  if v_unit is not null and coalesce(v_remaining_unit, 0) < 0 then
    raise exception 'PM007: source lot insufficient unit after update';
  end if;

  perform public._assert_non_negative_lot_qty(v_src_lot_id);

  begin
    perform audit_internal.record_business_event(jsonb_build_object(
      'tenant_id', v_tenant,
      'tenant_scope', 'tenant',
      'action', 'product_move.create',
      'action_group', 'movement',
      'action_kind', 'create',
      'severity', case when v_tax_event in ('TAXABLE_REMOVAL', 'EXPORT_EXEMPT', 'RETURN_TO_FACTORY') then 'warning' else 'info' end,
      'source_name', 'public.product_move',
      'status', 'success',
      'target_type', 'inv_movement',
      'target_id', v_movement_id::text,
      'target_label', v_doc_no,
      'business_date', v_movement_business_date::text,
      'parent_type', 'mes_batch',
      'parent_id', v_source_batch_id::text,
      'related_objects', jsonb_build_array(
        jsonb_build_object('type', 'lot', 'id', v_src_lot_id::text, 'role', 'source'),
        jsonb_build_object('type', 'lot', 'id', v_to_lot_id::text, 'role', 'destination'),
        jsonb_build_object('type', 'site', 'id', v_src_site_id::text, 'role', 'source'),
        jsonb_build_object('type', 'site', 'id', v_dst_site_id::text, 'role', 'destination')
      ),
      'idempotency_key', v_idempotency_key,
      'change_summary', jsonb_build_object(
        'movement_at', v_movement_at,
        'movement_intent', v_movement_intent,
        'tax_decision_code', v_tax_decision_code,
        'tax_event', v_tax_event,
        'edge_type', v_edge_type,
        'qty', v_qty,
        'unit', v_unit,
        'uom_id', v_uom_id,
        'source_batch_id', v_source_batch_id,
        'source_lot_id', v_src_lot_id,
        'destination_lot_id', v_to_lot_id,
        'source_site_id', v_src_site_id,
        'destination_site_id', v_dst_site_id
      )
    ));
  exception
    when others then null;
  end;

  return v_movement_id;

exception
  when unique_violation then
    if strpos(sqlerrm, 'inv_movements_tenant_id_doc_no_key') > 0 then
      raise exception 'PM001: duplicate doc_no';
    else
      raise;
    end if;
end;
$$;
comment on function public.product_move(jsonb) is '{"version":11}';
