<template>
  <Modal v-if="open" :fullScreenBackdrop="true" @close="closeDialog">
    <template #body>
      <div class="relative z-10 mx-4 my-6 flex max-h-[90vh] w-[min(1200px,calc(100vw-2rem))] flex-col overflow-hidden rounded-lg border border-gray-200 bg-white shadow-xl">
        <header class="flex items-start justify-between gap-3 border-b border-gray-200 px-4 py-3">
          <div>
            <h2 class="text-lg font-semibold text-gray-800">{{ t('batch.edit.lotDagDialogTitle') }}</h2>
            <p class="text-xs text-gray-500">{{ t('batch.edit.lotDagDialogSubtitle') }}</p>
            <p v-if="batch" class="text-xs text-gray-500 mt-1">{{ batchSummaryText }}</p>
          </div>
          <button class="px-3 py-2 rounded border border-gray-300 hover:bg-gray-100" type="button" @click="closeDialog">
            {{ t('common.close') }}
          </button>
        </header>

        <div class="flex-1 overflow-y-auto px-4 py-4">
          <form class="mb-2 flex flex-col gap-1 sm:flex-row sm:items-center" @submit.prevent="searchBatch">
            <label class="shrink-0 text-xs font-medium text-gray-600" for="lotDagBatchSearch">
              {{ t('batch.edit.lotDagSearchLabel') }}
            </label>
            <input
              id="lotDagBatchSearch"
              ref="batchSearchInputRef"
              v-model.trim="batchSearchInput"
              class="h-8 min-w-0 flex-1 rounded border border-gray-300 bg-white px-2 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 sm:max-w-[320px]"
              type="text"
              :placeholder="t('batch.edit.lotDagSearchPlaceholder')"
            />
            <button
              class="h-8 rounded bg-blue-600 px-3 text-xs font-medium text-white hover:bg-blue-700 disabled:cursor-not-allowed disabled:opacity-50"
              type="submit"
              :disabled="!canSearchBatch || loadingBatch || lotDag.loading"
            >
              {{ t('common.search') }}
            </button>
          </form>

          <div v-if="batchSearchError" class="mb-2 text-xs text-red-600">{{ batchSearchError }}</div>
          <div v-if="!activeBatchId && !loadingBatch && !batchSearchError" class="p-2 text-sm text-gray-500">{{ t('batch.edit.lotDagSearchEmpty') }}</div>
          <div v-else-if="loadingBatch" class="p-2 text-sm text-gray-500">{{ t('common.loading') }}</div>
          <div v-else-if="!batch" class="p-2 text-sm text-red-600">{{ t('batch.edit.notFound') }}</div>
          <section v-else class="space-y-3">
            <div v-if="lotDag.globalError" class="text-sm text-red-600">{{ lotDag.globalError }}</div>
            <div v-else-if="lotDag.loading" class="text-sm text-gray-600">{{ t('common.loading') }}</div>
            <div v-else-if="lotDag.renderNodes.length === 0" class="text-sm text-gray-500">{{ t('batch.edit.lotDagNoData') }}</div>
            <div
              v-else
              class="border border-gray-200 rounded-lg overflow-auto select-none"
              style="max-height: 70vh;"
            >
              <svg
                ref="graphSvg"
                :width="lotDag.canvasWidth"
                :height="lotDag.canvasHeight"
                class="bg-white"
                style="touch-action: none;"
                @pointermove="handleNodeDrag"
                @pointerup="endNodeDrag"
                @pointercancel="endNodeDrag"
              >
                <defs>
                  <marker
                    id="lot-dag-arrowhead"
                    markerWidth="8"
                    markerHeight="8"
                    refX="7"
                    refY="4"
                    orient="auto"
                    markerUnits="strokeWidth"
                  >
                    <path d="M 0 0 L 8 4 L 0 8 z" fill="#94a3b8" />
                  </marker>
                </defs>
                <g>
                  <line
                    v-for="edge in lotDag.renderEdges"
                    :key="edge.id"
                    :x1="edge.x1"
                    :y1="edge.y1"
                    :x2="edge.x2"
                    :y2="edge.y2"
                    stroke="#94a3b8"
                    stroke-width="1.5"
                    marker-end="url(#lot-dag-arrowhead)"
                  />
                  <text
                    v-for="edge in lotDag.renderEdges"
                    :key="`${edge.id}-label`"
                    :x="(edge.x1 + edge.x2) / 2"
                    :y="(edge.y1 + edge.y2) / 2 - 4"
                    text-anchor="middle"
                    font-size="10"
                    fill="#475569"
                  >
                    {{ edge.label }}
                  </text>
                  <template v-for="edge in lotDag.renderEdges" :key="`${edge.id}-sub-label`">
                    <text
                      v-if="edge.subLabel"
                      :x="(edge.x1 + edge.x2) / 2"
                      :y="(edge.y1 + edge.y2) / 2 + 10"
                      text-anchor="middle"
                      font-size="9"
                      fill="#64748b"
                    >
                      {{ edge.subLabel }}
                    </text>
                  </template>
                </g>
                <g>
                  <g
                    v-for="node in lotDag.renderNodes"
                    :key="node.id"
                    class="cursor-grab"
                    :class="{ 'cursor-grabbing': dragState.nodeId === node.id }"
                    @pointerdown.stop="beginNodeDrag(node.id, $event)"
                  >
                    <rect
                      :x="node.x - 95"
                      :y="node.y - 42"
                      width="190"
                      height="84"
                      rx="3"
                      :fill="node.fill"
                      stroke="#64748b"
                    />
                    <text :x="node.x" :y="node.y - 23" text-anchor="middle" font-size="12" fill="#0f172a">
                      {{ node.label }}
                    </text>
                    <text v-if="node.subLabel" :x="node.x" :y="node.y - 7" text-anchor="middle" font-size="10" fill="#475569">
                      {{ node.subLabel }}
                    </text>
                    <text v-if="node.metaLabel" :x="node.x" :y="node.y + 9" text-anchor="middle" font-size="10" fill="#475569">
                      {{ node.metaLabel }}
                    </text>
                    <text v-if="node.createdLabel" :x="node.x" :y="node.y + 25" text-anchor="middle" font-size="9" fill="#64748b">
                      {{ node.createdLabel }}
                    </text>
                  </g>
                </g>
              </svg>
            </div>
          </section>
        </div>
      </div>
    </template>
  </Modal>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, reactive, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import Modal from '@/components/ui/Modal.vue'
