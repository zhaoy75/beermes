create or replace function public.tenant_member_meta_update(p_meta jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tenant uuid;
  v_user uuid;
  v_meta jsonb;
begin
  v_tenant := public._assert_tenant();
  v_user := auth.uid();

  if v_user is null then
    raise exception 'TMU001: authenticated user is required';
  end if;

  if p_meta is null or jsonb_typeof(p_meta) <> 'object' then
    raise exception 'TMU002: meta must be a JSON object';
  end if;

  update public.tenant_members tm
     set meta = p_meta
   where tm.tenant_id = v_tenant
     and tm.user_id = v_user
  returning tm.meta into v_meta;

  if v_meta is null then
    raise exception 'TMU003: tenant membership was not found';
  end if;

  return v_meta;
end;
$$;

comment on function public.tenant_member_meta_update(jsonb) is '{"version":1}';

revoke all on function public.tenant_member_meta_update(jsonb) from public;
grant execute on function public.tenant_member_meta_update(jsonb) to authenticated;
