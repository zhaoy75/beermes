-- Derived estimating-inventory read models and batch/policy commands.

create or replace function public.raw_material_supply_projection_get(
  p_filter jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes, audit_internal
as $$
declare
  v_tenant uuid;
  v_filter jsonb := coalesce(p_filter, '{}'::jsonb);
  v_today date := (now() at time zone 'Asia/Tokyo')::date;
  v_as_of date;
  v_horizon date;
  v_site uuid;
  v_material uuid;
  v_material_type uuid;
  v_include_forecast boolean;
  v_include_submitted boolean;
  v_shortage_only boolean;
  v_page integer;
  v_page_size integer;
  v_sort text;
  v_payload jsonb;
begin
  if jsonb_typeof(v_filter) <> 'object' then
    raise exception 'EIP001: projection filter must be a JSON object';
  end if;

  v_tenant := public._assert_tenant();
  v_as_of := coalesce(nullif(v_filter ->> 'as_of_date', '')::date, v_today);
  v_horizon := coalesce(nullif(v_filter ->> 'horizon_end_date', '')::date, v_today + 90);
  v_site := nullif(v_filter ->> 'site_id', '')::uuid;
  v_material := nullif(v_filter ->> 'material_id', '')::uuid;
  v_material_type := nullif(v_filter ->> 'material_type_id', '')::uuid;
  v_include_forecast := coalesce((v_filter ->> 'include_forecast')::boolean, true);
  v_include_submitted := coalesce((v_filter ->> 'include_submitted_supply')::boolean, false);
  v_shortage_only := coalesce((v_filter ->> 'shortage_only')::boolean, false);
  v_page := greatest(coalesce((v_filter ->> 'page')::integer, 1), 1);
  v_page_size := coalesce((v_filter ->> 'page_size')::integer, 50);
  v_sort := lower(coalesce(nullif(v_filter ->> 'sort', ''), 'first_shortage_date'));

  if v_as_of <> v_today then
    raise exception 'EIP002: as_of_date must equal the current JST business date (%)', v_today;
  end if;
  if v_horizon < v_as_of or v_horizon > v_as_of + 730 then
    raise exception 'EIP003: horizon_end_date must be between as_of_date and 730 days later';
  end if;
  if v_page_size < 1 or v_page_size > 200 then
    raise exception 'EIP004: page_size must be between 1 and 200';
  end if;
  if v_sort not in ('first_shortage_date', 'material', 'minimum_projected_qty', 'suggested_order_qty') then
    raise exception 'EIP005: unsupported projection sort';
  end if;
  if v_site is not null then
    if not exists (
      select 1 from public.mst_sites site
      where site.tenant_id = v_tenant and site.id = v_site and site.active
    ) then
      raise exception 'EIP006: active projection site was not found';
    end if;
    perform public._raw_material_assert_inventory_counting_site(v_tenant, v_site, 'EIP006');
  end if;

  with
  material_master as (
    select
      material.id as material_id,
      material.material_code,
      material.material_name,
      material.material_type_id,
      material.base_uom_id,
      base_uom.code as base_uom_code,
      base_uom.dimension::text as base_dimension,
      lower(coalesce(base_uom.base_code, base_uom.code)) as base_code,
      base_uom.base_factor
    from mes.mst_material material
    join public.mst_uom base_uom on base_uom.id = material.base_uom_id
    where material.tenant_id = v_tenant
      and material.status = 'active'
      and (v_material is null or material.id = v_material)
      and (v_material_type is null or material.material_type_id = v_material_type)
  ),
  on_hand_raw as (
    select
      inventory.site_id,
      lot.material_id,
      inventory.qty,
      inventory.uom_id,
      source_uom.dimension::text as source_dimension,
      lower(coalesce(source_uom.base_code, source_uom.code)) as source_base_code,
      source_uom.base_factor as source_factor,
      material.base_uom_id,
      material.base_dimension,
      material.base_code,
      material.base_factor
    from public.inv_inventory inventory
    join public.lot lot
      on lot.tenant_id = inventory.tenant_id
     and lot.id = inventory.lot_id
    join material_master material on material.material_id = lot.material_id
    join public.mst_uom source_uom on source_uom.id = inventory.uom_id
    join public.mst_sites site
      on site.tenant_id = inventory.tenant_id
     and site.id = inventory.site_id
    join public.registry_def site_type
      on site_type.def_id = site.site_type_id
     and site_type.kind = 'site_type'
     and site_type.is_active
    where inventory.tenant_id = v_tenant
      and site.active
      and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true)
      and (v_site is null or inventory.site_id = v_site)
  ),
  on_hand as (
    select
      material_id,
      site_id,
      round(sum(
        case
          when uom_id = base_uom_id then qty
          when source_dimension = base_dimension
           and source_base_code = base_code
           and source_factor > 0
           and base_factor > 0
            then qty * source_factor / base_factor
          else 0
        end
      ), 6) as qty,
      count(*) filter (
        where not (
          uom_id = base_uom_id
          or (
            source_dimension = base_dimension
            and source_base_code = base_code
            and source_factor > 0
            and base_factor > 0
          )
        )
      )::integer as unresolved_count
    from on_hand_raw
    group by material_id, site_id
  ),
  actual_base as (
    select
      actual.batch_material_plan_id as plan_id,
      round(sum(
        case
          when movement_line.uom_id = material.base_uom_id then movement_line.qty
          when movement_uom.dimension::text = material.base_dimension
           and lower(coalesce(movement_uom.base_code, movement_uom.code)) = material.base_code
           and movement_uom.base_factor > 0
           and material.base_factor > 0
            then movement_line.qty * movement_uom.base_factor / material.base_factor
          else 0
        end
      ), 6) as consumed_base_qty,
      count(*) filter (
        where not (
          movement_line.uom_id = material.base_uom_id
          or (
            movement_uom.dimension::text = material.base_dimension
            and lower(coalesce(movement_uom.base_code, movement_uom.code)) = material.base_code
            and movement_uom.base_factor > 0
            and material.base_factor > 0
          )
        )
      )::integer as unresolved_count
    from mes.batch_material_actual actual
    join mes.batch_material_plan plan
      on plan.tenant_id = actual.tenant_id
     and plan.id = actual.batch_material_plan_id
    join material_master material on material.material_id = plan.material_id
    join public.inv_movements movement
      on movement.tenant_id = actual.tenant_id
     and movement.id = actual.inventory_issue_movement_id
     and movement.status = 'posted'
     and movement.doc_type = 'production_issue'
    join public.inv_movement_lines movement_line
      on movement_line.tenant_id = movement.tenant_id
     and movement_line.movement_id = movement.id
     and movement_line.meta ->> 'batch_material_actual_id' = actual.id::text
    join public.mst_uom movement_uom on movement_uom.id = movement_line.uom_id
    where actual.tenant_id = v_tenant
      and actual.batch_material_plan_id is not null
      and actual.inventory_reversal_movement_id is null
    group by actual.batch_material_plan_id
  ),
  actual_linkage_unresolved as (
    select actual.batch_material_plan_id as plan_id,
           count(*)::integer as unresolved_count
    from mes.batch_material_actual actual
    where actual.tenant_id = v_tenant
      and actual.batch_material_plan_id is not null
      and actual.actual_qty > 0
      and (
        (
          actual.inventory_issue_movement_id is null
          and exists (
            select 1
            from public.inv_movement_lines movement_line
            join public.inv_movements movement
              on movement.tenant_id = movement_line.tenant_id
             and movement.id = movement_line.movement_id
             and movement.doc_type = 'production_issue'
            where movement_line.tenant_id = actual.tenant_id
              and movement_line.meta ->> 'batch_material_actual_id' = actual.id::text
          )
        )
        or (
          actual.inventory_issue_movement_id is not null
          and not (
            coalesce((
              select round(sum(matching_line.qty), 6)
              from public.inv_movement_lines matching_line
              where matching_line.tenant_id = actual.tenant_id
                and matching_line.movement_id = actual.inventory_issue_movement_id
                and matching_line.meta ->> 'batch_material_actual_id' = actual.id::text
            ), 0) = round(actual.actual_qty, 6)
            and (
              (
                actual.inventory_reversal_movement_id is null
                and exists (
                  select 1 from public.inv_movements issue
                  where issue.tenant_id = actual.tenant_id
                    and issue.id = actual.inventory_issue_movement_id
                    and issue.doc_type = 'production_issue'
                    and issue.status = 'posted'
                )
              )
              or (
                actual.inventory_reversal_movement_id is not null
                and exists (
                  select 1
                  from public.inv_movements issue
                  join public.inv_movements reversal
                    on reversal.tenant_id = issue.tenant_id
                   and reversal.id = actual.inventory_reversal_movement_id
                   and reversal.reversal_of_movement_id = issue.id
                   and reversal.status = 'posted'
                  where issue.tenant_id = actual.tenant_id
                    and issue.id = actual.inventory_issue_movement_id
                    and issue.doc_type = 'production_issue'
                    and issue.status = 'void'
                )
              )
            )
          )
        )
      )
    group by actual.batch_material_plan_id
  ),
  demand_raw as (
    select
      plan.id as source_id,
      plan.material_id,
      plan.demand_site_id as site_id,
      greatest(v_as_of, (plan.planned_use_at at time zone 'Asia/Tokyo')::date) as event_date,
      case when batch.status = 'planned' then 'forecast' else 'committed' end as demand_class,
      batch.batch_code as reference_no,
      batch.status::text as source_status,
      material.base_uom_id,
      case
        when plan.uom_id = material.base_uom_id then plan.planned_qty
        when plan_uom.dimension::text = material.base_dimension
         and lower(coalesce(plan_uom.base_code, plan_uom.code)) = material.base_code
         and plan_uom.base_factor > 0
         and material.base_factor > 0
          then plan.planned_qty * plan_uom.base_factor / material.base_factor
        else null
      end as planned_base_qty,
      coalesce(actual.consumed_base_qty, 0) as consumed_base_qty,
      coalesce(actual.unresolved_count, 0) + coalesce(linkage.unresolved_count, 0) as actual_unresolved_count,
      plan.planned_use_at,
      plan.uom_id,
      plan.demand_site_id,
      plan.material_id is not null and material.material_id is not null as material_resolved,
      exists (
        select 1
        from public.mst_sites demand_site
        join public.registry_def site_type
          on site_type.def_id = demand_site.site_type_id
         and site_type.kind = 'site_type'
         and site_type.is_active
        where demand_site.tenant_id = plan.tenant_id
          and demand_site.id = plan.demand_site_id
          and demand_site.active
          and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true)
      ) as site_resolved,
      plan.planned_use_at is not null as date_resolved
    from mes.batch_material_plan plan
    join public.mes_batches batch
      on batch.tenant_id = plan.tenant_id
     and batch.id = plan.batch_id
    left join mes.batch_step step
      on step.tenant_id = plan.tenant_id
     and step.id = plan.batch_step_id
    left join material_master material on material.material_id = plan.material_id
    left join public.mst_uom plan_uom on plan_uom.id = plan.uom_id
    left join actual_base actual on actual.plan_id = plan.id
    left join actual_linkage_unresolved linkage on linkage.plan_id = plan.id
    where plan.tenant_id = v_tenant
      and plan.is_active
      and batch.archived_at is null
      and not (coalesce(batch.meta, '{}'::jsonb) ? 'batch_cancellation')
      and batch.status in ('planned', 'ready', 'in_progress', 'hold')
      and (plan.batch_step_id is null or step.status::text not in ('completed', 'skipped', 'cancelled'))
      and (v_material is null or plan.material_id = v_material)
      and (v_site is null or plan.demand_site_id = v_site)
      and (v_material_type is null or material.material_type_id = v_material_type)
  ),
  demand as (
    select
      source_id,
      material_id,
      site_id,
      event_date,
      demand_class,
      reference_no,
      source_status,
      base_uom_id,
      round(greatest(planned_base_qty - consumed_base_qty, 0), 6) as qty
    from demand_raw
    where material_resolved
      and site_resolved
      and date_resolved
      and planned_base_qty is not null
      and actual_unresolved_count = 0
      and event_date <= v_horizon
      and planned_base_qty > consumed_base_qty
      and (demand_class <> 'forecast' or v_include_forecast)
  ),
  demand_unresolved as (
    select demand_class, count(*)::integer as unresolved_count
    from demand_raw
    where not material_resolved
       or not site_resolved
       or not date_resolved
       or planned_base_qty is null
       or actual_unresolved_count > 0
    group by demand_class
  ),
  receipt_base as (
    select
      line.purchase_order_line_id as order_line_id,
      round(sum(
        case
          when movement.reversal_of_movement_id is null then line.qty * order_line.base_qty_per_purchase_uom
          else -line.qty * order_line.base_qty_per_purchase_uom
        end
      ), 6) as received_base_qty
    from public.inv_movement_lines line
    join public.inv_movements movement
      on movement.tenant_id = line.tenant_id
     and movement.id = line.movement_id
    join mes.proc_purchase_order_line order_line
      on order_line.tenant_id = line.tenant_id
     and order_line.id = line.purchase_order_line_id
    where line.tenant_id = v_tenant
      and line.purchase_order_line_id is not null
      and (
        movement.status = 'posted'
        or (
          movement.status = 'void'
          and movement.reversal_of_movement_id is null
          and exists (
            select 1 from public.inv_movements reversal
            where reversal.tenant_id = movement.tenant_id
              and reversal.reversal_of_movement_id = movement.id
              and reversal.status = 'posted'
          )
        )
      )
    group by line.purchase_order_line_id
  ),
  incoming_raw as (
    select
      order_line.id as source_id,
      order_line.material_id,
      order_line.destination_site_id as site_id,
      greatest(v_as_of, order_line.scheduled_delivery_date) as event_date,
      purchase_order.order_no as reference_no,
      purchase_order.status::text as source_status,
      order_line.base_uom_id,
      exists (
        select 1
        from public.mst_sites destination
        join public.registry_def site_type
          on site_type.def_id = destination.site_type_id
         and site_type.kind = 'site_type'
         and site_type.is_active
        where destination.tenant_id = order_line.tenant_id
          and destination.id = order_line.destination_site_id
          and destination.active
          and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true)
      ) as site_resolved,
      round(
        (order_line.ordered_qty - order_line.cancelled_qty)
          * order_line.base_qty_per_purchase_uom
        - coalesce(receipt.received_base_qty, 0),
        6
      ) as qty
    from mes.proc_purchase_order_line order_line
    join mes.proc_purchase_order purchase_order
      on purchase_order.tenant_id = order_line.tenant_id
     and purchase_order.id = order_line.purchase_order_id
    join material_master material on material.material_id = order_line.material_id
    left join receipt_base receipt on receipt.order_line_id = order_line.id
    where order_line.tenant_id = v_tenant
      and purchase_order.closed_at is null
      and purchase_order.status in ('confirmed', 'partially_received', 'submitted')
      and (purchase_order.status <> 'submitted' or v_include_submitted)
      and order_line.status in ('open', 'partially_received')
      and order_line.scheduled_delivery_date <= v_horizon
      and (v_site is null or order_line.destination_site_id = v_site)
      and (v_material is null or order_line.material_id = v_material)
      and (v_material_type is null or material.material_type_id = v_material_type)
  ),
  incoming as (
    select * from incoming_raw where qty > 0 and site_resolved
  ),
  incoming_unresolved as (
    select count(*)::integer as unresolved_count
    from incoming_raw
    where qty < 0 or not site_resolved
  ),
  candidate as (
    select material_id, site_id from on_hand
    union
    select material_id, site_id from demand where material_id is not null and site_id is not null
    union
    select material_id, site_id from incoming where material_id is not null and site_id is not null
    union
    select material_id, site_id
    from demand_raw
    where material_id is not null and site_id is not null and site_resolved
    union
    select policy.material_id, policy.site_id
    from mes.proc_material_replenishment_policy policy
    where policy.tenant_id = v_tenant
      and policy.active
      and policy.site_id is not null
      and exists (
        select 1
        from public.mst_sites policy_site
        join public.registry_def site_type
          on site_type.def_id = policy_site.site_type_id
         and site_type.kind = 'site_type'
         and site_type.is_active
        where policy_site.tenant_id = policy.tenant_id
          and policy_site.id = policy.site_id
          and policy_site.active
          and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true)
      )
      and (v_material is null or policy.material_id = v_material)
      and (v_site is null or policy.site_id = v_site)
  ),
  candidate_with_policy as (
    select
      candidate.material_id,
      candidate.site_id,
      material.material_code,
      material.material_name,
      material.material_type_id,
      material.base_uom_id,
      material.base_uom_code,
      site.name as site_name,
      coalesce(site_policy.id, default_policy.id) as policy_id,
      case when site_policy.id is not null then site_policy.site_id else default_policy.site_id end as policy_site_id,
      case
        when site_policy.id is not null then 'site'
        when default_policy.id is not null then 'tenant_default'
        else null
      end as policy_scope,
      coalesce(site_policy.row_version, default_policy.row_version) as policy_row_version,
      coalesce(site_policy.safety_stock_qty, default_policy.safety_stock_qty, 0) as safety_stock_qty,
      coalesce(site_policy.reorder_point_qty, default_policy.reorder_point_qty, 0) as reorder_point_qty,
      coalesce(site_policy.target_stock_qty, default_policy.target_stock_qty, 0) as target_stock_qty,
      coalesce(site_policy.minimum_order_qty, default_policy.minimum_order_qty, 0) as minimum_order_qty,
      coalesce(site_policy.order_multiple_qty, default_policy.order_multiple_qty, 0) as order_multiple_qty,
      coalesce(site_policy.lead_time_days, default_policy.lead_time_days, 0) as lead_time_days,
      coalesce(site_policy.preferred_supplier_site_id, default_policy.preferred_supplier_site_id) as preferred_supplier_site_id,
      coalesce(site_policy.purchase_uom_id, default_policy.purchase_uom_id) as purchase_uom_id,
      coalesce(site_policy.base_qty_per_purchase_uom, default_policy.base_qty_per_purchase_uom) as base_qty_per_purchase_uom,
      coalesce(site_policy.default_unit_price, default_policy.default_unit_price) as default_unit_price,
      coalesce(site_policy.currency_code, default_policy.currency_code) as currency_code
    from candidate
    join material_master material on material.material_id = candidate.material_id
    join public.mst_sites site
      on site.tenant_id = v_tenant
     and site.id = candidate.site_id
     and site.active
    join public.registry_def site_type
      on site_type.def_id = site.site_type_id
     and site_type.kind = 'site_type'
     and site_type.is_active
     and coalesce((site_type.spec ->> 'inventory_count_flg')::boolean, true)
    left join lateral (
      select policy.*
      from mes.proc_material_replenishment_policy policy
      where policy.tenant_id = v_tenant
        and policy.material_id = candidate.material_id
        and policy.site_id = candidate.site_id
        and policy.active
      order by policy.updated_at desc, policy.id
      limit 1
    ) site_policy on true
    left join lateral (
      select policy.*
      from mes.proc_material_replenishment_policy policy
      where policy.tenant_id = v_tenant
        and policy.material_id = candidate.material_id
        and policy.site_id is null
        and policy.active
      order by policy.updated_at desc, policy.id
      limit 1
    ) default_policy on true
  ),
  events as (
    select material_id, site_id, event_date, 10 as event_sort, source_id, -qty as delta_qty
    from demand
    union all
    select material_id, site_id, event_date, 20 as event_sort, source_id, qty as delta_qty
    from incoming
  ),
  event_running as (
    select
      event.material_id,
      event.site_id,
      event.event_date,
      event.event_sort,
      event.source_id,
      coalesce(on_hand.qty, 0) + sum(event.delta_qty) over (
        partition by event.material_id, event.site_id
        order by event.event_date, event.event_sort, event.source_id
        rows between unbounded preceding and current row
      ) as running_qty
    from events event
    left join on_hand
      on on_hand.material_id = event.material_id
     and on_hand.site_id = event.site_id
  ),
  projection as (
    select
      candidate.*,
      round(coalesce(on_hand.qty, 0), 6) as on_hand_qty,
      round(coalesce((select sum(qty) from demand d where d.material_id = candidate.material_id and d.site_id = candidate.site_id and d.demand_class = 'committed'), 0), 6) as committed_demand_qty,
      round(coalesce((select sum(qty) from demand d where d.material_id = candidate.material_id and d.site_id = candidate.site_id and d.demand_class = 'forecast'), 0), 6) as forecast_demand_qty,
      round(coalesce((select sum(qty) from incoming i where i.material_id = candidate.material_id and i.site_id = candidate.site_id and i.source_status <> 'submitted'), 0), 6) as confirmed_incoming_qty,
      round(coalesce(on_hand.qty, 0) + coalesce((select sum(delta_qty) from events e where e.material_id = candidate.material_id and e.site_id = candidate.site_id), 0), 6) as ending_projected_qty,
      round(least(
        coalesce(on_hand.qty, 0),
        coalesce((select min(running_qty) from event_running running where running.material_id = candidate.material_id and running.site_id = candidate.site_id), coalesce(on_hand.qty, 0))
      ), 6) as minimum_projected_qty,
      case
        when coalesce(on_hand.qty, 0) < candidate.safety_stock_qty then v_as_of
        else (
          select min(running.event_date)
          from event_running running
          where running.material_id = candidate.material_id
            and running.site_id = candidate.site_id
            and running.running_qty < candidate.safety_stock_qty
        )
      end as first_shortage_date,
      coalesce(on_hand.unresolved_count, 0) as on_hand_unresolved_count
    from candidate_with_policy candidate
    left join on_hand
      on on_hand.material_id = candidate.material_id
     and on_hand.site_id = candidate.site_id
  ),
  completeness as (
    select
      coalesce((select sum(unresolved_count) from demand_unresolved where demand_class = 'committed'), 0)::integer as committed_count,
      coalesce((select sum(unresolved_count) from demand_unresolved where demand_class = 'forecast'), 0)::integer as forecast_count,
      coalesce((select unresolved_count from incoming_unresolved), 0)::integer as incoming_count,
      coalesce((select sum(unresolved_count) from on_hand), 0)::integer as on_hand_count
  ),
  shaped as (
    select
      projection.*,
      case
        when completeness.committed_count > 0
          or (v_include_forecast and completeness.forecast_count > 0)
          or completeness.incoming_count > 0
          or projection.on_hand_unresolved_count > 0 then 'data_issue'
        when projection.minimum_projected_qty < 0 then 'shortage'
        when projection.minimum_projected_qty < projection.safety_stock_qty then 'below_safety_stock'
        else 'ok'
      end as severity,
      case
        when completeness.committed_count > 0
          or (v_include_forecast and completeness.forecast_count > 0)
          or completeness.incoming_count > 0
          or projection.on_hand_unresolved_count > 0 then 0::numeric
        when projection.minimum_projected_qty >= projection.safety_stock_qty then 0::numeric
        else round(
          case
            when projection.order_multiple_qty > 0 then
              ceil(
                greatest(
                  projection.target_stock_qty - projection.minimum_projected_qty,
                  projection.minimum_order_qty
                ) / projection.order_multiple_qty
              ) * projection.order_multiple_qty
            else greatest(
              projection.target_stock_qty - projection.minimum_projected_qty,
              projection.minimum_order_qty
            )
          end,
          6
        )
      end as suggested_order_qty,
      completeness.*,
      projection.policy_id is null as policy_missing
    from projection
    cross join completeness
  ),
  filtered as (
    select *
    from shaped
    where not v_shortage_only
       or severity in ('shortage', 'below_safety_stock', 'data_issue')
  ),
  ordered as (
    select *
    from filtered
    order by
      case when v_sort = 'first_shortage_date' then first_shortage_date end nulls last,
      case when v_sort = 'material' then lower(material_name) end,
      case when v_sort = 'minimum_projected_qty' then minimum_projected_qty end,
      case when v_sort = 'suggested_order_qty' then suggested_order_qty end desc,
      lower(material_name), site_name, material_id, site_id
  ),
  paged as (
    select * from ordered
    offset (v_page - 1) * v_page_size
    limit v_page_size
  )
  select jsonb_build_object(
    'calculated_at', now(),
    'as_of_date', v_as_of,
    'horizon_end_date', v_horizon,
    'projection_complete', completeness.committed_count = 0
      and (not v_include_forecast or completeness.forecast_count = 0)
      and completeness.incoming_count = 0
      and completeness.on_hand_count = 0,
    'suggestions_enabled', completeness.committed_count = 0
      and (not v_include_forecast or completeness.forecast_count = 0)
      and completeness.incoming_count = 0
      and completeness.on_hand_count = 0,
    'unresolved_demand', jsonb_build_object(
      'committed_count', completeness.committed_count,
      'forecast_count', completeness.forecast_count,
      'incoming_count', completeness.incoming_count,
      'on_hand_count', completeness.on_hand_count,
      'total_count', completeness.committed_count + completeness.forecast_count
        + completeness.incoming_count + completeness.on_hand_count
    ),
    'summary', jsonb_build_object(
      'shortage_count', (select count(*) from filtered where severity = 'shortage'),
      'below_safety_stock_count', (select count(*) from filtered where severity = 'below_safety_stock'),
      'data_issue_count', (select count(*) from filtered where severity = 'data_issue'),
      'suggested_line_count', (select count(*) from filtered where suggested_order_qty > 0)
    ),
    'page', v_page,
    'page_size', v_page_size,
    'total', (select count(*) from filtered),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object(
        'material_id', row.material_id,
        'material_code', row.material_code,
        'material_name', row.material_name,
        'material_type_id', row.material_type_id,
        'site_id', row.site_id,
        'site_name', row.site_name,
        'base_uom_id', row.base_uom_id,
        'base_uom_code', row.base_uom_code,
        'on_hand_qty', row.on_hand_qty::text,
        'committed_demand_qty', row.committed_demand_qty::text,
        'forecast_demand_qty', row.forecast_demand_qty::text,
        'confirmed_incoming_qty', row.confirmed_incoming_qty::text,
        'ending_projected_qty', row.ending_projected_qty::text,
        'minimum_projected_qty', row.minimum_projected_qty::text,
        'safety_stock_qty', row.safety_stock_qty::text,
        'reorder_point_qty', row.reorder_point_qty::text,
        'target_stock_qty', row.target_stock_qty::text,
        'first_shortage_date', row.first_shortage_date,
        'suggested_delivery_date', case
          when row.first_shortage_date is null then null
          else greatest(v_as_of, row.first_shortage_date - 1)
        end,
        'order_by_date', case
          when row.first_shortage_date is null then null
          else greatest(v_as_of, row.first_shortage_date - 1) - row.lead_time_days
        end,
        'expedite_required', row.first_shortage_date is not null and (
          row.first_shortage_date - 1 < v_as_of
          or greatest(v_as_of, row.first_shortage_date - 1) - row.lead_time_days < v_as_of
        ),
        'suggested_order_qty', row.suggested_order_qty::text,
        'severity', row.severity,
        'policy_missing', row.policy_missing,
        'policy_id', row.policy_id,
        'policy_site_id', row.policy_site_id,
        'policy_scope', row.policy_scope,
        'policy_row_version', row.policy_row_version,
        'lead_time_days', row.lead_time_days,
        'minimum_order_qty', row.minimum_order_qty::text,
        'order_multiple_qty', row.order_multiple_qty::text,
        'preferred_supplier_site_id', row.preferred_supplier_site_id,
        'purchase_uom_id', row.purchase_uom_id,
        'base_qty_per_purchase_uom', row.base_qty_per_purchase_uom::text,
        'suggested_order_purchase_qty', case
          when row.base_qty_per_purchase_uom > 0 then
            (ceil(row.suggested_order_qty * 1000000 / row.base_qty_per_purchase_uom) / 1000000)::text
          else null
        end,
        'default_unit_price', row.default_unit_price::text,
        'currency_code', row.currency_code,
        'warnings', case
          when row.on_hand_unresolved_count > 0 then jsonb_build_array('missing_on_hand_uom_conversion')
          when row.policy_missing then jsonb_build_array('replenishment_policy_missing')
          else '[]'::jsonb
        end
      )) from paged row
    ), '[]'::jsonb)
  )
  into v_payload
  from completeness;

  return v_payload;
