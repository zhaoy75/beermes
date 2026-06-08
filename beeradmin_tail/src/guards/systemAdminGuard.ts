import type { RouteLocationNormalized } from 'vue-router'
import { getCurrentTenantContext } from '@/modules/tenant/services/tenantContext'
import { useAuthStore } from '@/stores/auth'

async function isCurrentUserSystemAdmin() {
  try {
    return (await getCurrentTenantContext()).isSystemAdmin
  } catch {
    return false
  }
}

export async function systemAdminGuard(to: RouteLocationNormalized) {
  const auth = useAuthStore()

  if (auth.accessToken === null && auth.userId === null) {
    await auth.bootstrap()
  }

  if (!auth.isAuthed) {
    return { path: '/signin', query: { redirect: to.fullPath } }
  }

  if (auth.isSystemAdmin) return true

  const allowed = await isCurrentUserSystemAdmin()
  if (!allowed) {
    return { path: '/error-404' }
  }

  return true
}
