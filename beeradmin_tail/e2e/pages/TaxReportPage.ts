import { expect, type Page } from '@playwright/test'
import { clickButton, fillField, selectField, textPattern } from './form-helpers'

export type TaxReportCreateInput = {
  taxYear: number
  taxMonth: number
  declarationType?: 'on_time' | 'late' | 'amended'
  amendmentReasonCode?: string
  declarationReason?: string
}

export class TaxReportPage {
  constructor(private readonly page: Page) {}

  async goto() {
    await this.page.goto('/taxReports')
    await expect(this.page.locator('body')).toContainText(textPattern(['酒税申告', 'Tax Report']))
  }

  async createReport(input: TaxReportCreateInput) {
    await clickButton(this.page, ['申告書作成', 'Create'])
    await selectField(this.page, ['年', 'Year'], String(input.taxYear))
    await selectField(this.page, ['月', 'Month'], String(input.taxMonth))
    if (input.declarationType) {
      await selectField(this.page, ['申告区分', 'Declaration'], input.declarationType)
    }
    if (input.amendmentReasonCode) {
      await selectField(this.page, ['修正理由', 'Amendment reason'], input.amendmentReasonCode)
    }
    if (input.declarationReason) {
      await fillField(this.page, ['理由', 'Reason'], input.declarationReason)
    }
    await clickButton(this.page, ['生成', 'Create', 'Next'])
    await this.page.waitForURL(/\/taxReports\/(new|[^/]+)/, { timeout: 45_000 })
  }

  async openReport(periodText: string) {
    await this.page.getByRole('link', { name: new RegExp(periodText) }).first().click()
    await this.page.waitForURL(/\/taxReports\/[^/]+/)
  }
}

