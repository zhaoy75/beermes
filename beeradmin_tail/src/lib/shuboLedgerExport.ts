import { createWorkbookBlob, type WorkbookCell, type WorkbookCellValue } from '@/lib/fillingReportExport'

export type ShuboLedgerExportRow = {
  businessDate: string
  materialName: string
  intentLabel: string
  receiptSource: string
  receiptGeneration: string
  receiptContainer: string
  receiptQty: number
  issueDestination: string
  issueBatchCode: string
  issueQty: number
  balanceAfter: number
  uomCode: string
  note: string
}

const JA_HEADERS = [
  '年月日',
  '酒母名',
  '区分',
  '受入元',
  '受入時世代',
  '受入先/容器',
  '受入量 (L)',
  '払出先',
  '払出Batch',
  '払出量 (L)',
  '払出後在庫',
  '備考',
]

const EN_HEADERS = [
  'Date',
  'Starter',
  'Type',
  'Receipt Source',
  'Receipt Generation',
  'Receipt Container',
  'Receipt Qty (L)',
  'Issue Destination',
  'Issue Batch',
  'Issue Qty (L)',
  'Balance After',
  'Note',
]

export function buildShuboLedgerFileName(date = new Date()) {
  return `酒母受払管理表_${formatJstDateStamp(date)}.xlsx`
}

export function createShuboLedgerWorkbookBlob(options: {
  rows: ShuboLedgerExportRow[]
  locale: string
  createdAt?: Date
}) {
  const createdAt = options.createdAt ?? new Date()
  const locale = options.locale || 'ja'
  const headers = locale.startsWith('ja') ? JA_HEADERS : EN_HEADERS
  const title = locale.startsWith('ja') ? '酒母受払管理表' : 'Yeast Starter Ledger'
  const generatedAtLabel = locale.startsWith('ja') ? '出力日時' : 'Generated At'

  return createWorkbookBlob({
    creator: 'beeradmin_tail',
    createdAtIso: createdAt.toISOString(),
    sheets: [{
      name: '酒母受払管理表',
      rows: [
        [title],
        [generatedAtLabel, formatDateTime(createdAt, locale)],
        [],
        headerRow(headers),
        ...options.rows.map((row) => borderedRow(rowToCells(row, locale))),
      ],
    }],
  })
}

function rowToCells(row: ShuboLedgerExportRow, locale: string): WorkbookCellValue[] {
  const uom = row.uomCode || 'L'
  return [
    row.businessDate,
    row.materialName,
    row.intentLabel,
    row.receiptSource,
    row.receiptGeneration,
    row.receiptContainer,
    formatQtyWithUom(row.receiptQty, uom, locale, { blankZero: true }),
    row.issueDestination,
    row.issueBatchCode,
    formatQtyWithUom(row.issueQty, uom, locale, { blankZero: true }),
    formatQtyWithUom(row.balanceAfter, uom, locale),
    row.note,
  ]
}

function formatQtyWithUom(value: number, uom: string, locale: string, options: { blankZero?: boolean } = {}) {
  if (!Number.isFinite(value) || (options.blankZero && value === 0)) return ''
  return `${new Intl.NumberFormat(locale, { maximumFractionDigits: 3 }).format(value)} ${uom}`
}

function formatDateTime(value: Date, locale: string) {
  return new Intl.DateTimeFormat(locale, {
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  }).format(value)
}

function formatJstDateStamp(value: Date) {
  const jst = new Date(value.getTime() + 9 * 60 * 60 * 1000)
  return jst.toISOString().slice(0, 10).replace(/-/g, '')
}

function borderedRow(values: WorkbookCellValue[]): WorkbookCell[] {
  return values.map((value) => ({
    style: 'border',
    value,
  }))
}

function headerRow(values: WorkbookCellValue[]): WorkbookCell[] {
  return values.map((value) => ({
    style: 'header',
    value,
  }))
}
