import { supabase } from '@/lib/supabase'
import { getCurrentTenantContext } from '@/modules/tenant/services/tenantContext'

export type SystemAdminTenantSummary = {
  id: string
  name: string
  tenantCode: string | null
  billingRank: string | null
  industryId: string | null
  industryName: string | null
  status: string | null
  rank: number | null
  createdAt: string | null
  updatedAt: string | null
  ownerCount: number
  userCount: number
}

export type SystemAdminTenantMemberRole = 'owner' | 'admin' | 'editor' | 'viewer'

export type SystemAdminTenantMember = {
  userId: string
  role: SystemAdminTenantMemberRole
  createdAt: string | null
  email: string
  displayName: string
}

export type SystemAdminInvitation = {
  id: string
  email: string
  role: 'owner' | 'admin' | 'editor' | 'viewer'
  status: 'invited' | 'accepted' | 'revoked' | 'expired'
  invitedAt: string | null
}

export type SystemAdminTenantDetail = {
  tenant: SystemAdminTenantSummary
  members: SystemAdminTenantMember[]
  invitations: SystemAdminInvitation[]
}

export type SystemAdminIndustryOption = {
  id: string
  name: string
}

export type SystemAdminInvitationResult = {
  id: string
  status: string
  role: 'owner' | 'admin'
  email: string
  existing?: boolean
}

export type SystemAdminCreateTenantResult = {
  tenant: {
    id: string
    name: string
  }
  invitation: SystemAdminInvitationResult
  emailWarning: string | null
}

export type SystemAdminInviteTenantAdminResult = {
  tenantId: string
  invitation: SystemAdminInvitationResult
  emailWarning: string | null
}

export type SystemAdminUpdateTenantInput = {
  tenantId: string
  tenantName: string
  tenantCode: string | null
  billingRank: string | null
  status: string | null
  rank: number | null
  industryId: string | null
}

export type SystemAdminUpdateTenantResult = {
  tenant: {
    id: string
    name: string
    tenantCode: string | null
    billingRank: string | null
    industryId: string | null
    status: string | null
    rank: number | null
  updatedAt: string | null
  }
}

export type SystemAdminUpdateTenantMemberRoleInput = {
  tenantId: string
  userId: string
  role: SystemAdminTenantMemberRole
}

export type SystemAdminUpdateTenantMemberRoleResult = {
  member: {
    tenantId: string
    userId: string
    role: SystemAdminTenantMemberRole
    createdAt: string | null
  }
}

export type SystemAdminAuditLog = {
  id: string
  occurredAt: string
  recordedAt: string
  tenantId: string | null
  tenantCode: string | null
  tenantName: string | null
  tenantScope: 'tenant' | 'platform' | 'cross_tenant'
  actorType: string
  actorUserId: string | null
  actorEmail: string | null
  actorDisplayName: string | null
  actorTenantRole: string | null
  actorSystemRole: string | null
  actorIsSystemAdmin: boolean
  action: string
  actionGroup: string
  actionKind: string
  severity: string
  source: string
  sourceName: string | null
  status: string
  targetType: string | null
  targetId: string | null
  targetLabel: string | null
  businessDate: string | null
  businessPeriod: string | null
  parentType: string | null
  parentId: string | null
  parentLabel: string | null
  relatedObjects: unknown[]
  requestId: string | null
  correlationId: string
  beforeSummary: Record<string, unknown> | null
  afterSummary: Record<string, unknown> | null
  changeSummary: Record<string, unknown>
  metadata: Record<string, unknown>
  errorCode: string | null
  errorMessage: string | null
  retentionPolicy: string
  retainUntil: string
}

export type SystemAdminAuditLogFilter = {
  tenantId?: string
  tenantScope?: string
  actionGroup?: string
  action?: string
  status?: string
  source?: string
  keyword?: string
  from?: string
  to?: string
  limit?: number
  offset?: number
}

type TenantRow = {
  id: string
  name: string
  tenant_code: string | null
  billing_rank: string | null
  industry_id: string | null
  status: string | null
  rank: number | null
  created_at: string | null
  updated_at: string | null
}

