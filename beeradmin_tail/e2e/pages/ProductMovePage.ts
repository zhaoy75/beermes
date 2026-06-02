import { expect, type Page } from '@playwright/test'
import { clickButton, fillField, selectField, textPattern } from './form-helpers'

export type InternalTransferInput = {
  fromSite: RegExp | string
  toSite: RegExp | string
  movementDate: string
  keyword: string
  packageLabel?: string
  unit?: string
  volumeL?: string
}

export class ProductMovePage {
  constructor(private readonly page: Page) {}

  async gotoFastInternalTransfer() {
    await this.page.goto('/producedBeerMovementFast')
    await expect(this.page.locator('body')).toContainText(textPattern(['INTERNAL_TRANSFER', '社内移動']))
  }

  async postInternalTransfer(input: InternalTransferInput) {
    await selectField(this.page, ['From Site', '移動元'], input.fromSite)
    await selectField(this.page, ['To Site', '移動先'], input.toSite)
    await fillField(this.page, ['Movement Date', '移動日'], input.movementDate)
    await fillField(this.page, ['Keyword', 'キーワード'], input.keyword)
    if (input.packageLabel) await fillField(this.page, ['Package', 'パッケージ'], input.packageLabel)
    if (input.unit) await fillField(this.page, ['Unit', '数量'], input.unit)
    if (input.volumeL) await fillField(this.page, ['Volume', '容量'], input.volumeL)
    await this.page.keyboard.press('Enter')
    await clickButton(this.page, ['Post', '登録'])
    await expect(this.page.locator('body')).toContainText(textPattern(['成功', '登録', 'success']), { timeout: 45_000 })
  }
}

