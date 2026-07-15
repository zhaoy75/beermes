<template>
  <component :is="embedded ? 'div' : AdminLayout">
    <PageBreadcrumb v-if="!embedded" :pageTitle="t('purchaseOrders.title')" />
    <main class="min-h-screen space-y-4 bg-white p-4 text-gray-900">
      <header class="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
        <div>
          <h1 class="text-xl font-semibold">{{ t('purchaseOrders.title') }}</h1>
          <p class="text-sm text-gray-500">{{ t('purchaseOrders.subtitle') }}</p>
        </div>
        <div class="flex gap-2">
          <RouterLink
            to="/material-planning"
            class="rounded border px-3 py-2 text-sm hover:bg-gray-50"
            >{{ t('purchaseOrders.planning') }}</RouterLink
          ><button class="rounded bg-blue-600 px-3 py-2 text-sm text-white" @click="openCreate()">
            {{ t('common.new') }}</button
          ><button class="rounded border px-3 py-2 text-sm" :disabled="loading" @click="loadOrders">
            {{ t('common.refresh') }}
          </button>
        </div>
      </header>

      <section class="rounded-xl border p-4 shadow-sm">
        <form class="grid gap-3 md:grid-cols-3" @submit.prevent="loadOrders">
          <label class="text-sm text-gray-600"
            >{{ t('purchaseOrders.filters.status')
            }}<select
              v-model="filters.status"
              class="mt-1 h-10 w-full rounded border bg-white px-3"
            >
              <option value="">{{ t('common.all') }}</option>
              <option v-for="status in statuses" :key="status" :value="status">
                {{ statusLabel(status) }}
              </option>
            </select></label
          >
          <label class="text-sm text-gray-600"
            >{{ t('purchaseOrders.filters.supplier')
            }}<select
              v-model="filters.supplierSiteId"
              class="mt-1 h-10 w-full rounded border bg-white px-3"
            >
              <option value="">{{ t('common.all') }}</option>
              <option v-for="site in supplierChoices" :key="site.id" :value="site.id">
                {{ site.name }}
              </option>
            </select></label
          >
        </form>
      </section>

      <section class="overflow-hidden rounded-xl border shadow-sm">
        <div
          v-if="errorMessage"
          class="border-b border-red-200 bg-red-50 p-3 text-sm text-red-700"
          role="alert"
        >
          {{ errorMessage }}
        </div>
        <div class="hidden overflow-x-auto md:block">
          <table class="min-w-full text-sm">
            <thead class="bg-gray-100 font-semibold">
              <tr>
                <th class="px-3 py-3 text-left">{{ t('purchaseOrders.table.orderNo') }}</th>
                <th class="px-3 py-3 text-left">{{ t('purchaseOrders.table.supplier') }}</th>
                <th class="px-3 py-3 text-left">{{ t('purchaseOrders.table.status') }}</th>
                <th class="px-3 py-3 text-left">{{ t('purchaseOrders.table.orderedOn') }}</th>
                <th class="px-3 py-3 text-left">{{ t('purchaseOrders.table.delivery') }}</th>
                <th class="px-3 py-3 text-right">{{ t('purchaseOrders.table.lines') }}</th>
                <th class="px-3 py-3 text-right">{{ t('purchaseOrders.table.total') }}</th>
                <th class="px-3 py-3 text-left">{{ t('common.actions') }}</th>
              </tr>
            </thead>
            <tbody class="divide-y">
              <tr v-for="row in rows" :key="row.id" class="hover:bg-gray-50">
                <td class="px-3 py-3 font-mono text-xs">{{ row.order_no }}</td>
                <td class="px-3 py-3">{{ row.supplier_name }}</td>
                <td class="px-3 py-3">
                  <span class="rounded-full px-2 py-1 text-xs" :class="statusClass(row.status)">{{
                    statusLabel(row.status)
                  }}</span>
                </td>
                <td class="px-3 py-3">{{ formatDateOnly(row.ordered_on, locale) }}</td>
                <td class="px-3 py-3">{{ formatDateOnly(row.next_delivery_date, locale) }}</td>
                <td class="px-3 py-3 text-right">{{ row.line_count }}</td>
                <td class="px-3 py-3 text-right">
                  {{ money(row.total_amount, row.currency_code) }}
                </td>
                <td class="px-3 py-3">
                  <button class="rounded border px-2 py-1 text-xs" @click="openDetail(row.id)">
                    {{ t('common.view') }}
                  </button>
                </td>
              </tr>
              <tr v-if="loading">
                <td colspan="8" class="px-4 py-10 text-center text-gray-500">
                  {{ t('common.loading') }}
                </td>
              </tr>
              <tr v-else-if="rows.length === 0">
                <td colspan="8" class="px-4 py-10 text-center text-gray-500">
                  {{ t('common.noData') }}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <div class="grid gap-3 p-3 md:hidden">
          <article v-for="row in rows" :key="`mobile:${row.id}`" class="rounded-lg border p-3">
            <div class="flex justify-between">
              <div>
                <p class="font-mono text-xs">{{ row.order_no }}</p>
                <h2 class="font-semibold">{{ row.supplier_name }}</h2>
              </div>
              <span class="h-fit rounded-full px-2 py-1 text-xs" :class="statusClass(row.status)">{{
                statusLabel(row.status)
              }}</span>
            </div>
            <dl class="mt-3 grid grid-cols-2 gap-2 text-sm">
              <div>
                <dt class="text-gray-500">{{ t('purchaseOrders.table.delivery') }}</dt>
                <dd>{{ formatDateOnly(row.next_delivery_date, locale) }}</dd>
              </div>
              <div>
                <dt class="text-gray-500">{{ t('purchaseOrders.table.total') }}</dt>
                <dd>{{ money(row.total_amount, row.currency_code) }}</dd>
              </div>
            </dl>
            <button class="mt-3 rounded border px-3 py-1 text-sm" @click="openDetail(row.id)">
              {{ t('common.view') }}
            </button>
          </article>
        </div>
      </section>

      <div
        v-if="showEditor"
        class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4"
        @click.self="closeEditor"
      >
        <form
          class="max-h-[92vh] w-full max-w-5xl overflow-y-auto rounded-xl bg-white shadow-xl"
          @submit.prevent="saveOrder"
        >
          <header class="flex items-center justify-between border-b p-4">
            <div>
              <h2 class="font-semibold">{{ editorTitle }}</h2>
              <p v-if="form.status" class="text-sm text-gray-500">{{ statusLabel(form.status) }}</p>
            </div>
            <button type="button" class="rounded border px-3 py-1" @click="closeEditor">
              {{ t('common.close') }}
            </button>
          </header>
          <div class="space-y-4 p-4">
            <div
              v-if="planningDefaultsMissing"
              class="rounded border border-amber-300 bg-amber-50 p-3 text-sm text-amber-900"
              role="alert"
            >
              {{ t('purchaseOrders.planningDefaultsWarning') }}
            </div>
            <div
              v-if="expediteRequired"
              class="rounded border border-amber-300 bg-amber-50 p-3 text-sm text-amber-900"
              role="alert"
            >
              {{ t('purchaseOrders.expediteWarning') }}
            </div>
            <div class="grid gap-3 md:grid-cols-4">
              <label class="text-sm"
                >{{ t('purchaseOrders.form.orderNo')
                }}<input
                  v-model.trim="form.order_no"
                  class="mt-1 h-10 w-full rounded border px-3"
                  :disabled="readOnly"
              /></label>
              <label class="text-sm"
                >{{ t('purchaseOrders.form.supplier')
                }}<select
                  v-model="form.supplier_site_id"
                  class="mt-1 h-10 w-full rounded border bg-white px-3"
                  :disabled="readOnly"
                  required
                >
                  <option value="">{{ t('common.select') }}</option>
                  <option v-for="site in supplierChoices" :key="site.id" :value="site.id">
                    {{ site.name }}
                  </option>
                </select></label
              >
              <label class="text-sm"
                >{{ t('purchaseOrders.form.orderedOn')
                }}<input
                  v-model="form.ordered_on"
                  type="date"
                  class="mt-1 h-10 w-full rounded border px-3"
                  :disabled="readOnly"
                  required
              /></label>
              <label class="text-sm"
                >{{ t('purchaseOrders.form.currency')
                }}<input
                  v-model.trim="form.currency_code"
                  maxlength="3"
                  class="mt-1 h-10 w-full rounded border px-3 uppercase"
                  :disabled="readOnly"
                  required
              /></label>
            </div>
            <label class="block text-sm"
              >{{ t('purchaseOrders.form.note')
              }}<textarea
                v-model.trim="form.note"
                rows="2"
                class="mt-1 w-full rounded border px-3 py-2"
                :disabled="readOnly"
              />
            </label>
            <section class="overflow-x-auto rounded-lg border">
              <header class="flex items-center justify-between border-b bg-gray-50 p-3">
                <h3 class="font-semibold">{{ t('purchaseOrders.form.lines') }}</h3>
                <button
                  v-if="!readOnly"
                  type="button"
                  class="rounded border px-2 py-1 text-xs"
                  @click="addLine"
                >
                  {{ t('purchaseOrders.form.addLine') }}
                </button>
              </header>
              <table class="min-w-[1050px] w-full text-sm">
                <thead class="bg-gray-100">
                  <tr>
                    <th class="p-2 text-left">#</th>
                    <th class="p-2 text-left">{{ t('purchaseOrders.form.material') }}</th>
                    <th class="p-2 text-left">{{ t('purchaseOrders.form.destination') }}</th>
                    <th class="p-2 text-left">{{ t('purchaseOrders.form.qty') }}</th>
                    <th class="p-2 text-left">{{ t('purchaseOrders.form.uom') }}</th>
                    <th class="p-2 text-left">{{ t('purchaseOrders.form.factor') }}</th>
                    <th class="p-2 text-left">{{ t('purchaseOrders.form.delivery') }}</th>
                    <th class="p-2 text-left">{{ t('purchaseOrders.form.price') }}</th>
                    <th class="p-2 text-left">{{ t('purchaseOrders.form.receivedOpen') }}</th>
                    <th class="p-2"></th>
                  </tr>
                </thead>
                <tbody class="divide-y">
                  <tr v-for="(line, index) in form.lines" :key="line.localKey">
                    <td class="p-2">{{ line.line_no }}</td>
                    <td class="p-2">
                      <select
                        v-model="line.material_id"
                        class="h-9 w-44 rounded border bg-white px-2"
                        :disabled="readOnly"
                        required
                        @change="materialChanged(line)"
                      >
                        <option value="">{{ t('common.select') }}</option>
                        <option
                          v-for="material in materialChoices"
                          :key="material.id"
                          :value="material.id"
                        >
                          {{ material.code }} — {{ material.name }}
                        </option>
                      </select>
                    </td>
                    <td class="p-2">
                      <select
                        v-model="line.destination_site_id"
                        class="h-9 w-40 rounded border bg-white px-2"
                        :disabled="readOnly"
                        required
                      >
                        <option value="">{{ t('common.select') }}</option>
                        <option v-for="site in siteChoices" :key="site.id" :value="site.id">
                          {{ site.name }}
                        </option>
                      </select>
                    </td>
                    <td class="p-2">
                      <input
                        v-model="line.ordered_qty"
                        type="number"
                        min="0"
                        step="any"
                        class="h-9 w-28 rounded border px-2"
                        :disabled="readOnly"
                        required
                      />
                    </td>
                    <td class="p-2">
                      <select
                        v-model="line.purchase_uom_id"
                        class="h-9 w-28 rounded border bg-white px-2"
                        :disabled="readOnly"
                        required
                        @change="purchaseUomChanged(line)"
                      >
                        <option value="">{{ t('common.select') }}</option>
                        <option v-for="uom in uomChoices" :key="uom.id" :value="uom.id">
                          {{ uom.code }}
                        </option>
                      </select>
                    </td>
                    <td class="p-2">
                      <input
                        v-model="line.base_qty_per_purchase_uom"
                        type="number"
                        min="0"
                        step="any"
                        class="h-9 w-24 rounded border bg-gray-50 px-2"
                        readonly
                        required
                      />
                    </td>
                    <td class="p-2">
                      <input
                        v-model="line.scheduled_delivery_date"
                        type="date"
                        class="h-9 w-36 rounded border px-2"
                        :disabled="readOnly"
                        required
                      />
                    </td>
                    <td class="p-2">
                      <input
                        v-model="line.unit_price"
                        type="number"
                        min="0"
                        :step="form.currency_code.toUpperCase() === 'JPY' ? '1' : 'any'"
                        class="h-9 w-24 rounded border px-2"
                        :disabled="readOnly"
                        @blur="normalizeUnitPrice(line)"
                      />
                    </td>
                    <td class="p-2 text-xs">
                      <span v-if="line.id"
                        >{{ line.received_qty || '0' }} /
                        {{ line.open_qty || line.ordered_qty }}</span
                      >
                    </td>
                    <td class="p-2">
                      <button
                        v-if="!readOnly"
                        type="button"
                        class="text-xs text-red-600"
                        @click="removeLine(index)"
                      >
                        {{ t('common.delete') }}
                      </button>
                    </td>
                  </tr>
                </tbody>
              </table>
            </section>
          </div>
          <footer class="flex flex-wrap justify-end gap-2 border-t p-4">
            <button
              v-if="isAdmin && form.id && form.status === 'draft'"
              type="button"
              class="rounded border border-blue-600 px-3 py-2 text-blue-700"
              :disabled="saving"
              @click="transition('submit')"
            >
              {{ t('purchaseOrders.actions.submit') }}
            </button>
            <button
              v-if="isAdmin && form.id && form.status === 'submitted'"
              type="button"
              class="rounded border border-green-600 px-3 py-2 text-green-700"
              :disabled="saving"
              @click="transition('confirm')"
            >
              {{ t('purchaseOrders.actions.confirm') }}
            </button>
            <button
              v-if="canReceive"
              type="button"
              class="rounded bg-green-600 px-3 py-2 text-white"
              :disabled="saving"
              @click="openReceipt"
            >
              {{ t('purchaseOrders.actions.receive') }}
            </button>
            <button
              v-if="canCancel"
              type="button"
              class="rounded border border-red-600 px-3 py-2 text-red-700"
              :disabled="saving"
              @click="transition('cancel')"
            >
              {{ t('purchaseOrders.actions.cancel') }}
            </button>
            <button
              v-if="!readOnly"
              class="rounded bg-blue-600 px-3 py-2 text-white"
              :disabled="saving"
            >
              {{ t('common.save') }}
            </button>
          </footer>
        </form>
      </div>

      <div
        v-if="showReceipt"
        class="fixed inset-0 z-[60] flex items-center justify-center bg-black/50 p-4"
        @click.self="showReceipt = false"
      >
        <form
          class="max-h-[90vh] w-full max-w-2xl overflow-y-auto rounded-xl bg-white shadow-xl"
          @submit.prevent="postReceipt"
        >
          <header class="flex justify-between border-b p-4">
            <div>
              <h2 class="font-semibold">{{ t('purchaseOrders.receipt.title') }}</h2>
              <p class="text-sm text-gray-500">{{ form.order_no }}</p>
            </div>
            <button type="button" class="rounded border px-3 py-1" @click="showReceipt = false">
              {{ t('common.close') }}
            </button>
          </header>
          <div class="space-y-4 p-4">
            <label class="block text-sm"
              >{{ t('purchaseOrders.receipt.destination')
              }}<select
                v-model="receiptForm.destination_site_id"
                class="mt-1 h-10 w-full rounded border bg-white px-3"
                required
              >
                <option v-for="siteId in receiptDestinations" :key="siteId" :value="siteId">
                  {{ siteName(siteId) }}
                </option>
              </select></label
            ><label class="block text-sm"
              >{{ t('purchaseOrders.receipt.time')
              }}<input
                v-model="receiptForm.movement_at"
                type="datetime-local"
                class="mt-1 h-10 w-full rounded border px-3"
                required
            /></label>
            <div class="space-y-2">
              <article
                v-for="line in receiptLines"
                :key="line.id || line.localKey"
                class="grid grid-cols-[1fr_9rem] items-end gap-3 rounded border p-3"
              >
                <div>
                  <p class="font-medium">{{ line.material_name }}</p>
                  <p class="text-xs text-gray-500">
                    {{ t('purchaseOrders.receipt.open') }}: {{ line.open_qty }}
                    {{ line.purchase_uom_code }}
                  </p>
                </div>
                <label class="text-sm"
                  >{{ t('purchaseOrders.receipt.qty')
                  }}<input
                    v-model="receiptForm.quantities[line.id || line.localKey]"
                    type="number"
                    min="0"
                    :max="line.open_qty"
                    step="any"
                    class="mt-1 h-9 w-full rounded border px-2"
                /></label>
              </article>
            </div>
          </div>
          <footer class="flex justify-end gap-2 border-t p-4">
            <button type="button" class="rounded border px-3 py-2" @click="showReceipt = false">
              {{ t('common.cancel') }}</button
            ><button
              class="rounded bg-green-600 px-3 py-2 text-white disabled:opacity-50"
              :disabled="saving"
            >
              {{ t('purchaseOrders.actions.postReceipt') }}
            </button>
          </footer>
        </form>
      </div>
    </main>
  </component>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { toast } from 'vue3-toastify'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import { formatDateOnly } from '@/lib/dateOnly'