end;
$$;
comment on function public.raw_material_supply_projection_get(jsonb) is '{"version":3}';

create or replace function public.raw_material_supply_timeline_get(
  p_material_id uuid,
  p_filter jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes, audit_internal
as $$
declare
  v_tenant uuid;
  v_filter jsonb := coalesce(p_filter, '{}'::jsonb);
  v_site uuid;
  v_today date := (now() at time zone 'Asia/Tokyo')::date;
  v_horizon date;
  v_include_forecast boolean;
  v_include_submitted boolean;
  v_summary jsonb;
  v_opening numeric := 0;
  v_events jsonb;
begin
  if p_material_id is null then
    raise exception 'EIT001: material_id is required';
  end if;
  if jsonb_typeof(v_filter) <> 'object' then
    raise exception 'EIT002: timeline filter must be a JSON object';
  end if;

  v_tenant := public._assert_tenant();
  v_site := nullif(v_filter ->> 'site_id', '')::uuid;
  v_horizon := coalesce(nullif(v_filter ->> 'horizon_end_date', '')::date, v_today + 90);
  v_include_forecast := coalesce((v_filter ->> 'include_forecast')::boolean, true);
  v_include_submitted := coalesce((v_filter ->> 'include_submitted_supply')::boolean, false);

  if v_site is null then
    raise exception 'EIT003: site_id is required';
  end if;
  if not exists (
    select 1 from public.mst_sites site
    where site.tenant_id = v_tenant and site.id = v_site and site.active
  ) then
    raise exception 'EIT004: active timeline site was not found';
  end if;
  perform public._raw_material_assert_inventory_counting_site(v_tenant, v_site, 'EIT004');

  v_summary := public.raw_material_supply_projection_get(
    v_filter || jsonb_build_object('material_id', p_material_id, 'page', 1, 'page_size', 200)
  );

  select coalesce(sum(
    case
      when inventory.uom_id = material.base_uom_id then inventory.qty
      when inventory_uom.dimension = base_uom.dimension
       and lower(coalesce(inventory_uom.base_code, inventory_uom.code)) = lower(coalesce(base_uom.base_code, base_uom.code))
       and inventory_uom.base_factor > 0
       and base_uom.base_factor > 0
        then inventory.qty * inventory_uom.base_factor / base_uom.base_factor
      else 0
    end
  ), 0)
  into v_opening
  from public.inv_inventory inventory
  join public.lot lot
    on lot.tenant_id = inventory.tenant_id
   and lot.id = inventory.lot_id
  join mes.mst_material material
    on material.tenant_id = lot.tenant_id
   and material.id = lot.material_id
  join public.mst_uom inventory_uom on inventory_uom.id = inventory.uom_id
  join public.mst_uom base_uom on base_uom.id = material.base_uom_id
  where inventory.tenant_id = v_tenant
    and lot.material_id = p_material_id
    and (v_site is null or inventory.site_id = v_site);

  with actual_qty as (
    select
      actual.batch_material_plan_id,
      sum(
        case
          when movement_line.uom_id = material.base_uom_id then movement_line.qty
          when movement_uom.dimension = base_uom.dimension
           and lower(coalesce(movement_uom.base_code, movement_uom.code)) = lower(coalesce(base_uom.base_code, base_uom.code))
           and movement_uom.base_factor > 0
           and base_uom.base_factor > 0
            then movement_line.qty * movement_uom.base_factor / base_uom.base_factor
          else 0
        end
      ) as qty,
      count(*) filter (
        where not (
          movement_line.uom_id = material.base_uom_id
          or (
            movement_uom.dimension = base_uom.dimension
            and lower(coalesce(movement_uom.base_code, movement_uom.code)) = lower(coalesce(base_uom.base_code, base_uom.code))
            and movement_uom.base_factor > 0
            and base_uom.base_factor > 0
          )
        )
      )::integer as unresolved_count
    from mes.batch_material_actual actual
    join mes.batch_material_plan plan
      on plan.tenant_id = actual.tenant_id
     and plan.id = actual.batch_material_plan_id
    join mes.mst_material material
      on material.tenant_id = plan.tenant_id
     and material.id = plan.material_id
    join public.inv_movements movement
      on movement.tenant_id = actual.tenant_id
     and movement.id = actual.inventory_issue_movement_id
     and movement.status = 'posted'
     and movement.doc_type = 'production_issue'
    join public.inv_movement_lines movement_line
      on movement_line.tenant_id = movement.tenant_id
     and movement_line.movement_id = movement.id
     and movement_line.meta ->> 'batch_material_actual_id' = actual.id::text
    join public.mst_uom movement_uom on movement_uom.id = movement_line.uom_id
    join public.mst_uom base_uom on base_uom.id = material.base_uom_id
    where actual.tenant_id = v_tenant
      and actual.batch_material_plan_id is not null
      and actual.inventory_reversal_movement_id is null
    group by actual.batch_material_plan_id
  ),
  actual_linkage_unresolved as (
    select actual.batch_material_plan_id,
           count(*)::integer as unresolved_count
    from mes.batch_material_actual actual
    where actual.tenant_id = v_tenant
      and actual.batch_material_plan_id is not null
      and actual.actual_qty > 0
      and (
        (
          actual.inventory_issue_movement_id is null
          and exists (
            select 1
            from public.inv_movement_lines movement_line
            join public.inv_movements movement
              on movement.tenant_id = movement_line.tenant_id
             and movement.id = movement_line.movement_id
             and movement.doc_type = 'production_issue'
            where movement_line.tenant_id = actual.tenant_id
              and movement_line.meta ->> 'batch_material_actual_id' = actual.id::text
          )
        )
        or (
          actual.inventory_issue_movement_id is not null
          and not (
            coalesce((
              select round(sum(matching_line.qty), 6)
              from public.inv_movement_lines matching_line
              where matching_line.tenant_id = actual.tenant_id
                and matching_line.movement_id = actual.inventory_issue_movement_id
                and matching_line.meta ->> 'batch_material_actual_id' = actual.id::text
            ), 0) = round(actual.actual_qty, 6)
            and (
              (
                actual.inventory_reversal_movement_id is null
                and exists (
                  select 1 from public.inv_movements issue
                  where issue.tenant_id = actual.tenant_id
                    and issue.id = actual.inventory_issue_movement_id
                    and issue.doc_type = 'production_issue'
                    and issue.status = 'posted'
                )
              )
              or (
                actual.inventory_reversal_movement_id is not null
                and exists (
                  select 1
                  from public.inv_movements issue
                  join public.inv_movements reversal
                    on reversal.tenant_id = issue.tenant_id
                   and reversal.id = actual.inventory_reversal_movement_id
                   and reversal.reversal_of_movement_id = issue.id
                   and reversal.status = 'posted'
                  where issue.tenant_id = actual.tenant_id
                    and issue.id = actual.inventory_issue_movement_id
                    and issue.doc_type = 'production_issue'
                    and issue.status = 'void'
                )
              )
            )
          )
        )
      )
    group by actual.batch_material_plan_id
  ),
  receipt_qty as (
    select
      line.purchase_order_line_id,
      sum(case when movement.reversal_of_movement_id is null then line.qty else -line.qty end) as qty
    from public.inv_movement_lines line
    join public.inv_movements movement
      on movement.tenant_id = line.tenant_id
     and movement.id = line.movement_id
    where line.tenant_id = v_tenant
      and line.purchase_order_line_id is not null
      and (
        movement.status = 'posted'
        or (
          movement.status = 'void'
          and movement.reversal_of_movement_id is null
          and exists (
            select 1 from public.inv_movements reversal
            where reversal.tenant_id = movement.tenant_id
              and reversal.reversal_of_movement_id = movement.id
              and reversal.status = 'posted'
          )
        )
      )
    group by line.purchase_order_line_id
  ),
  event_source as (
    select
      'demand:' || plan.id::text as event_key,
      greatest(v_today, (plan.planned_use_at at time zone 'Asia/Tokyo')::date) as event_date,
      10 as event_sort,
      case when batch.status = 'planned' then 'forecast_demand' else 'committed_demand' end as event_type,
      plan.id as source_id,
      batch.batch_code as reference_no,
      batch.status::text as source_status,
      -greatest(
        plan.planned_qty * case
          when plan.uom_id = material.base_uom_id then 1
          else plan_uom.base_factor / base_uom.base_factor
        end - coalesce(actual.qty, 0),
        0
      ) as qty_delta,
      '/batches/' || batch.id::text as navigation_target
    from mes.batch_material_plan plan
    join public.mes_batches batch
      on batch.tenant_id = plan.tenant_id
     and batch.id = plan.batch_id
    left join mes.batch_step step
      on step.tenant_id = plan.tenant_id
     and step.id = plan.batch_step_id
    join mes.mst_material material
      on material.tenant_id = plan.tenant_id
     and material.id = plan.material_id
    join public.mst_uom plan_uom on plan_uom.id = plan.uom_id
    join public.mst_uom base_uom on base_uom.id = material.base_uom_id
    left join actual_qty actual on actual.batch_material_plan_id = plan.id
    left join actual_linkage_unresolved linkage on linkage.batch_material_plan_id = plan.id
    where plan.tenant_id = v_tenant
      and plan.material_id = p_material_id
      and (v_site is null or plan.demand_site_id = v_site)
      and plan.is_active
      and plan.planned_use_at is not null
      and batch.archived_at is null
      and not (coalesce(batch.meta, '{}'::jsonb) ? 'batch_cancellation')
      and batch.status in ('planned', 'ready', 'in_progress', 'hold')
      and (plan.batch_step_id is null or step.status::text not in ('completed', 'skipped', 'cancelled'))
      and (batch.status <> 'planned' or v_include_forecast)
      and greatest(v_today, (plan.planned_use_at at time zone 'Asia/Tokyo')::date) <= v_horizon
      and coalesce(actual.unresolved_count, 0) = 0
      and coalesce(linkage.unresolved_count, 0) = 0
      and (
        plan.uom_id = material.base_uom_id
        or (
          plan_uom.dimension = base_uom.dimension
          and lower(coalesce(plan_uom.base_code, plan_uom.code)) = lower(coalesce(base_uom.base_code, base_uom.code))
          and plan_uom.base_factor > 0
          and base_uom.base_factor > 0
        )
      )

    union all

    select
      'incoming:' || line.id::text,
      greatest(v_today, line.scheduled_delivery_date),
      20,
      case when purchase_order.status = 'submitted' then 'submitted_incoming' else 'confirmed_incoming' end,
      line.id,
      purchase_order.order_no,
      purchase_order.status::text,
      (line.ordered_qty - line.cancelled_qty - coalesce(receipt.qty, 0))
        * line.base_qty_per_purchase_uom,
      '/purchase-orders/' || purchase_order.id::text
    from mes.proc_purchase_order_line line
    join mes.proc_purchase_order purchase_order
      on purchase_order.tenant_id = line.tenant_id
     and purchase_order.id = line.purchase_order_id
    left join receipt_qty receipt on receipt.purchase_order_line_id = line.id
    where line.tenant_id = v_tenant
      and line.material_id = p_material_id
      and (v_site is null or line.destination_site_id = v_site)
      and purchase_order.closed_at is null
      and purchase_order.status in ('submitted', 'confirmed', 'partially_received')
      and (purchase_order.status <> 'submitted' or v_include_submitted)
      and line.status in ('open', 'partially_received')
      and line.scheduled_delivery_date <= v_horizon
      and line.ordered_qty - line.cancelled_qty - coalesce(receipt.qty, 0) > 0
  ),
  running as (
    select
      event_source.*,
      v_opening + sum(qty_delta) over (
        order by event_date, event_sort, event_key
        rows between unbounded preceding and current row
      ) as running_qty
    from event_source
    where qty_delta <> 0
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'event_key', event_key,
    'event_date', event_date,
    'event_type', event_type,
    'source_id', source_id,
    'reference_no', reference_no,
    'source_status', source_status,
    'qty_delta', round(qty_delta, 6)::text,
    'running_qty', round(running_qty, 6)::text,
    'navigation_target', navigation_target
  ) order by event_date, event_sort, event_key), '[]'::jsonb)
  into v_events
  from running;

  return jsonb_build_object(
    'calculated_at', v_summary -> 'calculated_at',
    'as_of_date', v_summary -> 'as_of_date',
    'horizon_end_date', v_summary -> 'horizon_end_date',
    'projection_complete', v_summary -> 'projection_complete',
    'suggestions_enabled', v_summary -> 'suggestions_enabled',
    'unresolved_demand', v_summary -> 'unresolved_demand',
    'summary', coalesce(v_summary -> 'rows' -> 0, '{}'::jsonb),
    'opening_qty', round(v_opening, 6)::text,
    'events', v_events
  );
