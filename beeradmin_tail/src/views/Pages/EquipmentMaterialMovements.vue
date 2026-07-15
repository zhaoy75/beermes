<template>
  <component :is="embedded ? 'div' : AdminLayout">
    <PageBreadcrumb v-if="!embedded" :pageTitle="pageTitle" />
    <div class="space-y-4">
      <header v-if="!embedded" class="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
        <div>
          <h1 class="text-xl font-semibold text-gray-900">{{ pageTitle }}</h1>
          <p class="text-sm text-gray-500">{{ t('equipmentMaterialManagement.subtitle') }}</p>
        </div>
        <button class="inline-flex h-9 items-center gap-2 rounded border border-gray-300 px-3 text-sm hover:bg-gray-50" type="button" @click="refreshActiveTab">
          <RefreshCw class="h-4 w-4" />{{ t('common.refresh') }}
        </button>
      </header>

      <div v-if="!embedded" class="inline-flex rounded border border-gray-300 bg-white p-0.5">
        <button v-for="tab in tabs" :key="tab.value" class="h-8 px-3 text-sm" :class="activeTab === tab.value ? 'rounded bg-gray-900 text-white' : 'text-gray-600'" type="button" @click="openTab(tab.value)">{{ tab.label }}</button>
      </div>

      <template v-if="activeTab === 'history'">
        <section class="grid grid-cols-1 gap-3 border-y border-gray-200 bg-white py-4 md:grid-cols-4">
          <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.filters.keyword') }}</span><input v-model.trim="historyFilters.keyword" class="h-9 w-full rounded border border-gray-300 px-2" type="search" /></label>
          <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.filters.site') }}</span><select v-model="historyFilters.siteId" class="h-9 w-full rounded border border-gray-300 bg-white px-2"><option value="">{{ t('common.all') }}</option><option v-for="site in siteOptions" :key="site.id" :value="site.id">{{ site.label }}</option></select></label>
          <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.filters.equipment') }}</span><select v-model="historyFilters.equipmentId" class="h-9 w-full rounded border border-gray-300 bg-white px-2"><option value="">{{ t('common.all') }}</option><option v-for="equipment in equipmentOptions" :key="equipment.id" :value="equipment.id">{{ equipment.label }}</option></select></label>
          <button class="inline-flex h-9 items-center justify-center gap-2 self-end rounded border border-gray-300 px-3 text-sm hover:bg-gray-50" type="button" :disabled="historyLoading" @click="loadHistory"><RefreshCw class="h-4 w-4" />{{ t('common.refresh') }}</button>
        </section>
        <div v-if="historyError" class="border-l-4 border-red-500 bg-red-50 px-4 py-3 text-sm text-red-700">{{ historyError }}</div>
        <section class="overflow-x-auto border-y border-gray-200 bg-white">
          <table class="min-w-[1150px] w-full text-sm">
            <thead class="bg-gray-50 text-xs font-semibold text-gray-600"><tr><th class="px-3 py-2 text-left">{{ t('equipmentMaterialMovements.table.time') }}</th><th class="px-3 py-2 text-left">{{ t('equipmentMaterialMovements.table.document') }}</th><th class="px-3 py-2 text-left">{{ t('equipmentMaterialMovements.table.material') }}</th><th class="px-3 py-2 text-left">{{ t('equipmentMaterialMovements.table.lot') }}</th><th class="px-3 py-2 text-left">{{ t('equipmentMaterialMovements.table.source') }}</th><th class="px-3 py-2 text-left">{{ t('equipmentMaterialMovements.table.destination') }}</th><th class="px-3 py-2 text-right">{{ t('equipmentMaterialMovements.table.qty') }}</th><th class="px-3 py-2 text-left">{{ t('equipmentMaterialMovements.table.intent') }}</th><th class="px-3 py-2 text-right">{{ t('common.actions') }}</th></tr></thead>
            <tbody class="divide-y divide-gray-100">
              <tr v-if="historyLoading"><td class="px-3 py-8 text-center text-gray-500" colspan="9">{{ t('common.loading') }}</td></tr>
              <tr v-else-if="historyRows.length === 0"><td class="px-3 py-8 text-center text-gray-500" colspan="9">{{ t('common.noData') }}</td></tr>
              <tr v-for="row in historyRows" v-else :key="row.movement_line_id" class="hover:bg-gray-50">
                <td class="whitespace-nowrap px-3 py-2">{{ formatJstDateTime(row.movement_at) }}</td><td class="px-3 py-2 font-mono text-xs">{{ row.doc_no }}</td><td class="px-3 py-2">{{ row.material_name || row.material_code || '—' }}</td><td class="px-3 py-2 font-mono text-xs">{{ row.lot_no }}</td><td class="px-3 py-2">{{ locationLabel(row.source_site_name, row.source_equipment_code) }}</td><td class="px-3 py-2">{{ locationLabel(row.destination_site_name, row.destination_equipment_code) }}</td><td class="px-3 py-2 text-right">{{ quantity(row.qty, row.uom_code) }}</td><td class="px-3 py-2">{{ intentLabel(row) }}</td>
                <td class="px-3 py-2 text-right"><button v-if="canReverse(row)" class="inline-flex h-8 items-center gap-1 rounded border border-gray-300 px-2 text-xs hover:bg-gray-100" type="button" @click="openReverse(row)"><Undo2 class="h-3.5 w-3.5" />{{ t('equipmentMaterialMovements.actions.reverse') }}</button></td>
              </tr>
            </tbody>
          </table>
        </section>
      </template>

      <template v-else-if="activeTab === 'register'">
        <section class="border-y border-gray-200 bg-white py-4">
          <form class="space-y-4" @submit.prevent="previewTransfer">
            <div class="grid grid-cols-1 gap-3 md:grid-cols-3">
              <div class="flex flex-col gap-2 md:col-span-3 sm:flex-row sm:items-end">
                <label class="min-w-0 flex-1 text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.sourceSearch') }}</span><input v-model.trim="positionKeyword" class="h-9 w-full rounded border border-gray-300 px-2" type="search" @keyup.enter.prevent="loadPositionPage(true)" /></label>
                <button class="h-9 rounded border border-gray-300 px-3 text-sm" type="button" :disabled="positionsLoading" @click="loadPositionPage(true)">{{ t('common.search') }}</button>
                <button v-if="positionsLoadedCount < positionsTotal" class="h-9 rounded border border-gray-300 px-3 text-sm" type="button" :disabled="positionsLoading" @click="loadPositionPage(false)">{{ t('equipmentMaterialMovements.loadMore', { shown: positions.length, total: positionsTotal }) }}</button>
              </div>
              <p v-if="positionError" class="text-sm text-red-700 md:col-span-3">{{ positionError }}</p>
              <label class="text-sm md:col-span-2"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.transfer.source') }}</span><select v-model="transferForm.sourceKey" class="h-9 w-full rounded border border-gray-300 bg-white px-2"><option value="">{{ t('common.select') }}</option><option v-for="position in positions" :key="positionKey(position)" :value="positionKey(position)">{{ positionLabel(position) }}</option></select></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.transfer.destination') }}</span><select v-model="transferForm.destinationEquipmentId" class="h-9 w-full rounded border border-gray-300 bg-white px-2"><option value="">{{ t('equipmentMaterialMovements.transfer.siteStock') }}</option><option v-for="equipment in destinationEquipmentOptions" :key="equipment.id" :value="equipment.id">{{ equipment.label }}</option></select></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.transfer.qty') }}</span><input v-model="transferForm.qty" class="h-9 w-full rounded border border-gray-300 px-2 text-right" min="0" step="any" type="number" /></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.transfer.time') }}</span><input v-model="transferForm.movementAt" class="h-9 w-full rounded border border-gray-300 px-2" type="datetime-local" /></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.transfer.reason') }}</span><input v-model.trim="transferForm.reason" class="h-9 w-full rounded border border-gray-300 px-2" type="text" /></label>
            </div>
            <div v-if="selectedPosition" class="grid grid-cols-3 gap-3 border-y border-gray-100 py-3 text-sm"><div><span class="block text-xs text-gray-500">{{ t('equipmentMaterialInventory.table.onHand') }}</span>{{ quantity(selectedPosition.on_hand_qty, selectedPosition.uom_code) }}</div><div><span class="block text-xs text-gray-500">{{ t('equipmentMaterialInventory.table.allocated') }}</span>{{ quantity(selectedPosition.reserved_qty, selectedPosition.uom_code) }}</div><div><span class="block text-xs text-gray-500">{{ t('equipmentMaterialInventory.table.available') }}</span>{{ quantity(selectedPosition.available_qty, selectedPosition.uom_code) }}</div></div>
            <div v-if="transferPreview" class="border-l-4 px-4 py-3 text-sm" :class="transferPreview.can_post ? 'border-emerald-500 bg-emerald-50 text-emerald-800' : 'border-red-500 bg-red-50 text-red-700'"><div class="font-medium">{{ transferPreview.can_post ? t('equipmentMaterialMovements.transfer.previewReady') : t('equipmentMaterialMovements.transfer.previewBlocked') }}</div><div v-if="transferPreview.destination">{{ t('equipmentMaterialMovements.transfer.destinationAfter') }}: {{ quantity(transferPreview.destination.after_qty, selectedPosition?.uom_code) }}</div><ul v-if="transferPreview.blockers?.length" class="mt-1 list-disc pl-5"><li v-for="blocker in transferPreview.blockers" :key="blocker.code">{{ blocker.message }}</li></ul></div>
            <p v-if="transferError" class="text-sm text-red-700">{{ transferError }}</p>
            <div class="flex justify-end gap-2"><button class="inline-flex h-9 items-center gap-2 rounded border border-gray-300 px-3 text-sm" type="submit" :disabled="transferBusy"><Eye class="h-4 w-4" />{{ t('equipmentMaterialMovements.actions.preview') }}</button><button class="inline-flex h-9 items-center gap-2 rounded bg-brand-500 px-3 text-sm text-white disabled:opacity-50" type="button" :disabled="transferBusy || !transferPreview?.can_post" @click="postTransfer"><ArrowRightLeft class="h-4 w-4" />{{ t('equipmentMaterialMovements.actions.post') }}</button></div>
          </form>
        </section>
      </template>

      <template v-else>
        <section class="border-y border-gray-200 bg-white py-4">
          <form class="space-y-4" @submit.prevent="previewDisposal">
            <div class="grid grid-cols-1 gap-3 md:grid-cols-3">
              <div class="flex flex-col gap-2 md:col-span-3 sm:flex-row sm:items-end">
                <label class="min-w-0 flex-1 text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.sourceSearch') }}</span><input v-model.trim="positionKeyword" class="h-9 w-full rounded border border-gray-300 px-2" type="search" @keyup.enter.prevent="loadPositionPage(true)" /></label>
                <button class="h-9 rounded border border-gray-300 px-3 text-sm" type="button" :disabled="positionsLoading" @click="loadPositionPage(true)">{{ t('common.search') }}</button>
                <button v-if="positionsLoadedCount < positionsTotal" class="h-9 rounded border border-gray-300 px-3 text-sm" type="button" :disabled="positionsLoading" @click="loadPositionPage(false)">{{ t('equipmentMaterialMovements.loadMore', { shown: positions.length, total: positionsTotal }) }}</button>
              </div>
              <p v-if="positionError" class="text-sm text-red-700 md:col-span-3">{{ positionError }}</p>
              <label class="text-sm md:col-span-2"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialManagement.disposal.source') }}</span><select v-model="disposalForm.sourceKey" class="h-9 w-full rounded border border-gray-300 bg-white px-2"><option value="">{{ t('common.select') }}</option><option v-for="position in positions" :key="positionKey(position)" :value="positionKey(position)">{{ positionLabel(position) }}</option></select></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialManagement.disposal.qty') }}</span><input v-model="disposalForm.qty" class="h-9 w-full rounded border border-gray-300 px-2 text-right" min="0" step="0.000001" type="number" /></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialManagement.disposal.time') }}</span><input v-model="disposalForm.movementAt" class="h-9 w-full rounded border border-gray-300 px-2" type="datetime-local" /></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialManagement.disposal.reasonCode') }}</span><select v-model="disposalForm.reasonCode" class="h-9 w-full rounded border border-gray-300 bg-white px-2"><option v-for="reason in disposalReasonOptions" :key="reason.value" :value="reason.value">{{ reason.label }}</option></select></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialManagement.disposal.reason') }}</span><input v-model.trim="disposalForm.reason" class="h-9 w-full rounded border border-gray-300 px-2" type="text" /></label>
              <label class="text-sm md:col-span-3"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialManagement.disposal.notes') }}</span><input v-model.trim="disposalForm.notes" class="h-9 w-full rounded border border-gray-300 px-2" type="text" /></label>
            </div>
            <div v-if="selectedDisposalPosition" class="grid grid-cols-3 gap-3 border-y border-gray-100 py-3 text-sm"><div><span class="block text-xs text-gray-500">{{ t('equipmentMaterialInventory.table.onHand') }}</span>{{ quantity(selectedDisposalPosition.on_hand_qty, selectedDisposalPosition.uom_code) }}</div><div><span class="block text-xs text-gray-500">{{ t('equipmentMaterialInventory.table.allocated') }}</span>{{ quantity(selectedDisposalPosition.reserved_qty, selectedDisposalPosition.uom_code) }}</div><div><span class="block text-xs text-gray-500">{{ t('equipmentMaterialInventory.table.available') }}</span>{{ quantity(selectedDisposalPosition.available_qty, selectedDisposalPosition.uom_code) }}</div></div>
            <div v-if="disposalPreview" class="border-l-4 px-4 py-3 text-sm" :class="disposalPreview.can_post ? 'border-emerald-500 bg-emerald-50 text-emerald-800' : 'border-red-500 bg-red-50 text-red-700'"><div class="font-medium">{{ disposalPreview.can_post ? t('equipmentMaterialManagement.disposal.previewReady') : t('equipmentMaterialManagement.disposal.previewBlocked') }}</div><div v-if="disposalPreview.lot">{{ t('equipmentMaterialManagement.disposal.lotAfter') }}: {{ quantity(disposalPreview.lot.after_qty, selectedDisposalPosition?.uom_code) }} / {{ disposalPreview.lot.after_status }}</div><ul v-if="disposalPreview.blockers?.length" class="mt-1 list-disc pl-5"><li v-for="blocker in disposalPreview.blockers" :key="blocker.code">{{ blocker.message }}</li></ul></div>
            <p v-if="disposalError" class="text-sm text-red-700">{{ disposalError }}</p>
            <p class="text-xs text-amber-700">{{ t('equipmentMaterialManagement.disposal.finalWarning') }}</p>
            <div class="flex justify-end gap-2"><button class="inline-flex h-9 items-center gap-2 rounded border border-gray-300 px-3 text-sm" type="submit" :disabled="disposalBusy"><Eye class="h-4 w-4" />{{ t('equipmentMaterialMovements.actions.preview') }}</button><button class="inline-flex h-9 items-center gap-2 rounded bg-red-600 px-3 text-sm text-white disabled:opacity-50" type="button" :disabled="disposalBusy || !disposalPreview?.can_post" @click="postDisposal"><Trash2 class="h-4 w-4" />{{ t('equipmentMaterialManagement.disposal.post') }}</button></div>
          </form>
        </section>
      </template>

      <div v-if="reverseDialog.open" class="fixed inset-0 z-[100000] flex items-end justify-center bg-black/40 sm:items-center" @click.self="closeReverse">
        <section class="w-full bg-white p-4 sm:max-w-md sm:rounded-lg" role="dialog" aria-modal="true"><div class="flex items-center justify-between"><h2 class="font-semibold">{{ t('equipmentMaterialMovements.reverse.title') }}</h2><button class="inline-flex h-8 w-8 items-center justify-center rounded hover:bg-gray-100" type="button" @click="closeReverse"><X class="h-4 w-4" /></button></div><label class="mt-4 block text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialMovements.transfer.reason') }}</span><input v-model.trim="reverseDialog.reason" class="h-9 w-full rounded border border-gray-300 px-2" type="text" /></label><p v-if="reverseDialog.error" class="mt-2 text-sm text-red-700">{{ reverseDialog.error }}</p><div class="mt-4 flex justify-end gap-2"><button class="h-9 rounded border border-gray-300 px-3 text-sm" type="button" @click="closeReverse">{{ t('common.cancel') }}</button><button class="inline-flex h-9 items-center gap-2 rounded bg-red-600 px-3 text-sm text-white disabled:opacity-50" type="button" :disabled="reverseDialog.saving" @click="executeReverse"><Undo2 class="h-4 w-4" />{{ t('equipmentMaterialMovements.actions.reverse') }}</button></div></section>
      </div>
    </div>
  </component>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, useRouter } from 'vue-router'
