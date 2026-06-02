import { test } from '../fixtures/test'
import { isEnabled } from '../fixtures/env'
import { expectAmendedReportExists } from '../fixtures/supabase'
import { TaxReportEditorPage } from '../pages/TaxReportEditorPage'
import { TaxReportPage } from '../pages/TaxReportPage'
import { loadOperationScenario } from '../scenarios/operation-cycle'

test.describe('error and correction cycles', () => {
  test.skip(!isEnabled('E2E_RUN_FULL_OPERATION_CYCLE'), 'Set E2E_RUN_FULL_OPERATION_CYCLE=1 after restoring the E2E DB dump.')

  test('creates amendment for batch tax category or ABV correction after approval', async ({ authedPage, supabase }) => {
    const scenario = loadOperationScenario().errorCycles?.batchTaxInfoCorrection
    if (!scenario) {
      test.skip(true, 'No batchTaxInfoCorrection scenario is configured.')
      return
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

  test('creates amendment after movement package or quantity rollback', async ({ authedPage, supabase }) => {
    const scenario = loadOperationScenario().errorCycles?.movementRollbackCorrection
    if (!scenario) {
      test.skip(true, 'No movementRollbackCorrection scenario is configured.')
      return
    }

    const taxReport = new TaxReportPage(authedPage)
    await taxReport.goto()
    await taxReport.createReport({
      ...scenario.taxReport,
      declarationReason: scenario.taxReport.declarationReason ?? scenario.rollbackReason,
    })

    const editor = new TaxReportEditorPage(authedPage)
    await editor.expectLoaded()
    await editor.saveDraft()

    await expectAmendedReportExists(supabase, {
      taxYear: scenario.taxReport.taxYear,
      taxMonth: scenario.taxReport.taxMonth,
      reasonCode: scenario.taxReport.expectedReasonCode,
    })
  })

  test('creates amendment for batch add or delete correction', async ({ authedPage, supabase }) => {
    const scenario = loadOperationScenario().errorCycles?.batchAddDeleteCorrection
    if (!scenario) {
      test.skip(true, 'No batchAddDeleteCorrection scenario is configured.')
      return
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
