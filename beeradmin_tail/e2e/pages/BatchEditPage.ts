import { expect, type Page } from '@playwright/test'
import { clickButton, fillField, selectField, textPattern } from './form-helpers'

export type ActualYieldInput = {
  actualStart: string
  volumeL: string
  uomLabel: RegExp | string
  siteLabel: RegExp | string
}

export class BatchEditPage {
  constructor(private readonly page: Page) {}

  async expectLoaded() {
    await expect(this.page.locator('body')).toContainText(textPattern(['バッチ実績入力', 'Batch Actual Entry']))
  }

  async saveActualStart(actualStart: string) {
    await fillField(this.page, ['実績開始日', 'Actual Start'], actualStart)
    await clickButton(this.page, ['保存', 'Save'])
  }

  async enterActualYield(input: ActualYieldInput) {
    await this.saveActualStart(input.actualStart)
    await clickButton(this.page, ['実績生産量を入力', 'Actual Yield'])
    await fillField(this.page, ['生産量', 'Actual Yield', 'Quantity'], input.volumeL)
    await selectField(this.page, ['単位', 'UOM', 'Unit'], input.uomLabel)
    await selectField(this.page, ['製造場', 'サイト', 'Site'], input.siteLabel)
    await clickButton(this.page, ['保存', '登録', 'Save'])
    await expect(this.page.locator('body')).toContainText(textPattern(['成功', '保存', 'success']))
  }

  async openPacking() {
    await clickButton(this.page, ['移送詰口管理', 'Packing'])
    await this.page.waitForURL(/\/batches\/[^/]+\/packing$/)
  }
}