import { useRuleengineLabels } from '@/composables/useRuleengineLabels'
import { formatJstDateTime } from '@/lib/jstDateTime'
import { formatRpcErrorMessage } from '@/lib/rpcErrors'
import { supabase } from '@/lib/supabase'
import { toast } from 'vue3-toastify'
import 'vue3-toastify/dist/index.css'

type LotDagNode = {
  id: string
  lot_no: string | null
  site_name: string | null
  lot_tax_type: string | null
  qty: number | null
  status: string | null
  created_movement_at: string | null
}

type LotDagEdge = {
  id: string
  source: string | null
  target: string | null
  edge_type: string | null
  movement_tax_type: string | null
  qty: number | null
}

type LotDagRenderNode = {
  id: string
  label: string
  subLabel: string
  metaLabel: string
  createdLabel: string
  fill: string
  x: number
  y: number
  virtual: boolean
}

type LotDagRenderEdge = {
  id: string
  x1: number
  y1: number
  x2: number
  y2: number
  label: string
  subLabel: string
}

const props = withDefaults(defineProps<{
  open?: boolean
  batchId: string | null | undefined
}>(), {
  open: true,
})

const emit = defineEmits<{
  close: []
}>()

const { t } = useI18n()
const { loadRuleengineLabels, ruleLabel } = useRuleengineLabels()

const batchId = computed(() => props.batchId ?? undefined)
const activeBatchId = ref<string | null>(null)
const batchSearchInput = ref('')
const batchSearchError = ref('')
const batchSearchInputRef = ref<HTMLInputElement | null>(null)
const loadingBatch = ref(false)
const batch = ref<Record<string, unknown> | null>(null)
const graphSvg = ref<SVGSVGElement | null>(null)
const loadToken = ref(0)

