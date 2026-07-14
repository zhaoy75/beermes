<template>
  <component :is="embedded ? 'div' : AdminLayout">
    <PageBreadcrumb v-if="!embedded" :pageTitle="pageTitle" />
    <div class="space-y-4">
      <header v-if="!embedded" class="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
        <div>
          <h1 class="text-xl font-semibold text-gray-900">{{ pageTitle }}</h1>
          <p class="text-sm text-gray-500">{{ t('equipmentMaterialManagement.subtitle') }}</p>
        </div>
        <div class="flex gap-2">
          <button class="inline-flex h-9 items-center gap-2 rounded border border-gray-300 px-3 text-sm hover:bg-gray-50" type="button" :disabled="loading" @click="loadRows">
            <RefreshCw class="h-4 w-4" />
            {{ t('common.refresh') }}
          </button>
        </div>
      </header>

      <div v-if="!embedded" class="inline-flex flex-wrap rounded border border-gray-300 bg-white p-0.5">
        <button v-for="tab in managementTabs" :key="tab.value" class="h-8 px-3 text-sm" :class="tab.value === 'stock' ? 'rounded bg-gray-900 text-white' : 'text-gray-600'" type="button" @click="openTab(tab.value)">{{ tab.label }}</button>
      </div>

      <section class="border-y border-gray-200 bg-white py-4">
        <div class="grid grid-cols-1 gap-3 md:grid-cols-4">
          <label class="block text-sm text-gray-700">
            <span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.filters.keyword') }}</span>
            <div class="relative">
              <Search class="pointer-events-none absolute left-2.5 top-2.5 h-4 w-4 text-gray-400" />
              <input v-model.trim="filters.keyword" class="h-9 w-full rounded border border-gray-300 pl-8 pr-3 text-sm" type="search" />
            </div>
          </label>
          <label class="block text-sm text-gray-700">
            <span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.filters.site') }}</span>
            <select v-model="filters.siteId" class="h-9 w-full rounded border border-gray-300 bg-white px-2 text-sm">
              <option value="">{{ t('common.all') }}</option>
              <option v-for="site in siteOptions" :key="site.id" :value="site.id">{{ site.label }}</option>
            </select>
          </label>
          <label class="block text-sm text-gray-700">
            <span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.filters.equipment') }}</span>
            <select v-model="filters.equipmentId" class="h-9 w-full rounded border border-gray-300 bg-white px-2 text-sm">
              <option value="">{{ t('common.all') }}</option>
              <option v-for="equipment in filteredEquipmentOptions" :key="equipment.id" :value="equipment.id">{{ equipment.label }}</option>
            </select>
          </label>
          <label class="flex h-9 items-center gap-2 self-end text-sm text-gray-700">
            <input v-model="filters.allocatedOnly" class="rounded border-gray-300" type="checkbox" />
            {{ t('equipmentMaterialInventory.filters.allocatedOnly') }}
          </label>
        </div>
      </section>

      <div v-if="errorMessage" class="border-l-4 border-red-500 bg-red-50 px-4 py-3 text-sm text-red-700">{{ errorMessage }}</div>

      <section class="overflow-hidden border-y border-gray-200 bg-white">
        <div class="flex items-center justify-between border-b border-gray-200 px-3 py-2">
          <h2 class="text-sm font-semibold text-gray-900">{{ t('equipmentMaterialInventory.table.title') }}</h2>
          <span class="text-xs text-gray-500">{{ t('equipmentMaterialInventory.results', { count: total }) }}</span>
        </div>
        <div class="overflow-x-auto">
          <table class="min-w-[1100px] w-full text-sm">
            <thead class="bg-gray-50 text-xs font-semibold text-gray-600">
              <tr>
                <th class="px-3 py-2 text-left">{{ t('equipmentMaterialInventory.table.equipment') }}</th>
                <th class="px-3 py-2 text-left">{{ t('equipmentMaterialInventory.table.material') }}</th>
                <th class="px-3 py-2 text-left">{{ t('equipmentMaterialInventory.table.lot') }}</th>
                <th class="px-3 py-2 text-left">{{ t('equipmentMaterialInventory.table.batch') }}</th>
                <th class="px-3 py-2 text-right">{{ t('equipmentMaterialInventory.table.onHand') }}</th>
                <th class="px-3 py-2 text-right">{{ t('equipmentMaterialInventory.table.allocated') }}</th>
                <th class="px-3 py-2 text-right">{{ t('equipmentMaterialInventory.table.available') }}</th>
                <th class="px-3 py-2 text-left">{{ t('equipmentMaterialInventory.table.capacity') }}</th>
                <th class="px-3 py-2 text-right">{{ t('common.actions') }}</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              <tr v-if="loading">
                <td class="px-3 py-8 text-center text-gray-500" colspan="9">{{ t('common.loading') }}</td>
              </tr>
              <tr v-else-if="rows.length === 0">
                <td class="px-3 py-8 text-center text-gray-500" colspan="9">{{ t('common.noData') }}</td>
              </tr>
              <tr v-for="row in rows" v-else :key="positionKey(row)" class="hover:bg-gray-50">
                <td class="px-3 py-2">
                  <div class="font-medium text-gray-900">{{ row.equipment_code }}</div>
                  <div class="text-xs text-gray-500">{{ row.site_name }}</div>
                </td>
                <td class="px-3 py-2">
                  <div class="font-medium text-gray-900">{{ row.material_name || row.material_code || '—' }}</div>
                  <div class="text-xs text-gray-500">{{ row.material_code }}</div>
                </td>
                <td class="px-3 py-2 font-mono text-xs">{{ row.lot_no }}</td>
                <td class="px-3 py-2">{{ row.producing_batch_code || '—' }}</td>
                <td class="px-3 py-2 text-right font-medium">{{ quantity(row.on_hand_qty, row.uom_code) }}</td>
                <td class="px-3 py-2 text-right text-amber-700">{{ quantity(row.reserved_qty, row.uom_code) }}</td>
                <td class="px-3 py-2 text-right" :class="row.availability_deficit > 0 ? 'font-semibold text-red-700' : 'text-emerald-700'">
                  {{ quantity(row.available_qty, row.uom_code) }}
                </td>
                <td class="px-3 py-2 text-xs text-gray-600">{{ capacityLabel(row) }}</td>
                <td class="px-3 py-2">
                  <div class="flex justify-end gap-1">
                    <button class="inline-flex h-8 items-center rounded border border-gray-300 px-2 text-xs hover:bg-gray-100" type="button" @click="openHistory(row)">
                      {{ t('equipmentMaterialManagement.tabs.history') }}
                    </button>
                    <button class="inline-flex h-8 items-center gap-1 rounded border border-gray-300 px-2 text-xs hover:bg-gray-100" type="button" @click="openAllocation(row)">
                      <LockKeyhole class="h-3.5 w-3.5" />
                      {{ t('equipmentMaterialInventory.actions.allocate') }}
                    </button>
                    <button class="inline-flex h-8 items-center gap-1 rounded border border-gray-300 px-2 text-xs hover:bg-gray-100" type="button" :disabled="row.available_for_new_request <= 0" @click="openTransfer(row)">
                      <ArrowRightLeft class="h-3.5 w-3.5" />
                      {{ t('equipmentMaterialInventory.actions.transfer') }}
                    </button>
                    <button class="inline-flex h-8 items-center gap-1 rounded border border-red-300 px-2 text-xs text-red-700 hover:bg-red-50" type="button" :disabled="row.available_for_new_request <= 0" @click="openDispose(row)">
                      <Trash2 class="h-3.5 w-3.5" />
                      {{ t('equipmentMaterialManagement.tabs.dispose') }}
                    </button>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>

      <div v-if="allocationDialog.open" class="fixed inset-0 z-[100000] flex items-end justify-center bg-black/40 sm:items-center" @click.self="closeAllocation">
        <section class="max-h-screen w-full overflow-y-auto bg-white sm:max-h-[90vh] sm:max-w-2xl sm:rounded-lg" role="dialog" aria-modal="true">
          <header class="flex items-center justify-between border-b border-gray-200 px-4 py-3">
            <h2 class="text-base font-semibold">{{ t('equipmentMaterialInventory.allocation.title') }}</h2>
            <button class="inline-flex h-8 w-8 items-center justify-center rounded hover:bg-gray-100" type="button" :aria-label="t('common.close')" @click="closeAllocation"><X class="h-4 w-4" /></button>
          </header>
          <form class="space-y-4 p-4" @submit.prevent="saveAllocation">
            <div class="grid grid-cols-2 gap-3 border-b border-gray-100 pb-3 text-sm">
              <div><span class="text-xs text-gray-500">{{ t('equipmentMaterialInventory.table.equipment') }}</span><div class="font-medium">{{ allocationDialog.row?.equipment_code }}</div></div>
              <div><span class="text-xs text-gray-500">{{ t('equipmentMaterialInventory.table.available') }}</span><div class="font-medium">{{ allocationDialog.row ? quantity(allocationDialog.row.available_for_new_request, allocationDialog.row.uom_code) : '—' }}</div></div>
            </div>
            <div class="grid grid-cols-1 gap-3 sm:grid-cols-2">
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.allocation.kind') }}</span><select v-model="allocationForm.kind" class="h-9 w-full rounded border border-gray-300 bg-white px-2"><option value="next_step">{{ t('equipmentMaterialInventory.allocation.nextStep') }}</option><option value="cross_batch">{{ t('equipmentMaterialInventory.allocation.crossBatch') }}</option></select></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.allocation.qty') }}</span><input v-model="allocationForm.qty" class="h-9 w-full rounded border border-gray-300 px-2 text-right" min="0" step="any" type="number" /></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.allocation.targetBatch') }}</span><select v-model="allocationForm.targetBatchId" class="h-9 w-full rounded border border-gray-300 bg-white px-2"><option value="">{{ t('common.select') }}</option><option v-for="batch in batchOptions" :key="batch.id" :value="batch.id">{{ batch.label }}</option></select></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.allocation.targetStep') }}</span><select v-model="allocationForm.targetStepId" class="h-9 w-full rounded border border-gray-300 bg-white px-2"><option value="">{{ t('common.select') }}</option><option v-for="step in stepOptions" :key="step.id" :value="step.id">{{ step.label }}</option></select></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.allocation.expiry') }}</span><input v-model="allocationForm.expiresAt" class="h-9 w-full rounded border border-gray-300 px-2" type="datetime-local" /></label>
              <label class="text-sm"><span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.allocation.notes') }}</span><input v-model.trim="allocationForm.notes" class="h-9 w-full rounded border border-gray-300 px-2" type="text" /></label>
            </div>
            <section class="border-t border-gray-200 pt-4">
              <div class="mb-2 flex items-center justify-between gap-3">
                <h3 class="text-sm font-semibold text-gray-900">{{ t('equipmentMaterialInventory.allocation.activeTitle') }}</h3>
                <span class="text-xs text-gray-500">{{ allocationDialog.allocations.length }}</span>
              </div>
              <label v-if="allocationDialog.allocations.length" class="mb-3 block text-sm">
                <span class="mb-1 block text-xs font-medium">{{ t('equipmentMaterialInventory.allocation.releaseReason') }}</span>
                <input v-model.trim="allocationDialog.releaseReason" class="h-9 w-full rounded border border-gray-300 px-2" type="text" />
              </label>
              <p v-if="allocationDialog.loading" class="py-3 text-sm text-gray-500">{{ t('common.loading') }}</p>
              <p v-else-if="allocationDialog.allocations.length === 0" class="py-3 text-sm text-gray-500">{{ t('equipmentMaterialInventory.allocation.noActive') }}</p>
              <div v-else class="divide-y divide-gray-100 border-y border-gray-200">
                <div v-for="allocation in allocationDialog.allocations" :key="allocation.id" class="flex flex-col gap-2 py-3 sm:flex-row sm:items-center sm:justify-between">
                  <div class="min-w-0 text-sm">
                    <div class="font-medium text-gray-900">{{ allocation.target_batch_code }}<span v-if="allocation.target_step_no != null"> / {{ allocation.target_step_no }}. {{ allocation.target_step_code }}</span></div>
                    <div class="text-xs text-gray-500">{{ allocation.allocation_code }} · {{ quantity(allocation.remaining_qty, allocation.uom_code) }}<span v-if="allocation.status === 'expired'" class="ml-1 font-medium text-amber-700">· {{ t('equipmentMaterialInventory.allocation.expired') }}</span></div>
                  </div>
                  <button class="inline-flex h-8 shrink-0 items-center justify-center gap-1 rounded border border-red-300 px-2 text-xs text-red-700 hover:bg-red-50 disabled:opacity-50" type="button" :disabled="allocationDialog.releasingId === allocation.id" @click="releaseAllocation(allocation.id)">
                    <UnlockKeyhole class="h-3.5 w-3.5" />
                    {{ t('equipmentMaterialInventory.allocation.release') }}
                  </button>
                </div>
              </div>
            </section>
            <p v-if="allocationDialog.error" class="text-sm text-red-700">{{ allocationDialog.error }}</p>
            <div class="flex justify-end gap-2 border-t border-gray-100 pt-3">
              <button class="h-9 rounded border border-gray-300 px-3 text-sm" type="button" @click="closeAllocation">{{ t('common.cancel') }}</button>
              <button class="inline-flex h-9 items-center gap-2 rounded bg-brand-500 px-3 text-sm text-white disabled:opacity-50" type="submit" :disabled="allocationDialog.saving"><Save class="h-4 w-4" />{{ allocationDialog.saving ? t('common.loading') : t('common.save') }}</button>
            </div>
          </form>
        </section>
      </div>
    </div>
  </component>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRouter } from 'vue-router'
