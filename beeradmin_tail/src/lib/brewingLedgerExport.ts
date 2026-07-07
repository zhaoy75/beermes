export type JsonRecord = Record<string, unknown>

export type BatchLedgerOptions = {
  batch: JsonRecord
  batchForm: JsonRecord
  releasedReference: JsonRecord | null
  recipeBody: JsonRecord | null
  executionSteps: JsonRecord[]
  packingEvents: JsonRecord[]
  formatDateTime: (value: string | null | undefined) => string
  formatPackingType: (event: JsonRecord) => string
  formatPackingPackageInfo: (event: JsonRecord) => string
  formatPackingNumber: (event: JsonRecord) => string
  formatPackingTotalLineVolume: (event: JsonRecord) => string
  formatPackingLoss: (event: JsonRecord) => string
}

type TemplateCellValue = string | number | null | undefined

type ZipEntry = {
  name: string
  data: Uint8Array
}

type MergeRange = {
  anchorRef: string
  startColumn: number
  startRow: number
  endColumn: number
  endRow: number
}

type TargetMetric = {
  code: string
  value: unknown
}

type MaterialRequirement = {
  requirementCode: string
  materialType: string
  materialName: string
  role: string
  qty: number | null
  uom: string
  timing: string
}

export type BrewingLedgerMaterialPreviewRow = {
  key: string
  name: string
  materialType: string
  quantity: string
  timing: string
}

export type BrewingLedgerMashPreviewRow = {
  key: string
  label: string
  temp: string
  time: string
}

export type BrewingLedgerFillingPreviewRow = {
  key: string
  date: string
  type: string
  packageInfo: string
  totalLineVolume: string
  number: string
  loss: string
  memo: string
}

export type BrewingLedgerPreviewModel = {
  batchCode: string
  productName: string
  style: string
  actualYield: string
  targets: {
    firstWort: string
    og: string
    fg: string
    srm: string
    ibu: string
    abv: string
    gv: string
  }
  brewing: {
    maltRows: BrewingLedgerMaterialPreviewRow[]
    adjustmentRows: BrewingLedgerMaterialPreviewRow[]
    hopRows: BrewingLedgerMaterialPreviewRow[]
    yeastRows: BrewingLedgerMaterialPreviewRow[]
    mashRows: BrewingLedgerMashPreviewRow[]
    water: {
      mashing: string
      underLtPlate: string
      sparge: string
    }
    boil: {
      preAmount: string
      prePlato: string
      postAmount: string
      postPlato: string
    }
    fermentationMemo: string
  }
  fermentation: {
    materialRows: BrewingLedgerMaterialPreviewRow[]
    fillingRows: BrewingLedgerFillingPreviewRow[]
    memo: string
  }
}

const TEMPLATE_URL = '/templates/%E4%BB%95%E8%BE%BC%E3%81%BF%E5%B8%B3%E7%B0%BF.xlsx'
const DOS_DATE_1980_01_01 = 0x0021
const encoder = new TextEncoder()
const decoder = new TextDecoder()
const crc32Table = buildCrc32Table()

export async function createBrewingLedgerWorkbookBlob(options: BatchLedgerOptions) {
  const response = await fetch(TEMPLATE_URL)
  if (!response.ok) {
    throw new Error(`template_not_found:${response.status}`)
  }
  const templateBytes = new Uint8Array(await response.arrayBuffer())
  const files = await unzipTemplate(templateBytes)
  const byName = new Map(files.map((file) => [file.name, file]))
  const sheet1 = byName.get('xl/worksheets/sheet1.xml')
  const sheet2 = byName.get('xl/worksheets/sheet2.xml')
  if (!sheet1 || !sheet2) throw new Error('template_sheet_missing')

  sheet1.data = xmlBytes(populateBrewingSheetXml(decoder.decode(sheet1.data), options))
  sheet2.data = xmlBytes(populateFermentationSheetXml(decoder.decode(sheet2.data), options))

  return zipStoredFiles(files)
}

