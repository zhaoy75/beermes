<template>
  <SystemAdminLayout>
    <PageBreadcrumb :pageTitle="t('systemAdmin.pages.audit.title')" />

    <section class="space-y-4">
      <div class="border-b border-gray-200 pb-4 dark:border-gray-800">
        <h3 class="text-lg font-semibold text-gray-900 dark:text-white">
          {{ t('systemAdmin.pages.audit.title') }}
        </h3>
        <p class="mt-1 text-sm text-gray-500 dark:text-gray-400">
          {{ t('systemAdmin.pages.audit.subtitle') }}
        </p>
      </div>

      <form
        class="grid gap-3 rounded-lg border border-gray-200 bg-white p-4 dark:border-gray-800 dark:bg-gray-900 md:grid-cols-7"
        @submit.prevent="applyFilters"
      >
        <label class="text-xs font-medium text-gray-600 dark:text-gray-300">
          {{ t('systemAdmin.pages.audit.filters.keyword') }}
          <input
            v-model.trim="filters.keyword"
            class="mt-1 h-10 w-full rounded-md border border-gray-300 px-3 text-sm dark:border-gray-700 dark:bg-gray-950 dark:text-white"
            type="search"
          />
        </label>
        <label class="text-xs font-medium text-gray-600 dark:text-gray-300">
          {{ t('systemAdmin.pages.audit.filters.actor') }}
          <input
            v-model.trim="filters.actor"
            class="mt-1 h-10 w-full rounded-md border border-gray-300 px-3 text-sm dark:border-gray-700 dark:bg-gray-950 dark:text-white"
            type="search"
          />
        </label>
        <label class="text-xs font-medium text-gray-600 dark:text-gray-300">
          {{ t('systemAdmin.pages.audit.filters.tenantId') }}
          <input
            v-model.trim="filters.tenantId"
            class="mt-1 h-10 w-full rounded-md border border-gray-300 px-3 text-sm dark:border-gray-700 dark:bg-gray-950 dark:text-white"
            type="text"
          />
        </label>
        <label class="text-xs font-medium text-gray-600 dark:text-gray-300">
          {{ t('systemAdmin.pages.audit.filters.tenantScope') }}
          <select
            v-model="filters.tenantScope"
            class="mt-1 h-10 w-full rounded-md border border-gray-300 px-3 text-sm dark:border-gray-700 dark:bg-gray-950 dark:text-white"
          >
            <option value="">{{ t('systemAdmin.pages.audit.filters.all') }}</option>
            <option value="tenant">tenant</option>
            <option value="platform">platform</option>
            <option value="cross_tenant">cross_tenant</option>
          </select>
        </label>
        <label class="text-xs font-medium text-gray-600 dark:text-gray-300">
          {{ t('systemAdmin.pages.audit.filters.actionGroup') }}
          <input
            v-model.trim="filters.actionGroup"
            class="mt-1 h-10 w-full rounded-md border border-gray-300 px-3 text-sm dark:border-gray-700 dark:bg-gray-950 dark:text-white"
            type="text"
          />
        </label>
        <label class="text-xs font-medium text-gray-600 dark:text-gray-300">
          {{ t('systemAdmin.pages.audit.filters.status') }}
          <select
            v-model="filters.status"
            class="mt-1 h-10 w-full rounded-md border border-gray-300 px-3 text-sm dark:border-gray-700 dark:bg-gray-950 dark:text-white"
          >
            <option value="">{{ t('systemAdmin.pages.audit.filters.all') }}</option>
            <option value="success">success</option>
            <option value="failure">failure</option>
            <option value="blocked">blocked</option>
            <option value="started">started</option>
          </select>
        </label>
        <div class="flex items-end gap-2">
          <button
            class="h-10 rounded-md bg-brand-500 px-4 text-sm font-medium text-white hover:bg-brand-600 disabled:opacity-60"
            :disabled="loading"
            type="submit"
          >
            {{ t('systemAdmin.pages.audit.actions.search') }}
          </button>
          <button
            class="h-10 rounded-md border border-gray-300 px-4 text-sm font-medium text-gray-700 hover:bg-gray-50 dark:border-gray-700 dark:text-gray-200 dark:hover:bg-gray-800"
            type="button"
            @click="resetFilters"
          >
            {{ t('systemAdmin.pages.audit.actions.reset') }}
          </button>
        </div>
      </form>

      <div v-if="error" class="rounded-md border border-red-200 bg-red-50 p-3 text-sm text-red-700">
        {{ error }}
      </div>

      <div
        class="overflow-hidden rounded-lg border border-gray-200 bg-white dark:border-gray-800 dark:bg-gray-900"
      >
        <div class="overflow-x-auto">
          <table
            class="min-w-full table-fixed divide-y divide-gray-200 text-xs dark:divide-gray-800"
          >
            <thead
              class="bg-gray-50 text-left text-xs font-semibold uppercase text-gray-500 dark:bg-gray-950 dark:text-gray-400"
            >
              <tr>
                <th class="w-40 px-3 py-2">{{ t('systemAdmin.pages.audit.table.occurredAt') }}</th>
                <th class="w-36 px-3 py-2">{{ t('systemAdmin.pages.audit.table.tenant') }}</th>
                <th class="w-44 px-3 py-2">{{ t('systemAdmin.pages.audit.table.actor') }}</th>
                <th class="w-52 px-3 py-2">{{ t('systemAdmin.pages.audit.table.action') }}</th>
                <th class="w-52 px-3 py-2">{{ t('systemAdmin.pages.audit.table.target') }}</th>
                <th class="w-24 px-3 py-2">{{ t('systemAdmin.pages.audit.table.status') }}</th>
                <th class="w-36 px-3 py-2">{{ t('systemAdmin.pages.audit.table.source') }}</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100 dark:divide-gray-800">
              <tr v-if="loading">
                <td class="px-4 py-6 text-center text-gray-500" colspan="7">
                  {{ t('systemAdmin.pages.audit.states.loading') }}
                </td>
              </tr>
              <tr v-else-if="logs.length === 0">
                <td class="px-4 py-6 text-center text-gray-500" colspan="7">
                  {{ t('systemAdmin.pages.audit.states.empty') }}
                </td>
              </tr>
              <template v-else>
                <tr
                  v-for="log in logs"
                  :key="log.id"
                  class="cursor-pointer hover:bg-gray-50 dark:hover:bg-gray-800/60"
                  :class="{ 'bg-brand-50/60 dark:bg-brand-900/20': selectedLog?.id === log.id }"
                  @click="selectedLog = log"
                >
                  <td class="whitespace-nowrap px-3 py-1.5 text-gray-700 dark:text-gray-200">
                    {{ formatDateTime(log.occurredAt) }}
                  </td>
                  <td class="px-3 py-1.5 text-gray-600 dark:text-gray-300">
                    <div class="truncate font-medium" :title="tenantLabel(log)">
                      {{ tenantLabel(log) }}
                    </div>
                  </td>
                  <td class="px-3 py-1.5 text-gray-600 dark:text-gray-300">
                    <div class="truncate" :title="actorLabel(log)">{{ actorLabel(log) }}</div>
                  </td>
                  <td class="px-3 py-1.5">
                    <div
                      class="truncate font-medium text-gray-800 dark:text-gray-100"
                      :title="actionLabel(log)"
                    >
                      {{ log.action }}
                    </div>
                  </td>
                  <td class="px-3 py-1.5 text-gray-600 dark:text-gray-300">
                    <div class="truncate" :title="targetLabel(log)">{{ targetLabel(log) }}</div>
                  </td>
                  <td class="whitespace-nowrap px-3 py-1.5">
                    <span
                      class="rounded-md bg-gray-100 px-2 py-0.5 text-xs font-medium text-gray-700 dark:bg-gray-800 dark:text-gray-200"
                    >
                      {{ log.status }}
                    </span>
                  </td>
                  <td class="px-3 py-1.5 text-gray-600 dark:text-gray-300">
                    <div class="truncate" :title="sourceLabel(log)">{{ sourceLabel(log) }}</div>
                  </td>
                </tr>
              </template>
            </tbody>
          </table>
        </div>
      </div>

      <div
        class="flex flex-col gap-3 rounded-lg border border-gray-200 bg-white px-4 py-3 text-sm dark:border-gray-800 dark:bg-gray-900 md:flex-row md:items-center md:justify-between"
      >
        <div class="flex items-center gap-2 text-gray-600 dark:text-gray-300">
          <span>{{ t('systemAdmin.pages.audit.pagination.rowsPerPage') }}</span>
          <select
            v-model.number="pageSize"
            class="h-9 rounded-md border border-gray-300 bg-white px-2 text-sm dark:border-gray-700 dark:bg-gray-950 dark:text-white"
            :disabled="loading"
            @change="changePageSize"
          >
            <option v-for="option in pageSizeOptions" :key="option" :value="option">
              {{ option }}
            </option>
          </select>
        </div>
        <div class="flex items-center justify-between gap-3 md:justify-end">
          <span class="text-gray-600 dark:text-gray-300">
            {{
              t('systemAdmin.pages.audit.pagination.range', {
                start: visibleStart,
                end: visibleEnd,
                page: currentPage,
              })
            }}
          </span>
          <div class="flex items-center gap-2">
            <button
              class="h-9 rounded-md border border-gray-300 px-3 text-sm font-medium text-gray-700 hover:bg-gray-50 disabled:opacity-50 dark:border-gray-700 dark:text-gray-200 dark:hover:bg-gray-800"
              type="button"
              :disabled="loading || currentPage <= 1"
              @click="goPreviousPage"
            >
              {{ t('systemAdmin.pages.audit.pagination.previous') }}
            </button>
            <button
              class="h-9 rounded-md border border-gray-300 px-3 text-sm font-medium text-gray-700 hover:bg-gray-50 disabled:opacity-50 dark:border-gray-700 dark:text-gray-200 dark:hover:bg-gray-800"
              type="button"
              :disabled="loading || !hasNextPage"
              @click="goNextPage"
            >
              {{ t('systemAdmin.pages.audit.pagination.next') }}
            </button>
          </div>
        </div>
      </div>

      <aside
        v-if="selectedLog"
        class="fixed bottom-4 right-4 top-24 z-40 flex w-[min(720px,calc(100vw-2rem))] flex-col rounded-lg border border-gray-200 bg-white shadow-xl dark:border-gray-800 dark:bg-gray-900"
      >
        <div
          class="flex items-start justify-between gap-3 border-b border-gray-200 px-4 py-3 dark:border-gray-800"
        >
          <div class="min-w-0">
            <p class="text-xs font-medium text-gray-500 dark:text-gray-400">
              {{ formatDateTime(selectedLog.occurredAt) }}
            </p>
            <h4 class="truncate text-base font-semibold text-gray-900 dark:text-white">
              {{ selectedLog.action }}
            </h4>
            <p class="truncate text-xs text-gray-500">{{ selectedLog.id }}</p>
          </div>
          <button
            class="shrink-0 text-sm text-gray-500 hover:text-gray-800 dark:hover:text-gray-200"
            @click="selectedLog = null"
          >
            {{ t('systemAdmin.pages.audit.actions.close') }}
          </button>
        </div>
        <div class="min-h-0 flex-1 overflow-auto p-4">
          <dl class="grid gap-3 text-xs sm:grid-cols-2">
            <div>
              <dt class="font-medium uppercase text-gray-400">
                {{ t('systemAdmin.pages.audit.table.tenant') }}
              </dt>
              <dd
                class="truncate text-gray-700 dark:text-gray-200"
                :title="tenantLabel(selectedLog)"
              >
                {{ tenantLabel(selectedLog) }}
              </dd>
            </div>
            <div>
              <dt class="font-medium uppercase text-gray-400">
                {{ t('systemAdmin.pages.audit.table.actor') }}
              </dt>
              <dd
                class="truncate text-gray-700 dark:text-gray-200"
                :title="actorLabel(selectedLog)"
              >
                {{ actorLabel(selectedLog) }}
              </dd>
            </div>
            <div>
              <dt class="font-medium uppercase text-gray-400">
                {{ t('systemAdmin.pages.audit.table.target') }}
              </dt>
              <dd
                class="truncate text-gray-700 dark:text-gray-200"
                :title="targetLabel(selectedLog)"
              >
                {{ targetLabel(selectedLog) }}
              </dd>
            </div>
            <div>
              <dt class="font-medium uppercase text-gray-400">
                {{ t('systemAdmin.pages.audit.table.status') }}
              </dt>
              <dd class="text-gray-700 dark:text-gray-200">{{ selectedLog.status }}</dd>
            </div>
            <div>
              <dt class="font-medium uppercase text-gray-400">
                {{ t('systemAdmin.pages.audit.table.source') }}
              </dt>
              <dd
                class="truncate text-gray-700 dark:text-gray-200"
                :title="sourceLabel(selectedLog)"
              >
                {{ sourceLabel(selectedLog) }}
              </dd>
            </div>
            <div>
              <dt class="font-medium uppercase text-gray-400">
                {{ t('systemAdmin.pages.audit.detail.correlationId') }}
              </dt>
              <dd
                class="truncate text-gray-700 dark:text-gray-200"
                :title="selectedLog.correlationId || ''"
              >
                {{ selectedLog.correlationId || '-' }}
              </dd>
            </div>
            <div>
              <dt class="font-medium uppercase text-gray-400">
                {{ t('systemAdmin.pages.audit.detail.retention') }}
              </dt>
              <dd class="text-gray-700 dark:text-gray-200">
                {{ selectedLog.retentionPolicy || '-' }}
              </dd>
            </div>
            <div>
              <dt class="font-medium uppercase text-gray-400">
                {{ t('systemAdmin.pages.audit.detail.retainUntil') }}
              </dt>
              <dd class="text-gray-700 dark:text-gray-200">
                {{ formatDateTime(selectedLog.retainUntil) }}
              </dd>
            </div>
          </dl>
          <pre
            class="mt-4 max-h-[55vh] overflow-auto rounded-md bg-gray-950 p-3 text-xs text-gray-100"
            >{{ detailJson }}</pre
          >
        </div>
      </aside>
    </section>
  </SystemAdminLayout>