import { ArrowRightLeft, LockKeyhole, RefreshCw, Save, Search, Trash2, UnlockKeyhole, X } from 'lucide-vue-next'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import { supabase } from '@/lib/supabase'
import { formatRpcErrorMessage, toRpcUserError } from '@/lib/rpcErrors'
import { parseJstDateTimeInputToIso } from '@/lib/jstDateTime'
import { createRequestKey } from '@/lib/requestKey'
import { toast } from 'vue3-toastify'

type InventoryRow = {
  lot_id: string
  site_id: string
  equipment_id: string
  uom_id: string
  on_hand_qty: number
  reserved_qty: number
  available_qty: number
  available_for_new_request: number
  availability_deficit: number
  lot_no: string
  material_code: string | null
  material_name: string | null
  producing_batch_code: string | null
  site_name: string
  equipment_code: string
  uom_code: string
  capacity_volume: number | null
  capacity_uom: string | null
  max_work_volume: number | null
  max_work_uom: string | null
}

type AllocationRow = {
  id: string
  allocation_code: string
  remaining_qty: number
  uom_code: string
  target_batch_code: string | null
  target_step_no: number | null
  target_step_code: string | null
  status: string
}

type EquipmentOptionRow = {
  id: string
  site_id: string
  equipment_code: string
  name_i18n: unknown
}

