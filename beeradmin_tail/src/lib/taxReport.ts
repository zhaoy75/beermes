import type { SupabaseClient } from '@supabase/supabase-js'
import type { TaxReportProfile } from '@/lib/taxReportProfile'
import {
  generateRLI0010_232,
  type RLI0010_232_ReductionTotals,
} from '@/lib/taxreportxml/RLI0010_232'
import { nonNegativeYen, taxAmountFromLiters, taxAmountFromMilliliters, truncateYen } from '@/lib/moneyFormat'
import { litersToMilliliters, millilitersToLiters } from '@/lib/volumeFormat'

export type JsonMap = Record<string, unknown>

export type TaxReportRowRole = 'detail' | 'kubun_summary' | 'category_summary' | 'grand_total'
export type TaxDeclarationType = 'on_time' | 'late' | 'amended'
export type TaxReportStatus = 'draft' | 'stale' | 'submitted' | 'approved' | 'voided'
export type TaxReportAmendmentReasonCode =
  | 'batch_added_deleted'
  | 'movement_rollback'
  | 'movement_added'
  | 'tax_info_correction'
  | 'other'
export type PriorCumulativeTaxAmountSource = 'calculated' | 'manual_override'

export type TaxReportFileType =
  | 'tax_report_xml'
  | 'tax_report_dispose_xml'
  | 'taxable_removal_excel'
  | 'non_taxable_removal_ledger_excel'
  | 'export_exempt_ledger_excel'
  | 'non_taxable_receipt_ledger_excel'
  | 'return_to_factory_ledger_excel'
  | 'legacy'

export interface TaxVolumeItem {
  key: string
  move_type: string
  tax_event: string | null
  categoryId: string
  categoryCode: string
  categoryName: string
  abv: number | null
  volume_l: number
  volume_ml?: number | null
  tax_rate: number | null
  row_role?: TaxReportRowRole | null
  kubun_code?: number | null
  non_taxable_volume_l?: number | null
  export_exempt_volume_l?: number | null
  taxable_volume_l?: number | null
  tax_amount?: number | null
  tax_attachment_form?: string | null
  reduced_tax_amount?: number | null
  disaster_compensation_amount?: number | null
  remarks?: string | null
  movement_at?: string | null
  removal_date?: string | null
  receipt_date?: string | null
  removal_temperature?: number | null
  receipt_temperature?: number | null
  receipt_abv?: number | null
  receipt_volume_l?: number | null
  receipt_volume_ml?: number | null
  volume_delta_ml?: number | null
  importer_address?: string | null
  importer_name?: string | null
  receipt_place_address?: string | null
  receipt_place_name?: string | null
  receipt_purpose?: string | null
  export_date?: string | null
  export_destination?: string | null
  export_customs_office?: string | null
  exporter_address?: string | null
  exporter_name?: string | null
  export_reference_notes?: string | null
}

export interface TaxReportComparisonItem {
  key: string
  move_type: string
  tax_event: string | null
  categoryId: string
  categoryCode: string
  categoryName: string
  abv: number | null
  tax_rate: number | null
  previous_volume_l: number
  current_volume_l: number
  delta_volume_l: number
  previous_volume_ml: number | null
  current_volume_ml: number | null
  delta_volume_ml: number | null
  previous_tax_amount: number
  current_tax_amount: number
  delta_tax_amount: number
  changed: boolean
}

export interface TaxReportStoredFile {
  fileName: string
  fileType: TaxReportFileType | string
  mimeType: string | null
  storageBucket: string | null
  storagePath: string | null
  size: number | null
  generatedAt: string | null
}

export interface GeneratedTaxReportFile {
  blob: Blob
  fileName: string
  fileType: TaxReportFileType
  generatedAt: string
  mimeType: string
}

export interface TaxReportRow {
  id: string
  tax_type: string
  tax_year: number
  tax_month: number
  status: string
  declaration_type: TaxDeclarationType
  declaration_reason: string | null
  amendment_reason_code: TaxReportAmendmentReasonCode | string | null
  allow_voided_comparison: boolean
  original_report_id: string | null
  previous_report_id: string | null
  amendment_no: number | null
  previous_confirmed_payable_tax_amount: number | null
  previous_confirmed_refund_tax_amount: number | null
  correction_delta_tax_amount: number | null
  prior_cumulative_tax_amount_calculated: number | null
  prior_cumulative_tax_amount_override: number | null
  prior_cumulative_tax_amount_source: PriorCumulativeTaxAmountSource
  prior_cumulative_tax_amount_notes: string | null
  prior_cumulative_tax_amount_updated_at: string | null
  prior_cumulative_tax_amount_updated_by: string | null
  total_tax_amount: number
  volume_breakdown: TaxVolumeItem[]
  comparison_breakdown: TaxReportComparisonItem[]
  report_files: TaxReportStoredFile[]
  attachment_files: string[]
  voided_at: string | null
  voided_by: string | null
  void_reason: string | null
  void_source: string | null
  created_at: string | null
  updated_at: string | null
}

export interface PriorCumulativeReportPeriod {
  taxYear: number
  taxMonth: number
  reportId: string
  declarationType: TaxDeclarationType
  amendmentNo: number | null
  totalTaxAmount: number
  priorCumulativeSource: PriorCumulativeTaxAmountSource
  priorCumulativeOverrideAmount: number | null
  cumulativeTaxAmount: number
}

export interface PriorCumulativeTaxAmountBreakdown {
  total: number
  periods: PriorCumulativeReportPeriod[]
}

const SUMMARY_DOC_TYPES = ['sale', 'tax_transfer', 'return', 'transfer'] as const
const DISPOSE_DOC_TYPES = ['waste'] as const
const DEFAULT_BUCKET = import.meta.env.VITE_TAX_REPORT_STORAGE_BUCKET || 'tax-report-files'
const LIA130_REDUCTION_CATEGORY = 'Ａ'
const LIA130_REDUCTION_RATE = 0.8
const MOVEMENT_TYPE_SORT_ORDER = [
  ...SUMMARY_DOC_TYPES,
  ...DISPOSE_DOC_TYPES,
  'production_receipt',
  'unknown',
] as const
const TAX_EVENT_SORT_ORDER = [
  'TAXABLE_REMOVAL',
  'NON_TAXABLE_REMOVAL',
  'EXPORT_EXEMPT',
  'RETURN_TO_FACTORY',
  'RETURN_TO_FACTORY_NON_TAXABLE',
  'NONE',
  'unknown',
] as const
const LIA110_EXCLUDED_TAX_EVENTS = new Set(['NONE', 'RETURN_TO_FACTORY_NON_TAXABLE'])

export function summaryItemsFromBreakdown(items: TaxVolumeItem[]) {
  return items.filter((item) => !isGeneratedTaxVolumeItem(item) && isSummaryDocType(item.move_type))
}

export function disposeItemsFromBreakdown(items: TaxVolumeItem[]) {
  return items.filter((item) => !isGeneratedTaxVolumeItem(item) && isDisposeDocType(item.move_type))
}

export function sortTaxVolumeItems(items: TaxVolumeItem[]) {
  const rankMap = new Map<string, number>(
    MOVEMENT_TYPE_SORT_ORDER.map((value, index) => [value, index]),
  )
  const taxEventRankMap = new Map<string, number>(
    TAX_EVENT_SORT_ORDER.map((value, index) => [value, index]),
  )

  return [...items].sort((a, b) => {
    const taxEventA = resolveTaxEvent(a.move_type, a.tax_event)
    const taxEventB = resolveTaxEvent(b.move_type, b.tax_event)
    const taxRankA = taxEventRankMap.get(taxEventA ?? 'unknown') ?? Number.MAX_SAFE_INTEGER
    const taxRankB = taxEventRankMap.get(taxEventB ?? 'unknown') ?? Number.MAX_SAFE_INTEGER
    if (taxRankA !== taxRankB) return taxRankA - taxRankB

    const rankA = rankMap.get(a.move_type) ?? Number.MAX_SAFE_INTEGER
    const rankB = rankMap.get(b.move_type) ?? Number.MAX_SAFE_INTEGER
    if (rankA !== rankB) return rankA - rankB

    if (a.categoryName !== b.categoryName) return a.categoryName.localeCompare(b.categoryName)
    if ((a.categoryCode ?? '') !== (b.categoryCode ?? '')) {
      return (a.categoryCode ?? '').localeCompare(b.categoryCode ?? '')
    }
    const abvResult = (a.abv ?? 0) - (b.abv ?? 0)
    if (abvResult !== 0) return abvResult

    return compareNullableFiniteNumbers(
      nullableFiniteNumber(a.tax_rate),
      nullableFiniteNumber(b.tax_rate),
    )
  })
}

