import { test } from '../fixtures/test'
import { isEnabled } from '../fixtures/env'
import { expectAmendedReportExists } from '../fixtures/supabase'
import { ProductMovePage } from '../pages/ProductMovePage'
import { TaxReportEditorPage } from '../pages/TaxReportEditorPage'
import { TaxReportPage } from '../pages/TaxReportPage'
import { loadOperationScenario } from '../scenarios/operation-cycle'

test.describe('amended liquor-tax report cycle', () => {
  test.skip(!isEnabled('E2E_RUN_FULL_OPERATION_CYCLE'), 'Set E2E_RUN_FULL_OPERATION_CYCLE=1 after restoring the E2E DB dump.')

  test('creates an amended report after a missing movement is registered', async ({ authedPage, supabase }) => {
    const scenario = loadOperationScenario().amendmentMissingMovement
    if (!scenario) {
      test.skip(true, 'No amendmentMissingMovement scenario is configured.')
      return
    }

    if (scenario.movement) {
      const movement = new ProductMovePage(authedPage)
      await movement.gotoFastInternalTransfer()
      await movement.postInternalTransfer(scenario.movement)
    }

    const taxReport = new TaxReportPage(authedPage)
    await taxReport.goto()
    await taxReport.createReport(scenario.taxReport)

    const editor = new TaxReportEditorPage(authedPage)
    await editor.expectLoaded()
    await editor.saveDraft()

    await expectAmendedReportExists(supabase, {
      taxYear: scenario.taxReport.taxYear,
      taxMonth: scenario.taxReport.taxMonth,
      reasonCode: scenario.taxReport.expectedReasonCode,
    })
  })
})