export function buildBrewingLedgerFileName(batchCode: string | null | undefined) {
  const safeBatchCode = safeText(batchCode).replace(/[\\/:*?"<>|]/g, '_') || 'batch'
  return `仕込簿_${safeBatchCode}.xlsx`
}

export function buildBrewingLedgerPreviewModel(options: BatchLedgerOptions): BrewingLedgerPreviewModel {
  const recipe = options.recipeBody ?? {}
  const recipeInfo = asRecord(recipe.recipe_info) ?? {}
  const targets = targetMetricMap(recipe)
  const materials = collectActualMaterials(options)
  const boil = collectBoilValues(recipe)
  const fermentationMemo = collectFermentationMemo(recipe)
  const batchCode = safeText(options.batchForm.batch_code) || safeText(options.batch.batch_code)
  const productName = safeText(options.batchForm.product_name)
    || safeText(options.batch.product_name)
    || safeText(options.releasedReference?.recipe_name)
  const actualYield = safeText(options.batchForm.actual_yield) || stringifyValue(options.batch.actual_yield)

  return {
    batchCode,
    productName,
    style: safeText(recipeInfo.style),
    actualYield,
    targets: {
      firstWort: previewValue(targetValue(targets, 'FIRST_WORT')),
      og: previewValue(targetValue(targets, 'OG')),
      fg: previewValue(targetValue(targets, 'FG')),
      srm: previewValue(targetValue(targets, 'SRM')),
      ibu: previewValue(targetValue(targets, 'IBU')),
      abv: previewValue(targetValue(targets, 'ABV')),
      gv: previewValue(targetValue(targets, 'GV')),
    },
    brewing: {
      maltRows: materials.filter((row) => isMalt(row)).map(toMaterialPreviewRow),
      adjustmentRows: materials.filter((row) => isAdjustment(row)).map(toMaterialPreviewRow),
      hopRows: materials.filter((row) => isHop(row)).map(toMaterialPreviewRow),
      yeastRows: materials.filter((row) => isYeast(row)).map(toMaterialPreviewRow),
      mashRows: collectMashRows(recipe).map((row, index) => toMashPreviewRow(row, index)),
      water: {
        mashing: previewValue(waterValue(recipe, 'mashing_l')),
        underLtPlate: previewValue(waterValue(recipe, 'under_lt_plate_l')),
        sparge: previewValue(waterValue(recipe, 'sparge_l')),
      },
      boil: {
        preAmount: previewValue(boil.preAmount),
        prePlato: previewValue(boil.prePlato),
        postAmount: previewValue(boil.postAmount),
        postPlato: previewValue(boil.postPlato),
      },
      fermentationMemo,
    },
    fermentation: {
      materialRows: materials.filter((row) => isFermentationActualMaterial(row)).map(toMaterialPreviewRow),
      fillingRows: options.packingEvents.slice(0, 8).map((event, index) => ({
        key: safeText(event.id) || `filling-${index}`,
        date: options.formatDateTime(toNullableText(event.event_time)),
        type: options.formatPackingType(event),
        packageInfo: options.formatPackingPackageInfo(event),
        totalLineVolume: options.formatPackingTotalLineVolume(event),
        number: options.formatPackingNumber(event),
        loss: options.formatPackingLoss(event),
        memo: safeText(event.memo),
      })),
      memo: fermentationMemo,
    },
  }
}

function populateBrewingSheetXml(xml: string, options: BatchLedgerOptions) {
  const recipe = options.recipeBody ?? {}
  const recipeInfo = asRecord(recipe.recipe_info) ?? {}
  const targets = targetMetricMap(recipe)
  const materials = collectActualMaterials(options)
  const maltRows = materials.filter((row) => isMalt(row))
  const adjustmentRows = materials.filter((row) => isAdjustment(row))
  const hopRows = materials.filter((row) => isHop(row))
  const yeastRows = materials.filter((row) => isYeast(row))
  const mashRows = collectMashRows(recipe)
  const boil = collectBoilValues(recipe)
  const fermentationMemo = collectFermentationMemo(recipe)
  const cells: Record<string, TemplateCellValue> = {
    B2: safeText(options.batchForm.batch_code) || safeText(options.batch.batch_code),
    D2: safeText(options.batchForm.product_name) || safeText(options.batch.product_name) || safeText(options.releasedReference?.recipe_name),
    B5: targetValue(targets, 'FIRST_WORT'),
    C5: targetValue(targets, 'OG'),
    D5: targetValue(targets, 'FG'),
    G5: targetValue(targets, 'SRM'),
    H5: targetValue(targets, 'IBU'),
    K5: targetValue(targets, 'ABV'),
    L5: safeText(recipeInfo.style),
    K18: waterValue(recipe, 'mashing_l'),
    K24: waterValue(recipe, 'under_lt_plate_l'),
    K26: waterValue(recipe, 'sparge_l'),
    K31: boil.preAmount,
    K33: boil.prePlato,
    K38: boil.postAmount,
    K39: boil.postPlato,
    K55: safeText(options.batchForm.actual_yield) || stringifyValue(options.batch.actual_yield),
    A61: fermentationMemo,
  }

  maltRows.slice(0, 6).forEach((row, index) => {
    const excelRow = 8 + index
    cells[`A${excelRow}`] = row.materialName || row.materialType
    cells[`D${excelRow}`] = row.qty
    cells[`G${excelRow}`] = row.uom
  })
  adjustmentRows.slice(0, 6).forEach((row, index) => {
    const excelRow = 8 + index
    cells[`K${excelRow}`] = row.materialName || row.materialType
    cells[`L${excelRow}`] = joinParts([stringifyValue(row.qty), row.uom])
  })
  mashRows.slice(0, 4).forEach((row, index) => {
    const excelRow = 18 + index
    cells[`B${excelRow}`] = row.temp
    cells[`C${excelRow}`] = row.time
  })
  hopRows.slice(0, 5).forEach((row, index) => {
    const excelRow = 37 + index
    cells[`C${excelRow}`] = row.materialName || row.materialType
    cells[`D${excelRow}`] = joinParts([stringifyValue(row.qty), row.uom])
    cells[`F${excelRow}`] = row.timing
  })
  hopRows.slice(5, 10).forEach((row, index) => {
    const excelRow = 47 + index
    cells[`C${excelRow}`] = row.materialName || row.materialType
    cells[`D${excelRow}`] = joinParts([stringifyValue(row.qty), row.uom])
    cells[`G${excelRow}`] = row.timing
  })
  yeastRows.slice(0, 2).forEach((row, index) => {
    const excelRow = 57 + index
    cells[`D${excelRow}`] = row.materialName || row.materialType
    cells[`G${excelRow}`] = joinParts([stringifyValue(row.qty), row.uom])
  })

  return setWorksheetCells(xml, cells)
}

function populateFermentationSheetXml(xml: string, options: BatchLedgerOptions) {
  const recipe = options.recipeBody ?? {}
  const targets = targetMetricMap(recipe)
  const fermentationMaterials = collectActualMaterials(options).filter((row) => isFermentationActualMaterial(row))
  const fillingRows = options.packingEvents.slice(0, 8)
  const cells: Record<string, TemplateCellValue> = {
    B3: safeText(options.batchForm.batch_code) || safeText(options.batch.batch_code),
    G3: safeText(options.batchForm.product_name) || safeText(options.batch.product_name) || safeText(options.releasedReference?.recipe_name),
    B5: safeText(options.batchForm.actual_yield) || stringifyValue(options.batch.actual_yield),
    I40: targetValue(targets, 'GV'),
    M43: targetValue(targets, 'ABV'),
    N42: collectFermentationMemo(recipe),
  }

  fermentationMaterials.slice(0, 4).forEach((row, index) => {
    const excelRow = 29 + index
    cells[`I${excelRow}`] = row.timing
    cells[`L${excelRow}`] = row.materialName || row.materialType
    cells[`O${excelRow}`] = joinParts([stringifyValue(row.qty), row.uom])
  })

  fillingRows.forEach((event, index) => {
    const excelRow = 51 + index
    cells[`A${excelRow}`] = options.formatDateTime(toNullableText(event.event_time))
    cells[`B${excelRow}`] = options.formatPackingType(event)
    cells[`C${excelRow}`] = options.formatPackingPackageInfo(event)
    cells[`I${excelRow}`] = options.formatPackingTotalLineVolume(event)
    cells[`L${excelRow}`] = options.formatPackingNumber(event)
    cells[`P${excelRow}`] = options.formatPackingLoss(event)
    cells[`I${excelRow + 3}`] = safeText(event.memo)
  })

  return setWorksheetCells(xml, cells)
}

function setWorksheetCells(xml: string, cells: Record<string, TemplateCellValue>) {
  let next = xml
  const mergeRanges = parseMergeRanges(xml)
  for (const [ref, value] of Object.entries(cells)) {
    if (value === null || value === undefined || value === '') continue
    if (isNonAnchorMergedCell(ref, mergeRanges)) continue
    next = setWorksheetCell(next, ref, value)
  }
  return next
}

function setWorksheetCell(xml: string, ref: string, value: TemplateCellValue) {
  const rowNumber = Number(ref.replace(/^[A-Z]+/, ''))
  const cellPattern = worksheetCellPattern(ref)
  const existingCell = xml.match(cellPattern)?.[0] ?? ''
  const cellXml = buildCellXml(ref, value, existingCellStyleAttr(existingCell))
  if (existingCell) {
    return xml.replace(cellPattern, cellXml)
  }

  const rowPattern = new RegExp(`(<row r="${rowNumber}"[^>]*>)([\\s\\S]*?)(<\\/row>)`)
  if (rowPattern.test(xml)) {
    return xml.replace(rowPattern, (_match, start: string, body: string, end: string) => {
      return `${start}${insertCellSorted(body, cellXml, ref)}${end}`
    })
  }

  const sheetDataEnd = xml.indexOf('</sheetData>')
  if (sheetDataEnd < 0) return xml
  return `${xml.slice(0, sheetDataEnd)}<row r="${rowNumber}">${cellXml}</row>${xml.slice(sheetDataEnd)}`
}

function worksheetCellPattern(ref: string) {
  const escapedRef = escapeRegExp(ref)
  return new RegExp(`<c r="${escapedRef}"(?=\\s|/|>)(?:[^>]*/>|[^>]*>[\\s\\S]*?<\\/c>)`)
}

function insertCellSorted(rowBody: string, cellXml: string, ref: string) {
  const targetColumn = columnIndex(ref)
  const cells = rowBody.match(/<c r="[^"]+"[\s\S]*?(?:<\/c>|\/>)/g) ?? []
  if (cells.length === 0) return cellXml
  const withoutTarget = cells.filter((cell) => !cell.startsWith(`<c r="${ref}"`))
  const insertAt = withoutTarget.findIndex((cell) => {
    const match = cell.match(/<c r="([A-Z]+\d+)"/)
    return match ? columnIndex(match[1]) > targetColumn : false
  })
  if (insertAt < 0) return `${withoutTarget.join('')}${cellXml}`
  withoutTarget.splice(insertAt, 0, cellXml)
  return withoutTarget.join('')
}

function buildCellXml(ref: string, value: TemplateCellValue, styleAttr = '') {
  if (typeof value === 'number' && Number.isFinite(value)) {
    return `<c r="${ref}"${styleAttr}><v>${value}</v></c>`
  }
  return `<c r="${ref}"${styleAttr} t="inlineStr"><is><t xml:space="preserve">${escapeXml(String(value ?? ''))}</t></is></c>`
}

function existingCellStyleAttr(cellXml: string) {
  return cellXml.match(/\ss="[^"]+"/)?.[0] ?? ''
}

function parseMergeRanges(xml: string): MergeRange[] {
  return Array.from(xml.matchAll(/<mergeCell ref="([A-Z]+\d+):([A-Z]+\d+)"\s*\/>/g))
    .map((match) => {
      const start = parseCellRef(match[1])
      const end = parseCellRef(match[2])
      if (!start || !end) return null
      return {
        anchorRef: match[1],
        startColumn: start.column,
        startRow: start.row,
        endColumn: end.column,
        endRow: end.row,
      }
    })
    .filter((value): value is MergeRange => value !== null)
}

function isNonAnchorMergedCell(ref: string, mergeRanges: MergeRange[]) {
  const cell = parseCellRef(ref)
  if (!cell) return false
  return mergeRanges.some((range) => {
    if (range.anchorRef === ref) return false
    return (
      cell.column >= range.startColumn
      && cell.column <= range.endColumn
      && cell.row >= range.startRow
      && cell.row <= range.endRow
    )
  })
}

function parseCellRef(ref: string) {
  const match = ref.match(/^([A-Z]+)(\d+)$/)
  if (!match) return null
  return {
    column: columnIndex(match[1]),
    row: Number(match[2]),
  }
}

async function unzipTemplate(bytes: Uint8Array): Promise<ZipEntry[]> {
  const entries: ZipEntry[] = []
  const eocdOffset = findEndOfCentralDirectory(bytes)
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength)
  const entryCount = view.getUint16(eocdOffset + 10, true)
  let centralOffset = view.getUint32(eocdOffset + 16, true)

  for (let index = 0; index < entryCount; index += 1) {
    if (view.getUint32(centralOffset, true) !== 0x02014b50) throw new Error('invalid_zip_central_directory')
    const method = view.getUint16(centralOffset + 10, true)
    const compressedSize = view.getUint32(centralOffset + 20, true)
    const fileNameLength = view.getUint16(centralOffset + 28, true)
    const extraLength = view.getUint16(centralOffset + 30, true)
    const commentLength = view.getUint16(centralOffset + 32, true)
    const localOffset = view.getUint32(centralOffset + 42, true)
    const nameBytes = bytes.slice(centralOffset + 46, centralOffset + 46 + fileNameLength)
    const name = decoder.decode(nameBytes)

    const localNameLength = view.getUint16(localOffset + 26, true)
    const localExtraLength = view.getUint16(localOffset + 28, true)
    const dataOffset = localOffset + 30 + localNameLength + localExtraLength
    const compressed = bytes.slice(dataOffset, dataOffset + compressedSize)
    const data = method === 0
      ? compressed
      : method === 8
        ? await inflateRaw(compressed)
        : unsupportedCompression(method)

    entries.push({ name, data })
    centralOffset += 46 + fileNameLength + extraLength + commentLength
  }
  return entries
}

function unsupportedCompression(method: number): never {
  throw new Error(`unsupported_zip_compression:${method}`)
}

async function inflateRaw(bytes: Uint8Array) {
  const decompressionCtor = (globalThis as typeof globalThis & {
    DecompressionStream?: new (format: 'deflate-raw') => TransformStream<Uint8Array, Uint8Array>
  }).DecompressionStream
  if (!decompressionCtor) throw new Error('decompression_stream_unavailable')
  const stream = new Blob([bytes]).stream().pipeThrough(new decompressionCtor('deflate-raw'))
  return new Uint8Array(await new Response(stream).arrayBuffer())
}

function findEndOfCentralDirectory(bytes: Uint8Array) {
  for (let offset = bytes.length - 22; offset >= 0; offset -= 1) {
    if (
      bytes[offset] === 0x50
      && bytes[offset + 1] === 0x4b
      && bytes[offset + 2] === 0x05
      && bytes[offset + 3] === 0x06
    ) {
      return offset
    }
  }
  throw new Error('zip_eocd_not_found')
}

function zipStoredFiles(files: ZipEntry[]) {
  const localParts: Uint8Array[] = []
  const centralParts: Uint8Array[] = []
  let offset = 0

  files.forEach((file) => {
    const nameBytes = encoder.encode(file.name)
    const crc = crc32(file.data)
    const localHeader = new Uint8Array(30 + nameBytes.length)
    const localView = new DataView(localHeader.buffer)
    localView.setUint32(0, 0x04034b50, true)
    localView.setUint16(4, 20, true)
    localView.setUint16(6, 0, true)
    localView.setUint16(8, 0, true)
    localView.setUint16(10, 0, true)
    localView.setUint16(12, DOS_DATE_1980_01_01, true)
    localView.setUint32(14, crc, true)
    localView.setUint32(18, file.data.length, true)
    localView.setUint32(22, file.data.length, true)
    localView.setUint16(26, nameBytes.length, true)
    localView.setUint16(28, 0, true)
    localHeader.set(nameBytes, 30)

    const centralHeader = new Uint8Array(46 + nameBytes.length)
    const centralView = new DataView(centralHeader.buffer)
    centralView.setUint32(0, 0x02014b50, true)
    centralView.setUint16(4, 20, true)
    centralView.setUint16(6, 20, true)
    centralView.setUint16(8, 0, true)
    centralView.setUint16(10, 0, true)
    centralView.setUint16(12, 0, true)
    centralView.setUint16(14, DOS_DATE_1980_01_01, true)
    centralView.setUint32(16, crc, true)
    centralView.setUint32(20, file.data.length, true)
    centralView.setUint32(24, file.data.length, true)
    centralView.setUint16(28, nameBytes.length, true)
    centralView.setUint16(30, 0, true)
    centralView.setUint16(32, 0, true)
    centralView.setUint16(34, 0, true)
    centralView.setUint16(36, 0, true)
    centralView.setUint32(38, 0, true)
    centralView.setUint32(42, offset, true)
    centralHeader.set(nameBytes, 46)

    localParts.push(localHeader, file.data)
    centralParts.push(centralHeader)
    offset += localHeader.length + file.data.length
  })

  const centralSize = centralParts.reduce((sum, part) => sum + part.length, 0)
  const end = new Uint8Array(22)
  const endView = new DataView(end.buffer)
  endView.setUint32(0, 0x06054b50, true)
  endView.setUint16(4, 0, true)
  endView.setUint16(6, 0, true)
  endView.setUint16(8, files.length, true)
  endView.setUint16(10, files.length, true)
  endView.setUint32(12, centralSize, true)
  endView.setUint32(16, offset, true)
  endView.setUint16(20, 0, true)

  return new Blob([...localParts, ...centralParts, end], {
    type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  })
}

function targetMetricMap(recipe: JsonRecord) {
  const quality = asRecord(recipe.quality) ?? {}
  const rows = asArray(quality.target_metrics)
  const map = new Map<string, TargetMetric>()
  rows.forEach((value) => {
    const row = asRecord(value) ?? {}
    const code = safeText(row.metric_code)
    if (!code) return
    map.set(code, { code, value: row.target ?? row.value })
  })
  const recipeInfo = asRecord(recipe.recipe_info) ?? {}
  const legacy = asRecord(recipeInfo.targets) ?? {}
  Object.entries(legacy).forEach(([key, value]) => {
    if (!map.has(key)) map.set(key, { code: key, value })
  })
  return map
}

function targetValue(targets: Map<string, TargetMetric>, code: string) {
  const value = targets.get(code)?.value
  return typeof value === 'number' ? value : stringifyValue(value)
}

function collectActualMaterials(options: BatchLedgerOptions): MaterialRequirement[] {
  return options.executionSteps
    .flatMap((step) => actualMaterialArraysFromStep(step))
    .map(actualMaterialFromObject)
    .filter((row) => row.materialType || row.materialName)
}

function actualMaterialArraysFromStep(step: JsonRecord) {
  return [
    ...asArray(step.actual_materials),
    ...asArray(step.material_actuals),
    ...asArray(step.actual_material_rows),
    ...asArray(step.material_actual_rows),
    ...asArray(asRecord(step.actuals_json)?.materials),
    ...asArray(asRecord(step.actuals_json)?.material_actuals),
    ...asArray(asRecord(step.detail_json)?.actual_materials),
    ...asArray(asRecord(step.detail_json)?.material_actuals),
  ]
}

function actualMaterialFromObject(value: unknown): MaterialRequirement {
  const row = asRecord(value) ?? {}
  return {
    requirementCode: safeText(row.actual_id)
      || safeText(row.material_actual_id)
      || safeText(row.id),
    materialType: safeText(row.material_type_code)
      || safeText(row.material_type)
      || safeText(row.material_type_name),
    materialName: safeText(row.material_name)
      || safeText(row.material_code)
      || safeText(row.material_label),
    role: safeText(row.material_role)
      || safeText(row.role)
      || safeText(row.action_type),
    qty: numberOrNull(row.actual_qty ?? row.quantity ?? row.qty),
    uom: safeText(row.uom_code) || safeText(row.uom),
    timing: safeText(row.timing) || materialTimingText(row),
  }
}

function isFermentationActualMaterial(row: MaterialRequirement) {
  const text = `${row.materialType} ${row.materialName} ${row.role} ${row.timing}`.toLowerCase()
  return text.includes('ferment') || text.includes('yeast') || text.includes('dry') || text.includes('hop') || text.includes('addition')
}

function collectMashRows(recipe: JsonRecord) {
  return collectProcessTreeNodes(recipe)
    .filter((node) => nodeMatches(node, 'mash'))
    .flatMap((node) => asArray(node.parameters))
    .map((value) => {
      const row = asRecord(value) ?? {}
      return {
        temp: valueWithUom(row.target ?? row.value, row.uom_code),
        time: valueWithUom(row.duration_sec ?? row.target, safeText(row.uom_code) || 'sec'),
      }
    })
}

function toMaterialPreviewRow(row: MaterialRequirement, index: number): BrewingLedgerMaterialPreviewRow {
  return {
    key: row.requirementCode || `${row.materialType || 'material'}-${index}`,
    name: row.materialName || row.materialType,
    materialType: row.materialType,
    quantity: joinParts([stringifyValue(row.qty), row.uom]),
    timing: row.timing,
  }
}

function toMashPreviewRow(row: { temp: string, time: string }, index: number): BrewingLedgerMashPreviewRow {
  const labels = ['Mash in', '1st', '2nd', '3rd', 'Mash out']
  return {
    key: `mash-${index}`,
    label: labels[index] ?? `Step ${index + 1}`,
    temp: row.temp,
    time: row.time,
  }
}

function collectBoilValues(recipe: JsonRecord) {
  const boilNode = collectProcessTreeNodes(recipe).find((node) => nodeMatches(node, 'boil')) ?? {}
  const qualityChecks = asArray(boilNode.quality_checks)
  const values: Record<string, TemplateCellValue> = {}
  qualityChecks.forEach((value) => {
    const row = asRecord(value) ?? {}
    const code = safeText(row.check_code).toLowerCase()
    const target = row.target ?? row.value
    if (code.includes('pre') && code.includes('amount')) values.preAmount = target as TemplateCellValue
    if (code.includes('pre') && (code.includes('plato') || code.includes('gravity'))) values.prePlato = target as TemplateCellValue
    if (code.includes('post') && code.includes('amount')) values.postAmount = target as TemplateCellValue
    if (code.includes('post') && (code.includes('plato') || code.includes('gravity'))) values.postPlato = target as TemplateCellValue
  })
  return values
}

function collectFermentationMemo(recipe: JsonRecord) {
  const recipeInfo = asRecord(recipe.recipe_info) ?? {}
  const nodes = collectProcessTreeNodes(recipe).filter((node) => nodeMatches(node, 'fermentation'))
  return [
    safeText(recipeInfo.fermentation_memo),
    ...nodes.map((node) => safeText(node.notes) || safeText(node.instructions)),
  ].filter(Boolean).join('\n')
}

function collectProcessTreeNodes(recipe: JsonRecord) {
  const flow = asRecord(recipe.flow) ?? {}
  const nodes: JsonRecord[] = []
  const visit = (value: unknown) => {
    const node = asRecord(value)
    if (!node) return
    nodes.push(node)
    asArray(node.children).forEach(visit)
  }
  asArray(flow.process_tree).forEach(visit)
  return nodes
}

function materialTimingText(row: JsonRecord) {
  const execution = asRecord(row.execution) ?? {}
  const timing = asRecord(execution.timing) ?? {}
  return joinParts([
    safeText(execution.action_type),
    safeText(timing.mode),
    stringifyValue(timing.offset_sec),
    safeText(timing.reference_parameter_code),
  ], ' / ')
}

function waterValue(recipe: JsonRecord, key: string) {
  const recipeInfo = asRecord(recipe.recipe_info) ?? {}
  const water = asRecord(recipeInfo.water_summary) ?? {}
  const value = water[key]
  return typeof value === 'number' ? value : stringifyValue(value)
}

function isMalt(row: MaterialRequirement) {
  const text = `${row.materialType} ${row.role}`.toLowerCase()
  return text.includes('malt') || text.includes('grist')
}

function isHop(row: MaterialRequirement) {
  return `${row.materialType} ${row.role}`.toLowerCase().includes('hop')
}

function isYeast(row: MaterialRequirement) {
  return `${row.materialType} ${row.role}`.toLowerCase().includes('yeast')
}

function isAdjustment(row: MaterialRequirement) {
  const text = `${row.materialType} ${row.role}`.toLowerCase()
  return text.includes('adjust') || text.includes('aid') || text.includes('enzyme') || text.includes('fining')
}

function nodeMatches(node: JsonRecord, text: string) {
  const normalized = text.toLowerCase()
  return [
    safeText(node.node_code),
    safeText(node.step_code),
    safeText(node.step_name),
    safeText(node.node_name),
    safeText(node.step_template_code),
  ].some((value) => value.toLowerCase().includes(normalized))
}

function valueWithUom(value: unknown, uom: unknown) {
  return joinParts([stringifyValue(value), safeText(uom)])
}

function previewValue(value: unknown) {
  return stringifyValue(value)
}

function joinParts(values: Array<string | null | undefined>, separator = ' ') {
  return values.map((value) => safeText(value)).filter(Boolean).join(separator)
}

function stringifyValue(value: unknown) {
  if (value === null || value === undefined) return ''
  if (typeof value === 'number') return Number.isFinite(value) ? String(value) : ''
  if (typeof value === 'boolean') return value ? 'true' : 'false'
  if (typeof value === 'string') return value.trim()
  return ''
}

function numberOrNull(value: unknown) {
  if (value === null || value === undefined || value === '') return null
  const num = Number(value)
  return Number.isFinite(num) ? num : null
}

function toNullableText(value: unknown) {
  const text = stringifyValue(value)
  return text || null
}

function asRecord(value: unknown) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null
  return value as JsonRecord
}

