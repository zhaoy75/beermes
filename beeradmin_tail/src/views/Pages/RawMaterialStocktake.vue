<template>
  <component :is="embedded ? 'div' : AdminLayout">
    <PageBreadcrumb v-if="!embedded" :pageTitle="t('stocktake.title')" />
    <main class="min-h-screen space-y-4 bg-white p-4 text-gray-900">
      <header class="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
        <div>
          <h1 class="text-xl font-semibold">{{ t('stocktake.title') }}</h1>
          <p class="text-sm text-gray-500">{{ t('stocktake.subtitle') }}</p>
        </div>
        <div class="flex gap-2">
          <button v-if="isAdmin" class="rounded bg-blue-600 px-3 py-2 text-sm text-white" @click="showCreate = true">
            {{ t('stocktake.actions.new') }}
          </button>
          <button class="rounded border px-3 py-2 text-sm disabled:opacity-50" :disabled="loading" @click="loadList">
            {{ t('common.refresh') }}
          </button>
        </div>
      </header>

      <div v-if="errorMessage" class="rounded border border-red-200 bg-red-50 p-3 text-sm text-red-700" role="alert">
        {{ errorMessage }}
      </div>

      <section class="overflow-hidden rounded-xl border border-gray-200 shadow-sm">
        <div class="overflow-x-auto">
          <table class="min-w-full text-sm">
            <thead class="bg-gray-100 font-semibold">
              <tr>
                <th class="px-3 py-3 text-left">{{ t('stocktake.table.number') }}</th>
                <th class="px-3 py-3 text-left">{{ t('stocktake.table.site') }}</th>
                <th class="px-3 py-3 text-left">{{ t('stocktake.table.status') }}</th>
                <th class="px-3 py-3 text-left">{{ t('stocktake.table.progress') }}</th>
                <th class="px-3 py-3 text-left">{{ t('stocktake.table.updated') }}</th>
                <th class="px-3 py-3 text-left">{{ t('common.actions') }}</th>
              </tr>
            </thead>
            <tbody class="divide-y">
              <tr v-for="row in rows" :key="row.id" :class="selectedId === row.id ? 'bg-blue-50' : 'hover:bg-gray-50'">
                <td class="px-3 py-3 font-mono text-xs">{{ row.stocktake_no }}</td>
                <td class="px-3 py-3">{{ row.site_name || row.site_code }}</td>
                <td class="px-3 py-3"><span class="rounded-full px-2 py-1 text-xs" :class="statusClass(row.status)">{{ statusLabel(row.status) }}</span></td>
                <td class="px-3 py-3">{{ row.counted_count }}/{{ row.line_count }} · {{ row.accepted_count }} {{ t('stocktake.accepted') }}</td>
                <td class="px-3 py-3">{{ formatDateTime(row.updated_at) }}</td>
                <td class="px-3 py-3"><button v-if="row.status === 'counting' || isAdmin" class="rounded border px-2 py-1 text-xs" @click="openDetail(row.id)">{{ t('common.view') }}</button><span v-else>—</span></td>
              </tr>
              <tr v-if="loading"><td colspan="6" class="px-4 py-10 text-center text-gray-500">{{ t('common.loading') }}</td></tr>
              <tr v-else-if="rows.length === 0"><td colspan="6" class="px-4 py-10 text-center text-gray-500">{{ t('common.noData') }}</td></tr>
            </tbody>
          </table>
        </div>
      </section>

      <section v-if="header" class="space-y-4 rounded-xl border border-gray-200 p-4 shadow-sm">
        <div class="flex flex-col gap-3 md:flex-row md:items-start md:justify-between">
          <div>
            <div class="flex items-center gap-2">
              <h2 class="font-semibold">{{ header.stocktake_no }}</h2>
              <span class="rounded-full px-2 py-1 text-xs" :class="statusClass(header.status)">{{ statusLabel(header.status) }}</span>
            </div>
            <p v-if="header.freeze_started_at" class="mt-1 text-xs text-amber-700">{{ t('stocktake.freezeNotice', { time: formatDateTime(header.freeze_started_at) }) }}</p>
          </div>
          <div class="flex flex-wrap gap-2">
            <button v-if="isAdmin && header.status === 'draft'" class="rounded bg-blue-600 px-3 py-2 text-sm text-white disabled:opacity-50" :disabled="saving" @click="startStocktake">{{ t('stocktake.actions.start') }}</button>
            <button v-if="isAdmin && ['draft', 'counting', 'review'].includes(header.status)" class="rounded border border-red-300 px-3 py-2 text-sm text-red-700 disabled:opacity-50" :disabled="saving" @click="cancelStocktake">{{ t('stocktake.actions.cancel') }}</button>
            <button class="rounded border px-3 py-2 text-sm disabled:opacity-50" :disabled="saving" @click="openDetail(header.id)">{{ t('common.refresh') }}</button>
          </div>
        </div>

        <div v-if="header.status === 'counting'" class="rounded border border-blue-200 bg-blue-50 p-3 text-sm text-blue-900">
          {{ t('stocktake.blindNotice') }}
        </div>

        <div v-if="detailRows.length" class="overflow-x-auto rounded border">
          <table class="min-w-full text-sm">
            <thead class="bg-gray-100 font-semibold">
              <tr>
                <th class="px-3 py-2 text-left">#</th>
                <th class="px-3 py-2 text-left">{{ t('stocktake.table.material') }}</th>
                <th class="px-3 py-2 text-left">{{ t('stocktake.table.lot') }}</th>
                <th v-if="canSeeExpected" class="px-3 py-2 text-right">{{ t('stocktake.table.expected') }}</th>
                <th class="px-3 py-2 text-right">{{ t('stocktake.table.counted') }}</th>
                <th v-if="canSeeExpected" class="px-3 py-2 text-right">{{ t('stocktake.table.variance') }}</th>
                <th v-if="header.status === 'review'" class="px-3 py-2 text-left">{{ t('stocktake.table.reason') }}</th>
              </tr>
            </thead>
            <tbody class="divide-y">
              <tr v-for="line in detailRows" :key="line.id">
                <td class="px-3 py-2">{{ line.line_no }}</td>
                <td class="px-3 py-2"><div class="font-medium">{{ line.position_snapshot?.material_name || line.material_id }}</div><div class="font-mono text-xs text-gray-500">{{ line.position_snapshot?.material_code }}</div></td>
                <td class="px-3 py-2 font-mono text-xs">{{ line.position_snapshot?.lot_no || t('stocktake.unexpected') }}</td>
                <td v-if="canSeeExpected" class="px-3 py-2 text-right">{{ quantity(line.expected_qty) }}</td>
                <td class="px-3 py-2 text-right">
                  <input v-if="header.status === 'counting'" v-model="countInputs[line.id]" type="number" min="0" step="0.000001" class="h-9 w-32 rounded border px-2 text-right" :aria-label="t('stocktake.table.counted')" @input="countDirty[line.id] = true" />
                  <span v-else>{{ quantity(line.latest_counted_qty) }}</span>
                </td>
                <td v-if="canSeeExpected" class="px-3 py-2 text-right" :class="Number(line.variance_qty ?? 0) === 0 ? '' : 'font-semibold text-amber-700'">{{ signedQuantity(line.variance_qty) }}</td>
                <td v-if="header.status === 'review'" class="px-3 py-2">
                  <div v-if="line.count_status === 'accepted'" class="flex items-center gap-2"><span class="text-green-700">{{ t('stocktake.accepted') }}</span><button v-if="isAdmin && Number(line.variance_qty ?? 0) !== 0" class="rounded border px-2 py-1 text-xs" @click="requestRecount(line.id)">{{ t('stocktake.actions.recount') }}</button></div>
                  <div v-else class="flex gap-2"><select v-model="reasonCodes[line.id]" class="h-9 rounded border bg-white px-2"><option value="">{{ t('stocktake.selectReason') }}</option><option value="damage">{{ t('stocktake.reasons.damage') }}</option><option value="entry_error">{{ t('stocktake.reasons.entryError') }}</option><option value="unknown">{{ t('stocktake.reasons.unknown') }}</option></select><input v-model.trim="reasonDetails[line.id]" class="h-9 min-w-48 rounded border px-2" :placeholder="t('stocktake.reasonDetail')" /></div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <div class="flex flex-wrap justify-end gap-2">
          <button v-if="header.status === 'counting'" class="rounded border px-3 py-2 text-sm disabled:opacity-50" :disabled="saving" @click="openUnexpected">{{ t('stocktake.actions.addUnexpected') }}</button>
          <button v-if="header.status === 'counting'" class="rounded border px-3 py-2 text-sm disabled:opacity-50" :disabled="saving" @click="saveCounts">{{ t('stocktake.actions.saveCounts') }}</button>
          <button v-if="header.status === 'counting'" class="rounded bg-blue-600 px-3 py-2 text-sm text-white disabled:opacity-50" :disabled="saving || hasDirtyCounts" :title="hasDirtyCounts ? t('stocktake.saveBeforeSubmit') : undefined" @click="submitCounts">{{ t('stocktake.actions.submit') }}</button>
          <button v-if="isAdmin && header.status === 'review' && unacceptedRows.length" class="rounded border px-3 py-2 text-sm disabled:opacity-50" :disabled="saving" @click="acceptVariances">{{ t('stocktake.actions.accept') }}</button>
          <button v-if="isAdmin && header.status === 'review' && !unacceptedRows.length" class="rounded bg-green-600 px-3 py-2 text-sm text-white disabled:opacity-50" :disabled="saving" @click="postStocktake">{{ t('stocktake.actions.post') }}</button>
        </div>
      </section>

      <div v-if="showCreate" class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4" @click.self="showCreate = false">
        <form class="w-full max-w-md space-y-4 rounded-xl bg-white p-5 shadow-xl" @submit.prevent="createStocktake">
          <h2 class="font-semibold">{{ t('stocktake.createTitle') }}</h2>
          <label class="block text-sm">{{ t('stocktake.table.site') }}<select v-model="createSiteId" required class="mt-1 h-10 w-full rounded border bg-white px-3"><option value="" disabled>{{ t('stocktake.selectSite') }}</option><option v-for="site in sites" :key="site.id" :value="site.id">{{ site.name }}</option></select></label>
          <label class="block text-sm">{{ t('stocktake.notes') }}<textarea v-model.trim="createNotes" class="mt-1 w-full rounded border p-3" rows="3" /></label>
          <div class="flex justify-end gap-2"><button type="button" class="rounded border px-3 py-2" @click="showCreate = false">{{ t('common.cancel') }}</button><button class="rounded bg-blue-600 px-3 py-2 text-white disabled:opacity-50" :disabled="saving || !createSiteId">{{ t('common.new') }}</button></div>
        </form>
      </div>

      <div v-if="showUnexpected" class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4" @click.self="showUnexpected = false">
        <form class="w-full max-w-lg space-y-4 rounded-xl bg-white p-5 shadow-xl" @submit.prevent="addUnexpected">
          <h2 class="font-semibold">{{ t('stocktake.unexpectedTitle') }}</h2>
          <p class="text-sm text-gray-600">{{ t('stocktake.unexpectedHelp') }}</p>
          <label class="block text-sm">{{ t('stocktake.table.material') }}<select v-model="unexpectedMaterialId" required class="mt-1 h-10 w-full rounded border bg-white px-3" @change="selectUnexpectedMaterial"><option value="" disabled>{{ t('stocktake.selectMaterial') }}</option><option v-for="material in materials" :key="material.id" :value="material.id">{{ material.material_code }} · {{ material.material_name }}</option></select></label>
          <label class="block text-sm">{{ t('stocktake.uom') }}<select v-model="unexpectedUomId" required class="mt-1 h-10 w-full rounded border bg-white px-3"><option value="" disabled>{{ t('stocktake.selectUom') }}</option><option v-for="uom in compatibleUnexpectedUoms" :key="uom.id" :value="uom.id">{{ uom.code }} · {{ uom.name }}</option></select></label>
          <fieldset class="space-y-2 rounded border p-3">
            <legend class="px-1 text-sm font-medium">{{ t('stocktake.lotIdentity') }}</legend>
            <label class="flex items-center gap-2 text-sm"><input v-model="unexpectedLotMode" type="radio" value="new" />{{ t('stocktake.newLot') }}</label>
            <label class="flex items-center gap-2 text-sm"><input v-model="unexpectedLotMode" type="radio" value="existing" />{{ t('stocktake.existingLot') }}</label>
            <select v-if="unexpectedLotMode === 'existing'" v-model="unexpectedLotId" required class="h-10 w-full rounded border bg-white px-3"><option value="" disabled>{{ t('stocktake.selectLot') }}</option><option v-for="lot in unexpectedLots" :key="lot.id" :value="lot.id">{{ lot.lot_no }}</option></select>
            <div v-else class="grid gap-3 sm:grid-cols-2">
              <label class="block text-sm">{{ t('stocktake.lotNo') }}<input v-model.trim="unexpectedLotNo" required class="mt-1 h-10 w-full rounded border px-3" /></label>
              <label class="block text-sm">{{ t('stocktake.expiry') }}<input v-model="unexpectedExpiresAt" type="date" class="mt-1 h-10 w-full rounded border px-3" /></label>
            </div>
            <div v-if="unexpectedLotMode === 'new'" class="mt-3 border-t pt-3">
              <p class="mb-2 text-sm font-medium">{{ t('rawMaterialInventoryEdit.attributeTitle') }}</p>
              <p v-if="unexpectedAttrLoading" class="text-sm text-gray-500">{{ t('common.loading') }}</p>
              <p v-else-if="unexpectedAttrFields.length === 0" class="text-sm text-gray-500">{{ t('rawMaterialInventoryEdit.attributeEmpty') }}</p>
              <div v-else class="grid gap-3 sm:grid-cols-2">
                <label v-for="field in unexpectedAttrFields" :key="field.attr_id" class="block text-sm" :class="stocktakeAttrInputKind(field) === 'json' ? 'sm:col-span-2' : ''">
                  {{ stocktakeAttrLabel(field) }}<span v-if="field.required" class="text-red-600">*</span>
                  <select v-if="stocktakeAttrInputKind(field) === 'select'" v-model="field.value" class="mt-1 h-10 w-full rounded border bg-white px-3">
                    <option value="">{{ t('common.select') }}</option>
                    <option v-for="option in stocktakeAttrOptions(field)" :key="String(option.value)" :value="String(option.value)">{{ option.label }}</option>
                  </select>
                  <input v-else-if="stocktakeAttrInputKind(field) === 'boolean'" v-model="field.value" type="checkbox" class="ml-2 h-4 w-4 rounded border-gray-300" />
                  <textarea v-else-if="stocktakeAttrInputKind(field) === 'json'" :value="typeof field.value === 'string' ? field.value : ''" rows="3" class="mt-1 w-full rounded border px-3 py-2 font-mono text-sm" @input="updateStocktakeAttrText(field, $event)" />
                  <input v-else v-model="field.value" :type="stocktakeAttrInputKind(field)" class="mt-1 h-10 w-full rounded border px-3" />
                  <span v-if="field.error" class="mt-1 block text-xs text-red-600">{{ field.error }}</span>
                </label>
              </div>
            </div>
          </fieldset>
          <div class="flex justify-end gap-2"><button type="button" class="rounded border px-3 py-2" @click="showUnexpected = false">{{ t('common.cancel') }}</button><button class="rounded bg-blue-600 px-3 py-2 text-white disabled:opacity-50" :disabled="saving || !canAddUnexpected">{{ t('stocktake.actions.addUnexpected') }}</button></div>
        </form>
      </div>
    </main>
  </component>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute } from 'vue-router'
