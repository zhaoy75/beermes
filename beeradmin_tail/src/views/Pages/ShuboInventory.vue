<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="t('shuboInventory.title')" />
    <div class="min-h-screen bg-white p-4 text-gray-900">
      <header class="mb-4 flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
        <h1 class="text-xl font-semibold">{{ t('shuboInventory.title') }}</h1>
        <div class="flex flex-wrap gap-2">
          <button class="rounded bg-blue-600 px-3 py-2 text-sm text-white hover:bg-blue-700" type="button" @click="openAddDialog">
            {{ t('shuboInventory.actions.add') }}
          </button>
          <button class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-50 disabled:opacity-50" type="button" :disabled="loading || exporting" @click="exportLedgerExcel">
            {{ exporting ? t('common.loading') : t('shuboInventory.actions.exportExcel') }}
          </button>
          <button class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-50 disabled:opacity-50" type="button" :disabled="loading" @click="refreshAll">
            {{ t('common.refresh') }}
          </button>
        </div>
      </header>

      <section class="mb-4 grid gap-3 border border-gray-200 p-3 md:grid-cols-4">
        <div>
          <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.filters.keyword') }}</label>
          <input v-model.trim="filters.keyword" class="h-10 w-full rounded border px-3 text-sm" type="search" />
        </div>
        <div>
          <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.filters.dateFrom') }}</label>
          <input v-model="filters.startDate" class="h-10 w-full rounded border px-3 text-sm" type="date" />
        </div>
        <div>
          <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.filters.dateTo') }}</label>
          <input v-model="filters.endDate" class="h-10 w-full rounded border px-3 text-sm" type="date" />
        </div>
        <div class="flex items-end">
          <button class="h-10 rounded border border-gray-300 px-3 text-sm hover:bg-gray-50" type="button" @click="resetFilters">
            {{ t('common.reset') }}
          </button>
        </div>
      </section>

      <div class="mb-3 flex gap-2 border-b border-gray-200">
        <button
          class="px-3 py-2 text-sm"
          :class="activeTab === 'stock' ? 'border-b-2 border-blue-600 font-semibold text-blue-700' : 'text-gray-600'"
          type="button"
          @click="activeTab = 'stock'"
        >
          {{ t('shuboInventory.tabs.stock') }}
        </button>
        <button
          class="px-3 py-2 text-sm"
          :class="activeTab === 'ledger' ? 'border-b-2 border-blue-600 font-semibold text-blue-700' : 'text-gray-600'"
          type="button"
          @click="activeTab = 'ledger'"
        >
          {{ t('shuboInventory.tabs.ledger') }}
        </button>
      </div>

      <p v-if="loadError" class="mb-3 border border-red-200 bg-red-50 px-3 py-2 text-sm text-red-700">{{ loadError }}</p>

      <section v-if="activeTab === 'stock'" class="overflow-x-auto border border-gray-200">
        <table class="min-w-full divide-y divide-gray-200 text-sm">
          <thead class="bg-gray-50 text-xs uppercase text-gray-600">
            <tr>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.table.material') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.table.lot') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.table.generation') }}</th>
              <th class="px-3 py-2 text-right">{{ t('shuboInventory.table.qty') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.table.location') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.table.container') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.table.status') }}</th>
              <th class="px-3 py-2 text-left">{{ t('common.actions') }}</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-gray-100">
            <tr v-if="loading">
              <td class="px-3 py-8 text-center text-gray-500" colspan="8">{{ t('common.loading') }}</td>
            </tr>
            <tr v-else-if="filteredStockRows.length === 0">
              <td class="px-3 py-8 text-center text-gray-500" colspan="8">{{ t('common.noData') }}</td>
            </tr>
            <template v-else>
              <tr v-for="row in filteredStockRows" :key="row.lotId" class="hover:bg-gray-50">
                <td class="px-3 py-2">{{ row.materialName }}</td>
                <td class="px-3 py-2 font-mono text-xs">{{ row.lotNo || row.lotId }}</td>
                <td class="px-3 py-2">{{ row.generation || '—' }}</td>
                <td class="px-3 py-2 text-right">{{ formatQty(row.qty) }} {{ row.uomCode }}</td>
                <td class="px-3 py-2">{{ row.siteName || '—' }}</td>
                <td class="px-3 py-2">{{ row.container || '—' }}</td>
                <td class="px-3 py-2">{{ row.qualityStatus || row.lotStatus || '—' }}</td>
                <td class="px-3 py-2">
                  <button class="rounded border border-gray-300 px-2 py-1 text-xs hover:bg-gray-50" type="button" @click="openDisposeDialog(row)">
                    {{ t('shuboInventory.actions.dispose') }}
                  </button>
                </td>
              </tr>
            </template>
          </tbody>
        </table>
      </section>

      <section v-else class="overflow-x-auto border border-gray-200">
        <table class="min-w-full divide-y divide-gray-200 text-sm">
          <thead class="bg-gray-50 text-xs uppercase text-gray-600">
            <tr>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.ledger.date') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.table.material') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.ledger.intent') }}</th>
              <th class="px-3 py-2 text-right">{{ t('shuboInventory.ledger.receiptQty') }}</th>
              <th class="px-3 py-2 text-right">{{ t('shuboInventory.ledger.issueQty') }}</th>
              <th class="px-3 py-2 text-right">{{ t('shuboInventory.ledger.balanceAfter') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.ledger.source') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.ledger.destination') }}</th>
              <th class="px-3 py-2 text-left">{{ t('shuboInventory.ledger.note') }}</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-gray-100">
            <tr v-if="loading">
              <td class="px-3 py-8 text-center text-gray-500" colspan="9">{{ t('common.loading') }}</td>
            </tr>
            <tr v-else-if="filteredLedgerRows.length === 0">
              <td class="px-3 py-8 text-center text-gray-500" colspan="9">{{ t('common.noData') }}</td>
            </tr>
            <template v-else>
              <tr v-for="row in filteredLedgerRows" :key="row.movementLineId" class="hover:bg-gray-50">
                <td class="px-3 py-2">{{ row.businessDate || formatDate(row.movementAt) }}</td>
                <td class="px-3 py-2">{{ row.materialName }}</td>
                <td class="px-3 py-2">{{ intentLabel(row.shuboIntent) }}</td>
                <td class="px-3 py-2 text-right">{{ row.receiptQty ? `${formatQty(row.receiptQty)} ${row.uomCode}` : '—' }}</td>
                <td class="px-3 py-2 text-right">{{ row.issueQty ? `${formatQty(row.issueQty)} ${row.uomCode}` : '—' }}</td>
                <td class="px-3 py-2 text-right">{{ formatQty(row.balanceAfter) }} {{ row.uomCode }}</td>
                <td class="px-3 py-2">{{ row.receiptSource || row.srcSiteName || '—' }}</td>
                <td class="px-3 py-2">{{ row.issueDestination || row.destSiteName || '—' }}</td>
                <td class="px-3 py-2">{{ row.ledgerNote || row.movementNotes || '—' }}</td>
              </tr>
            </template>
          </tbody>
        </table>
      </section>

      <Modal v-if="addDialogOpen" @close="closeAddDialog">
        <template #body>
          <div class="w-full max-w-2xl bg-white p-5">
            <h2 class="mb-4 text-lg font-semibold">{{ t('shuboInventory.add.title') }}</h2>
            <form class="grid gap-3 md:grid-cols-2" @submit.prevent="submitAdd">
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.date') }}</label>
                <input v-model="addForm.date" class="h-10 w-full rounded border px-3 text-sm" type="date" />
              </div>
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.material') }}</label>
                <select v-model="addForm.materialId" class="h-10 w-full rounded border px-3 text-sm bg-white">
                  <option value="">{{ t('common.select') }}</option>
                  <option v-for="option in materialOptions" :key="option.id" :value="option.id">{{ option.label }}</option>
                </select>
              </div>
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.site') }}</label>
                <select v-model="addForm.siteId" class="h-10 w-full rounded border px-3 text-sm bg-white">
                  <option value="">{{ t('common.select') }}</option>
                  <option v-for="site in siteOptions" :key="site.id" :value="site.id">{{ site.name }}</option>
                </select>
              </div>
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.qty') }}</label>
                <input v-model.trim="addForm.qty" class="h-10 w-full rounded border px-3 text-sm" inputmode="decimal" />
              </div>
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.generation') }}</label>
                <input v-model.trim="addForm.generation" class="h-10 w-full rounded border px-3 text-sm" />
              </div>
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.container') }}</label>
                <input v-model.trim="addForm.container" class="h-10 w-full rounded border px-3 text-sm" />
              </div>
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.source') }}</label>
                <input v-model.trim="addForm.source" class="h-10 w-full rounded border px-3 text-sm" />
              </div>
              <div class="md:col-span-2">
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.reason') }}</label>
                <input v-model.trim="addForm.reason" class="h-10 w-full rounded border px-3 text-sm" />
              </div>
              <div class="md:col-span-2">
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.notes') }}</label>
                <textarea v-model.trim="addForm.notes" class="min-h-20 w-full rounded border px-3 py-2 text-sm" />
              </div>
              <p v-if="formError" class="md:col-span-2 text-sm text-red-600">{{ formError }}</p>
              <div class="md:col-span-2 flex justify-end gap-2">
                <button class="rounded border border-gray-300 px-3 py-2 text-sm" type="button" @click="closeAddDialog">{{ t('common.cancel') }}</button>
                <button class="rounded bg-blue-600 px-3 py-2 text-sm text-white disabled:opacity-50" type="submit" :disabled="saving">{{ t('common.save') }}</button>
              </div>
            </form>
          </div>
        </template>
      </Modal>

      <Modal v-if="disposeDialogOpen" @close="closeDisposeDialog">
        <template #body>
          <div class="w-full max-w-lg bg-white p-5">
            <h2 class="mb-4 text-lg font-semibold">{{ t('shuboInventory.dispose.title') }}</h2>
            <div v-if="disposeTarget" class="mb-4 text-sm text-gray-700">
              <p>{{ disposeTarget.materialName }}</p>
              <p class="font-mono text-xs">{{ disposeTarget.lotNo || disposeTarget.lotId }}</p>
              <p>{{ t('shuboInventory.dispose.available', { qty: formatQty(disposeTarget.qty), uom: disposeTarget.uomCode }) }}</p>
            </div>
            <form class="grid gap-3" @submit.prevent="submitDispose">
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.date') }}</label>
                <input v-model="disposeForm.date" class="h-10 w-full rounded border px-3 text-sm" type="date" />
              </div>
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.qty') }}</label>
                <input v-model.trim="disposeForm.qty" class="h-10 w-full rounded border px-3 text-sm" inputmode="decimal" />
              </div>
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.reason') }}</label>
                <input v-model.trim="disposeForm.reason" class="h-10 w-full rounded border px-3 text-sm" />
              </div>
              <div>
                <label class="mb-1 block text-sm text-gray-600">{{ t('shuboInventory.form.notes') }}</label>
                <textarea v-model.trim="disposeForm.notes" class="min-h-20 w-full rounded border px-3 py-2 text-sm" />
              </div>
              <p v-if="formError" class="text-sm text-red-600">{{ formError }}</p>
              <div class="flex justify-end gap-2">
                <button class="rounded border border-gray-300 px-3 py-2 text-sm" type="button" @click="closeDisposeDialog">{{ t('common.cancel') }}</button>
                <button class="rounded bg-red-600 px-3 py-2 text-sm text-white disabled:opacity-50" type="submit" :disabled="saving">{{ t('shuboInventory.actions.dispose') }}</button>
              </div>
            </form>
          </div>
        </template>
      </Modal>
    </div>
  </AdminLayout>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { toast } from 'vue3-toastify'