import { formatJstDate, jstNowDateTimeInput, parseJstDateTimeInputToIso } from '@/lib/jstDateTime'
import { createRequestKey } from '@/lib/requestKey'
import { formatRpcErrorMessage } from '@/lib/rpcErrors'
import { supabase } from '@/lib/supabase'
import {
  getCurrentTenantContext,
  getCurrentTenantMembership,
} from '@/modules/tenant/services/tenantContext'

withDefaults(defineProps<{ embedded?: boolean }>(), {
  embedded: false,
})

type OrderRow = {
  id: string
  order_no: string
  supplier_site_id: string
  supplier_name: string
  status: string
  currency_code: string
  ordered_on: string
  next_delivery_date: string | null
  line_count: number
  total_amount: string
  row_version: number
  closed_at: string | null
}
type OrderLine = {
  localKey: string
  id: string | null
  row_version: number | null
  line_no: number
  material_id: string
  material_name?: string
  destination_site_id: string
  ordered_qty: string
  cancelled_qty?: string
  purchase_uom_id: string
  purchase_uom_code?: string
  base_uom_id: string
  base_qty_per_purchase_uom: string
  scheduled_delivery_date: string
  unit_price: string
  received_qty?: string
  open_qty?: string
  note: string
}
type OrderLineResponse = {
  id: string
  row_version: number
  line_no: number
  material_id: string
  material_name?: string
  destination_site_id: string
  ordered_qty: string | number
  cancelled_qty?: string | number
  purchase_uom_id: string
  purchase_uom_code?: string
  base_uom_id: string
  base_qty_per_purchase_uom: string | number
  scheduled_delivery_date: string
  unit_price: string | number | null
  received_qty?: string | number
  open_qty?: string | number
  note?: string | null
}
type Choice = { id: string; name: string }
type MaterialChoice = { id: string; code: string; name: string; base_uom_id: string }
type UomChoice = {
  id: string
  code: string
  dimension: string
  base_code: string | null
  base_factor: string | number
}
const statuses = ['draft', 'submitted', 'confirmed', 'partially_received', 'received', 'cancelled']
const { t, locale } = useI18n()
const route = useRoute()
const router = useRouter()
const loading = ref(false)
const saving = ref(false)
const errorMessage = ref('')
const rows = ref<OrderRow[]>([])
const siteChoices = ref<Choice[]>([])
const supplierChoices = ref<Choice[]>([])
const materialChoices = ref<MaterialChoice[]>([])
const uomChoices = ref<UomChoice[]>([])
const showEditor = ref(false)
const showReceipt = ref(false)
const isAdmin = ref(false)
const expediteRequired = ref(false)
const planningDefaultsMissing = ref(false)
const orderSaveRequestKey = ref('')
const orderSaveFingerprint = ref('')
const transitionRequestKey = ref('')
const transitionFingerprint = ref('')
const receiptRequestKey = ref('')
const receiptFingerprint = ref('')
const filters = reactive({ status: '', supplierSiteId: '' })
const form = reactive({
  id: '',
  row_version: 0,
  order_no: '',
  supplier_site_id: '',
  status: '',
  currency_code: 'JPY',
  ordered_on: formatJstDate(new Date()),
  note: '',
  lines: [] as OrderLine[],
})
const receiptForm = reactive({
  destination_site_id: '',
  movement_at: jstNowDateTimeInput(),
  quantities: {} as Record<string, string>,
})
const readOnly = computed(() => Boolean(form.id && form.status !== 'draft'))
const editorTitle = computed(() =>
  form.id ? t('purchaseOrders.editTitle') : t('purchaseOrders.newTitle'),
)
const canReceive = computed(
  () =>
    isAdmin.value &&
    ['confirmed', 'partially_received'].includes(form.status) &&
    form.lines.some((line) => Number(line.open_qty ?? 0) > 0),
)
const canCancel = computed(() =>
  Boolean(
    isAdmin.value &&
      form.id &&
      ['draft', 'submitted', 'confirmed', 'partially_received'].includes(form.status),
  ),
)
const receiptDestinations = computed(() => [
  ...new Set(
    form.lines
      .filter((line) => Number(line.open_qty ?? 0) > 0)
      .map((line) => line.destination_site_id),
  ),
])
const receiptLines = computed(() =>
  form.lines.filter(
    (line) =>
      line.destination_site_id === receiptForm.destination_site_id &&
      Number(line.open_qty ?? 0) > 0,
  ),
)

