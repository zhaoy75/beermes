-- Unified raw-material stocktake and durable material-consumption state.
-- Procurement remains in mes.proc_*; these are inventory/execution additions.

create table if not exists public.inv_stocktake (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  stocktake_no text not null,
  site_id uuid not null references public.mst_sites(id) on delete restrict,
  status text not null default 'draft',
  blind_count boolean not null default true,
  snapshot_at timestamptz null,
  freeze_started_at timestamptz null,
  snapshot_ledger_hash text null,
  snapshot_projection_hash text null,
  submitted_at timestamptz null,
  submitted_by uuid null,
  approved_at timestamptz null,
  approved_by uuid null,
  posted_at timestamptz null,
  posted_by uuid null,
  cancelled_at timestamptz null,
  cancelled_by uuid null,
  cancel_reason text null,
  increase_movement_id uuid null references public.inv_movements(id) on delete restrict,
  decrease_movement_id uuid null references public.inv_movements(id) on delete restrict,
  notes text null,
  row_version bigint not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,
  constraint inv_stocktake_tenant_no_uq unique (tenant_id, stocktake_no),
  constraint inv_stocktake_status_ck check (
    status in ('draft', 'counting', 'review', 'posting', 'posted', 'cancelled')
  ),
  constraint inv_stocktake_row_version_ck check (row_version > 0),
  constraint inv_stocktake_snapshot_ck check (
    status = 'draft'
    or status = 'cancelled'
    or (
      snapshot_at is not null
      and freeze_started_at is not null
      and nullif(snapshot_ledger_hash, '') is not null
      and nullif(snapshot_projection_hash, '') is not null
    )
  ),
  constraint inv_stocktake_posted_ck check (
    status <> 'posted'
    or (
      approved_at is not null and approved_by is not null
      and posted_at is not null and posted_by is not null
    )
  ),
  constraint inv_stocktake_cancelled_ck check (
    status <> 'cancelled'
    or (
      cancelled_at is not null
      and cancelled_by is not null
      and nullif(btrim(cancel_reason), '') is not null
    )
  )
);

create unique index if not exists inv_stocktake_one_active_site_uq
  on public.inv_stocktake (tenant_id, site_id)
  where status in ('counting', 'review', 'posting');

create index if not exists inv_stocktake_tenant_status_idx
  on public.inv_stocktake (tenant_id, status, updated_at desc);

create table if not exists public.inv_stocktake_line (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  stocktake_id uuid not null references public.inv_stocktake(id) on delete restrict,
  line_no integer not null,
  count_key text not null default gen_random_uuid()::text,
  line_kind text not null default 'expected',
  material_id uuid not null references mes.mst_material(id) on delete restrict,
  uom_id uuid not null references public.mst_uom(id) on delete restrict,
  lot_id uuid null references public.lot(id) on delete restrict,
  site_id uuid not null references public.mst_sites(id) on delete restrict,
  position_snapshot jsonb not null default '{}'::jsonb,
  expected_qty numeric(24,6) not null default 0,
  latest_count_entry_id uuid null,
  latest_counted_qty numeric(24,6) null,
  accepted_count_entry_id uuid null,
  final_counted_qty numeric(24,6) null,
  variance_qty numeric(24,6) null,
  count_status text not null default 'pending',
  variance_reason_code text null,
  variance_reason text null,
  new_lot_doc jsonb null,
  adjustment_movement_line_id uuid null references public.inv_movement_lines(id) on delete restrict,
  row_version bigint not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null,
  constraint inv_stocktake_line_no_uq unique (stocktake_id, line_no),
  constraint inv_stocktake_line_count_key_uq unique (tenant_id, count_key),
  constraint inv_stocktake_line_kind_ck check (line_kind in ('expected', 'unexpected')),
  constraint inv_stocktake_line_status_ck check (
    count_status in ('pending', 'counted', 'recount_required', 'accepted')
  ),
  constraint inv_stocktake_line_qty_ck check (
    expected_qty >= 0
    and (latest_counted_qty is null or latest_counted_qty >= 0)
    and (final_counted_qty is null or final_counted_qty >= 0)
  ),
  constraint inv_stocktake_line_snapshot_ck check (jsonb_typeof(position_snapshot) = 'object'),
  constraint inv_stocktake_line_new_lot_ck check (
    new_lot_doc is null or jsonb_typeof(new_lot_doc) = 'object'
  ),
  constraint inv_stocktake_line_expected_ck check (
    (line_kind = 'expected' and lot_id is not null)
    or (line_kind = 'unexpected' and expected_qty = 0)
  ),
  constraint inv_stocktake_line_accepted_ck check (
    (
      accepted_count_entry_id is null
      and final_counted_qty is null
      and variance_qty is null
      and count_status <> 'accepted'
    )
    or (
      accepted_count_entry_id is not null
      and final_counted_qty is not null
      and variance_qty = final_counted_qty - expected_qty
      and count_status = 'accepted'
    )
  ),
  constraint inv_stocktake_line_row_version_ck check (row_version > 0)
);