export function calculateTaxAmount(
  moveType: string,
  volumeLiters: number | null | undefined,
  taxRate: number | null | undefined,
  taxEvent?: string | null,
) {
  return taxDirectionForMovement(moveType, taxEvent) * taxAmountFromLiters(volumeLiters, taxRate)
}

export function volumeMillilitersForItem(
  item: Pick<TaxVolumeItem, 'volume_l' | 'volume_ml'>,
) {
  if (Number.isFinite(item.volume_ml)) return Math.max(0, Math.round(Number(item.volume_ml)))
  return litersToMilliliters(item.volume_l) ?? 0
}

export function volumeLitersForItem(
  item: Pick<TaxVolumeItem, 'volume_l' | 'volume_ml'>,
) {
  return millilitersToLiters(volumeMillilitersForItem(item)) ?? 0
}

export function normalizeTaxEventValue(value: unknown) {
  if (typeof value !== 'string') return null
  const normalized = value.trim()
  return normalized ? normalized : null
}

export function legacyTaxEventForMoveType(moveType: string) {
  switch (moveType) {
    case 'sale':
      return 'TAXABLE_REMOVAL'
    case 'tax_transfer':
      return 'EXPORT_EXEMPT'
    case 'return':
      return 'RETURN_TO_FACTORY'
    case 'transfer':
    case 'waste':
      return 'NON_TAXABLE_REMOVAL'
    default:
      return null
  }
}

export function resolveTaxEvent(
  moveType: string,
  taxEvent?: unknown,
  taxDecisionCode?: unknown,
) {
  const resolvedTaxEvent = normalizeTaxEventValue(taxEvent)
  if (resolvedTaxEvent) return resolvedTaxEvent
  const resolvedTaxDecisionCode = normalizeTaxEventValue(taxDecisionCode)
  if (resolvedTaxDecisionCode) return resolvedTaxDecisionCode
  return legacyTaxEventForMoveType(moveType)
}

export function isTaxAffectingMoveType(value: string, taxEvent?: string | null) {
  return taxDirectionForMovement(value, taxEvent) !== 0
}

export function isReturnTaxEvent(moveType: string, taxEvent?: string | null) {
  return resolveTaxEvent(moveType, taxEvent) === 'RETURN_TO_FACTORY'
}

export function isReimportDeductionItem(item: TaxVolumeItem) {
  return normalizeAttachmentForm(item.tax_attachment_form) === 'LIA230' ||
    resolveTaxEvent(item.move_type, item.tax_event) === 'RETURN_TO_FACTORY_NON_TAXABLE'
}

export function isDisasterDeductionItem(item: TaxVolumeItem) {
  return normalizeAttachmentForm(item.tax_attachment_form) === 'LIA240' ||
    Number.isFinite(item.disaster_compensation_amount)
}

export function isNonTaxableRemovalItem(item: TaxVolumeItem) {
  return resolveTaxEvent(item.move_type, item.tax_event) === 'NON_TAXABLE_REMOVAL'
}

export function isGeneratedTaxVolumeItem(item: Pick<TaxVolumeItem, 'row_role'>) {
  const rowRole = item.row_role ?? 'detail'
  return rowRole !== 'detail'
}

export function isLia110DetailItem(item: TaxVolumeItem) {
  const taxEvent = resolveTaxEvent(item.move_type, item.tax_event)
  return (
    !isGeneratedTaxVolumeItem(item) &&
    isSummaryDocType(item.move_type) &&
    taxEvent !== 'RETURN_TO_FACTORY' &&
    !LIA110_EXCLUDED_TAX_EVENTS.has(taxEvent ?? '')
  )
}

export function lia110KubunCodeForItem(item: TaxVolumeItem) {
  if (Number.isFinite(item.kubun_code)) return Number(item.kubun_code)
  const rowRole = item.row_role ?? 'detail'
  if (rowRole === 'category_summary') return 8
  if (rowRole === 'grand_total') return 9

  const taxEvent = resolveTaxEvent(item.move_type, item.tax_event)
  if (taxEvent === 'TAXABLE_REMOVAL') return 1
  if (taxEvent === 'NON_TAXABLE_REMOVAL' || taxEvent === 'EXPORT_EXEMPT') return 0
  return 0
}

export function shouldIncludeLia110TaxRate(item: TaxVolumeItem) {
  const kubunCode = lia110KubunCodeForItem(item)
  return isGeneratedTaxVolumeItem(item) && kubunCode !== 8 && kubunCode !== 9
}

export function buildLia110ReportRows(items: TaxVolumeItem[]) {
  const detailRows = items
    .filter(isLia110DetailItem)
    .map((item) => createLia110DetailRow(item))
    .sort(compareLia110Rows)

  const categoryGroups = new Map<string, TaxVolumeItem[]>()
  detailRows.forEach((item) => {
    const key = categoryGroupKey(item)
    if (!categoryGroups.has(key)) categoryGroups.set(key, [])
    categoryGroups.get(key)?.push(item)
  })

  const rows: TaxVolumeItem[] = []
  let grandTaxableVolume = 0
  let grandTaxAmount = 0

  Array.from(categoryGroups.entries())
    .sort(([, leftRows], [, rightRows]) => compareCategoryRows(leftRows[0], rightRows[0]))
    .forEach(([categoryKey, categoryRows]) => {
      const kubunGroups = new Map<string, {
        kubunCode: number
        taxRate: number | null
        rows: TaxVolumeItem[]
      }>()
      categoryRows.forEach((item) => {
        const kubunCode = lia110KubunCodeForItem(item)
        const taxRate = nullableFiniteNumber(item.tax_rate)
        const groupKey = `${kubunCode}-${taxRateGroupKey(taxRate)}`
        if (!kubunGroups.has(groupKey)) {
          kubunGroups.set(groupKey, {
            kubunCode,
            taxRate,
            rows: [],
          })
        }
        kubunGroups.get(groupKey)?.rows.push(item)
      })

      let categoryTaxableVolume = 0
      let categoryTaxAmount = 0

      Array.from(kubunGroups.values())
        .sort((left, right) => {
          if (left.kubunCode !== right.kubunCode) return left.kubunCode - right.kubunCode
          return compareNullableFiniteNumbers(left.taxRate, right.taxRate)
        })
        .forEach(({ kubunCode, rows: groupRows }) => {
          groupRows.sort(compareLia110Rows)
          rows.push(...groupRows)
          const summaryRow = createKubunSummaryRow(categoryKey, kubunCode, groupRows)
          rows.push(summaryRow)
          categoryTaxableVolume += summaryRow.taxable_volume_l ?? 0
          categoryTaxAmount += summaryRow.tax_amount ?? 0
        })

      rows.push(createCategorySummaryRow(categoryKey, categoryRows[0], categoryTaxableVolume, categoryTaxAmount, categoryRows))
      grandTaxableVolume += categoryTaxableVolume
      grandTaxAmount += categoryTaxAmount
    })

  if (detailRows.length > 0) {
    rows.push(createGrandTotalRow(grandTaxableVolume, grandTaxAmount, detailRows))
  }

  return rows
}

function lia110StandardTaxAmount(summaryItems: TaxVolumeItem[]) {
  const grandTotal = summaryItems.find((item) => (item.row_role ?? 'detail') === 'grand_total')
  if (grandTotal && Number.isFinite(grandTotal.tax_amount)) {
    return nonNegativeYen(Number(grandTotal.tax_amount))
  }

  const categoryTotal = summaryItems
    .filter((item) => (item.row_role ?? 'detail') === 'category_summary')
    .reduce((sum, item) => sum + (Number.isFinite(item.tax_amount) ? Number(item.tax_amount) : 0), 0)

  if (categoryTotal > 0) return nonNegativeYen(categoryTotal)
  return nonNegativeYen(calculateTaxTotalAmount(summaryItems.filter(isLia110DetailItem)))
}

export function calculateTaxTotalAmount(
  items: Array<Pick<TaxVolumeItem, 'move_type' | 'tax_event' | 'volume_l' | 'tax_rate' | 'tax_amount'>>,
) {
  return items.reduce((sum, item) => sum + taxAmountForItem(item), 0)
}

