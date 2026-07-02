<template>
  <AdminLayout>
    <PageBreadcrumb :pageTitle="pageTitle" />

    <div class="space-y-3">
      <section class="flex flex-col gap-2 rounded-lg border border-gray-200 bg-white px-3 py-2 shadow md:flex-row md:items-center md:justify-between print:hidden">
        <div>
          <h2 class="text-base font-semibold text-gray-900">{{ t('recipe.preview.title') }}</h2>
          <p class="text-xs text-gray-500">{{ recipeHeader.recipe_code || '' }} {{ versionLabel }}</p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <button type="button" class="rounded border border-gray-300 px-3 py-1.5 text-sm hover:bg-gray-100" @click="goBack">
            {{ t('recipe.preview.backToRecipe') }}
          </button>
          <button type="button" class="rounded border border-gray-300 px-3 py-1.5 text-sm hover:bg-gray-100" :disabled="loading" @click="loadRecipe">
            {{ loading ? t('common.loading') : t('common.refresh') }}
          </button>
          <button type="button" class="rounded bg-blue-600 px-3 py-1.5 text-sm text-white hover:bg-blue-700" @click="printPreview">
            {{ t('recipe.preview.print') }}
          </button>
        </div>
      </section>

      <div v-if="loadError" class="rounded border border-red-200 bg-red-50 px-3 py-2 text-sm text-red-700 print:hidden">
        {{ loadError }}
      </div>

      <div class="overflow-auto rounded-lg border border-gray-300 bg-gray-200 p-6 print:overflow-visible print:border-0 print:bg-white print:p-0">
        <div class="mx-auto min-w-[900px] max-w-[900px] bg-white p-8 text-[13px] text-black shadow-xl print:min-w-0 print:max-w-none print:p-0 print:shadow-none">
          <div class="recipe-sheet mx-auto">
            <table class="sheet-table title-table">
              <tbody>
                <tr>
                  <td class="label-cell">Name</td>
                  <td class="title-cell">{{ previewName }}</td>
                </tr>
                <tr>
                  <td class="label-cell">Style</td>
                  <td class="center">{{ previewStyle }}</td>
                </tr>
              </tbody>
            </table>

            <table class="sheet-table target-table">
              <tbody>
                <tr>
                  <td class="section-label" rowspan="2">Target</td>
                  <td>1st wort</td>
                  <td>OG</td>
                  <td>FG</td>
                  <td>SRM</td>
                  <td>IBU</td>
                  <td>ABV</td>
                </tr>
                <tr>
                  <td>{{ targetValue(['FIRST_WORT', 'FIRST_WORT_PLATO', 'first_wort_plato'], 'P') }}</td>
                  <td>{{ targetValue(['OG', 'OG_PLATO', 'og_plato'], 'P') }}</td>
                  <td>{{ targetValue(['FG', 'FG_PLATO', 'fg_plato'], 'P') }}</td>
                  <td>{{ targetValue(['SRM', 'srm']) }}</td>
                  <td>{{ targetValue(['IBU', 'ibu']) }}</td>
                  <td>{{ targetValue(['ABV', 'ABV_PCT', 'abv_pct'], '%') }}</td>
                </tr>
              </tbody>
            </table>

            <div class="sheet-grid">
              <div class="left-column">
                <section>
                  <table class="sheet-table block-table">
                    <thead>
                      <tr><th colspan="3">Malt</th></tr>
                      <tr><td>Name</td><td>kg</td><td>%</td></tr>
                    </thead>
                    <tbody>
                      <tr v-for="row in paddedMaltRows" :key="row.key">
                        <td>{{ row.name }}</td>
                        <td>{{ row.qty }}</td>
                        <td>{{ row.percent }}</td>
                      </tr>
                      <tr class="total-row">
                        <td>Total</td>
                        <td>{{ formatQuantity(maltTotal, 'kg') }}</td>
                        <td>{{ maltPercentTotal }}</td>
                      </tr>
                    </tbody>
                  </table>
                </section>

                <table class="sheet-table ratio-table">
                  <tbody>
                    <tr>
                      <td>Malt : Water</td>
                      <td>{{ maltWaterRatio }}</td>
                    </tr>
                  </tbody>
                </table>

                <section>
                  <table class="sheet-table block-table">
                    <thead>
                      <tr><th colspan="2">Water</th></tr>
                    </thead>
                    <tbody>
                      <tr v-for="row in waterRows" :key="row.label">
                        <td>{{ row.label }}</td>
                        <td>{{ row.value }}</td>
                      </tr>
                      <tr class="subhead-row"><td colspan="2">Adjustment water</td></tr>
                      <tr v-for="row in waterAdjustmentRows" :key="row.name">
                        <td>{{ row.name }}</td>
                        <td>{{ row.qty }}</td>
                      </tr>
                      <tr class="subhead-row"><td colspan="2">Adjustment(before&amp;after)</td></tr>
                      <tr v-for="row in processAdjustmentRows" :key="row.key">
                        <td>{{ row.name }}</td>
                        <td>{{ row.qty }} <span v-if="row.timing">{{ row.timing }}</span></td>
                      </tr>
                    </tbody>
                  </table>
                </section>

                <section>
                  <table class="sheet-table block-table">
                    <thead>
                      <tr><th colspan="2">Yeast</th></tr>
                      <tr><td>Name</td><td>Amount</td></tr>
                    </thead>
                    <tbody>
                      <tr v-for="row in yeastRows" :key="row.key">
                        <td>{{ row.name }}</td>
                        <td>{{ row.qty }}</td>
                      </tr>
                      <tr v-if="yeastRows.length === 0"><td></td><td></td></tr>
                    </tbody>
                  </table>
                </section>
              </div>

              <div class="right-column">
                <section>
                  <table class="sheet-table block-table">
                    <thead>
                      <tr><th colspan="4">Hop</th></tr>
                      <tr><td>Name</td><td>AA</td><td>g</td><td>Timing</td></tr>
                    </thead>
                    <tbody>
                      <tr v-for="row in paddedHopRows" :key="row.key" :class="row.spacer ? 'spacer-row' : ''">
                        <td>{{ row.name }}</td>
                        <td>{{ row.aa }}</td>
                        <td>{{ row.qty }}</td>
                        <td>{{ row.timing }}</td>
                      </tr>
                      <tr class="total-row">
                        <td>Total</td>
                        <td></td>
                        <td>{{ formatQuantity(hopTotal, 'g') }}</td>
                        <td></td>
                      </tr>
                    </tbody>
                  </table>
                </section>

                <section>
                  <table class="sheet-table block-table">
                    <thead>
                      <tr><th colspan="3">Mashing</th></tr>
                    </thead>
                    <tbody>
                      <tr v-for="row in mashRows" :key="row.label">
                        <td>{{ row.label }}</td>
                        <td>{{ row.temp }}</td>
                        <td>{{ row.time }}</td>
                      </tr>
                    </tbody>
                  </table>
                </section>

                <section>
                  <table class="sheet-table block-table">
                    <thead>
                      <tr><th colspan="2">Boiling</th></tr>
                    </thead>
                    <tbody>
                      <tr class="strong-row"><td>Boil Time</td><td>{{ boilTime }}</td></tr>
                      <tr class="subhead-row"><td colspan="2">Pre Boiling</td></tr>
                      <tr><td>Amount</td><td>{{ preBoilAmount }}</td></tr>
                      <tr><td>Plato</td><td>{{ preBoilPlato }}</td></tr>
                      <tr class="subhead-row"><td colspan="2">Post Boiling</td></tr>
                      <tr><td>Amount</td><td>{{ postBoilAmount }}</td></tr>
                      <tr><td>Plato</td><td>{{ postBoilPlato }}</td></tr>
                    </tbody>
                  </table>
                </section>

                <section>
                  <table class="sheet-table block-table memo-table">
                    <thead>
                      <tr><th>Fermentation &amp; Memo</th></tr>
                    </thead>
                    <tbody>
                      <tr>
                        <td>
                          <div v-for="line in fermentationMemoLines" :key="line">{{ line }}</div>
                        </td>
                      </tr>
                    </tbody>
                  </table>
                  <table class="sheet-table gv-table">
                    <tbody>
                      <tr>
                        <td>GV:</td>
                        <td>{{ targetValue(['GV', 'gv']) }}</td>
                      </tr>
                    </tbody>
                  </table>
                </section>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  </AdminLayout>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import AdminLayout from '@/components/layout/AdminLayout.vue'
