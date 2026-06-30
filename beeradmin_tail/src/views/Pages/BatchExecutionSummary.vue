<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />
    <div class="space-y-4">
      <section class="bg-white rounded-xl shadow border border-gray-200 px-4 py-5">
        <header class="flex flex-col gap-3 md:flex-row md:items-start md:justify-between">
          <div>
            <h1 class="text-xl font-semibold text-gray-900">{{ pageTitle }}</h1>
            <p class="mt-1 text-sm text-gray-500">{{ t('batch.edit.executionSummaryPageSubtitle') }}</p>
            <p class="mt-2 font-mono text-sm text-gray-700">{{ batchCodeText }}</p>
          </div>
          <button
            class="px-3 py-2 rounded border border-gray-300 text-sm hover:bg-gray-100"
            type="button"
            @click="goBackToBatch"
          >
            {{ t('batch.edit.executionSummaryBackToBatch') }}
          </button>
        </header>
      </section>

      <div v-if="loading" class="rounded-lg border border-gray-200 bg-white px-4 py-6 text-sm text-gray-500">
        {{ t('common.loading') }}
      </div>
      <div v-else-if="loadError" class="rounded-lg border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-700">
        {{ loadError }}
      </div>
      <template v-else>
        <section class="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-6">
          <div class="rounded-lg border border-gray-200 bg-white px-4 py-3">
            <p class="text-xs text-gray-500">{{ t('batch.edit.executionBatchStatus') }}</p>
            <p class="mt-1 text-lg font-semibold text-gray-900">{{ batchStatusText }}</p>
          </div>
          <div class="rounded-lg border border-gray-200 bg-white px-4 py-3">
            <p class="text-xs text-gray-500">{{ t('batch.edit.executionProgress') }}</p>
            <p class="mt-1 text-lg font-semibold text-gray-900">{{ completedStepCount }} / {{ totalStepCount }}</p>
          </div>
          <div class="rounded-lg border border-gray-200 bg-white px-4 py-3 xl:col-span-2">
            <p class="text-xs text-gray-500">{{ t('batch.edit.executionCurrentStep') }}</p>
            <p class="mt-1 text-sm font-semibold text-gray-900">{{ currentStepText }}</p>
          </div>
          <div class="rounded-lg border border-gray-200 bg-white px-4 py-3">
            <p class="text-xs text-gray-500">{{ t('batch.edit.executionOpenDeviations') }}</p>
            <p class="mt-1 text-lg font-semibold text-gray-900">{{ openDeviationCount }}</p>
          </div>
          <div class="rounded-lg border border-gray-200 bg-white px-4 py-3">
            <p class="text-xs text-gray-500">{{ t('batch.edit.executionSummaryEquipmentAssignments') }}</p>
            <p class="mt-1 text-lg font-semibold text-gray-900">{{ equipmentAssignmentCount }}</p>
          </div>
          <div class="rounded-lg border border-gray-200 bg-white px-4 py-3">
            <p class="text-xs text-gray-500">{{ t('batch.edit.executionSummaryMaterialActuals') }}</p>
            <p class="mt-1 text-lg font-semibold text-gray-900">{{ materialActualCount }}</p>
          </div>
          <div class="rounded-lg border border-gray-200 bg-white px-4 py-3">
            <p class="text-xs text-gray-500">{{ t('batch.edit.executionSummaryInventoryMovements') }}</p>
            <p class="mt-1 text-lg font-semibold text-gray-900">{{ inventoryMovementCount }}</p>
          </div>
        </section>

        <section v-if="hierarchyGroups.length" class="bg-white rounded-xl shadow border border-gray-200 px-4 py-5">
          <header class="mb-4">
            <h2 class="text-lg font-semibold text-gray-800">{{ t('batch.edit.executionSummaryTree') }}</h2>
          </header>
          <div class="overflow-x-auto border border-gray-200 rounded-lg">
            <table class="min-w-full text-sm divide-y divide-gray-200">
              <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                <tr>
                  <th class="px-3 py-2 text-left">{{ t('batch.edit.stepHierarchy') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('batch.edit.stepStatus') }}</th>
                  <th class="px-3 py-2 text-right">{{ t('batch.edit.executionProgress') }}</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                <tr v-for="group in hierarchyGroups" :key="group.path">
                  <td class="px-3 py-2 font-medium text-gray-900" :style="{ paddingLeft: `${12 + group.depth * 18}px` }">
                    {{ group.path }}
                  </td>
                  <td class="px-3 py-2">
                    <span :class="stepStatusClass(group.status)">{{ stepStatusLabel(group.status) }}</span>
                  </td>
                  <td class="px-3 py-2 text-right text-gray-700">{{ group.completed }} / {{ group.total }}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>

        <section class="bg-white rounded-xl shadow border border-gray-200 px-4 py-5">
          <header class="mb-4">
            <h2 class="text-lg font-semibold text-gray-800">{{ t('batch.edit.executionSummaryStepTable') }}</h2>
          </header>
          <div class="overflow-x-auto border border-gray-200 rounded-lg">
            <table class="min-w-full text-sm divide-y divide-gray-200">
              <thead class="bg-gray-50 text-xs uppercase text-gray-600">
                <tr>
                  <th class="px-3 py-2 text-left">{{ t('batch.edit.stepNo') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('batch.edit.stepCode') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('batch.edit.stepName') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('batch.edit.stepHierarchy') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('batch.edit.stepStatus') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('batch.edit.stepStartedAt') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('batch.edit.stepEndedAt') }}</th>
                  <th class="px-3 py-2 text-right">{{ t('batch.edit.stepPlannedMaterials') }}</th>
                  <th class="px-3 py-2 text-right">{{ t('batch.edit.executionSummaryMaterialActuals') }}</th>
                  <th class="px-3 py-2 text-right">{{ t('batch.edit.stepEquipmentAssignments') }}</th>
                  <th class="px-3 py-2 text-right">{{ t('batch.edit.executionOpenDeviations') }}</th>
                  <th class="px-3 py-2 text-left">{{ t('common.actions') }}</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-gray-100">
                <tr v-for="step in steps" :key="step.id" class="hover:bg-gray-50">
                  <td class="px-3 py-2 text-gray-700">{{ step.step_no }}</td>
                  <td class="px-3 py-2 text-gray-700">{{ step.step_code }}</td>
                  <td class="px-3 py-2 font-medium text-gray-900">{{ step.step_name }}</td>
                  <td class="px-3 py-2 text-xs text-gray-600">{{ step.hierarchy_path }}</td>
                  <td class="px-3 py-2">
                    <span :class="stepStatusClass(step.status)">{{ stepStatusLabel(step.status) }}</span>
                  </td>
                  <td class="px-3 py-2 text-gray-600">{{ formatDateTime(step.started_at) }}</td>
                  <td class="px-3 py-2 text-gray-600">{{ formatDateTime(step.ended_at) }}</td>
                  <td class="px-3 py-2 text-right text-gray-700">{{ step.material_plan_count }}</td>
                  <td class="px-3 py-2 text-right text-gray-700">{{ step.material_actual_count }}</td>
                  <td class="px-3 py-2 text-right text-gray-700">{{ step.equipment_assignment_count }}</td>
                  <td class="px-3 py-2 text-right text-gray-700">{{ step.open_deviation_count }}</td>
                  <td class="px-3 py-2">
                    <button class="px-2 py-1 text-xs rounded border hover:bg-gray-100" type="button" @click="openStep(step)">
                      {{ t('batch.edit.viewStep') }}
                    </button>
                  </td>
                </tr>
                <tr v-if="steps.length === 0">
                  <td class="px-3 py-6 text-center text-gray-500" colspan="12">{{ t('batch.edit.executionEmpty') }}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>
      </template>
    </div>
  </AdminLayout>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, useRouter } from 'vue-router'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import { formatProcessPath } from '@/lib/recipeProcessTree'
