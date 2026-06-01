-- Grant system-admin access to an existing Supabase Auth user.
--
-- Usage:
--   docker exec -i supabase_db_beer psql -v ON_ERROR_STOP=1 -U postgres -d postgres \
--     -v admin_email='admin@example.com' \
--     -v system_role='system_admin' \
--     < scripts/add_system_admin.sql
--
-- Notes:
--   - Create the Auth user first with Supabase Auth UI/Admin API.
--   - The user must refresh their session or sign in again before JWT claims update.

\set ON_ERROR_STOP on

\if :{?admin_email}
\else
\echo 'error: admin_email is required. Example: -v admin_email=admin@example.com'
\quit 1
\endif

\if :{?system_role}
\else
\set system_role system_admin
\endif

drop table if exists pg_temp.add_system_admin_input;

create temporary table add_system_admin_input as
select
  lower(trim(:'admin_email')) as email,
  trim(:'system_role') as system_role;

do $$
declare
  v_email text;
  v_role text;
  v_user_count integer;
begin
  select email, system_role
    into v_email, v_role
  from pg_temp.add_system_admin_input;

  if v_email = '' then
    raise exception 'admin_email is required';
  end if;

  if v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'admin_email must be a valid email address: %', v_email;
  end if;

  if v_role = '' then
    raise exception 'system_role is required';
  end if;

  if v_role !~ '^[a-z][a-z0-9_:-]{0,63}$' then
    raise exception 'system_role must start with a lowercase letter and contain only lowercase letters, numbers, _, :, or -';
  end if;

  select count(*)
    into v_user_count
  from auth.users
  where lower(email) = v_email;

  if v_user_count = 0 then
    raise exception 'No Supabase Auth user found for email: %', v_email;
  end if;

  if v_user_count > 1 then
    raise exception 'Multiple Supabase Auth users found for email: %', v_email;
  end if;

  update auth.users
  set
    raw_app_meta_data =
      coalesce(raw_app_meta_data, '{}'::jsonb)
      || jsonb_build_object(
        'is_system_admin', true,
        'system_role', v_role
      ),
    updated_at = now()
  where lower(email) = v_email;
end $$;

select
  id,
  email,
  raw_app_meta_data ->> 'is_system_admin' as is_system_admin,
  raw_app_meta_data ->> 'system_role' as system_role,
  updated_at
from auth.users
where lower(email) = (select email from pg_temp.add_system_admin_input);

drop table pg_temp.add_system_admin_input;
