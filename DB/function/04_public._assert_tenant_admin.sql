create or replace function public._assert_tenant_admin()
returns uuid
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_role text;
  v_is_admin_text text;
  v_is_tenant_member_admin boolean := false;
begin
  v_tenant := public._assert_tenant();
  v_role := lower(coalesce(auth.jwt() -> 'app_metadata' ->> 'role', ''));
  v_is_admin_text := lower(coalesce(auth.jwt() -> 'app_metadata' ->> 'is_admin', 'false'));

  if to_regclass('public.tenant_members') is not null and auth.uid() is not null then
    select exists (
      select 1
      from public.tenant_members tm
      where tm.tenant_id = v_tenant
        and tm.user_id = auth.uid()
        and tm.role::text in ('owner', 'admin')
    )
    into v_is_tenant_member_admin;
  end if;

  if v_is_tenant_member_admin
     or v_role in ('owner', 'admin', 'tenant_admin')
     or v_is_admin_text in ('true', '1', 'yes', 'y') then
    return v_tenant;
  end if;

  raise exception 'BAD004: tenant admin role is required';
end;
$$;
comment on function public._assert_tenant_admin() is '{"version":1}';