function blankLine(): OrderLine {
  return {
    localKey: createRequestKey(),
    id: null,
    row_version: null,
    line_no: form.lines.length + 1,
    material_id: '',
    destination_site_id: '',
    ordered_qty: '',
    purchase_uom_id: '',
    base_uom_id: '',
    base_qty_per_purchase_uom: '1',
    scheduled_delivery_date: formatJstDate(new Date()),
    unit_price: '',
    note: '',
  }
}
function resetForm() {
  Object.assign(form, {
    id: '',
    row_version: 0,
    order_no: '',
    supplier_site_id: '',
    status: 'draft',
    currency_code: 'JPY',
    ordered_on: formatJstDate(new Date()),
    note: '',
    lines: [],
  })
  expediteRequired.value = false
  planningDefaultsMissing.value = false
  orderSaveRequestKey.value = ''
  orderSaveFingerprint.value = ''
  transitionRequestKey.value = ''
  transitionFingerprint.value = ''
  form.lines.push(blankLine())
}
function addLine() {
  form.lines.push(blankLine())
  renumber()
}
function removeLine(index: number) {
  form.lines.splice(index, 1)
  if (!form.lines.length) form.lines.push(blankLine())
  renumber()
}
function renumber() {
  form.lines.forEach((line, index) => {
    line.line_no = index + 1
  })
}
function materialChanged(line: OrderLine) {
  const material = materialChoices.value.find((item) => item.id === line.material_id)
  if (material) {
    line.base_uom_id = material.base_uom_id
    if (!line.purchase_uom_id) line.purchase_uom_id = material.base_uom_id
    purchaseUomChanged(line)
  }
}
function purchaseUomChanged(line: OrderLine) {
  const purchaseUom = uomChoices.value.find((uom) => uom.id === line.purchase_uom_id)
  const baseUom = uomChoices.value.find((uom) => uom.id === line.base_uom_id)
  if (!purchaseUom || !baseUom) {
    line.base_qty_per_purchase_uom = ''
    return
  }
  const purchaseBaseCode = (purchaseUom.base_code || purchaseUom.code).toLowerCase()
  const materialBaseCode = (baseUom.base_code || baseUom.code).toLowerCase()
  const factor = Number(purchaseUom.base_factor) / Number(baseUom.base_factor)
  line.base_qty_per_purchase_uom =
    purchaseUom.dimension === baseUom.dimension &&
    purchaseBaseCode === materialBaseCode &&
    Number.isFinite(factor) &&
    factor > 0
      ? factor.toFixed(12).replace(/\.?0+$/, '')
      : ''
}
function normalizeUnitPrice(line: OrderLine) {
  if (form.currency_code.toUpperCase() !== 'JPY' || !line.unit_price) return
  line.unit_price = line.unit_price.split('.')[0] || '0'
}
function siteName(id: string) {
  return siteChoices.value.find((site) => site.id === id)?.name ?? '—'
}
function statusLabel(value: string) {
  return t(`purchaseOrders.status.${value}` as never)
}
function statusClass(value: string) {
  return value === 'cancelled'
    ? 'bg-red-100 text-red-700'
    : value === 'received'
      ? 'bg-green-100 text-green-700'
      : value === 'confirmed' || value === 'partially_received'
        ? 'bg-blue-100 text-blue-700'
        : 'bg-gray-100 text-gray-700'
}
function money(value: string, currency: string) {
  if ((currency || 'JPY').toUpperCase() === 'JPY') {
    const integerText = String(value || '0').trim().split('.')[0] || '0'
    try {
      return new Intl.NumberFormat(locale.value, {
        style: 'currency',
        currency: 'JPY',
        maximumFractionDigits: 0,
      }).format(BigInt(integerText))
    } catch {
      return `${integerText} JPY`
    }
  }
  return new Intl.NumberFormat(locale.value, {
    style: 'currency',
    currency: currency || 'JPY',
    maximumFractionDigits: currency === 'JPY' ? 0 : 2,
  }).format(Number(value || 0))
}