type IndustryRow = {
  industry_id: string
  name: string | null
}

type TenantMemberRow = {
  tenant_id: string
  user_id: string
  role: SystemAdminTenantMemberRole
  created_at: string | null
}

type TenantInvitationRow = {
  id: string
  tenant_id: string
  email: string
  role: 'owner' | 'admin' | 'editor' | 'viewer'
  status: 'invited' | 'accepted' | 'revoked' | 'expired'
  invited_at: string | null
}

type AuditLogRow = {
  id: string
  occurred_at: string
  recorded_at: string
  tenant_id: string | null
  tenant_code: string | null
  tenant_name: string | null
  tenant_scope: 'tenant' | 'platform' | 'cross_tenant'
  actor_type: string
  actor_user_id: string | null
  actor_email: string | null
  actor_display_name: string | null
  actor_tenant_role: string | null
  actor_system_role: string | null
  actor_is_system_admin: boolean
  action: string
  action_group: string
  action_kind: string
  severity: string
  source: string
  source_name: string | null
  status: string
  target_type: string | null
  target_id: string | null
  target_label: string | null
  business_date: string | null
  business_period: string | null
  parent_type: string | null
  parent_id: string | null
  parent_label: string | null
  related_objects: unknown[] | null
  request_id: string | null
  correlation_id: string
  before_summary: Record<string, unknown> | null
  after_summary: Record<string, unknown> | null
  change_summary: Record<string, unknown> | null
  metadata: Record<string, unknown> | null
  error_code: string | null
  error_message: string | null
  retention_policy: string
  retain_until: string
}

function deriveTenantSummary(
  tenant: TenantRow,
  members: TenantMemberRow[],
  industryName: string | null = null,
): SystemAdminTenantSummary {
  return {
    id: tenant.id,
    name: tenant.name,
    tenantCode: tenant.tenant_code,
    billingRank: tenant.billing_rank,
    industryId: tenant.industry_id,
    industryName,
    status: tenant.status,
    rank: tenant.rank,
    createdAt: tenant.created_at,
    updatedAt: tenant.updated_at,
    ownerCount: members.filter((item) => item.role === 'owner').length,
    userCount: members.length,
  }
}

async function loadIndustryNameMap(industryIds: Array<string | null | undefined>) {
  const uniqueIds = Array.from(new Set(industryIds.filter((id): id is string => Boolean(id))))
  if (uniqueIds.length === 0) return new Map<string, string>()

  const { data, error } = await supabase
    .from('industry')
    .select('industry_id, name')
    .in('industry_id', uniqueIds)

  if (error) return new Map<string, string>()

  return new Map(
    ((data ?? []) as IndustryRow[]).map((row) => [row.industry_id, row.name ?? row.industry_id]),
  )
}

export async function listSystemAdminIndustries(): Promise<SystemAdminIndustryOption[]> {
  const { data, error } = await supabase
    .from('industry')
    .select('industry_id, name')
    .order('name', { ascending: true })

  if (error) throw error

  return ((data ?? []) as IndustryRow[]).map((row) => ({
    id: row.industry_id,
    name: row.name ?? row.industry_id,
  }))
}

async function readFunctionErrorMessage(err: unknown) {
  if (!err || typeof err !== 'object') return null
  const context = (err as { context?: unknown }).context
  if (context instanceof Response) {
    try {
      const body = await context.clone().json()
      if (body && typeof body === 'object' && 'error' in body) {
        const message = (body as { error?: unknown }).error
        return typeof message === 'string' ? message : null
      }
    } catch {
      return null
    }
  }
  return null
}

async function invokeSystemAdminAction<T>(
  action: string,
  payload: Record<string, unknown>,
): Promise<T> {
  const { data, error } = await supabase.functions.invoke('system-admin-action', {
    body: { action, payload },
  })
  if (error) {
    const message = await readFunctionErrorMessage(error)
    throw new Error(message ?? error.message)
  }
  if (data && typeof data === 'object' && 'error' in data) {
    throw new Error(String((data as { error?: unknown }).error ?? 'System admin action failed.'))
  }
  return data as T
}