export function buildLia220ReturnRows(items: TaxVolumeItem[]) {
  const groups = new Map<string, {
    categoryKey: string
    taxRate: number | null
    first: TaxVolumeItem
    detailGroups: Map<string, {
      abv: number | null
      first: TaxVolumeItem
      volumeMl: number
    }>
    volumeMl: number
  }>()

  items
    .filter((item) => !isGeneratedTaxVolumeItem(item) && isReturnTaxEvent(item.move_type, item.tax_event))
    .forEach((item) => {
      const detailRow = createLia220DetailRow(item)
      const categoryKey = lia220CategoryGroupKey(detailRow)
      const abv = nullableFiniteNumber(detailRow.abv)
      const taxRate = nullableFiniteNumber(detailRow.tax_rate)
      const key = [
        categoryKey,
        taxRateGroupKey(taxRate),
      ].join('|')
      if (!groups.has(key)) {
        groups.set(key, {
          categoryKey,
          taxRate,
          first: detailRow,
          detailGroups: new Map(),
          volumeMl: 0,
        })
      }

      const group = groups.get(key)
      if (!group) return
      const detailKey = numericGroupKey(abv)
      if (!group.detailGroups.has(detailKey)) {
        group.detailGroups.set(detailKey, {
          abv,
          first: detailRow,
          volumeMl: 0,
        })
      }
      const detailGroup = group.detailGroups.get(detailKey)
      if (!detailGroup) return
      const volumeMl = volumeMillilitersForItem(detailRow)
      detailGroup.volumeMl += volumeMl
      group.volumeMl += volumeMl
    })

  return Array.from(groups.values())
    .sort(compareLia220ReturnGroups)
    .flatMap((group) => {
      const detailRows = Array.from(group.detailGroups.values())
        .sort(compareLia220DetailGroups)
        .map((detailGroup) => createLia220DetailSubtotalRow(group, detailGroup))

      return [
        ...detailRows,
        createLia220TaxableSubtotalRow(group),
        createLia220DeductionTotalRow(group),
      ]
    })
}

export function buildTaxReductionPreview(options: {
  breakdown: TaxVolumeItem[]
  priorFiscalYearStandardTaxAmount: number
  priorFiscalYearStandardTaxAmountSource?: PriorCumulativeTaxAmountSource
}): RLI0010_232_ReductionTotals {
  const sourceBreakdown = options.breakdown.filter((item) => !isGeneratedTaxVolumeItem(item))
  const lia110DetailItems = sourceBreakdown.filter(isLia110DetailItem)
  const lia110SummaryItems = buildLia110ReportRows(lia110DetailItems)
  const returnItems = buildLia220ReturnRows(sourceBreakdown)
  const returnSubtotalItems = returnItems.filter(isLia220DeductionTotalRow)
  const currentMonthStandardTaxAmount = lia110StandardTaxAmount(lia110SummaryItems)
  const returnStandardTaxAmount = roundNonNegativeTax(Math.abs(calculateTaxTotalAmount(returnSubtotalItems)))

  return buildLia130ReductionTotals({
    priorFiscalYearStandardTaxAmount: options.priorFiscalYearStandardTaxAmount,
    priorFiscalYearStandardTaxAmountSource: options.priorFiscalYearStandardTaxAmountSource,
    currentMonthStandardTaxAmount,
    returnStandardTaxAmount,
  })
}

export function calculateStandardNetTaxAmount(items: TaxVolumeItem[]) {
  const sourceBreakdown = items.filter((item) => !isGeneratedTaxVolumeItem(item))
  if (sourceBreakdown.length > 0 && sourceBreakdown.every((item) => isDisposeDocType(item.move_type))) {
    return calculateTaxTotalAmount(sourceBreakdown)
  }

  const lia110SummaryItems = buildLia110ReportRows(sourceBreakdown.filter(isLia110DetailItem))
  const currentMonthStandardTaxAmount = lia110StandardTaxAmount(lia110SummaryItems)
  const returnSubtotalItems = buildLia220ReturnRows(sourceBreakdown).filter(isLia220DeductionTotalRow)
  const returnStandardTaxAmount = roundNonNegativeTax(Math.abs(calculateTaxTotalAmount(returnSubtotalItems)))
  return currentMonthStandardTaxAmount - returnStandardTaxAmount
}

export function priorFiscalYearReportPeriods(taxYear: number, taxMonth: number) {
  if (!Number.isFinite(taxYear) || !Number.isFinite(taxMonth) || taxMonth < 1 || taxMonth > 12) {
    return []
  }

  const startYear = taxMonth >= 4 ? taxYear : taxYear - 1
  const periods: Array<{ taxYear: number; taxMonth: number }> = []
  let year = startYear
  let month = 4

  while (year < taxYear || (year === taxYear && month < taxMonth)) {
    periods.push({ taxYear: year, taxMonth: month })
    month += 1
    if (month > 12) {
      month = 1
      year += 1
    }
  }

  return periods
}

export async function fetchPriorFiscalYearStandardTaxAmount(options: {
  supabase: SupabaseClient
  tenantId: string
  taxYear: number
  taxMonth: number
  excludeReportId?: string | null
}) {
  return (await fetchPriorFiscalYearStandardTaxBreakdown(options)).total
}

export async function fetchPriorFiscalYearStandardTaxBreakdown(options: {
  supabase: SupabaseClient
  tenantId: string
  taxYear: number
  taxMonth: number
  excludeReportId?: string | null
}): Promise<PriorCumulativeTaxAmountBreakdown> {
  const { supabase, tenantId, taxYear, taxMonth, excludeReportId } = options
  const periods = priorFiscalYearReportPeriods(taxYear, taxMonth)
  if (periods.length === 0) return { total: 0, periods: [] }

  const years = Array.from(new Set(periods.map((period) => period.taxYear)))
  const periodKeys = new Set(periods.map((period) => `${period.taxYear}-${period.taxMonth}`))
  const { data, error } = await supabase
    .from('tax_reports')
    .select('id, tax_year, tax_month, status, declaration_type, amendment_no, total_tax_amount, prior_cumulative_tax_amount_source, prior_cumulative_tax_amount_override, created_at, updated_at')
    .eq('tenant_id', tenantId)
    .eq('tax_type', 'monthly')
    .in('status', ['submitted', 'approved'])
    .in('tax_year', years)

  if (error) throw error

  const effectiveByPeriod = new Map<string, JsonMap>()
  ;(data ?? []).forEach((row) => {
    if (excludeReportId && String(row.id) === excludeReportId) return
    const key = `${Number(row.tax_year)}-${Number(row.tax_month)}`
    if (!periodKeys.has(key)) return
    const current = effectiveByPeriod.get(key)
    if (!current || compareEffectiveTaxReportRows(row as JsonMap, current) > 0) {
      effectiveByPeriod.set(key, row as JsonMap)
    }
  })

  let cumulativeTaxAmount = 0
  const selectedPeriods = Array.from(effectiveByPeriod.values())
    .map((row) => ({
      taxYear: Number(row.tax_year),
      taxMonth: Number(row.tax_month),
      reportId: String(row.id ?? ''),
      declarationType: normalizeDeclarationType(row.declaration_type),
      amendmentNo: toNullableNumber(row.amendment_no),
      totalTaxAmount: toFiniteNumber(row.total_tax_amount),
      priorCumulativeSource: normalizePriorCumulativeTaxAmountSource(row.prior_cumulative_tax_amount_source),
      priorCumulativeOverrideAmount: toNullableNumber(row.prior_cumulative_tax_amount_override),
    }))
    .sort((left, right) => (left.taxYear * 100 + left.taxMonth) - (right.taxYear * 100 + right.taxMonth))
    .map((row) => {
      if (row.priorCumulativeSource === 'manual_override' && row.priorCumulativeOverrideAmount != null) {
        cumulativeTaxAmount = nonNegativeYen(row.priorCumulativeOverrideAmount + row.totalTaxAmount)
      } else {
        cumulativeTaxAmount = nonNegativeYen(cumulativeTaxAmount + row.totalTaxAmount)
      }
      return {
        ...row,
        cumulativeTaxAmount,
      }
    })

  return {
    total: cumulativeTaxAmount,
    periods: selectedPeriods,
  }
}

function compareEffectiveTaxReportRows(left: JsonMap, right: JsonMap) {
  const leftAmended = normalizeDeclarationType(left.declaration_type) === 'amended' ? 1 : 0
  const rightAmended = normalizeDeclarationType(right.declaration_type) === 'amended' ? 1 : 0
  if (leftAmended !== rightAmended) return leftAmended - rightAmended

  const amendmentResult = toFiniteNumber(left.amendment_no) - toFiniteNumber(right.amendment_no)
  if (amendmentResult !== 0) return amendmentResult

  const leftUpdatedAt = Date.parse(String(left.updated_at ?? left.created_at ?? ''))
  const rightUpdatedAt = Date.parse(String(right.updated_at ?? right.created_at ?? ''))
  const leftTime = Number.isFinite(leftUpdatedAt) ? leftUpdatedAt : 0
  const rightTime = Number.isFinite(rightUpdatedAt) ? rightUpdatedAt : 0
  return leftTime - rightTime
}

