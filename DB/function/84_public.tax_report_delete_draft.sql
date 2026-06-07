create or replace function public.tax_report_delete_draft(p_tax_report_id uuid)
returns uuid
language plpgsql
security invoker
as $$
declare
  v_tenant uuid;
  v_current public.tax_reports%rowtype;
begin
  if p_tax_report_id is null then
    raise exception 'TRD001: p_tax_report_id is required';
  end if;

  v_tenant := public._assert_tenant();

  select *
    into v_current
  from public.tax_reports r
  where r.tenant_id = v_tenant
    and r.id = p_tax_report_id
  for update;

  if not found then
    raise exception 'TRD002: tax report not found';
  end if;

  if v_current.status not in ('draft', 'stale') then
    raise exception 'TRD003: only draft or stale tax reports can be deleted';
  end if;

  delete from public.tax_batch_corrections c
  where c.tenant_id = v_tenant
    and (
      c.comparison_report_id = p_tax_report_id
      or c.used_report_id = p_tax_report_id
    );

  delete from public.tax_reports r
  where r.tenant_id = v_tenant
    and r.id = p_tax_report_id;

  begin
    perform audit_internal.record_business_event(jsonb_build_object(
      'tenant_id', v_tenant,
      'tenant_scope', 'tenant',
      'action', 'tax_report.delete',
      'action_group', 'tax_report',
      'action_kind', 'delete',
      'severity', 'warning',
      'source_name', 'public.tax_report_delete_draft',
      'status', 'success',
      'target_type', 'tax_report',
      'target_id', p_tax_report_id::text,
      'target_label', format('%s-%s %s', v_current.tax_year, lpad(v_current.tax_month::text, 2, '0'), v_current.status),
      'business_period', format('%s-%s', v_current.tax_year, lpad(v_current.tax_month::text, 2, '0')),
      'change_summary', jsonb_build_object(
        'previous_status', v_current.status,
        'declaration_type', v_current.declaration_type
      )
    ));
  exception
    when others then null;
  end;

  return p_tax_report_id;
end;
$$;
comment on function public.tax_report_delete_draft(uuid) is '{"version":2}';