function asArray(value: unknown): unknown[] {
  return Array.isArray(value) ? value : []
}

function safeText(value: unknown) {
  if (typeof value !== 'string') return ''
  const trimmed = value.trim()
  return trimmed.length ? trimmed : ''
}

function columnIndex(ref: string) {
  const letters = ref.match(/^[A-Z]+/)?.[0] ?? ''
  return letters.split('').reduce((sum, char) => sum * 26 + char.charCodeAt(0) - 64, 0)
}

function escapeRegExp(value: string) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

function escapeXml(value: string) {
  return stripInvalidXmlChars(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
}

function stripInvalidXmlChars(value: string) {
  return value.replace(/[^\u0009\u000A\u000D\u0020-\uD7FF\uE000-\uFFFD]/g, '')
}

function xmlBytes(value: string) {
  return encoder.encode(value)
}

function buildCrc32Table() {
  const table = new Uint32Array(256)
  for (let i = 0; i < 256; i += 1) {
    let current = i
    for (let j = 0; j < 8; j += 1) {
      current = (current & 1) !== 0 ? 0xedb88320 ^ (current >>> 1) : current >>> 1
    }
    table[i] = current >>> 0
  }
  return table
}

function crc32(data: Uint8Array) {
  let crc = 0xffffffff
  for (let i = 0; i < data.length; i += 1) {
    crc = crc32Table[(crc ^ data[i]) & 0xff] ^ (crc >>> 8)
  }
  return (crc ^ 0xffffffff) >>> 0
}
