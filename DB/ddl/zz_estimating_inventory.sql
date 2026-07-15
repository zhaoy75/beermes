-- Estimating inventory and procurement foundation.
-- This migration is additive and intentionally keeps procurement in the mes schema.

create extension if not exists pgcrypto;
create schema if not exists mes;

do $$
begin
  create type mes.proc_purchase_order_status as enum (
    'draft',
    'submitted',
    'confirmed',
    'partially_received',
    'received',
    'cancelled'
  );
exception when duplicate_object then null;
end $$;

do $$
begin
  create type mes.proc_purchase_order_line_status as enum (
    'open',
    'partially_received',
    'received',
    'cancelled'
  );
exception when duplicate_object then null;
end $$;

-- Batch-wide optimistic concurrency protects plans against concurrent date/site/status edits.
alter table public.mes_batches
  add column if not exists row_version bigint not null default 1;

update public.mes_batches
   set row_version = 1
 where row_version is null or row_version < 1;

alter table public.mes_batches
  drop constraint if exists mes_batches_row_version_ck,
  add constraint mes_batches_row_version_ck check (row_version > 0);

create or replace function public.trg_mes_batch_increment_row_version()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  new.row_version := old.row_version + 1;
  return new;
end;
$$;

drop trigger if exists trg_mes_batch_increment_row_version on public.mes_batches;
create trigger trg_mes_batch_increment_row_version
before update on public.mes_batches
for each row execute function public.trg_mes_batch_increment_row_version();

comment on column public.mes_batches.row_version is
  'Trigger-maintained optimistic concurrency token for batch-sensitive commands.';

-- Typed plan fields replace JSON-only identity for new writes while retaining legacy rows.
alter table mes.batch_material_plan
  add column if not exists material_id uuid null,
  add column if not exists demand_site_id uuid null,
  add column if not exists planned_use_at timestamptz null,
  add column if not exists is_active boolean not null default true,
  add column if not exists retired_at timestamptz null,
  add column if not exists retired_by uuid null,
  add column if not exists retirement_reason text null,
  add column if not exists row_version bigint not null default 1,
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists updated_by uuid null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'batch_material_plan_material_id_fkey'
      and conrelid = 'mes.batch_material_plan'::regclass
  ) then
    alter table mes.batch_material_plan
      add constraint batch_material_plan_material_id_fkey
      foreign key (material_id) references mes.mst_material(id) on delete restrict
      not valid;
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'batch_material_plan_demand_site_id_fkey'
      and conrelid = 'mes.batch_material_plan'::regclass
  ) then
    alter table mes.batch_material_plan
      add constraint batch_material_plan_demand_site_id_fkey
      foreign key (demand_site_id) references public.mst_sites(id) on delete restrict
      not valid;
  end if;
end $$;

update mes.batch_material_plan plan
   set material_id = material.id
  from mes.mst_material material
 where plan.material_id is null
   and material.tenant_id = plan.tenant_id
   and material.id::text = nullif(plan.requirement_json ->> 'material_id', '');

update mes.batch_material_plan plan
   set demand_site_id = batch.manufacturing_site_id
  from public.mes_batches batch
 where plan.demand_site_id is null
   and batch.tenant_id = plan.tenant_id
   and batch.id = plan.batch_id
   and batch.manufacturing_site_id is not null;

update mes.batch_material_plan plan
   set planned_use_at = coalesce(batch.planned_start, batch.planned_end)
  from public.mes_batches batch
 where plan.planned_use_at is null
   and batch.tenant_id = plan.tenant_id
   and batch.id = plan.batch_id;

update mes.batch_material_plan
   set row_version = 1
 where row_version is null or row_version < 1;

alter table mes.batch_material_plan
  drop constraint if exists batch_material_plan_row_version_ck,
  add constraint batch_material_plan_row_version_ck check (row_version > 0),
  drop constraint if exists batch_material_plan_lifecycle_ck,
  add constraint batch_material_plan_lifecycle_ck check (
    (
      is_active
      and retired_at is null
      and retired_by is null
      and retirement_reason is null
    )
    or
    (
      not is_active
      and retired_at is not null
      and retired_by is not null
      and nullif(btrim(retirement_reason), '') is not null
    )
  );

create or replace function mes.trg_batch_material_plan_compatibility()
returns trigger
language plpgsql
set search_path = pg_catalog, public, mes
as $$
declare
  v_json_material_id uuid;