end;
$$;
comment on function public.raw_material_supply_timeline_get(uuid, jsonb) is '{"version":3}';

create or replace function public.replenishment_policy_save_command(
  p_policy_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes, audit_internal
as $$
declare
  v_tenant uuid;
  v_actor uuid := auth.uid();
  v_policy mes.proc_material_replenishment_policy%rowtype;
  v_material uuid;
  v_site uuid;
  v_base_uom uuid;
  v_purchase_uom uuid;
  v_conversion_factor numeric;
  v_supplier uuid;
  v_expected bigint;
begin
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' then
    raise exception 'EIP101: policy document must be a JSON object';
  end if;

  v_tenant := public._assert_tenant();
  v_material := nullif(p_doc ->> 'material_id', '')::uuid;
  v_site := nullif(p_doc ->> 'site_id', '')::uuid;
  v_base_uom := nullif(p_doc ->> 'base_uom_id', '')::uuid;
  v_purchase_uom := nullif(p_doc ->> 'purchase_uom_id', '')::uuid;
  v_conversion_factor := nullif(p_doc ->> 'base_qty_per_purchase_uom', '')::numeric;
  v_supplier := nullif(p_doc ->> 'preferred_supplier_site_id', '')::uuid;
  v_expected := nullif(p_doc ->> 'expected_row_version', '')::bigint;

  if v_material is null or v_base_uom is null then
    raise exception 'EIP102: material_id and base_uom_id are required';
  end if;
  if not exists (
    select 1 from mes.mst_material material
    where material.tenant_id = v_tenant
      and material.id = v_material
      and material.base_uom_id = v_base_uom
  ) then
    raise exception 'EIP103: material/base UOM was not found in current tenant';
  end if;
  if v_site is not null and not exists (
    select 1 from public.mst_sites site
    where site.tenant_id = v_tenant and site.id = v_site and site.active
  ) then
    raise exception 'EIP104: active policy site was not found in current tenant';
  end if;
  if v_site is not null then
    perform public._raw_material_assert_inventory_counting_site(v_tenant, v_site, 'EIP104');
  end if;
  if v_supplier is not null and not exists (
    select 1
    from public.mst_sites supplier
    join public.registry_def definition on definition.def_id = supplier.site_type_id
    where supplier.tenant_id = v_tenant
      and supplier.id = v_supplier
      and supplier.active
      and definition.kind = 'site_type'
      and definition.def_key = 'supplier'
      and definition.is_active
      and (definition.scope = 'system' or (definition.scope = 'tenant' and definition.owner_id = v_tenant))
  ) then
    raise exception 'EIP105: preferred supplier must be an active supplier site in the current tenant';
  end if;
  if (v_purchase_uom is null) <> (v_conversion_factor is null) then
    raise exception 'EIP107: purchase UOM and conversion factor must be provided together';
  end if;
  if nullif(p_doc ->> 'default_unit_price', '')::numeric < 0 then
    raise exception 'EIP109: default unit price must be non-negative';
  end if;
  if v_purchase_uom is not null and not exists (
    select 1
    from public.mst_uom purchase_uom
    join public.mst_uom base_uom on base_uom.id = v_base_uom
    where purchase_uom.id = v_purchase_uom
      and (purchase_uom.scope = 'system' or (purchase_uom.scope = 'tenant' and purchase_uom.owner_id = v_tenant))
      and purchase_uom.dimension = base_uom.dimension
      and lower(coalesce(purchase_uom.base_code, purchase_uom.code)) = lower(coalesce(base_uom.base_code, base_uom.code))
      and purchase_uom.base_factor > 0
      and base_uom.base_factor > 0
      and round(v_conversion_factor, 12) = round(purchase_uom.base_factor / base_uom.base_factor, 12)
  ) then
    raise exception 'EIP108: conversion factor must match the compatible UOM master conversion';
  end if;

  if p_policy_id is null then
    insert into mes.proc_material_replenishment_policy (
      tenant_id, material_id, site_id, base_uom_id, preferred_supplier_site_id,
      supplier_material_code, purchase_uom_id, base_qty_per_purchase_uom,
      lead_time_days, minimum_order_qty, order_multiple_qty, default_unit_price,
      currency_code, safety_stock_qty, reorder_point_qty, target_stock_qty,
      planning_horizon_days, active, created_by, updated_by
    ) values (
      v_tenant, v_material, v_site, v_base_uom, v_supplier,
      nullif(btrim(p_doc ->> 'supplier_material_code'), ''),
      v_purchase_uom,
      v_conversion_factor,
      coalesce(nullif(p_doc ->> 'lead_time_days', '')::integer, 0),
      coalesce(nullif(p_doc ->> 'minimum_order_qty', '')::numeric, 0),
      coalesce(nullif(p_doc ->> 'order_multiple_qty', '')::numeric, 0),
      case
        when upper(nullif(btrim(p_doc ->> 'currency_code'), '')) = 'JPY'
          then trunc(nullif(p_doc ->> 'default_unit_price', '')::numeric)
        else nullif(p_doc ->> 'default_unit_price', '')::numeric
      end,
      upper(nullif(btrim(p_doc ->> 'currency_code'), '')),
      coalesce(nullif(p_doc ->> 'safety_stock_qty', '')::numeric, 0),
      coalesce(nullif(p_doc ->> 'reorder_point_qty', '')::numeric, 0),
      coalesce(nullif(p_doc ->> 'target_stock_qty', '')::numeric, 0),
      coalesce(nullif(p_doc ->> 'planning_horizon_days', '')::integer, 90),
      coalesce((p_doc ->> 'active')::boolean, true),
      v_actor, v_actor
    ) returning * into v_policy;
  else
    select * into v_policy
    from mes.proc_material_replenishment_policy policy
    where policy.tenant_id = v_tenant and policy.id = p_policy_id
    for update;
    if not found then raise exception 'EIP106: replenishment policy not found'; end if;
    if v_expected is null or v_policy.row_version <> v_expected then
      raise exception 'EIP409: replenishment policy row version changed';
    end if;

    update mes.proc_material_replenishment_policy policy
       set material_id = v_material,
           site_id = v_site,
           base_uom_id = v_base_uom,
           preferred_supplier_site_id = v_supplier,
           supplier_material_code = nullif(btrim(p_doc ->> 'supplier_material_code'), ''),
           purchase_uom_id = v_purchase_uom,
           base_qty_per_purchase_uom = v_conversion_factor,
           lead_time_days = coalesce(nullif(p_doc ->> 'lead_time_days', '')::integer, 0),
           minimum_order_qty = coalesce(nullif(p_doc ->> 'minimum_order_qty', '')::numeric, 0),
           order_multiple_qty = coalesce(nullif(p_doc ->> 'order_multiple_qty', '')::numeric, 0),
           default_unit_price = case
             when upper(nullif(btrim(p_doc ->> 'currency_code'), '')) = 'JPY'
               then trunc(nullif(p_doc ->> 'default_unit_price', '')::numeric)
             else nullif(p_doc ->> 'default_unit_price', '')::numeric
           end,
           currency_code = upper(nullif(btrim(p_doc ->> 'currency_code'), '')),
           safety_stock_qty = coalesce(nullif(p_doc ->> 'safety_stock_qty', '')::numeric, 0),
           reorder_point_qty = coalesce(nullif(p_doc ->> 'reorder_point_qty', '')::numeric, 0),
           target_stock_qty = coalesce(nullif(p_doc ->> 'target_stock_qty', '')::numeric, 0),
           planning_horizon_days = coalesce(nullif(p_doc ->> 'planning_horizon_days', '')::integer, 90),
           active = coalesce((p_doc ->> 'active')::boolean, true),
           updated_by = v_actor
     where policy.id = p_policy_id
     returning * into v_policy;
  end if;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'tenant_scope', 'tenant',
    'action', 'inventory.replenishment_policy.save',
    'action_group', 'inventory_planning', 'action_kind', 'update',
    'severity', 'info', 'source_name', 'public.replenishment_policy_save_command',
    'status', 'success', 'target_type', 'proc_material_replenishment_policy',
    'target_id', v_policy.id::text,
    'change_summary', jsonb_build_object('material_id', v_policy.material_id, 'site_id', v_policy.site_id)
  ));

  return to_jsonb(v_policy);
