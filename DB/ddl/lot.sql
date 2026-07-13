create table if not exists public.lot (
  id                uuid primary key default gen_random_uuid(),
  tenant_id         uuid not null,

  lot_no            text not null, -- business lot number (not unique; use id as canonical identifier)
  root_lot_id       uuid null,     -- ultimate original lot; NULL for roots and legacy-unassigned rows
  material_id       uuid null,     -- FK to mst_materials (if defined)
  package_id        uuid null,     -- FK to mst_package (if defined)
  batch_id          uuid null,     -- FK to mes_batches (if defined)
  lot_tax_type      text null,     -- e.g., 'bonded', 'taxed', 'exempt' 

  site_id           uuid null references public.mst_sites(id),
  produced_at       timestamptz null,
  expires_at        timestamptz null,

  qty               numeric not null check (qty >= 0),
  unit              numeric null,
  uom_id            uuid not null, -- FK to mst_uom

  status            text not null default 'active', -- active | consumed | void
  meta              jsonb default '{}'::jsonb,
  notes             text null,

  created_at        timestamptz default now(),
  updated_at        timestamptz default now()

);

alter table public.lot
  add column if not exists root_lot_id uuid;

comment on column public.lot.root_lot_id is
  'Ultimate original lot UUID. NULL identifies a root lot or a legacy row not yet assigned.';

alter table public.lot
  drop constraint if exists lot_tenant_id_lot_no_key;

create index if not exists idx_lot_tenant_lotno
  on public.lot (tenant_id, lot_no, id);
create index if not exists idx_lot_tenant_status
  on public.lot (tenant_id, status);
create index if not exists idx_lot_batch
  on public.lot (batch_id);

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'lot_root_lot_id_fkey'
      and conrelid = 'public.lot'::regclass
  ) then
    alter table public.lot
      add constraint lot_root_lot_id_fkey
      foreign key (root_lot_id) references public.lot(id)
      on delete restrict
      not valid;
  end if;

  if not exists (
    select 1
    from pg_constraint
    where conname = 'lot_root_lot_not_self'
      and conrelid = 'public.lot'::regclass
  ) then
    alter table public.lot
      add constraint lot_root_lot_not_self
      check (root_lot_id is null or root_lot_id <> id)
      not valid;
  end if;
end $$;

create or replace function public.trg_lot_validate_root_lot()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  v_root_tenant uuid;
  v_parent_root_lot_id uuid;
  v_lock_first uuid;
  v_lock_second uuid;
begin
  if tg_op = 'UPDATE'
     and old.root_lot_id is not null
     and new.root_lot_id is distinct from old.root_lot_id then
    raise exception 'LROOT001: root_lot_id is immutable after assignment';
  end if;

  if new.root_lot_id is null then
    return new;
  end if;

  if new.root_lot_id = new.id then
    raise exception 'LROOT002: root_lot_id cannot reference the lot itself';
  end if;

  -- Serialize both child assignment and legacy-row promotion on the referenced
  -- identities. This prevents a concurrent transaction from turning a root
  -- into a descendant while another transaction is attaching a child to it.
  if tg_op = 'UPDATE' then
    v_lock_first := least(new.id, new.root_lot_id);
    v_lock_second := greatest(new.id, new.root_lot_id);
    perform pg_advisory_xact_lock(hashtextextended('lot-root:' || v_lock_first::text, 0));
    if v_lock_second <> v_lock_first then
      perform pg_advisory_xact_lock(hashtextextended('lot-root:' || v_lock_second::text, 0));
    end if;
  else
    perform pg_advisory_xact_lock(hashtextextended('lot-root:' || new.root_lot_id::text, 0));
  end if;

  select lot.tenant_id, lot.root_lot_id
    into v_root_tenant, v_parent_root_lot_id
  from public.lot lot
  where lot.id = new.root_lot_id;

  if not found then
    raise exception 'LROOT003: root lot does not exist';
  end if;
  if v_root_tenant is distinct from new.tenant_id then
    raise exception 'LROOT004: root lot must belong to the same tenant';
  end if;
  if v_parent_root_lot_id is not null then
    raise exception 'LROOT005: root_lot_id must reference the ultimate root lot';
  end if;
  if exists (
    select 1
    from public.lot child
    where child.root_lot_id = new.id
  ) then
    raise exception 'LROOT006: a lot referenced as a root cannot become a descendant';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_lot_validate_root_lot on public.lot;
create trigger trg_lot_validate_root_lot
before insert or update of root_lot_id on public.lot
for each row execute function public.trg_lot_validate_root_lot();

comment on function public.trg_lot_validate_root_lot() is
  'Validates immutable, same-tenant, ultimate-root lineage for lot.root_lot_id.';



-- -----------------------------------------------------
-- RLS
-- -----------------------------------------------------
alter table public.lot enable row level security;

drop policy if exists lot_rls on public.lot;
create policy lot_rls on public.lot
for all
using (tenant_id = (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid)
with check (tenant_id = (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid);

revoke all on table public.lot from anon;
revoke all on table public.lot from authenticated;
grant select on table public.lot to authenticated;


-- -----------------------------------------------------
-- Defaults
-- -----------------------------------------------------
alter table public.lot
  alter column tenant_id set default (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid;
