<template>
  <div
    v-if="open && batch"
    class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4"
    @keydown.enter.capture="handleEnterShortcut"
  >
    <div class="w-full max-w-2xl bg-white rounded-xl shadow-lg border border-gray-200">
      <header class="px-4 py-3 border-b">
        <h3 class="text-lg font-semibold text-gray-800">{{ dialogTitle }}</h3>
        <p v-if="preview?.action" class="mt-1 text-xs text-gray-500">{{ actionLabel }}</p>
      </header>
      <div class="px-4 py-4 space-y-4 text-sm text-gray-700">
        <p>{{ t('batch.delete.confirm', { code: batch.batch_code }) }}</p>
        <p class="text-xs text-gray-500">{{ isAdmin ? t('batch.delete.adminWarning') : t('batch.delete.warning') }}</p>

        <div v-if="previewLoading" class="rounded border border-gray-200 bg-gray-50 px-3 py-2 text-xs text-gray-500">
          {{ t('batch.delete.previewLoading') }}
        </div>

        <div v-else-if="preview" class="space-y-3">
          <div class="grid grid-cols-2 gap-2 sm:grid-cols-4">
            <div class="rounded border border-gray-200 px-3 py-2">
              <div class="text-[11px] text-gray-500">{{ t('batch.delete.rollbackCount') }}</div>
              <div class="mt-1 text-base font-semibold text-gray-900">{{ rollbackCount }}</div>
            </div>
            <div class="rounded border border-gray-200 px-3 py-2">
              <div class="text-[11px] text-gray-500">{{ t('batch.delete.taxReportCount') }}</div>
              <div class="mt-1 text-base font-semibold text-gray-900">{{ taxReportCount }}</div>
            </div>
            <div class="rounded border border-gray-200 px-3 py-2">
              <div class="text-[11px] text-gray-500">{{ t('batch.delete.lotCount') }}</div>
              <div class="mt-1 text-base font-semibold text-gray-900">{{ countValue('lot_ref_count') }}</div>
            </div>
            <div class="rounded border border-gray-200 px-3 py-2">
              <div class="text-[11px] text-gray-500">{{ t('batch.delete.mesHistoryCount') }}</div>
              <div class="mt-1 text-base font-semibold text-gray-900">{{ countValue('mes_history_count') }}</div>
            </div>
          </div>

          <div v-if="hasBlockers" class="rounded border border-red-200 bg-red-50 px-3 py-2 text-xs text-red-700">
            <div class="font-semibold">{{ t('batch.delete.blockersTitle') }}</div>
            <ul class="mt-1 list-disc pl-4">
              <li v-for="blocker in blockers" :key="blocker.movement_id || blocker.reason || blocker.doc_no || 'blocker'">
                {{ movementLabel(blocker) }}
              </li>
            </ul>
          </div>

          <div v-if="rollbackPlan.length" class="rounded border border-gray-200">
            <div class="border-b px-3 py-2 text-xs font-semibold text-gray-700">{{ t('batch.delete.rollbackPlanTitle') }}</div>
            <div class="max-h-36 overflow-auto divide-y divide-gray-100">
              <div v-for="movement in rollbackPlan" :key="movement.movement_id" class="px-3 py-2 text-xs">
                <div class="font-medium text-gray-800">{{ movementLabel(movement) }}</div>
                <div class="text-gray-500">{{ movement.rollback_rpc }}</div>
              </div>
            </div>
          </div>

          <div v-if="preservedMovements.length" class="rounded border border-amber-200 bg-amber-50 px-3 py-2 text-xs text-amber-800">
            <div class="font-semibold">{{ t('batch.delete.preservedMovementsTitle') }}</div>
            <div class="mt-1">{{ t('batch.delete.preservedMovementsDetail') }}</div>
            <div class="mt-2 max-h-32 overflow-auto divide-y divide-amber-100 rounded border border-amber-200 bg-white">
              <div v-for="movement in preservedMovements" :key="movement.movement_id" class="px-3 py-2">
                {{ movementLabel(movement) }}
              </div>
            </div>
          </div>

          <div v-if="affectedTaxReports.length" class="rounded border border-amber-200 bg-amber-50 px-3 py-2 text-xs text-amber-800">
            <div class="font-semibold">{{ t('batch.delete.taxImpactTitle') }}</div>
            <div class="mt-1">{{ t('batch.delete.taxImpactDetail', { count: affectedTaxReports.length }) }}</div>
            <div class="mt-1 flex flex-wrap gap-1">
              <span
                v-for="report in affectedTaxReports"
                :key="report.tax_report_id"
                class="rounded border border-amber-300 bg-white px-2 py-0.5"
              >
                {{ report.tax_year }}/{{ String(report.tax_month ?? '').padStart(2, '0') }} {{ report.status }}
              </span>
            </div>
          </div>
        </div>

        <label class="block text-xs text-gray-600">
          {{ requiresReason ? t('batch.delete.cancelReason') : t('batch.delete.archiveReason') }}
          <textarea v-model.trim="reason" rows="3" class="mt-1 w-full rounded border px-3 py-2 text-sm" />
        </label>
      </div>
      <footer class="px-4 py-3 border-t flex items-center justify-end gap-2">
        <button class="px-3 py-2 rounded border hover:bg-gray-50" type="button" @click="emit('cancel')">{{ t('common.cancel') }}</button>
        <button class="px-3 py-2 rounded bg-red-600 text-white hover:bg-red-700 disabled:opacity-50" type="button" :disabled="confirmDisabled" @click="emit('confirm', reason)">{{ loading ? t('common.loading') : confirmLabel }}</button>
      </footer>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { runDialogEnterAction, shouldRunDialogEnterAction } from '@/lib/dialogKeyboard'