end;
$$;
comment on function public.replenishment_policy_save_command(uuid, jsonb) is '{"version":1}';

create or replace function public.batch_material_plan_save_command(
  p_batch_id uuid,
  p_doc jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, mes, audit_internal
as $$
declare
  v_tenant uuid;
  v_actor uuid := auth.uid();
  v_batch public.mes_batches%rowtype;
  v_expected_batch bigint;
  v_reason text;
  v_line jsonb;
  v_plan mes.batch_material_plan%rowtype;
  v_plan_id uuid;
  v_expected_plan bigint;
  v_material uuid;
  v_site uuid;
  v_step uuid;
  v_uom uuid;
  v_qty numeric;
  v_planned_use timestamptz;
  v_changed integer := 0;
  v_referenced boolean;
  v_result_rows jsonb;
begin
  if p_batch_id is null or p_doc is null or jsonb_typeof(p_doc) <> 'object'
     or jsonb_typeof(coalesce(p_doc -> 'lines', 'null'::jsonb)) <> 'array' then
    raise exception 'EIP201: batch_id and a plan document with lines are required';
  end if;

  v_tenant := public._assert_tenant();
  v_expected_batch := nullif(p_doc ->> 'expected_row_version', '')::bigint;
  v_reason := nullif(btrim(p_doc ->> 'reason'), '');
  if v_expected_batch is null or v_expected_batch < 1 then
    raise exception 'EIP202: expected_row_version is required';
  end if;

  select * into v_batch
  from public.mes_batches batch
  where batch.tenant_id = v_tenant and batch.id = p_batch_id
  for update;
  if not found then raise exception 'EIP203: batch not found'; end if;
  if v_batch.row_version <> v_expected_batch then
    raise exception 'EIP409: batch row version changed';
  end if;
  if v_batch.archived_at is not null or coalesce(v_batch.meta, '{}'::jsonb) ? 'batch_cancellation' then
    raise exception 'EIP204: archived or cancelled batch plans cannot be edited';
  end if;
  if v_batch.status <> 'planned' and v_reason is null then
    raise exception 'EIP205: a reason is required after batch planning';
  end if;

  perform 1
  from mes.batch_material_plan plan
  where plan.tenant_id = v_tenant and plan.batch_id = p_batch_id
  order by plan.id
  for update;

  -- Omitted active rows are deleted only when truly unreferenced; otherwise they are retired.
  for v_plan in
    select plan.*
    from mes.batch_material_plan plan
    where plan.tenant_id = v_tenant
      and plan.batch_id = p_batch_id
      and plan.is_active
      and not exists (
        select 1
        from jsonb_array_elements(p_doc -> 'lines') item
        where nullif(item ->> 'id', '')::uuid = plan.id
      )
    order by plan.id
  loop
    if exists (
      select 1 from mes.equipment_material_allocation allocation
      where allocation.tenant_id = v_tenant
        and allocation.target_material_plan_id = v_plan.id
        and allocation.status = 'active'
        and (allocation.expires_at is null or allocation.expires_at > now())
    ) then
      raise exception 'EIP206: active allocation blocks material-plan retirement';
    end if;

    v_referenced := exists (
      select 1 from mes.batch_material_actual actual
      where actual.tenant_id = v_tenant and actual.batch_material_plan_id = v_plan.id
    ) or exists (
      select 1 from mes.equipment_material_allocation allocation
      where allocation.tenant_id = v_tenant and allocation.target_material_plan_id = v_plan.id
    );

    if v_referenced then
      update mes.batch_material_plan plan
         set is_active = false,
             retired_at = now(),
             retired_by = v_actor,
             retirement_reason = coalesce(v_reason, 'Removed from batch material plan'),
             updated_by = v_actor
       where plan.id = v_plan.id;
    else
      delete from mes.batch_material_plan where id = v_plan.id;
    end if;
    v_changed := v_changed + 1;
  end loop;

  for v_line in
    select value from jsonb_array_elements(p_doc -> 'lines') line(value)
  loop
    if jsonb_typeof(v_line) <> 'object' then
      raise exception 'EIP207: each plan line must be a JSON object';
    end if;
    v_plan_id := nullif(v_line ->> 'id', '')::uuid;
    v_expected_plan := nullif(v_line ->> 'expected_row_version', '')::bigint;
    v_material := nullif(v_line ->> 'material_id', '')::uuid;
    v_site := nullif(v_line ->> 'demand_site_id', '')::uuid;
    v_step := nullif(v_line ->> 'batch_step_id', '')::uuid;
    v_uom := nullif(v_line ->> 'uom_id', '')::uuid;
    v_qty := nullif(v_line ->> 'planned_qty', '')::numeric;
    v_planned_use := nullif(v_line ->> 'planned_use_at', '')::timestamptz;

    if v_material is null or v_site is null or v_uom is null or v_qty is null
       or v_qty < 0 or v_planned_use is null then
      raise exception 'EIP208: material, demand site, UOM, non-negative quantity, and planned-use time are required';
    end if;
    if not exists (
      select 1 from mes.mst_material material
      join public.mst_uom requested_uom on requested_uom.id = v_uom
      join public.mst_uom base_uom on base_uom.id = material.base_uom_id
      where material.tenant_id = v_tenant
        and material.id = v_material
        and (requested_uom.scope = 'system' or (requested_uom.scope = 'tenant' and requested_uom.owner_id = v_tenant))
        and (
          requested_uom.id = base_uom.id
          or (
            requested_uom.dimension = base_uom.dimension
            and lower(coalesce(requested_uom.base_code, requested_uom.code)) = lower(coalesce(base_uom.base_code, base_uom.code))
            and requested_uom.base_factor > 0
            and base_uom.base_factor > 0
          )
        )
    ) then
      raise exception 'EIP209: material/UOM is missing or not convertible to its base UOM';
    end if;
    if not exists (
      select 1 from public.mst_sites site
      where site.tenant_id = v_tenant and site.id = v_site and site.active
    ) then
      raise exception 'EIP210: active demand site not found';
    end if;
    perform public._raw_material_assert_inventory_counting_site(v_tenant, v_site, 'EIP210');
    if v_step is not null and not exists (
      select 1 from mes.batch_step step
      where step.tenant_id = v_tenant and step.id = v_step and step.batch_id = p_batch_id
    ) then
      raise exception 'EIP211: batch step does not belong to the batch';
    end if;

    if v_plan_id is null then
      insert into mes.batch_material_plan (
        tenant_id, batch_id, batch_step_id, material_role, material_type_id,
        material_id, demand_site_id, planned_use_at, planned_qty, uom_id,
        requirement_json, snapshot_json, created_by, updated_by
      )
      select
        v_tenant, p_batch_id, v_step, nullif(btrim(v_line ->> 'material_role'), ''),
        material.material_type_id, v_material, v_site, v_planned_use, v_qty, v_uom,
        coalesce(v_line -> 'requirement_json', '{}'::jsonb),
        coalesce(v_line -> 'snapshot_json', '{}'::jsonb)
          || jsonb_build_object('source', 'batch_material_plan_save_command'),
        v_actor, v_actor
      from mes.mst_material material
      where material.tenant_id = v_tenant and material.id = v_material;
      v_changed := v_changed + 1;
    else
      select * into v_plan
      from mes.batch_material_plan plan
      where plan.tenant_id = v_tenant and plan.id = v_plan_id and plan.batch_id = p_batch_id
      for update;
      if not found or not v_plan.is_active then raise exception 'EIP212: active material plan not found'; end if;
      if v_expected_plan is null or v_plan.row_version <> v_expected_plan then
        raise exception 'EIP409: material plan row version changed';
      end if;
      if exists (
        select 1 from mes.batch_material_actual actual
        where actual.tenant_id = v_tenant
          and actual.batch_material_plan_id = v_plan.id
      ) and (
        v_plan.batch_step_id is distinct from v_step
        or v_plan.material_id is distinct from v_material
        or v_plan.uom_id is distinct from v_uom
      ) then
        raise exception 'EIP214: linked actuals block material-plan identity changes';
      end if;
      if exists (
        select 1 from mes.equipment_material_allocation allocation
        where allocation.tenant_id = v_tenant
          and allocation.target_material_plan_id = v_plan.id
          and allocation.status = 'active'
          and (allocation.expires_at is null or allocation.expires_at > now())
      ) and (
        v_plan.material_id is distinct from v_material
        or v_plan.demand_site_id is distinct from v_site
        or v_plan.uom_id is distinct from v_uom
        or v_plan.planned_qty is distinct from v_qty
      ) then
        raise exception 'EIP206: active allocation blocks material-plan changes';
      end if;
      if v_qty < coalesce((
        select sum(movement_line.qty)
        from mes.batch_material_actual actual
        join public.inv_movement_lines movement_line
          on movement_line.tenant_id = actual.tenant_id
         and movement_line.meta ->> 'batch_material_actual_id' = actual.id::text
         and movement_line.uom_id = v_plan.uom_id
        join public.inv_movements movement
          on movement.tenant_id = movement_line.tenant_id
         and movement.id = movement_line.movement_id
         and movement.status = 'posted'
         and movement.doc_type = 'production_issue'
        where actual.tenant_id = v_tenant
          and actual.batch_material_plan_id = v_plan.id
      ), 0) then
        raise exception 'EIP213: planned quantity cannot be below posted linked consumption';
      end if;

      update mes.batch_material_plan plan
         set batch_step_id = v_step,
             material_role = nullif(btrim(v_line ->> 'material_role'), ''),
             material_type_id = material.material_type_id,
             material_id = v_material,
             demand_site_id = v_site,
             planned_use_at = v_planned_use,
             planned_qty = v_qty,
             uom_id = v_uom,
             requirement_json = coalesce(v_line -> 'requirement_json', plan.requirement_json),
             updated_by = v_actor
        from mes.mst_material material
       where plan.id = v_plan.id
         and material.tenant_id = v_tenant
         and material.id = v_material;
      v_changed := v_changed + 1;
    end if;
  end loop;

  if v_changed > 0 then
    update public.mes_batches batch
       set meta = coalesce(batch.meta, '{}'::jsonb)
         || jsonb_build_object('material_plan_updated_at', now(), 'material_plan_updated_by', v_actor)
     where batch.tenant_id = v_tenant and batch.id = p_batch_id
     returning * into v_batch;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', plan.id,
    'row_version', plan.row_version,
    'material_id', plan.material_id,
    'demand_site_id', plan.demand_site_id,
    'planned_use_at', plan.planned_use_at,
    'planned_qty', plan.planned_qty::text,
    'uom_id', plan.uom_id,
    'is_active', plan.is_active
  ) order by plan.created_at, plan.id), '[]'::jsonb)
  into v_result_rows
  from mes.batch_material_plan plan
  where plan.tenant_id = v_tenant and plan.batch_id = p_batch_id;

  perform audit_internal.record_business_event(jsonb_build_object(
    'tenant_id', v_tenant, 'tenant_scope', 'tenant',
    'action', 'batch.material_plan.save', 'action_group', 'batch',
    'action_kind', 'update', 'severity', 'info',
    'source_name', 'public.batch_material_plan_save_command', 'status', 'success',
    'target_type', 'mes_batch', 'target_id', p_batch_id::text,
    'change_summary', jsonb_build_object('changed_row_count', v_changed, 'reason', v_reason)
  ));

  return jsonb_build_object(
    'batch_id', p_batch_id,
    'batch_row_version', v_batch.row_version,
    'changed_row_count', v_changed,
    'lines', v_result_rows
  );
