-- Shared inventory/stocktake serialization and batch-step completion guards.
-- The low sequence number makes these helpers available to transactional commands.

create or replace function public._inventory_stocktake_lock_sites_shared(
  p_tenant uuid,
  p_site_ids uuid[]
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_site_id uuid;
begin
  if p_tenant is null then
    raise exception 'IST001: tenant is required for stocktake lock';
  end if;
  for v_site_id in
    select distinct site_id
    from unnest(coalesce(p_site_ids, '{}'::uuid[])) site_id
    where site_id is not null
    order by site_id
  loop
    perform pg_advisory_xact_lock_shared(
      hashtextextended(p_tenant::text || ':inventory-site:' || v_site_id::text, 0)
    );
  end loop;
end;
$$;
comment on function public._inventory_stocktake_lock_sites_shared(uuid, uuid[]) is '{"version":1}';

create or replace function public._inventory_stocktake_lock_site_exclusive(
  p_tenant uuid,
  p_site_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if p_tenant is null or p_site_id is null then
    raise exception 'IST002: tenant and site are required for exclusive stocktake lock';
  end if;
  perform pg_advisory_xact_lock(
    hashtextextended(p_tenant::text || ':inventory-site:' || p_site_id::text, 0)
  );
end;
$$;
comment on function public._inventory_stocktake_lock_site_exclusive(uuid, uuid) is '{"version":1}';

create or replace function public._inventory_stocktake_internal_bypass(
  p_tenant uuid,
  p_site_id uuid
)
returns boolean
language sql
security definer
stable
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.inv_stocktake stocktake
    where stocktake.tenant_id = p_tenant
      and stocktake.site_id = p_site_id
      and stocktake.status = 'posting'
      and stocktake.id::text = nullif(current_setting('app.stocktake_post_id', true), '')
  );
$$;
comment on function public._inventory_stocktake_internal_bypass(uuid, uuid) is '{"version":1}';

create or replace function public._inventory_assert_no_active_stocktake(
  p_tenant uuid,
  p_site_ids uuid[],
  p_error_code text default 'IST409'
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_stocktake record;
begin
  select stocktake.id, stocktake.stocktake_no, stocktake.site_id
    into v_stocktake
  from public.inv_stocktake stocktake
  where stocktake.tenant_id = p_tenant
    and stocktake.site_id = any(coalesce(p_site_ids, '{}'::uuid[]))
    and stocktake.status in ('counting', 'review', 'posting')
    and not public._inventory_stocktake_internal_bypass(p_tenant, stocktake.site_id)
  order by stocktake.site_id
  limit 1;

  if found then
    raise exception '%: site inventory is frozen by stocktake % (%)',
      coalesce(nullif(p_error_code, ''), 'IST409'),
      v_stocktake.stocktake_no,
      v_stocktake.id;
  end if;
end;
$$;
comment on function public._inventory_assert_no_active_stocktake(uuid, uuid[], text) is '{"version":1}';

create or replace function public._batch_step_material_consumption_assert_complete(
  p_tenant uuid,
  p_batch_step_id uuid,
  p_target_status text
)
returns void
language plpgsql
security definer
set search_path = public, mes, pg_temp
as $$
begin
  if p_target_status not in ('completed', 'skipped', 'cancelled') then
    return;
  end if;

  if exists (
    select 1
    from mes.batch_material_actual actual
    where actual.tenant_id = p_tenant
      and actual.batch_step_id = p_batch_step_id
      and (
        actual.consumption_outcome is null
        or (
          actual.actual_qty > 0
          and not (
            coalesce((
              select round(sum(line.qty), 6)
              from public.inv_movement_lines line
              where line.tenant_id = actual.tenant_id
                and line.movement_id = actual.inventory_issue_movement_id
                and line.meta ->> 'batch_material_actual_id' = actual.id::text
            ), 0) = round(actual.actual_qty, 6)
            and (
              (
                actual.inventory_reversal_movement_id is null
                and exists (
                  select 1
                  from public.inv_movements issue
                  where issue.tenant_id = p_tenant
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
                   and reversal.doc_type = 'adjustment'
                   and reversal.status = 'posted'
                  where issue.tenant_id = p_tenant
                    and issue.id = actual.inventory_issue_movement_id
                    and issue.doc_type = 'production_issue'
                    and issue.status = 'void'
                )
              )
            )
          )
        )
      )
  ) then
    raise exception 'BMC014: unresolved or unposted material actual blocks terminal step status';
  end if;

  if p_target_status = 'completed' and exists (
    select 1
    from mes.batch_material_plan plan
    where plan.tenant_id = p_tenant
      and plan.batch_step_id = p_batch_step_id
      and coalesce(plan.is_active, true)
      and not exists (
        select 1
        from mes.batch_material_actual actual
        where actual.tenant_id = p_tenant
          and actual.batch_step_id = p_batch_step_id
          and actual.batch_material_plan_id = plan.id
          and actual.material_id = plan.material_id
          and actual.uom_id = plan.uom_id
          and (
            (
              actual.actual_qty > 0
              and actual.inventory_issue_movement_id is not null
              and actual.inventory_reversal_movement_id is null
              and exists (
                select 1
                from public.inv_movements issue
                where issue.tenant_id = p_tenant
                  and issue.id = actual.inventory_issue_movement_id
                  and issue.status = 'posted'
              )
              and coalesce((
                select round(sum(line.qty), 6)
                from public.inv_movement_lines line
                where line.tenant_id = actual.tenant_id
                  and line.movement_id = actual.inventory_issue_movement_id
                  and line.meta ->> 'batch_material_actual_id' = actual.id::text
              ), 0) = round(actual.actual_qty, 6)
            )
            or (
              actual.actual_qty = 0
              and actual.consumption_outcome = 'no_use'
              and nullif(btrim(coalesce(actual.no_use_reason, '')), '') is not null
            )
          )
      )
  ) then
    raise exception 'BMC015: every active material plan requires posted use or a reasoned no-use outcome';
  end if;
end;
$$;
comment on function public._batch_step_material_consumption_assert_complete(uuid, uuid, text) is '{"version":3}';

revoke all on function public._inventory_stocktake_lock_sites_shared(uuid, uuid[]) from public, anon, authenticated;
revoke all on function public._inventory_stocktake_lock_site_exclusive(uuid, uuid) from public, anon, authenticated;
revoke all on function public._inventory_stocktake_internal_bypass(uuid, uuid) from public, anon, authenticated;
revoke all on function public._inventory_assert_no_active_stocktake(uuid, uuid[], text) from public, anon, authenticated;
revoke all on function public._batch_step_material_consumption_assert_complete(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public._inventory_stocktake_lock_sites_shared(uuid, uuid[]) to service_role;
grant execute on function public._inventory_stocktake_lock_site_exclusive(uuid, uuid) to service_role;
grant execute on function public._inventory_stocktake_internal_bypass(uuid, uuid) to service_role;
grant execute on function public._inventory_assert_no_active_stocktake(uuid, uuid[], text) to service_role;
grant execute on function public._batch_step_material_consumption_assert_complete(uuid, uuid, text) to service_role;