import { ArrowRightLeft, Eye, RefreshCw, Trash2, Undo2, X } from 'lucide-vue-next'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import { formatJstDateTime, jstNowDateTimeInput, parseJstDateTimeInputToIso } from '@/lib/jstDateTime'
import { createRequestKey } from '@/lib/requestKey'
import { formatRpcErrorMessage, toRpcUserError } from '@/lib/rpcErrors'
import { supabase } from '@/lib/supabase'
import { toast } from 'vue3-toastify'

type Position = { lot_id: string, site_id: string, equipment_id: string, uom_id: string, lot_no: string, material_name: string | null, material_code: string | null, site_name: string, equipment_code: string, uom_code: string, on_hand_qty: number, reserved_qty: number, available_qty: number }
type MovementRow = { movement_id: string, movement_line_id: string, doc_no: string, status: string, movement_at: string, source_site_name: string | null, destination_site_name: string | null, source_equipment_code: string | null, destination_equipment_code: string | null, material_name: string | null, material_code: string | null, lot_no: string | null, qty: number, uom_code: string, meta: Record<string, unknown> | null }
type TransferPreview = { can_post: boolean, plan_hash: string, destination?: { after_qty?: number }, blockers?: Array<{ code: string, message: string }> }
type DisposalPreview = { can_post: boolean, plan_hash: string, lot?: { after_qty?: number, after_status?: string }, blockers?: Array<{ code: string, message: string }> }
type EquipmentOptionRow = { id: string, site_id: string, equipment_code: string, equipment_status: string | null }
type ReversePreview = { can_reverse?: boolean, plan_hash?: string, blockers?: Array<{ message?: string }> }