const dragState = reactive({
  pointerId: null as number | null,
  nodeId: null as string | null,
  startClientX: 0,
  startClientY: 0,
  nodeStartX: 0,
  nodeStartY: 0,
})

const lotDag = reactive({
  loading: false,
  globalError: '',
  sourceLotId: null as string | null,
  nodes: [] as LotDagNode[],
  edges: [] as LotDagEdge[],
  renderNodes: [] as LotDagRenderNode[],
  renderEdges: [] as LotDagRenderEdge[],
  canvasWidth: 1200,
  canvasHeight: 640,
})

const batchSummaryText = computed(() => {
  const code = toDisplayString(batch.value?.batch_code) || '—'
  const name = toDisplayString(batch.value?.batch_label)
    || toDisplayString(batch.value?.product_name)
    || '—'
  return `${code} / ${name}`
})

const canSearchBatch = computed(() => batchSearchInput.value.trim().length > 0)

watch([batchId, () => props.open], ([id, open]) => {
  if (!open) return
  openBatch(id)
}, { immediate: true })

watch(() => props.open, (open) => {
  if (open) {
    window.addEventListener('keydown', handleWindowKeydown, true)
    void focusFirstField()
    return
  }
  window.removeEventListener('keydown', handleWindowKeydown, true)
}, { immediate: true })

onBeforeUnmount(() => {
  window.removeEventListener('keydown', handleWindowKeydown, true)
})

defineExpose({
  focusFirstField,
})

function closeDialog() {
  emit('close')
}

function openBatch(id: string | null | undefined) {
  loadToken.value += 1
  const normalized = normalizeBatchId(id)
  batchSearchInput.value = ''
  batchSearchError.value = ''
  activeBatchId.value = normalized || null
  batch.value = null
  resetLotDag()
  if (!activeBatchId.value) return
  void fetchBatchAndDag(activeBatchId.value)
}

async function focusFirstField() {
  await nextTick()
  batchSearchInputRef.value?.focus()
  batchSearchInputRef.value?.select()
}

async function searchBatch() {
  const normalized = normalizeBatchCode(batchSearchInput.value)
  if (!normalized) return
  batchSearchInput.value = normalized
  batchSearchError.value = ''
  activeBatchId.value = null
  batch.value = null
  resetLotDag()
  const currentToken = loadToken.value + 1
  loadToken.value = currentToken
  loadingBatch.value = true
  try {
    const resolvedBatchId = await resolveBatchIdByCode(normalized)
    if (currentToken !== loadToken.value) return
    if (!resolvedBatchId) return
    activeBatchId.value = resolvedBatchId
    await fetchBatchAndDag(resolvedBatchId, currentToken)
  } catch (err) {
    if (currentToken !== loadToken.value) return
    console.error(err)
    batchSearchError.value = formatRpcErrorMessage(err, {
      fallbackKey: 'batch.edit.lotDagLoadFailed',
    })
  } finally {
    if (currentToken === loadToken.value) {
      loadingBatch.value = false
    }
  }
}

function handleWindowKeydown(event: KeyboardEvent) {
  if (!props.open || event.key !== 'Escape') return
  event.preventDefault()
  event.stopImmediatePropagation()
  closeDialog()
}

async function fetchBatchAndDag(id: string, existingToken?: number) {
  const currentToken = existingToken ?? loadToken.value + 1
  if (existingToken == null) {
    loadToken.value = currentToken
  }
  batchSearchError.value = ''
  loadingBatch.value = true
  try {
    const [{ data, error }] = await Promise.all([
      supabase.rpc('batch_get_detail', { p_batch_id: id }),
      loadRuleengineLabels({ force: true }).catch((err) => {
        console.warn('ruleengine label cache load failed', err)
        return null
      }),
    ])
    if (currentToken !== loadToken.value) return
    if (error) throw error
    const detail = toRecord(data)
    batch.value = toRecord(detail?.batch)
    if (batch.value) {
      batchSearchInput.value = toDisplayString(batch.value.batch_code) ?? batchSearchInput.value
    }
    await loadLotDag(id, currentToken)
  } catch (err) {
    if (currentToken !== loadToken.value) return
    console.error(err)
    batch.value = null
    toast.error(formatRpcErrorMessage(err, {
      fallbackKey: 'batch.edit.lotDagLoadFailed',
    }))
  } finally {
    if (currentToken === loadToken.value) {
      loadingBatch.value = false
    }
  }
}