interface BatchRef {
  batch_code: string
}

type DeletePreviewMovement = {
  movement_id?: string
  doc_no?: string | null
  movement_intent?: string | null
  rollback_rpc?: string | null
  reason?: string | null
  preserve_reason?: string | null
  status?: string | null
}

type DeleteTaxReportImpact = {
  tax_report_id?: string
  tax_year?: number | null
  tax_month?: number | null
  status?: string | null
}

type DeletePreview = {
  action?: string | null
  can_execute?: boolean | null
  counts?: Record<string, number | null | undefined> | null
  rollback_plan?: DeletePreviewMovement[] | null
  preserved_movements?: DeletePreviewMovement[] | null
  affected_tax_reports?: DeleteTaxReportImpact[] | null
  blockers?: DeletePreviewMovement[] | null
  unsupported_movements?: DeletePreviewMovement[] | null
}

const props = defineProps<{
  open: boolean
  batch: BatchRef | null
  loading: boolean
  preview: DeletePreview | null
  previewLoading: boolean
  isAdmin: boolean
}>()
const emit = defineEmits<{
  cancel: []
  confirm: [reason: string]
}>()

const { t } = useI18n()
const reason = ref('')

const rollbackPlan = computed(() => props.preview?.rollback_plan ?? [])
const preservedMovements = computed(() => props.preview?.preserved_movements ?? [])
const blockers = computed(() => props.preview?.blockers ?? props.preview?.unsupported_movements ?? [])
const affectedTaxReports = computed(() => props.preview?.affected_tax_reports ?? [])
const rollbackCount = computed(() => rollbackPlan.value.length)
const taxReportCount = computed(() => affectedTaxReports.value.length)
const hasBlockers = computed(() => blockers.value.length > 0 || props.preview?.can_execute === false)
const previewRequired = computed(() => props.isAdmin)
const requiresReason = computed(() => props.isAdmin && props.preview?.action !== 'delete')
const dialogTitle = computed(() => {
  if (props.preview?.action === 'rollback_and_void' || props.preview?.action === 'archive_only') {
    return t('batch.delete.cancelTitle')
  }
  return t('batch.delete.title')
})
const actionLabel = computed(() => {
  const action = props.preview?.action
  if (action === 'rollback_and_void') return t('batch.delete.actionRollbackAndVoid')
  if (action === 'archive_only') return t('batch.delete.actionArchiveOnly')
  if (action === 'already_archived') return t('batch.delete.actionAlreadyArchived')
  return t('batch.delete.actionDelete')
})
const confirmLabel = computed(() => {
  if (props.preview?.action === 'rollback_and_void' || props.preview?.action === 'archive_only') {
    return t('batch.delete.cancelButton')
  }
  return t('common.delete')
})
const confirmDisabled = computed(() => {
  if (props.loading || props.previewLoading || hasBlockers.value) return true
  if (previewRequired.value && !props.preview) return true
  return requiresReason.value && reason.value.trim().length === 0
})

function countValue(key: string) {
  return props.preview?.counts?.[key] ?? 0
}

function movementLabel(movement: DeletePreviewMovement) {
  return [
    movement.doc_no,
    movement.movement_intent,
    movement.reason,
    movement.preserve_reason,
    movement.status,
  ].filter(Boolean).join(' / ') || movement.movement_id || '-'
}

function confirmFromEnter() {
  if (confirmDisabled.value) return
  emit('confirm', reason.value)
}

function handleEnterShortcut(event: KeyboardEvent) {
  runDialogEnterAction(event, confirmFromEnter)
}

function handleWindowKeydown(event: KeyboardEvent) {
  if (!props.open || !props.batch || !shouldRunDialogEnterAction(event)) return
  event.preventDefault()
  confirmFromEnter()
}

watch(
  () => props.open && Boolean(props.batch),
  (open) => {
    if (open) {
      reason.value = ''
      window.addEventListener('keydown', handleWindowKeydown)
    } else {
      window.removeEventListener('keydown', handleWindowKeydown)
    }
  },
  { immediate: true },
)

onBeforeUnmount(() => {
  window.removeEventListener('keydown', handleWindowKeydown)
})
</script>
