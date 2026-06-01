<template>
  <SystemAdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />

    <div v-if="store.loading" class="text-sm text-gray-500 dark:text-gray-400">
      {{ t('common.loading') }}
    </div>
    <div v-else-if="store.error" class="rounded-lg bg-red-50 px-4 py-3 text-sm text-red-700 dark:bg-red-900/20 dark:text-red-300">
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

      <section class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900">
        <div class="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
          <div>
            <div class="flex items-center gap-3">
              <h3 class="text-lg font-semibold text-gray-900 dark:text-white">{{ detail.tenant.name }}</h3>
            </div>
            <p class="mt-2 text-sm text-gray-500 dark:text-gray-400">
              {{ t('systemAdmin.pages.tenantDetail.subtitle') }}
            </p>
          </div>
          <div class="grid grid-cols-2 gap-3 text-sm">
            <div class="rounded-xl bg-gray-50 px-4 py-3 dark:bg-gray-800">
              <div class="text-xs text-gray-500 dark:text-gray-400">{{ t('systemAdmin.fields.users') }}</div>
              <div class="mt-1 font-semibold text-gray-900 dark:text-white">{{ detail.tenant.userCount }}</div>
            </div>
            <div class="rounded-xl bg-gray-50 px-4 py-3 dark:bg-gray-800">
              <div class="text-xs text-gray-500 dark:text-gray-400">{{ t('systemAdmin.fields.owners') }}</div>
              <div class="mt-1 font-semibold text-gray-900 dark:text-white">{{ detail.tenant.ownerCount }}</div>
            </div>
          </div>
        </div>
      </section>

      <div class="mt-6 grid gap-6 xl:grid-cols-[1.1fr_1fr]">
        <section class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900">
          <h4 class="text-base font-semibold text-gray-900 dark:text-white">
            {{ t('systemAdmin.pages.tenantDetail.membersTitle') }}
          </h4>
          <div class="mt-4 space-y-3">
            <div
              v-for="member in detail.members"
              :key="member.userId"
              class="flex items-center justify-between gap-4 rounded-xl border border-gray-200 px-4 py-3 dark:border-gray-800"
            >
              <div>
                <div class="font-medium text-gray-900 dark:text-white">{{ member.displayName }}</div>
                <div class="mt-1 text-xs text-gray-500 dark:text-gray-400">{{ member.email || member.userId }}</div>
              </div>
              <div class="text-sm text-gray-600 dark:text-gray-300">{{ member.role }}</div>
            </div>
          </div>
        </section>

        <section class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900">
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
              {{ store.saving ? t('systemAdmin.actions.invitingAdmin') : t('systemAdmin.actions.inviteAdmin') }}
            </button>
          </form>
        </section>
      </div>

      <div class="mt-6 grid gap-6">
        <section class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900">
          <h4 class="text-base font-semibold text-gray-900 dark:text-white">
            {{ t('systemAdmin.pages.tenantDetail.invitationsTitle') }}
          </h4>
          <div v-if="detail.invitations.length === 0" class="mt-4 text-sm text-gray-500 dark:text-gray-400">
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
import { useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import SystemAdminLayout from '@/layouts/SystemAdminLayout.vue'
import { useSystemAdminStore } from '@/modules/system-admin/stores/useSystemAdminStore'

const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

const route = useRoute()
const { t } = useI18n()
const store = useSystemAdminStore()

const tenantId = computed(() => String(route.params.tenantId ?? ''))
const detail = computed(() => store.currentTenant)
const pageTitle = computed(() => detail.value?.tenant.name ?? t('systemAdmin.pages.tenantDetail.title'))
const inviteEmail = ref('')
const inviteError = ref('')
const inviteSuccess = ref('')
const createNotice = ref<{ kind: 'success' | 'warning'; message: string } | null>(null)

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
  consumeCreateNotice()
  load().catch(() => undefined)
})

function validateInvite() {
  const email = inviteEmail.value.trim().toLowerCase()
  if (!email) return t('systemAdmin.errors.adminEmailRequired')
  if (!emailRegex.test(email)) return t('systemAdmin.errors.invalidEmail')
  return ''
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
    inviteError.value = err instanceof Error ? err.message : t('systemAdmin.errors.inviteAdminFailed')
  }
}
</script>