begin
  if new.material_id is null
     and nullif(new.requirement_json ->> 'material_id', '') is not null then
    begin
      v_json_material_id := (new.requirement_json ->> 'material_id')::uuid;
    exception when invalid_text_representation then
      v_json_material_id := null;
    end;

    if v_json_material_id is not null
       and exists (
         select 1 from mes.mst_material material
         where material.tenant_id = new.tenant_id
           and material.id = v_json_material_id
       ) then
      new.material_id := v_json_material_id;
    end if;
  end if;

  if new.demand_site_id is null or new.planned_use_at is null then
    select
      coalesce(new.demand_site_id, batch.manufacturing_site_id),
      coalesce(new.planned_use_at, batch.planned_start, batch.planned_end)
    into new.demand_site_id, new.planned_use_at
    from public.mes_batches batch
    where batch.tenant_id = new.tenant_id
      and batch.id = new.batch_id;
  end if;

  return new;
end;
$$;

create or replace function mes.trg_batch_material_plan_increment_row_version()
returns trigger
language plpgsql
set search_path = pg_catalog, mes
as $$
begin
  new.row_version := old.row_version + 1;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_batch_material_plan_compatibility on mes.batch_material_plan;
create trigger trg_batch_material_plan_compatibility
before insert or update on mes.batch_material_plan
for each row execute function mes.trg_batch_material_plan_compatibility();

drop trigger if exists trg_batch_material_plan_increment_row_version on mes.batch_material_plan;
create trigger trg_batch_material_plan_increment_row_version
before update on mes.batch_material_plan
for each row execute function mes.trg_batch_material_plan_increment_row_version();

create index if not exists idx_batch_material_plan_projection
  on mes.batch_material_plan (
    tenant_id, material_id, demand_site_id, planned_use_at, is_active
  );

-- Actual consumption is either linked to a plan or explicitly classified as unplanned.
alter table mes.batch_material_actual
  add column if not exists batch_material_plan_id uuid null,
  add column if not exists unplanned_reason text null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'batch_material_actual_plan_id_fkey'
      and conrelid = 'mes.batch_material_actual'::regclass
  ) then
    alter table mes.batch_material_actual
      add constraint batch_material_actual_plan_id_fkey
      foreign key (batch_material_plan_id)
      references mes.batch_material_plan(id) on delete restrict
      not valid;
  end if;
end $$;

-- Recover durable plan links from validated legacy evidence before classifying
-- genuinely unresolved rows as unplanned. A replay can encounter the immutable
-- inventory-claim triggers from an earlier deployment, so keep those triggers
-- absent only for this locked migration statement and restore exactly the ones
-- that existed on entry. Any exception rolls the trigger DDL and data changes
-- back together.
do $$
declare
  v_guard_trigger_exists boolean;
  v_deferred_trigger_exists boolean;