const { t } = useI18n()
const route = useRoute()
const router = useRouter()
const { embedded = false } = defineProps<{ embedded?: boolean }>()
const pageTitle = computed(() => t('equipmentMaterialManagement.title'))
const tabs = computed(() => [
  { value: 'stock', label: t('equipmentMaterialManagement.tabs.stock') },
  { value: 'history', label: t('equipmentMaterialManagement.tabs.history') },
  { value: 'register', label: t('equipmentMaterialManagement.tabs.register') },
  { value: 'dispose', label: t('equipmentMaterialManagement.tabs.dispose') },
] as const)
const activeTab = ref<'history' | 'register' | 'dispose'>('history')
const siteOptions = ref<Array<{ id: string, label: string }>>([])
const equipmentOptions = ref<Array<{ id: string, siteId: string, label: string }>>([])
const tankEquipmentIds = ref<Set<string>>(new Set())
const positions = ref<Position[]>([])
const positionsTotal = ref(0)
const positionsLoadedCount = ref(0)
const positionsLoading = ref(false)
const positionKeyword = ref('')
const positionError = ref('')
const historyRows = ref<MovementRow[]>([])
const historyLoading = ref(false)
const historyError = ref('')
const historyFilters = reactive({ keyword: '', siteId: '', equipmentId: '' })
const transferForm = reactive({ sourceKey: '', destinationEquipmentId: '', qty: '', movementAt: jstNowDateTimeInput(), reason: '' })
const transferPreview = ref<TransferPreview | null>(null)
const transferError = ref('')
const transferBusy = ref(false)
const transferRequestKey = ref(createRequestKey())
const disposalForm = reactive({ sourceKey: '', qty: '', movementAt: jstNowDateTimeInput(), reasonCode: 'process_loss', reason: '', notes: '' })
const disposalPreview = ref<DisposalPreview | null>(null)
const disposalError = ref('')
const disposalBusy = ref(false)
const disposalRequestKey = ref(createRequestKey())
const reverseDialog = reactive<{ open: boolean, saving: boolean, error: string, reason: string, requestKey: string, row: MovementRow | null, planHash: string }>({ open: false, saving: false, error: '', reason: '', requestKey: createRequestKey(), row: null, planHash: '' })
const positionPageSize = 200