create unique index if not exists inv_stocktake_line_position_uq
  on public.inv_stocktake_line (stocktake_id, site_id, lot_id, uom_id)
  where lot_id is not null;

create index if not exists inv_stocktake_line_progress_idx
  on public.inv_stocktake_line (tenant_id, stocktake_id, count_status, line_no);

create table if not exists public.inv_stocktake_count_entry (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  stocktake_line_id uuid not null references public.inv_stocktake_line(id) on delete restrict,
  count_round integer not null,
  counted_qty numeric(24,6) not null,
  counted_at timestamptz not null default now(),
  counted_by uuid null,
  note text null,
  request_key text not null,
  created_at timestamptz not null default now(),
  constraint inv_stocktake_count_round_uq unique (stocktake_line_id, count_round),
  constraint inv_stocktake_count_request_uq unique (tenant_id, request_key),
  constraint inv_stocktake_count_qty_ck check (counted_qty >= 0),
  constraint inv_stocktake_count_round_ck check (count_round > 0),
  constraint inv_stocktake_count_request_ck check (nullif(btrim(request_key), '') is not null)
);

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'inv_stocktake_line_latest_count_fkey'
      and conrelid = 'public.inv_stocktake_line'::regclass
  ) then
    alter table public.inv_stocktake_line
      add constraint inv_stocktake_line_latest_count_fkey
      foreign key (latest_count_entry_id)
      references public.inv_stocktake_count_entry(id) on delete restrict;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname = 'inv_stocktake_line_accepted_count_fkey'
      and conrelid = 'public.inv_stocktake_line'::regclass
  ) then
    alter table public.inv_stocktake_line
      add constraint inv_stocktake_line_accepted_count_fkey
      foreign key (accepted_count_entry_id)
      references public.inv_stocktake_count_entry(id) on delete restrict;
  end if;
end $$;

-- Durable material-actual outcome and inventory posting claims.
alter table mes.batch_material_actual
  add column if not exists inventory_issue_movement_id uuid null,
  add column if not exists inventory_posted_at timestamptz null,
  add column if not exists inventory_reversal_movement_id uuid null,
  add column if not exists inventory_reversed_at timestamptz null,
  add column if not exists inventory_correction_of_movement_id uuid null,
  add column if not exists consumption_outcome text null,
  add column if not exists no_use_reason text null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'batch_material_actual_issue_movement_fkey'
      and conrelid = 'mes.batch_material_actual'::regclass
  ) then
    alter table mes.batch_material_actual
      add constraint batch_material_actual_issue_movement_fkey
      foreign key (inventory_issue_movement_id)
      references public.inv_movements(id) on delete restrict not valid;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname = 'batch_material_actual_reversal_movement_fkey'
      and conrelid = 'mes.batch_material_actual'::regclass
  ) then
    alter table mes.batch_material_actual
      add constraint batch_material_actual_reversal_movement_fkey
      foreign key (inventory_reversal_movement_id)
      references public.inv_movements(id) on delete restrict not valid;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conname = 'batch_material_actual_correction_movement_fkey'
      and conrelid = 'mes.batch_material_actual'::regclass
  ) then
    alter table mes.batch_material_actual
      add constraint batch_material_actual_correction_movement_fkey
      foreign key (inventory_correction_of_movement_id)
      references public.inv_movements(id) on delete restrict not valid;
  end if;
end $$;