begin
  lock table mes.batch_material_actual in access exclusive mode;

  select exists (
    select 1 from pg_trigger
    where tgrelid = 'mes.batch_material_actual'::regclass
      and tgname = 'trg_batch_material_actual_inventory_claim'
      and not tgisinternal
  ) into v_guard_trigger_exists;
  select exists (
    select 1 from pg_trigger
    where tgrelid = 'mes.batch_material_actual'::regclass
      and tgname = 'trg_batch_material_actual_claim_deferred'
      and not tgisinternal
  ) into v_deferred_trigger_exists;

  if v_guard_trigger_exists then
    execute 'drop trigger trg_batch_material_actual_inventory_claim on mes.batch_material_actual';
  end if;
  if v_deferred_trigger_exists then
    execute 'drop trigger trg_batch_material_actual_claim_deferred on mes.batch_material_actual';
  end if;

  with snapshot_candidates as (
    select actual.id as actual_id, (array_agg(plan.id order by plan.id))[1] as plan_id
    from mes.batch_material_actual actual
    join mes.batch_material_plan plan
      on plan.tenant_id = actual.tenant_id
     and plan.batch_id = actual.batch_id
     and plan.id::text = coalesce(
       nullif(actual.snapshot_json ->> 'plan_id', ''),
       nullif(actual.snapshot_json ->> 'planned_plan_id', '')
     )
     and (actual.batch_step_id is null or plan.batch_step_id is null or plan.batch_step_id = actual.batch_step_id)
     and (actual.material_id is null or plan.material_id is null or plan.material_id = actual.material_id)
     and plan.uom_id = actual.uom_id
    where actual.batch_material_plan_id is null
      and coalesce(
        nullif(actual.snapshot_json ->> 'plan_id', ''),
        nullif(actual.snapshot_json ->> 'planned_plan_id', '')
      ) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    group by actual.id
    having count(distinct plan.id) = 1
  )
  update mes.batch_material_actual actual
     set batch_material_plan_id = candidate.plan_id,
         unplanned_reason = null,
         snapshot_json = coalesce(actual.snapshot_json, '{}'::jsonb)
           || jsonb_build_object(
             'plan_id', candidate.plan_id,
             'consumption_class', 'planned',
             'migration', 'estimating_inventory_v2_snapshot_backfill'
           )
    from snapshot_candidates candidate
   where actual.id = candidate.actual_id;

  -- Backflush movement lines contain both the material-actual identity and the
  -- target material-plan identity. Use them only when they resolve unambiguously.
  with movement_candidates as (
    select actual.id as actual_id, (array_agg(plan.id order by plan.id))[1] as plan_id
    from mes.batch_material_actual actual
    join public.inv_movement_lines movement_line
      on movement_line.tenant_id = actual.tenant_id
     and movement_line.meta ->> 'batch_material_actual_id' = actual.id::text
    join mes.batch_material_plan plan
      on plan.tenant_id = actual.tenant_id
     and plan.batch_id = actual.batch_id
     and plan.id::text = movement_line.meta ->> 'target_material_plan_id'
     and (actual.batch_step_id is null or plan.batch_step_id is null or plan.batch_step_id = actual.batch_step_id)
     and (actual.material_id is null or plan.material_id is null or plan.material_id = actual.material_id)
     and plan.uom_id = actual.uom_id
    where actual.batch_material_plan_id is null
    group by actual.id
    having count(distinct plan.id) = 1
  )
  update mes.batch_material_actual actual
     set batch_material_plan_id = candidate.plan_id,
         unplanned_reason = null,
         snapshot_json = coalesce(actual.snapshot_json, '{}'::jsonb)
           || jsonb_build_object(
             'plan_id', candidate.plan_id,
             'consumption_class', 'planned',
             'migration', 'estimating_inventory_v2_movement_backfill'
           )
    from movement_candidates candidate
   where actual.id = candidate.actual_id;

  update mes.batch_material_actual
     set unplanned_reason = 'Legacy consumption migrated without an unambiguous durable plan link',
         snapshot_json = coalesce(snapshot_json, '{}'::jsonb)
           || jsonb_build_object('consumption_class', 'unplanned', 'migration', 'estimating_inventory_v2_unresolved')
   where batch_material_plan_id is null
     and nullif(btrim(coalesce(unplanned_reason, '')), '') is null;

  if v_guard_trigger_exists then
    execute 'create trigger trg_batch_material_actual_inventory_claim
      before insert or update or delete on mes.batch_material_actual
      for each row execute function mes.trg_batch_material_actual_inventory_claim()';
  end if;
  if v_deferred_trigger_exists then
    execute 'create constraint trigger trg_batch_material_actual_claim_deferred
      after insert or update on mes.batch_material_actual
      deferrable initially deferred
      for each row execute function mes.trg_batch_material_actual_claim_deferred()';
  end if;
end $$;

alter table mes.batch_material_actual
  validate constraint batch_material_actual_plan_id_fkey;

do $$
declare
  v_linked bigint;
  v_unplanned bigint;
  v_snapshot_backfilled bigint;
  v_movement_backfilled bigint;
  v_unresolved bigint;
begin
  select count(*) filter (where batch_material_plan_id is not null),
         count(*) filter (where batch_material_plan_id is null),
         count(*) filter (where snapshot_json ->> 'migration' = 'estimating_inventory_v2_snapshot_backfill'),
         count(*) filter (where snapshot_json ->> 'migration' = 'estimating_inventory_v2_movement_backfill'),
         count(*) filter (where snapshot_json ->> 'migration' = 'estimating_inventory_v2_unresolved')
    into v_linked, v_unplanned, v_snapshot_backfilled, v_movement_backfilled, v_unresolved
  from mes.batch_material_actual;
  raise notice 'estimating_inventory actual migration: linked=%, explicitly_unplanned=%, snapshot_backfilled=%, movement_backfilled=%, unresolved_or_ambiguous=%',
    v_linked, v_unplanned, v_snapshot_backfilled, v_movement_backfilled, v_unresolved;
