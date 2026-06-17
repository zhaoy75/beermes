<template>
  <SystemAdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />

    <div v-if="store.loading" class="text-sm text-gray-500 dark:text-gray-400">
      {{ t('common.loading') }}
    </div>
    <div
      v-else-if="store.error"
      class="rounded-lg bg-red-50 px-4 py-3 text-sm text-red-700 dark:bg-red-900/20 dark:text-red-300"
    >
      {{ store.error }}
    </div>
    <template v-else-if="detail">
      <div
        v-if="createNotice"
        :class="[
          'mb-4 rounded-lg px-4 py-3 text-sm',
          createNotice.kind === 'warning'
            ? 'bg-amber-50 text-amber-800 dark:bg-amber-900/20 dark:text-amber-200'
            : 'bg-emerald-50 text-emerald-700 dark:bg-emerald-900/20 dark:text-emerald-300',
        ]"
      >
        {{ createNotice.message }}
      </div>

      <section
        class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900"
      >
        <div class="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
          <div>
            <div class="flex items-center gap-3">
              <h3 class="text-lg font-semibold text-gray-900 dark:text-white">
                {{ detail.tenant.name }}
              </h3>
            </div>
            <p class="mt-2 text-sm text-gray-500 dark:text-gray-400">
              {{ t('systemAdmin.pages.tenantDetail.subtitle') }}
            </p>
          </div>
          <div class="flex flex-wrap items-start justify-end gap-4 text-sm">
            <router-link
              :to="`/system-admin/tenants/${tenantId}/edit`"
              class="inline-flex h-10 items-center justify-center rounded-lg border border-gray-300 px-4 text-sm font-medium text-gray-700 hover:bg-gray-50 dark:border-gray-700 dark:text-gray-300 dark:hover:bg-gray-800"
            >
              {{ t('systemAdmin.actions.editTenant') }}
            </router-link>
            <button
              type="button"
              :disabled="switchingTenant"
              class="inline-flex h-10 items-center justify-center rounded-lg bg-emerald-600 px-4 text-sm font-medium text-white hover:bg-emerald-700 disabled:cursor-not-allowed disabled:bg-emerald-300"
              @click="viewAsTenant"
            >
              {{
                switchingTenant
                  ? t('systemAdmin.actions.switchingTenant')
                  : t('systemAdmin.actions.viewAsTenant')
              }}
            </button>
            <div>
              <div class="text-xs text-gray-500 dark:text-gray-400">
                {{ t('systemAdmin.fields.users') }}
              </div>
              <div class="mt-1 font-semibold text-gray-900 dark:text-white">
                {{ detail.tenant.userCount }}
              </div>
            </div>
            <div>
              <div class="text-xs text-gray-500 dark:text-gray-400">
                {{ t('systemAdmin.fields.owners') }}
              </div>
              <div class="mt-1 font-semibold text-gray-900 dark:text-white">
                {{ detail.tenant.ownerCount }}
              </div>
            </div>
          </div>
        </div>
        <dl
          class="mt-5 grid gap-x-6 gap-y-4 border-t border-gray-100 pt-5 text-sm dark:border-gray-800 sm:grid-cols-2 xl:grid-cols-4"
        >
          <div v-for="item in tenantMetaItems" :key="item.key">
            <dt class="text-xs text-gray-500 dark:text-gray-400">{{ item.label }}</dt>
            <dd
              class="mt-1 flex items-center gap-2 break-words font-medium text-gray-900 dark:text-white"
            >
              <code v-if="item.copyable" class="min-w-0 break-all font-mono text-xs">
                {{ item.value }}
              </code>
              <span v-else>{{ item.value }}</span>
              <button
                v-if="item.copyable"
                type="button"
                class="inline-flex h-6 w-6 shrink-0 items-center justify-center rounded-md border border-gray-300 text-gray-500 hover:bg-gray-50 hover:text-gray-700 dark:border-gray-700 dark:text-gray-300 dark:hover:bg-gray-800"
                :title="t('common.copy')"
                @click="copyTenantId"
              >
                <Check v-if="copiedTenantId" class="h-3 w-3" aria-hidden="true" />
                <Copy v-else class="h-3 w-3" aria-hidden="true" />
                <span class="sr-only">{{ t('common.copy') }}</span>
              </button>
            </dd>
          </div>
        </dl>
      </section>

      <div class="mt-6 grid gap-6 xl:grid-cols-[1.1fr_1fr]">
        <section
          class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900"
        >
          <h4 class="text-base font-semibold text-gray-900 dark:text-white">
            {{ t('systemAdmin.pages.tenantDetail.membersTitle') }}
          </h4>
          <div
            v-if="roleUpdateError"
            class="mt-4 rounded-lg bg-red-50 px-4 py-3 text-sm text-red-700 dark:bg-red-900/20 dark:text-red-300"
          >
            {{ roleUpdateError }}
          </div>
          <div
            v-if="roleUpdateSuccess"
            class="mt-4 rounded-lg bg-emerald-50 px-4 py-3 text-sm text-emerald-700 dark:bg-emerald-900/20 dark:text-emerald-300"
          >
            {{ roleUpdateSuccess }}
          </div>
          <div class="mt-4 space-y-3">
            <div
              v-for="member in detail.members"
              :key="member.userId"
              class="grid gap-4 rounded-xl border border-gray-200 px-4 py-3 dark:border-gray-800 md:grid-cols-[minmax(0,1fr)_240px_auto]"
            >
              <div class="min-w-0">
                <div class="font-medium text-gray-900 dark:text-white">
                  {{ memberLabel(member) }}
                </div>
                <div class="mt-1 text-xs text-gray-500 dark:text-gray-400">
                  {{ member.role }}
                </div>
              </div>
              <label class="text-xs font-medium text-gray-600 dark:text-gray-300">
                {{ t('systemAdmin.fields.role') }}
                <select
                  v-model="roleDrafts[member.userId]"
                  class="mt-1 h-10 w-full rounded-lg border border-gray-300 bg-transparent px-3 text-sm text-gray-800 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
                  :disabled="savingRoleUserId === member.userId"
                >
                  <option v-for="option in roleOptions" :key="option.value" :value="option.value">
                    {{ option.label }}
                  </option>
                </select>
              </label>
              <div class="flex items-end justify-end">
                <button
                  type="button"
                  class="inline-flex h-10 items-center justify-center rounded-lg bg-brand-500 px-4 text-sm font-medium text-white hover:bg-brand-600 disabled:cursor-not-allowed disabled:bg-brand-300"
                  :disabled="
                    !isRoleChanged(member) || savingRoleUserId === member.userId || store.saving
                  "
                  @click="submitRoleChange(member)"
                >
                  {{
                    savingRoleUserId === member.userId
                      ? t('systemAdmin.actions.savingRole')
                      : t('systemAdmin.actions.saveRole')
                  }}
                </button>
              </div>
            </div>
          </div>
        </section>

        <section
          class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900"
        >
          <h4 class="text-base font-semibold text-gray-900 dark:text-white">
            {{ t('systemAdmin.pages.tenantDetail.inviteAdminTitle') }}
          </h4>
          <form class="mt-4 space-y-4" @submit.prevent="submitInvite">
            <div>
              <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-300">
                {{ t('systemAdmin.fields.adminEmail') }}
              </label>
              <input
                v-model="inviteEmail"
                type="email"
                class="h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
                :placeholder="t('systemAdmin.placeholders.adminEmail')"
                autocomplete="email"
              />
            </div>
            <div
              v-if="inviteError"
              class="rounded-lg bg-red-50 px-4 py-3 text-sm text-red-700 dark:bg-red-900/20 dark:text-red-300"
            >
              {{ inviteError }}
            </div>
            <div
              v-if="inviteSuccess"
              class="rounded-lg bg-emerald-50 px-4 py-3 text-sm text-emerald-700 dark:bg-emerald-900/20 dark:text-emerald-300"
            >
              {{ inviteSuccess }}
            </div>
            <button
              type="submit"
              :disabled="store.saving"
              class="inline-flex h-10 items-center justify-center rounded-lg bg-amber-500 px-4 text-sm font-medium text-white hover:bg-amber-600 disabled:cursor-not-allowed disabled:bg-amber-300"
            >
              {{
                store.saving
                  ? t('systemAdmin.actions.invitingAdmin')
                  : t('systemAdmin.actions.inviteAdmin')
              }}
            </button>
          </form>
        </section>
      </div>

      <div class="mt-6 grid gap-6">
        <section
          class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900"
        >
          <h4 class="text-base font-semibold text-gray-900 dark:text-white">
            {{ t('systemAdmin.pages.tenantDetail.invitationsTitle') }}
          </h4>
          <div
            v-if="detail.invitations.length === 0"
            class="mt-4 text-sm text-gray-500 dark:text-gray-400"
          >
            {{ t('systemAdmin.empty.invitations') }}
          </div>
          <div v-else class="mt-4 space-y-3">
            <div
              v-for="invite in detail.invitations"
              :key="invite.id"
              class="rounded-xl border border-gray-200 px-4 py-3 dark:border-gray-800"
            >
              <div class="font-medium text-gray-900 dark:text-white">{{ invite.email }}</div>
              <div class="mt-1 text-xs text-gray-500 dark:text-gray-400">
                {{ invite.role }} / {{ invite.status }}
              </div>
            </div>
          </div>
        </section>
      </div>
    </template>
  </SystemAdminLayout>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { Check, Copy } from 'lucide-vue-next'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import SystemAdminLayout from '@/layouts/SystemAdminLayout.vue'
