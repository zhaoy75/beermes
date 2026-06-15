import { expect, type Page } from '@playwright/test'
import { clickButton, fillField, textPattern } from './form-helpers'

export type TaxReportCreateInput = {
  taxYear: number
  taxMonth: number
  declarationType?: 'on_time' | 'late' | 'amended'
  amendmentReasonCode?: string
  declarationReason?: string
}

export class TaxReportPage {
  constructor(private readonly page: Page) {}

  private createPrompt() {
    return this.page
      .locator('.fixed.inset-0')
      .filter({ has: this.page.getByRole('heading', { name: textPattern(['申告書作成', 'Create']) }) })
      .last()
  }

  async goto() {
    await this.page.goto('/taxReports')
    await expect(this.page.locator('body')).toContainText(textPattern(['酒税申告', 'Tax Report']))
  }

  async createReport(input: TaxReportCreateInput) {
    await clickButton(this.page, ['申告書作成', 'Create'])
    const prompt = this.createPrompt()
    await expect(prompt).toBeVisible({ timeout: 30_000 })

    const yearInput = prompt.locator('input[type="number"]').first()
    await expect(yearInput).toBeVisible({ timeout: 30_000 })
    await yearInput.fill(String(input.taxYear))

    const monthSelect = prompt.locator('select').nth(1)
    await expect(monthSelect).toBeVisible({ timeout: 30_000 })
    await monthSelect.selectOption(String(input.taxMonth))

    if (input.declarationType) {
      const declarationTypeSelect = prompt.locator('select').nth(2)
      await expect(declarationTypeSelect).toBeVisible({ timeout: 30_000 })
      await declarationTypeSelect.selectOption(input.declarationType)
    }
    if (input.amendmentReasonCode) {
      const amendmentReasonSelect = prompt.locator('select').nth(4)
      await expect(amendmentReasonSelect).toBeVisible({ timeout: 30_000 })
      await amendmentReasonSelect.selectOption(input.amendmentReasonCode)
    }
    if (input.declarationReason) {
      await fillField(prompt, ['理由', 'Reason'], input.declarationReason)
    }

    const primaryButton = prompt.locator('footer').getByRole('button').last()
    await expect(primaryButton).toBeEnabled({ timeout: 30_000 })
    await Promise.all([
      this.page.waitForURL(/\/taxReports\/(new|[^/]+)/, { timeout: 45_000 }),
      primaryButton.click(),
    ])
  }

  async openReport(periodText: string) {
    await this.page.getByRole('link', { name: new RegExp(periodText) }).first().click()
    await this.page.waitForURL(/\/taxReports\/[^/]+/)
  }
}
