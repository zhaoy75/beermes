-- public.inv_inventory definition

CREATE TABLE IF NOT EXISTS public.inv_inventory (
	id uuid DEFAULT gen_random_uuid() NOT NULL,
	tenant_id uuid NOT NULL,

	site_id uuid NOT NULL references public.mst_sites(id),
	equipment_id uuid NULL,
	lot_id uuid NOT NULL references public.lot(id),
	qty numeric DEFAULT 0 NOT NULL,
	uom_id uuid NOT NULL,
	
	created_at timestamptz DEFAULT now() NULL,
	CONSTRAINT inv_inventory_pkey PRIMARY KEY (id)
);

ALTER TABLE public.inv_inventory
  ADD COLUMN IF NOT EXISTS id uuid DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS tenant_id uuid,
  ADD COLUMN IF NOT EXISTS site_id uuid,
  ADD COLUMN IF NOT EXISTS equipment_id uuid,
  ADD COLUMN IF NOT EXISTS lot_id uuid,
  ADD COLUMN IF NOT EXISTS qty numeric DEFAULT 0,
  ADD COLUMN IF NOT EXISTS uom_id uuid,
  ADD COLUMN IF NOT EXISTS created_at timestamptz DEFAULT now();

UPDATE public.inv_inventory
   SET id = gen_random_uuid()
 WHERE id IS NULL;

UPDATE public.inv_inventory
   SET qty = 0
 WHERE qty IS NULL;

do $$
declare
  v_duplicate record;
begin
  select tenant_id, lot_id, site_id, equipment_id, uom_id, count(*) as row_count
    into v_duplicate
  from public.inv_inventory
  group by tenant_id, lot_id, site_id, equipment_id, uom_id
  having count(*) > 1
  limit 1;

  if found then
    raise exception
      'INVINV001: duplicate inv_inventory projection rows exist for tenant %, lot %, site %, equipment %, uom % (% rows)',
      v_duplicate.tenant_id,
      v_duplicate.lot_id,
      v_duplicate.site_id,
      v_duplicate.equipment_id,
      v_duplicate.uom_id,
      v_duplicate.row_count;
  end if;
end $$;

drop index if exists public.ux_inv_inventory_tenant_lot_site;

create unique index if not exists ux_inv_inventory_tenant_lot_site_equipment_uom
  on public.inv_inventory (
    tenant_id,
    lot_id,
    site_id,
    coalesce(equipment_id, '00000000-0000-0000-0000-000000000000'::uuid),
    uom_id
  );



-- Permissions
alter table inv_inventory
  alter column tenant_id set default (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid;

ALTER TABLE public.inv_inventory OWNER TO postgres;
GRANT ALL ON TABLE public.inv_inventory TO postgres;
REVOKE ALL ON TABLE public.inv_inventory FROM anon;
REVOKE ALL ON TABLE public.inv_inventory FROM authenticated;
GRANT SELECT ON TABLE public.inv_inventory TO anon;
GRANT SELECT ON TABLE public.inv_inventory TO authenticated;
GRANT ALL ON TABLE public.inv_inventory TO service_role;


-- public.inv_inventory foreign keys

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'inv_inventory_lot_id_fkey'
      and conrelid = 'public.inv_inventory'::regclass
  ) then
    alter table public.inv_inventory
      add constraint inv_inventory_lot_id_fkey foreign key (lot_id) references public.lot(id);
  end if;

  if not exists (
    select 1
    from pg_constraint
    where conname = 'inv_inventory_uom_id_fkey'
      and conrelid = 'public.inv_inventory'::regclass
  ) then
    alter table public.inv_inventory
      add constraint inv_inventory_uom_id_fkey foreign key (uom_id) references public.mst_uom(id);
  end if;

  if to_regclass('public.mst_equipment') is not null and not exists (
    select 1
    from pg_constraint
    where conname = 'inv_inventory_equipment_id_fkey'
      and conrelid = 'public.inv_inventory'::regclass
  ) then
    alter table public.inv_inventory
      add constraint inv_inventory_equipment_id_fkey foreign key (equipment_id) references public.mst_equipment(id);
  end if;
end $$;



alter table inv_inventory   enable row level security;


-- Policies (drop-if-exists then create)
-- Masters

-- Inventory

drop policy if exists "inv_inventory_tenant_all" on inv_inventory;
drop policy if exists "inv_inventory_tenant_select" on inv_inventory;
create policy "inv_inventory_tenant_select"
  on inv_inventory
  for select
  to authenticated
  using (tenant_id = (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid);


-- Enforce: inv_inventory only stores lots for sites whose site_type inventory_count_flg is true.
create or replace function public.trg_inv_inventory_site_inventory_count_flg()
returns trigger
language plpgsql
as $$
declare
  v_inventory_count_flg boolean;
begin
  select (r.spec ->> 'inventory_count_flg')::boolean
    into v_inventory_count_flg
  from public.mst_sites s
  join public.registry_def r
    on r.def_id = s.site_type_id
   and r.kind = 'site_type'
   and r.is_active = true
  where s.id = new.site_id
    and s.tenant_id = new.tenant_id;

  if not found then
    -- raise exception 'inv_inventory.site_id must reference mst_sites row in same tenant with active site_type';
    return NULL;
  end if;

  if coalesce(v_inventory_count_flg, true) <> true then
    -- raise exception 'inv_inventory.site_id must reference site_type where inventory_count_flg=true';
    return NULL;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_inv_inventory_site_inventory_count_flg on public.inv_inventory;
create trigger trg_inv_inventory_site_inventory_count_flg
before insert or update on public.inv_inventory
for each row execute function public.trg_inv_inventory_site_inventory_count_flg();
