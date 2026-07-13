do $$ begin
  create type public.mes_batch_status as enum ('planned');
exception when duplicate_object then null; end $$;

create schema if not exists mes;

alter type public.mes_batch_status add value if not exists 'ready';
alter type public.mes_batch_status add value if not exists 'in_progress';
alter type public.mes_batch_status add value if not exists 'hold';
alter type public.mes_batch_status add value if not exists 'finished';

-- =========================================
-- Production Batches & Executed Steps
-- =========================================
-- public.mes_batches definition

-- Drop table

-- DROP TABLE public.mes_batches;

create table if not exists public.mes_batches (
	id uuid DEFAULT gen_random_uuid() NOT NULL,
	tenant_id uuid DEFAULT ((auth.jwt() -> 'app_metadata'::text) ->> 'tenant_id'::text)::uuid NOT NULL,
	batch_code text NOT NULL,
	batch_label varchar NULL,
	recipe_id uuid NULL,
	scale_factor numeric NULL,
	recipe_json jsonb NULL,
	planned_start timestamptz NULL,
	planned_end timestamptz NULL,
	actual_start timestamptz NULL,
	actual_end timestamptz NULL,
	kpi jsonb DEFAULT '[]'::jsonb NULL,
	material_consumption jsonb DEFAULT '[]'::jsonb NULL,
	output_actual jsonb DEFAULT '[]'::jsonb NULL,
	created_at timestamptz DEFAULT now() NULL,
	notes text NULL,
	meta jsonb DEFAULT '{}'::jsonb NULL,
	status public.mes_batch_status DEFAULT 'planned'::public.mes_batch_status NULL,
	product_name text NULL,
	actual_yield numeric NULL,
	actual_yield_uom uuid NULL,
	manufacturing_site_id uuid NULL,
	mes_recipe_id uuid NULL,
	recipe_version_id uuid NULL,
	released_reference_json jsonb DEFAULT '{}'::jsonb NOT NULL,
	archived_at timestamptz NULL,
	archived_by uuid NULL,
	archive_reason text NULL,
	CONSTRAINT mes_batches_pkey PRIMARY KEY (id)
);
create index if not exists idx_mes_batches_created_at ON public.mes_batches USING btree (created_at);
create index if not exists idx_mes_batches_planned_start ON public.mes_batches USING btree (planned_start);
create index if not exists idx_mes_batches_tenant_batch_code ON public.mes_batches USING btree (tenant_id, batch_code);

-- Permissions

ALTER TABLE public.mes_batches OWNER TO postgres;
GRANT ALL ON TABLE public.mes_batches TO postgres;
GRANT ALL ON TABLE public.mes_batches TO service_role;
REVOKE ALL ON TABLE public.mes_batches FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.mes_batches TO authenticated;


alter table public.mes_batches
  add column if not exists tenant_id uuid,
  add column if not exists batch_code text,
  add column if not exists batch_label varchar,
  add column if not exists recipe_id uuid,
  add column if not exists scale_factor numeric,
  add column if not exists recipe_json jsonb,
  add column if not exists planned_start timestamptz,
  add column if not exists planned_end timestamptz,
  add column if not exists actual_start timestamptz,
  add column if not exists actual_end timestamptz,
  add column if not exists kpi jsonb default '[]'::jsonb,
  add column if not exists material_consumption jsonb default '[]'::jsonb,
  add column if not exists output_actual jsonb default '[]'::jsonb,
  add column if not exists created_at timestamptz default now(),
  add column if not exists notes text,
  add column if not exists meta jsonb default '{}'::jsonb,
  add column if not exists status public.mes_batch_status default 'planned'::public.mes_batch_status,
  add column if not exists product_name text,
  add column if not exists actual_yield numeric,
  add column if not exists actual_yield_uom uuid,
  add column if not exists manufacturing_site_id uuid,
  add column if not exists mes_recipe_id uuid,
  add column if not exists recipe_version_id uuid,
  add column if not exists released_reference_json jsonb not null default '{}'::jsonb,
  add column if not exists archived_at timestamptz,
  add column if not exists archived_by uuid,
  add column if not exists archive_reason text;

