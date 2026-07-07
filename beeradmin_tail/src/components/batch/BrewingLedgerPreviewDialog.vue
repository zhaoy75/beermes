<template>
  <div v-if="open" class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">
    <div class="flex max-h-[94vh] w-full max-w-7xl flex-col overflow-hidden rounded-lg border border-gray-300 bg-white shadow-xl">
      <header class="flex flex-col gap-3 border-b border-gray-200 px-4 py-3 md:flex-row md:items-start md:justify-between">
        <div>
          <h3 class="text-lg font-semibold text-gray-900">{{ t('batch.edit.brewingLedgerButton') }}</h3>
          <p class="text-xs text-gray-500">{{ previewSubtitle }}</p>
        </div>
        <button
          type="button"
          class="rounded border border-gray-300 px-3 py-1.5 text-sm text-gray-700 hover:bg-gray-50"
          @click="$emit('close')"
        >
          {{ t('common.close') }}
        </button>
      </header>

      <div class="flex flex-col gap-2 border-b border-gray-200 px-4 py-2 md:flex-row md:items-center md:justify-between">
        <div class="inline-flex rounded border border-gray-300 bg-white p-0.5 text-sm">
          <button type="button" :class="sheetButtonClass('brewing')" @click="activeSheet = 'brewing'">
            Brewing Sheet
          </button>
          <button type="button" :class="sheetButtonClass('fermentation')" @click="activeSheet = 'fermentation'">
            Fermentation Sheet
          </button>
        </div>
        <div class="inline-flex items-center gap-1 text-sm">
          <button
            type="button"
            class="inline-flex h-8 w-8 items-center justify-center rounded border border-gray-300 bg-white text-gray-700 hover:bg-gray-50 disabled:opacity-50"
            :title="t('batch.edit.brewingLedgerZoomOut')"
            :aria-label="t('batch.edit.brewingLedgerZoomOut')"
            :disabled="zoomLevel <= MIN_ZOOM"
            @click="zoomOut"
          >
            <ZoomOut class="h-4 w-4" />
          </button>
          <button
            type="button"
            class="min-w-[64px] rounded border border-gray-300 bg-white px-2 py-1.5 text-center text-xs font-medium text-gray-700 hover:bg-gray-50"
            :title="t('batch.edit.brewingLedgerZoomReset')"
            @click="resetZoom"
          >
            {{ zoomPercent }}
          </button>
          <button
            type="button"
            class="inline-flex h-8 w-8 items-center justify-center rounded border border-gray-300 bg-white text-gray-700 hover:bg-gray-50 disabled:opacity-50"
            :title="t('batch.edit.brewingLedgerZoomIn')"
            :aria-label="t('batch.edit.brewingLedgerZoomIn')"
            :disabled="zoomLevel >= MAX_ZOOM"
            @click="zoomIn"
          >
            <ZoomIn class="h-4 w-4" />
          </button>
        </div>
      </div>

      <div class="flex-1 overflow-auto bg-gray-200 p-4">
        <div
          v-if="model"
          class="mx-auto min-w-[1120px] max-w-[1120px] bg-white p-6 text-[11px] leading-tight text-black shadow-xl"
          :style="sheetZoomStyle"
        >
          <section v-if="activeSheet === 'brewing'" class="sheet-page">
            <div class="sheet-grid sheet-grid-12">
              <div class="cell title" :style="span(6)">BREWING SHEET</div>
              <div class="cell right" :style="span(6)">Brewing Date : / /</div>

              <div class="cell label" :style="span(1)">Batch No.</div>
              <div class="cell value" :style="span(3)">{{ model.batchCode }}</div>
              <div class="cell label" :style="span(1)">Beer Name</div>
              <div class="cell value" :style="span(5)">{{ model.productName }}</div>
              <div class="cell label" :style="span(1)">Tank No.</div>
              <div class="cell value" :style="span(1)"></div>

              <div class="cell section" :style="span(1)">Target</div>
              <div class="cell center">1st wort</div>
              <div class="cell center">OG</div>
              <div class="cell center" :style="span(3)">FG</div>
              <div class="cell center">SRM</div>
              <div class="cell center" :style="span(3)">IBU</div>
              <div class="cell center">ABV</div>
              <div class="cell center">Style</div>
              <div class="cell blank" :style="span(1)"></div>
              <div class="cell center">{{ model.targets.firstWort }}</div>
              <div class="cell center">{{ model.targets.og }}</div>
              <div class="cell center" :style="span(3)">{{ model.targets.fg }}</div>
              <div class="cell center">{{ model.targets.srm }}</div>
              <div class="cell center" :style="span(3)">{{ model.targets.ibu }}</div>
              <div class="cell center">{{ model.targets.abv }}</div>
              <div class="cell center">{{ model.style }}</div>

              <div class="cell section" :style="span(2)">0. Checker</div>
              <div class="cell section center" :style="span(8)">Malt</div>
              <div class="cell section center" :style="span(2)">Water Adjustment</div>
              <div class="cell label" :style="span(2)">Name</div>
              <div class="cell label" :style="span(1)">Name</div>
              <div class="cell label center" :style="span(3)">Amount</div>
              <div class="cell label" :style="span(4)">Type</div>
              <div class="cell label" :style="span(1)">Name</div>
              <div class="cell label">Amount</div>
              <template v-for="row in maltWaterRows" :key="row.key">
                <div class="cell" :style="span(2)">{{ row.checker }}</div>
                <div class="cell" :style="span(1)">{{ row.malt.name }}</div>
                <div class="cell center" :style="span(3)">{{ row.malt.quantity }}</div>
                <div class="cell" :style="span(4)">{{ row.malt.materialType }}</div>
                <div class="cell">{{ row.adjustment.name }}</div>
                <div class="cell center">{{ row.adjustment.quantity }}</div>
              </template>

              <div class="cell section" :style="span(12)">1. Milling</div>
              <div class="cell label" :style="span(1)">Preparation</div>
              <div class="cell label">Time</div>
              <div class="cell label" :style="span(10)">Name</div>
              <div class="cell" :style="span(1)">Milling</div>
              <div class="cell"></div>
              <div class="cell" :style="span(10)">-</div>

              <div class="cell section" :style="span(1)">2. Mashing</div>
              <div class="cell label">Temp (℃)</div>
              <div class="cell label">Start</div>
              <div class="cell label" :style="span(3)">Finish</div>
              <div class="cell label" :style="span(4)">Name</div>
              <div class="cell label" :style="span(2)">Water</div>
              <template v-for="row in mashingRows" :key="row.key">
                <div class="cell">{{ row.label }}</div>
                <div class="cell center">{{ row.temp }}</div>
                <div class="cell"></div>
                <div class="cell" :style="span(3)">{{ row.time }}</div>
                <div class="cell" :style="span(4)">{{ row.name }}</div>
                <div class="cell">{{ row.waterLabel }}</div>
                <div class="cell right">{{ row.waterValue }}</div>
              </template>

              <div class="cell section" :style="span(1)">3. Lautering</div>
              <div class="cell label">Start</div>
              <div class="cell label">Finish</div>
              <div class="cell label" :style="span(3)">Name</div>
              <div class="cell label" :style="span(4)">Sugar content</div>
              <div class="cell label" :style="span(2)">Water</div>
              <template v-for="row in lauteringRows" :key="row.key">
                <div class="cell">{{ row.step }}</div>
                <div class="cell"></div>
                <div class="cell"></div>
                <div class="cell" :style="span(3)">{{ row.name }}</div>
                <div class="cell" :style="span(4)">{{ row.sugar }}</div>
                <div class="cell">{{ row.waterLabel }}</div>
                <div class="cell right">{{ row.waterValue }}</div>
              </template>

              <div class="cell section" :style="span(1)">4. Boilling</div>
              <div class="cell label">Start</div>
              <div class="cell label">Finish</div>
              <div class="cell label" :style="span(3)">Name</div>
              <div class="cell label" :style="span(4)">Ingredient Name / Amount / Time</div>
              <div class="cell label" :style="span(2)">Wort</div>
              <div class="cell">Boilling</div>
              <div class="cell"></div>
              <div class="cell"></div>
              <div class="cell" :style="span(3)"></div>
              <div class="cell" :style="span(4)">Before Boilling</div>
              <div class="cell">Amount</div>
              <div class="cell right">{{ model.brewing.boil.preAmount }}</div>
              <div class="cell" :style="span(6)">Adding</div>
              <div class="cell" :style="span(2)">Ingredient Name</div>
              <div class="cell">Amount</div>
              <div class="cell">Time</div>
              <div class="cell">Sugar content / Gravity</div>
              <div class="cell right">{{ model.brewing.boil.prePlato }}</div>
              <template v-for="row in boilHopRows" :key="row.key">
                <div class="cell" :style="span(6)"></div>
                <div class="cell" :style="span(2)">{{ row.name }}</div>
                <div class="cell center">{{ row.quantity }}</div>
                <div class="cell center">{{ row.timing }}</div>
                <div class="cell">pH</div>
                <div class="cell"></div>
              </template>
              <div class="cell" :style="span(10)">After Boilling</div>
              <div class="cell">Amount</div>
              <div class="cell right">{{ model.brewing.boil.postAmount }}</div>
              <div class="cell" :style="span(10)"></div>
              <div class="cell">Sugar content / Gravity</div>
              <div class="cell right">{{ model.brewing.boil.postPlato }}</div>

              <div class="cell section" :style="span(1)">5. Whirlpool</div>
              <div class="cell label">Start</div>
              <div class="cell label">Finish</div>
              <div class="cell label" :style="span(3)">Name</div>
              <div class="cell label" :style="span(6)">Ingredient Name / Amount / Time</div>
              <div class="cell">Whirlpooling</div>
              <div class="cell"></div>
              <div class="cell"></div>
              <div class="cell" :style="span(3)"></div>
              <div class="cell" :style="span(6)"></div>
              <div class="cell">Letting sit</div>
              <div class="cell"></div>
              <div class="cell"></div>
              <div class="cell" :style="span(3)"></div>
              <div class="cell" :style="span(2)">Adding</div>
              <div class="cell" :style="span(2)">Ingredient Name</div>
              <div class="cell">Amount</div>
              <div class="cell">Time</div>
              <template v-for="row in whirlpoolHopRows" :key="row.key">
                <div class="cell" :style="span(6)"></div>
                <div class="cell" :style="span(2)"></div>
                <div class="cell" :style="span(2)">{{ row.name }}</div>
                <div class="cell center">{{ row.quantity }}</div>
                <div class="cell center">{{ row.timing }}</div>
              </template>

              <div class="cell section" :style="span(1)">6. Cooling</div>
              <div class="cell label">Start</div>
              <div class="cell label">Finish</div>
              <div class="cell label" :style="span(3)">Name</div>
              <div class="cell label" :style="span(4)">Yeast</div>
              <div class="cell label" :style="span(2)">Fermenter</div>
              <div class="cell">Transfer to Tank</div>
              <div class="cell"></div>
              <div class="cell"></div>
              <div class="cell" :style="span(3)"></div>
              <div class="cell" :style="span(4)"></div>
              <div class="cell">Tank No.</div>
              <div class="cell"></div>
              <div class="cell" :style="span(10)"></div>
              <div class="cell">Scale</div>
              <div class="cell right">mm</div>
              <div class="cell" :style="span(10)"></div>
              <div class="cell">Amount</div>
              <div class="cell right">{{ model.actualYield ? `${model.actualYield} L` : 'L' }}</div>
              <div class="cell" :style="span(2)">Yeast</div>
              <div class="cell">Yeast Tank No.</div>
              <div class="cell" :style="span(3)">Name of Yeast</div>
              <div class="cell" :style="span(4)">Pitching amount</div>
              <div class="cell" :style="span(2)">Fermenter</div>
              <template v-for="row in coolingYeastRows" :key="row.key">
                <div class="cell" :style="span(2)"></div>
                <div class="cell"></div>
                <div class="cell" :style="span(3)">{{ row.name }}</div>
                <div class="cell" :style="span(4)">{{ row.quantity }}</div>
                <div class="cell">Missing</div>
                <div class="cell right">L</div>
              </template>

              <div class="cell section" :style="span(12)">Memo</div>
              <div class="cell memo" :style="span(12)">
                <div v-for="line in brewingMemoLines" :key="line">{{ line }}</div>
              </div>
            </div>
          </section>

          <section v-else class="sheet-page">
            <div class="sheet-grid sheet-grid-16">
              <div class="cell title" :style="span(5)">Fermentation Sheet</div>
              <div class="cell blank" :style="span(8)"></div>
              <div class="cell label center" :style="span(2)">Fermenter</div>
              <div class="cell label center">BBT</div>

              <div class="cell label" :style="span(2)">Batch No.</div>
              <div class="cell value" :style="span(4)">{{ model.batchCode }}</div>
              <div class="cell label" :style="span(2)">Beer Name</div>
              <div class="cell value" :style="span(5)">{{ model.productName }}</div>
              <div class="cell label" :style="span(2)">Tank No.</div>
              <div class="cell value"></div>

              <div class="cell label" :style="span(2)">Volume</div>
              <div class="cell value" :style="span(4)">{{ model.actualYield }} L ( mm )</div>
              <div class="cell notice" :style="span(10)">仕込み担当者の責任のもとレシピより発酵時の操作およびその条件をMemo欄に明瞭に記載し、発酵管理担当者へ口頭による説明も同時に実施すること</div>

              <div class="cell section" :style="span(16)">Fermentation</div>
              <div class="cell label" :style="span(2)">Date</div>
              <div class="cell label">Time</div>
              <div class="cell label">Sample</div>
              <div class="cell label" :style="span(3)">Tank Temp</div>
              <div class="cell label">Sample Temp</div>
              <div class="cell label" :style="span(3)">S.G.</div>
              <div class="cell label">Extract</div>
              <div class="cell label">pH</div>
              <div class="cell label">Name</div>
              <div class="cell label" :style="span(2)">Memo</div>
              <template v-for="row in fermentationDayRows" :key="row">
                <div class="cell" :style="span(2)">{{ row }}</div>
                <div class="cell center">:</div>
                <div class="cell">L</div>
                <div class="cell center" :style="span(3)">℃</div>
                <div class="cell center">℃</div>
                <div class="cell" :style="span(3)"></div>
                <div class="cell center">°P</div>
                <div class="cell"></div>
                <div class="cell"></div>
                <div class="cell" :style="span(2)"></div>
              </template>

              <div class="cell section" :style="span(2)">Yeast (酒母)</div>
              <div class="cell label">Date & Name</div>
              <div class="cell label">Amount</div>
              <div class="cell blank" :style="span(4)"></div>
              <div class="cell section" :style="span(8)">Additions</div>
              <div class="cell label" :style="span(2)">Disposal (廃棄)</div>
              <div class="cell" :style="span(2)">{{ firstFermentationMaterial.name }}</div>
              <div class="cell">{{ firstFermentationMaterial.quantity }}</div>
              <div class="cell blank" :style="span(3)"></div>
              <div class="cell label" :style="span(3)">Dry hop & Other</div>
              <div class="cell label" :style="span(3)">Name</div>
              <div class="cell label" :style="span(2)">Amount</div>
              <div class="cell label" :style="span(2)">Reclaming (回収)</div>
              <div class="cell">Yeast Tank No.</div>
              <div class="cell blank" :style="span(4)"></div>
              <template v-for="row in fermentationAdditionRows" :key="row.key">
                <div class="cell" :style="span(8)"></div>
                <div class="cell" :style="span(3)">{{ row.timing }}</div>
                <div class="cell" :style="span(3)">{{ row.name }}</div>
                <div class="cell" :style="span(2)">{{ row.quantity }}</div>
              </template>

              <div class="cell section" :style="span(2)">Beer (酒類)</div>
              <div class="cell label">Date & Name</div>
              <div class="cell label">Amount</div>
              <div class="cell blank" :style="span(12)"></div>
              <div class="cell label" :style="span(2)">Disposal (廃棄)</div>
              <div class="cell blank" :style="span(14)"></div>

              <div class="cell section" :style="span(16)">Transfer</div>
              <div class="cell label">Date</div>
              <div class="cell label" :style="span(2)">Name</div>
              <div class="cell label">Start</div>
              <div class="cell label" :style="span(4)">Finish</div>
              <div class="cell label">Target GV</div>
              <div class="cell label" :style="span(2)">Start Date</div>
              <div class="cell label">To Stone</div>
              <div class="cell label">Finish Date</div>
              <div class="cell label">Tank Pressure</div>
              <div class="cell label">GV by Cbox</div>
              <div class="cell label"></div>
              <div class="cell" :style="span(8)">Before Transfer / After Transfer</div>
              <div class="cell center">{{ model.targets.gv }}</div>
              <div class="cell" :style="span(2)"></div>
              <div class="cell center">MPa</div>
              <div class="cell"></div>
              <div class="cell center">MPa</div>
              <div class="cell"></div>
              <div class="cell"></div>
              <div class="cell">Before<br>Transfer</div>
              <div class="cell center">℃</div>
              <div class="cell center">L<br>( mm )</div>
              <div class="cell">Remaining</div>
              <div class="cell">Missing</div>
              <div class="cell" :style="span(3)"></div>
              <div class="cell">ABV Check</div>
              <div class="cell" :style="span(4)"></div>
              <div class="cell" :style="span(3)">Memo</div>
              <div class="cell">After<br>Transfer</div>
              <div class="cell center">℃</div>
              <div class="cell center">L<br>( mm )</div>
              <div class="cell center">L</div>
              <div class="cell center">L</div>
              <div class="cell" :style="span(3)"></div>
              <div class="cell">Date</div>
              <div class="cell" :style="span(2)">Sample</div>
              <div class="cell">ABV</div>
              <div class="cell center" :style="span(3)">{{ model.targets.abv }}</div>
              <div class="cell"></div>

              <div class="cell section" :style="span(16)">Sample Check</div>
              <div class="cell label">Date</div>
              <div class="cell label" :style="span(2)">Sample</div>
              <div class="cell label">Name 1</div>
              <div class="cell label" :style="span(7)">Comment 1</div>
              <div class="cell label">Name 2</div>
              <div class="cell label" :style="span(3)">Comment 2</div>
              <div class="cell label">Decision</div>
              <div class="cell" :style="span(3)">L</div>
              <div class="cell" :style="span(12)"></div>
              <div class="cell center">OK / NG</div>

              <div class="cell section" :style="span(4)">Filling</div>
              <div class="cell section center" :style="span(9)">↓ 充填前データ (at Tank) ↓</div>
              <div class="cell section center" :style="span(3)">※官能検査用など</div>
              <div class="cell label">Date</div>
              <div class="cell label">Name</div>
              <div class="cell label">Before Filling</div>
              <div class="cell label">Beer Temp</div>
              <div class="cell label" :style="span(3)">DO</div>
              <div class="cell label">GV</div>
              <div class="cell label" :style="span(3)">Filled Volume</div>
              <div class="cell label">KEG</div>
              <div class="cell label">CAN</div>
              <div class="cell label">Sample</div>
              <div class="cell label">Remaining</div>
              <div class="cell label">Missing</div>
              <div class="cell"></div>
              <div class="cell"></div>
              <div class="cell center">L</div>
              <div class="cell center">℃</div>
              <div class="cell center" :style="span(3)">ppb</div>
              <div class="cell"></div>
              <div class="cell center" :style="span(3)">L</div>
              <div class="cell"></div>
              <div class="cell"></div>
              <div class="cell"></div>
              <div class="cell center">L</div>
              <div class="cell center">L</div>
              <template v-for="row in fillingRows" :key="row.key">
                <div class="cell">{{ row.date }}</div>
                <div class="cell">{{ row.type }}</div>
                <div class="cell"></div>
                <div class="cell"></div>
                <div class="cell" :style="span(3)"></div>
                <div class="cell center">{{ model.targets.gv }}</div>
                <div class="cell right" :style="span(3)">{{ row.totalLineVolume }}</div>
                <div class="cell center">{{ row.packageInfo.includes('KEG') ? row.number : '' }}</div>
                <div class="cell center">{{ row.packageInfo.includes('CAN') ? row.number : '' }}</div>
                <div class="cell"></div>
                <div class="cell"></div>
                <div class="cell right">{{ row.loss }}</div>
              </template>
              <div class="cell section">Canning</div>
              <div class="cell" :style="span(7)"></div>
              <div class="cell" :style="span(8)">※From 詰口簿</div>
              <div class="cell">Tank Pres</div>
              <div class="cell" :style="span(2)">Filler 1</div>
              <div class="cell">Filler 2</div>
              <div class="cell" :style="span(4)">Filler 3</div>
              <div class="cell label" :style="span(8)">Memo</div>
              <div class="cell" :style="span(2)"></div>
              <div class="cell" :style="span(2)">Fill at Bottom</div>
              <div class="cell" :style="span(4)"></div>
              <div class="cell memo" :style="span(8)">
                <div v-for="line in fermentationMemoLines" :key="line">{{ line }}</div>
              </div>
              <div class="cell" :style="span(2)"></div>
              <div class="cell" :style="span(2)">Canning machine<br>check</div>
              <div class="cell" :style="span(12)"></div>
            </div>
          </section>
        </div>
        <div v-else class="mx-auto max-w-xl rounded border border-gray-200 bg-white px-4 py-8 text-center text-sm text-gray-500">
          {{ t('common.noData') }}
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { ZoomIn, ZoomOut } from 'lucide-vue-next'
import type {
  BrewingLedgerFillingPreviewRow,
  BrewingLedgerMashPreviewRow,
  BrewingLedgerMaterialPreviewRow,
  BrewingLedgerPreviewModel,
} from '@/lib/brewingLedgerExport'

