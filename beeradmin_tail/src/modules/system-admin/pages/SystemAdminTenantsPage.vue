<template>
  <SystemAdminLayout>
    <PageBreadcrumb :pageTitle="t('systemAdmin.pages.tenants.title')" />

    <section
      class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900"
    >
      <div class="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
        <div>
          <h3 class="text-lg font-semibold text-gray-800 dark:text-white/90">
            {{ t('systemAdmin.pages.tenants.title') }}
          </h3>
          <p class="mt-1 text-sm text-gray-500 dark:text-gray-400">
            {{ t('systemAdmin.pages.tenants.subtitle') }}
          </p>
        </div>
        <router-link
          to="/system-admin/tenants/new"
          class="inline-flex h-10 items-center justify-center rounded-lg bg-amber-500 px-4 text-sm font-medium text-white hover:bg-amber-600"
        >
          {{ t('systemAdmin.actions.createTenant') }}
        </router-link>
      </div>

      <div class="mt-6">
        <input
          v-model="keyword"
          type="text"
          :placeholder="t('systemAdmin.pages.tenants.searchPlaceholder')"
          class="h-11 w-full max-w-2xl rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
        />
      </div>

      <div v-if="store.loading" class="mt-6 text-sm text-gray-500 dark:text-gray-400">
        {{ t('common.loading') }}
      </div>
      <div
        v-else-if="store.error"
        class="mt-6 rounded-lg bg-red-50 px-4 py-3 text-sm text-red-700 dark:bg-red-900/20 dark:text-red-300"
      >
        {{ store.error }}
      </div>

      <div
        v-else-if="filteredTenants.length > 0"
        class="mt-6 overflow-x-auto rounded-lg border border-gray-200 dark:border-gray-800"
      >
        <table class="min-w-full divide-y divide-gray-200 text-xs dark:divide-gray-800">
          <thead
            class="bg-gray-50 text-xs uppercase text-gray-600 dark:bg-gray-800 dark:text-gray-300"
          >
            <tr>
              <th scope="col" class="px-4 py-3 text-left font-medium">
                {{ t('systemAdmin.fields.tenantName') }}
              </th>
              <th scope="col" class="px-4 py-3 text-left font-medium">
                {{ t('systemAdmin.fields.tenantCode') }}
              </th>
              <th scope="col" class="px-4 py-3 text-left font-medium">
                {{ t('systemAdmin.fields.billingRank') }}
              </th>
              <th scope="col" class="px-4 py-3 text-left font-medium">
                {{ t('systemAdmin.fields.status') }}
              </th>
              <th scope="col" class="px-4 py-3 text-left font-medium">
                {{ t('systemAdmin.fields.rank') }}
              </th>
              <th scope="col" class="px-4 py-3 text-left font-medium">
                {{ t('systemAdmin.fields.industry') }}
              </th>
              <th scope="col" class="px-4 py-3 text-right font-medium">
                {{ t('systemAdmin.fields.users') }}
              </th>
              <th scope="col" class="px-4 py-3 text-left font-medium">
                {{ t('systemAdmin.fields.createdAt') }}
              </th>
              <th scope="col" class="px-4 py-3 text-left font-medium">
                {{ t('systemAdmin.fields.updatedAt') }}
              </th>
              <th scope="col" class="px-4 py-3 text-right font-medium">
                {{ t('common.actions') }}
              </th>
            </tr>
          </thead>
          <tbody class="divide-y divide-gray-100 bg-white dark:divide-gray-800 dark:bg-gray-900">
            <tr
              v-for="tenant in filteredTenants"
              :key="tenant.id"
              class="text-gray-700 hover:bg-gray-50 dark:text-gray-300 dark:hover:bg-white/[0.03]"
            >
              <td class="whitespace-nowrap px-4 py-3">
                <div class="font-medium text-gray-900 dark:text-white">{{ tenant.name }}</div>
                <div
                  class="mt-1 flex items-center gap-2 text-[11px] text-gray-500 dark:text-gray-400"
                >
                  <code class="max-w-[230px] truncate font-mono">{{ tenant.id }}</code>
                  <button
                    type="button"
                    class="inline-flex h-6 w-6 items-center justify-center rounded-md border border-gray-300 text-gray-500 hover:bg-gray-50 hover:text-gray-700 dark:border-gray-700 dark:text-gray-300 dark:hover:bg-gray-800"
                    :title="t('common.copy')"
                    @click="copyTenantId(tenant.id)"
                  >
                    <Check
                      v-if="copiedTenantId === tenant.id"
                      class="h-3 w-3"
                      aria-hidden="true"
                    />
                    <Copy v-else class="h-3 w-3" aria-hidden="true" />
                    <span class="sr-only">{{ t('common.copy') }}</span>
                  </button>
                </div>
              </td>
              <td class="whitespace-nowrap px-4 py-3">{{ formatText(tenant.tenantCode) }}</td>
              <td class="whitespace-nowrap px-4 py-3">
                {{ formatBillingRank(tenant.billingRank) }}
              </td>
              <td class="whitespace-nowrap px-4 py-3">{{ formatStatus(tenant.status) }}</td>
              <td class="whitespace-nowrap px-4 py-3">{{ formatNumber(tenant.rank) }}</td>
              <td class="whitespace-nowrap px-4 py-3">
                {{ formatText(tenant.industryName ?? tenant.industryId) }}
              </td>
              <td class="whitespace-nowrap px-4 py-3 text-right">{{ tenant.userCount }}</td>
              <td class="whitespace-nowrap px-4 py-3">{{ formatDate(tenant.createdAt) }}</td>
              <td class="whitespace-nowrap px-4 py-3">{{ formatDate(tenant.updatedAt) }}</td>
              <td class="whitespace-nowrap px-4 py-3 text-right">
                <div class="flex items-center justify-end gap-3">
                  <button
                    type="button"
                    :disabled="switchingTenantId === tenant.id"
                    class="font-medium text-emerald-600 hover:text-emerald-700 disabled:cursor-not-allowed disabled:text-gray-400 dark:text-emerald-400 dark:hover:text-emerald-300"
                    @click="viewAsTenant(tenant.id)"
                  >
                    {{
                      switchingTenantId === tenant.id
                        ? t('systemAdmin.actions.switchingTenant')
                        : t('systemAdmin.actions.viewAsTenant')
                    }}
                  </button>
                  <router-link
                    :to="`/system-admin/tenants/${tenant.id}`"
                    class="font-medium text-amber-600 hover:text-amber-700 dark:text-amber-400 dark:hover:text-amber-300"
                  >
                    {{ t('systemAdmin.actions.openTenant') }}
                  </router-link>
                  <router-link
                    :to="`/system-admin/tenants/${tenant.id}/edit`"
                    class="font-medium text-gray-600 hover:text-gray-900 dark:text-gray-300 dark:hover:text-white"
                  >
                    {{ t('systemAdmin.actions.editTenant') }}
                  </router-link>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <div
        v-else
        class="mt-6 rounded-xl border border-dashed border-gray-300 p-6 text-center text-sm text-gray-500 dark:border-gray-700 dark:text-gray-400"
      >
        {{ t('systemAdmin.empty.tenants') }}
      </div>
    </section>
  </SystemAdminLayout>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { Check, Copy } from 'lucide-vue-next'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import SystemAdminLayout from '@/layouts/SystemAdminLayout.vue'
