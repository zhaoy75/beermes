// src/stores/auth.ts
import { defineStore } from 'pinia'
import { supabase } from '../lib/supabase'
import { validateSelectedTenantContext as validateTenantContext } from '@/modules/tenant/services/tenantContext'
import { useRuleengineLabelsStore } from './ruleengineLabels'

let authListenerSet = false

type AuthState = {
  accessToken: string | null
  userId: string | null
  email: string | null
  username: string | null  // optional display name
  tenantId: string | null
  tenantName: string | null
  tenantCode: string | null
  systemRole: string | null
  isSystemAdmin: boolean
}

type SetTenantResult = {
  ok: boolean
  tenant_id: string | null
  tenant: {
    id: string
    name: string
    tenant_code: string | null
  } | null
  mode: 'member' | 'system_admin' | 'cleared' | 'none'
}

function applySession(target: AuthState, session: {
  access_token: string
  user: {
    id: string
    email?: string | null
    user_metadata?: Record<string, unknown>
    app_metadata?: Record<string, unknown>
  }
} | null) {
  target.accessToken = session?.access_token ?? null
  target.userId = session?.user?.id ?? null
  target.email = session?.user?.email ?? null
  target.username = typeof session?.user?.user_metadata?.username === 'string'
    ? session.user.user_metadata.username
    : null
  const nextTenantId = typeof session?.user?.app_metadata?.tenant_id === 'string'
    ? session.user.app_metadata.tenant_id
    : null
  if (target.tenantId !== nextTenantId) {
    target.tenantName = null
    target.tenantCode = null
  }
  target.tenantId = nextTenantId
  target.systemRole = typeof session?.user?.app_metadata?.system_role === 'string'
    ? session.user.app_metadata.system_role
    : null
  target.isSystemAdmin = Boolean(
    session?.user?.app_metadata?.is_system_admin ||
    session?.user?.app_metadata?.system_role,
  )
}

async function recordLoginAudit() {
  try {
    const { error } = await supabase.functions.invoke('auth-audit', {
      body: { event: 'login' },
    })
    if (error) console.warn('auth-audit failed during sign-in', error)
  } catch (err) {
    console.warn('auth-audit failed during sign-in', err)
  }
}

export const useAuthStore = defineStore('auth', {
  state: (): AuthState => ({
    accessToken: null,
    userId: null,
    email: null,
    username: null,
    tenantId: null,
    tenantName: null,
    tenantCode: null,
    systemRole: null,
    isSystemAdmin: false,
  }),
  getters: {
    isAuthed: (s) => !!s.accessToken && !!s.userId,
  },
  actions: {
    async loadRuleengineLabelsIfAuthed(force = false) {
      if (!this.accessToken || !this.userId) return
      try {
        await useRuleengineLabelsStore().loadLabels({ tenantId: this.tenantId, force })
      } catch (err) {
        console.warn('ruleengine label cache load failed', err)
      }
    },

    async refreshAuthSession() {
      const { data, error } = await supabase.auth.refreshSession()
      if (error) throw error
      applySession(this, data.session)
      await this.loadSelectedTenantMetadata()
      await this.loadRuleengineLabelsIfAuthed(true)
      return data.session
    },

    async setTenantContext(tenantId: string) {
      const { data, error } = await supabase.functions.invoke('set-tenant', {
        body: { tenant_id: tenantId },
      })
      if (error) throw error
      await this.refreshAuthSession()
      const result = data as SetTenantResult
      this.tenantName = result.tenant?.name ?? this.tenantName
      this.tenantCode = result.tenant?.tenant_code ?? this.tenantCode
      return result
    },

    async clearTenantContext() {
      const { data, error } = await supabase.functions.invoke('set-tenant', {
        body: { clear_tenant: true },
      })
      if (error) throw error
      await this.refreshAuthSession()
      this.tenantName = null
      this.tenantCode = null
      return data as SetTenantResult
    },

    async loadSelectedTenantMetadata() {
      if (!this.tenantId) {
        this.tenantName = null
        this.tenantCode = null
        return
      }
      try {
        const { data, error } = await supabase
          .from('tenants')
          .select('name, tenant_code')
          .eq('id', this.tenantId)
          .maybeSingle()
        if (error || !data) return
        this.tenantName = typeof data.name === 'string' ? data.name : null
        this.tenantCode = typeof data.tenant_code === 'string' ? data.tenant_code : null
      } catch {
        this.tenantName = null
        this.tenantCode = null
      }
    },

    async validateSelectedTenantContext(options: { requireTenant?: boolean } = {}) {
      if (!this.accessToken || !this.userId) return false
      const validation = await validateTenantContext(options)
      if (validation.valid) return true

      if (validation.reason === 'stale_tenant') {
        const { error } = await supabase.functions.invoke('set-tenant', { body: {} })
        if (error) {
          return false
        }
        await this.refreshAuthSession()
        const refreshed = await validateTenantContext(options)
        return refreshed.valid
      }

      return false
    },

    async signIn(email: string, password: string) {
      const { data, error } = await supabase.auth.signInWithPassword({ email, password })
      if (error) throw error

      const { error: tenantError } = await supabase.functions.invoke('set-tenant', { body: {} })
      if (tenantError) {
        // Allow users with preassigned system scope to continue even if no tenant is resolved here.
        console.warn('set-tenant failed during sign-in', tenantError)
      }

      const refreshed = await supabase.auth.refreshSession()
      const session = refreshed.data.session ?? data.session
      applySession(this, session)
      await this.validateSelectedTenantContext()
      await recordLoginAudit()
      await this.loadRuleengineLabelsIfAuthed(true)
      return data
    },

    async signOut() {
      const { error } = await supabase.auth.signOut()
      if (error) throw error
      useRuleengineLabelsStore().clearLabels()
      this.$reset()
    },

    // Call at app start to sync with Supabase session
    async bootstrap() {
      const { data } = await supabase.auth.getSession()
      applySession(this, data.session)
      await this.validateSelectedTenantContext()
      await this.loadSelectedTenantMetadata()
      await this.loadRuleengineLabelsIfAuthed(true)

      // Keep Pinia in sync on auth events (token refresh, sign-in, sign-out)
      if (authListenerSet) return
      authListenerSet = true
      supabase.auth.onAuthStateChange((_event, sess) => {
        if (!sess) {
          useRuleengineLabelsStore().clearLabels()
          this.$reset()
          const path = window.location.pathname
          if (path !== '/signin' && path !== '/accept-invite' && path !== '/reset-password') {
            const redirect = encodeURIComponent(window.location.pathname + window.location.search + window.location.hash)
            window.location.assign(`/signin?redirect=${redirect}`)
          }
          return
        }
        applySession(this, sess)
        void this.loadSelectedTenantMetadata()
        void this.loadRuleengineLabelsIfAuthed()
      })
    },
  },
  persist: {
    key: 'auth',
    storage: window.localStorage,
  },
})