const { t } = useI18n()
const router = useRouter()
const { embedded } = withDefaults(defineProps<{ embedded?: boolean }>(), { embedded: false })
const pageTitle = computed(() => t('equipmentMaterialManagement.title'))
const managementTabs = computed(() => [
  { value: 'stock', label: t('equipmentMaterialManagement.tabs.stock') },
  { value: 'history', label: t('equipmentMaterialManagement.tabs.history') },
  { value: 'register', label: t('equipmentMaterialManagement.tabs.register') },
  { value: 'dispose', label: t('equipmentMaterialManagement.tabs.dispose') },
])
const loading = ref(false)
const errorMessage = ref('')
const rows = ref<InventoryRow[]>([])
const total = ref(0)
const siteOptions = ref<Array<{ id: string, label: string }>>([])
const equipmentOptions = ref<Array<{ id: string, siteId: string, label: string }>>([])
const batchOptions = ref<Array<{ id: string, label: string }>>([])
const stepOptions = ref<Array<{ id: string, label: string }>>([])
const filters = reactive({ keyword: '', siteId: '', equipmentId: '', allocatedOnly: false })
const allocationDialog = reactive<{
  open: boolean
  saving: boolean
  loading: boolean
  releasingId: string
  releaseReason: string
  saveRequestKey: string
  releaseRequestKeys: Record<string, string>
  error: string
  row: InventoryRow | null
  allocations: AllocationRow[]
}>({ open: false, saving: false, loading: false, releasingId: '', releaseReason: '', saveRequestKey: createRequestKey(), releaseRequestKeys: {}, error: '', row: null, allocations: [] })
const allocationForm = reactive({ kind: 'next_step', qty: '', targetBatchId: '', targetStepId: '', expiresAt: '', notes: '' })