-- Existing deployments may contain a claim installed by an earlier, weaker
-- backfill. Clear only the invalid pointers under one exclusive-table-lock
-- statement; the movement ledger and material actual remain unchanged and are
-- reported as unresolved. Existing claim triggers are restored before release.
do $$
declare
  v_guard_trigger_exists boolean;
  v_deferred_trigger_exists boolean;
  v_repaired bigint := 0;
  v_reversal_repaired bigint := 0;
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

  update mes.batch_material_actual actual
     set inventory_issue_movement_id = null,
         inventory_posted_at = null,
         inventory_reversal_movement_id = null,
         inventory_reversed_at = null
   where actual.inventory_issue_movement_id is not null
     and not (
       exists (
         select 1
         from public.inv_movements issue
         where issue.tenant_id = actual.tenant_id
           and issue.id = actual.inventory_issue_movement_id
           and issue.doc_type = 'production_issue'
           and (
             (
               issue.status = 'posted'
               and 0 = (
                 select count(distinct reversal.id)
                 from public.inv_movements reversal
                 where reversal.tenant_id = issue.tenant_id
                   and reversal.reversal_of_movement_id = issue.id
                   and reversal.doc_type = 'adjustment'
                   and reversal.status = 'posted'
               )
             )
             or (
               issue.status = 'void'
               and 1 = (
                 select count(distinct reversal.id)
                 from public.inv_movements reversal
                 where reversal.tenant_id = issue.tenant_id
                   and reversal.reversal_of_movement_id = issue.id
                   and reversal.doc_type = 'adjustment'
                   and reversal.status = 'posted'
               )
             )
           )
       )
       and coalesce((
         select round(sum(line.qty), 6)
         from public.inv_movement_lines line
         where line.tenant_id = actual.tenant_id
           and line.movement_id = actual.inventory_issue_movement_id
           and line.meta ->> 'batch_material_actual_id' = actual.id::text
       ), 0) = round(actual.actual_qty, 6)
       and not exists (
         select 1
         from public.inv_movement_lines line
         where line.tenant_id = actual.tenant_id
           and line.movement_id = actual.inventory_issue_movement_id
           and line.meta ->> 'batch_material_actual_id' = actual.id::text
           and (
             line.material_id is distinct from actual.material_id
             or line.uom_id is distinct from actual.uom_id
             or line.batch_id is distinct from actual.batch_id
           )
       )
     );
  get diagnostics v_repaired = row_count;

  update mes.batch_material_actual actual
     set inventory_reversal_movement_id = null,
         inventory_reversed_at = null
   where actual.inventory_reversal_movement_id is not null
     and not exists (
       select 1
       from public.inv_movements issue
       join public.inv_movements reversal
         on reversal.tenant_id = issue.tenant_id
        and reversal.id = actual.inventory_reversal_movement_id
        and reversal.doc_type = 'adjustment'
        and reversal.status = 'posted'
        and reversal.reversal_of_movement_id = issue.id
       where issue.tenant_id = actual.tenant_id
         and issue.id = actual.inventory_issue_movement_id
         and issue.doc_type = 'production_issue'
         and issue.status = 'void'
     );
  get diagnostics v_reversal_repaired = row_count;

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

  raise notice 'raw-material consumption migration: invalid_issue_claims_cleared=%, invalid_reversal_claims_cleared=%',
    v_repaired, v_reversal_repaired;
end $$;

-- Backfill only one semantically valid existing production-issue linkage.
with issue_candidates as (
  select actual.id as actual_id,
         (array_agg(movement.id order by movement.id))[1] as movement_id,
         min(movement.movement_at) as movement_at
  from mes.batch_material_actual actual
  join public.inv_movement_lines movement_line
    on movement_line.tenant_id = actual.tenant_id
   and movement_line.meta ->> 'batch_material_actual_id' = actual.id::text
  join public.inv_movements movement
    on movement.id = movement_line.movement_id
   and movement.tenant_id = movement_line.tenant_id
   and movement.doc_type = 'production_issue'
   and (
     (
       movement.status = 'posted'
       and 0 = (
         select count(distinct reversal.id)
         from public.inv_movements reversal
         where reversal.tenant_id = movement.tenant_id
           and reversal.reversal_of_movement_id = movement.id
           and reversal.doc_type = 'adjustment'
           and reversal.status = 'posted'
       )
     )
     or (
       movement.status = 'void'
       and 1 = (
         select count(distinct reversal.id)
         from public.inv_movements reversal
         where reversal.tenant_id = movement.tenant_id
           and reversal.reversal_of_movement_id = movement.id
           and reversal.doc_type = 'adjustment'
           and reversal.status = 'posted'
       )
     )
   )
  where actual.inventory_issue_movement_id is null
    and actual.actual_qty > 0
  group by actual.id, actual.actual_qty, actual.material_id, actual.uom_id, actual.batch_id
  having count(distinct movement.id) = 1
     and round(sum(movement_line.qty), 6) = round(actual.actual_qty, 6)
     and bool_and(
       movement_line.material_id is not distinct from actual.material_id
       and movement_line.uom_id is not distinct from actual.uom_id
       and movement_line.batch_id is not distinct from actual.batch_id
     )
)
update mes.batch_material_actual actual
set inventory_issue_movement_id = candidate.movement_id,
    inventory_posted_at = candidate.movement_at