end;
$$;
comment on function public.batch_material_plan_save_command(uuid, jsonb) is '{"version":1}';

create or replace function public.batch_archive_or_delete_v2(
  p_batch_id uuid,
  p_reason text,
  p_expected_row_version bigint
)
returns jsonb
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_current bigint;
  v_result jsonb;
begin
  if p_batch_id is null or p_expected_row_version is null or p_expected_row_version < 1 then
    raise exception 'BAD101: batch_id and positive expected row version are required';
  end if;
  v_tenant := public._assert_tenant();
  select row_version into v_current
  from public.mes_batches
  where tenant_id = v_tenant and id = p_batch_id
  for update;
  if not found then raise exception 'BAD002: batch not found'; end if;
  if v_current <> p_expected_row_version then
    return jsonb_build_object('action', 'conflict', 'reason', 'batch_row_version_changed', 'current_row_version', v_current);
  end if;
  if exists (
    select 1 from mes.equipment_material_allocation allocation
    where allocation.tenant_id = v_tenant
      and allocation.target_batch_id = p_batch_id
  ) then
    raise exception 'BAD005: allocation-bearing batches must use controlled cancellation';
  end if;
  v_result := public.batch_archive_or_delete(p_batch_id, p_reason);
  return v_result || jsonb_build_object('matched_row_version', v_current);
