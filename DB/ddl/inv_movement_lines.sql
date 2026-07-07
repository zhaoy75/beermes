
-- =====================================================
-- TRANSACTION LINES: Movement Lines
-- =====================================================
create table if not exists public.inv_movement_lines (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  movement_id uuid not null references public.inv_movements(id) on delete cascade,
  line_no int not null,
  material_id uuid,                               -- FK to mst_materials (if defined)
  package_id uuid,                                -- FK to mst_beer_package_category (if defined)
  batch_id uuid,                                    -- FK to mes_batches (if defined)
  lot_id uuid references public.lot(id),          -- canonical lot identity for lot-specific movement lines
  src_equipment_id uuid,
  dst_equipment_id uuid,
  qty numeric not null check (qty > 0),
  unit numeric,
  tax_rate numeric,
  uom_id uuid not null,                           -- FK to mst_uom
  notes text,
  meta jsonb default '{}'::jsonb,
  unique (tenant_id, movement_id, line_no),
  constraint inv_mov_line_has_item check (material_id is not null or package_id is not null)
);

alter table public.inv_movement_lines
  add column if not exists unit numeric;

alter table public.inv_movement_lines
  add column if not exists tax_rate numeric;

alter table public.inv_movement_lines
  add column if not exists lot_id uuid;

alter table public.inv_movement_lines
  add column if not exists src_equipment_id uuid;

alter table public.inv_movement_lines
  add column if not exists dst_equipment_id uuid;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'inv_movement_lines_lot_id_fkey'
      and conrelid = 'public.inv_movement_lines'::regclass
  ) then
    alter table public.inv_movement_lines
      add constraint inv_movement_lines_lot_id_fkey foreign key (lot_id) references public.lot(id);
  end if;

  if to_regclass('public.mst_equipment') is not null and not exists (
    select 1
    from pg_constraint
    where conname = 'inv_movement_lines_src_equipment_id_fkey'
      and conrelid = 'public.inv_movement_lines'::regclass
  ) then
    alter table public.inv_movement_lines
      add constraint inv_movement_lines_src_equipment_id_fkey foreign key (src_equipment_id) references public.mst_equipment(id);
  end if;

  if to_regclass('public.mst_equipment') is not null and not exists (
    select 1
    from pg_constraint
    where conname = 'inv_movement_lines_dst_equipment_id_fkey'
      and conrelid = 'public.inv_movement_lines'::regclass
  ) then
    alter table public.inv_movement_lines
      add constraint inv_movement_lines_dst_equipment_id_fkey foreign key (dst_equipment_id) references public.mst_equipment(id);
  end if;
end $$;

create index if not exists idx_inv_mov_lines_movement
  on public.inv_movement_lines (movement_id);

create index if not exists idx_inv_mov_lines_material
  on public.inv_movement_lines (material_id);

create index if not exists idx_inv_mov_lines_package
  on public.inv_movement_lines (package_id);

create index if not exists idx_inv_mov_lines_batch
  on public.inv_movement_lines (batch_id);

create index if not exists idx_inv_mov_lines_lot
  on public.inv_movement_lines (tenant_id, lot_id)
  where lot_id is not null;

create index if not exists idx_inv_mov_lines_src_equipment
  on public.inv_movement_lines (tenant_id, src_equipment_id)
  where src_equipment_id is not null;

create index if not exists idx_inv_mov_lines_dst_equipment
  on public.inv_movement_lines (tenant_id, dst_equipment_id)
  where dst_equipment_id is not null;

-- Tenant consistency: line must match header tenant
create or replace function public.trg_inv_lines_same_tenant()
returns trigger language plpgsql as $$
declare p_tenant uuid;
begin
  select tenant_id into p_tenant from public.inv_movements where id = new.movement_id;
  if p_tenant is null or new.tenant_id <> p_tenant then
    raise exception 'inv_movement_lines.tenant_id must match inv_movements.tenant_id';
  end if;
  return new;
end $$;

drop trigger if exists trg_inv_lines_same_tenant on public.inv_movement_lines;
create trigger trg_inv_lines_same_tenant
before insert or update on public.inv_movement_lines
for each row execute function public.trg_inv_lines_same_tenant();

-- RLS
alter table public.inv_movement_lines enable row level security;

drop policy if exists inv_movement_lines_rls on public.inv_movement_lines;
create policy inv_movement_lines_rls on public.inv_movement_lines
for all
using (tenant_id = (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid)
with check (tenant_id = (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid);

revoke all on table public.inv_movement_lines from anon;
revoke all on table public.inv_movement_lines from authenticated;
grant select on table public.inv_movement_lines to authenticated;

alter table inv_movement_lines
  alter column tenant_id set default (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid;