import { useSystemAdminStore } from '@/modules/system-admin/stores/useSystemAdminStore'
import { useAuthStore } from '@/stores/auth'
import type {
  SystemAdminTenantMember,
  SystemAdminTenantMemberRole,
} from '@/modules/system-admin/services/systemAdminService'

const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

const route = useRoute()
const router = useRouter()
const { t, te } = useI18n()
const store = useSystemAdminStore()
const auth = useAuthStore()

const tenantId = computed(() => String(route.params.tenantId ?? ''))
const detail = computed(() => store.currentTenant)
const pageTitle = computed(
  () => detail.value?.tenant.name ?? t('systemAdmin.pages.tenantDetail.title'),
)
const inviteEmail = ref('')
const inviteError = ref('')
const inviteSuccess = ref('')
const switchingTenant = ref(false)
const createNotice = ref<{ kind: 'success' | 'warning'; message: string } | null>(null)
const copiedTenantId = ref(false)
const savingRoleUserId = ref<string | null>(null)
const roleUpdateError = ref('')
const roleUpdateSuccess = ref('')
const roleDrafts = ref<Record<string, SystemAdminTenantMemberRole>>({})

const roleOptions = computed<Array<{ value: SystemAdminTenantMemberRole; label: string }>>(() => [
  { value: 'owner', label: t('systemAdmin.roles.owner') },
  { value: 'admin', label: t('systemAdmin.roles.admin') },
  { value: 'editor', label: t('systemAdmin.roles.editor') },
  { value: 'viewer', label: t('systemAdmin.roles.viewer') },
])