end;
$$;
comment on function public.batch_archive_or_delete_v2(uuid, text, bigint) is '{"version":1}';

create or replace function public.batch_delete_rollback_preview_v2(
  p_batch_id uuid
)
returns jsonb
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_version bigint;
begin
  v_tenant := public._assert_tenant_admin();
  select row_version into v_version
  from public.mes_batches
  where tenant_id = v_tenant and id = p_batch_id
  for update;
  if not found then raise exception 'BAD002: batch not found'; end if;
  return public._batch_delete_rollback_plan(p_batch_id)
    || jsonb_build_object('batch_row_version', v_version);
end;
$$;
comment on function public.batch_delete_rollback_preview_v2(uuid) is '{"version":1}';

create or replace function public.batch_delete_rollback_execute_v2(
  p_batch_id uuid,
  p_reason text,
  p_expected_plan_hash text,
  p_expected_row_version bigint
)
returns jsonb
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_current bigint;
  v_result jsonb;
  v_final bigint;
begin
  if p_expected_row_version is null or p_expected_row_version < 1 then
    raise exception 'BAD101: positive expected row version is required';
  end if;
  v_tenant := public._assert_tenant_admin();
  select row_version into v_current
  from public.mes_batches
  where tenant_id = v_tenant and id = p_batch_id
  for update;
  if not found then raise exception 'BAD002: batch not found'; end if;
  if v_current <> p_expected_row_version then
    return jsonb_build_object('action', 'conflict', 'reason', 'batch_row_version_changed', 'current_row_version', v_current);
  end if;

  v_result := public.batch_delete_rollback_execute(p_batch_id, p_reason, p_expected_plan_hash);
  select row_version into v_final
  from public.mes_batches
  where tenant_id = v_tenant and id = p_batch_id;
  return v_result || jsonb_build_object(
    'matched_row_version', v_current,
    'batch_row_version', v_final
  );