const filteredEquipmentOptions = computed(() => equipmentOptions.value.filter((option) => !filters.siteId || option.siteId === filters.siteId))

function positionKey(row: InventoryRow) {
  return `${row.lot_id}:${row.site_id}:${row.equipment_id}:${row.uom_id}`
}

function quantity(value: number | string | null | undefined, uom: string | null | undefined) {
  const numeric = Number(value ?? 0)
  return `${Number.isFinite(numeric) ? numeric.toLocaleString(undefined, { maximumFractionDigits: 6 }) : '0'} ${uom || ''}`.trim()
}

function capacityLabel(row: InventoryRow) {
  if (row.max_work_volume != null) return quantity(row.max_work_volume, row.max_work_uom || row.capacity_uom)
  if (row.capacity_volume != null) return quantity(row.capacity_volume, row.capacity_uom)
  return '—'
}

async function loadOptions() {
  const [siteResult, equipmentResult, batchResult] = await Promise.all([
    supabase.from('mst_sites').select('id, name').eq('active', true).order('name'),
    supabase.from('mst_equipment').select('id, site_id, equipment_code, name_i18n').eq('is_active', true).order('equipment_code'),
    supabase.from('mes_batches').select('id, batch_code').is('archived_at', null).order('batch_code'),
  ])
  if (siteResult.error) throw siteResult.error
  if (equipmentResult.error) throw equipmentResult.error
  if (batchResult.error) throw batchResult.error
  siteOptions.value = (siteResult.data ?? []).map((row) => ({ id: String(row.id), label: String(row.name ?? row.id) }))
  const equipmentRows = (equipmentResult.data ?? []) as unknown as EquipmentOptionRow[]
  equipmentOptions.value = equipmentRows.map((row) => ({ id: String(row.id), siteId: String(row.site_id), label: `${row.equipment_code}${resolveName(row.name_i18n) ? ` - ${resolveName(row.name_i18n)}` : ''}` }))
  batchOptions.value = (batchResult.data ?? []).map((row) => ({ id: String(row.id), label: String(row.batch_code ?? row.id) }))
}

