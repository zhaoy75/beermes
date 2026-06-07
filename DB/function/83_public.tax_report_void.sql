create or replace function public.tax_report_void(
  p_tax_report_id uuid,
  p_reason text
)
returns uuid
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_current public.tax_reports%rowtype;
  v_reason text;
  v_blocking_report text;
begin
  if p_tax_report_id is null then
    raise exception 'TRV001: p_tax_report_id is required';
  end if;

  v_reason := nullif(btrim(coalesce(p_reason, '')), '');
  if v_reason is null then
    raise exception 'TRV001: cancellation reason is required';
  end if;

  v_tenant := public._assert_tenant();

  select *
    into v_current
  from public.tax_reports r
  where r.tenant_id = v_tenant
    and r.id = p_tax_report_id
  for update;

  if not found then
    raise exception 'TRV002: tax report not found';
  end if;

  if v_current.status not in ('submitted', 'approved') then
    raise exception 'TRV003: only submitted or approved tax reports can be cancelled';
  end if;

  with recursive descendants as (
    select child.id, child.status, child.tax_year, child.tax_month, child.declaration_type, child.amendment_no
    from public.tax_reports child
    where child.tenant_id = v_tenant
      and child.previous_report_id = p_tax_report_id
    union all
    select child.id, child.status, child.tax_year, child.tax_month, child.declaration_type, child.amendment_no
    from public.tax_reports child
    join descendants parent
      on parent.id = child.previous_report_id
    where child.tenant_id = v_tenant
  )
  select format('%s %s/%s #%s',
                d.status,
                d.tax_year,
                lpad(d.tax_month::text, 2, '0'),
                coalesce(d.amendment_no::text, '-'))
    into v_blocking_report
  from descendants d
  where d.status <> 'voided'
  order by d.amendment_no desc nulls last
  limit 1;

  if v_blocking_report is not null then
    raise exception 'TRV004: cancel the latest active amended report first (%)', v_blocking_report;
  end if;

  update public.tax_reports r
     set status = 'voided',
         voided_at = now(),
         voided_by = auth.uid(),
         void_reason = v_reason,
         void_source = 'tax_report_void',
         updated_at = now()
   where r.tenant_id = v_tenant
     and r.id = p_tax_report_id;

  if v_current.declaration_type = 'amended' then
    update public.tax_batch_corrections c
       set status = 'approved',
           used_report_id = null,
           used_at = null,
           updated_by = auth.uid(),
           updated_at = now()
     where c.tenant_id = v_tenant
       and c.status = 'used'
       and c.used_report_id = p_tax_report_id;
  end if;

  begin
    perform audit_internal.record_business_event(jsonb_build_object(
      'tenant_id', v_tenant,
      'tenant_scope', 'tenant',
      'action', 'tax_report.void',
      'action_group', 'tax_report',
      'action_kind', 'void',
      'severity', 'warning',
      'source_name', 'public.tax_report_void',
      'status', 'success',
      'target_type', 'tax_report',
      'target_id', p_tax_report_id::text,
      'target_label', format('%s-%s voided', v_current.tax_year, lpad(v_current.tax_month::text, 2, '0')),
      'business_period', format('%s-%s', v_current.tax_year, lpad(v_current.tax_month::text, 2, '0')),
      'change_summary', jsonb_build_object(
        'previous_status', v_current.status,
        'new_status', 'voided',
        'reason', v_reason,
        'declaration_type', v_current.declaration_type
      )
    ));
  exception
    when others then null;
  end;

  return p_tax_report_id;
end;
$$;
comment on function public.tax_report_void(uuid, text) is '{"version":2}';
