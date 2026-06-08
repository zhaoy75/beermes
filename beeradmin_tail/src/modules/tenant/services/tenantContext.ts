import { supabase } from '@/lib/supabase'

export type TenantRole = 'owner' | 'admin' | 'editor' | 'viewer'

export type TenantContext = {
  userId: string
  email: string | null
  displayName: string | null
  tenantId: string | null
  isSystemAdmin: boolean
  appRole: string | null
  userRole: string | null
  isAppAdmin: boolean
  isUserAdmin: boolean
}

export type TenantContextValidation = TenantContext & {
  valid: boolean
  isMember: boolean
  isTenantAdmin: boolean
  reason: 'ok' | 'missing_user' | 'missing_tenant' | 'stale_tenant' | 'tenant_not_found'
}

export type TenantMembershipContext = {
  userId: string
  tenantId: string
  role: TenantRole | null
  isMember: boolean
  isTenantAdmin: boolean
}

let tenantContextCache: TenantContext | null = null
let tenantContextPromise: Promise<TenantContext> | null = null
const tenantMembershipCache = new Map<string, TenantMembershipContext>()
const tenantMembershipPromises = new Map<string, Promise<TenantMembershipContext>>()

export function clearCurrentTenantContextCache() {
  tenantContextCache = null
  tenantContextPromise = null
  tenantMembershipCache.clear()
  tenantMembershipPromises.clear()
}

export async function getCurrentTenantContext(options: { force?: boolean } = {}) {
  if (!options.force && tenantContextCache) return tenantContextCache
  if (!options.force && tenantContextPromise) return tenantContextPromise

  tenantContextPromise = resolveCurrentTenantContext()
    .then((ctx) => {
      tenantContextCache = ctx
      return ctx
    })
    .finally(() => {
      tenantContextPromise = null
    })

  return tenantContextPromise
}

async function resolveCurrentTenantContext() {
  const { data, error } = await supabase.auth.getUser()
  if (error || !data.user?.id) {
    throw error ?? new Error('Unable to resolve current user.')
  }

  return {
    userId: data.user.id,
    email: data.user.email ?? null,
    displayName: typeof data.user.user_metadata?.name === 'string'
      ? data.user.user_metadata.name
      : null,
    tenantId: typeof data.user.app_metadata?.tenant_id === 'string'
      ? data.user.app_metadata.tenant_id
      : null,
    isSystemAdmin: Boolean(
      data.user.app_metadata?.is_system_admin || data.user.app_metadata?.system_role,
    ),
    appRole: typeof data.user.app_metadata?.role === 'string'
      ? data.user.app_metadata.role
      : null,
    userRole: typeof data.user.user_metadata?.role === 'string'
      ? data.user.user_metadata.role
      : null,
    isAppAdmin: Boolean(data.user.app_metadata?.is_admin),
    isUserAdmin: Boolean(data.user.user_metadata?.is_admin),
  }
}

export async function getCurrentTenantMembership(options: { force?: boolean } = {}) {
  const ctx = await getCurrentTenantContext(options)
  if (!ctx.tenantId) {
    return {
      userId: ctx.userId,
      tenantId: '',
      role: null,
      isMember: false,
      isTenantAdmin: false,
    }
  }

  const key = `${ctx.tenantId}:${ctx.userId}`
  if (!options.force) {
    const cached = tenantMembershipCache.get(key)
    if (cached) return cached
    const pending = tenantMembershipPromises.get(key)
    if (pending) return pending
  }

  const request = resolveCurrentTenantMembership(ctx.userId, ctx.tenantId)
    .then((membership) => {
      tenantMembershipCache.set(key, membership)
      return membership
    })
    .finally(() => {
      tenantMembershipPromises.delete(key)
    })

  tenantMembershipPromises.set(key, request)
  return request
}

async function resolveCurrentTenantMembership(userId: string, tenantId: string) {
  const { data, error } = await supabase
    .from('tenant_members')
    .select('role')
    .eq('tenant_id', tenantId)
    .eq('user_id', userId)
    .maybeSingle()

  const role = !error && typeof data?.role === 'string'
    ? data.role as TenantRole
    : null

  return {
    userId,
    tenantId,
    role,
    isMember: Boolean(role),
    isTenantAdmin: role === 'owner' || role === 'admin',
  }
}

export async function validateSelectedTenantContext(options: { requireTenant?: boolean } = {}) {
  let ctx: TenantContext
  try {
    ctx = await getCurrentTenantContext()
  } catch {
    return {
      valid: false,
      userId: '',
      email: null,
      displayName: null,
      tenantId: null,
      isSystemAdmin: false,
      appRole: null,
      userRole: null,
      isAppAdmin: false,
      isUserAdmin: false,
      isMember: false,
      isTenantAdmin: false,
      reason: 'missing_user' as const,
    }
  }

  const { userId, tenantId, isSystemAdmin } = ctx

  if (!tenantId) {
    return {
      valid: !options.requireTenant,
      userId,
      email: ctx.email,
      displayName: ctx.displayName,
      tenantId,
      isSystemAdmin,
      appRole: ctx.appRole,
      userRole: ctx.userRole,
      isAppAdmin: ctx.isAppAdmin,
      isUserAdmin: ctx.isUserAdmin,
      isMember: false,
      isTenantAdmin: false,
      reason: options.requireTenant ? 'missing_tenant' as const : 'ok' as const,
    }
  }

  const membership = await getCurrentTenantMembership()
  if (membership.isMember) {
    return {
      valid: true,
      userId,
      email: ctx.email,
      displayName: ctx.displayName,
      tenantId,
      isSystemAdmin,
      appRole: ctx.appRole,
      userRole: ctx.userRole,
      isAppAdmin: ctx.isAppAdmin,
      isUserAdmin: ctx.isUserAdmin,
      isMember: true,
      isTenantAdmin: membership.isTenantAdmin,
      reason: 'ok' as const,
    }
  }

  if (!isSystemAdmin) {
    return {
      valid: false,
      userId,
      email: ctx.email,
      displayName: ctx.displayName,
      tenantId,
      isSystemAdmin,
      appRole: ctx.appRole,
      userRole: ctx.userRole,
      isAppAdmin: ctx.isAppAdmin,
      isUserAdmin: ctx.isUserAdmin,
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
    email: ctx.email,
    displayName: ctx.displayName,
    tenantId,
    isSystemAdmin,
    appRole: ctx.appRole,
    userRole: ctx.userRole,
    isAppAdmin: ctx.isAppAdmin,
    isUserAdmin: ctx.isUserAdmin,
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

  return (await getCurrentTenantMembership()).isTenantAdmin
}
