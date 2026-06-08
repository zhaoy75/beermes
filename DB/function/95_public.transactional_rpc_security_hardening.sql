alter function public.product_produce(jsonb)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.product_filling(jsonb)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.product_move(jsonb)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.product_move_fast_post(jsonb)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.product_produce_rollback(jsonb)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.product_filling_rollback(jsonb)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.product_move_rollback(jsonb)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.product_unpacking(jsonb)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.inventory_lot_void(uuid, text, uuid)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.domestic_removal_complete(uuid, uuid, text)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

alter function public.batch_step_complete_backflush(uuid, jsonb)
  security definer
  set search_path = public, mes, audit_internal, pg_temp;

revoke execute on function public.product_produce(jsonb) from public, anon;
revoke execute on function public.product_filling(jsonb) from public, anon;
revoke execute on function public.product_move(jsonb) from public, anon;
revoke execute on function public.product_move_fast_post(jsonb) from public, anon;
revoke execute on function public.product_produce_rollback(jsonb) from public, anon;
revoke execute on function public.product_filling_rollback(jsonb) from public, anon;
revoke execute on function public.product_move_rollback(jsonb) from public, anon;
revoke execute on function public.product_unpacking(jsonb) from public, anon;
revoke execute on function public.inventory_lot_void(uuid, text, uuid) from public, anon;
revoke execute on function public.domestic_removal_complete(uuid, uuid, text) from public, anon;
revoke execute on function public.batch_step_complete_backflush(uuid, jsonb) from public, anon;

grant execute on function public.product_produce(jsonb) to authenticated, service_role;
grant execute on function public.product_filling(jsonb) to authenticated, service_role;
grant execute on function public.product_move(jsonb) to authenticated, service_role;
grant execute on function public.product_move_fast_post(jsonb) to authenticated, service_role;
grant execute on function public.product_produce_rollback(jsonb) to authenticated, service_role;
grant execute on function public.product_filling_rollback(jsonb) to authenticated, service_role;
grant execute on function public.product_move_rollback(jsonb) to authenticated, service_role;
grant execute on function public.product_unpacking(jsonb) to authenticated, service_role;
grant execute on function public.inventory_lot_void(uuid, text, uuid) to authenticated, service_role;
grant execute on function public.domestic_removal_complete(uuid, uuid, text) to authenticated, service_role;
grant execute on function public.batch_step_complete_backflush(uuid, jsonb) to authenticated, service_role;