async function loadLotDag(id: string, currentToken: number) {
  lotDag.loading = true
  lotDag.globalError = ''
  lotDag.nodes = []
  lotDag.edges = []
  lotDag.renderNodes = []
  lotDag.renderEdges = []
  lotDag.sourceLotId = null
  try {
    const { data, error } = await supabase.rpc('lot_dag_get_by_batch', { p_batch_id: id })
    if (currentToken !== loadToken.value) return
    if (error) throw error
    const payload = Array.isArray(data)
      ? (toRecord(data[0]) ?? {})
      : (toRecord(data) ?? {})
    lotDag.sourceLotId = typeof payload.source_lot_id === 'string' ? payload.source_lot_id : null
    lotDag.nodes = Array.isArray(payload.nodes)
      ? payload.nodes.map((value): LotDagNode | null => {
        const row = toRecord(value)
        if (!row) return null
        return {
          id: String(row.id ?? ''),
          lot_no: toDisplayString(row.lot_no),
          site_name: toDisplayString(row.site_name),
          lot_tax_type: toDisplayString(row.lot_tax_type),
          qty: toNumber(row.qty),
          status: toDisplayString(row.status),
          created_movement_at: toDisplayString(row.created_movement_at),
        }
      }).filter((row): row is LotDagNode => Boolean(row?.id))
      : []
    lotDag.edges = Array.isArray(payload.edges)
      ? payload.edges.map((value): LotDagEdge | null => {
        const row = toRecord(value)
        if (!row) return null
        return {
          id: toDisplayString(row.id) || generateLocalId(),
          source: toDisplayString(row.source),
          target: toDisplayString(row.target),
          edge_type: toDisplayString(row.edge_type),
          movement_tax_type: toDisplayString(row.movement_tax_type),
          qty: toNumber(row.qty),
        }
      }).filter((row): row is LotDagEdge => Boolean(row))
      : []
    buildLotDagLayout()
  } catch (err) {
    if (currentToken !== loadToken.value) return
    console.error(err)
    lotDag.globalError = formatRpcErrorMessage(err, {
      fallbackKey: 'batch.edit.lotDagLoadFailed',
    })
    toast.error(lotDag.globalError)
  } finally {
    if (currentToken === loadToken.value) {
      lotDag.loading = false
    }
  }
}

async function resolveBatchIdByCode(batchCode: string) {
  const { data, error } = await supabase
    .from('mes_batches')
    .select('id, batch_code')
    .eq('batch_code', batchCode)
    .is('archived_at', null)
    .limit(2)

  if (error) throw error

  const matches = Array.isArray(data)
    ? data
      .map((row) => toRecord(row))
      .filter((row): row is Record<string, unknown> => Boolean(row?.id))
    : []

  if (matches.length === 0) {
    batchSearchError.value = t('batch.edit.lotDagSearchNotFound', { code: batchCode })
    return null
  }

  if (matches.length > 1) {
    batchSearchError.value = t('batch.edit.lotDagSearchAmbiguous', { code: batchCode })
    return null
  }

  return String(matches[0].id)
}

function resetLotDag() {
  lotDag.loading = false
  lotDag.globalError = ''
  lotDag.sourceLotId = null
  lotDag.nodes = []
  lotDag.edges = []
  lotDag.renderNodes = []
  lotDag.renderEdges = []
  lotDag.canvasWidth = 1200
  lotDag.canvasHeight = 640
}