import PageBreadcrumb from '@/components/common/PageBreadcrumb.vue'
import { supabase } from '@/lib/supabase'

type JsonObject = Record<string, unknown>

interface RecipeHeaderRow {
  id: string
  recipe_code: string
  recipe_name: string
  recipe_category: string | null
  industry_type: string | null
  status: string
}

interface RecipeVersionRow {
  id: string
  recipe_id: string
  version_no: number
  version_label: string | null
  recipe_body_json: unknown
  schema_code: string | null
  status: string
}

interface MaterialLike {
  key: string
  name: string
  materialType: string
  role: string
  qty: number | null
  uom: string
  attrs: JsonObject
  raw: JsonObject
}

interface TableMaterialRow {
  key: string
  name: string
  qty: string
  percent?: string
  aa?: string
  timing?: string
  spacer?: boolean
}

interface LabelValueRow {
  label: string
  value: string
}

interface MashRow {
  label: string
  temp: string
  time: string
}

const route = useRoute()
const router = useRouter()
const { t } = useI18n()

const pageTitle = computed(() => t('recipe.preview.title'))
const loading = ref(false)
const loadError = ref('')
const recipeHeader = ref<RecipeHeaderRow>({
  id: '',
  recipe_code: '',
  recipe_name: '',
  recipe_category: null,
  industry_type: null,
  status: 'active',
})
const recipeVersion = ref<RecipeVersionRow | null>(null)