function resolveName(value: unknown) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return ''
  const record = value as Record<string, unknown>
  return String(record.ja ?? record.en ?? record.name ?? '')
}

async function loadRows() {
  loading.value = true
  errorMessage.value = ''
  try {
    const { data, error } = await supabase.rpc('equipment_material_inventory_get', { p_filter: { keyword: filters.keyword || null, site_id: filters.siteId || null, equipment_id: filters.equipmentId || null, allocated_only: filters.allocatedOnly, limit: 500 } })
    if (error) throw toRpcUserError(error)
    const payload = (data ?? {}) as { rows?: InventoryRow[], total?: number }
    rows.value = Array.isArray(payload.rows) ? payload.rows : []
    total.value = Number(payload.total ?? rows.value.length)
  } catch (error) {
    errorMessage.value = formatRpcErrorMessage(error)
  } finally {
    loading.value = false
  }
}

function openTab(tab: string) { void router.push({ path: '/equipment-materials', query: { tab } }) }
function openHistory(row: InventoryRow) { void router.push({ path: '/equipment-materials', query: { tab: 'history', keyword: row.lot_no, site: row.site_id, equipment: row.equipment_id } }) }
function openTransfer(row: InventoryRow) { void router.push({ path: '/equipment-materials', query: { tab: 'register', lot: row.lot_id, site: row.site_id, equipment: row.equipment_id, uom: row.uom_id } }) }
function openDispose(row: InventoryRow) { void router.push({ path: '/equipment-materials', query: { tab: 'dispose', lot: row.lot_id, site: row.site_id, equipment: row.equipment_id, uom: row.uom_id } }) }

async function openAllocation(row: InventoryRow) {
  allocationDialog.open = true
  allocationDialog.row = row
  allocationDialog.error = ''
  allocationDialog.releaseReason = ''
  allocationDialog.saveRequestKey = createRequestKey()
  allocationDialog.releaseRequestKeys = {}
  allocationDialog.allocations = []
  Object.assign(allocationForm, { kind: 'next_step', qty: '', targetBatchId: '', targetStepId: '', expiresAt: '', notes: '' })
  await loadAllocations(row)
}

function closeAllocation() { if (!allocationDialog.saving) allocationDialog.open = false }