</template>

<script setup lang="ts">
import { computed, onMounted, onUnmounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import SystemAdminLayout from '@/layouts/SystemAdminLayout.vue'
import { formatJstDateTime } from '@/lib/jstDateTime'
import {
  listSystemAdminAuditLogs,
  type SystemAdminAuditLog,
} from '@/modules/system-admin/services/systemAdminService'

const { t } = useI18n()

const filters = reactive({
  keyword: '',
  actor: '',
  tenantId: '',
  tenantScope: '',
  actionGroup: '',
  status: '',
})
const pageSizeOptions = [25, 50, 100]
const logs = ref<SystemAdminAuditLog[]>([])
const selectedLog = ref<SystemAdminAuditLog | null>(null)
const loading = ref(false)
const error = ref<string | null>(null)
const currentPage = ref(1)
const pageSize = ref(50)
const hasNextPage = ref(false)

const currentOffset = computed(() => (currentPage.value - 1) * pageSize.value)
const visibleStart = computed(() => (logs.value.length ? currentOffset.value + 1 : 0))
const visibleEnd = computed(() => currentOffset.value + logs.value.length)

const detailJson = computed(() => {
  if (!selectedLog.value) return ''
  return JSON.stringify(
    {
      target: {
        type: selectedLog.value.targetType,
        id: selectedLog.value.targetId,
        label: selectedLog.value.targetLabel,
      },
      actor: {
        type: selectedLog.value.actorType,
        user_id: selectedLog.value.actorUserId,
        email: selectedLog.value.actorEmail,
        tenant_role: selectedLog.value.actorTenantRole,
        system_role: selectedLog.value.actorSystemRole,
      },
      before_summary: selectedLog.value.beforeSummary,
      after_summary: selectedLog.value.afterSummary,
      change_summary: selectedLog.value.changeSummary,
      metadata: selectedLog.value.metadata,
      related_objects: selectedLog.value.relatedObjects,
      error: {
        code: selectedLog.value.errorCode,
        message: selectedLog.value.errorMessage,
      },
    },
    null,
    2,
  )
})

function formatDateTime(value: string | null | undefined) {
  return formatJstDateTime(value)
}

function tenantLabel(log: SystemAdminAuditLog) {
  return log.tenantName || log.tenantCode || log.tenantScope || '-'
}

function actorLabel(log: SystemAdminAuditLog) {
  return log.actorDisplayName || log.actorEmail || log.actorType || '-'
}

function actionLabel(log: SystemAdminAuditLog) {
  return [log.action, [log.actionGroup, log.actionKind].filter(Boolean).join(' / ')]
    .filter(Boolean)
    .join(' - ')
}

function targetLabel(log: SystemAdminAuditLog) {
  return log.targetLabel || log.targetType || log.targetId || '-'
}

function sourceLabel(log: SystemAdminAuditLog) {
  return [log.source, log.sourceName].filter(Boolean).join(' / ') || '-'
}

function closeDetailWindow() {
  selectedLog.value = null
}

function handleKeydown(event: KeyboardEvent) {
  if (event.key !== 'Escape' || !selectedLog.value) return
  closeDetailWindow()
}

async function loadLogs() {
  loading.value = true
  error.value = null
  try {
    const fetchedLogs = await listSystemAdminAuditLogs({
      keyword: filters.keyword,
      actor: filters.actor,
      tenantId: filters.tenantId,
      tenantScope: filters.tenantScope,
      actionGroup: filters.actionGroup,
      status: filters.status,
      limit: pageSize.value + 1,
      offset: currentOffset.value,
    })
    hasNextPage.value = fetchedLogs.length > pageSize.value
    logs.value = fetchedLogs.slice(0, pageSize.value)
    if (selectedLog.value && !logs.value.some((log) => log.id === selectedLog.value?.id)) {
      selectedLog.value = null
    }
  } catch (err) {
    error.value = err instanceof Error ? err.message : String(err)
  } finally {
    loading.value = false
  }
}

function applyFilters() {
  currentPage.value = 1
  void loadLogs()
}

function resetFilters() {
  filters.keyword = ''
  filters.actor = ''
  filters.tenantId = ''
  filters.tenantScope = ''
  filters.actionGroup = ''
  filters.status = ''
  currentPage.value = 1
  void loadLogs()
}

function changePageSize() {
  currentPage.value = 1
  void loadLogs()
}

function goPreviousPage() {
  if (currentPage.value <= 1 || loading.value) return
  currentPage.value -= 1
  void loadLogs()
}

function goNextPage() {
  if (!hasNextPage.value || loading.value) return
  currentPage.value += 1
  void loadLogs()
}

onMounted(() => {
  window.addEventListener('keydown', handleKeydown)
  void loadLogs()
})

onUnmounted(() => {
  window.removeEventListener('keydown', handleKeydown)
})
</script>