const recipeId = computed(() => (typeof route.params.recipeId === 'string' ? route.params.recipeId : ''))
const versionId = computed(() => (typeof route.params.versionId === 'string' ? route.params.versionId : ''))
const mesClient = () => supabase.schema('mes')

const recipeBody = computed<JsonObject>(() => (isJsonObject(recipeVersion.value?.recipe_body_json) ? recipeVersion.value.recipe_body_json : {}))
const recipeInfo = computed<JsonObject>(() => (isJsonObject(recipeBody.value.recipe_info) ? recipeBody.value.recipe_info : {}))
const recipeInfoTargets = computed<JsonObject>(() => (isJsonObject(recipeInfo.value.targets) ? recipeInfo.value.targets : {}))
const recipeExtensions = computed<JsonObject>(() => (isJsonObject(recipeBody.value.extensions) ? recipeBody.value.extensions : {}))
const sourceExtract = computed<JsonObject>(() => (isJsonObject(recipeExtensions.value.source_extract) ? recipeExtensions.value.source_extract : {}))
const versionLabel = computed(() => (recipeVersion.value ? `v${recipeVersion.value.version_no}` : ''))
const previewName = computed(() => asString(recipeInfo.value.name) || recipeHeader.value.recipe_name)
const previewStyle = computed(() => asString(recipeInfo.value.style) || '')

const targetMetrics = computed(() => {
  const quality = isJsonObject(recipeBody.value.quality) ? recipeBody.value.quality : {}
  return Array.isArray(quality.target_metrics) ? quality.target_metrics.filter(isJsonObject) : []
})

const topLevelMaterials = computed<MaterialLike[]>(() => {
  const materials = isJsonObject(recipeBody.value.materials) ? recipeBody.value.materials : {}
  const rows = [
    ...(Array.isArray(materials.required) ? materials.required : []),
    ...(Array.isArray(materials.optional) ? materials.optional : []),
  ].filter(isJsonObject)
  return rows.map((row, index) => materialFromObject(row, `material-${index}`))
})

const processNodes = computed<JsonObject[]>(() => {
  const flow = isJsonObject(recipeBody.value.flow) ? recipeBody.value.flow : {}
  const rows: JsonObject[] = []
  const visit = (node: unknown) => {
    if (!isJsonObject(node)) return
    rows.push(node)
    if (Array.isArray(node.children)) node.children.forEach(visit)
  }
  if (Array.isArray(flow.process_tree)) flow.process_tree.forEach(visit)
  return rows
})

const flowSteps = computed<JsonObject[]>(() => {
  const flow = isJsonObject(recipeBody.value.flow) ? recipeBody.value.flow : {}
  return Array.isArray(flow.steps) ? flow.steps.filter(isJsonObject) : []
})

const executableSteps = computed<JsonObject[]>(() => {
  const nodeSteps = processNodes.value.filter((node) => asString(node.execution_mode) === 'executable')
  return nodeSteps.length > 0 ? nodeSteps : flowSteps.value
})

