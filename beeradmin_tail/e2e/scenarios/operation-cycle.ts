import fs from 'node:fs'
import path from 'node:path'
import { getOptionalEnv } from '../fixtures/env'
import type { ActualYieldInput } from '../pages/BatchEditPage'
import type { BatchCreateInput } from '../pages/BatchListPage'
import type { PackingEventInput } from '../pages/BatchPackingPage'
import type { InternalTransferInput } from '../pages/ProductMovePage'
import type { TaxReportCreateInput } from '../pages/TaxReportPage'

export type OperationCycle = {
  batch: BatchCreateInput
  actualYield: ActualYieldInput
  packingEvents: PackingEventInput[]
  internalTransfers?: InternalTransferInput[]
  taxReport: TaxReportCreateInput & {
    approve?: boolean
    priorCumulativeTaxAmountYen?: string
  }
}

export type AmendmentCycle = {
  movement?: InternalTransferInput
  taxReport: TaxReportCreateInput & {
    expectedReasonCode: string
  }
}

export type ErrorCycle = {
  batchTaxInfoCorrection?: {
    taxReport: TaxReportCreateInput & {
      expectedReasonCode: string
    }
  }
  movementRollbackCorrection?: {
    rollbackReason: string
    taxReport: TaxReportCreateInput & {
      expectedReasonCode: string
    }
  }
  batchAddDeleteCorrection?: {
    taxReport: TaxReportCreateInput & {
      expectedReasonCode: string
    }
  }
}

export type OperationScenario = {
  normalCycles: OperationCycle[]
  amendmentMissingMovement?: AmendmentCycle
  errorCycles?: ErrorCycle
}

const defaultRunId = getOptionalEnv('E2E_RUN_ID') ?? `run-${Date.now()}`

const defaultScenario: OperationScenario = {
  normalCycles: [
    {
      batch: {
        name: `E2E-2026-06-normal-${defaultRunId}`,
        plannedStart: '2026-06-01',
        plannedEnd: '2026-06-05',
      },
      actualYield: {
        actualStart: '2026-06-01',
        volumeL: '1000',
        uomLabel: /L|リットル/i,
        siteLabel: /製造|BREWERY_MANUFACTUR|Brewery/i,
      },
      packingEvents: [
        {
          type: 'filling',
          eventDate: '2026-06-10',
          tankStartVolumeL: '1000',
          tankLeftVolumeL: '0',
          fillingLines: [
            {
              packageLabel: /瓶|Bottle|330/i,
              lotCode: `E2E-2026-06-BTL-${defaultRunId}`,
              containerCount: '100',
            },
          ],
        },
        {
          type: 'ship',
          eventDate: '2026-06-15',
          quantityL: '33',
          siteLabel: /OTHER_BREWERY|社外|外部/i,
        },
        {
          type: 'transfer',
          eventDate: '2026-06-16',
          quantityL: '10',
          siteLabel: /BREWERY_STORAGE|倉庫|Storage/i,
        },
        {
          type: 'loss',
          eventDate: '2026-06-17',
          quantityL: '1',
        },
        {
          type: 'dispose',
          eventDate: '2026-06-18',
          quantityL: '1',
        },
      ],
      taxReport: {
        taxYear: 2026,
        taxMonth: 6,
        declarationType: 'on_time',
        priorCumulativeTaxAmountYen: '0',
        approve: true,
      },
    },
    {
      batch: {
        name: `E2E-2026-07-normal-${defaultRunId}`,
        plannedStart: '2026-07-01',
        plannedEnd: '2026-07-05',
      },
      actualYield: {
        actualStart: '2026-07-01',
        volumeL: '800',
        uomLabel: /L|リットル/i,
        siteLabel: /製造|BREWERY_MANUFACTUR|Brewery/i,
      },
      packingEvents: [
        {
          type: 'filling',
          eventDate: '2026-07-10',
          tankStartVolumeL: '800',
          tankLeftVolumeL: '0',
          fillingLines: [
            {
              packageLabel: /樽|Keg|瓶|Bottle/i,
              lotCode: `E2E-2026-07-PKG-${defaultRunId}`,
              containerCount: '20',
              volumeL: '200',
            },
          ],
        },
        {
          type: 'ship',
          eventDate: '2026-07-20',
          quantityL: '200',
          siteLabel: /OTHER_BREWERY|社外|外部/i,
        },
      ],
      taxReport: {
        taxYear: 2026,
        taxMonth: 7,
        declarationType: 'on_time',
        approve: true,
      },
    },
    {
      batch: {
        name: `E2E-2027-03-year-end-${defaultRunId}`,
        plannedStart: '2027-03-01',
        plannedEnd: '2027-03-05',
      },
      actualYield: {
        actualStart: '2027-03-01',
        volumeL: '600',
        uomLabel: /L|リットル/i,
        siteLabel: /製造|BREWERY_MANUFACTUR|Brewery/i,
      },
      packingEvents: [
        {
          type: 'filling',
          eventDate: '2027-03-10',
          tankStartVolumeL: '600',
          tankLeftVolumeL: '0',
          fillingLines: [
            {
              packageLabel: /瓶|Bottle|缶|Can/i,
              lotCode: `E2E-2027-03-PKG-${defaultRunId}`,
              containerCount: '50',
              volumeL: '100',
            },
          ],
        },
        {
          type: 'ship',
          eventDate: '2027-03-20',
          quantityL: '100',
          siteLabel: /OTHER_BREWERY|社外|外部/i,
        },
      ],
      taxReport: {
        taxYear: 2027,
        taxMonth: 3,
        declarationType: 'on_time',
        approve: true,
      },
    },
  ],
  amendmentMissingMovement: {
    taxReport: {
      taxYear: 2026,
      taxMonth: 6,
      declarationType: 'amended',
      amendmentReasonCode: 'movement_added',
      declarationReason: 'E2E missing movement registration correction',
      expectedReasonCode: 'movement_added',
    },
  },
}

function revivePatterns(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(revivePatterns)
  if (!value || typeof value !== 'object') return value

  const result: Record<string, unknown> = {}
  for (const [key, item] of Object.entries(value)) {
    if (typeof item === 'string' && item.startsWith('/') && item.lastIndexOf('/') > 0) {
      const lastSlash = item.lastIndexOf('/')
      result[key] = new RegExp(item.slice(1, lastSlash), item.slice(lastSlash + 1))
    } else {
      result[key] = revivePatterns(item)
    }
  }
  return result
}

export function loadOperationScenario() {
  const scenarioFile = getOptionalEnv('E2E_OPERATION_SCENARIO_FILE')
  if (!scenarioFile) return defaultScenario

  const resolved = path.resolve(process.cwd(), scenarioFile)
  const parsed = JSON.parse(fs.readFileSync(resolved, 'utf8')) as unknown
  return revivePatterns(parsed) as OperationScenario
}