export function isSummaryDocType(value: string): value is (typeof SUMMARY_DOC_TYPES)[number] {
  return (SUMMARY_DOC_TYPES as readonly string[]).includes(value)
}

export function isDisposeDocType(value: string): value is (typeof DISPOSE_DOC_TYPES)[number] {
  return (DISPOSE_DOC_TYPES as readonly string[]).includes(value)
}

export function parseFileList(text: string) {
  return text
    .split(/[\n,]/)
    .map((entry) => entry.trim())
    .filter(Boolean)
}

export function buildXmlFilename(taxType: string, taxYear: number, taxMonth: number) {
  const reiwa = taxYear >= 2019 ? `R${taxYear - 2018}年` : `${taxYear}年`
  if (taxType === 'yearly') {
    return `${reiwa}_納税申告.xtx`
  }
  return `${reiwa}${taxMonth}月_納税申告.xtx`
}

export function buildDisposeXmlFilename(taxType: string, taxYear: number, taxMonth: number) {
  return buildXmlFilename(taxType, taxYear, taxMonth).replace('.xtx', '_廃棄.xtx')
}

export function buildTaxableRemovalExcelFilename(taxYear: number, taxMonth: number) {
  const reiwa = taxYear >= 2019 ? `R${taxYear - 2018}年` : `${taxYear}年`
  return `${reiwa}${taxMonth}月_課税移出一覧表.xlsx`
}

export function isDisposeFilename(
  filename: string,
  row: Pick<TaxReportRow, 'tax_type' | 'tax_year' | 'tax_month'>,
) {
  const expectedDisposeName = buildDisposeXmlFilename(row.tax_type, row.tax_year, row.tax_month)
  return filename === expectedDisposeName || filename.includes('廃棄')
}

export function normalizeReport(row: JsonMap): TaxReportRow {
  const attachments = Array.isArray(row.attachment_files) ? row.attachment_files : []
  const breakdown = Array.isArray(row.volume_breakdown) ? row.volume_breakdown : []
  const storedTotalTaxAmount = Number(row.total_tax_amount ?? 0)
  const declarationType = normalizeDeclarationType(row.declaration_type)

  const normalizedBreakdown: TaxVolumeItem[] = breakdown
    .map((item: unknown, index: number) => {
      const record = item && typeof item === 'object' ? (item as JsonMap) : {}
      return {
        key: String(record.key ?? `${String(row.id ?? '')}-${index}`),
        move_type: String(record.move_type ?? record.moveType ?? record.doc_type ?? 'unknown'),
        tax_event: resolveTaxEvent(
          String(record.move_type ?? record.moveType ?? record.doc_type ?? 'unknown'),
          record.tax_event ?? record.taxEvent,
          record.tax_decision_code ?? record.taxDecisionCode,
        ),
        categoryId: String(record.categoryId ?? record.category_id ?? ''),
        categoryCode: String(record.categoryCode ?? record.category_code ?? ''),
        categoryName: String(record.categoryName ?? record.category_name ?? '—'),
        abv: typeof record.abv === 'number' ? record.abv : record.abv ? Number(record.abv) : null,
        volume_l:
          typeof record.volume_l === 'number'
            ? record.volume_l
            : record.volume_ml
              ? (millilitersToLiters(Number(record.volume_ml)) ?? 0)
              : Number(record.volume_l || 0),
        volume_ml:
          typeof record.volume_ml === 'number'
            ? record.volume_ml
            : record.volume_ml
              ? Number(record.volume_ml)
              : null,
        tax_rate:
          typeof record.tax_rate === 'number'
            ? record.tax_rate
            : record.tax_rate
              ? Number(record.tax_rate)
              : record.taxRate
                ? Number(record.taxRate)
                : null,
        tax_amount: toNullableNumber(record.tax_amount ?? record.taxAmount),
        tax_attachment_form: toNullableString(record.tax_attachment_form ?? record.taxAttachmentForm),
        reduced_tax_amount: toNullableNumber(record.reduced_tax_amount ?? record.reducedTaxAmount),
        disaster_compensation_amount: toNullableNumber(record.disaster_compensation_amount ?? record.disasterCompensationAmount),
        remarks: toNullableString(record.remarks ?? record.notes),
        movement_at: toNullableString(record.movement_at ?? record.movementAt),
        removal_date: toNullableString(record.removal_date ?? record.removalDate),
        receipt_date: toNullableString(record.receipt_date ?? record.receiptDate),
        removal_temperature: toNullableNumber(record.removal_temperature ?? record.removalTemperature),
        receipt_temperature: toNullableNumber(record.receipt_temperature ?? record.receiptTemperature),
        receipt_abv: toNullableNumber(record.receipt_abv ?? record.receiptAbv),
        receipt_volume_l: toNullableNumber(record.receipt_volume_l ?? record.receiptVolumeL),
        receipt_volume_ml: toNullableNumber(record.receipt_volume_ml ?? record.receiptVolumeMl),
        volume_delta_ml: toNullableNumber(record.volume_delta_ml ?? record.volumeDeltaMl),
        importer_address: toNullableString(record.importer_address ?? record.importerAddress),
        importer_name: toNullableString(record.importer_name ?? record.importerName),
        receipt_place_address: toNullableString(record.receipt_place_address ?? record.receiptPlaceAddress),
        receipt_place_name: toNullableString(record.receipt_place_name ?? record.receiptPlaceName),
        receipt_purpose: toNullableString(record.receipt_purpose ?? record.receiptPurpose),
        export_date: toNullableString(record.export_date ?? record.exportDate),
        export_destination: toNullableString(record.export_destination ?? record.exportDestination),
        export_customs_office: toNullableString(record.export_customs_office ?? record.exportCustomsOffice),
        exporter_address: toNullableString(record.exporter_address ?? record.exporterAddress),
        exporter_name: toNullableString(record.exporter_name ?? record.exporterName),
        export_reference_notes: toNullableString(record.export_reference_notes ?? record.exportReferenceNotes),
      }
    })
    .filter((item) => item.categoryId || item.categoryName)
  if (normalizedBreakdown.length > 0) {
    normalizeStoredBreakdownTaxRates(normalizedBreakdown, storedTotalTaxAmount)
  }

  const hasDerivedBreakdown = normalizedBreakdown.length > 0
  const hasTaxBasis = normalizedBreakdown.some(hasStoredOrCalculableTaxAmount)
  const hasMissingTaxBasis = normalizedBreakdown.some(hasTaxAffectingRowWithoutTaxBasis)

  return {
    id: String(row.id ?? ''),
    tax_type: toNullableString(row.tax_type) ?? 'monthly',
    tax_year: Number(row.tax_year),
    tax_month: row.tax_month ? Number(row.tax_month) : 0,
    status: toNullableString(row.status) ?? 'draft',
    declaration_type: declarationType,
    declaration_reason: toNullableString(row.declaration_reason),
    amendment_reason_code: toNullableString(row.amendment_reason_code),
    allow_voided_comparison: row.allow_voided_comparison === true || row.allow_voided_comparison === 'true',
    original_report_id: toNullableString(row.original_report_id),
    previous_report_id: toNullableString(row.previous_report_id),
    amendment_no: toNullableNumber(row.amendment_no),
    previous_confirmed_payable_tax_amount: toNullableNumber(row.previous_confirmed_payable_tax_amount),
    previous_confirmed_refund_tax_amount: toNullableNumber(row.previous_confirmed_refund_tax_amount),
    correction_delta_tax_amount: toNullableNumber(row.correction_delta_tax_amount),
    prior_cumulative_tax_amount_calculated: toNullableNumber(row.prior_cumulative_tax_amount_calculated),
    prior_cumulative_tax_amount_override: toNullableNumber(row.prior_cumulative_tax_amount_override),
    prior_cumulative_tax_amount_source: normalizePriorCumulativeTaxAmountSource(row.prior_cumulative_tax_amount_source),
    prior_cumulative_tax_amount_notes: toNullableString(row.prior_cumulative_tax_amount_notes),
    prior_cumulative_tax_amount_updated_at: toNullableString(row.prior_cumulative_tax_amount_updated_at),
    prior_cumulative_tax_amount_updated_by: toNullableString(row.prior_cumulative_tax_amount_updated_by),
    total_tax_amount: hasDerivedBreakdown && hasTaxBasis && !hasMissingTaxBasis
      ? calculateStandardNetTaxAmount(normalizedBreakdown)
      : storedTotalTaxAmount,
    volume_breakdown: normalizedBreakdown,
    comparison_breakdown: normalizeComparisonBreakdown(row.comparison_breakdown),
    report_files: normalizeStoredFiles(row.report_files),
    attachment_files: attachments.map((file: unknown) => String(file)),
    voided_at: toNullableString(row.voided_at),
    voided_by: toNullableString(row.voided_by),
    void_reason: toNullableString(row.void_reason),
    void_source: toNullableString(row.void_source),
    created_at: toNullableString(row.created_at),
    updated_at: toNullableString(row.updated_at),
  }
}