const processRequirements = computed<MaterialLike[]>(() => {
  const rows: MaterialLike[] = []
  executableSteps.value.forEach((step, stepIndex) => {
    const requirements = Array.isArray(step.material_requirements) ? step.material_requirements.filter(isJsonObject) : []
    requirements.forEach((requirement, requirementIndex) => {
      rows.push(materialFromObject(requirement, `step-${stepIndex}-${requirementIndex}`))
    })
  })
  return rows
})

const maltRows = computed<TableMaterialRow[]>(() => {
  const source = topLevelMaterials.value.filter((row) => isMalt(row))
  return source.map((row) => ({
    key: row.key,
    name: row.name,
    qty: formatQuantity(row.qty, row.uom || 'kg'),
    percent: formatPercent(attributeNumber(row, ['grist_pct', 'GRIST_PERCENT'])),
  }))
})

const paddedMaltRows = computed(() => padRows(maltRows.value, 12, (index) => ({ key: `blank-malt-${index}`, name: '', qty: '', percent: '' })))
const maltTotal = computed(() => numberOrFallback(sourceExtract.value.malt_total_kg, sumBy(maltRows.value, (row) => parseNumeric(row.qty))))
const maltPercentTotal = computed(() => {
  const total = sumBy(maltRows.value, (row) => parseNumeric(row.percent ?? ''))
  return total > 0 ? `${formatNumber(total, 1)}%` : ''
})

const hopRows = computed<TableMaterialRow[]>(() => {
  const processHopRows = processRequirements.value.filter((row) => isHop(row))
  const source = processHopRows.length > 0 ? processHopRows : topLevelMaterials.value.filter((row) => isHop(row))
  const rows = source.map((row) => ({
    key: row.key,
    name: row.name,
    aa: formatPercent(attributeNumber(row, ['alpha_acid_pct', 'ALPHA_ACID'])),
    qty: formatQuantity(row.qty, row.uom || 'g'),
    timing: hopTiming(row),
  }))
  const boilRows = rows.filter((row) => row.timing !== 'DH')
  const dryHopRows = rows.filter((row) => row.timing === 'DH')
  return dryHopRows.length > 0 ? [...boilRows, blankHopRow('hop-gap'), ...dryHopRows] : rows
})

const paddedHopRows = computed(() => padRows(hopRows.value, 16, (index) => blankHopRow(`blank-hop-${index}`)))
const hopTotal = computed(() => numberOrFallback(sourceExtract.value.hop_total_g, sumBy(hopRows.value, (row) => parseNumeric(row.qty))))

const maltWaterRatio = computed(() => {
  const waterSummary = isJsonObject(recipeInfo.value.water_summary) ? recipeInfo.value.water_summary : {}
  const ratio = numberOrFallback(waterSummary.malt_water_ratio, null)
  return ratio == null ? targetValue(['MALT_WATER_RATIO', 'malt_water_ratio']) : formatNumber(ratio, 1)
})

const waterRows = computed<LabelValueRow[]>(() => {
  const waterSummary = isJsonObject(recipeInfo.value.water_summary) ? recipeInfo.value.water_summary : {}
  return [
    { label: 'Mashing', value: formatQuantity(numberOrFallback(waterSummary.mashing_l, null), 'L') },
    { label: 'Under LT Plate', value: formatQuantity(numberOrFallback(waterSummary.under_lt_plate_l, null), 'L') },
    { label: 'Pushing', value: '' },
    { label: 'Sparge', value: formatQuantity(numberOrFallback(waterSummary.sparge_l, null), 'L') },
    { label: 'Total', value: formatQuantity(numberOrFallback(waterSummary.total_l, waterMaterialTotal.value), 'L') },
  ]
})

const waterMaterialTotal = computed(() => sumBy(topLevelMaterials.value.filter((row) => row.materialType.includes('WATER')), (row) => row.qty ?? 0))

const waterAdjustmentRows = computed(() => {
  const rows = topLevelMaterials.value
    .filter((row) => includesAny(row.role, ['water_adjustment']) || includesAny(row.name, ['CaSO4', 'CaCl2', 'MgSO4']))
    .map((row) => ({ name: row.name, qty: formatQuantity(row.qty, row.uom || 'g') }))
  const zeroRows = isJsonObject(sourceExtract.value.zero_adjustment_rows) ? sourceExtract.value.zero_adjustment_rows : {}
  Object.entries(zeroRows).forEach(([key, value]) => {
    if (key.includes('YeastLife')) return
    rows.push({ name: key.replace(/_g$/, ''), qty: formatQuantity(numberOrFallback(value, 0), 'g') })
  })
  return rows
})