from issue_candidates candidate
where actual.id = candidate.actual_id;

with reversal_candidates as (
  select actual.id as actual_id,
         (array_agg(reversal.id order by reversal.id))[1] as movement_id,
         min(reversal.movement_at) as movement_at
  from mes.batch_material_actual actual
  join public.inv_movements issue
    on issue.tenant_id = actual.tenant_id
   and issue.id = actual.inventory_issue_movement_id
   and issue.doc_type = 'production_issue'
   and issue.status = 'void'
  join public.inv_movements reversal
   on reversal.tenant_id = actual.tenant_id
   and reversal.reversal_of_movement_id = actual.inventory_issue_movement_id
   and reversal.doc_type = 'adjustment'
   and reversal.status = 'posted'
  where actual.inventory_issue_movement_id is not null
    and actual.inventory_reversal_movement_id is null
  group by actual.id
  having count(distinct reversal.id) = 1
)
update mes.batch_material_actual actual
set inventory_reversal_movement_id = candidate.movement_id,
    inventory_reversed_at = candidate.movement_at
from reversal_candidates candidate
where actual.id = candidate.actual_id;

update mes.batch_material_actual
set consumption_outcome = 'used',
    no_use_reason = null
where actual_qty > 0
  and consumption_outcome is null;

update mes.batch_material_actual
set consumption_outcome = 'no_use',
    no_use_reason = coalesce(
      nullif(btrim(snapshot_json ->> 'no_use_reason'), ''),
      nullif(btrim(note), '')
    )
where actual_qty = 0
  and batch_material_plan_id is not null
  and consumption_outcome is null
  and coalesce(
    nullif(btrim(snapshot_json ->> 'no_use_reason'), ''),
    nullif(btrim(note), '')
  ) is not null;

-- A replay on an already-installed database can have the deferred claim trigger
-- active while this backfill updates valid rows. Flush those events before the
-- following ALTER TABLE statements, then restore deferred mode.
set constraints all immediate;
set constraints all deferred;

alter table mes.batch_material_actual
  drop constraint if exists batch_material_actual_inventory_claim_ck,
  add constraint batch_material_actual_inventory_claim_ck check (
    (inventory_issue_movement_id is null) = (inventory_posted_at is null)
    and (inventory_reversal_movement_id is null) = (inventory_reversed_at is null)
    and (inventory_reversal_movement_id is null or inventory_issue_movement_id is not null)
  ) not valid,
  drop constraint if exists batch_material_actual_consumption_outcome_ck,
  add constraint batch_material_actual_consumption_outcome_ck check (
    (
      actual_qty > 0
      and consumption_outcome = 'used'
      and nullif(btrim(coalesce(no_use_reason, '')), '') is null
    )
    or (
      actual_qty = 0
      and consumption_outcome = 'no_use'
      and batch_material_plan_id is not null
      and nullif(btrim(coalesce(no_use_reason, '')), '') is not null
      and inventory_issue_movement_id is null
      and inventory_reversal_movement_id is null
    )
  ) not valid;

do $$
declare
  v_claimed bigint;
  v_reversed bigint;
  v_unresolved bigint;