const props = defineProps<{
  open: boolean
  model: BrewingLedgerPreviewModel | null
}>()

defineEmits<{
  close: []
}>()

type MaltWaterRow = {
  key: string
  checker: string
  malt: BrewingLedgerMaterialPreviewRow
  adjustment: BrewingLedgerMaterialPreviewRow
}

type MashingRow = BrewingLedgerMashPreviewRow & {
  name: string
  waterLabel: string
  waterValue: string
}

type LauteringRow = {
  key: string
  step: string
  name: string
  sugar: string
  waterLabel: string
  waterValue: string
}

const { t } = useI18n()
const activeSheet = ref<'brewing' | 'fermentation'>('brewing')
const DEFAULT_ZOOM = 0.75
const MIN_ZOOM = 0.5
const MAX_ZOOM = 1.25
const ZOOM_STEP = 0.1
const zoomLevel = ref(DEFAULT_ZOOM)

watch(() => props.open, (open) => {
  if (!open) return
  activeSheet.value = 'brewing'
  zoomLevel.value = DEFAULT_ZOOM
})

const emptyMaterialRow: BrewingLedgerMaterialPreviewRow = {
  key: 'empty',
  name: '',
  materialType: '',
  quantity: '',
  timing: '',
}

const previewSubtitle = computed(() => {
  if (!props.model) return ''
  return [props.model.batchCode, props.model.productName].filter(Boolean).join(' / ')
})
const zoomPercent = computed(() => `${Math.round(zoomLevel.value * 100)}%`)
const sheetZoomStyle = computed(() => ({
  zoom: String(zoomLevel.value),
}))

