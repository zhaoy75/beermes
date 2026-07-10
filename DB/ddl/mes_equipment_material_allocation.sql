create table if not exists mes.equipment_material_allocation (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),

  allocation_code text not null,
  request_key text not null,
  request_payload_hash text not null,
  allocation_kind text not null,

  source_lot_id uuid not null references public.lot(id) on delete restrict,
  source_site_id uuid not null references public.mst_sites(id) on delete restrict,
  source_equipment_id uuid not null references public.mst_equipment(id) on delete restrict,
  uom_id uuid not null references public.mst_uom(id) on delete restrict,
  allocated_qty numeric not null,

  target_batch_id uuid null references public.mes_batches(id) on delete restrict,
  target_batch_step_id uuid null references mes.batch_step(id) on delete restrict,
  target_material_plan_id uuid null references mes.batch_material_plan(id) on delete restrict,

  status text not null default 'active',
  expires_at timestamptz null,
  fulfilled_at timestamptz null,
  released_at timestamptz null,
  cancelled_at timestamptz null,

  notes text null,
  meta jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,

  constraint equipment_material_allocation_code_uq
    unique (tenant_id, allocation_code),
  constraint equipment_material_allocation_request_uq
    unique (tenant_id, request_key),
  constraint equipment_material_allocation_qty_ck
    check (allocated_qty > 0),
  constraint equipment_material_allocation_kind_ck
    check (allocation_kind in ('next_step', 'cross_batch')),
  constraint equipment_material_allocation_status_ck
    check (status in ('active', 'fulfilled', 'released', 'cancelled', 'expired')),
  constraint equipment_material_allocation_meta_ck
    check (jsonb_typeof(meta) = 'object'),
  constraint equipment_material_allocation_target_step_ck
    check (target_batch_step_id is null or target_batch_id is not null),
  constraint equipment_material_allocation_target_plan_ck
    check (target_material_plan_id is null or target_batch_step_id is not null),
  constraint equipment_material_allocation_kind_target_ck
    check (
      (allocation_kind = 'next_step'
        and target_batch_id is not null
        and target_batch_step_id is not null)
      or (allocation_kind = 'cross_batch'
        and target_batch_id is not null)
    ),
  constraint equipment_material_allocation_lifecycle_ck
    check (
      (status = 'active'
        and fulfilled_at is null
        and released_at is null
        and cancelled_at is null)
      or (status = 'fulfilled'
        and fulfilled_at is not null
        and released_at is null
        and cancelled_at is null)
      or (status = 'released'
        and fulfilled_at is null
        and released_at is not null
        and cancelled_at is null)
      or (status = 'cancelled'
        and fulfilled_at is null
        and released_at is null
        and cancelled_at is not null)
      or (status = 'expired'
        and expires_at is not null
        and fulfilled_at is null
        and released_at is null
        and cancelled_at is null)
    )
);

create index if not exists equipment_material_allocation_source_active_idx
  on mes.equipment_material_allocation (
    tenant_id,
    source_lot_id,
    source_site_id,
    source_equipment_id,
    uom_id
  )
  where status = 'active';

create index if not exists equipment_material_allocation_target_active_idx
  on mes.equipment_material_allocation (
    tenant_id,
    target_batch_id,
    target_batch_step_id,
    target_material_plan_id
  )
  where status = 'active';

create index if not exists equipment_material_allocation_expiry_idx
  on mes.equipment_material_allocation (tenant_id, expires_at)
  where status = 'active' and expires_at is not null;

create index if not exists equipment_material_allocation_status_created_idx
  on mes.equipment_material_allocation (tenant_id, status, created_at desc);

create unique index if not exists equipment_material_allocation_terminal_request_uq
  on mes.equipment_material_allocation (tenant_id, (meta ->> 'terminal_request_key'))
  where nullif(meta ->> 'terminal_request_key', '') is not null;

create or replace function mes.trg_equipment_material_allocation_updated_at()
returns trigger
language plpgsql
set search_path = mes, pg_temp
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
comment on function mes.trg_equipment_material_allocation_updated_at() is '{"version":1}';

drop trigger if exists trg_equipment_material_allocation_updated_at
  on mes.equipment_material_allocation;
create trigger trg_equipment_material_allocation_updated_at
before update on mes.equipment_material_allocation
for each row execute function mes.trg_equipment_material_allocation_updated_at();

alter table mes.equipment_material_allocation enable row level security;
alter table mes.equipment_material_allocation force row level security;

drop policy if exists equipment_material_allocation_select
  on mes.equipment_material_allocation;
create policy equipment_material_allocation_select
on mes.equipment_material_allocation
for select
to authenticated
using (tenant_id = app_current_tenant_id());

revoke all on table mes.equipment_material_allocation from public, anon, authenticated;
grant select on table mes.equipment_material_allocation to authenticated;
grant all on table mes.equipment_material_allocation to service_role;