async function loadPermissions() {
  const context = await getCurrentTenantContext()
  const role = String(context.appRole ?? '').toLowerCase()
  const membership = await getCurrentTenantMembership()
  isAdmin.value = Boolean(
    context.isSystemAdmin ||
      context.isAppAdmin ||
      role === 'admin' ||
      role === 'owner' ||
      role === 'tenant_admin' ||
      membership.isTenantAdmin,
  )
}

async function loadChoices() {
  const [{ data: sites }, { data: defs }, { data: materials }, { data: uoms }] = await Promise.all([
    supabase.from('mst_sites').select('id,name,site_type_id').eq('active', true).order('name'),
    supabase
      .from('registry_def')
      .select('def_id,def_key,spec')
      .eq('kind', 'site_type')
      .eq('is_active', true),
    supabase
      .schema('mes')
      .from('mst_material')
      .select('id,material_code,material_name,base_uom_id')
      .eq('status', 'active')
      .order('material_name'),
    supabase
      .from('mst_uom')
      .select('id,code,dimension,base_code,base_factor')
      .order('code'),
  ])
  const inventoryTypes = new Set(
    (defs ?? [])
      .filter((row) => (row.spec as Record<string, unknown> | null)?.inventory_count_flg !== false)
      .map((row) => row.def_id),
  )
  siteChoices.value = (sites ?? [])
    .filter((row) => inventoryTypes.has(row.site_type_id))
    .map((row) => ({ id: row.id, name: row.name }))
  const supplierTypes = new Set(
    (defs ?? []).filter((row) => row.def_key === 'supplier').map((row) => row.def_id),
  )
  supplierChoices.value = (sites ?? [])
    .filter((row) => supplierTypes.has(row.site_type_id))
    .map((row) => ({ id: row.id, name: row.name }))
  materialChoices.value = (materials ?? [])
    .filter((row) => row.base_uom_id)
    .map((row) => ({
      id: row.id,
      code: row.material_code,
      name: row.material_name,
      base_uom_id: row.base_uom_id,
    }))
  uomChoices.value = (uoms ?? []).map((row) => ({
    id: row.id,
    code: row.code,
    dimension: row.dimension,
    base_code: row.base_code,
    base_factor: row.base_factor,
  }))
}
async function loadOrders() {
  loading.value = true
  errorMessage.value = ''
  try {
    const { data, error } = await supabase.rpc('purchase_order_list_get', {
      p_filter: {
        status: filters.status || null,
        supplier_site_id: filters.supplierSiteId || null,
      },
    })
    if (error) throw error
    rows.value = (data?.rows ?? []) as OrderRow[]
  } catch (error) {
    console.error(error)
    errorMessage.value = formatRpcErrorMessage(error, { fallbackKey: 'purchaseOrders.loadFailed' })
  } finally {
    loading.value = false
  }
}

