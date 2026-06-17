import { defineStore } from 'pinia'
import {
  createSystemAdminTenant,
  getSystemAdminTenantDetail,
  inviteSystemAdminTenantAdmin,
  listSystemAdminIndustries,
  listSystemAdminTenants,
  updateSystemAdminTenantMemberRole,
  updateSystemAdminTenant,
  type SystemAdminCreateTenantResult,
  type SystemAdminInviteTenantAdminResult,
  type SystemAdminIndustryOption,
  type SystemAdminTenantDetail,
  type SystemAdminTenantMemberRole,
  type SystemAdminTenantSummary,
  type SystemAdminUpdateTenantMemberRoleInput,
  type SystemAdminUpdateTenantMemberRoleResult,
  type SystemAdminUpdateTenantInput,
  type SystemAdminUpdateTenantResult,
} from '@/modules/system-admin/services/systemAdminService'

type SystemAdminState = {
  tenants: SystemAdminTenantSummary[]
  currentTenant: SystemAdminTenantDetail | null
  industries: SystemAdminIndustryOption[]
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
    industries: [],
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

    async loadIndustries() {
      try {
        this.industries = await listSystemAdminIndustries()
      } catch {
        this.industries = []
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

    async updateTenant(input: SystemAdminUpdateTenantInput): Promise<SystemAdminUpdateTenantResult> {
      this.saving = true
      this.error = ''
      try {
        const result = await updateSystemAdminTenant(input)
        await Promise.all([this.loadTenants(), this.loadTenantDetail(input.tenantId)])
        return result
      } catch (err) {
        throw err
      } finally {
        this.saving = false
      }
    },

    async updateTenantMemberRole(
      input: SystemAdminUpdateTenantMemberRoleInput,
    ): Promise<SystemAdminUpdateTenantMemberRoleResult> {
      this.saving = true
      this.error = ''
      try {
        const result = await updateSystemAdminTenantMemberRole(input)
        await Promise.all([this.loadTenants(), this.loadTenantDetail(input.tenantId)])
        return result
      } catch (err) {
        throw err
      } finally {
        this.saving = false
      }
    },
  },
})

export type { SystemAdminTenantMemberRole }