import { toast } from 'vue3-toastify'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import { normalizeBatchAttrDataType, validateBatchAttrField } from '@/lib/batchAttrValidation'
import { createRequestKey } from '@/lib/requestKey'
import { formatRpcErrorMessage } from '@/lib/rpcErrors'
import { supabase } from '@/lib/supabase'
import { getCurrentTenantContext, getCurrentTenantMembership } from '@/modules/tenant/services/tenantContext'

withDefaults(defineProps<{ embedded?: boolean }>(), { embedded: false })
type StocktakeRow = { id: string; stocktake_no: string; site_id: string; site_code: string; site_name: string; status: string; line_count: number; counted_count: number; accepted_count: number; row_version: number; freeze_started_at?: string | null; updated_at: string }
type StocktakeLine = { id: string; line_no: number; material_id: string; row_version: number; count_status: string; expected_qty?: string | number; latest_counted_qty?: string | number | null; variance_qty?: string | number | null; position_snapshot?: Record<string, unknown> }
type StocktakeHeader = StocktakeRow & { notes?: string | null }
type MaterialOption = { id: string; material_code: string; material_name: string; material_type_id: string | null; base_uom_id: string | null }
type UomOption = { id: string; code: string; name: string; dimension: string; base_code: string | null; base_factor: number }
type LotOption = { id: string; lot_no: string; material_id: string; uom_id: string; status: string }
type NameI18n = { ja?: string | null; en?: string | null } | null
type StocktakeAttrDef = {
  attr_id: number
  code: string
  name: string
  name_i18n: NameI18n
  data_type: string
  required: boolean
  uom_id: string | null
  num_min: number | null
  num_max: number | null
  text_regex: string | null
  allowed_values: unknown
  ref_kind: string | null
  ref_domain: string | null
  is_active: boolean
}
type StocktakeAttrRule = {
  required: boolean
  ui_widget: string | null
  attr_def: StocktakeAttrDef | StocktakeAttrDef[] | null
}
type StocktakeAttrField = {
  attr_id: number
  code: string
  name: string
  name_i18n: NameI18n
  data_type: string
  required: boolean
  ui_widget: string
  uom_id: string | null
  num_min: number | null
  num_max: number | null
  text_regex: string | null
  allowed_values: unknown
  ref_kind: string | null
  ref_domain: string | null
  value: string | boolean
  options: Array<{ value: string | number; label: string }>
  error: string
}
const { t, locale } = useI18n()
const route = useRoute()
const mesClient = () => supabase.schema('mes')
const rows = ref<StocktakeRow[]>([])
const sites = ref<{ id: string; name: string }[]>([])
const materials = ref<MaterialOption[]>([])
const uoms = ref<UomOption[]>([])
const lots = ref<LotOption[]>([])
const tenantId = ref('')
const selectedId = ref('')
const header = ref<StocktakeHeader | null>(null)
const detailRows = ref<StocktakeLine[]>([])
const loading = ref(false)
const saving = ref(false)
const isAdmin = ref(false)
const errorMessage = ref('')
const showCreate = ref(false)
const showUnexpected = ref(false)
const createSiteId = ref('')
const createNotes = ref('')
const unexpectedMaterialId = ref('')
const unexpectedUomId = ref('')
const unexpectedLotMode = ref<'new' | 'existing'>('new')
const unexpectedLotId = ref('')
const unexpectedLotNo = ref('')
const unexpectedExpiresAt = ref('')
const unexpectedAttrFields = ref<StocktakeAttrField[]>([])
const unexpectedAttrLoading = ref(false)
const attrReferenceOptions = new Map<string, Array<{ value: string | number; label: string }>>()
const countInputs = reactive<Record<string, string>>({})
const countDirty = reactive<Record<string, boolean>>({})
const countRequestKeys = reactive<Record<string, string>>({})
const reasonCodes = reactive<Record<string, string>>({})
const reasonDetails = reactive<Record<string, string>>({})
const postRequestKey = ref('')
const canSeeExpected = computed(() => detailRows.value.some((line) => line.expected_qty !== undefined))
const unacceptedRows = computed(() => detailRows.value.filter((line) => line.count_status !== 'accepted'))
const hasDirtyCounts = computed(() => detailRows.value.some((line) => countDirty[line.id]))
const unexpectedLots = computed(() => lots.value.filter((lot) => lot.material_id === unexpectedMaterialId.value && lot.uom_id === unexpectedUomId.value && !detailRows.value.some((line) => line.position_snapshot?.lot_no === lot.lot_no)))
const compatibleUnexpectedUoms = computed(() => {
  const material = materials.value.find((row) => row.id === unexpectedMaterialId.value)
  const baseUom = uoms.value.find((row) => row.id === material?.base_uom_id)
  if (!baseUom) return []
  return uoms.value.filter((row) => row.id === baseUom.id || (
    row.dimension === baseUom.dimension
    && (row.base_code || row.code).toLowerCase() === (baseUom.base_code || baseUom.code).toLowerCase()
    && row.base_factor > 0
    && baseUom.base_factor > 0
  ))
})
const canAddUnexpected = computed(() => Boolean(
  unexpectedMaterialId.value
  && unexpectedUomId.value
  && !unexpectedAttrLoading.value
  && (unexpectedLotMode.value === 'existing' || unexpectedAttrFields.value.every((field) => !field.required || !stocktakeAttrValueEmpty(field)))
  && (unexpectedLotMode.value === 'existing' ? unexpectedLotId.value : unexpectedLotNo.value.trim()),
))