function openCreate(prefill?: Record<string, string>) {
  resetForm()
  if (prefill) {
    expediteRequired.value = prefill.expedite_required === '1'
    planningDefaultsMissing.value = prefill.planning_defaults_missing === '1'
    form.supplier_site_id = prefill.supplier_site_id ?? ''
    form.currency_code = prefill.currency_code ?? 'JPY'
    form.lines[0].material_id = prefill.material_id ?? ''
    form.lines[0].destination_site_id = prefill.site_id ?? ''
    form.lines[0].ordered_qty = prefill.qty ?? ''
    form.lines[0].purchase_uom_id = prefill.purchase_uom_id ?? ''
    form.lines[0].base_uom_id = prefill.base_uom_id ?? ''
    form.lines[0].base_qty_per_purchase_uom = prefill.factor ?? '1'
    form.lines[0].scheduled_delivery_date = prefill.delivery_date ?? form.ordered_on
    form.lines[0].unit_price = prefill.unit_price ?? ''
  }
  showEditor.value = true
}
async function openDetail(id: string) {
  saving.value = true
  try {
    const { data, error } = await supabase.rpc('purchase_order_detail_get', { p_order_id: id })
    if (error) throw error
    const order = data.order
    const responseLines = (data.lines ?? []) as OrderLineResponse[]
    Object.assign(form, {
      id: order.id,
      row_version: order.row_version,
      order_no: order.order_no,
      supplier_site_id: order.supplier_site_id,
      status: order.status,
      currency_code: order.currency_code,
      ordered_on: order.ordered_on,
      note: order.note ?? '',
      lines: responseLines.map((line) => ({
        ...line,
        localKey: line.id,
        id: line.id,
        row_version: line.row_version,
        ordered_qty: String(line.ordered_qty),
        cancelled_qty: line.cancelled_qty == null ? undefined : String(line.cancelled_qty),
        base_qty_per_purchase_uom: String(line.base_qty_per_purchase_uom),
        unit_price: line.unit_price == null ? '' : String(line.unit_price),
        received_qty: String(line.received_qty ?? 0),
        open_qty: String(line.open_qty ?? 0),
        note: line.note ?? '',
      })),
    })
    if (form.status === 'draft') form.lines.forEach(purchaseUomChanged)
    expediteRequired.value = false
    planningDefaultsMissing.value = false
    orderSaveRequestKey.value = ''
    orderSaveFingerprint.value = ''
    transitionRequestKey.value = ''
    transitionFingerprint.value = ''
    showEditor.value = true
  } catch (error) {
    toast.error(formatRpcErrorMessage(error, { fallbackKey: 'purchaseOrders.loadFailed' }))
  } finally {
    saving.value = false
  }
}
function closeEditor() {
  showEditor.value = false
  if (route.params.orderId || route.query.orderId) {
    const query = { ...route.query }
    delete query.orderId
    void router.replace({ path: '/rawMaterialInventory', query: { ...query, tab: 'orders' } })
  }
}