import { useSystemAdminStore } from '@/modules/system-admin/stores/useSystemAdminStore'
import { useAuthStore } from '@/stores/auth'

const { t, te } = useI18n()
const store = useSystemAdminStore()
const auth = useAuthStore()
const router = useRouter()
const keyword = ref('')
const switchingTenantId = ref<string | null>(null)
const copiedTenantId = ref<string | null>(null)

const filteredTenants = computed(() => {
  const word = keyword.value.trim().toLowerCase()
  return store.tenants.filter((tenant) => {
    if (!word) return true
    return [
      tenant.name,
      tenant.id,
      tenant.tenantCode,
      tenant.billingRank,
      tenant.status,
      tenant.rank,
      tenant.industryName,
      tenant.industryId,
    ].some((value) =>
      String(value ?? '')
        .toLowerCase()
        .includes(word),
    )
  })
})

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

async function copyTenantId(tenantId: string) {
  if (!navigator?.clipboard) return
  await navigator.clipboard.writeText(tenantId)
  copiedTenantId.value = tenantId
  window.setTimeout(() => {
    if (copiedTenantId.value === tenantId) copiedTenantId.value = null
  }, 1600)
}

async function viewAsTenant(tenantId: string) {
  switchingTenantId.value = tenantId
  try {
    await auth.setTenantContext(tenantId)
    await router.push('/')
  } catch (err) {
    store.error = err instanceof Error ? err.message : t('systemAdmin.errors.switchTenantFailed')
  } finally {
    switchingTenantId.value = null
  }
}

onMounted(() => {
  store.loadTenants().catch(() => undefined)
})
</script>