function buildLotDagLayout() {
  const nodeMap = new Map<string, LotDagNode>()
  const childrenMap = new Map<string, Set<string>>()
  const parentMap = new Map<string, Set<string>>()
  const incomingCount = new Map<string, number>()
  const sourceNodes = new Set<string>()
  const targetNodes = new Set<string>()

  lotDag.nodes.forEach((node) => {
    nodeMap.set(node.id, node)
    childrenMap.set(node.id, new Set())
    parentMap.set(node.id, new Set())
    incomingCount.set(node.id, 0)
  })

  ;(lotDag.edges ?? []).forEach((edge) => {
    if (!edge.source || !edge.target) return
    if (!nodeMap.has(edge.source) || !nodeMap.has(edge.target)) return
    childrenMap.get(edge.source)?.add(edge.target)
    parentMap.get(edge.target)?.add(edge.source)
    incomingCount.set(edge.target, (incomingCount.get(edge.target) ?? 0) + 1)
    sourceNodes.add(edge.source)
    targetNodes.add(edge.target)
  })

  const roots = Array.from(nodeMap.keys()).filter((id) => (incomingCount.get(id) ?? 0) === 0)
  const queue = [...roots]
  const levelMap = new Map<string, number>()
  roots.forEach((id) => levelMap.set(id, 0))
  while (queue.length) {
    const current = queue.shift() as string
    const currentLevel = levelMap.get(current) ?? 0
    const children = Array.from(childrenMap.get(current) ?? [])
    children.forEach((child) => {
      const nextLevel = currentLevel + 1
      if (!levelMap.has(child) || (levelMap.get(child) as number) < nextLevel) {
        levelMap.set(child, nextLevel)
      }
      queue.push(child)
    })
  }

  const connectedNodeIds = new Set<string>([...sourceNodes, ...targetNodes])
  const isolatedNodes = Array.from(nodeMap.keys()).filter((id) => !connectedNodeIds.has(id))
  const maxLevel = Math.max(0, ...Array.from(levelMap.values()))
  isolatedNodes.forEach((id, index) => {
    levelMap.set(id, maxLevel + 1 + index)
  })

  const levels = new Map<number, string[]>()
  Array.from(nodeMap.keys()).forEach((id) => {
    const lvl = levelMap.get(id) ?? 0
    const list = levels.get(lvl) ?? []
    list.push(id)
    levels.set(lvl, list)
  })

  const levelKeys = Array.from(levels.keys()).sort((a, b) => a - b)
  const fallbackOrder = new Map<string, number>()
  levelKeys.forEach((level) => {
    const ids = levels.get(level) ?? []
    ids.sort((a, b) => {
      if (a === lotDag.sourceLotId) return -1
      if (b === lotDag.sourceLotId) return 1
      return a.localeCompare(b)
    })
    ids.forEach((id, index) => fallbackOrder.set(id, index))
  })

  const buildPositionMap = () => {
    const positions = new Map<string, number>()
    levelKeys.forEach((level) => {
      const ids = levels.get(level) ?? []
      ids.forEach((id, index) => positions.set(id, index))
    })
    return positions
  }

  const getNeighborAverage = (
    id: string,
    compare: (neighborLevel: number, currentLevel: number) => boolean,
    neighbors: Map<string, Set<string>>,
    positions: Map<string, number>,
  ) => {
    const currentLevel = levelMap.get(id) ?? 0
    const values = Array.from(neighbors.get(id) ?? [])
      .filter((neighborId) => {
        const neighborLevel = levelMap.get(neighborId)
        return neighborLevel != null && compare(neighborLevel, currentLevel)
      })
      .map((neighborId) => positions.get(neighborId))
      .filter((value): value is number => value != null)
    if (values.length === 0) return null
    return values.reduce((sum, value) => sum + value, 0) / values.length
  }

  const sortLevel = (
    level: number,
    positions: Map<string, number>,
    compare: (neighborLevel: number, currentLevel: number) => boolean,
    neighbors: Map<string, Set<string>>,
  ) => {
    const ids = [...(levels.get(level) ?? [])]
    ids.sort((a, b) => {
      if (a === lotDag.sourceLotId) return -1
      if (b === lotDag.sourceLotId) return 1
      const aAvg = getNeighborAverage(a, compare, neighbors, positions)
      const bAvg = getNeighborAverage(b, compare, neighbors, positions)
      if (aAvg != null && bAvg != null && aAvg !== bAvg) return aAvg - bAvg
      if (aAvg != null && bAvg == null) return -1
      if (aAvg == null && bAvg != null) return 1
      const aFallback = fallbackOrder.get(a) ?? 0
      const bFallback = fallbackOrder.get(b) ?? 0
      if (aFallback !== bFallback) return aFallback - bFallback
      return a.localeCompare(b)
    })
    levels.set(level, ids)
  }

  for (let pass = 0; pass < 4; pass += 1) {
    let positions = buildPositionMap()
    for (let idx = 1; idx < levelKeys.length; idx += 1) {
      sortLevel(levelKeys[idx], positions, (neighborLevel, currentLevel) => neighborLevel < currentLevel, parentMap)
      positions = buildPositionMap()
    }
    for (let idx = levelKeys.length - 2; idx >= 0; idx -= 1) {
      sortLevel(levelKeys[idx], positions, (neighborLevel, currentLevel) => neighborLevel > currentLevel, childrenMap)
      positions = buildPositionMap()
    }
  }

  const xSpacing = 250
  const ySpacing = 125
  const baseX = 130
  const baseY = 80
  const renderNodeMap = new Map<string, LotDagRenderNode>()

  levelKeys.forEach((level) => {
    const ids = levels.get(level) ?? []
    ids.forEach((id, index) => {
      const row = nodeMap.get(id)
      const x = baseX + level * xSpacing
      const y = baseY + index * ySpacing
      const qtyLabel = row?.qty != null ? row.qty.toLocaleString(undefined, { maximumFractionDigits: 3 }) : '—'
      const statusLabel = lotStatusLabel(row?.status)
      const siteLabel = row?.site_name ?? '—'
      const taxLabel = lotTaxTypeLabel(row?.lot_tax_type)
      renderNodeMap.set(id, {
        id,
        label: row?.lot_no ?? id,
        subLabel: `${qtyLabel} / ${statusLabel}`,
        metaLabel: `${siteLabel} / ${taxLabel}`,
        createdLabel: `${t('batch.edit.lotDagCreatedAt')}: ${formatJstDateTime(row?.created_movement_at)}`,
        fill: lotNodeFill(row),
        x,
        y,
        virtual: false,
      })
    })
  })

  const renderNodes = Array.from(renderNodeMap.values())
  const renderEdges: LotDagRenderEdge[] = []

  ;(lotDag.edges ?? []).forEach((edge) => {
    if (!edge.source || !edge.target) return
    const from = renderNodeMap.get(edge.source)
    const to = renderNodeMap.get(edge.target)
    if (!from || !to) return
    const qtyLabel = edge.qty != null ? edge.qty.toLocaleString(undefined, { maximumFractionDigits: 3 }) : ''
    const typeLabel = edgeTypeLabel(edge.edge_type)
    const movementTaxLabel = movementTaxTypeLabel(edge.movement_tax_type)
    renderEdges.push({
      id: edge.id,
      x1: from.x + 95,
      y1: from.y,
      x2: to.x - 95,
      y2: to.y,
      label: [typeLabel, qtyLabel].filter(Boolean).join(' / '),
      subLabel: movementTaxLabel,
    })
  })

  const maxX = renderNodes.reduce((max, node) => Math.max(max, node.x + 120), 960)
  const maxY = renderNodes.reduce((max, node) => Math.max(max, node.y + 90), 420)
  lotDag.renderNodes = renderNodes
  lotDag.renderEdges = renderEdges
  lotDag.canvasWidth = Math.max(960, maxX)
  lotDag.canvasHeight = Math.max(420, maxY)
}