const maltRows = computed(() => padMaterialRows(props.model?.brewing.maltRows ?? [], 4, 'malt'))
const adjustmentRows = computed(() => padMaterialRows(props.model?.brewing.adjustmentRows ?? [], 4, 'adjustment'))
const boilHopRows = computed(() => padMaterialRows((props.model?.brewing.hopRows ?? []).slice(0, 5), 5, 'boil-hop'))
const whirlpoolHopRows = computed(() => padMaterialRows((props.model?.brewing.hopRows ?? []).slice(5, 10), 3, 'whirlpool-hop'))
const coolingYeastRows = computed(() => padMaterialRows(props.model?.brewing.yeastRows ?? [], 2, 'yeast'))
const fermentationAdditionRows = computed(() => padMaterialRows(props.model?.fermentation.materialRows ?? [], 3, 'fermentation-addition'))
const brewingMemoLines = computed(() => splitMemo(props.model?.brewing.fermentationMemo ?? ''))
const fermentationMemoLines = computed(() => splitMemo(props.model?.fermentation.memo ?? ''))
const fillingRows = computed(() => padFillingRows(props.model?.fermentation.fillingRows ?? [], 4))
const firstFermentationMaterial = computed(() => (props.model?.fermentation.materialRows ?? [])[0] ?? emptyMaterialRow)

