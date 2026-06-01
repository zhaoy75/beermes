import { defineStore } from 'pinia'
import {
  createSystemAdminTenant,
  getSystemAdminTenantDetail,
  inviteSystemAdminTenantAdmin,
  listSystemAdminTenants,
  type SystemAdminCreateTenantResult,
  type SystemAdminInviteTenantAdminResult,
  type SystemAdminTenantDetail,
  type SystemAdminTenantSummary,
} from '@/modules/system-admin/services/systemAdminService'

type SystemAdminState = {
  tenants: SystemAdminTenantSummary[]
  currentTenant: SystemAdminTenantDetail | null
  tenantNotice: SystemAdminTenantNotice | null
  loading: boolean
  saving: boolean
  error: string
}

type SystemAdminTenantNotice = {
  tenantId: string
  kind: 'success' | 'warning'
  message: string
}

export const useSystemAdminStore = defineStore('systemAdmin', {
  state: (): SystemAdminState => ({
    tenants: [],
    currentTenant: null,
    tenantNotice: null,
    loading: false,
    saving: false,
    error: '',
  }),
  actions: {
    async loadTenants() {
      this.loading = true
      this.error = ''
      try {
        this.tenants = await listSystemAdminTenants()
      } catch (err) {
        this.error = err instanceof Error ? err.message : 'Failed to load tenants.'
      } finally {
        this.loading = false
      }
    },

    async loadTenantDetail(tenantId: string) {
      this.loading = true
      this.error = ''
      try {
        this.currentTenant = await getSystemAdminTenantDetail(tenantId)
      } catch (err) {
        this.currentTenant = null
        this.error = err instanceof Error ? err.message : 'Failed to load tenant detail.'
      } finally {
        this.loading = false
      }
    },

    setTenantNotice(notice: SystemAdminTenantNotice) {
      this.tenantNotice = notice
    },

    consumeTenantNotice(tenantId: string) {
      if (this.tenantNotice?.tenantId !== tenantId) return null
      const notice = this.tenantNotice
      this.tenantNotice = null
      return notice
    },

    async createTenant(input: {
      tenantName: string
      adminEmail: string
    }): Promise<SystemAdminCreateTenantResult> {
      this.saving = true
      this.error = ''
      try {
        const result = await createSystemAdminTenant(input)
        await this.loadTenants()
        return result
      } catch (err) {
        throw err
      } finally {
        this.saving = false
      }
    },

    async inviteTenantAdmin(input: {
      tenantId: string
      adminEmail: string
      role?: 'owner' | 'admin'
    }): Promise<SystemAdminInviteTenantAdminResult> {
      this.saving = true
      this.error = ''
      try {
        const result = await inviteSystemAdminTenantAdmin(input)
        await this.loadTenantDetail(input.tenantId)
        return result
      } catch (err) {
        throw err
      } finally {
        this.saving = false
      }
    },
  },
})
