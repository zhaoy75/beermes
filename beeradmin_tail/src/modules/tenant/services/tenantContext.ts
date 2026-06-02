import { supabase } from '@/lib/supabase'

export type TenantRole = 'owner' | 'admin' | 'editor' | 'viewer'

export type TenantContext = {
  userId: string
  tenantId: string | null
  isSystemAdmin: boolean
}

export type TenantContextValidation = TenantContext & {
  valid: boolean
  isMember: boolean
  isTenantAdmin: boolean
  reason: 'ok' | 'missing_user' | 'missing_tenant' | 'stale_tenant' | 'tenant_not_found'
}

export async function getCurrentTenantContext() {
  const { data, error } = await supabase.auth.getUser()
  if (error || !data.user?.id) {
    throw error ?? new Error('Unable to resolve current user.')
  }

  return {
    userId: data.user.id,
    tenantId: typeof data.user.app_metadata?.tenant_id === 'string'
      ? data.user.app_metadata.tenant_id
      : null,
    isSystemAdmin: Boolean(
      data.user.app_metadata?.is_system_admin || data.user.app_metadata?.system_role,
    ),
  }
}

export async function validateSelectedTenantContext(options: { requireTenant?: boolean } = {}) {
  const { data, error } = await supabase.auth.getUser()
  if (error || !data.user?.id) {
    return {
      valid: false,
      userId: '',
      tenantId: null,
      isSystemAdmin: false,
      isMember: false,
      isTenantAdmin: false,
      reason: 'missing_user' as const,
    }
  }

  const userId = data.user.id
  const tenantId = typeof data.user.app_metadata?.tenant_id === 'string'
    ? data.user.app_metadata.tenant_id
    : null
  const isSystemAdmin = Boolean(
    data.user.app_metadata?.is_system_admin || data.user.app_metadata?.system_role,
  )

  if (!tenantId) {
    return {
      valid: !options.requireTenant,
      userId,
      tenantId,
      isSystemAdmin,
      isMember: false,
      isTenantAdmin: false,
      reason: options.requireTenant ? 'missing_tenant' as const : 'ok' as const,
    }
  }

  const { data: membership, error: memberError } = await supabase
    .from('tenant_members')
    .select('role')
    .eq('tenant_id', tenantId)
    .eq('user_id', userId)
    .maybeSingle()

  if (!memberError && membership) {
    const role = membership.role as TenantRole
    return {
      valid: true,
      userId,
      tenantId,
      isSystemAdmin,
      isMember: true,
      isTenantAdmin: role === 'owner' || role === 'admin',
      reason: 'ok' as const,
    }
  }

  if (!isSystemAdmin) {
    return {
      valid: false,
      userId,
      tenantId,
      isSystemAdmin,
      isMember: false,
      isTenantAdmin: false,
      reason: 'stale_tenant' as const,
    }
  }

  const { data: tenant, error: tenantError } = await supabase
    .from('tenants')
    .select('id')
    .eq('id', tenantId)
    .maybeSingle()

  return {
    valid: !tenantError && Boolean(tenant),
    userId,
    tenantId,
    isSystemAdmin,
    isMember: false,
    isTenantAdmin: true,
    reason: !tenantError && tenant ? 'ok' as const : 'tenant_not_found' as const,
  }
}

export async function isCurrentUserTenantAdmin() {
  const ctx = await getCurrentTenantContext()
  if (!ctx.tenantId) return false
  if (ctx.isSystemAdmin) {
    const validation = await validateSelectedTenantContext({ requireTenant: true })
    return validation.valid
  }

  const { data, error } = await supabase
    .from('tenant_members')
    .select('role')
    .eq('tenant_id', ctx.tenantId)
    .eq('user_id', ctx.userId)
    .maybeSingle()

  if (error || !data) return false
  return data.role === 'owner' || data.role === 'admin'
}