import 'vue3-toastify/dist/index.css'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import Modal from '@/components/ui/Modal.vue'
import { supabase } from '@/lib/supabase'
import {
  buildShuboLedgerFileName,
  createShuboLedgerWorkbookBlob,
  type ShuboLedgerExportRow,
} from '@/lib/shuboLedgerExport'

type JsonMap = Record<string, unknown>

type StockRow = {
  lotId: string
  lotNo: string
  materialName: string
  qty: number
  uomId: string
  uomCode: string
  siteName: string
  lotStatus: string
  generation: string
  container: string
  qualityStatus: string
}

type LedgerRow = {
  movementLineId: string
  movementAt: string
  businessDate: string
  materialName: string
  shuboIntent: string
  receiptQty: number
  issueQty: number
  balanceAfter: number
  uomCode: string
  receiptSource: string
  receiptGeneration: string
  receiptContainer: string
  issueDestination: string
  issueBatchCode: string
  srcSiteName: string
  destSiteName: string
  movementNotes: string
  ledgerNote: string
}

type MaterialOption = {
  id: string
  label: string
}

type SiteOption = {
  id: string
  name: string
}

type MaterialMasterRow = {
  id: string
  material_code: string | null
  material_name: string | null
  material_type_id: string | null
}

type SiteMasterRow = {
  id: string
  name: string | null
  site_type_id: string | null
}

