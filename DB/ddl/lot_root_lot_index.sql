-- Kept separate from lot.sql so production deployment can build the lookup
-- index without holding the normal CREATE INDEX write-blocking lock. This file
-- intentionally owns the complete additive root-lot migration so it is safe to
-- rerun after a partial deployment or apply directly to a legacy lot table.

alter table public.lot
  add column if not exists root_lot_id uuid;

comment on column public.lot.root_lot_id is
  'Ultimate original lot UUID. NULL identifies a root lot or a legacy row not yet assigned.';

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

\if :{?skip_root_lot_concurrent_index}
create index if not exists idx_lot_tenant_root_lot
  on public.lot (tenant_id, root_lot_id)
  where root_lot_id is not null;
\else
create index concurrently if not exists idx_lot_tenant_root_lot
  on public.lot (tenant_id, root_lot_id)
  where root_lot_id is not null;
\endif