export function normalizeDeclarationType(value: unknown): TaxDeclarationType {
  return value === 'late' || value === 'amended' ? value : 'on_time'
}

export function normalizePriorCumulativeTaxAmountSource(value: unknown): PriorCumulativeTaxAmountSource {
  return value === 'manual_override' ? 'manual_override' : 'calculated'
}

export function declarationKubunCode(value: unknown) {
  const declarationType = normalizeDeclarationType(value)
  if (declarationType === 'late') return 2
  if (declarationType === 'amended') return 3
  return 1
}

export function normalizeComparisonBreakdown(value: unknown): TaxReportComparisonItem[] {
  if (!Array.isArray(value)) return []

  return value.map((item: unknown, index: number) => {
    const record = item && typeof item === 'object' ? (item as JsonMap) : {}
    return {
      key: String(record.key ?? `comparison-${index}`),
      move_type: String(record.move_type ?? record.moveType ?? 'unknown'),
      tax_event: normalizeTaxEventValue(record.tax_event ?? record.taxEvent),
      categoryId: String(record.categoryId ?? record.category_id ?? ''),
      categoryCode: String(record.categoryCode ?? record.category_code ?? ''),
      categoryName: String(record.categoryName ?? record.category_name ?? '—'),
      abv: toNullableNumber(record.abv),
      tax_rate: toNullableNumber(record.tax_rate ?? record.taxRate),
      previous_volume_l: toFiniteNumber(record.previous_volume_l ?? record.previousVolumeL),
      current_volume_l: toFiniteNumber(record.current_volume_l ?? record.currentVolumeL),
      delta_volume_l: toFiniteNumber(record.delta_volume_l ?? record.deltaVolumeL),
      previous_volume_ml: toNullableNumber(record.previous_volume_ml ?? record.previousVolumeMl),
      current_volume_ml: toNullableNumber(record.current_volume_ml ?? record.currentVolumeMl),
      delta_volume_ml: toNullableNumber(record.delta_volume_ml ?? record.deltaVolumeMl),
      previous_tax_amount: toFiniteNumber(record.previous_tax_amount ?? record.previousTaxAmount),
      current_tax_amount: toFiniteNumber(record.current_tax_amount ?? record.currentTaxAmount),
      delta_tax_amount: toFiniteNumber(record.delta_tax_amount ?? record.deltaTaxAmount),
      changed: Boolean(record.changed),
    }
  })
}

export function normalizeStoredFiles(value: unknown): TaxReportStoredFile[] {
  if (!Array.isArray(value)) return []

  return value
    .map((item) => normalizeStoredFile(item))
    .filter((item): item is TaxReportStoredFile => item !== null)
}

export function normalizeStoredFile(value: unknown): TaxReportStoredFile | null {
  if (typeof value === 'string') {
    const fileName = value.trim()
    if (!fileName) return null
    return {
      fileName,
      fileType: inferStoredFileType(fileName),
      mimeType: inferMimeType(fileName),
      storageBucket: null,
      storagePath: null,
      size: null,
      generatedAt: null,
    }
  }

  if (!value || typeof value !== 'object') return null
  const record = value as JsonMap
  const fileName = toNullableString(record.fileName ?? record.filename)
  if (!fileName) return null

  return {
    fileName,
    fileType: toNullableString(record.fileType) ?? inferStoredFileType(fileName),
    mimeType: toNullableString(record.mimeType) ?? inferMimeType(fileName),
    storageBucket: toNullableString(record.storageBucket),
    storagePath: toNullableString(record.storagePath),
    size: toNullableNumber(record.size),
    generatedAt: toNullableString(record.generatedAt),
  }
}

export function inferStoredFileType(fileName: string): TaxReportFileType {
  if (fileName.includes('未納税移出帳')) return 'non_taxable_removal_ledger_excel'
  if (fileName.includes('輸出免税帳')) return 'export_exempt_ledger_excel'
  if (fileName.includes('未納税移入帳')) return 'non_taxable_receipt_ledger_excel'
  if (fileName.includes('戻入帳')) return 'return_to_factory_ledger_excel'
  if (fileName.includes('課税移出一覧表') || fileName.toLowerCase().endsWith('.xlsx')) {
    return 'taxable_removal_excel'
  }
  if (fileName.includes('廃棄')) return 'tax_report_dispose_xml'
  if (fileName.toLowerCase().endsWith('.xtx') || fileName.toLowerCase().endsWith('.xml')) {
    return 'tax_report_xml'
  }
  return 'legacy'
}

export function inferMimeType(fileName: string) {
  const lower = fileName.toLowerCase()
  if (lower.endsWith('.xlsx')) {
    return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
  }
  if (lower.endsWith('.xtx') || lower.endsWith('.xml')) {
    return 'application/xml'
  }
  return 'application/octet-stream'
}

function createLia110DetailRow(item: TaxVolumeItem): TaxVolumeItem {
  const taxEvent = resolveTaxEvent(item.move_type, item.tax_event)
  const volume = volumeLitersForItem(item)
  const kubunCode = lia110KubunCodeForItem(item)
  return {
    ...item,
    row_role: 'detail',
    kubun_code: kubunCode,
    tax_event: taxEvent,
    non_taxable_volume_l: taxEvent === 'NON_TAXABLE_REMOVAL' ? volume : 0,
    export_exempt_volume_l: taxEvent === 'EXPORT_EXEMPT' ? volume : 0,
    taxable_volume_l: taxEvent === 'TAXABLE_REMOVAL' ? volume : 0,
    tax_amount: 0,
  }
}

function createLegacyDisposeLia110Row(item: TaxVolumeItem): TaxVolumeItem {
  const volume = finiteNumber(item.volume_l)
  return {
    ...item,
    row_role: 'detail',
    kubun_code: 9,
    non_taxable_volume_l: volume,
    export_exempt_volume_l: 0,
    taxable_volume_l: 0,
    tax_amount: 0,
  }
}

function createLia220DetailRow(item: TaxVolumeItem): TaxVolumeItem {
  return {
    ...item,
    tax_event: 'RETURN_TO_FACTORY',
    row_role: 'detail',
    kubun_code: 1,
    tax_amount: 0,
  }
}

function normalizeAttachmentForm(value: unknown) {
  if (typeof value !== 'string') return null
  const normalized = value.trim().toUpperCase()
  return normalized || null
}

function createLia220DetailSubtotalRow(
  group: {
    categoryKey: string
    taxRate: number | null
  },
  detailGroup: {
    abv: number | null
    first: TaxVolumeItem
    volumeMl: number
  },
): TaxVolumeItem {
  return {
    ...detailGroup.first,
    key: `lia220-detail-${group.categoryKey}-${taxRateGroupKey(group.taxRate)}-${numericGroupKey(detailGroup.abv)}`,
    tax_event: 'RETURN_TO_FACTORY',
    abv: detailGroup.abv,
    volume_l: millilitersToLiters(detailGroup.volumeMl) ?? 0,
    volume_ml: detailGroup.volumeMl,
    tax_rate: null,
    row_role: 'detail',
    kubun_code: 1,
    tax_amount: 0,
  }
}

function createLia220TaxableSubtotalRow(group: {
  categoryKey: string
  taxRate: number | null
  first: TaxVolumeItem
  volumeMl: number
}): TaxVolumeItem {
  const taxAmount = group.taxRate == null
    ? 0
    : taxAmountFromMilliliters(group.volumeMl, group.taxRate)
  return {
    ...group.first,
    key: `lia220-taxable-subtotal-${group.categoryKey}-${taxRateGroupKey(group.taxRate)}`,
    tax_event: 'RETURN_TO_FACTORY',
    abv: null,
    volume_l: millilitersToLiters(group.volumeMl) ?? 0,
    volume_ml: group.volumeMl,
    tax_rate: group.taxRate,
    row_role: 'kubun_summary',
    kubun_code: 1,
    tax_amount: nonNegativeYen(taxAmount),
  }
}