const selectedPosition = computed(() => positions.value.find((position) => positionKey(position) === transferForm.sourceKey) ?? null)
const selectedDisposalPosition = computed(() => positions.value.find((position) => positionKey(position) === disposalForm.sourceKey) ?? null)
const destinationEquipmentOptions = computed(() => equipmentOptions.value.filter((equipment) => equipment.siteId === selectedPosition.value?.site_id && equipment.id !== selectedPosition.value?.equipment_id && tankEquipmentIds.value.has(equipment.id)))
const disposalReasonOptions = computed(() => [
  'quality_failure', 'contamination', 'expired', 'process_loss', 'spill', 'sampling_loss', 'other',
].map((value) => ({ value, label: t(`equipmentMaterialManagement.disposal.reasons.${value}`) })))

function positionKey(position: Position) { return `${position.lot_id}:${position.site_id}:${position.equipment_id}:${position.uom_id}` }
function positionLabel(position: Position) { return `${position.equipment_code} / ${position.material_name || position.material_code || '—'} / ${position.lot_no} / ${quantity(position.available_qty, position.uom_code)}` }
function quantity(value: unknown, uom: string | null | undefined) { const number = Number(value ?? 0); return `${Number.isFinite(number) ? number.toLocaleString(undefined, { maximumFractionDigits: 6 }) : '0'} ${uom || ''}`.trim() }
function locationLabel(site: string | null, equipment: string | null) { return [site, equipment].filter(Boolean).join(' / ') || '—' }
function intentLabel(row: MovementRow) { return String(row.meta?.intent ?? row.meta?.source ?? '—') }
function canReverse(row: MovementRow) { return row.status === 'posted' && row.meta?.schema_code === 'equipment_material_movement_v1' && !row.meta?.reversed_by_movement_id && row.meta?.intent !== 'reversal' }
function payloadRows<T>(value: unknown): T[] {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return []
  const rows = (value as { rows?: unknown }).rows
  return Array.isArray(rows) ? rows as T[] : []
}