const maltWaterRows = computed<MaltWaterRow[]>(() => {
  return Array.from({ length: 4 }, (_, index) => ({
    key: `malt-water-${index}`,
    checker: index === 0 ? 'Name' : '',
    malt: maltRows.value[index] ?? emptyMaterialRow,
    adjustment: adjustmentRows.value[index] ?? emptyMaterialRow,
  }))
})

const mashingRows = computed<MashingRow[]>(() => {
  const rows = padMashRows(props.model?.brewing.mashRows ?? [], 4)
  const water = props.model?.brewing.water
  const labels = ['Mash in', '1st Saccharification', '2nd Saccharification', 'Mash out']
  const waterRows = [
    { label: 'Amount', value: water?.mashing ?? '' },
    { label: 'pH', value: '' },
    { label: 'LacticAcid', value: '' },
    { label: '', value: '' },
  ]
  return rows.slice(0, 4).map((row, index) => ({
    ...row,
    label: labels[index] ?? row.label,
    name: '',
    waterLabel: waterRows[index]?.label ?? '',
    waterValue: waterRows[index]?.value ?? '',
  }))
})

const lauteringRows = computed<LauteringRow[]>(() => {
  const water = props.model?.brewing.water
  return [
    { key: 'transfer-from-mt', step: 'Transfer from MT', name: '', sugar: 'Sugar content', waterLabel: 'Amount (U/Plate)', waterValue: water?.underLtPlate ?? '' },
    { key: 'letting-sit', step: 'Letting sit', name: '', sugar: '1st wort', waterLabel: 'Amount (Pushing)', waterValue: '' },
    { key: 'circulation', step: 'Circulation', name: '', sugar: 'End of spage', waterLabel: 'Amount (Spage)', waterValue: water?.sparge ?? '' },
    { key: 'transfer-to-kw', step: 'Transfer to KW', name: '', sugar: '', waterLabel: '', waterValue: '' },
  ]
})