function createLia220DeductionTotalRow(group: {
  categoryKey: string
  taxRate: number | null
  first: TaxVolumeItem
  volumeMl: number
}): TaxVolumeItem {
  const taxableSubtotal = createLia220TaxableSubtotalRow(group)
  return {
    ...taxableSubtotal,
    key: `lia220-deduction-total-${group.categoryKey}-${taxRateGroupKey(group.taxRate)}`,
    tax_rate: null,
    kubun_code: 7,
  }
}

function createKubunSummaryRow(
  categoryKey: string,
  kubunCode: number,
  rows: TaxVolumeItem[],
): TaxVolumeItem {
  const first = rows[0]
  const totalVolume = sumNumbers(rows.map((item) => item.volume_l))
  const nonTaxableVolume = sumNumbers(rows.map((item) => item.non_taxable_volume_l))
  const exportExemptVolume = sumNumbers(rows.map((item) => item.export_exempt_volume_l))
  const taxableVolume = sumNumbers(rows.map((item) => item.taxable_volume_l))
  const taxAmount = lia110SummaryTaxAmountForRows(rows)
  const taxRate = sharedTaxRate(rows)

  return {
    key: `${categoryKey}-kubun-${kubunCode}-${taxRateGroupKey(taxRate)}-summary`,
    move_type: first?.move_type ?? 'summary',
    tax_event: kubunCode === 1 ? 'TAXABLE_REMOVAL' : null,
    categoryId: first?.categoryId ?? '',
    categoryCode: first?.categoryCode ?? '',
    categoryName: first?.categoryName ?? '—',
    abv: null,
    volume_l: kubunCode === 1 ? taxableVolume : totalVolume,
    tax_rate: taxRate,
    row_role: 'kubun_summary',
    kubun_code: kubunCode,
    non_taxable_volume_l: nonTaxableVolume,
    export_exempt_volume_l: exportExemptVolume,
    taxable_volume_l: taxableVolume,
    tax_amount: nonNegativeYen(taxAmount),
    volume_ml: litersToMilliliters(kubunCode === 1 ? taxableVolume : totalVolume),
  }
}

function lia110SummaryTaxAmountForRows(rows: TaxVolumeItem[]) {
  const taxGroups = new Map<string, { taxRate: number; volumeMl: number }>()

  rows.forEach((item) => {
    const taxableVolume = finiteNumber(item.taxable_volume_l)
    const taxRate = nullableFiniteNumber(item.tax_rate)
    if (taxableVolume <= 0 || taxRate == null) return
    const key = taxRateGroupKey(taxRate)
    if (!taxGroups.has(key)) {
      taxGroups.set(key, { taxRate, volumeMl: 0 })
    }
    const group = taxGroups.get(key)
    if (!group) return
    group.volumeMl += litersToMilliliters(taxableVolume) ?? 0
  })

  return Array.from(taxGroups.values()).reduce((sum, group) => {
    return sum + taxAmountFromMilliliters(group.volumeMl, group.taxRate)
  }, 0)
}

function lia110SummaryTaxRateForRows(rows: TaxVolumeItem[], taxAmount: number, taxableVolume: number) {
  const sharedRate = sharedTaxRate(rows)
  if (sharedRate != null) return sharedRate
  if (taxableVolume <= 0 || taxAmount <= 0) return null
  return nonNegativeYen((taxAmount * 1000) / taxableVolume)
}

function createCategorySummaryRow(
  categoryKey: string,
  first: TaxVolumeItem | undefined,
  taxableVolume: number,
  taxAmount: number,
  rows: TaxVolumeItem[],
): TaxVolumeItem {
  return {
    key: `${categoryKey}-category-summary`,
    move_type: 'summary',
    tax_event: 'TAXABLE_REMOVAL',
    categoryId: first?.categoryId ?? '',
    categoryCode: first?.categoryCode ?? '',
    categoryName: first?.categoryName ?? '—',
    abv: null,
    volume_l: taxableVolume,
    tax_rate: lia110SummaryTaxRateForRows(rows, taxAmount, taxableVolume),
    row_role: 'category_summary',
    kubun_code: 8,
    non_taxable_volume_l: 0,
    export_exempt_volume_l: 0,
    taxable_volume_l: taxableVolume,
    tax_amount: nonNegativeYen(taxAmount),
    volume_ml: litersToMilliliters(taxableVolume),
  }
}

function createGrandTotalRow(taxableVolume: number, taxAmount: number, rows: TaxVolumeItem[]): TaxVolumeItem {
  return {
    key: 'all-liquor-grand-total',
    move_type: 'summary',
    tax_event: 'TAXABLE_REMOVAL',
    categoryId: '__all__',
    categoryCode: '000',
    categoryName: '全酒類',
    abv: null,
    volume_l: taxableVolume,
    tax_rate: lia110SummaryTaxRateForRows(rows, taxAmount, taxableVolume),
    row_role: 'grand_total',
    kubun_code: 9,
    non_taxable_volume_l: 0,
    export_exempt_volume_l: 0,
    taxable_volume_l: taxableVolume,
    tax_amount: nonNegativeYen(taxAmount),
    volume_ml: litersToMilliliters(taxableVolume),
  }
}

function categoryGroupKey(item: TaxVolumeItem) {
  return `${item.categoryId || item.categoryCode || item.categoryName || 'unknown'}`
}

function lia220CategoryGroupKey(item: TaxVolumeItem) {
  return [
    item.categoryId || '',
    item.categoryCode || '',
    item.categoryName || '',
  ].join('::') || 'unknown'
}

function compareLia220ReturnGroups(
  left: { first: TaxVolumeItem; taxRate: number | null },
  right: { first: TaxVolumeItem; taxRate: number | null },
) {
  const categoryResult = compareCategoryRows(left.first, right.first)
  if (categoryResult !== 0) return categoryResult

  return compareNullableFiniteNumbers(
    left.taxRate,
    right.taxRate,
  )
}

function compareLia220DetailGroups(
  left: { first: TaxVolumeItem; abv: number | null },
  right: { first: TaxVolumeItem; abv: number | null },
) {
  const categoryResult = compareCategoryRows(left.first, right.first)
  if (categoryResult !== 0) return categoryResult

  const leftAbv = Number.isFinite(left.abv) ? Number(left.abv) : Number.NEGATIVE_INFINITY
  const rightAbv = Number.isFinite(right.abv) ? Number(right.abv) : Number.NEGATIVE_INFINITY
  return rightAbv - leftAbv
}

function isLia220DeductionTotalRow(item: Pick<TaxVolumeItem, 'kubun_code' | 'row_role'>) {
  return isGeneratedTaxVolumeItem(item) && Number(item.kubun_code) === 7
}

function compareLia110Rows(left: TaxVolumeItem, right: TaxVolumeItem) {
  const categoryResult = compareCategoryRows(left, right)
  if (categoryResult !== 0) return categoryResult

  const kubunResult = lia110KubunCodeForItem(left) - lia110KubunCodeForItem(right)
  if (kubunResult !== 0) return kubunResult

  const taxRateResult = compareNullableFiniteNumbers(
    nullableFiniteNumber(left.tax_rate),
    nullableFiniteNumber(right.tax_rate),
  )
  if (taxRateResult !== 0) return taxRateResult

  const leftAbv = Number.isFinite(left.abv) ? Number(left.abv) : Number.NEGATIVE_INFINITY
  const rightAbv = Number.isFinite(right.abv) ? Number(right.abv) : Number.NEGATIVE_INFINITY
  if (leftAbv !== rightAbv) return rightAbv - leftAbv

  return String(left.tax_event ?? '').localeCompare(String(right.tax_event ?? ''))
}

function compareCategoryRows(left: TaxVolumeItem | undefined, right: TaxVolumeItem | undefined) {
  const leftCode = left?.categoryCode ?? ''
  const rightCode = right?.categoryCode ?? ''
  if (leftCode !== rightCode) return leftCode.localeCompare(rightCode)

  const leftName = left?.categoryName ?? ''
  const rightName = right?.categoryName ?? ''
  if (leftName !== rightName) return leftName.localeCompare(rightName)

  return (left?.categoryId ?? '').localeCompare(right?.categoryId ?? '')
}

function taxRateGroupKey(value: number | null | undefined) {
  return numericGroupKey(value)
}

function numericGroupKey(value: number | null | undefined) {
  const numeric = nullableFiniteNumber(value)
  if (numeric == null) return 'missing'
  if (Number.isInteger(numeric)) return String(numeric)
  return trimNumericString(numeric)
}

