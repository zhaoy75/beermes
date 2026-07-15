<template>
  <component :is="embedded ? 'div' : AdminLayout">
    <PageBreadcrumb v-if="!embedded" :pageTitle="t('materialPlanning.title')" />
    <main class="min-h-screen space-y-4 bg-white p-4 text-gray-900">
      <header class="flex flex-col gap-3 lg:flex-row lg:items-center lg:justify-between">
        <div>
          <h1 class="text-xl font-semibold">{{ t('materialPlanning.title') }}</h1>
          <p class="text-sm text-gray-500">{{ t('materialPlanning.subtitle') }}</p>
        </div>
        <div class="flex gap-2">
          <RouterLink
            to="/purchase-orders"
            class="rounded border border-gray-300 px-3 py-2 text-sm hover:bg-gray-50"
          >
            {{ t('materialPlanning.purchaseOrders') }}
          </RouterLink>
          <button
            class="rounded bg-blue-600 px-3 py-2 text-sm text-white hover:bg-blue-700 disabled:opacity-50"
            :disabled="loading"
            @click="loadProjection"
          >
            {{ t('common.refresh') }}
          </button>
        </div>
      </header>

      <section class="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <article
          v-for="card in summaryCards"
          :key="card.label"
          class="rounded-xl border border-gray-200 p-4 shadow-sm"
        >
          <p class="text-xs uppercase text-gray-500">{{ card.label }}</p>
          <p class="mt-1 text-2xl font-semibold" :class="card.className">{{ card.value }}</p>
        </article>
      </section>

      <section
        v-if="payload && !payload.projection_complete"
        class="rounded-lg border border-amber-300 bg-amber-50 p-3 text-sm text-amber-900"
        role="alert"
      >
        <strong>{{ t('materialPlanning.dataIssueTitle') }}</strong>
        {{
          t('materialPlanning.dataIssueMessage', { count: payload.unresolved_demand.total_count })
        }}
      </section>

      <section class="rounded-xl border border-gray-200 p-4 shadow-sm">
        <form class="grid gap-3 md:grid-cols-2 xl:grid-cols-5" @submit.prevent="loadProjection">
          <label class="text-sm text-gray-600">
            {{ t('materialPlanning.filters.asOf') }}
            <input
              v-model="filters.asOfDate"
              type="date"
              readonly
              class="mt-1 h-10 w-full rounded border border-gray-300 bg-gray-50 px-3"
            />
          </label>
          <label class="text-sm text-gray-600">
            {{ t('materialPlanning.filters.horizon') }}
            <input
              v-model="filters.horizonEndDate"
              type="date"
              class="mt-1 h-10 w-full rounded border border-gray-300 px-3"
            />
          </label>
          <label class="text-sm text-gray-600">
            {{ t('materialPlanning.filters.site') }}
            <select
              v-model="filters.siteId"
              class="mt-1 h-10 w-full rounded border border-gray-300 bg-white px-3"
            >
              <option value="">{{ t('common.all') }}</option>
              <option v-for="site in siteChoices" :key="site.id" :value="site.id">
                {{ site.name }}
              </option>
            </select>
          </label>
          <label class="flex items-end gap-2 pb-2 text-sm text-gray-700">
            <input v-model="filters.includeForecast" type="checkbox" />
            {{ t('materialPlanning.filters.includeForecast') }}
          </label>
          <label class="flex items-end gap-2 pb-2 text-sm text-gray-700">
            <input v-model="filters.shortageOnly" type="checkbox" />
            {{ t('materialPlanning.filters.shortageOnly') }}
          </label>
        </form>
      </section>

      <section class="overflow-hidden rounded-xl border border-gray-200 shadow-sm">
        <div
          v-if="errorMessage"
          class="border-b border-red-200 bg-red-50 p-3 text-sm text-red-700"
          role="alert"
        >
          {{ errorMessage }}
        </div>
        <div class="hidden overflow-x-auto md:block">
          <table class="min-w-full text-sm">
            <thead class="bg-gray-100 font-semibold text-gray-700">
              <tr>
                <th class="px-3 py-3 text-left">{{ t('materialPlanning.table.material') }}</th>
                <th class="px-3 py-3 text-left">{{ t('materialPlanning.table.site') }}</th>
                <th class="px-3 py-3 text-right">{{ t('materialPlanning.table.real') }}</th>
                <th class="px-3 py-3 text-right">{{ t('materialPlanning.table.committed') }}</th>
                <th class="px-3 py-3 text-right">{{ t('materialPlanning.table.forecast') }}</th>
                <th class="px-3 py-3 text-right">{{ t('materialPlanning.table.incoming') }}</th>
                <th class="px-3 py-3 text-right">{{ t('materialPlanning.table.minimum') }}</th>
                <th class="px-3 py-3 text-left">{{ t('materialPlanning.table.shortageDate') }}</th>
                <th class="px-3 py-3 text-right">{{ t('materialPlanning.table.suggestion') }}</th>
                <th class="px-3 py-3 text-left">{{ t('common.actions') }}</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-100">
              <tr
                v-for="row in rows"
                :key="`${row.material_id}:${row.site_id}`"
                class="hover:bg-gray-50"
              >
                <td class="px-3 py-3">
                  <div class="font-medium">{{ row.material_name }}</div>
                  <div class="font-mono text-xs text-gray-500">{{ row.material_code }}</div>
                  <span
                    class="mt-1 inline-flex rounded-full px-2 py-0.5 text-xs font-medium"
                    :class="severityClass(row.severity)"
                    >{{ severityLabel(row.severity) }}</span
                  >
                </td>
                <td class="px-3 py-3">{{ row.site_name }}</td>
                <td class="px-3 py-3 text-right tabular-nums">
                  {{ qty(row.on_hand_qty, row.base_uom_code) }}
                </td>
                <td class="px-3 py-3 text-right tabular-nums">
                  {{ qty(row.committed_demand_qty, row.base_uom_code) }}
                </td>
                <td class="px-3 py-3 text-right tabular-nums">
                  {{ qty(row.forecast_demand_qty, row.base_uom_code) }}
                </td>
                <td class="px-3 py-3 text-right tabular-nums">
                  {{ qty(row.confirmed_incoming_qty, row.base_uom_code) }}
                </td>
                <td class="px-3 py-3 text-right tabular-nums">
                  {{ qty(row.minimum_projected_qty, row.base_uom_code) }}
                </td>
                <td class="px-3 py-3">{{ formatDateOnly(row.first_shortage_date, locale) }}</td>
                <td class="px-3 py-3 text-right font-medium tabular-nums">
                  {{ qty(row.suggested_order_qty, row.base_uom_code) }}
                </td>
                <td class="px-3 py-3">
                  <div class="flex flex-wrap gap-2">
                    <button
                      class="rounded border px-2 py-1 text-xs hover:bg-gray-100"
                      @click="openTimeline(row)"
                    >
                      {{ t('materialPlanning.actions.timeline') }}
                    </button>
                    <button
                      class="rounded border px-2 py-1 text-xs hover:bg-gray-100"
                      @click="openPolicy(row)"
                    >
                      {{ t('materialPlanning.actions.policy') }}
                    </button>
                    <button
                      class="rounded bg-blue-600 px-2 py-1 text-xs text-white hover:bg-blue-700 disabled:opacity-40"
                      :disabled="!canCreateOrder(row)"
                      @click="createDraft(row)"
                    >
                      {{ t('materialPlanning.actions.createOrder') }}
                    </button>
                  </div>
                </td>
              </tr>
              <tr v-if="!loading && rows.length === 0">
                <td colspan="10" class="px-4 py-10 text-center text-gray-500">
                  {{ t('common.noData') }}
                </td>
              </tr>
              <tr v-if="loading">
                <td colspan="10" class="px-4 py-10 text-center text-gray-500">
                  {{ t('common.loading') }}
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <div class="grid gap-3 p-3 md:hidden">
          <article
            v-for="row in rows"
            :key="`mobile:${row.material_id}:${row.site_id}`"
            class="rounded-lg border p-3"
          >
            <div class="flex items-start justify-between gap-2">
              <div>
                <h2 class="font-semibold">{{ row.material_name }}</h2>
                <p class="text-xs text-gray-500">{{ row.site_name }}</p>
              </div>
              <span class="rounded-full px-2 py-1 text-xs" :class="severityClass(row.severity)">{{
                severityLabel(row.severity)
              }}</span>
            </div>
            <dl class="mt-3 grid grid-cols-2 gap-2 text-sm">
              <div>
                <dt class="text-gray-500">{{ t('materialPlanning.table.real') }}</dt>
                <dd>{{ qty(row.on_hand_qty, row.base_uom_code) }}</dd>
              </div>
              <div>
                <dt class="text-gray-500">{{ t('materialPlanning.table.minimum') }}</dt>
                <dd>{{ qty(row.minimum_projected_qty, row.base_uom_code) }}</dd>
              </div>
              <div>
                <dt class="text-gray-500">{{ t('materialPlanning.table.committed') }}</dt>
                <dd>{{ qty(row.committed_demand_qty, row.base_uom_code) }}</dd>
              </div>
              <div>
                <dt class="text-gray-500">{{ t('materialPlanning.table.suggestion') }}</dt>
                <dd>{{ qty(row.suggested_order_qty, row.base_uom_code) }}</dd>
              </div>
            </dl>
            <div class="mt-3 flex flex-wrap gap-2">
              <button class="rounded border px-2 py-1 text-xs" @click="openTimeline(row)">
                {{ t('materialPlanning.actions.timeline') }}
              </button>
              <button class="rounded border px-2 py-1 text-xs" @click="openPolicy(row)">
                {{ t('materialPlanning.actions.policy') }}
              </button>
              <button
                class="rounded bg-blue-600 px-2 py-1 text-xs text-white disabled:opacity-40"
                :disabled="!canCreateOrder(row)"
                @click="createDraft(row)"
              >
                {{ t('materialPlanning.actions.createOrder') }}
              </button>
            </div>
          </article>
        </div>
        <footer
          v-if="payload && payload.total > 0"
          class="flex items-center justify-between gap-3 border-t bg-gray-50 px-4 py-3 text-sm"
        >
          <span>{{ t('materialPlanning.pagination', { page, pages: totalPages, total: payload.total }) }}</span>
          <div class="flex gap-2">
            <button
              class="rounded border bg-white px-3 py-1 disabled:opacity-40"
              :disabled="loading || page <= 1"
              @click="changePage(page - 1)"
            >
              {{ t('common.previous') }}
            </button>
            <button
              class="rounded border bg-white px-3 py-1 disabled:opacity-40"
              :disabled="loading || page >= totalPages"
              @click="changePage(page + 1)"
            >
              {{ t('common.next') }}
            </button>
          </div>
        </footer>
      </section>

      <div
        v-if="timelineRow"
        class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4"
        @click.self="closeTimeline"
      >
        <section
          class="max-h-[90vh] w-full max-w-3xl overflow-y-auto rounded-xl bg-white shadow-xl"
          role="dialog"
          aria-modal="true"
        >
          <header class="flex items-center justify-between border-b p-4">
            <div>
              <h2 class="font-semibold">{{ timelineRow.material_name }}</h2>
              <p class="text-sm text-gray-500">{{ timelineRow.site_name }}</p>
            </div>
            <button class="rounded border px-3 py-1" @click="closeTimeline">
              {{ t('common.close') }}
            </button>
          </header>
          <div class="p-4">
            <p v-if="timelineLoading" class="py-8 text-center text-gray-500">
              {{ t('common.loading') }}
            </p>
            <ol v-else class="space-y-2">
              <li
                v-for="event in timelineEvents"
                :key="event.event_key"
                class="grid grid-cols-[7rem_1fr_auto_auto] gap-3 rounded border p-3 text-sm"
              >
                <span>{{ event.event_date }}</span
                ><span
                  ><strong>{{ event.reference_no }}</strong
                  ><br /><span class="text-xs text-gray-500">{{
                    eventLabel(event.event_type)
                  }}</span></span
                ><span class="tabular-nums">{{
                  signedQty(event.qty_delta, timelineRow.base_uom_code)
                }}</span
                ><span class="tabular-nums font-medium">{{
                  qty(event.running_qty, timelineRow.base_uom_code)
                }}</span>
              </li>
              <li v-if="timelineEvents.length === 0" class="py-8 text-center text-gray-500">
                {{ t('common.noData') }}
              </li>
            </ol>
          </div>
        </section>
      </div>

      <div
        v-if="policyRow"
        class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4"
        @click.self="closePolicy"
      >
        <form
          class="max-h-[90vh] w-full max-w-2xl overflow-y-auto rounded-xl bg-white shadow-xl"
          @submit.prevent="savePolicy"
        >
          <header class="flex items-center justify-between border-b p-4">
            <div>
              <h2 class="font-semibold">{{ t('materialPlanning.policy.title') }}</h2>
              <p class="text-sm text-gray-500">
                {{ policyRow.material_name }} · {{ policyRow.site_name }}
              </p>
            </div>
            <button type="button" class="rounded border px-3 py-1" @click="closePolicy">
              {{ t('common.close') }}
            </button>
          </header>
          <div class="grid gap-4 p-4 md:grid-cols-2">
            <label class="text-sm"
              >{{ t('materialPlanning.policy.safety')
              }}<input
                v-model="policyForm.safety_stock_qty"
                type="number"
                min="0"
                step="any"
                class="mt-1 h-10 w-full rounded border px-3"
                required
            /></label>
            <label class="text-sm"
              >{{ t('materialPlanning.policy.target')
              }}<input
                v-model="policyForm.target_stock_qty"
                type="number"
                min="0"
                step="any"
                class="mt-1 h-10 w-full rounded border px-3"
                required
            /></label>
            <label class="text-sm"
              >{{ t('materialPlanning.policy.reorder')
              }}<input
                v-model="policyForm.reorder_point_qty"
                type="number"
                min="0"
                step="any"
                class="mt-1 h-10 w-full rounded border px-3"
                required
            /></label>
            <label class="text-sm"
              >{{ t('materialPlanning.policy.lead')
              }}<input
                v-model="policyForm.lead_time_days"
                type="number"
                min="0"
                step="1"
                class="mt-1 h-10 w-full rounded border px-3"
                required
            /></label>
            <label class="text-sm"
              >{{ t('materialPlanning.policy.minimum')
              }}<input
                v-model="policyForm.minimum_order_qty"
                type="number"
                min="0"
                step="any"
                class="mt-1 h-10 w-full rounded border px-3"
            /></label>
            <label class="text-sm"
              >{{ t('materialPlanning.policy.multiple')
              }}<input
                v-model="policyForm.order_multiple_qty"
                type="number"
                min="0"
                step="any"
                class="mt-1 h-10 w-full rounded border px-3"
            /></label>
            <label class="text-sm"
              >{{ t('materialPlanning.policy.supplier')
              }}<select
                v-model="policyForm.preferred_supplier_site_id"
                class="mt-1 h-10 w-full rounded border bg-white px-3"
              >
                <option value="">{{ t('common.select') }}</option>
                <option v-for="site in supplierChoices" :key="site.id" :value="site.id">
                  {{ site.name }}
                </option>
              </select></label
            >
            <label class="text-sm"
              >{{ t('materialPlanning.policy.purchaseUom')
              }}<select
                v-model="policyForm.purchase_uom_id"
                class="mt-1 h-10 w-full rounded border bg-white px-3"
                @change="policyUomChanged"
              >
                <option value="">{{ t('common.select') }}</option>
                <option v-for="uom in uomChoices" :key="uom.id" :value="uom.id">
                  {{ uom.code }} — {{ uom.name }}
                </option>
              </select></label
            >
            <label class="text-sm"
              >{{ t('materialPlanning.policy.factor')
              }}<input
                v-model="policyForm.base_qty_per_purchase_uom"
                type="number"
                min="0"
                step="any"
                class="mt-1 h-10 w-full rounded border bg-gray-50 px-3"
                readonly
            /></label>
            <label class="text-sm"
              >{{ t('materialPlanning.policy.price')
              }}<input
                v-model="policyForm.default_unit_price"
                type="number"
                min="0"
                step="any"
                class="mt-1 h-10 w-full rounded border px-3"
            /></label>
            <label class="text-sm"
              >{{ t('materialPlanning.policy.currency')
              }}<input
                v-model.trim="policyForm.currency_code"
                maxlength="3"
                class="mt-1 h-10 w-full rounded border px-3 uppercase"
            /></label>
          </div>
          <footer class="flex justify-end gap-2 border-t p-4">
            <button type="button" class="rounded border px-3 py-2" @click="closePolicy">
              {{ t('common.cancel') }}</button
            ><button
              class="rounded bg-blue-600 px-3 py-2 text-white disabled:opacity-50"
              :disabled="policySaving"
            >
              {{ t('common.save') }}
            </button>
          </footer>
        </form>
      </div>
    </main>
  </component>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { RouterLink, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { toast } from 'vue3-toastify'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import { formatDateOnly } from '@/lib/dateOnly'
import { formatJstDate } from '@/lib/jstDateTime'
import { formatRpcErrorMessage } from '@/lib/rpcErrors'
import { supabase } from '@/lib/supabase'

withDefaults(defineProps<{ embedded?: boolean }>(), {
  embedded: false,
})

type ProjectionRow = {
  material_id: string
  material_code: string
  material_name: string
  material_type_id: string | null
  site_id: string
  site_name: string
  base_uom_id: string
  base_uom_code: string
  on_hand_qty: string
  committed_demand_qty: string
  forecast_demand_qty: string
  confirmed_incoming_qty: string
  minimum_projected_qty: string
  suggested_order_qty: string
  safety_stock_qty: string
  reorder_point_qty: string
  target_stock_qty: string
  minimum_order_qty?: string
  order_multiple_qty?: string
  first_shortage_date: string | null
  suggested_delivery_date: string | null
  order_by_date: string | null
  expedite_required: boolean
  severity: string
  policy_missing: boolean
  policy_id: string | null
  policy_site_id: string | null
  policy_scope: 'site' | 'tenant_default' | null
  policy_row_version: number | null
  lead_time_days: number
  preferred_supplier_site_id: string | null
  purchase_uom_id: string | null
  base_qty_per_purchase_uom: string | null
  suggested_order_purchase_qty: string | null
  default_unit_price: string | null
  currency_code: string | null
}
type ProjectionPayload = {
  projection_complete: boolean
  suggestions_enabled: boolean
  unresolved_demand: { total_count: number }
  summary: Record<string, number>
  page: number
  page_size: number
  total: number
  rows: ProjectionRow[]
}
type TimelineEvent = {
  event_key: string
  event_date: string
  event_type: string
  reference_no: string
  qty_delta: string
  running_qty: string
}
type Choice = { id: string; name: string }
type UomChoice = {
  id: string
  code: string
  name: string | null
  dimension: string
  base_code: string | null
  base_factor: string | number
}

const { t, locale } = useI18n()
const router = useRouter()
const loading = ref(false)
const errorMessage = ref('')
const payload = ref<ProjectionPayload | null>(null)
const siteChoices = ref<Choice[]>([])
const supplierChoices = ref<Choice[]>([])
const uomChoices = ref<UomChoice[]>([])
const timelineRow = ref<ProjectionRow | null>(null)
const timelineEvents = ref<TimelineEvent[]>([])
const timelineLoading = ref(false)
const policyRow = ref<ProjectionRow | null>(null)
const policySaving = ref(false)
const page = ref(1)
const PAGE_SIZE = 50

function addDays(dateOnly: string, days: number) {
  const [y, m, d] = dateOnly.split('-').map(Number)
  const date = new Date(Date.UTC(y, m - 1, d))
  date.setUTCDate(date.getUTCDate() + days)
  return date.toISOString().slice(0, 10)
}
const today = formatJstDate(new Date())
const filters = reactive({
  asOfDate: today,
  horizonEndDate: addDays(today, 90),
  siteId: '',
  includeForecast: true,
  shortageOnly: false,
})
const policyForm = reactive({
  safety_stock_qty: '0',
  reorder_point_qty: '0',
  target_stock_qty: '0',
  lead_time_days: '0',
  minimum_order_qty: '0',
  order_multiple_qty: '0',
  preferred_supplier_site_id: '',
  purchase_uom_id: '',
  base_qty_per_purchase_uom: '',
  default_unit_price: '',
  currency_code: '',
})
const rows = computed(() => payload.value?.rows ?? [])
const totalPages = computed(() => Math.max(1, Math.ceil((payload.value?.total ?? 0) / PAGE_SIZE)))
const summaryCards = computed(() => [
  {
    label: t('materialPlanning.summary.shortage'),
    value: payload.value?.summary.shortage_count ?? 0,
    className: 'text-red-600',
  },
  {
    label: t('materialPlanning.summary.belowSafety'),
    value: payload.value?.summary.below_safety_stock_count ?? 0,
    className: 'text-amber-600',
  },
  {
    label: t('materialPlanning.summary.suggestions'),
    value: payload.value?.summary.suggested_line_count ?? 0,
    className: 'text-blue-600',
  },
  {
    label: t('materialPlanning.summary.dataIssues'),
    value: payload.value?.summary.data_issue_count ?? 0,
    className: 'text-purple-600',
  },
])

function number(value: string | number | null | undefined) {
  const parsed = Number(value)
  return Number.isFinite(parsed) ? parsed : 0
}
function qty(value: string | null | undefined, uom: string) {
  return `${new Intl.NumberFormat(locale.value, { maximumFractionDigits: 6 }).format(number(value))} ${uom}`
}
function signedQty(value: string, uom: string) {
  const numeric = number(value)
  return `${numeric > 0 ? '+' : ''}${new Intl.NumberFormat(locale.value, { maximumFractionDigits: 6 }).format(numeric)} ${uom}`
}
function severityLabel(value: string) {
  return t(`materialPlanning.severity.${value}` as never)
}
function eventLabel(value: string) {
  return t(`materialPlanning.events.${value}` as never)
}
function severityClass(value: string) {
  return value === 'shortage'
    ? 'bg-red-100 text-red-700'
    : value === 'below_safety_stock'
      ? 'bg-amber-100 text-amber-800'
      : value === 'data_issue'
        ? 'bg-purple-100 text-purple-700'
        : 'bg-green-100 text-green-700'
}
function canCreateOrder(row: ProjectionRow) {
  return Boolean(
    payload.value?.suggestions_enabled &&
      number(row.suggested_order_qty) > 0 &&
      row.base_uom_id,
  )
}

function hasPurchaseUomDefaults(row: ProjectionRow) {
  return Boolean(
    row.purchase_uom_id &&
      number(row.base_qty_per_purchase_uom) > 0 &&
      number(row.suggested_order_purchase_qty) > 0,
  )
}

function hasIncompletePlanningDefaults(row: ProjectionRow) {
  return Boolean(
    !row.preferred_supplier_site_id || !row.currency_code || !hasPurchaseUomDefaults(row),
  )
}

async function loadChoices() {
  const [{ data: sites }, { data: uoms }, { data: siteTypeDefs }] = await Promise.all([
    supabase.from('mst_sites').select('id,name,site_type_id').eq('active', true).order('name'),
    supabase
      .from('mst_uom')
      .select('id,code,name,dimension,base_code,base_factor')
      .order('code'),
    supabase
      .from('registry_def')
      .select('def_id,def_key,spec')
      .eq('kind', 'site_type')
      .eq('is_active', true),
  ])
  const inventoryTypeIds = new Set(
    (siteTypeDefs ?? [])
      .filter((row) => (row.spec as Record<string, unknown> | null)?.inventory_count_flg !== false)
      .map((row) => row.def_id),
  )
  siteChoices.value = (sites ?? [])
    .filter((row) => inventoryTypeIds.has(row.site_type_id))
    .map((row) => ({ id: row.id, name: row.name }))
  const supplierIds = new Set(
    (siteTypeDefs ?? []).filter((row) => row.def_key === 'supplier').map((row) => row.def_id),
  )
  supplierChoices.value = (sites ?? [])
    .filter((row) => supplierIds.has(row.site_type_id))
    .map((row) => ({ id: row.id, name: row.name }))
  uomChoices.value = (uoms ?? []).map((row) => ({
    id: row.id,
    code: row.code,
    name: row.name,
    dimension: row.dimension,
    base_code: row.base_code,
    base_factor: row.base_factor,
  }))
}

async function loadProjection() {
  loading.value = true
  errorMessage.value = ''
  try {
    const { data, error } = await supabase.rpc('raw_material_supply_projection_get', {
      p_filter: {
        as_of_date: filters.asOfDate,
        horizon_end_date: filters.horizonEndDate,
        site_id: filters.siteId || null,
        include_forecast: filters.includeForecast,
        include_submitted_supply: false,
        shortage_only: filters.shortageOnly,
        page: page.value,
        page_size: PAGE_SIZE,
        sort: 'first_shortage_date',
      },
    })
    if (error) throw error
    payload.value = data as ProjectionPayload
  } catch (error) {
    console.error(error)
    errorMessage.value = formatRpcErrorMessage(error, {
      fallbackKey: 'materialPlanning.loadFailed',
    })
  } finally {
    loading.value = false
  }
}

async function changePage(nextPage: number) {
  const boundedPage = Math.min(Math.max(nextPage, 1), totalPages.value)
  if (boundedPage === page.value) return
  page.value = boundedPage
  await loadProjection()
}

async function openTimeline(row: ProjectionRow) {
  timelineRow.value = row
  timelineLoading.value = true
  timelineEvents.value = []
  try {
    const { data, error } = await supabase.rpc('raw_material_supply_timeline_get', {
      p_material_id: row.material_id,
      p_filter: {
        as_of_date: filters.asOfDate,
        horizon_end_date: filters.horizonEndDate,
        site_id: row.site_id,
        include_forecast: filters.includeForecast,
        include_submitted_supply: false,
      },
    })
    if (error) throw error
    timelineEvents.value = (data?.events ?? []) as TimelineEvent[]
  } catch (error) {
    toast.error(formatRpcErrorMessage(error, { fallbackKey: 'materialPlanning.loadFailed' }))
  } finally {
    timelineLoading.value = false
  }
}
function closeTimeline() {
  timelineRow.value = null
  timelineEvents.value = []
}

function openPolicy(row: ProjectionRow) {
  policyRow.value = row
  Object.assign(policyForm, {
    safety_stock_qty: row.safety_stock_qty ?? '0',
    reorder_point_qty: row.reorder_point_qty ?? '0',
    target_stock_qty: row.target_stock_qty ?? '0',
    lead_time_days: String(row.lead_time_days ?? 0),
    minimum_order_qty: row.minimum_order_qty ?? '0',
    order_multiple_qty: row.order_multiple_qty ?? '0',
    preferred_supplier_site_id: row.preferred_supplier_site_id ?? '',
    purchase_uom_id: row.purchase_uom_id ?? '',
    base_qty_per_purchase_uom: row.base_qty_per_purchase_uom ?? '',
    default_unit_price: row.default_unit_price ?? '',
    currency_code: row.currency_code ?? '',
  })
  policyUomChanged()
}
function policyUomChanged() {
  if (!policyRow.value || !policyForm.purchase_uom_id) {
    policyForm.base_qty_per_purchase_uom = ''
    return
  }
  const purchaseUom = uomChoices.value.find((uom) => uom.id === policyForm.purchase_uom_id)
  const baseUom = uomChoices.value.find((uom) => uom.id === policyRow.value?.base_uom_id)
  if (!purchaseUom || !baseUom) {
    policyForm.base_qty_per_purchase_uom = ''
    return
  }
  const purchaseBaseCode = (purchaseUom.base_code || purchaseUom.code).toLowerCase()
  const materialBaseCode = (baseUom.base_code || baseUom.code).toLowerCase()
  const factor = number(purchaseUom.base_factor) / number(baseUom.base_factor)
  policyForm.base_qty_per_purchase_uom =
    purchaseUom.dimension === baseUom.dimension && purchaseBaseCode === materialBaseCode && factor > 0
      ? factor.toFixed(12).replace(/\.?0+$/, '')
      : ''
}
function closePolicy() {
  policyRow.value = null
}
async function savePolicy() {
  if (!policyRow.value) return
  if (number(policyForm.target_stock_qty) < number(policyForm.safety_stock_qty)) {
    toast.error(t('materialPlanning.policy.targetValidation'))
    return
  }
  const purchasePair =
    Boolean(policyForm.purchase_uom_id) === Boolean(policyForm.base_qty_per_purchase_uom)
  const pricePair = Boolean(policyForm.default_unit_price) === Boolean(policyForm.currency_code)
  if (!purchasePair || !pricePair) {
    toast.error(t('materialPlanning.policy.pairValidation'))
    return
  }
  policySaving.value = true
  try {
    const row = policyRow.value
    const { error } = await supabase.rpc('replenishment_policy_save_command', {
      p_policy_id: row.policy_id,
      p_doc: {
        material_id: row.material_id,
        site_id: row.policy_id ? row.policy_site_id : row.site_id,
        base_uom_id: row.base_uom_id,
        expected_row_version: row.policy_row_version,
        safety_stock_qty: policyForm.safety_stock_qty,
        reorder_point_qty: policyForm.reorder_point_qty,
        target_stock_qty: policyForm.target_stock_qty,
        lead_time_days: policyForm.lead_time_days,
        minimum_order_qty: policyForm.minimum_order_qty,
        order_multiple_qty: policyForm.order_multiple_qty,
        preferred_supplier_site_id: policyForm.preferred_supplier_site_id || null,
        purchase_uom_id: policyForm.purchase_uom_id || null,
        base_qty_per_purchase_uom: policyForm.base_qty_per_purchase_uom || null,
        default_unit_price: policyForm.default_unit_price || null,
        currency_code: policyForm.currency_code || null,
        planning_horizon_days: 90,
        active: true,
      },
    })
    if (error) throw error
    toast.success(t('common.saved'))
    closePolicy()
    await loadProjection()
  } catch (error) {
    toast.error(formatRpcErrorMessage(error, { fallbackKey: 'materialPlanning.policy.saveFailed' }))
  } finally {
    policySaving.value = false
  }
}

function createDraft(row: ProjectionRow) {
  if (!canCreateOrder(row)) return
  const requiredDeliveryDate = row.suggested_delivery_date ?? filters.horizonEndDate
  const usePurchaseUomDefaults = hasPurchaseUomDefaults(row)
  router.push({
    path: '/purchase-orders',
    query: {
      create: '1',
      material_id: row.material_id,
      material_name: row.material_name,
      site_id: row.site_id,
      qty: usePurchaseUomDefaults
        ? (row.suggested_order_purchase_qty ?? row.suggested_order_qty)
        : row.suggested_order_qty,
      base_qty: row.suggested_order_qty,
      delivery_date: requiredDeliveryDate,
      order_by_date: row.order_by_date ?? '',
      expedite_required: row.expedite_required ? '1' : '0',
      planning_defaults_missing: hasIncompletePlanningDefaults(row) ? '1' : '0',
      supplier_site_id: row.preferred_supplier_site_id ?? '',
      purchase_uom_id: usePurchaseUomDefaults
        ? (row.purchase_uom_id ?? row.base_uom_id)
        : row.base_uom_id,
      base_uom_id: row.base_uom_id,
      factor: usePurchaseUomDefaults ? (row.base_qty_per_purchase_uom ?? '1') : '1',
      unit_price: row.default_unit_price ?? '',
      currency_code: row.currency_code ?? 'JPY',
    },
  })
}

watch(
  () => [filters.horizonEndDate, filters.siteId, filters.includeForecast, filters.shortageOnly],
  () => {
    page.value = 1
    void loadProjection()
  },
)
onMounted(async () => {
  await loadChoices()
  await loadProjection()
})
</script>