async function loadOptionsAndPositions() {
  const [siteResult, equipmentResult, tankResult] = await Promise.all([
    supabase.from('mst_sites').select('id, name').eq('active', true).order('name'),
    supabase.from('mst_equipment').select('id, site_id, equipment_code, name_i18n, equipment_status').eq('is_active', true).in('equipment_status', ['available', 'in_use']).order('equipment_code'),
    supabase.from('mst_equipment_tank').select('equipment_id'),
  ])
  if (siteResult.error) throw siteResult.error
  if (equipmentResult.error) throw equipmentResult.error
  if (tankResult.error) throw tankResult.error
  siteOptions.value = (siteResult.data ?? []).map((row) => ({ id: String(row.id), label: String(row.name ?? row.id) }))
  const equipmentRows = (equipmentResult.data ?? []) as unknown as EquipmentOptionRow[]
  equipmentOptions.value = equipmentRows.map((row) => ({ id: String(row.id), siteId: String(row.site_id), label: String(row.equipment_code ?? row.id) }))
  tankEquipmentIds.value = new Set((tankResult.data ?? []).map((row) => String(row.equipment_id)))
  await loadPositionPage(true)
}

async function loadPositionPage(reset: boolean) {
  positionsLoading.value = true
  positionError.value = ''
  try {
    const offset = reset ? 0 : positionsLoadedCount.value
    const { data, error } = await supabase.rpc('equipment_material_inventory_get', {
      p_filter: { keyword: positionKeyword.value || null, limit: positionPageSize, offset },
    })
    if (error) throw toRpcUserError(error)
    const nextRows = payloadRows<Position>(data)
    const payload = data as { total?: unknown } | null
    positionsTotal.value = Number(payload?.total ?? nextRows.length)
    if (reset) {
      positions.value = nextRows
      positionsLoadedCount.value = nextRows.length
    } else {
      const merged = new Map(positions.value.map((position) => [positionKey(position), position]))
      nextRows.forEach((position) => merged.set(positionKey(position), position))
      positions.value = [...merged.values()]
      positionsLoadedCount.value += nextRows.length
    }
  } catch (error) {
    positionError.value = formatRpcErrorMessage(error)
  } finally {
    positionsLoading.value = false
  }
}