end;
$$;

alter table mes.batch_material_actual
  drop constraint if exists batch_material_actual_plan_classification_ck,
  add constraint batch_material_actual_plan_classification_ck check (
    (
      batch_material_plan_id is not null
      and nullif(btrim(coalesce(unplanned_reason, '')), '') is null
    )
    or
    (
      batch_material_plan_id is null
      and nullif(btrim(coalesce(unplanned_reason, '')), '') is not null
    )
  );

create or replace function mes.trg_batch_material_actual_assert_plan()
returns trigger
language plpgsql
set search_path = pg_catalog, mes
as $$
begin
  if new.batch_material_plan_id is not null and not exists (
    select 1
    from mes.batch_material_plan plan
    where plan.id = new.batch_material_plan_id
      and plan.tenant_id = new.tenant_id
      and plan.batch_id = new.batch_id
      and (new.batch_step_id is null or plan.batch_step_id is null or plan.batch_step_id = new.batch_step_id)
      and (new.material_id is null or plan.material_id is null or plan.material_id = new.material_id)
      and plan.uom_id = new.uom_id
  ) then
    raise exception 'EIP031: material actual plan does not match tenant, batch, step, material, or UOM';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batch_material_actual_assert_plan on mes.batch_material_actual;
create trigger trg_batch_material_actual_assert_plan
before insert or update on mes.batch_material_actual
for each row execute function mes.trg_batch_material_actual_assert_plan();

create or replace function mes.trg_batch_material_actual_guard_posted()
returns trigger
language plpgsql
set search_path = pg_catalog, public, mes
as $$
declare
  v_actual_id uuid := case when tg_op = 'DELETE' then old.id else new.id end;
  v_tenant uuid := case when tg_op = 'DELETE' then old.tenant_id else new.tenant_id end;
  v_has_posted_issue boolean;
begin
  select exists (
    select 1
    from public.inv_movement_lines movement_line
    join public.inv_movements movement
      on movement.tenant_id = movement_line.tenant_id
     and movement.id = movement_line.movement_id
     and movement.status = 'posted'
     and movement.doc_type = 'production_issue'
    where movement_line.tenant_id = v_tenant
      and movement_line.meta ->> 'batch_material_actual_id' = v_actual_id::text
  ) into v_has_posted_issue;

  if not v_has_posted_issue then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'DELETE' then
    raise exception 'EIP035: posted material actual rows cannot be deleted';
  end if;
  if new.batch_id is distinct from old.batch_id
     or new.batch_step_id is distinct from old.batch_step_id
     or new.material_id is distinct from old.material_id
     or new.lot_id is distinct from old.lot_id
     or new.actual_qty is distinct from old.actual_qty
     or new.uom_id is distinct from old.uom_id
     or new.consumed_at is distinct from old.consumed_at
     or new.batch_material_plan_id is distinct from old.batch_material_plan_id then
    raise exception 'EIP036: posted material actual inventory identity and plan link are immutable';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batch_material_actual_guard_posted on mes.batch_material_actual;
create trigger trg_batch_material_actual_guard_posted
before update or delete on mes.batch_material_actual
for each row execute function mes.trg_batch_material_actual_guard_posted();

create or replace function mes.trg_batch_material_plan_guard_references()
returns trigger
language plpgsql
set search_path = pg_catalog, public, mes
as $$
declare
  v_posted_consumed numeric;
begin
  if not old.is_active and new.is_active then
    raise exception 'EIP033: retired material plans cannot be reactivated';
  end if;

  if exists (
    select 1
    from mes.batch_material_actual actual
    where actual.tenant_id = old.tenant_id
      and actual.batch_material_plan_id = old.id
  ) and (
    new.batch_step_id is distinct from old.batch_step_id
    or new.material_id is distinct from old.material_id
    or new.uom_id is distinct from old.uom_id
  ) then
    raise exception 'EIP032: actual-linked material plan identity and UOM are immutable';
  end if;

  select coalesce(sum(movement_line.qty), 0)
    into v_posted_consumed
  from mes.batch_material_actual actual
  join public.inv_movement_lines movement_line
    on movement_line.tenant_id = actual.tenant_id
   and movement_line.meta ->> 'batch_material_actual_id' = actual.id::text
   and movement_line.uom_id = old.uom_id
  join public.inv_movements movement
    on movement.tenant_id = movement_line.tenant_id
   and movement.id = movement_line.movement_id
   and movement.status = 'posted'
   and movement.doc_type = 'production_issue'
  where actual.tenant_id = old.tenant_id
    and actual.batch_material_plan_id = old.id;

  if new.planned_qty < v_posted_consumed then
    raise exception 'EIP034: planned quantity cannot be below posted linked consumption';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_batch_material_plan_guard_references on mes.batch_material_plan;