import { supabase } from '@/lib/supabase'

type ExecutionStep = {
  id: string
  step_no: number
  step_code: string
  step_name: string
  status: string
  started_at: string | null
  ended_at: string | null
  hierarchy_path: string
  hierarchy_depth: number
  material_plan_count: number
  material_actual_count: number
  equipment_assignment_count: number
  open_deviation_count: number
}

type ExecutionGroup = {
  path: string
  depth: number
  status: string
  completed: number
  total: number
}

const route = useRoute()
const router = useRouter()
const { t } = useI18n()

const batchId = computed(() => route.params.batchId as string | undefined)
const pageTitle = computed(() => t('batch.edit.executionSummaryPageTitle'))
const loading = ref(false)
const loadError = ref('')
const detail = ref<Record<string, unknown> | null>(null)

const batch = computed(() => asRecord(detail.value?.batch) ?? {})
const summary = computed(() => asRecord(detail.value?.execution_summary) ?? {})
const steps = computed<ExecutionStep[]>(() => asArray(detail.value?.steps).map(normalizeStep))
const hierarchyGroups = computed<ExecutionGroup[]>(() => {
  const groups = new Map<string, ExecutionStep[]>()
  for (const step of steps.value) {
    if (!step.hierarchy_path || step.hierarchy_path === '—') continue
    const parts = step.hierarchy_path.split(' / ').map((part) => part.trim()).filter(Boolean)
    const groupDepth = Math.max(parts.length - 1, 1)
    for (let index = 0; index < groupDepth; index += 1) {
      const key = parts.slice(0, index + 1).join(' / ')
      const list = groups.get(key) ?? []
      list.push(step)
      groups.set(key, list)
    }
  }
  return Array.from(groups.entries())
    .map(([path, groupSteps]) => ({
      path,
      depth: Math.max(path.split(' / ').length - 1, 0),
      status: deriveGroupStatus(groupSteps),
      completed: groupSteps.filter(isCompleteLikeStatus).length,
      total: groupSteps.length,
    }))
    .sort((a, b) => a.path.localeCompare(b.path))
})
const batchCodeText = computed(() => safeText(batch.value.batch_code) || '—')
const batchStatusText = computed(() => humanizeToken(batch.value.status))
const totalStepCount = computed(() => Number(summary.value.step_count ?? steps.value.length))
const completedStepCount = computed(() => Number(summary.value.completed_step_count ?? steps.value.filter((step) => step.status === 'completed').length))
const openDeviationCount = computed(() => Number(summary.value.open_deviation_count ?? steps.value.reduce((total, step) => total + step.open_deviation_count, 0)))
const equipmentAssignmentCount = computed(() => Number(summary.value.equipment_assignment_count ?? steps.value.reduce((total, step) => total + step.equipment_assignment_count, 0)))
const materialActualCount = computed(() => Number(summary.value.material_actual_count ?? steps.value.reduce((total, step) => total + step.material_actual_count, 0)))
const inventoryMovementCount = computed(() => Number(summary.value.inventory_movement_count ?? asArray(detail.value?.inventory_movements).length))
const currentStepText = computed(() => {
  const currentStep = asRecord(summary.value.current_step)
  if (currentStep) {
    const stepNo = Number(currentStep.step_no ?? 0)
    const stepName = safeText(currentStep.step_name)
    return stepName ? `${stepNo}. ${stepName}` : String(stepNo || '—')
  }
  const fallback = steps.value.find((step) => ['in_progress', 'ready', 'hold', 'open'].includes(step.status))
  return fallback ? `${fallback.step_no}. ${fallback.step_name}` : t('batch.edit.executionNoCurrentStep')
})