const tenantMetaItems = computed(() => {
  const tenant = detail.value?.tenant
  if (!tenant) return []

  return [
    {
      key: 'tenantId',
      label: t('systemAdmin.fields.tenantId'),
      value: tenant.id,
      copyable: true,
    },
    {
      key: 'tenantCode',
      label: t('systemAdmin.fields.tenantCode'),
      value: formatText(tenant.tenantCode),
      copyable: false,
    },
    {
      key: 'billingRank',
      label: t('systemAdmin.fields.billingRank'),
      value: formatBillingRank(tenant.billingRank),
      copyable: false,
    },
    {
      key: 'status',
      label: t('systemAdmin.fields.status'),
      value: formatStatus(tenant.status),
      copyable: false,
    },
    {
      key: 'rank',
      label: t('systemAdmin.fields.rank'),
      value: formatNumber(tenant.rank),
      copyable: false,
    },
    {
      key: 'industry',
      label: t('systemAdmin.fields.industry'),
      value: formatText(tenant.industryName ?? tenant.industryId),
      copyable: false,
    },
    {
      key: 'createdAt',
      label: t('systemAdmin.fields.createdAt'),
      value: formatDate(tenant.createdAt),
      copyable: false,
    },
    {
      key: 'updatedAt',
      label: t('systemAdmin.fields.updatedAt'),
      value: formatDate(tenant.updatedAt),
      copyable: false,
    },
  ]
})

async function load() {
  if (!tenantId.value) return
  await store.loadTenantDetail(tenantId.value)
}

function consumeCreateNotice() {
  const notice = store.consumeTenantNotice(tenantId.value)
  createNotice.value = notice ? { kind: notice.kind, message: notice.message } : null
}