create trigger trg_batch_material_plan_guard_references
before update on mes.batch_material_plan
for each row execute function mes.trg_batch_material_plan_guard_references();

create index if not exists idx_batch_material_actual_plan
  on mes.batch_material_actual (tenant_id, batch_material_plan_id)
  where batch_material_plan_id is not null;

-- Exactly three procurement business tables.
create table if not exists mes.proc_material_replenishment_policy (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  material_id uuid not null references mes.mst_material(id) on delete restrict,
  site_id uuid null references public.mst_sites(id) on delete restrict,
  base_uom_id uuid not null references public.mst_uom(id) on delete restrict,
  preferred_supplier_site_id uuid null references public.mst_sites(id) on delete restrict,
  supplier_material_code text null,
  purchase_uom_id uuid null references public.mst_uom(id) on delete restrict,
  base_qty_per_purchase_uom numeric null,
  lead_time_days integer not null default 0,
  minimum_order_qty numeric not null default 0,
  order_multiple_qty numeric not null default 0,
  default_unit_price numeric null,
  currency_code text null,
  safety_stock_qty numeric not null default 0,
  reorder_point_qty numeric not null default 0,
  target_stock_qty numeric not null default 0,
  planning_horizon_days integer not null default 90,
  active boolean not null default true,
  row_version bigint not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,
  constraint proc_replenishment_policy_safety_ck check (safety_stock_qty >= 0),
  constraint proc_replenishment_policy_reorder_ck check (reorder_point_qty >= 0),
  constraint proc_replenishment_policy_target_ck check (target_stock_qty >= safety_stock_qty),
  constraint proc_replenishment_policy_horizon_ck check (planning_horizon_days between 1 and 730),
  constraint proc_replenishment_policy_lead_ck check (lead_time_days >= 0),
  constraint proc_replenishment_policy_minimum_ck check (minimum_order_qty >= 0),
  constraint proc_replenishment_policy_multiple_ck check (order_multiple_qty >= 0),
  constraint proc_replenishment_policy_conversion_ck check (
    base_qty_per_purchase_uom is null or base_qty_per_purchase_uom > 0
  ),
  constraint proc_replenishment_policy_price_ck check (
    default_unit_price is null or default_unit_price >= 0
  ),
  constraint proc_replenishment_policy_purchase_pair_ck check (
    (purchase_uom_id is null) = (base_qty_per_purchase_uom is null)
  ),
  constraint proc_replenishment_policy_price_pair_ck check (
    (default_unit_price is null) = (currency_code is null)
  ),
  constraint proc_replenishment_policy_row_version_ck check (row_version > 0)
);

create unique index if not exists ux_proc_replenishment_policy_tenant_material_default
  on mes.proc_material_replenishment_policy (tenant_id, material_id)
  where site_id is null and active;

create unique index if not exists ux_proc_replenishment_policy_tenant_material_site
  on mes.proc_material_replenishment_policy (tenant_id, material_id, site_id)
  where site_id is not null and active;