async function loadExactRoutePosition() {
  const lotId = String(route.query.lot ?? '')
  const siteId = String(route.query.site ?? '')
  const equipmentId = String(route.query.equipment ?? '')
  const uomId = String(route.query.uom ?? '')
  if (!lotId || !siteId || !equipmentId || !uomId) return null

  const { data, error } = await supabase.rpc('equipment_material_inventory_get', {
    p_filter: { lot_id: lotId, site_id: siteId, equipment_id: equipmentId, uom_id: uomId, limit: 1 },
  })
  if (error) throw toRpcUserError(error)
  const source = payloadRows<Position>(data)[0] ?? null
  if (source && !positions.value.some((position) => positionKey(position) === positionKey(source))) {
    positions.value = [source, ...positions.value]
  }
  return source
}

async function selectExactRoutePosition() {
  try {
    const source = await loadExactRoutePosition()
    if (!source) return
    if (route.query.tab === 'dispose') disposalForm.sourceKey = positionKey(source)
    else if (route.query.tab === 'register') transferForm.sourceKey = positionKey(source)
  } catch (error) {
    positionError.value = formatRpcErrorMessage(error)
  }
}

async function loadHistory() {
  historyLoading.value = true; historyError.value = ''
  try { const { data, error } = await supabase.rpc('equipment_material_movement_get', { p_filter: { keyword: historyFilters.keyword || null, site_id: historyFilters.siteId || null, equipment_id: historyFilters.equipmentId || null, limit: 500 } }); if (error) throw toRpcUserError(error); historyRows.value = payloadRows<MovementRow>(data) } catch (error) { historyError.value = formatRpcErrorMessage(error) } finally { historyLoading.value = false }
}

