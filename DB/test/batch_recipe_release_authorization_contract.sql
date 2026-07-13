\set ON_ERROR_STOP on

begin;

\ir ../function/11_public.batch_save.sql
\ir ../function/101_public.create_batch_from_recipe_release.sql
\ir ../function/104_public.recipe_process_tree_preview.sql
\ir ../function/105_public.create_batch_from_recipe_tree_release.sql

do $$
declare
  v_definition text;
begin
  select lower(pg_get_functiondef('public.batch_save(uuid,jsonb)'::regprocedure))
    into v_definition;
  if position('manufacturing_site_id' in v_definition) = 0
     or position('v_next_meta - ''manufacturing_site_id'' - ''source_site_id''' in v_definition) = 0
     or obj_description('public.batch_save(uuid,jsonb)'::regprocedure, 'pg_proc') <> '{"version":4}' then
    raise exception 'batch manufacturing-site save contract failed';
  end if;

  select lower(pg_get_functiondef('public.recipe_process_tree_preview(uuid)'::regprocedure))
    into v_definition;
  if position('v_tenant := public._assert_tenant();' in v_definition) = 0
     or position('public._assert_tenant_admin()' in v_definition) > 0
     or obj_description('public.recipe_process_tree_preview(uuid)'::regprocedure, 'pg_proc') <> '{"version":4}' then
    raise exception 'recipe process-tree preview tenant-user authorization contract failed';
  end if;

  select lower(pg_get_functiondef('public.create_batch_from_recipe_release(jsonb)'::regprocedure))
    into v_definition;
  if position('v_tenant := public._assert_tenant();' in v_definition) = 0
     or position('if v_allow_draft then' in v_definition) = 0
     or position('perform public._assert_tenant_admin();' in v_definition) = 0
     or position('for share of r, rv' in v_definition) = 0
     or position('v_selected_version_no' in v_definition) = 0
     or position('manufacturing_site_id = v_manufacturing_site_id' in v_definition) = 0
     or obj_description('public.create_batch_from_recipe_release(jsonb)'::regprocedure, 'pg_proc') <> '{"version":6}' then
    raise exception 'flat recipe release tenant-user authorization contract failed';
  end if;

  select lower(pg_get_functiondef('public.create_batch_from_recipe_tree_release(jsonb)'::regprocedure))
    into v_definition;
  if position('v_tenant := public._assert_tenant();' in v_definition) = 0
     or position('if v_allow_draft then' in v_definition) = 0
     or position('perform public._assert_tenant_admin();' in v_definition) = 0
     or position('v_manufacturing_site_id' in v_definition) = 0
     or obj_description('public.create_batch_from_recipe_tree_release(jsonb)'::regprocedure, 'pg_proc') <> '{"version":10}' then
    raise exception 'tree recipe release tenant-user authorization contract failed';
  end if;

  if has_function_privilege('anon', 'public.recipe_process_tree_preview(uuid)', 'EXECUTE')
     or has_function_privilege('anon', 'public.create_batch_from_recipe_release(jsonb)', 'EXECUTE')
     or has_function_privilege('anon', 'public.create_batch_from_recipe_tree_release(jsonb)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.recipe_process_tree_preview(uuid)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.create_batch_from_recipe_release(jsonb)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.create_batch_from_recipe_tree_release(jsonb)', 'EXECUTE') then
    raise exception 'recipe release execute privilege contract failed';
  end if;
end;
$$;

rollback;