onMounted(() => {
  void loadDetail()
})

watch(batchId, () => {
  void loadDetail()
})

async function loadDetail() {
  if (!batchId.value) {
    detail.value = null
    loadError.value = t('batch.edit.stepDetailNotFound')
    return
  }
  try {
    loading.value = true
    loadError.value = ''
    const { data, error } = await supabase.rpc('batch_execution_detail_get', {
      p_batch_id: batchId.value,
    })
    if (error) throw error
    detail.value = asRecord(data)
  } catch (err) {
    console.error(err)
    detail.value = null
    loadError.value = extractErrorMessage(err)
      ? `${t('batch.edit.executionLoadFailed')} (${extractErrorMessage(err)})`
      : t('batch.edit.executionLoadFailed')
  } finally {
    loading.value = false
  }
}

async function goBackToBatch() {
  if (!batchId.value) {
    await router.push({ name: 'batches' })
    return
  }
  await router.push({ name: 'batchEdit', params: { batchId: batchId.value } })
}

async function openStep(step: ExecutionStep) {
  if (!batchId.value) return
  await router.push({
    name: 'batchStepExecution',
    params: {
      batchId: batchId.value,
      stepId: step.id,
    },
    query: { from: 'summary' },
  })
}

function normalizeStep(value: unknown): ExecutionStep {
  const row = asRecord(value) ?? {}
  const hierarchy = asRecord(asRecord(row.planned_params)?.hierarchy) ?? asRecord(asRecord(row.snapshot_json)?.hierarchy)
  return {
    id: String(row?.id ?? ''),
    step_no: Number(row?.step_no ?? 0),
    step_code: String(row?.step_code ?? ''),
    step_name: String(row?.step_name ?? ''),
    status: String(row?.status ?? 'open'),
    started_at: toNullableString(row.started_at),
    ended_at: toNullableString(row.ended_at),
    hierarchy_path: formatProcessPath(hierarchy) || '—',
    hierarchy_depth: Number(hierarchy?.depth ?? 0),
    material_plan_count: Number(row?.material_plan_count ?? row?.planned_material_count ?? 0),
    material_actual_count: Number(row?.material_actual_count ?? row?.actual_material_count ?? 0),
    equipment_assignment_count: Number(row?.equipment_assignment_count ?? 0),
    open_deviation_count: Number(row?.open_deviation_count ?? row?.deviation_count ?? 0),
  }
}