function transferPayload() {
  const position = selectedPosition.value
  return position ? { request_key: transferRequestKey.value, source_lot_id: position.lot_id, source_site_id: position.site_id, source_equipment_id: position.equipment_id, destination_site_id: position.site_id, destination_equipment_id: transferForm.destinationEquipmentId || null, qty: Number(transferForm.qty), uom_id: position.uom_id, movement_at: parseJstDateTimeInputToIso(transferForm.movementAt), reason: transferForm.reason || null } : null
}

async function previewTransfer() { const payload = transferPayload(); if (!payload || !payload.movement_at || !payload.reason || !Number.isFinite(payload.qty) || payload.qty <= 0) { transferError.value = t('equipmentMaterialMovements.transfer.validation'); return } transferBusy.value = true; transferError.value = ''; try { const { data, error } = await supabase.rpc('equipment_material_transfer_preview', { p_doc: payload }); if (error) throw toRpcUserError(error); transferPreview.value = data as TransferPreview } catch (error) { transferError.value = formatRpcErrorMessage(error) } finally { transferBusy.value = false } }
async function postTransfer() { const payload = transferPayload(); if (!payload || !transferPreview.value?.can_post) return; transferBusy.value = true; try { const { error } = await supabase.rpc('equipment_material_transfer_post', { p_doc: { ...payload, expected_plan_hash: transferPreview.value.plan_hash } }); if (error) throw toRpcUserError(error); toast.success(t('equipmentMaterialMovements.transfer.posted')); transferPreview.value = null; transferRequestKey.value = createRequestKey(); await loadOptionsAndPositions(); await loadHistory(); await router.push({ path: '/equipment-materials', query: { tab: 'history' } }) } catch (error) { transferError.value = formatRpcErrorMessage(error) } finally { transferBusy.value = false } }

function disposalPayload() {
  const position = selectedDisposalPosition.value
  return position ? {
    request_key: disposalRequestKey.value,
    source_lot_id: position.lot_id,
    source_site_id: position.site_id,
    source_equipment_id: position.equipment_id,
    qty: Number(disposalForm.qty),
    uom_id: position.uom_id,
    movement_at: parseJstDateTimeInputToIso(disposalForm.movementAt),
    reason_code: disposalForm.reasonCode,
    reason: disposalForm.reason || null,
    notes: disposalForm.notes || null,
  } : null
}

async function previewDisposal() {
  const payload = disposalPayload()
  if (!payload || !payload.movement_at || !payload.reason || !payload.reason_code || !Number.isFinite(payload.qty) || payload.qty <= 0) {
    disposalError.value = t('equipmentMaterialManagement.disposal.validation')
    return
  }
  disposalBusy.value = true
  disposalError.value = ''
  try {
    const { data, error } = await supabase.rpc('equipment_material_dispose_preview', { p_doc: payload })
    if (error) throw toRpcUserError(error)
    disposalPreview.value = data as DisposalPreview
  } catch (error) {
    disposalError.value = formatRpcErrorMessage(error)
  } finally {
    disposalBusy.value = false
  }
}

