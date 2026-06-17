-- Update mst_sites tenant/type validation to use registry_def (site_type)
-- Replaces trg_sites_same_tenant_type to reference registry_def instead of mst_site_types

-- DROP FUNCTION public.trg_sites_same_tenant_type();

CREATE OR REPLACE FUNCTION public.trg_sites_same_tenant_type()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  ok boolean;
  zero_uuid constant uuid := '00000000-0000-0000-0000-000000000000'::uuid;
begin
  new.node_kind := upper(coalesce(nullif(trim(new.node_kind), ''), 'SITE'));

  if new.node_kind = 'LOCATION' then
    new.site_type_id := zero_uuid;
    return new;
  end if;

  if new.site_type_id is null or new.site_type_id = zero_uuid then
    raise exception 'mst_sites.site_type_id is invalid or not accessible for tenant';
  end if;

  select exists (
    select 1
    from public.registry_def r
    where r.def_id = new.site_type_id
      and r.kind = 'site_type'
      and r.is_active = true
      and (
        r.scope = 'system'
        or (r.scope in ('tenant','user') and r.owner_id = new.tenant_id)
      )
  )
  into ok;

  if not ok then
    raise exception 'mst_sites.site_type_id is invalid or not accessible for tenant';
  end if;

  return new;
end $function$
;


drop trigger if exists trg_sites_same_tenant_type on public.mst_sites;
create trigger trg_sites_same_tenant_type
before insert or update on public.mst_sites
for each row execute function public.trg_sites_same_tenant_type();