type SiteTypeRow = {
  def_id: string
  spec: JsonMap | null
}

const { t, locale } = useI18n()

const loading = ref(false)
const saving = ref(false)
const exporting = ref(false)
const loadError = ref('')
const activeTab = ref<'stock' | 'ledger'>('stock')
const stockRows = ref<StockRow[]>([])
const ledgerRows = ref<LedgerRow[]>([])
const materialOptions = ref<MaterialOption[]>([])
const siteOptions = ref<SiteOption[]>([])
const literUomId = ref('')
const addDialogOpen = ref(false)
const disposeDialogOpen = ref(false)
const disposeTarget = ref<StockRow | null>(null)
const formError = ref('')

const filters = reactive({
  keyword: '',
  startDate: '',
  endDate: '',
})

const addForm = reactive({
  date: '',
  materialId: '',
  siteId: '',
  qty: '',
  generation: '',
  container: '',
  source: '',
  reason: '',
  notes: '',
})

const disposeForm = reactive({
  date: '',
  qty: '',
  reason: '',
  notes: '',
})

const filteredStockRows = computed(() => {
  const keyword = filters.keyword.toLowerCase()
  if (!keyword) return stockRows.value
  return stockRows.value.filter((row) => [
    row.materialName,
    row.lotNo,
    row.generation,
    row.container,
    row.siteName,
  ].some((value) => value.toLowerCase().includes(keyword)))
})

