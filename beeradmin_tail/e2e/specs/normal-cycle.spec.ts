import type { Page } from '@playwright/test'
import { test } from '../fixtures/test'
import { isEnabled } from '../fixtures/env'
import { expectReportExists } from '../fixtures/supabase'
import { BatchEditPage } from '../pages/BatchEditPage'
import { BatchListPage } from '../pages/BatchListPage'
import { BatchPackingPage } from '../pages/BatchPackingPage'
import { ProductMovePage } from '../pages/ProductMovePage'
import { TaxReportEditorPage } from '../pages/TaxReportEditorPage'
import { TaxReportPage } from '../pages/TaxReportPage'
import { loadOperationScenario, type OperationCycle } from '../scenarios/operation-cycle'

async function executeCycle(page: Page, cycle: OperationCycle) {
  const batchList = new BatchListPage(page)
  await batchList.goto()
  await batchList.createBatch(cycle.batch)
  await batchList.openBatchByName(cycle.batch.name)

  const batchEdit = new BatchEditPage(page)
  await batchEdit.expectLoaded()
  await batchEdit.enterActualYield(cycle.actualYield)
  await batchEdit.openPacking()

  const packing = new BatchPackingPage(page)
  await packing.expectLoaded()
  for (const event of cycle.packingEvents) {
    await packing.createEvent(event)
  }

  for (const transfer of cycle.internalTransfers ?? []) {
    const movement = new ProductMovePage(page)
    await movement.gotoFastInternalTransfer()
    await movement.postInternalTransfer(transfer)
  }
}

test.describe('normal brewery operation and liquor-tax cycle', () => {
  test.describe.configure({ mode: 'serial' })
  test.skip(!isEnabled('E2E_RUN_FULL_OPERATION_CYCLE'), 'Set E2E_RUN_FULL_OPERATION_CYCLE=1 after restoring the E2E DB dump.')

  for (const cycle of loadOperationScenario().normalCycles) {
    test(`creates operation cycle and tax report for ${cycle.taxReport.taxYear}/${cycle.taxReport.taxMonth}`, async ({
      authedPage,
      supabase,
    }) => {
      await executeCycle(authedPage, cycle)

      const taxReport = new TaxReportPage(authedPage)
      await taxReport.goto()
      await taxReport.createReport(cycle.taxReport)

      const editor = new TaxReportEditorPage(authedPage)
      await editor.expectLoaded()
      if (cycle.taxReport.priorCumulativeTaxAmountYen) {
        await editor.setPriorCumulativeTaxAmount(cycle.taxReport.priorCumulativeTaxAmountYen)
      } else {
        await editor.saveDraft()
      }
      if (cycle.taxReport.approve) await editor.approve()

      await expectReportExists(supabase, {
        taxYear: cycle.taxReport.taxYear,
        taxMonth: cycle.taxReport.taxMonth,
        status: cycle.taxReport.approve ? 'approved' : undefined,
        declarationType: cycle.taxReport.declarationType,
      })
    })
  }
})