async function resolveUserEmail(userId: string) {
  const ctx = await getCurrentTenantContext()
  if (ctx.userId === userId) return ctx.email ?? ''
  return ''
}

export async function listSystemAdminTenants() {
  const { data: tenantData, error: tenantError } = await supabase
    .from('tenants')
    .select(
      'id, name, tenant_code, billing_rank, industry_id, status, rank, created_at, updated_at',
    )
    .order('created_at', { ascending: false })
  if (tenantError) throw tenantError

  const { data: memberData, error: memberError } = await supabase
    .from('tenant_members')
    .select('tenant_id, user_id, role, created_at')
  if (memberError) throw memberError

  const tenantRows = (tenantData ?? []) as TenantRow[]
  const members = (memberData ?? []) as TenantMemberRow[]
  const industryNames = await loadIndustryNameMap(tenantRows.map((row) => row.industry_id))

  return tenantRows.map((tenant) =>
    deriveTenantSummary(
      tenant,
      members.filter((item) => item.tenant_id === tenant.id),
      tenant.industry_id ? (industryNames.get(tenant.industry_id) ?? null) : null,
    ),
  )
}

export async function getSystemAdminTenantDetail(
  tenantId: string,
): Promise<SystemAdminTenantDetail> {
  const { data: tenantData, error: tenantError } = await supabase
    .from('tenants')
    .select(
      'id, name, tenant_code, billing_rank, industry_id, status, rank, created_at, updated_at',
    )
    .eq('id', tenantId)
    .maybeSingle()
  if (tenantError) throw tenantError
  if (!tenantData) throw new Error('Tenant not found.')
  const tenantRow = tenantData as TenantRow

  const { data: memberData, error: memberError } = await supabase
    .from('tenant_members')
    .select('tenant_id, user_id, role, created_at')
    .eq('tenant_id', tenantId)
  if (memberError) throw memberError

  const { data: invitationData, error: invitationError } = await supabase
    .from('tenant_invitations')
    .select('id, tenant_id, email, role, status, invited_at')
    .eq('tenant_id', tenantId)
    .in('status', ['invited', 'accepted', 'revoked', 'expired'])

  if (invitationError) throw invitationError
  const invitations = ((invitationData ?? []) as TenantInvitationRow[]).map((row) => ({
    id: row.id,
    email: row.email,
    role: row.role,
    status: row.status,
    invitedAt: row.invited_at,
  }))

  const members = await Promise.all(
    ((memberData ?? []) as TenantMemberRow[]).map(async (row) => {
      const email = await resolveUserEmail(row.user_id)
      return {
        userId: row.user_id,
        role: row.role,
        createdAt: row.created_at,
        email,
        displayName: email ? email.split('@')[0] : `user-${row.user_id.slice(0, 8)}`,
      }
    }),
  )

  const industryNames = await loadIndustryNameMap([tenantRow.industry_id])

  return {
    tenant: deriveTenantSummary(
      tenantRow,
      (memberData ?? []) as TenantMemberRow[],
      tenantRow.industry_id ? (industryNames.get(tenantRow.industry_id) ?? null) : null,
    ),
    members,
    invitations,
  }
}

export async function createSystemAdminTenant(input: {
  tenantName: string
  adminEmail: string
}): Promise<SystemAdminCreateTenantResult> {
  const data = await invokeSystemAdminAction<{
    tenant: { id: string; name: string }
    invitation: SystemAdminInvitationResult
    email_warning?: string | null
  }>('create_tenant', {
    tenant_name: input.tenantName,
    admin_email: input.adminEmail,
  })

  return {
    tenant: data.tenant,
    invitation: data.invitation,
    emailWarning: data.email_warning ?? null,
  }
}