function deriveGroupStatus(groupSteps: ExecutionStep[]) {
  if (groupSteps.length === 0) return 'pending'
  if (groupSteps.every(isCompleteLikeStatus)) return 'completed'
  if (groupSteps.some((step) => step.status === 'hold' || step.open_deviation_count > 0)) return 'attention'
  if (groupSteps.some((step) => step.status === 'in_progress')) return 'in_progress'
  if (groupSteps.some((step) => step.status === 'ready')) return 'ready'
  if (groupSteps.some(isCompleteLikeStatus)) return 'in_progress'
  return 'pending'
}

function isCompleteLikeStatus(step: ExecutionStep) {
  return ['completed', 'skipped', 'cancelled'].includes(step.status)
}

function formatDateTime(value: string | null | undefined) {
  if (!value) return '—'
  try {
    return new Date(value).toLocaleString()
  } catch {
    return value
  }
}

function stepStatusLabel(status: string | null | undefined) {
  switch (status) {
    case 'open':
      return t('batch.edit.stepStatusOptions.open')
    case 'ready':
      return t('batch.edit.stepStatusOptions.ready')
    case 'in_progress':
      return t('batch.edit.stepStatusOptions.inProgress')
    case 'hold':
      return t('batch.edit.stepStatusOptions.hold')
    case 'completed':
      return t('batch.edit.stepStatusOptions.completed')
    case 'attention':
      return t('batch.edit.stepStatusOptions.attention')
    case 'pending':
      return t('batch.edit.stepStatusOptions.pending')
    case 'skipped':
      return t('batch.edit.stepStatusOptions.skipped')
    case 'cancelled':
      return t('batch.edit.stepStatusOptions.cancelled')
    default:
      return humanizeToken(status)
  }
}

function stepStatusClass(status: string | null | undefined) {
  switch (status) {
    case 'completed':
      return 'inline-flex rounded-full bg-green-100 px-2 py-1 text-xs font-medium text-green-700'
    case 'in_progress':
      return 'inline-flex rounded-full bg-blue-100 px-2 py-1 text-xs font-medium text-blue-700'
    case 'ready':
      return 'inline-flex rounded-full bg-indigo-100 px-2 py-1 text-xs font-medium text-indigo-700'
    case 'hold':
    case 'attention':
      return 'inline-flex rounded-full bg-amber-100 px-2 py-1 text-xs font-medium text-amber-700'
    case 'pending':
      return 'inline-flex rounded-full bg-gray-100 px-2 py-1 text-xs font-medium text-gray-700'
    case 'skipped':
      return 'inline-flex rounded-full bg-gray-100 px-2 py-1 text-xs font-medium text-gray-700'
    case 'cancelled':
      return 'inline-flex rounded-full bg-red-100 px-2 py-1 text-xs font-medium text-red-700'
    default:
      return 'inline-flex rounded-full bg-gray-100 px-2 py-1 text-xs font-medium text-gray-700'
  }
}

function asRecord(value: unknown) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null
  return value as Record<string, unknown>
}

function asArray(value: unknown) {
  return Array.isArray(value) ? value : []
}

function safeText(value: unknown) {
  if (typeof value !== 'string') return ''
  const trimmed = value.trim()
  return trimmed.length ? trimmed : ''
}

function toNullableString(value: unknown) {
  return typeof value === 'string' ? value : null
}

function humanizeToken(value: unknown) {
  const normalized = safeText(value)
  if (!normalized) return '—'
  return normalized
    .replace(/_/g, ' ')
    .replace(/\b\w/g, (char) => char.toUpperCase())
}

function extractErrorMessage(err: unknown) {
  if (!err) return ''
  if (err instanceof Error) return err.message
  if (typeof err === 'object') {
    const maybe = err as { message?: unknown }
    return typeof maybe.message === 'string' ? maybe.message : ''
  }
  return String(err)
}
</script>