const processAdjustmentRows = computed(() => {
  const rows = topLevelMaterials.value
    .filter((row) => includesAny(row.role, ['boil_nutrient', 'process_adjustment', 'fining', 'enzyme']))
    .map((row) => ({
      key: row.key,
      name: row.name,
      qty: formatQuantity(row.qty, row.uom || 'g'),
      timing: asString(row.attrs.timing) || asString(row.raw.timing),
    }))
  const zeroRows = isJsonObject(sourceExtract.value.zero_adjustment_rows) ? sourceExtract.value.zero_adjustment_rows : {}
  Object.entries(zeroRows).forEach(([key, value]) => {
    if (key.includes('YeastLife')) rows.push({ key, name: key.replace(/_g$/, ''), qty: formatQuantity(numberOrFallback(value, 0), 'g'), timing: '' })
  })
  return rows
})

const yeastRows = computed(() => topLevelMaterials.value
  .filter((row) => isYeast(row))
  .map((row) => ({ key: row.key, name: row.name, qty: formatQuantity(row.qty, row.uom || 'g') })))

const mashRows = computed<MashRow[]>(() => [
  { label: 'Mash in', temp: parameterValue(['MASH_IN_TEMP', 'MASH_TEMP'], 'C'), time: parameterValue(['MASH_IN_HOLD'], 'min') || '0 min' },
  { label: '1st', temp: parameterValue(['MASH_REST_TEMP'], 'C'), time: parameterValue(['MASH_REST_TIME'], 'min') },
  { label: '2nd', temp: '', time: '' },
  { label: '3rd', temp: parameterValue(['MASH_TARGET_TEMP'], 'C'), time: '' },
  { label: 'Mash out', temp: parameterValue(['MASH_OUT_TEMP'], 'C'), time: '' },
])

const boilTime = computed(() => parameterValue(['BOIL_TIME'], 'min'))
const preBoilAmount = computed(() => qualityValue(['PRE_BOIL_AMOUNT'], 'L') || formatQuantity(numberOrFallback(sourceExtract.value.pre_boil_amount_l, null), 'L'))
const preBoilPlato = computed(() => qualityValue(['PRE_BOIL_PLATO'], 'P') || formatQuantity(numberOrFallback(sourceExtract.value.pre_boil_plato, null), 'P'))
const postBoilAmount = computed(() => qualityValue(['POST_BOIL_AMOUNT'], 'L') || formatQuantity(numberOrFallback(sourceExtract.value.post_boil_amount_l, null), 'L'))
const postBoilPlato = computed(() => qualityValue(['POST_BOIL_PLATO'], 'P') || formatQuantity(numberOrFallback(sourceExtract.value.post_boil_plato, null), 'P'))

const fermentationMemoLines = computed(() => {
  if (Array.isArray(sourceExtract.value.fermentation_memo)) {
    return sourceExtract.value.fermentation_memo.map((item) => String(item)).filter(Boolean)
  }
  const fermentationStep = executableSteps.value.find((step) => includesAny(`${asString(step.node_code)} ${asString(step.step_code)} ${asString(step.node_name)} ${asString(step.step_name)}`, ['FERMENT']))
  const instructions = asString(fermentationStep?.instructions)
  return instructions ? instructions.split(';').map((line) => line.trim()).filter(Boolean) : []
})