create table if not exists mes.proc_purchase_order (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  order_no text not null,
  supplier_site_id uuid not null references public.mst_sites(id) on delete restrict,
  status mes.proc_purchase_order_status not null default 'draft',
  currency_code text not null,
  ordered_on date null,
  submitted_at timestamptz null,
  submitted_by uuid null,
  confirmed_at timestamptz null,
  confirmed_by uuid null,
  cancelled_at timestamptz null,
  cancelled_by uuid null,
  cancellation_reason text null,
  closed_at timestamptz null,
  closed_by uuid null,
  closure_reason text null,
  supplier_snapshot_json jsonb not null default '{}'::jsonb,
  note text null,
  row_version bigint not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,
  constraint proc_purchase_order_tenant_order_no_uq unique (tenant_id, order_no),
  constraint proc_purchase_order_row_version_ck check (row_version > 0),
  constraint proc_purchase_order_snapshot_ck check (jsonb_typeof(supplier_snapshot_json) = 'object'),
  constraint proc_purchase_order_cancelled_ck check (
    status <> 'cancelled'
    or (cancelled_at is not null and nullif(btrim(cancellation_reason), '') is not null)
  ),
  constraint proc_purchase_order_terminal_ck check (
    status not in ('received', 'cancelled') or closed_at is not null
  ),
  constraint proc_purchase_order_closure_ck check (
    (closed_at is null and closed_by is null and closure_reason is null)
    or
    (closed_at is not null and closed_by is not null and nullif(btrim(closure_reason), '') is not null)
  )
);

create table if not exists mes.proc_purchase_order_line (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  purchase_order_id uuid not null references mes.proc_purchase_order(id) on delete cascade,
  line_no integer not null,
  material_id uuid not null references mes.mst_material(id) on delete restrict,
  destination_site_id uuid not null references public.mst_sites(id) on delete restrict,
  ordered_qty numeric not null,
  cancelled_qty numeric not null default 0,
  cancelled_at timestamptz null,
  cancelled_by uuid null,
  cancellation_reason text null,
  purchase_uom_id uuid not null references public.mst_uom(id) on delete restrict,
  base_uom_id uuid not null references public.mst_uom(id) on delete restrict,
  base_qty_per_purchase_uom numeric not null,
  scheduled_delivery_date date not null,
  supplier_material_code text null,
  unit_price numeric null,
  policy_snapshot_json jsonb not null default '{}'::jsonb,
  status mes.proc_purchase_order_line_status not null default 'open',
  note text null,
  row_version bigint not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,
  constraint proc_purchase_order_line_number_uq unique (tenant_id, purchase_order_id, line_no),
  constraint proc_purchase_order_line_no_ck check (line_no > 0),
  constraint proc_purchase_order_line_ordered_ck check (ordered_qty > 0),
  constraint proc_purchase_order_line_cancelled_qty_ck check (
    cancelled_qty >= 0 and cancelled_qty <= ordered_qty
  ),
  constraint proc_purchase_order_line_cancellation_ck check (
    (cancelled_qty = 0 and cancelled_at is null and cancelled_by is null and cancellation_reason is null)
    or
    (cancelled_qty > 0 and cancelled_at is not null and cancelled_by is not null and nullif(btrim(cancellation_reason), '') is not null)
  ),
  constraint proc_purchase_order_line_cancelled_status_ck check (
    status <> 'cancelled' or cancelled_qty = ordered_qty
  ),
  constraint proc_purchase_order_line_received_status_ck check (
    status <> 'received' or cancelled_qty = 0
  ),
  constraint proc_purchase_order_line_factor_ck check (base_qty_per_purchase_uom > 0),
  constraint proc_purchase_order_line_price_ck check (unit_price is null or unit_price >= 0),
  constraint proc_purchase_order_line_snapshot_ck check (jsonb_typeof(policy_snapshot_json) = 'object'),
  constraint proc_purchase_order_line_row_version_ck check (row_version > 0)
);

alter table mes.proc_material_replenishment_policy
  drop constraint if exists proc_replenishment_policy_currency_ck,
  add constraint proc_replenishment_policy_currency_ck check (
    currency_code is null or currency_code ~ '^[A-Z]{3}$'
  );

alter table mes.proc_purchase_order
  drop constraint if exists proc_purchase_order_currency_ck,
  add constraint proc_purchase_order_currency_ck check (
    currency_code ~ '^[A-Z]{3}$'
  );

create index if not exists idx_proc_purchase_order_operational
  on mes.proc_purchase_order (tenant_id, status, supplier_site_id, ordered_on);

create index if not exists idx_proc_purchase_order_line_projection
  on mes.proc_purchase_order_line (
    tenant_id, material_id, destination_site_id, scheduled_delivery_date, status
  );

create or replace function mes.trg_proc_increment_row_version()
returns trigger
language plpgsql
set search_path = pg_catalog, mes
as $$
begin
  new.row_version := old.row_version + 1;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_proc_replenishment_policy_row_version
  on mes.proc_material_replenishment_policy;