const filteredLedgerRows = computed(() => {
  const keyword = filters.keyword.toLowerCase()
  return ledgerRows.value.filter((row) => {
    const matchesKeyword = !keyword || [
      row.materialName,
      row.shuboIntent,
      row.receiptSource,
      row.issueDestination,
      row.ledgerNote,
      row.movementNotes,
    ].some((value) => value.toLowerCase().includes(keyword))
    const matchesStart = !filters.startDate || row.businessDate >= filters.startDate
    const matchesEnd = !filters.endDate || row.businessDate <= filters.endDate
    return matchesKeyword && matchesStart && matchesEnd
  })
})

function toNumber(value: unknown): number {
  const num = Number(value ?? 0)
  return Number.isFinite(num) ? num : 0
}

function toText(value: unknown): string {
  return typeof value === 'string' ? value : ''
}

function rowsFromRpc(data: unknown): JsonMap[] {
  const rows = (data as JsonMap | null)?.rows
  return Array.isArray(rows) ? (rows as JsonMap[]) : []
}

function formatQty(value: number): string {
  return new Intl.NumberFormat(undefined, { maximumFractionDigits: 3 }).format(value)
}

function formatDate(value: string): string {
  if (!value) return ''
  return value.slice(0, 10)
}

function todayJstDate(): string {
  return new Date(Date.now() + 9 * 60 * 60 * 1000).toISOString().slice(0, 10)
}

function movementAtFromDate(date: string): string {
  return `${date}T00:00:00+09:00`
}

function messageText(error: unknown): string {
  if (error instanceof Error) return error.message
  if (typeof error === 'object' && error && 'message' in error && typeof (error as { message?: unknown }).message === 'string') {
    return (error as { message: string }).message
  }
  return String(error)
}

function intentLabel(intent: string): string {
  return t(`shuboInventory.intent.${intent || 'unknown'}`)
}

function resetFilters() {
  filters.keyword = ''
  filters.startDate = ''
  filters.endDate = ''
}

function resetAddForm() {
  addForm.date = todayJstDate()
  addForm.materialId = ''
  addForm.siteId = ''
  addForm.qty = ''
  addForm.generation = ''
  addForm.container = ''
  addForm.source = ''
  addForm.reason = ''
  addForm.notes = ''
}

