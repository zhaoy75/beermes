<template>
  <SystemAdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />

    <div v-if="store.loading && !detail" class="text-sm text-gray-500 dark:text-gray-400">
      {{ t('common.loading') }}
    </div>
    <div
      v-else-if="store.error"
      class="rounded-lg bg-red-50 px-4 py-3 text-sm text-red-700 dark:bg-red-900/20 dark:text-red-300"
    >
      {{ store.error }}
    </div>

    <section
      v-else-if="detail"
      class="rounded-2xl border border-gray-200 bg-white p-5 dark:border-gray-800 dark:bg-gray-900"
    >
      <div class="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
        <div>
          <h3 class="text-lg font-semibold text-gray-900 dark:text-white">
            {{ t('systemAdmin.pages.tenantEdit.title') }}
          </h3>
          <p class="mt-1 text-sm text-gray-500 dark:text-gray-400">
            {{ t('systemAdmin.pages.tenantEdit.subtitle') }}
          </p>
          <div class="mt-3 flex flex-wrap items-center gap-2 text-xs">
            <span class="text-gray-500 dark:text-gray-400">
              {{ t('systemAdmin.fields.tenantId') }}
            </span>
            <code class="break-all rounded bg-gray-100 px-2 py-1 font-mono text-gray-800 dark:bg-gray-800 dark:text-gray-100">
              {{ tenantId }}
            </code>
            <button
              type="button"
              class="inline-flex h-7 w-7 items-center justify-center rounded-md border border-gray-300 text-gray-500 hover:bg-gray-50 hover:text-gray-700 dark:border-gray-700 dark:text-gray-300 dark:hover:bg-gray-800"
              :title="t('common.copy')"
              @click="copyTenantId"
            >
              <Check v-if="copiedTenantId" class="h-3.5 w-3.5" aria-hidden="true" />
              <Copy v-else class="h-3.5 w-3.5" aria-hidden="true" />
              <span class="sr-only">{{ t('common.copy') }}</span>
            </button>
          </div>
        </div>
        <router-link
          :to="`/system-admin/tenants/${tenantId}`"
          class="inline-flex h-10 items-center justify-center rounded-lg border border-gray-300 px-4 text-sm font-medium text-gray-700 hover:bg-gray-50 dark:border-gray-700 dark:text-gray-300 dark:hover:bg-gray-800"
        >
          {{ t('common.cancel') }}
        </router-link>
      </div>

      <form class="mt-6 grid max-w-3xl gap-5 md:grid-cols-2" @submit.prevent="submit">
        <div class="md:col-span-2">
          <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-300">
            {{ t('systemAdmin.fields.tenantName') }}
          </label>
          <input
            v-model="form.tenantName"
            type="text"
            class="h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
            :placeholder="t('systemAdmin.placeholders.tenantName')"
            autocomplete="off"
          />
        </div>

        <div>
          <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-300">
            {{ t('systemAdmin.fields.tenantCode') }}
          </label>
          <input
            v-model="form.tenantCode"
            type="text"
            class="h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
            autocomplete="off"
          />
        </div>

        <div>
          <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-300">
            {{ t('systemAdmin.fields.industry') }}
          </label>
          <select
            v-model="form.industryId"
            class="h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
          >
            <option value="">{{ t('systemAdmin.options.noIndustry') }}</option>
            <option v-for="industry in store.industries" :key="industry.id" :value="industry.id">
              {{ industry.name }}
            </option>
          </select>
        </div>

        <div>
          <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-300">
            {{ t('systemAdmin.fields.billingRank') }}
          </label>
          <select
            v-model="form.billingRank"
            class="h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
          >
            <option value="">{{ t('systemAdmin.options.noBillingRank') }}</option>
            <option v-for="rank in billingRankOptions" :key="rank" :value="rank">
              {{ formatBillingRank(rank) }}
            </option>
          </select>
        </div>

        <div>
          <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-300">
            {{ t('systemAdmin.fields.status') }}
          </label>
          <select
            v-model="form.status"
            class="h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
          >
            <option value="">{{ t('systemAdmin.options.noStatus') }}</option>
            <option v-for="status in statusOptions" :key="status" :value="status">
              {{ formatStatus(status) }}
            </option>
          </select>
        </div>

        <div>
          <label class="mb-1.5 block text-sm font-medium text-gray-700 dark:text-gray-300">
            {{ t('systemAdmin.fields.rank') }}
          </label>
          <input
            v-model="form.rank"
            type="number"
            step="1"
            class="h-11 w-full rounded-lg border border-gray-300 bg-transparent px-4 py-2.5 text-sm text-gray-800 shadow-theme-xs focus:border-amber-300 focus:outline-hidden focus:ring-3 focus:ring-amber-500/10 dark:border-gray-700 dark:bg-gray-900 dark:text-white/90"
          />
        </div>

        <div class="md:col-span-2 grid gap-3 border-t border-gray-100 pt-5 text-sm dark:border-gray-800 sm:grid-cols-2">
          <div>
            <div class="text-xs text-gray-500 dark:text-gray-400">
              {{ t('systemAdmin.fields.createdAt') }}
            </div>
            <div class="mt-1 font-medium text-gray-900 dark:text-white">
              {{ formatDate(detail.tenant.createdAt) }}
            </div>
          </div>
          <div>
            <div class="text-xs text-gray-500 dark:text-gray-400">
              {{ t('systemAdmin.fields.updatedAt') }}
            </div>
            <div class="mt-1 font-medium text-gray-900 dark:text-white">
              {{ formatDate(detail.tenant.updatedAt) }}
            </div>
          </div>
        </div>

        <div
          v-if="error"
          class="md:col-span-2 rounded-lg bg-red-50 px-4 py-3 text-sm text-red-700 dark:bg-red-900/20 dark:text-red-300"
        >
          {{ error }}
        </div>

        <div class="md:col-span-2 flex flex-col gap-3 sm:flex-row sm:justify-end">
          <router-link
            :to="`/system-admin/tenants/${tenantId}`"
            class="inline-flex h-11 items-center justify-center rounded-lg border border-gray-300 px-5 text-sm font-medium text-gray-700 hover:bg-gray-50 dark:border-gray-700 dark:text-gray-300 dark:hover:bg-gray-800"
          >
            {{ t('common.cancel') }}
          </router-link>
          <button
            type="submit"
            :disabled="store.saving"
            class="inline-flex h-11 items-center justify-center rounded-lg bg-amber-500 px-5 text-sm font-medium text-white hover:bg-amber-600 disabled:cursor-not-allowed disabled:bg-amber-300"
          >
            {{ store.saving ? t('systemAdmin.actions.updatingTenant') : t('systemAdmin.actions.updateTenant') }}
          </button>
        </div>
      </form>
    </section>
  </SystemAdminLayout>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { Check, Copy } from 'lucide-vue-next'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import SystemAdminLayout from '@/layouts/SystemAdminLayout.vue'
