<template>
  <SystemAdminLayout>
    <PageBreadcrumb :pageTitle="t('systemAdmin.pages.tenantCreate.title')" />

    <section class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900">
      <div class="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
        <div>
          <h3 class="text-lg font-semibold text-gray-900 dark:text-white">
            {{ t('systemAdmin.pages.tenantCreate.title') }}
          </h3>
          <p class="mt-1 text-sm text-gray-500 dark:text-gray-400">
            {{ t('systemAdmin.pages.tenantCreate.subtitle') }}
          </p>
        </div>
        <router-link
          to="/system-admin/tenants"
          class="inline-flex h-10 items-center justify-center rounded-lg border border-gray-300 px-4 text-sm font-medium text-gray-700 hover:bg-gray-50 dark:border-gray-700 dark:text-gray-300 dark:hover:bg-gray-800"
        >
          {{ t('systemAdmin.actions.backToTenants') }}
        </router-link>
      </div>

      <form class="mt-6 grid gap-5 max-w-2xl" @submit.prevent="submit">
        <div>
          <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-300">
            {{ t('systemAdmin.fields.tenantName') }}
          </label>
          <input
            v-model="tenantName"
            type="text"
            class="h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
            :placeholder="t('systemAdmin.placeholders.tenantName')"
            autocomplete="off"
          />
        </div>

        <div>
          <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-300">
            {{ t('systemAdmin.fields.initialAdminEmail') }}
          </label>
          <input
            v-model="adminEmail"
            type="email"
            class="h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
            :placeholder="t('systemAdmin.placeholders.adminEmail')"
            autocomplete="email"
          />
        </div>

        <div
          v-if="error"
          class="rounded-lg bg-red-50 px-4 py-3 text-sm text-red-700 dark:bg-red-900/20 dark:text-red-300"
        >
          {{ error }}
        </div>
        <div
          v-if="success"
          class="rounded-lg bg-emerald-50 px-4 py-3 text-sm text-emerald-700 dark:bg-emerald-900/20 dark:text-emerald-300"
        >
          {{ success }}
        </div>

        <div class="flex flex-col gap-3 sm:flex-row sm:justify-end">
          <router-link
            to="/system-admin/tenants"
            class="inline-flex h-11 items-center justify-center rounded-lg border border-gray-300 px-5 text-sm font-medium text-gray-700 hover:bg-gray-50 dark:border-gray-700 dark:text-gray-300 dark:hover:bg-gray-800"
          >
            {{ t('common.cancel') }}
          </router-link>
          <button
            type="submit"
            :disabled="store.saving"
            class="inline-flex h-11 items-center justify-center rounded-lg bg-amber-500 px-5 text-sm font-medium text-white hover:bg-amber-600 disabled:cursor-not-allowed disabled:bg-amber-300"
          >
            {{ store.saving ? t('systemAdmin.actions.creatingTenant') : t('systemAdmin.actions.createTenant') }}
          </button>
        </div>
      </form>
    </section>
  </SystemAdminLayout>
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import SystemAdminLayout from '@/layouts/SystemAdminLayout.vue'
import { useSystemAdminStore } from '@/modules/system-admin/stores/useSystemAdminStore'

const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

const router = useRouter()
const { t } = useI18n()
const store = useSystemAdminStore()

const tenantName = ref('')
const adminEmail = ref('')
const error = ref('')
const success = ref('')

function validate() {
  const name = tenantName.value.trim()
  const email = adminEmail.value.trim().toLowerCase()
  if (!name) return t('systemAdmin.errors.tenantNameRequired')
  if (!email) return t('systemAdmin.errors.adminEmailRequired')
  if (!emailRegex.test(email)) return t('systemAdmin.errors.invalidEmail')
  return ''
}

async function submit() {
  error.value = ''
  success.value = ''
  const validationError = validate()
  if (validationError) {
    error.value = validationError
    return
  }

  try {
    const result = await store.createTenant({
      tenantName: tenantName.value.trim(),
      adminEmail: adminEmail.value.trim().toLowerCase(),
    })
    const message = result.emailWarning
      ? t('systemAdmin.feedback.tenantCreatedWithEmailWarning', { warning: result.emailWarning })
      : t('systemAdmin.feedback.tenantCreated')
    success.value = message
    store.setTenantNotice({
      tenantId: result.tenant.id,
      kind: result.emailWarning ? 'warning' : 'success',
      message,
    })
    await router.replace(`/system-admin/tenants/${result.tenant.id}`)
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('systemAdmin.errors.createTenantFailed')
  }
}
</script>