function quantity(value: unknown) { return value == null ? '—' : Number(value).toLocaleString(locale.value, { maximumFractionDigits: 6 }) }
function signedQuantity(value: unknown) { if (value == null) return '—'; const number = Number(value); return `${number > 0 ? '+' : ''}${quantity(number)}` }
function formatDateTime(value?: string | null) { return value ? new Intl.DateTimeFormat(locale.value, { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Asia/Tokyo' }).format(new Date(value)) : '—' }
function statusLabel(status: string) { return t(`stocktake.status.${status}` as never) }
function statusClass(status: string) { return status === 'posted' ? 'bg-green-100 text-green-800' : status === 'cancelled' ? 'bg-gray-200 text-gray-700' : status === 'review' ? 'bg-amber-100 text-amber-800' : status === 'counting' ? 'bg-blue-100 text-blue-800' : 'bg-gray-100 text-gray-700' }
function report(error: unknown, key = 'stocktake.failed') { console.error(error); errorMessage.value = formatRpcErrorMessage(error, { fallbackKey: key }); toast.error(errorMessage.value) }

function stocktakeAttrLabel(field: StocktakeAttrField) {
  const isJa = locale.value.toString().toLowerCase().startsWith('ja')
  return (isJa ? field.name_i18n?.ja : field.name_i18n?.en)?.trim()
    || field.name
    || field.code
}
function stocktakeAttrOptions(field: StocktakeAttrField) {
  if (field.options.length) return field.options
  if (Array.isArray(field.allowed_values)) return field.allowed_values.map((value) => ({ value: String(value), label: String(value) }))
  if (!field.allowed_values || typeof field.allowed_values !== 'object') return []
  return Object.entries(field.allowed_values as Record<string, unknown>).map(([value, label]) => ({ value, label: String(label ?? value) }))
}
function stocktakeAttrInputKind(field: StocktakeAttrField) {
  const dataType = normalizeBatchAttrDataType(field.data_type)
  if (field.ui_widget === 'select' || dataType === 'ref' || stocktakeAttrOptions(field).length) return 'select'
  if (field.ui_widget === 'toggle' || dataType === 'bool') return 'boolean'
  if (dataType === 'json') return 'json'
  if (dataType === 'date') return 'date'
  if (dataType === 'timestamp') return 'datetime-local'
  if (dataType === 'number') return 'number'
  return 'text'
}
function stocktakeAttrValueEmpty(field: StocktakeAttrField) {
  if (normalizeBatchAttrDataType(field.data_type) === 'bool') return false
  return field.value == null || String(field.value).trim() === ''
}
function updateStocktakeAttrText(field: StocktakeAttrField, event: Event) {
  field.value = (event.target as HTMLInputElement | HTMLTextAreaElement | null)?.value ?? ''
}
async function loadStocktakeAttrReferenceOptions(kind: string | null, domain: string | null) {
  if (!kind || !domain) return []
  const key = `${kind}:${domain}`
  const cached = attrReferenceOptions.get(key)
  if (cached) return cached
  let options: Array<{ value: string | number; label: string }> = []
  if (kind === 'type_def') {
    const { data, error } = await supabase.from('type_def').select('type_id,code,name').eq('domain', domain).eq('is_active', true).order('sort_order')
    if (error) throw error
    options = (data ?? []).map((row) => ({ value: String(row.type_id), label: String(row.name ?? row.code ?? row.type_id) }))
  } else if (kind === 'registry_def') {
    const { data, error } = await supabase.from('registry_def').select('def_id,def_key,spec').eq('kind', domain).eq('is_active', true).order('def_key')
    if (error) throw error
    options = (data ?? []).map((row) => {
      const spec = row.spec && typeof row.spec === 'object' && !Array.isArray(row.spec) ? row.spec as Record<string, unknown> : {}
      return { value: String(row.def_id), label: String(spec.name ?? row.def_key ?? row.def_id) }
    })
  }
  attrReferenceOptions.set(key, options)
  return options
}
async function loadUnexpectedAttrFields(materialTypeId: string) {
  unexpectedAttrFields.value = []
  if (!materialTypeId || !tenantId.value) return
  unexpectedAttrLoading.value = true
  try {
    const assignment = await supabase.from('entity_attr_set').select('attr_set_id').eq('tenant_id', tenantId.value).eq('entity_type', 'material_type').eq('entity_id', materialTypeId).eq('is_active', true)
    if (assignment.error) throw assignment.error
    const setIds = (assignment.data ?? []).map((row) => Number(row.attr_set_id))
    if (!setIds.length) return
    const rules = await supabase.from('attr_set_rule').select('required,ui_widget,attr_def:attr_def!fk_attr_set_rule_attr(attr_id,code,name,name_i18n,data_type,required,uom_id,num_min,num_max,text_regex,allowed_values,ref_kind,ref_domain,is_active)').eq('tenant_id', tenantId.value).in('attr_set_id', setIds).eq('is_active', true).order('sort_order')
    if (rules.error) throw rules.error
    const fields: StocktakeAttrField[] = []
    for (const rawRule of rules.data ?? []) {
      const rule = rawRule as unknown as StocktakeAttrRule
      const definition = Array.isArray(rule.attr_def) ? rule.attr_def[0] : rule.attr_def
      if (!definition || !definition.is_active) continue
      fields.push({
        attr_id: Number(definition.attr_id), code: definition.code, name: definition.name,
        name_i18n: definition.name_i18n ?? null, data_type: normalizeBatchAttrDataType(definition.data_type),
        required: Boolean(rule.required || definition.required), ui_widget: rule.ui_widget ?? '', uom_id: definition.uom_id ?? null,
        num_min: definition.num_min == null ? null : Number(definition.num_min), num_max: definition.num_max == null ? null : Number(definition.num_max),
        text_regex: definition.text_regex ?? null, allowed_values: definition.allowed_values, ref_kind: definition.ref_kind ?? null,
        ref_domain: definition.ref_domain ?? null, value: normalizeBatchAttrDataType(definition.data_type) === 'bool' ? false : '',
        options: await loadStocktakeAttrReferenceOptions(definition.ref_kind, definition.ref_domain), error: '',
      })
    }
    unexpectedAttrFields.value = fields
  } catch (error) {
    report(error)
  } finally {
    unexpectedAttrLoading.value = false
  }
}
function validateUnexpectedAttrFields() {
  let valid = true
  for (const field of unexpectedAttrFields.value) {
    field.error = validateBatchAttrField(field, {
      required: (label) => t('errors.required', { field: label }),
      mustBeNumber: (label) => t('errors.mustBeNumber', { field: label }),
      minValue: (label, min) => t('rawMaterialInventoryEdit.attributeMin', { field: label, min }),
      maxValue: (label, max) => t('rawMaterialInventoryEdit.attributeMax', { field: label, max }),
      pattern: (label) => t('rawMaterialInventoryEdit.attributePattern', { field: label }),
      allowedValues: (label) => t('rawMaterialInventoryEdit.attributeAllowedValues', { field: label }),
      invalidJson: (label) => t('rawMaterialInventoryEdit.attributeJson', { field: label }),
      invalidReference: (label) => t('rawMaterialInventoryEdit.attributeReference', { field: label }),
    })
    if (field.error) valid = false
  }
  return valid
}
function buildUnexpectedAttrValues() {
  const rows: Array<Record<string, unknown>> = []
  for (const field of unexpectedAttrFields.value) {
    if (stocktakeAttrValueEmpty(field)) continue
    const row: Record<string, unknown> = { attr_id: field.attr_id, uom_id: field.uom_id }
    const dataType = normalizeBatchAttrDataType(field.data_type)
    if (dataType === 'number') row.value_num = Number(field.value)
    else if (dataType === 'bool') row.value_bool = Boolean(field.value)
    else if (dataType === 'date') row.value_date = String(field.value)
    else if (dataType === 'timestamp') row.value_ts = new Date(String(field.value)).toISOString()
    else if (dataType === 'json') row.value_json = JSON.parse(String(field.value))
    else if (dataType === 'ref' && field.ref_kind === 'registry_def') row.value_json = { def_id: String(field.value), kind: field.ref_domain }
    else if (dataType === 'ref') row.value_ref_type_id = String(field.value)
    else row.value_text = String(field.value)
    rows.push(row)
  }
  return rows
}

async function loadSites() { const { data, error } = await supabase.from('mst_sites').select('id,name').eq('active', true).order('name'); if (error) throw error; sites.value = (data ?? []).map((row) => ({ id: row.id, name: row.name })) }
async function loadPermissions() { const context = await getCurrentTenantContext(); tenantId.value = context.tenantId ?? ''; const role = String(context.appRole ?? '').toLowerCase(); const membership = await getCurrentTenantMembership(); isAdmin.value = Boolean(context.isSystemAdmin || context.isAppAdmin || ['admin', 'owner', 'tenant_admin'].includes(role) || membership.isTenantAdmin) }
async function loadUnexpectedOptions() {
  const [typeResult, materialResult, uomResult, lotResult] = await Promise.all([
    supabase.from('type_def').select('type_id,parent_type_id,code').eq('domain', 'material_type').eq('is_active', true),
    mesClient().from('mst_material').select('id,material_code,material_name,material_type_id,base_uom_id').eq('status', 'active').order('material_code'),
    supabase.from('mst_uom').select('id,code,name,dimension,base_code,base_factor').order('code'),
    supabase.from('lot').select('id,lot_no,material_id,uom_id,status').eq('status', 'active').order('lot_no'),
  ])
  if (typeResult.error) throw typeResult.error
  if (materialResult.error) throw materialResult.error
  if (uomResult.error) throw uomResult.error
  if (lotResult.error) throw lotResult.error
  const types = (typeResult.data ?? []).map((row) => ({ type_id: String(row.type_id), parent_type_id: row.parent_type_id == null ? null : String(row.parent_type_id), code: String(row.code) }))
  const rawTypeIds = new Set(types.filter((row) => row.code === 'RAW_MATERIAL').map((row) => row.type_id))
  let changed = true
  while (changed) {
    changed = false
    for (const row of types) if (row.parent_type_id && rawTypeIds.has(row.parent_type_id) && !rawTypeIds.has(row.type_id)) { rawTypeIds.add(row.type_id); changed = true }
  }
  materials.value = (materialResult.data ?? []).filter((row) => row.material_type_id && rawTypeIds.has(String(row.material_type_id))).map((row) => ({ id: String(row.id), material_code: String(row.material_code ?? ''), material_name: String(row.material_name ?? ''), material_type_id: row.material_type_id == null ? null : String(row.material_type_id), base_uom_id: row.base_uom_id == null ? null : String(row.base_uom_id) }))
  uoms.value = (uomResult.data ?? []).map((row) => ({ id: String(row.id), code: String(row.code ?? ''), name: String(row.name ?? ''), dimension: String(row.dimension ?? ''), base_code: row.base_code == null ? null : String(row.base_code), base_factor: Number(row.base_factor ?? 0) }))
  lots.value = (lotResult.data ?? []).map((row) => ({ id: String(row.id), lot_no: String(row.lot_no ?? ''), material_id: String(row.material_id), uom_id: String(row.uom_id), status: String(row.status) }))
}
async function loadList() { loading.value = true; errorMessage.value = ''; try { const { data, error } = await supabase.rpc('inventory_stocktake_list_get', { p_filter: {} }); if (error) throw error; rows.value = (data?.rows ?? []) as StocktakeRow[] } catch (error) { report(error, 'stocktake.loadFailed') } finally { loading.value = false } }
async function openDetail(id: string) { selectedId.value = id; saving.value = true; errorMessage.value = ''; try { const { data, error } = await supabase.rpc('inventory_stocktake_detail_get', { p_stocktake_id: id }); if (error) throw error; header.value = data.stocktake as StocktakeHeader; detailRows.value = (data.rows ?? []) as StocktakeLine[]; for (const line of detailRows.value) { countInputs[line.id] = line.latest_counted_qty == null ? '' : String(line.latest_counted_qty); countDirty[line.id] = false; reasonCodes[line.id] = reasonCodes[line.id] ?? ''; reasonDetails[line.id] = reasonDetails[line.id] ?? '' } } catch (error) { report(error, 'stocktake.loadFailed') } finally { saving.value = false } }
async function createStocktake() { saving.value = true; try { const { data, error } = await supabase.rpc('inventory_stocktake_create', { p_doc: { site_id: createSiteId.value, notes: createNotes.value || null } }); if (error) throw error; showCreate.value = false; createNotes.value = ''; await loadList(); await openDetail(data.id); toast.success(t('stocktake.created')) } catch (error) { report(error) } finally { saving.value = false } }
function openUnexpected() { unexpectedMaterialId.value = ''; unexpectedUomId.value = ''; unexpectedLotMode.value = 'new'; unexpectedLotId.value = ''; unexpectedLotNo.value = ''; unexpectedExpiresAt.value = ''; unexpectedAttrFields.value = []; showUnexpected.value = true }
async function selectUnexpectedMaterial() { unexpectedLotId.value = ''; const material = materials.value.find((row) => row.id === unexpectedMaterialId.value); unexpectedUomId.value = material?.base_uom_id ?? ''; await loadUnexpectedAttrFields(material?.material_type_id ?? '') }
async function addUnexpected() {
  if (!header.value || !canAddUnexpected.value) return
  if (unexpectedLotMode.value === 'new' && !validateUnexpectedAttrFields()) return
  saving.value = true
  try {
    const pDoc: Record<string, unknown> = { expected_row_version: header.value.row_version, material_id: unexpectedMaterialId.value, uom_id: unexpectedUomId.value }
    if (unexpectedLotMode.value === 'existing') pDoc.lot_id = unexpectedLotId.value
    else pDoc.new_lot_doc = { lot_no: unexpectedLotNo.value.trim(), expires_at: unexpectedExpiresAt.value || null, attr_values: buildUnexpectedAttrValues(), meta: {} }
    const { error } = await supabase.rpc('inventory_stocktake_unexpected_add', { p_stocktake_id: header.value.id, p_doc: pDoc })
    if (error) throw error
    showUnexpected.value = false
    toast.success(t('stocktake.unexpectedAdded'))
    await openDetail(header.value.id)
  } catch (error) { report(error) } finally { saving.value = false }
}
async function startStocktake() { if (!header.value || !window.confirm(t('stocktake.confirmStart'))) return; await command('inventory_stocktake_start', { p_stocktake_id: header.value.id, p_doc: { expected_row_version: header.value.row_version } }, t('stocktake.started')) }
async function saveCounts() { if (!header.value) return; const countRows = detailRows.value.filter((line) => countDirty[line.id] && countInputs[line.id] !== '').map((line) => ({ line_id: line.id, counted_qty: countInputs[line.id], expected_line_row_version: line.row_version, request_key: countRequestKeys[line.id] ||= createRequestKey() })); if (!countRows.length) { toast.error(t('stocktake.countRequired')); return } const saved = await command('inventory_stocktake_count_save', { p_stocktake_id: header.value.id, p_doc: { expected_row_version: header.value.row_version, rows: countRows } }, t('common.saved'), false); if (saved) Object.keys(countRequestKeys).forEach((key) => delete countRequestKeys[key]) }
async function submitCounts() { if (!header.value || !window.confirm(t('stocktake.confirmSubmit'))) return; await command('inventory_stocktake_submit', { p_stocktake_id: header.value.id, p_doc: { expected_row_version: header.value.row_version } }, t('stocktake.submitted')) }
async function acceptVariances() { if (!header.value) return; const reviewRows = unacceptedRows.value.map((line) => ({ line_id: line.id, expected_line_row_version: line.row_version, reason_code: reasonCodes[line.id], reason: reasonDetails[line.id] || null })); await command('inventory_stocktake_review_save', { p_stocktake_id: header.value.id, p_doc: { expected_row_version: header.value.row_version, rows: reviewRows } }, t('stocktake.accepted')) }
async function requestRecount(lineId: string) { if (!header.value) return; const reason = window.prompt(t('stocktake.recountReason'))?.trim(); if (!reason) return; await command('inventory_stocktake_recount', { p_stocktake_id: header.value.id, p_doc: { expected_row_version: header.value.row_version, line_ids: [lineId], reason } }, t('stocktake.recountRequested')) }
async function postStocktake() { if (!header.value) return; saving.value = true; try { const { data: preview, error: previewError } = await supabase.rpc('inventory_stocktake_post_preview', { p_stocktake_id: header.value.id, p_doc: {} }); if (previewError) throw previewError; if (!window.confirm(t('stocktake.confirmPost', { increase: quantity(preview.increase_qty), decrease: quantity(preview.decrease_qty) }))) return; postRequestKey.value ||= createRequestKey(); const { error } = await supabase.rpc('inventory_stocktake_post', { p_stocktake_id: header.value.id, p_doc: { expected_row_version: preview.row_version, preview_hash: preview.preview_hash, request_key: postRequestKey.value } }); if (error) throw error; postRequestKey.value = ''; toast.success(t('stocktake.posted')); await loadList(); await openDetail(header.value.id) } catch (error) { report(error) } finally { saving.value = false } }
async function cancelStocktake() { if (!header.value) return; const reason = window.prompt(t('stocktake.cancelReason'))?.trim(); if (!reason) return; await command('inventory_stocktake_cancel', { p_stocktake_id: header.value.id, p_doc: { expected_row_version: header.value.row_version, reason } }, t('stocktake.cancelled')) }
async function command(name: string, args: Record<string, unknown>, success: string, reloadList = true) { if (!header.value) return false; saving.value = true; try { const currentId = header.value.id; const { error } = await supabase.rpc(name, args); if (error) throw error; toast.success(success); if (reloadList) await loadList(); if (name === 'inventory_stocktake_submit' && !isAdmin.value) { header.value = null; detailRows.value = []; selectedId.value = '' } else await openDetail(currentId); return true } catch (error) { report(error); return false } finally { saving.value = false } }

onMounted(async () => { try { await Promise.all([loadPermissions(), loadSites(), loadUnexpectedOptions(), loadList()]); const stocktakeId = typeof route.query.stocktake_id === 'string' ? route.query.stocktake_id : ''; if (stocktakeId) await openDetail(stocktakeId) } catch (error) { report(error, 'stocktake.loadFailed') } })
</script>
