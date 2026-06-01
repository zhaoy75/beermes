import { supabase } from '@/lib/supabase'

export type SystemAdminTenantSummary = {
  id: string
  name: string
  tenantCode: string | null
  createdAt: string | null
  ownerCount: number
  userCount: number
}

export type SystemAdminTenantMember = {
  userId: string
  role: 'owner' | 'admin' | 'editor' | 'viewer'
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

type TenantRow = {
  id: string
  name: string
  created_at: string | null
}

type TenantMemberRow = {
  tenant_id: string
  user_id: string
  role: 'owner' | 'admin' | 'editor' | 'viewer'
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

function deriveTenantSummary(tenant: TenantRow, members: TenantMemberRow[]): SystemAdminTenantSummary {
  return {
    id: tenant.id,
    name: tenant.name,
    tenantCode: null,
    createdAt: tenant.created_at,
    ownerCount: members.filter((item) => item.role === 'owner').length,
    userCount: members.length,
  }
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

async function invokeSystemAdminAction<T>(action: string, payload: Record<string, unknown>): Promise<T> {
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
  const { data } = await supabase.auth.getUser()
  if (data.user?.id === userId) return data.user.email ?? ''
  return ''
}

export async function listSystemAdminTenants() {
  const { data: tenantData, error: tenantError } = await supabase
    .from('tenants')
    .select('id, name, created_at')
    .order('created_at', { ascending: false })
  if (tenantError) throw tenantError

  const { data: memberData, error: memberError } = await supabase
    .from('tenant_members')
    .select('tenant_id, user_id, role, created_at')
  if (memberError) throw memberError

  const members = (memberData ?? []) as TenantMemberRow[]
  return ((tenantData ?? []) as TenantRow[]).map((tenant) =>
    deriveTenantSummary(
      tenant,
      members.filter((item) => item.tenant_id === tenant.id),
    ),
  )
}

export async function getSystemAdminTenantDetail(tenantId: string): Promise<SystemAdminTenantDetail> {
  const { data: tenantData, error: tenantError } = await supabase
    .from('tenants')
    .select('id, name, created_at')
    .eq('id', tenantId)
    .maybeSingle()
  if (tenantError) throw tenantError
  if (!tenantData) throw new Error('Tenant not found.')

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

  return {
    tenant: deriveTenantSummary(tenantData as TenantRow, (memberData ?? []) as TenantMemberRow[]),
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