onMounted(() => {
  consumeCreateNotice()
  load().catch(() => undefined)
})

watch(tenantId, () => {
  inviteEmail.value = ''
  inviteError.value = ''
  inviteSuccess.value = ''
  roleUpdateError.value = ''
  roleUpdateSuccess.value = ''
  roleDrafts.value = {}
  copiedTenantId.value = false
  consumeCreateNotice()
  load().catch(() => undefined)
})

watch(
  detail,
  (value) => {
    const next: Record<string, SystemAdminTenantMemberRole> = {}
    value?.members.forEach((member) => {
      next[member.userId] = member.role
    })
    roleDrafts.value = next
  },
  { immediate: true },
)

function validateInvite() {
  const email = inviteEmail.value.trim().toLowerCase()
  if (!email) return t('systemAdmin.errors.adminEmailRequired')
  if (!emailRegex.test(email)) return t('systemAdmin.errors.invalidEmail')
  return ''
}

function formatText(value: string | number | null | undefined) {
  if (value === null || value === undefined || value === '') return '-'
  return String(value)
}

function formatNumber(value: number | null | undefined) {
  return value === null || value === undefined ? '-' : String(value)
}

function formatDate(value: string | null) {
  if (!value) return '-'
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return '-'
  return date.toLocaleString()
}

function formatBillingRank(value: string | null) {
  if (!value) return '-'
  const key = `systemAdmin.billingRanks.${value}`
  return te(key) ? t(key) : value
}

function formatStatus(value: string | null) {
  if (!value) return '-'
  const key = `systemAdmin.status.${value}`
  return te(key) ? t(key) : value
}

function memberLabel(member: SystemAdminTenantMember) {
  return member.email || member.userId
}

async function copyTenantId() {
  if (!tenantId.value || !navigator?.clipboard) return
  await navigator.clipboard.writeText(tenantId.value)
  copiedTenantId.value = true
  window.setTimeout(() => {
    copiedTenantId.value = false
  }, 1600)
}

async function submitInvite() {
  inviteError.value = ''
  inviteSuccess.value = ''
  const validationError = validateInvite()
  if (validationError) {
    inviteError.value = validationError
    return
  }

  try {
    const result = await store.inviteTenantAdmin({
      tenantId: tenantId.value,
      adminEmail: inviteEmail.value.trim().toLowerCase(),
    })
    inviteEmail.value = ''
    if (result.invitation.existing) {
      inviteSuccess.value = t('systemAdmin.feedback.invitationAlreadyExists')
    } else if (result.emailWarning) {
      inviteSuccess.value = t('systemAdmin.feedback.invitationCreatedWithEmailWarning', {
        warning: result.emailWarning,
      })
    } else {
      inviteSuccess.value = t('systemAdmin.feedback.invitationCreated')
    }
  } catch (err) {
    inviteError.value =
      err instanceof Error ? err.message : t('systemAdmin.errors.inviteAdminFailed')
  }
}

async function viewAsTenant() {
  if (!tenantId.value) return
  switchingTenant.value = true
  try {
    await auth.setTenantContext(tenantId.value)
    await router.push('/')
  } catch (err) {
    inviteError.value =
      err instanceof Error ? err.message : t('systemAdmin.errors.switchTenantFailed')
  } finally {
    switchingTenant.value = false
  }
}

function isRoleChanged(member: SystemAdminTenantMember) {
  return (roleDrafts.value[member.userId] ?? member.role) !== member.role
}

async function submitRoleChange(member: SystemAdminTenantMember) {
  const nextRole = roleDrafts.value[member.userId] ?? member.role
  if (nextRole === member.role) return
  roleUpdateError.value = ''
  roleUpdateSuccess.value = ''
  savingRoleUserId.value = member.userId
  try {
    await store.updateTenantMemberRole({
      tenantId: tenantId.value,
      userId: member.userId,
      role: nextRole,
    })
    roleUpdateSuccess.value = t('systemAdmin.feedback.memberRoleUpdated')
  } catch (err) {
    roleUpdateError.value =
      err instanceof Error ? err.message : t('systemAdmin.errors.updateMemberRoleFailed')
    roleDrafts.value[member.userId] = member.role
  } finally {
    savingRoleUserId.value = null
  }
}
</script>