alter table public.mes_batches
  alter column tenant_id set default (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid,
  alter column status set default 'planned'::public.mes_batch_status,
  alter column kpi set default '[]'::jsonb,
  alter column material_consumption set default '[]'::jsonb,
  alter column output_actual set default '[]'::jsonb,
  alter column meta set default '{}'::jsonb,
  alter column released_reference_json set default '{}'::jsonb,
  alter column created_at set default now();

update public.mes_batches
   set released_reference_json = '{}'::jsonb
 where released_reference_json is null;

alter table public.mes_batches
  alter column released_reference_json set not null;

alter table public.mes_batches
  drop constraint if exists fk_mes_batches_actual_yield_uom;

alter table public.mes_batches
  add constraint fk_mes_batches_actual_yield_uom
  foreign key (actual_yield_uom) references public.mst_uom(id)
  not valid;

update public.mes_batches b
   set manufacturing_site_id = s.id
  from public.mst_sites s
 where b.manufacturing_site_id is null
   and s.tenant_id = b.tenant_id
   and s.id::text = coalesce(
     b.meta ->> 'manufacturing_site_id',
     b.meta ->> 'source_site_id',
     ''
   );

alter table public.mes_batches
  drop constraint if exists mes_batches_manufacturing_site_id_fkey;

alter table public.mes_batches
  add constraint mes_batches_manufacturing_site_id_fkey
  foreign key (manufacturing_site_id) references public.mst_sites(id)
  on delete restrict
  not valid;

comment on column public.mes_batches.manufacturing_site_id is
  'Canonical manufacturing/source site for the batch; legacy meta site keys remain compatibility mirrors.';

alter table public.mes_batches
  drop constraint if exists mes_batches_recipe_id_fkey;

do $$
begin
  if to_regclass('public.mes_recipes') is not null then
    execute '
      alter table public.mes_batches
        add constraint mes_batches_recipe_id_fkey
        foreign key (recipe_id) references public.mes_recipes(id)
        not valid
    ';
  end if;
end $$;

alter table public.mes_batches
  drop constraint if exists mes_batches_mes_recipe_id_fkey;

do $$
begin
  if to_regclass('mes.mst_recipe') is not null then
    execute '
      alter table public.mes_batches
        add constraint mes_batches_mes_recipe_id_fkey
        foreign key (mes_recipe_id) references mes.mst_recipe(id)
        on delete set null
        not valid
    ';
  end if;
end $$;

alter table public.mes_batches
  drop constraint if exists mes_batches_recipe_version_id_fkey;

do $$
begin
  if to_regclass('mes.mst_recipe_version') is not null then
    execute '
      alter table public.mes_batches
        add constraint mes_batches_recipe_version_id_fkey
        foreign key (recipe_version_id) references mes.mst_recipe_version(id)
        on delete set null
        not valid
    ';
  end if;
end $$;

alter table public.mes_batches
  drop constraint if exists mes_batches_released_reference_json_object_ck;

alter table public.mes_batches
  add constraint mes_batches_released_reference_json_object_ck
  check (jsonb_typeof(released_reference_json) = 'object')
  not valid;

alter table public.mes_batches
  drop constraint if exists mes_batches_archive_shape_check;

alter table public.mes_batches
  add constraint mes_batches_archive_shape_check
  check (
    archived_at is null
    or nullif(btrim(coalesce(archive_reason, '')), '') is not null
  ) not valid;

create index if not exists idx_mes_batches_archived_at
  on public.mes_batches (tenant_id, archived_at)
  where archived_at is not null;

create index if not exists idx_mes_batches_tenant_batch_code
  on public.mes_batches (tenant_id, batch_code);
create index if not exists idx_mes_batches_tenant_recipe_status
  on public.mes_batches (tenant_id, recipe_id, status);
create index if not exists idx_mes_batches_tenant_mes_recipe_version_status
  on public.mes_batches (tenant_id, mes_recipe_id, recipe_version_id, status);
create index if not exists idx_mes_batches_tenant_manufacturing_site
  on public.mes_batches (tenant_id, manufacturing_site_id)
  where manufacturing_site_id is not null;
create index if not exists idx_mes_batches_recipe_version_id
  on public.mes_batches (recipe_version_id);
create index if not exists idx_mes_batches_planned_start
  on public.mes_batches (planned_start);
create index if not exists idx_mes_batches_created_at
  on public.mes_batches (created_at);
  
alter table public.mes_batches enable row level security;

-- Production
drop policy if exists "mes_batches_tenant_all" on public.mes_batches;
create policy "mes_batches_tenant_all"
  on public.mes_batches
  for all
  using (tenant_id = (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid)
  with check (tenant_id = (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid);

do $$
begin
  if to_regclass('public.mes_batch_steps') is not null then
    execute 'alter table public.mes_batch_steps enable row level security';

    execute 'drop policy if exists "mes_batch_steps_tenant_all" on public.mes_batch_steps';
    execute '
      create policy "mes_batch_steps_tenant_all"
        on public.mes_batch_steps
        for all
        using (tenant_id = (auth.jwt() -> ''app_metadata'' ->> ''tenant_id'')::uuid)
        with check (tenant_id = (auth.jwt() -> ''app_metadata'' ->> ''tenant_id'')::uuid)
    ';

    execute '
      alter table public.mes_batch_steps
        alter column tenant_id set default (auth.jwt() -> ''app_metadata'' ->> ''tenant_id'')::uuid
    ';
  end if;
end $$;

alter table public.mes_batches
  alter column tenant_id set default (auth.jwt() -> 'app_metadata' ->> 'tenant_id')::uuid;
