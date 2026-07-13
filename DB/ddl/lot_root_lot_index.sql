-- Kept separate from lot.sql so production deployment can build the lookup
-- index without holding the normal CREATE INDEX write-blocking lock.
create index concurrently if not exists idx_lot_tenant_root_lot
  on public.lot (tenant_id, root_lot_id)
  where root_lot_id is not null;