async function postDisposal() {
  const payload = disposalPayload()
  if (!payload || !disposalPreview.value?.can_post) return
  disposalBusy.value = true
  disposalError.value = ''
  try {
    const { error } = await supabase.rpc('equipment_material_dispose_post', {
      p_doc: { ...payload, expected_plan_hash: disposalPreview.value.plan_hash },
    })
    if (error) throw toRpcUserError(error)
    toast.success(t('equipmentMaterialManagement.disposal.posted'))
    disposalPreview.value = null
    disposalRequestKey.value = createRequestKey()
    await Promise.all([loadOptionsAndPositions(), loadHistory()])
    await router.push({ path: '/equipment-materials', query: { tab: 'history' } })
  } catch (error) {
    disposalError.value = formatRpcErrorMessage(error)
  } finally {
    disposalBusy.value = false
  }
}

function openTab(tab: 'stock' | 'history' | 'register' | 'dispose') {
  void router.push({ path: '/equipment-materials', query: { tab } })
}

function refreshActiveTab() {
  if (activeTab.value === 'history') void loadHistory()
  else void loadOptionsAndPositions()
}

async function openReverse(row: MovementRow) { reverseDialog.open = true; reverseDialog.row = row; reverseDialog.reason = ''; reverseDialog.requestKey = createRequestKey(); reverseDialog.error = ''; reverseDialog.planHash = ''; try { const { data, error } = await supabase.rpc('equipment_material_movement_reverse', { p_movement_id: row.movement_id, p_doc: {} }); if (error) throw toRpcUserError(error); const plan = data as ReversePreview; if (!plan?.can_reverse) throw new Error(plan?.blockers?.[0]?.message || t('equipmentMaterialMovements.reverse.blocked')); reverseDialog.planHash = String(plan.plan_hash ?? '') } catch (error) { reverseDialog.error = formatRpcErrorMessage(error) } }
function closeReverse() { if (!reverseDialog.saving) reverseDialog.open = false }
async function executeReverse() { if (!reverseDialog.row || !reverseDialog.planHash || !reverseDialog.reason) { reverseDialog.error = t('equipmentMaterialMovements.reverse.reasonRequired'); return } reverseDialog.saving = true; try { const { error } = await supabase.rpc('equipment_material_movement_reverse', { p_movement_id: reverseDialog.row.movement_id, p_doc: { request_key: reverseDialog.requestKey, expected_plan_hash: reverseDialog.planHash, reason: reverseDialog.reason } }); if (error) throw toRpcUserError(error); toast.success(t('equipmentMaterialMovements.reverse.done')); reverseDialog.open = false; await loadOptionsAndPositions(); await loadHistory() } catch (error) { reverseDialog.error = formatRpcErrorMessage(error) } finally { reverseDialog.saving = false } }

watch(transferForm, () => { transferPreview.value = null; transferError.value = ''; transferRequestKey.value = createRequestKey() }, { deep: true })
watch(disposalForm, () => { disposalPreview.value = null; disposalError.value = ''; disposalRequestKey.value = createRequestKey() }, { deep: true })
watch(() => transferForm.sourceKey, () => { if (!destinationEquipmentOptions.value.some((option) => option.id === transferForm.destinationEquipmentId)) transferForm.destinationEquipmentId = '' })
watch(() => reverseDialog.reason, () => { if (reverseDialog.open && !reverseDialog.saving) reverseDialog.requestKey = createRequestKey() })
watch(() => route.query.tab, (tab) => {
  if (tab === 'register' || tab === 'dispose' || tab === 'history') activeTab.value = tab
})
watch(
  () => [route.query.lot, route.query.site, route.query.equipment, route.query.uom],
  () => { void selectExactRoutePosition() },
)
watch(
  () => [route.query.keyword, route.query.site, route.query.equipment],
  ([keyword, site, equipment]) => {
    if (route.query.tab !== 'history') return
    historyFilters.keyword = String(keyword ?? '')
    historyFilters.siteId = String(site ?? '')
    historyFilters.equipmentId = String(equipment ?? '')
    void loadHistory()
  },
)

onMounted(async () => { try { await loadOptionsAndPositions(); historyFilters.keyword = String(route.query.keyword ?? ''); historyFilters.siteId = String(route.query.site ?? ''); historyFilters.equipmentId = String(route.query.equipment ?? ''); await loadHistory(); const requestedTab = route.query.tab; if (requestedTab === 'register' || requestedTab === 'dispose' || requestedTab === 'history') activeTab.value = requestedTab; await selectExactRoutePosition() } catch (error) { historyError.value = formatRpcErrorMessage(error) } })

defineExpose({ refresh: refreshActiveTab })
</script>