function recalculateRenderEdges() {
  const renderNodeMap = new Map<string, LotDagRenderNode>(lotDag.renderNodes.map((node) => [node.id, node]))
  lotDag.renderEdges = (lotDag.edges ?? []).flatMap((edge) => {
    if (!edge.source || !edge.target) return []
    const from = renderNodeMap.get(edge.source)
    const to = renderNodeMap.get(edge.target)
    if (!from || !to) return []
    const qtyLabel = edge.qty != null ? edge.qty.toLocaleString(undefined, { maximumFractionDigits: 3 }) : ''
    const typeLabel = edgeTypeLabel(edge.edge_type)
    const movementTaxLabel = movementTaxTypeLabel(edge.movement_tax_type)
    return [{
      id: edge.id,
      x1: from.x + 95,
      y1: from.y,
      x2: to.x - 95,
      y2: to.y,
      label: [typeLabel, qtyLabel].filter(Boolean).join(' / '),
      subLabel: movementTaxLabel,
    }]
  })
}

function updateCanvasBounds() {
  const maxX = lotDag.renderNodes.reduce((max, node) => Math.max(max, node.x + 120), 960)
  const maxY = lotDag.renderNodes.reduce((max, node) => Math.max(max, node.y + 90), 420)
  lotDag.canvasWidth = Math.max(960, maxX)
  lotDag.canvasHeight = Math.max(420, maxY)
}