function sharedTaxRate(rows: TaxVolumeItem[]) {
  const firstRate = nullableFiniteNumber(rows[0]?.tax_rate)
  if (firstRate == null) return null
  return rows.every((item) => nullableFiniteNumber(item.tax_rate) === firstRate) ? firstRate : null
}

function compareNullableFiniteNumbers(left: number | null, right: number | null) {
  if (left == null && right == null) return 0
  if (left == null) return 1
  if (right == null) return -1
  return left - right
}

function nullableFiniteNumber(value: number | null | undefined) {
  return Number.isFinite(value) ? Number(value) : null
}

function trimNumericString(value: number) {
  return trimTrailingZeros(value.toFixed(12))
}

function trimTrailingZeros(value: string) {
  return value.replace(/\.?0+$/, '')
}

function sumNumbers(values: Array<number | null | undefined>): number {
  return values.reduce<number>((sum, value) => sum + finiteNumber(value), 0)
}

function finiteNumber(value: number | null | undefined) {
  return Number.isFinite(value) ? Number(value) : 0
}

function buildLia130ReductionTotals(options: {
  priorFiscalYearStandardTaxAmount: number
  priorFiscalYearStandardTaxAmountSource?: PriorCumulativeTaxAmountSource
  currentMonthStandardTaxAmount: number
  returnStandardTaxAmount: number
  reimportDeductionTaxAmount?: number
  disasterDeductionTaxAmount?: number
}): RLI0010_232_ReductionTotals {
  const priorFiscalYearStandardTaxAmount = roundNonNegativeTax(options.priorFiscalYearStandardTaxAmount)
  const currentMonthStandardTaxAmount = roundNonNegativeTax(options.currentMonthStandardTaxAmount)
  const returnStandardTaxAmount = roundNonNegativeTax(options.returnStandardTaxAmount)
  const reimportDeductionTaxAmount = roundNonNegativeTax(options.reimportDeductionTaxAmount ?? 0)
  const disasterDeductionTaxAmount = roundNonNegativeTax(options.disasterDeductionTaxAmount ?? 0)
  const netStandardTaxAmount = roundNonNegativeTax(currentMonthStandardTaxAmount - returnStandardTaxAmount)
  const cumulativeBeforeReturnStandardTaxAmount = roundNonNegativeTax(
    priorFiscalYearStandardTaxAmount + currentMonthStandardTaxAmount,
  )
  const cumulativeAfterReturnStandardTaxAmount = roundNonNegativeTax(
    cumulativeBeforeReturnStandardTaxAmount - returnStandardTaxAmount,
  )
  const currentMonthReducedTaxAmount = reducedTaxAmount(currentMonthStandardTaxAmount)
  const returnReducedTaxAmount = reducedTaxAmount(returnStandardTaxAmount)
  const netReducedTaxAmount = roundNonNegativeTax(currentMonthReducedTaxAmount - returnReducedTaxAmount)

  return {
    included: true,
    priorFiscalYearStandardTaxAmount,
    priorFiscalYearStandardTaxAmountSource: options.priorFiscalYearStandardTaxAmountSource,
    currentMonthStandardTaxAmount,
    currentMonthReducedTaxAmount,
    returnStandardTaxAmount,
    returnReducedTaxAmount,
    netStandardTaxAmount,
    netReducedTaxAmount,
    reimportDeductionTaxAmount,
    disasterDeductionTaxAmount,
    finalTaxAmount: roundNonNegativeTax(netReducedTaxAmount - reimportDeductionTaxAmount - disasterDeductionTaxAmount),
    cumulativeBeforeReturnStandardTaxAmount,
    cumulativeAfterReturnStandardTaxAmount,
    category: LIA130_REDUCTION_CATEGORY,
    rate: LIA130_REDUCTION_RATE,
  }
}

function reducedTaxAmount(value: number) {
  return nonNegativeYen(roundNonNegativeTax(value) * LIA130_REDUCTION_RATE)
}

function roundNonNegativeTax(value: number) {
  return nonNegativeYen(Number.isFinite(value) ? value : 0)
}

export async function buildXmlPayload(options: {
  taxType: string
  taxYear: number
  taxMonth: number
  declarationType?: TaxDeclarationType | string
  declarationReason?: string | null
  previousConfirmedPayableTaxAmount?: number | null
  previousConfirmedRefundTaxAmount?: number | null
  breakdown: TaxVolumeItem[]
  profile: TaxReportProfile
  tenantId: string
  tenantName: string
  priorFiscalYearStandardTaxAmount?: number
  priorFiscalYearStandardTaxAmountSource?: PriorCumulativeTaxAmountSource
  includeLia130?: boolean
}) {
  const {
    taxType,
    taxYear,
    taxMonth,
    declarationType = 'on_time',
    declarationReason = null,
    previousConfirmedPayableTaxAmount = null,
    previousConfirmedRefundTaxAmount = null,
    breakdown,
    profile,
    tenantId,
    tenantName,
    priorFiscalYearStandardTaxAmount = 0,
    priorFiscalYearStandardTaxAmountSource = 'calculated',
    includeLia130 = true,
  } = options
  if (taxType !== 'monthly') {
    throw new Error('UNSUPPORTED_TAX_TYPE')
  }
  const sourceBreakdown = breakdown.filter((item) => !isGeneratedTaxVolumeItem(item))
  const disposeOnly = sourceBreakdown.length > 0 && sourceBreakdown.every((item) => isDisposeDocType(item.move_type))
  const lia110DetailItems = sourceBreakdown.filter(isLia110DetailItem)
  const summaryItems = disposeOnly
    ? sourceBreakdown.map((item) => createLegacyDisposeLia110Row(item))
    : buildLia110ReportRows(lia110DetailItems)
  const returnItems = disposeOnly
    ? []
    : buildLia220ReturnRows(sourceBreakdown)
  const returnSubtotalItems = returnItems.filter(isLia220DeductionTotalRow)
  const reimportDeductionItems = disposeOnly
    ? []
    : sourceBreakdown.filter(isReimportDeductionItem)
  const disasterDeductionItems = sourceBreakdown.filter(isDisasterDeductionItem)
  const nonTaxableRemovalItems = disposeOnly
    ? []
    : sourceBreakdown.filter(isNonTaxableRemovalItem)
  const exportExemptItems = disposeOnly
    ? []
    : sourceBreakdown.filter((item) => resolveTaxEvent(item.move_type, item.tax_event) === 'EXPORT_EXEMPT')
  const currentMonthStandardTaxAmount = disposeOnly
    ? roundNonNegativeTax(calculateTaxTotalAmount(lia110DetailItems))
    : lia110StandardTaxAmount(summaryItems)
  const returnStandardTaxAmount = roundNonNegativeTax(Math.abs(calculateTaxTotalAmount(returnSubtotalItems)))
  const reimportDeductionTaxAmount = calculateDeductionTotalAmount(reimportDeductionItems)
  const disasterDeductionTaxAmount = calculateDisasterDeductionTotalAmount(disasterDeductionItems)
  const rawNetStandardTaxAmount = currentMonthStandardTaxAmount - returnStandardTaxAmount
  const netStandardTaxAmount = roundNonNegativeTax(rawNetStandardTaxAmount)
  const rawTotalTaxAmount = disposeOnly ? calculateTaxTotalAmount(sourceBreakdown) : rawNetStandardTaxAmount
  const reduction = !disposeOnly && includeLia130
    ? buildLia130ReductionTotals({
        priorFiscalYearStandardTaxAmount,
        priorFiscalYearStandardTaxAmountSource,
        currentMonthStandardTaxAmount,
        returnStandardTaxAmount,
        reimportDeductionTaxAmount,
        disasterDeductionTaxAmount,
      })
    : undefined
  const totalTaxAmount = reduction?.finalTaxAmount ??
    nonNegativeYen(rawTotalTaxAmount - reimportDeductionTaxAmount - disasterDeductionTaxAmount)
  const roundedDownAmount = totalTaxAmount > 0 ? totalTaxAmount % 100 : 0
  const payableTaxAmount = Math.max(0, totalTaxAmount - roundedDownAmount)
  const refundableTaxAmount = Math.max(0, truncateYen(rawTotalTaxAmount < 0 ? Math.abs(rawTotalTaxAmount) : 0))
  const generatedAt = new Date().toISOString()
  const normalizedDeclarationType = normalizeDeclarationType(declarationType)
  const amendedPayableTaxAmount = normalizedDeclarationType === 'amended'
    ? nonNegativeYen(previousConfirmedPayableTaxAmount ?? 0)
    : undefined
  const amendedRefundableTaxAmount = normalizedDeclarationType === 'amended'
    ? nonNegativeYen(previousConfirmedRefundTaxAmount ?? 0)
    : undefined
  const netPayableTaxAmount = normalizedDeclarationType === 'amended'
    ? Math.max(0, payableTaxAmount - (amendedPayableTaxAmount ?? 0) + (amendedRefundableTaxAmount ?? 0))
    : payableTaxAmount

  const result = await generateRLI0010_232({
    input: {
      report: {
        taxType: 'monthly',
        taxYear,
        taxMonth,
        declarationType: normalizedDeclarationType,
        declarationReason,
        generatedAt,
      },
      tenant: {
        tenantId,
        tenantName,
      },
      profile,
      totals: {
        currentMonthStandardTaxAmount,
        returnStandardTaxAmount,
        reimportDeductionTaxAmount,
        disasterDeductionTaxAmount,
        netStandardTaxAmount,
        totalTaxAmount,
        refundableTaxAmount,
        roundedDownAmount,
        payableTaxAmount,
        amendedRefundableTaxAmount,
        amendedPayableTaxAmount,
        netPayableTaxAmount,
        reduction,
      },
      breakdown: {
        summary: summaryItems,
        returns: returnItems,
        reimportDeductions: reimportDeductionItems,
        disasterDeductions: disasterDeductionItems,
        nonTaxableRemovals: nonTaxableRemovalItems,
        exportExempt: exportExemptItems,
      },
      attachments: [],
    },
  })

  return result.xml
}

