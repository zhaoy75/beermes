import { expect, type Page } from '@playwright/test'
import { clickButton, fillField, selectField, textPattern } from './form-helpers'

export class TaxReportEditorPage {
  constructor(private readonly page: Page) {}

  async expectLoaded() {
    await expect(this.page.locator('body')).toContainText(textPattern(['申告書編集', 'Tax Report']))
  }

  async saveDraft() {
    const saveButton = this.page.getByRole('button', { name: textPattern(['保存', 'Save']) }).last()
    await expect(saveButton).toBeVisible({ timeout: 30_000 })
    await expect(saveButton).toBeEnabled({ timeout: 30_000 })
    await saveButton.click()
    await expect(this.page.locator('body')).toContainText(textPattern(['保存', 'success', '成功']), { timeout: 45_000 })
  }

  async approve() {
    await selectField(this.page, ['ステータス', 'Status'], /submitted|提出|submitted/i)
    await this.saveDraft()
    await selectField(this.page, ['ステータス', 'Status'], /approved|承認|approved/i)
    await this.saveDraft()
  }

  async setPriorCumulativeTaxAmount(amountYen: string) {
    await clickButton(this.page, ['軽減税額', 'Reduced Tax'])
    await clickButton(this.page, ['編集', 'Edit'])
    await fillField(this.page, ['前月までの当年度酒税累計額', 'Prior cumulative'], amountYen)
    await this.saveDraft()
  }
}
