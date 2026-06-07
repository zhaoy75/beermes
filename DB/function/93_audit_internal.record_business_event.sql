create or replace function audit_internal.record_business_event(p_event jsonb)
returns void
language plpgsql
security definer
set search_path = public, audit_internal
as $$
declare
  v_event jsonb;
begin
  if p_event is null or jsonb_typeof(p_event) <> 'object' then
    return;
  end if;

  v_event := p_event
    || jsonb_build_object(
      'source', 'db_rpc',
      'actor_type', coalesce(nullif(p_event ->> 'actor_type', ''), 'user'),
      'actor_user_id', coalesce(nullif(p_event ->> 'actor_user_id', '')::uuid, auth.uid()),
      'actor_is_system_admin', public.app_is_system_admin()
    );

  perform public.audit_log_write(v_event);
exception
  when others then
    null;
end;
$$;

comment on function audit_internal.record_business_event(jsonb) is '{"version":2}';

revoke all on function audit_internal.record_business_event(jsonb) from public;
revoke execute on function audit_internal.record_business_event(jsonb) from anon;
grant usage on schema audit_internal to authenticated;
grant execute on function audit_internal.record_business_event(jsonb) to authenticated;
grant execute on function audit_internal.record_business_event(jsonb) to service_role;
