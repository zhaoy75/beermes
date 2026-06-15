import { expect, type Page } from '@playwright/test'
import { clickButton, fillField, textPattern } from './form-helpers'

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

  private routePanel() {
    return this.page
      .locator('section')
      .filter({ has: this.page.getByText(textPattern(['移動元', 'From Site'])) })
      .first()
  }

  private async selectOptionByLabelPart(selectIndex: number, labelPart: RegExp | string) {
    const select = this.routePanel().locator('select').nth(selectIndex)
    await expect(select).toBeVisible({ timeout: 30_000 })

    if (typeof labelPart === 'string') {
      await select.selectOption({ label: labelPart }).catch(async () => {
        await select.selectOption({ value: labelPart })
      })
      return
    }

    const options = select.locator('option')
    const count = await options.count()
    for (let index = 0; index < count; index += 1) {
      const option = options.nth(index)
      const label = (await option.textContent()) ?? ''
      if (!labelPart.test(label)) continue

      const value = await option.getAttribute('value')
      if (value) {
        await select.selectOption(value)
        return
      }
    }
    throw new Error(`Could not select ProductMove route option matching ${labelPart}`)
  }

  async gotoFastInternalTransfer() {
    await this.page.goto('/producedBeerMovementFast')
    await expect(this.page.locator('body')).toContainText(textPattern(['INTERNAL_TRANSFER', '社内移動']))
  }

  async postInternalTransfer(input: InternalTransferInput) {
    await this.selectOptionByLabelPart(0, input.fromSite)
    await this.selectOptionByLabelPart(1, input.toSite)

    const movedAtInput = this.routePanel().getByRole('textbox').first()
    await expect(movedAtInput).toBeVisible({ timeout: 30_000 })
    await movedAtInput.fill(input.movementDate)

    await fillField(this.page, ['Keyword', 'キーワード'], input.keyword)
    if (input.packageLabel) await fillField(this.page, ['Package', 'パッケージ'], input.packageLabel)
    if (input.unit) await fillField(this.page, ['Unit', '数量'], input.unit)
    if (input.volumeL) await fillField(this.page, ['Volume', '容量'], input.volumeL)
    await this.page.keyboard.press('Enter')
    await clickButton(this.page, ['Post', '登録'])
    await expect(this.page.locator('body')).toContainText(textPattern(['成功', '登録', 'success']), { timeout: 45_000 })
  }
}