async function loadMasterData() {
  const [uomResult, typeResult, materialResult, siteResult, siteTypeResult] = await Promise.all([
    supabase.from('mst_uom').select('id, code').ilike('code', 'L').limit(1),
    supabase.from('type_def').select('type_id, code, parent_type_id').eq('domain', 'material_type').eq('is_active', true),
    supabase.schema('mes').from('mst_material').select('id, material_code, material_name, material_type_id').eq('status', 'active').order('material_name', { ascending: true }),
    supabase.from('mst_sites').select('id, name, site_type_id').order('name', { ascending: true }),
    supabase.from('registry_def').select('def_id, spec').eq('kind', 'site_type').eq('is_active', true),
  ])
  if (uomResult.error) throw uomResult.error
  if (typeResult.error) throw typeResult.error
  if (materialResult.error) throw materialResult.error
  if (siteResult.error) throw siteResult.error
  if (siteTypeResult.error) throw siteTypeResult.error

  literUomId.value = toText(uomResult.data?.[0]?.id)

  const typeRows = (typeResult.data ?? []) as Array<{ type_id: string, code: string, parent_type_id: string | null }>
  const shuboRoot = typeRows.find((row) => row.code === 'SHUBO')
  const shuboTypeIds = new Set<string>()
  if (shuboRoot) {
    shuboTypeIds.add(shuboRoot.type_id)
    let changed = true
    while (changed) {
      changed = false
      typeRows.forEach((row) => {
        if (row.parent_type_id && shuboTypeIds.has(row.parent_type_id) && !shuboTypeIds.has(row.type_id)) {
          shuboTypeIds.add(row.type_id)
          changed = true
        }
      })
    }
  }

  materialOptions.value = ((materialResult.data ?? []) as MaterialMasterRow[])
    .filter((row) => shuboTypeIds.has(String(row.material_type_id ?? '')))
    .map((row) => ({
      id: row.id,
      label: `${row.material_code} — ${row.material_name}`,
    }))
  const siteTypeSpecById = new Map(
    ((siteTypeResult.data ?? []) as SiteTypeRow[])
      .map((row) => [row.def_id, row.spec] as const),
  )
  siteOptions.value = ((siteResult.data ?? []) as SiteMasterRow[])
    .filter((row) => siteTypeSpecById.get(String(row.site_type_id ?? ''))?.inventory_count_flg !== false)
    .map((row) => ({ id: row.id, name: row.name ?? row.id }))
}

async function loadStock() {
  const { data, error } = await supabase.rpc('inventory_lot_balance_search', {
    p_filter: {
      material_type_root_code: 'SHUBO',
    },
  })
  if (error) throw error
  stockRows.value = rowsFromRpc(data).map((row) => {
    const lotMeta = (row.lot_meta ?? {}) as JsonMap
    return {
      lotId: toText(row.lot_id),
      lotNo: toText(row.lot_no),
      materialName: toText(row.material_name),
      qty: toNumber(row.qty),
      uomId: toText(row.uom_id),
      uomCode: toText(row.uom_code) || 'L',
      siteName: toText(row.site_name),
      lotStatus: toText(row.lot_status),
      generation: toText(lotMeta.shubo_generation),
      container: toText(lotMeta.container_text),
      qualityStatus: toText(lotMeta.quality_status),
    }
  })
}

async function loadLedger() {
  const { data, error } = await supabase.rpc('shubo_ledger_get', {
    p_filter: {
      start_date: filters.startDate || undefined,
      end_date: filters.endDate || undefined,
    },
  })
  if (error) throw error
  ledgerRows.value = rowsFromRpc(data).map((row) => ({
    movementLineId: toText(row.movement_line_id),
    movementAt: toText(row.movement_at),
    businessDate: toText(row.business_date),
    materialName: toText(row.material_name),
    shuboIntent: toText(row.shubo_intent),
    receiptQty: toNumber(row.receipt_qty),
    issueQty: toNumber(row.issue_qty),
    balanceAfter: toNumber(row.balance_after_l),
    uomCode: toText(row.uom_code) || 'L',
    receiptSource: toText(row.receipt_source),
    receiptGeneration: toText(row.receipt_generation),
    receiptContainer: toText(row.receipt_container),
    issueDestination: toText(row.issue_destination),
    issueBatchCode: toText(row.issue_batch_code),
    srcSiteName: toText(row.src_site_name),
    destSiteName: toText(row.dest_site_name),
    movementNotes: toText(row.movement_notes),
    ledgerNote: toText(row.ledger_note),
  }))
}

async function refreshAll() {
  try {
    loading.value = true
    loadError.value = ''
    await Promise.all([loadMasterData(), loadStock(), loadLedger()])
  } catch (error) {
    loadError.value = messageText(error)
    toast.error(loadError.value)
  } finally {
    loading.value = false
  }
}

function openAddDialog() {
  resetAddForm()
  formError.value = ''
  addDialogOpen.value = true
}

function closeAddDialog() {
  addDialogOpen.value = false
  formError.value = ''
}