function calculateDeductionTotalAmount(items: TaxVolumeItem[]) {
  return roundNonNegativeTax(sumNumbers(items.map((item) => deductionTaxAmountForItem(item))))
}

function calculateDisasterDeductionTotalAmount(items: TaxVolumeItem[]) {
  return roundNonNegativeTax(sumNumbers(items.map((item) => {
    if (Number.isFinite(item.disaster_compensation_amount)) {
      return Number(item.disaster_compensation_amount)
    }
    return deductionTaxAmountForItem(item)
  })))
}

function deductionTaxAmountForItem(item: TaxVolumeItem) {
  if (Number.isFinite(item.reduced_tax_amount)) return Math.abs(Number(item.reduced_tax_amount))
  if (Number.isFinite(item.tax_amount)) return Math.abs(Number(item.tax_amount))
  return taxAmountFromLiters(item.volume_l || 0, item.tax_rate || 0)
}

export async function uploadGeneratedTaxReportFiles(options: {
  supabase: SupabaseClient
  files: GeneratedTaxReportFile[]
  reportId: string
  tenantId: string
}) {
  const { supabase, files, reportId, tenantId } = options
  const uploaded: TaxReportStoredFile[] = []

  try {
    for (const file of files) {
      const storagePath = buildStoragePath(tenantId, reportId, file.fileType, file.fileName)
      const { error } = await supabase.storage
        .from(DEFAULT_BUCKET)
        .upload(storagePath, file.blob, {
          contentType: file.mimeType,
          upsert: true,
        })
      if (error) throw error

      uploaded.push({
        fileName: file.fileName,
        fileType: file.fileType,
        mimeType: file.mimeType,
        storageBucket: DEFAULT_BUCKET,
        storagePath,
        size: file.blob.size,
        generatedAt: file.generatedAt,
      })
    }
  } catch (err) {
    await removeStoredTaxReportFiles({ supabase, files: uploaded })
    throw err
  }

  return uploaded
}

export async function downloadStoredTaxReportFile(options: {
  supabase: SupabaseClient
  file: TaxReportStoredFile
}) {
  const { supabase, file } = options
  if (!file.storageBucket || !file.storagePath) {
    throw new Error('FILE_NOT_IN_STORAGE')
  }
  const { data, error } = await supabase.storage.from(file.storageBucket).download(file.storagePath)
  if (error) throw error
  return data
}

export async function removeStoredTaxReportFiles(options: {
  supabase: SupabaseClient
  files: TaxReportStoredFile[]
}) {
  const { supabase, files } = options
  const filesByBucket = new Map<string, string[]>()

  files.forEach((file) => {
    if (!file.storageBucket || !file.storagePath) return
    if (!filesByBucket.has(file.storageBucket)) {
      filesByBucket.set(file.storageBucket, [])
    }
    filesByBucket.get(file.storageBucket)?.push(file.storagePath)
  })

  for (const [bucket, paths] of filesByBucket.entries()) {
    if (!paths.length) continue
    await supabase.storage.from(bucket).remove(paths)
  }
}

export function mergeStoredFiles(
  existing: TaxReportStoredFile[],
  replacements: TaxReportStoredFile[],
) {
  const byType = new Map<string, TaxReportStoredFile>()
  existing.forEach((file) => {
    byType.set(String(file.fileType || file.fileName), file)
  })
  replacements.forEach((file) => {
    byType.set(String(file.fileType || file.fileName), file)
  })
  return Array.from(byType.values()).sort((a, b) => a.fileName.localeCompare(b.fileName))
}

function buildStoragePath(
  tenantId: string,
  reportId: string,
  fileType: string,
  fileName: string,
) {
  return [
    'tenant',
    sanitizePathSegment(tenantId),
    'tax_reports',
    sanitizePathSegment(reportId),
    sanitizePathSegment(fileType),
    sanitizeFileName(fileName),
  ].join('__')
}

function sanitizePathSegment(value: string) {
  return value.normalize('NFKC').replace(/[^a-zA-Z0-9_-]/g, '_')
}

function sanitizeFileName(value: string) {
  return value
    .normalize('NFKC')
    .replace(/\s+/g, '_')
    .replace(/[^a-zA-Z0-9._-]/g, '_')
}

function toNullableString(value: unknown) {
  if (typeof value !== 'string') return null
  const trimmed = value.trim()
  return trimmed ? trimmed : null
}

function toNullableNumber(value: unknown) {
  if (value == null || value === '') return null
  const numeric = Number(value)
  return Number.isFinite(numeric) ? numeric : null
}

function toFiniteNumber(value: unknown) {
  return toNullableNumber(value) ?? 0
}

function taxDirectionForMovement(moveType: string, taxEvent?: string | null) {
  if (!isSummaryDocType(moveType)) return 0

  switch (resolveTaxEvent(moveType, taxEvent)) {
    case 'TAXABLE_REMOVAL':
      return 1
    case 'RETURN_TO_FACTORY':
      return -1
    default:
      return 0
  }
}

function taxAmountForItem(
  item: Pick<TaxVolumeItem, 'move_type' | 'tax_event' | 'volume_l' | 'tax_rate' | 'tax_amount'>,
) {
  if (Number.isFinite(item.tax_amount)) return Number(item.tax_amount)
  return calculateTaxAmount(item.move_type, item.volume_l, item.tax_rate, item.tax_event)
}

function hasStoredOrCalculableTaxAmount(
  item: Pick<TaxVolumeItem, 'move_type' | 'tax_event' | 'tax_rate' | 'tax_amount'>,
) {
  return Number.isFinite(item.tax_amount) || Number.isFinite(item.tax_rate)
}

function hasTaxAffectingRowWithoutTaxBasis(
  item: Pick<TaxVolumeItem, 'move_type' | 'tax_event' | 'tax_rate' | 'tax_amount'>,
) {
  return taxDirectionForMovement(item.move_type, item.tax_event) !== 0 && !hasStoredOrCalculableTaxAmount(item)
}

function normalizeStoredBreakdownTaxRates(
  items: TaxVolumeItem[],
  storedTotalTaxAmount: number,
) {
  if (items.some((item) => Number.isFinite(item.tax_amount))) return
  if (!Number.isFinite(storedTotalTaxAmount) || storedTotalTaxAmount === 0) return

  const derivedTotal = calculateTaxTotalAmount(items)
  if (!Number.isFinite(derivedTotal) || derivedTotal === 0) return
  if (isApproximatelyEqual(derivedTotal, storedTotalTaxAmount)) return

  const scaledDownItems = items.map((item) => ({
    ...item,
    tax_rate: Number.isFinite(item.tax_rate) ? Number(item.tax_rate) / 1000 : item.tax_rate,
  }))
  const scaledDownTotal = calculateTaxTotalAmount(scaledDownItems)

  if (!isApproximatelyEqual(scaledDownTotal, storedTotalTaxAmount)) return

  items.forEach((item) => {
    if (!Number.isFinite(item.tax_rate)) return
    item.tax_rate = Number(item.tax_rate) / 1000
  })
}

function isApproximatelyEqual(left: number, right: number) {
  const tolerance = Math.max(1, Math.abs(right) * 0.01)
  return Math.abs(left - right) <= tolerance
}