async function saveOrder() {
  saving.value = true
  try {
    const commandDoc = {
      expected_row_version: form.id ? form.row_version : null,
      order_no: form.order_no || null,
      supplier_site_id: form.supplier_site_id,
      currency_code: form.currency_code.toUpperCase(),
      ordered_on: form.ordered_on,
      note: form.note || null,
      lines: form.lines.map((line) => ({
        id: line.id,
        expected_row_version: line.row_version,
        line_no: line.line_no,
        material_id: line.material_id,
        destination_site_id: line.destination_site_id,
        ordered_qty: line.ordered_qty,
        purchase_uom_id: line.purchase_uom_id,
        base_uom_id: line.base_uom_id,
        base_qty_per_purchase_uom: line.base_qty_per_purchase_uom,
        scheduled_delivery_date: line.scheduled_delivery_date,
        unit_price: line.unit_price || null,
        note: line.note || null,
      })),
    }
    const fingerprint = JSON.stringify(commandDoc)
    if (!orderSaveRequestKey.value || orderSaveFingerprint.value !== fingerprint) {
      orderSaveRequestKey.value = createRequestKey()
      orderSaveFingerprint.value = fingerprint
    }
    const { data, error } = await supabase.rpc('purchase_order_save_command', {
      p_order_id: form.id || null,
      p_doc: {
        ...commandDoc,
        request_key: orderSaveRequestKey.value,
      },
    })
    if (error) throw error
    orderSaveRequestKey.value = ''
    orderSaveFingerprint.value = ''
    toast.success(t('common.saved'))
    await openDetail(data.order.id)
    await loadOrders()
  } catch (error) {
    toast.error(formatRpcErrorMessage(error, { fallbackKey: 'purchaseOrders.saveFailed' }))
  } finally {
    saving.value = false
  }
}
async function transition(action: 'submit' | 'confirm' | 'cancel') {
  if (!form.id || !isAdmin.value) return
  const reason = action === 'cancel' ? window.prompt(t('purchaseOrders.cancelReason'))?.trim() : ''
  if (action === 'cancel' && !reason) return
  if (!window.confirm(t(`purchaseOrders.confirm.${action}` as never))) return
  saving.value = true
  try {
    const commandDoc = {
      expected_row_version: form.row_version,
      transition: action,
      reason: reason || null,
    }
    const fingerprint = JSON.stringify(commandDoc)
    if (!transitionRequestKey.value || transitionFingerprint.value !== fingerprint) {
      transitionRequestKey.value = createRequestKey()
      transitionFingerprint.value = fingerprint
    }
    const { error } = await supabase.rpc('purchase_order_transition_command', {
      p_order_id: form.id,
      p_doc: {
        ...commandDoc,
        request_key: transitionRequestKey.value,
      },
    })
    if (error) throw error
    transitionRequestKey.value = ''
    transitionFingerprint.value = ''
    toast.success(t('purchaseOrders.transitioned'))
    await openDetail(form.id)
    await loadOrders()
  } catch (error) {
    toast.error(formatRpcErrorMessage(error, { fallbackKey: 'purchaseOrders.transitionFailed' }))
  } finally {
    saving.value = false
  }
}
function openReceipt() {
  if (!isAdmin.value) return
  receiptForm.destination_site_id = receiptDestinations.value[0] ?? ''
  receiptForm.movement_at = jstNowDateTimeInput()
  receiptForm.quantities = {}
  receiptRequestKey.value = ''
  receiptFingerprint.value = ''
  for (const line of form.lines) {
    if (line.id) receiptForm.quantities[line.id] = String(line.open_qty ?? '')
  }
  showReceipt.value = true
}
async function postReceipt() {
  if (!isAdmin.value) return
  const lines = receiptLines.value
    .filter((line) => line.id && Number(receiptForm.quantities[line.id]) > 0)
    .map((line) => ({
      order_line_id: line.id,
      expected_row_version: line.row_version,
      qty: receiptForm.quantities[line.id!],
    }))
  if (!lines.length) {
    toast.error(t('purchaseOrders.receipt.quantityRequired'))
    return
  }
  const movementAtIso = parseJstDateTimeInputToIso(receiptForm.movement_at)
  if (!movementAtIso) {
    toast.error(t('purchaseOrders.receipt.invalidTime'))
    return
  }
  if (!window.confirm(t('purchaseOrders.confirm.receipt'))) return
  saving.value = true
  try {
    const commandDoc = {
      expected_row_version: form.row_version,
      destination_site_id: receiptForm.destination_site_id,
      movement_at: movementAtIso,
      lines,
    }
    const fingerprint = JSON.stringify(commandDoc)
    if (!receiptRequestKey.value || receiptFingerprint.value !== fingerprint) {
      receiptRequestKey.value = createRequestKey()
      receiptFingerprint.value = fingerprint
    }
    const { error } = await supabase.rpc('purchase_order_receipt_post', {
      p_order_id: form.id,
      p_doc: {
        ...commandDoc,
        request_key: receiptRequestKey.value,
      },
    })
    if (error) throw error
    receiptRequestKey.value = ''
    receiptFingerprint.value = ''
    toast.success(t('purchaseOrders.receipt.posted'))
    showReceipt.value = false
    await openDetail(form.id)
    await loadOrders()
  } catch (error) {
    toast.error(formatRpcErrorMessage(error, { fallbackKey: 'purchaseOrders.receipt.failed' }))
  } finally {
    saving.value = false
  }
}

watch(
  () => [filters.status, filters.supplierSiteId],
  () => {
    void loadOrders()
  },
)
onMounted(async () => {
  await loadPermissions()
  await loadChoices()
  await loadOrders()
  if (route.query.create === '1')
    openCreate(
      Object.fromEntries(
        Object.entries(route.query).map(([key, value]) => [key, String(value ?? '')]),
      ),
    )
  else if (typeof route.params.orderId === 'string') await openDetail(route.params.orderId)
  else if (typeof route.query.orderId === 'string') await openDetail(route.query.orderId)
})
</script>