import { useSystemAdminStore } from '@/modules/system-admin/stores/useSystemAdminStore'

const billingRankOptions = ['free', 'standard', 'premium', 'enterprise'] as const
const statusOptions = ['active', 'suspended', 'voided'] as const

const route = useRoute()
const router = useRouter()
const { t, te } = useI18n()
const store = useSystemAdminStore()

const tenantId = computed(() => String(route.params.tenantId ?? ''))
const detail = computed(() => store.currentTenant)
const pageTitle = computed(() => detail.value?.tenant.name ?? t('systemAdmin.pages.tenantEdit.title'))
const error = ref('')
const copiedTenantId = ref(false)

type TenantEditForm = {
  tenantName: string
  tenantCode: string
  billingRank: string
  status: string
  rank: string | number | null
  industryId: string
}

const form = reactive<TenantEditForm>({
  tenantName: '',
  tenantCode: '',
  billingRank: '',
  status: '',
  rank: '',
  industryId: '',
})

function hydrateForm() {
  const tenant = detail.value?.tenant
  if (!tenant) return
  form.tenantName = tenant.name
  form.tenantCode = tenant.tenantCode ?? ''
  form.billingRank = tenant.billingRank ?? ''
  form.status = tenant.status ?? ''
  form.rank = tenant.rank === null || tenant.rank === undefined ? '' : String(tenant.rank)
  form.industryId = tenant.industryId ?? ''
}

async function load() {
  if (!tenantId.value) return
  await Promise.all([store.loadTenantDetail(tenantId.value), store.loadIndustries()])
  hydrateForm()
}

onMounted(() => {
  load().catch(() => undefined)
})

watch(tenantId, () => {
  error.value = ''
  copiedTenantId.value = false
  load().catch(() => undefined)
})

watch(detail, hydrateForm)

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

function parseRank() {
  const value = String(form.rank ?? '').trim()
  if (!value) return null
  const parsed = Number(value)
  if (!Number.isInteger(parsed)) return Number.NaN
  return parsed
}

function validate() {
  if (!form.tenantName.trim()) return t('systemAdmin.errors.tenantNameRequired')
  const rank = parseRank()
  if (Number.isNaN(rank)) return t('systemAdmin.errors.rankInvalid')
  return ''
}

async function copyTenantId() {
  if (!tenantId.value || !navigator?.clipboard) return
  await navigator.clipboard.writeText(tenantId.value)
  copiedTenantId.value = true
  window.setTimeout(() => {
    copiedTenantId.value = false
  }, 1600)
}

async function submit() {
  error.value = ''
  const validationError = validate()
  if (validationError) {
    error.value = validationError
    return
  }

  try {
    await store.updateTenant({
      tenantId: tenantId.value,
      tenantName: form.tenantName.trim(),
      tenantCode: form.tenantCode.trim() || null,
      billingRank: form.billingRank || null,
      status: form.status || null,
      rank: parseRank(),
      industryId: form.industryId || null,
    })
    store.setTenantNotice({
      tenantId: tenantId.value,
      kind: 'success',
      message: t('systemAdmin.feedback.tenantUpdated'),
    })
    await router.replace(`/system-admin/tenants/${tenantId.value}`)
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('systemAdmin.errors.updateTenantFailed')
  }
}
</script>