const fermentationDayRows = computed(() => [
  'Brewing',
  ...Array.from({ length: 17 }, (_, index) => `Day${index + 1}`),
])

function sheetButtonClass(sheet: 'brewing' | 'fermentation') {
  const base = 'rounded px-3 py-1.5'
  return activeSheet.value === sheet
    ? `${base} bg-blue-600 text-white`
    : `${base} text-gray-700 hover:bg-gray-100`
}

function zoomOut() {
  zoomLevel.value = clampZoom(zoomLevel.value - ZOOM_STEP)
}

function zoomIn() {
  zoomLevel.value = clampZoom(zoomLevel.value + ZOOM_STEP)
}

function resetZoom() {
  zoomLevel.value = 1
}

function clampZoom(value: number) {
  return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, Number(value.toFixed(2))))
}

function span(columns: number) {
  return {
    gridColumn: `span ${columns} / span ${columns}`,
  }
}

function padMaterialRows(rows: BrewingLedgerMaterialPreviewRow[], minLength: number, prefix: string) {
  const next = rows.slice()
  while (next.length < minLength) {
    next.push({
      key: `blank-${prefix}-${next.length}`,
      name: '',
      materialType: '',
      quantity: '',
      timing: '',
    })
  }
  return next
}

function padMashRows(rows: BrewingLedgerMashPreviewRow[], minLength: number) {
  const next = rows.slice()
  while (next.length < minLength) {
    next.push({
      key: `mash-${next.length + 1}`,
      label: `Step ${next.length + 1}`,
      temp: '',
      time: '',
    })
  }
  return next
}