create trigger trg_proc_replenishment_policy_row_version
before update on mes.proc_material_replenishment_policy
for each row execute function mes.trg_proc_increment_row_version();

drop trigger if exists trg_proc_purchase_order_row_version
  on mes.proc_purchase_order;
create trigger trg_proc_purchase_order_row_version
before update on mes.proc_purchase_order
for each row execute function mes.trg_proc_increment_row_version();

drop trigger if exists trg_proc_purchase_order_line_row_version
  on mes.proc_purchase_order_line;
create trigger trg_proc_purchase_order_line_row_version
before update on mes.proc_purchase_order_line
for each row execute function mes.trg_proc_increment_row_version();

-- Receipt linkage is typed; posted corrections use one compensating movement.
alter table public.inv_movement_lines
  add column if not exists purchase_order_line_id uuid null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'inv_movement_lines_purchase_order_line_id_fkey'
      and conrelid = 'public.inv_movement_lines'::regclass
  ) then
    alter table public.inv_movement_lines
      add constraint inv_movement_lines_purchase_order_line_id_fkey
      foreign key (purchase_order_line_id)
      references mes.proc_purchase_order_line(id) on delete restrict
      not valid;
  end if;
end $$;

create index if not exists idx_inv_movement_lines_purchase_order_line
  on public.inv_movement_lines (tenant_id, purchase_order_line_id)
  where purchase_order_line_id is not null;

alter table public.inv_movements
  add column if not exists reversal_of_movement_id uuid null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'inv_movements_reversal_of_movement_id_fkey'
      and conrelid = 'public.inv_movements'::regclass
  ) then
    alter table public.inv_movements
      add constraint inv_movements_reversal_of_movement_id_fkey
      foreign key (reversal_of_movement_id)
      references public.inv_movements(id) on delete restrict
      not valid;
  end if;
end $$;

create unique index if not exists ux_inv_movements_one_reversal
  on public.inv_movements (tenant_id, reversal_of_movement_id)
  where reversal_of_movement_id is not null;

alter table public.inv_movements
  drop constraint if exists inv_movements_no_self_reversal_ck,
  add constraint inv_movements_no_self_reversal_ck check (
    reversal_of_movement_id is null or reversal_of_movement_id <> id
  );

-- Procurement rows are browser-readable but command-only for mutation.
alter table mes.proc_material_replenishment_policy enable row level security;
alter table mes.proc_material_replenishment_policy force row level security;
drop policy if exists proc_replenishment_policy_select on mes.proc_material_replenishment_policy;
create policy proc_replenishment_policy_select
on mes.proc_material_replenishment_policy
for select to authenticated
using (tenant_id = app_current_tenant_id());

alter table mes.proc_purchase_order enable row level security;
alter table mes.proc_purchase_order force row level security;
drop policy if exists proc_purchase_order_select on mes.proc_purchase_order;
create policy proc_purchase_order_select
on mes.proc_purchase_order
for select to authenticated
using (tenant_id = app_current_tenant_id());

alter table mes.proc_purchase_order_line enable row level security;
alter table mes.proc_purchase_order_line force row level security;
drop policy if exists proc_purchase_order_line_select on mes.proc_purchase_order_line;
create policy proc_purchase_order_line_select
on mes.proc_purchase_order_line
for select to authenticated
using (tenant_id = app_current_tenant_id());

revoke all on mes.proc_material_replenishment_policy from public, anon, authenticated;
revoke all on mes.proc_purchase_order from public, anon, authenticated;
revoke all on mes.proc_purchase_order_line from public, anon, authenticated;
grant select on mes.proc_material_replenishment_policy to authenticated;
grant select on mes.proc_purchase_order to authenticated;
grant select on mes.proc_purchase_order_line to authenticated;
grant all on mes.proc_material_replenishment_policy to service_role;
grant all on mes.proc_purchase_order to service_role;
grant all on mes.proc_purchase_order_line to service_role;

comment on table mes.proc_material_replenishment_policy is
  'Site-specific or tenant-wide raw-material planning policy and supplier purchasing defaults.';
comment on table mes.proc_purchase_order is
  'Row-versioned procurement order header; writes are restricted to public command RPCs.';
comment on table mes.proc_purchase_order_line is
  'Procurement order line with immutable UOM conversion snapshot and derived receipts.';
