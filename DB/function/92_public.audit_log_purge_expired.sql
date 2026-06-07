create or replace function public.audit_log_purge_expired(p_retention_days integer default 400)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_deleted_count integer;
begin
  if p_retention_days is not null and p_retention_days < 365 then
    raise exception 'AUP001: retention_days must be at least 365';
  end if;

  delete from public.audit_logs al
  where al.legal_hold = false
    and al.retain_until < now();

  get diagnostics v_deleted_count = row_count;
  return v_deleted_count;
end;
$$;

comment on function public.audit_log_purge_expired(integer) is '{"version":1}';

revoke all on function public.audit_log_purge_expired(integer) from public;
revoke execute on function public.audit_log_purge_expired(integer) from anon;
revoke execute on function public.audit_log_purge_expired(integer) from authenticated;
grant execute on function public.audit_log_purge_expired(integer) to service_role;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'audit_maintenance') then
    grant execute on function public.audit_log_purge_expired(integer) to audit_maintenance;
  end if;
end $$;
