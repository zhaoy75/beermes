import { expect, type Page } from '@playwright/test'
import { clickButton, fillField, textPattern } from './form-helpers'

function escapeRegExp(value: string) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

export type BatchCreateInput = {
  name: string
  plannedStart?: string
  plannedEnd?: string
}

export class BatchListPage {
  constructor(private readonly page: Page) {}

  async goto() {
    await this.page.goto('/batches')
    await expect(this.page.locator('body')).toContainText(textPattern(['バッチ管理', 'Batch Management']))
  }

  async createBatch(input: BatchCreateInput) {
    await clickButton(this.page, ['バッチ作成', 'Batch Create', 'Create Batch'])
    await fillField(this.page, ['バッチ名', 'Batch Name'], input.name)
    if (input.plannedStart) await fillField(this.page, ['開始日', 'Start Date'], input.plannedStart)
    if (input.plannedEnd) await fillField(this.page, ['終了日', 'End Date'], input.plannedEnd)
    await clickButton(this.page, ['作成', '保存', 'Confirm', 'Create', 'Save'])
    await expect(this.page.locator('body')).toContainText(input.name, { timeout: 30_000 })
  }

  async openBatchByName(name: string) {
    const row = this.page.getByRole('row', { name: new RegExp(escapeRegExp(name)) }).first()
    await expect(row).toBeVisible({ timeout: 30_000 })
    const editButton = row.getByRole('button', { name: textPattern(['編集', 'Edit']) }).first()
    if (await editButton.isVisible({ timeout: 2_000 }).catch(() => false)) {
      await editButton.click()
    } else {
      await row.click()
    }
    await this.page.waitForURL(/\/batches\/[^/]+$/)
  }
}