function isJsonObject(value: unknown): value is JsonObject {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function asString(value: unknown) {
  return typeof value === 'string' ? value.trim() : ''
}

function asNumber(value: unknown) {
  if (typeof value === 'number' && Number.isFinite(value)) return value
  if (typeof value === 'string' && value.trim() !== '') {
    const parsed = Number(value)
    return Number.isFinite(parsed) ? parsed : null
  }
  return null
}

function numberOrFallback(value: unknown, fallback: number | null) {
  const numberValue = asNumber(value)
  return numberValue == null ? fallback : numberValue
}

function materialFromObject(row: JsonObject, key: string): MaterialLike {
  const attrs = isJsonObject(row.attr_values) ? row.attr_values : {}
  const attrArray = Array.isArray(row.attributes) ? row.attributes.filter(isJsonObject) : []
  attrArray.forEach((attr) => {
    const code = asString(attr.attribute_code)
    if (code) attrs[code] = attr.value
  })
  return {
    key,
    name: asString(row.material_name) || asString(row.requirement_name) || asString(row.material_code) || asString(row.material_type) || asString(row.output_material_type),
    materialType: asString(row.material_type) || asString(row.material_type_code) || asString(row.output_material_type),
    role: asString(row.material_role),
    qty: asNumber(row.qty),
    uom: asString(row.uom_code),
    attrs,
    raw: row,
  }
}

function normalizeCode(value: string) {
  return value.replace(/[^a-z0-9]/gi, '').toLowerCase()
}

function includesAny(value: string, needles: string[]) {
  const normalized = value.toLowerCase()
  return needles.some((needle) => normalized.includes(needle.toLowerCase()))
}

function isMalt(row: MaterialLike) {
  return includesAny(`${row.materialType} ${row.role} ${row.name}`, ['MALT', 'grist'])
}

function isHop(row: MaterialLike) {
  return includesAny(`${row.materialType} ${row.role} ${row.name}`, ['HOP', 'dry_hop', 'hop_addition'])
}

function isYeast(row: MaterialLike) {
  return includesAny(`${row.materialType} ${row.role} ${row.name}`, ['YEAST', 'BRY', 'LalBrew'])
}

function attributeNumber(row: MaterialLike, keys: string[]) {
  for (const key of keys) {
    const fromAttrs = asNumber(row.attrs[key]) ?? asNumber(row.attrs[key.toLowerCase()])
    if (fromAttrs != null) return fromAttrs
    const fromRaw = asNumber(row.raw[key]) ?? asNumber(row.raw[key.toLowerCase()])
    if (fromRaw != null) return fromRaw
  }
  return null
}

function hopTiming(row: MaterialLike) {
  const attrTiming = asString(row.attrs.timing) || asString(row.raw.timing)
  if (attrTiming) return attrTiming.replace(/\s+/g, '')
  const execution = isJsonObject(row.raw.execution) ? row.raw.execution : {}
  const timing = isJsonObject(execution.timing) ? execution.timing : {}
  const sourceLabel = asString(timing.source_label)
  if (sourceLabel) return sourceLabel.replace(/\s+/g, '')
  const offset = asNumber(timing.offset_sec)
  const mode = asString(timing.mode)
  if (mode === 'before_step_end' && offset != null) return `${Math.round(offset / 60)}min`
  return ''
}

function blankHopRow(key: string): TableMaterialRow {
  return { key, name: '', aa: '', qty: '', timing: '', spacer: true }
}

function padRows<T extends { key: string }>(rows: T[], minLength: number, factory: (index: number) => T) {
  const next = [...rows]
  while (next.length < minLength) next.push(factory(next.length))
  return next
}

function parseNumeric(value: string) {
  const parsed = Number(value.replace(/[^0-9.-]/g, ''))
  return Number.isFinite(parsed) ? parsed : 0
}

function sumBy<T>(rows: T[], getter: (row: T) => number) {
  return rows.reduce((sum, row) => sum + getter(row), 0)
}

function formatNumber(value: number | null, decimals = 0) {
  if (value == null || !Number.isFinite(value)) return ''
  return new Intl.NumberFormat('en-US', {
    minimumFractionDigits: decimals,
    maximumFractionDigits: decimals,
  }).format(value)
}

function formatQuantity(value: number | null, uom: string) {
  if (value == null || !Number.isFinite(value)) return ''
  const decimals = Number.isInteger(value) ? 0 : 1
  return `${formatNumber(value, decimals)} ${uom}`.trim()
}

function formatPercent(value: number | null) {
  return value == null ? '' : `${formatNumber(value, 1)}%`
}

function targetValue(keys: string[], defaultUom = '') {
  const normalizedKeys = keys.map(normalizeCode)
  for (const key of keys) {
    const metric = targetMetrics.value.find((row) => normalizeCode(asString(row.metric_code)) === normalizeCode(key))
    if (!metric || metric.target === null || metric.target === undefined || metric.target === '') continue
    const value = asNumber(metric.target)
    if (value == null) return asString(metric.target)
    const uom = asString(metric.uom_code) || defaultUom
    return uom ? formatQuantity(value, uom) : formatNumber(value, Number.isInteger(value) ? 0 : 1)
  }
  for (const [key, infoValue] of Object.entries(recipeInfoTargets.value)) {
    if (!normalizedKeys.includes(normalizeCode(key))) continue
    const infoNumber = asNumber(infoValue)
    if (infoNumber != null) return defaultUom ? formatQuantity(infoNumber, defaultUom) : formatNumber(infoNumber, Number.isInteger(infoNumber) ? 0 : 1)
  }
  return ''
}

function parameterValue(codes: string[], defaultUom = '') {
  const normalizedCodes = codes.map(normalizeCode)
  for (const step of executableSteps.value) {
    const params = Array.isArray(step.parameters) ? step.parameters.filter(isJsonObject) : []
    for (const param of params) {
      if (!normalizedCodes.includes(normalizeCode(asString(param.parameter_code)))) continue
      const value = asNumber(param.target) ?? asNumber(param.setpoint) ?? asNumber(param.max) ?? asNumber(param.min)
      if (value == null) return asString(param.target) || asString(param.setpoint)
      return formatQuantity(value, asString(param.uom_code) || defaultUom)
    }
  }
  return ''
}

function qualityValue(codes: string[], defaultUom = '') {
  const normalizedCodes = codes.map(normalizeCode)
  for (const step of executableSteps.value) {
    const checks = Array.isArray(step.quality_checks) ? step.quality_checks.filter(isJsonObject) : []
    for (const check of checks) {
      if (!normalizedCodes.includes(normalizeCode(asString(check.check_code)))) continue
      const value = asNumber(check.target) ?? asNumber(check.setpoint) ?? asNumber(check.value)
      if (value == null) return asString(check.target) || asString(check.setpoint) || asString(check.value)
      return formatQuantity(value, asString(check.uom_code) || defaultUom)
    }
  }
  return ''
}

async function loadRecipe() {
  if (!recipeId.value || !versionId.value) return
  loading.value = true
  loadError.value = ''
  try {
    const [{ data: recipeData, error: recipeError }, { data: versionData, error: versionError }] = await Promise.all([
      mesClient()
        .from('mst_recipe')
        .select('id, recipe_code, recipe_name, recipe_category, industry_type, status')
        .eq('id', recipeId.value)
        .single(),
      mesClient()
        .from('mst_recipe_version')
        .select('id, recipe_id, version_no, version_label, recipe_body_json, schema_code, status')
        .eq('id', versionId.value)
        .single(),
    ])
    if (recipeError) throw recipeError
    if (versionError) throw versionError
    recipeHeader.value = recipeData as RecipeHeaderRow
    recipeVersion.value = versionData as RecipeVersionRow
  } catch (error) {
    loadError.value = error instanceof Error ? error.message : String(error)
  } finally {
    loading.value = false
  }
}

function goBack() {
  void router.push(`/recipeEdit/${recipeId.value}/${versionId.value}`)
}

function printPreview() {
  window.print()
}

onMounted(() => {
  void loadRecipe()
})
</script>

<style scoped>
.recipe-sheet {
  width: 820px;
  font-family: Arial, Helvetica, sans-serif;
}

.sheet-table {
  width: 100%;
  border-collapse: collapse;
  table-layout: fixed;
}

.sheet-table th,
.sheet-table td {
  border: 1px solid #111;
  height: 22px;
  padding: 2px 5px;
  text-align: center;
  vertical-align: middle;
}

.sheet-table th,
.section-label,
.subhead-row td {
  background: #d9d9d9;
  font-weight: 700;
}

.title-table {
  width: 480px;
  margin-bottom: 18px;
}

.title-table td {
  height: 28px;
}

.label-cell {
  width: 90px;
  background: #e5e5e5;
}

.title-cell {
  font-size: 18px;
  font-weight: 700;
}

.target-table {
  width: 560px;
  margin-bottom: 18px;
}

.sheet-grid {
  display: grid;
  grid-template-columns: 400px 1fr;
  gap: 80px;
  align-items: start;
}

.left-column,
.right-column {
  display: flex;
  flex-direction: column;
  gap: 18px;
}

.block-table thead tr:first-child th {
  height: 22px;
}

.total-row td,
.strong-row td {
  font-weight: 700;
}

.ratio-table {
  margin: 6px 0 8px;
}

.memo-table td {
  height: 170px;
  padding: 8px;
  text-align: left;
  vertical-align: top;
}

.gv-table {
  width: 150px;
}

.spacer-row td {
  height: 22px;
}

.center {
  text-align: center;
}

@media print {
  :global(body) {
    background: white;
  }

  .recipe-sheet {
    width: 190mm;
  }
}
</style>