export async function inviteSystemAdminTenantAdmin(input: {
  tenantId: string
  adminEmail: string
  role?: 'owner' | 'admin'
}): Promise<SystemAdminInviteTenantAdminResult> {
  const data = await invokeSystemAdminAction<{
    tenant_id: string
    invitation: SystemAdminInvitationResult
    email_warning?: string | null
  }>('invite_tenant_admin', {
    tenant_id: input.tenantId,
    admin_email: input.adminEmail,
    role: input.role ?? 'admin',
  })

  return {
    tenantId: data.tenant_id,
    invitation: data.invitation,
    emailWarning: data.email_warning ?? null,
  }
}

export async function updateSystemAdminTenant(
  input: SystemAdminUpdateTenantInput,
): Promise<SystemAdminUpdateTenantResult> {
  const data = await invokeSystemAdminAction<{
    tenant: TenantRow
  }>('update_tenant', {
    tenant_id: input.tenantId,
    tenant_name: input.tenantName,
    tenant_code: input.tenantCode,
    billing_rank: input.billingRank,
    status: input.status,
    rank: input.rank,
    industry_id: input.industryId,
  })

  return {
    tenant: {
      id: data.tenant.id,
      name: data.tenant.name,
      tenantCode: data.tenant.tenant_code ?? null,
      billingRank: data.tenant.billing_rank ?? null,
      industryId: data.tenant.industry_id ?? null,
      status: data.tenant.status ?? null,
      rank: data.tenant.rank ?? null,
      updatedAt: data.tenant.updated_at ?? null,
    },
  }
}

export async function updateSystemAdminTenantMemberRole(
  input: SystemAdminUpdateTenantMemberRoleInput,
): Promise<SystemAdminUpdateTenantMemberRoleResult> {
  const data = await invokeSystemAdminAction<{
    member: TenantMemberRow
  }>('update_tenant_member_role', {
    tenant_id: input.tenantId,
    user_id: input.userId,
    role: input.role,
  })

  return {
    member: {
      tenantId: data.member.tenant_id,
      userId: data.member.user_id,
      role: data.member.role,
      createdAt: data.member.created_at,
    },
  }
}

export async function listSystemAdminAuditLogs(
  filter: SystemAdminAuditLogFilter = {},
): Promise<SystemAdminAuditLog[]> {
  const payload = Object.fromEntries(
    Object.entries(filter).filter(([, value]) => value !== undefined && value !== null && value !== ''),
  )
  const { data, error } = await supabase.rpc('audit_log_list', { p_filter: payload })
  if (error) throw error

  return ((data ?? []) as AuditLogRow[]).map((row) => ({
    id: row.id,
    occurredAt: row.occurred_at,
    recordedAt: row.recorded_at,
    tenantId: row.tenant_id,
    tenantCode: row.tenant_code,
    tenantName: row.tenant_name,
    tenantScope: row.tenant_scope,
    actorType: row.actor_type,
    actorUserId: row.actor_user_id,
    actorEmail: row.actor_email,
    actorDisplayName: row.actor_display_name,
    actorTenantRole: row.actor_tenant_role,
    actorSystemRole: row.actor_system_role,
    actorIsSystemAdmin: row.actor_is_system_admin,
    action: row.action,
    actionGroup: row.action_group,
    actionKind: row.action_kind,
    severity: row.severity,
    source: row.source,
    sourceName: row.source_name,
    status: row.status,
    targetType: row.target_type,
    targetId: row.target_id,
    targetLabel: row.target_label,
    businessDate: row.business_date,
    businessPeriod: row.business_period,
    parentType: row.parent_type,
    parentId: row.parent_id,
    parentLabel: row.parent_label,
    relatedObjects: row.related_objects ?? [],
    requestId: row.request_id,
    correlationId: row.correlation_id,
    beforeSummary: row.before_summary,
    afterSummary: row.after_summary,
    changeSummary: row.change_summary ?? {},
    metadata: row.metadata ?? {},
    errorCode: row.error_code,
    errorMessage: row.error_message,
    retentionPolicy: row.retention_policy,
    retainUntil: row.retain_until,
  }))
}