async function saveAllocation() {
  const row = allocationDialog.row
  const qty = Number(allocationForm.qty)
  if (!row || !Number.isFinite(qty) || qty <= 0 || !allocationForm.targetBatchId || (allocationForm.kind === 'next_step' && !allocationForm.targetStepId)) {
    allocationDialog.error = t('equipmentMaterialInventory.allocation.validation')
    return
  }
  allocationDialog.saving = true
  allocationDialog.error = ''
  try {
    const { error } = await supabase.rpc('equipment_material_allocation_save', { p_doc: { request_key: allocationDialog.saveRequestKey, allocation_kind: allocationForm.kind, source_lot_id: row.lot_id, source_site_id: row.site_id, source_equipment_id: row.equipment_id, uom_id: row.uom_id, qty, target_batch_id: allocationForm.targetBatchId, target_batch_step_id: allocationForm.targetStepId || null, expires_at: allocationForm.expiresAt ? parseJstDateTimeInputToIso(allocationForm.expiresAt) : null, notes: allocationForm.notes || null } })
    if (error) throw toRpcUserError(error)
    toast.success(t('equipmentMaterialInventory.allocation.saved'))
    allocationDialog.open = false
    await loadRows()
  } catch (error) {
    allocationDialog.error = formatRpcErrorMessage(error)
  } finally {
    allocationDialog.saving = false
  }
}

async function loadAllocations(row: InventoryRow) {
  allocationDialog.loading = true
  try {
    const { data, error } = await supabase.rpc('equipment_material_allocation_get', {
      p_filter: {
        source_lot_id: row.lot_id,
        source_site_id: row.site_id,
        source_equipment_id: row.equipment_id,
        uom_id: row.uom_id,
        status: 'open',
      },
    })
    if (error) throw toRpcUserError(error)
    const payload = (data ?? {}) as { rows?: AllocationRow[] }
    allocationDialog.allocations = Array.isArray(payload.rows) ? payload.rows : []
  } catch (error) {
    allocationDialog.error = formatRpcErrorMessage(error)
  } finally {
    allocationDialog.loading = false
  }
}

async function releaseAllocation(allocationId: string) {
  const reason = allocationDialog.releaseReason.trim()
  const row = allocationDialog.row
  if (!reason || !row) {
    allocationDialog.error = t('equipmentMaterialInventory.allocation.releaseReasonRequired')
    return
  }
  allocationDialog.releasingId = allocationId
  allocationDialog.error = ''
  const requestKey = allocationDialog.releaseRequestKeys[allocationId] ?? createRequestKey()
  allocationDialog.releaseRequestKeys[allocationId] = requestKey
  try {
    const { error } = await supabase.rpc('equipment_material_allocation_release', {
      p_allocation_id: allocationId,
      p_doc: { request_key: requestKey, action: 'released', reason },
    })
    if (error) throw toRpcUserError(error)
    toast.success(t('equipmentMaterialInventory.allocation.released'))
    allocationDialog.releaseReason = ''
    delete allocationDialog.releaseRequestKeys[allocationId]
    await Promise.all([loadAllocations(row), loadRows()])
  } catch (error) {
    allocationDialog.error = formatRpcErrorMessage(error)
  } finally {
    allocationDialog.releasingId = ''
  }
}

watch(() => filters.siteId, () => { if (!filteredEquipmentOptions.value.some((option) => option.id === filters.equipmentId)) filters.equipmentId = '' })
watch(allocationForm, () => { if (allocationDialog.open && !allocationDialog.saving) allocationDialog.saveRequestKey = createRequestKey() }, { deep: true })
watch(() => allocationDialog.releaseReason, () => { if (!allocationDialog.releasingId) allocationDialog.releaseRequestKeys = {} })
watch(() => allocationForm.targetBatchId, async (batchId) => {
  allocationForm.targetStepId = ''
  if (!batchId) { stepOptions.value = []; return }
  const { data, error } = await supabase.schema('mes').from('batch_step').select('id, step_no, step_name').eq('batch_id', batchId).order('step_no')
  if (!error) stepOptions.value = (data ?? []).map((row) => ({ id: String(row.id), label: `${row.step_no}. ${row.step_name}` }))
})
watch(filters, () => { void loadRows() }, { deep: true })

onMounted(async () => {
  try { await loadOptions(); await loadRows() } catch (error) { errorMessage.value = formatRpcErrorMessage(error) }
})

defineExpose({ refresh: loadRows })
</script>