function openDisposeDialog(row: StockRow) {
  disposeTarget.value = row
  disposeForm.date = todayJstDate()
  disposeForm.qty = String(row.qty)
  disposeForm.reason = ''
  disposeForm.notes = ''
  formError.value = ''
  disposeDialogOpen.value = true
}

function closeDisposeDialog() {
  disposeDialogOpen.value = false
  disposeTarget.value = null
  formError.value = ''
}

async function submitAdd() {
  const qty = Number(addForm.qty)
  if (!addForm.date || !addForm.materialId || !addForm.siteId || !literUomId.value || !addForm.generation || !addForm.reason || !Number.isFinite(qty) || qty <= 0) {
    formError.value = t('shuboInventory.errors.addRequired')
    return
  }
  try {
    saving.value = true
    const { error } = await supabase.rpc('shubo_receive', {
      p_doc: {
        material_id: addForm.materialId,
        site_id: addForm.siteId,
        uom_id: literUomId.value,
        qty,
        movement_at: movementAtFromDate(addForm.date),
        reason: addForm.reason,
        shubo_generation: addForm.generation || null,
        container_text: addForm.container || null,
        source_text: addForm.source || null,
        ledger_receipt_source: addForm.source || null,
        ledger_receipt_generation: addForm.generation || null,
        ledger_receipt_container: addForm.container || null,
        notes: addForm.notes || null,
      },
    })
    if (error) throw error
    toast.success(t('common.saved'))
    closeAddDialog()
    await refreshAll()
  } catch (error) {
    formError.value = messageText(error)
    toast.error(formError.value)
  } finally {
    saving.value = false
  }
}

async function submitDispose() {
  const target = disposeTarget.value
  const qty = Number(disposeForm.qty)
  if (!target || !disposeForm.date || !disposeForm.reason || !Number.isFinite(qty) || qty <= 0 || qty > target.qty) {
    formError.value = t('shuboInventory.errors.disposeQty')
    return
  }
  try {
    saving.value = true
    const { error } = await supabase.rpc('shubo_dispose', {
      p_doc: {
        lot_id: target.lotId,
        uom_id: target.uomId,
        qty,
        movement_at: movementAtFromDate(disposeForm.date),
        reason: disposeForm.reason || null,
        notes: disposeForm.notes || null,
        ledger_note: disposeForm.notes || null,
      },
    })
    if (error) throw error
    toast.success(t('shuboInventory.dispose.done'))
    closeDisposeDialog()
    await refreshAll()
  } catch (error) {
    formError.value = messageText(error)
    toast.error(formError.value)
  } finally {
    saving.value = false
  }
}

function toExportRow(row: LedgerRow): ShuboLedgerExportRow {
  const hasReceipt = row.receiptQty > 0
  const hasIssue = row.issueQty > 0

  return {
    businessDate: row.businessDate || formatDate(row.movementAt),
    materialName: row.materialName,
    intentLabel: intentLabel(row.shuboIntent),
    receiptSource: hasReceipt ? row.receiptSource || row.srcSiteName : '',
    receiptGeneration: hasReceipt ? row.receiptGeneration : '',
    receiptContainer: hasReceipt ? row.receiptContainer : '',
    receiptQty: row.receiptQty,
    issueDestination: hasIssue ? row.issueDestination || row.destSiteName : '',
    issueBatchCode: hasIssue ? row.issueBatchCode : '',
    issueQty: row.issueQty,
    balanceAfter: row.balanceAfter,
    uomCode: row.uomCode || 'L',
    note: row.ledgerNote || row.movementNotes,
  }
}

function downloadBlob(blob: Blob, fileName: string) {
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = fileName
  link.click()
  URL.revokeObjectURL(url)
}

function exportLedgerExcel() {
  if (filteredLedgerRows.value.length === 0) {
    toast.error(t('shuboInventory.errors.exportNoData'))
    return
  }

  try {
    exporting.value = true
    const createdAt = new Date()
    const blob = createShuboLedgerWorkbookBlob({
      rows: filteredLedgerRows.value.map(toExportRow),
      locale: locale.value,
      createdAt,
    })
    downloadBlob(blob, buildShuboLedgerFileName(createdAt))
  } catch (error) {
    toast.error(messageText(error) || t('shuboInventory.errors.exportFailed'))
  } finally {
    exporting.value = false
  }
}

onMounted(() => {
  void refreshAll()
})
</script>