begin
  select count(*) filter (where inventory_issue_movement_id is not null),
         count(*) filter (where inventory_reversal_movement_id is not null),
         count(*) filter (
           where (
             actual_qty > 0
             and inventory_issue_movement_id is null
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
           ) or (
             actual_qty > 0
             and inventory_issue_movement_id is not null
             and not (
               coalesce((
                 select round(sum(matching_line.qty), 6)
                 from public.inv_movement_lines matching_line
                 where matching_line.tenant_id = actual.tenant_id
                   and matching_line.movement_id = actual.inventory_issue_movement_id
                   and matching_line.meta ->> 'batch_material_actual_id' = actual.id::text
               ), 0) = round(actual.actual_qty, 6)
               and not exists (
                 select 1
                 from public.inv_movement_lines matching_line
                 where matching_line.tenant_id = actual.tenant_id
                   and matching_line.movement_id = actual.inventory_issue_movement_id
                   and matching_line.meta ->> 'batch_material_actual_id' = actual.id::text
                   and (
                     matching_line.material_id is distinct from actual.material_id
                     or matching_line.uom_id is distinct from actual.uom_id
                     or matching_line.batch_id is distinct from actual.batch_id
                   )
               )
               and (
                 (
                   actual.inventory_reversal_movement_id is null
                   and exists (
                     select 1
                     from public.inv_movements issue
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
           ) or (
             actual_qty = 0
             and not (
               consumption_outcome = 'no_use'
               and batch_material_plan_id is not null
               and nullif(btrim(coalesce(no_use_reason, '')), '') is not null
               and inventory_issue_movement_id is null
               and inventory_reversal_movement_id is null
             )
           )
         )
    into v_claimed, v_reversed, v_unresolved
  from mes.batch_material_actual actual;
  raise notice 'raw-material consumption migration: issue_claimed=%, reversal_claimed=%, unresolved_or_ambiguous=%',
    v_claimed, v_reversed, v_unresolved;
end $$;

alter table mes.batch_material_actual
  validate constraint batch_material_actual_issue_movement_fkey;
alter table mes.batch_material_actual
  validate constraint batch_material_actual_reversal_movement_fkey;
alter table mes.batch_material_actual
  validate constraint batch_material_actual_correction_movement_fkey;
alter table mes.batch_material_actual
  validate constraint batch_material_actual_inventory_claim_ck;
alter table mes.batch_material_actual
  validate constraint batch_material_actual_consumption_outcome_ck;

create index if not exists batch_material_actual_issue_claim_idx
  on mes.batch_material_actual (tenant_id, inventory_issue_movement_id)
  where inventory_issue_movement_id is not null;
create index if not exists batch_material_actual_reversal_claim_idx
  on mes.batch_material_actual (tenant_id, inventory_reversal_movement_id)
  where inventory_reversal_movement_id is not null;
create index if not exists batch_material_actual_correction_claim_idx
  on mes.batch_material_actual (tenant_id, inventory_correction_of_movement_id)
  where inventory_correction_of_movement_id is not null;

create or replace function public.trg_inventory_workspace_row_version()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  new.row_version := old.row_version + 1;
  new.updated_at := now();
  return new;
end;
$$;
comment on function public.trg_inventory_workspace_row_version() is '{"version":1}';

drop trigger if exists trg_inv_stocktake_row_version on public.inv_stocktake;
create trigger trg_inv_stocktake_row_version
before update on public.inv_stocktake
for each row execute function public.trg_inventory_workspace_row_version();

drop trigger if exists trg_inv_stocktake_line_row_version on public.inv_stocktake_line;
create trigger trg_inv_stocktake_line_row_version
before update on public.inv_stocktake_line
for each row execute function public.trg_inventory_workspace_row_version();

alter table public.inv_stocktake enable row level security;
alter table public.inv_stocktake_line enable row level security;
alter table public.inv_stocktake_count_entry enable row level security;

drop policy if exists inv_stocktake_tenant_select on public.inv_stocktake;
create policy inv_stocktake_tenant_select on public.inv_stocktake
for select to service_role
using (true);
drop policy if exists inv_stocktake_line_tenant_select on public.inv_stocktake_line;
create policy inv_stocktake_line_tenant_select on public.inv_stocktake_line
for select to service_role
using (true);
drop policy if exists inv_stocktake_count_tenant_select on public.inv_stocktake_count_entry;
create policy inv_stocktake_count_tenant_select on public.inv_stocktake_count_entry
for select to service_role
using (true);

revoke all on public.inv_stocktake from public, anon, authenticated;
revoke all on public.inv_stocktake_line from public, anon, authenticated;
revoke all on public.inv_stocktake_count_entry from public, anon, authenticated;
grant all on public.inv_stocktake to service_role;
grant all on public.inv_stocktake_line to service_role;
grant all on public.inv_stocktake_count_entry to service_role;

comment on table public.inv_stocktake is
  'Audited full-site raw-material stocktake header and movement-freeze lifecycle.';
comment on table public.inv_stocktake_line is
  'Immutable stocktake position snapshot with separate latest and accepted count state.';
comment on table public.inv_stocktake_count_entry is
  'Insert-only blind count rounds for one stocktake position.';