function beginNodeDrag(nodeId: string, event: PointerEvent) {
  if (event.pointerType !== 'touch' && event.button !== 0) return
  const svg = graphSvg.value
  const node = lotDag.renderNodes.find((item) => item.id === nodeId)
  if (!svg || !node) return
  dragState.pointerId = event.pointerId
  dragState.nodeId = nodeId
  dragState.startClientX = event.clientX
  dragState.startClientY = event.clientY
  dragState.nodeStartX = node.x
  dragState.nodeStartY = node.y
  svg.setPointerCapture(event.pointerId)
}

function handleNodeDrag(event: PointerEvent) {
  if (dragState.pointerId !== event.pointerId || !dragState.nodeId) return
  const node = lotDag.renderNodes.find((item) => item.id === dragState.nodeId)
  if (!node) return
  node.x = Math.max(100, dragState.nodeStartX + (event.clientX - dragState.startClientX))
  node.y = Math.max(50, dragState.nodeStartY + (event.clientY - dragState.startClientY))
  recalculateRenderEdges()
  updateCanvasBounds()
}

function endNodeDrag(event: PointerEvent) {
  if (dragState.pointerId !== event.pointerId) return
  const svg = graphSvg.value
  if (svg?.hasPointerCapture(event.pointerId)) {
    svg.releasePointerCapture(event.pointerId)
  }
  dragState.pointerId = null
  dragState.nodeId = null
}

function lotStatusLabel(status: string | null | undefined) {
  const normalized = (status ?? '').trim()
  if (!normalized) return '—'
  const key = `batch.edit.lotDagStatus.${normalized}`
  const translated = t(key)
  return translated === key ? normalized : translated
}

function lotTaxTypeLabel(code: string | null | undefined) {
  return ruleLabel('lot_tax_type', code)
}

function edgeTypeLabel(code: string | null | undefined) {
  return ruleLabel('edge_type', code)
}

function movementTaxTypeLabel(code: string | null | undefined) {
  const normalized = (code ?? '').trim()
  if (!normalized) return ''
  const taxEventLabel = ruleLabel('tax_event', normalized)
  if (taxEventLabel !== normalized) return taxEventLabel
  return ruleLabel('lot_tax_type', normalized)
}

function lotNodeFill(row: LotDagNode | undefined) {
  const status = (row?.status ?? '').trim()
  if (status === 'consumed' || status === 'void') return '#e5e7eb'
  if (row?.id === lotDag.sourceLotId) return '#dcfce7'
  return '#eff6ff'
}

function toNumber(value: unknown): number | null {
  if (value === null || value === undefined || value === '') return null
  const num = Number(value)
  return Number.isFinite(num) ? num : null
}

function toRecord(value: unknown): Record<string, unknown> | null {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null
}

function toDisplayString(value: unknown) {
  return value === null || value === undefined ? null : String(value)
}

function generateLocalId() {
  const rng = (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function')
    ? crypto.randomUUID()
    : `${Date.now()}-${Math.random().toString(16).slice(2)}`
  return `tmp-${rng}`
}

function normalizeBatchId(value: string | null | undefined) {
  return (value ?? '').trim()
}

function normalizeBatchCode(value: string | null | undefined) {
  return (value ?? '').trim()
}

</script>