function padFillingRows(rows: BrewingLedgerFillingPreviewRow[], minLength: number) {
  const next = rows.slice()
  while (next.length < minLength) {
    next.push({
      key: `blank-filling-${next.length}`,
      date: '',
      type: '',
      packageInfo: '',
      totalLineVolume: '',
      number: '',
      loss: '',
      memo: '',
    })
  }
  return next
}

function splitMemo(value: string) {
  return value.split(/\r?\n/).map((line) => line.trim()).filter(Boolean)
}
</script>

<style scoped>
.sheet-page {
  min-height: 760px;
}

.sheet-grid {
  display: grid;
  grid-auto-rows: minmax(24px, auto);
  border: 1px solid #111827;
  background: #fff;
}

.sheet-grid-12 {
  grid-template-columns: 92px 74px 74px repeat(3, 68px) repeat(4, 74px) 92px 70px;
}

.sheet-grid-16 {
  grid-template-columns: 62px 70px 80px 70px repeat(3, 62px) 76px repeat(3, 62px) 76px 70px 76px 76px 76px;
}

.cell {
  box-sizing: border-box;
  min-height: 24px;
  overflow-wrap: anywhere;
  background: #fff;
  outline: 1px solid #111827;
  outline-offset: -1px;
  padding: 4px 5px;
  vertical-align: top;
  white-space: pre-wrap;
}

.title {
  min-height: 36px;
  font-size: 16px;
  font-weight: 700;
  letter-spacing: 0;
}

.section,
.label {
  background: #e5e7eb;
  font-weight: 700;
}

.value {
  font-weight: 600;
}

.blank {
  background: #fff;
}

.notice {
  min-height: 48px;
  font-size: 11px;
}

.memo {
  min-height: 84px;
}

.center {
  text-align: center;
}

.right {
  text-align: right;
}
</style>