end;
$$;
comment on function public.batch_delete_rollback_execute_v2(uuid, text, text, bigint) is '{"version":1}';

revoke all on function public.raw_material_supply_projection_get(jsonb) from public, anon;
revoke all on function public.raw_material_supply_timeline_get(uuid, jsonb) from public, anon;
revoke all on function public.replenishment_policy_save_command(uuid, jsonb) from public, anon;
revoke all on function public.batch_material_plan_save_command(uuid, jsonb) from public, anon;
revoke all on function public.batch_archive_or_delete_v2(uuid, text, bigint) from public, anon;
revoke all on function public.batch_delete_rollback_preview_v2(uuid) from public, anon;
revoke all on function public.batch_delete_rollback_execute_v2(uuid, text, text, bigint) from public, anon;

grant execute on function public.raw_material_supply_projection_get(jsonb) to authenticated, service_role;
grant execute on function public.raw_material_supply_timeline_get(uuid, jsonb) to authenticated, service_role;
grant execute on function public.replenishment_policy_save_command(uuid, jsonb) to authenticated, service_role;
grant execute on function public.batch_material_plan_save_command(uuid, jsonb) to authenticated, service_role;
grant execute on function public.batch_archive_or_delete_v2(uuid, text, bigint) to authenticated, service_role;
grant execute on function public.batch_delete_rollback_preview_v2(uuid) to authenticated, service_role;
grant execute on function public.batch_delete_rollback_execute_v2(uuid, text, text, bigint) to authenticated, service_role;
