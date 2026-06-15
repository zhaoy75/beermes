import { expect, type Page } from '@playwright/test'
import { clickButton, fillField, selectField, textPattern } from './form-helpers'

export type FillingLineInput = {
  packageLabel: RegExp | string
  lotCode: string
  containerCount?: string
  volumeL?: string
  sample?: boolean
}

export type PackingEventInput = {
  type: 'filling' | 'ship' | 'transfer' | 'loss' | 'dispose'
  eventDate: string
  quantityL?: string
  siteLabel?: RegExp | string
  memo?: string
  tankStartVolumeL?: string
  tankLeftVolumeL?: string
  fillingLines?: FillingLineInput[]
}

const packingTypeLabels: Record<PackingEventInput['type'], string[]> = {
  filling: ['詰口', 'Filling'],
  ship: ['外部製造場移動', 'Ship'],
  transfer: ['社内移動', 'Transfer'],
  loss: ['Loss', '欠減'],
  dispose: ['Dispose', '廃棄'],
}

export class BatchPackingPage {
  constructor(private readonly page: Page) {}

  private activePanel() {
    return this.page
      .locator('.fixed.inset-0')
      .filter({ has: this.page.getByRole('heading', { name: textPattern(['移送詰口管理', 'Packing']) }) })
      .last()
  }

  async expectLoaded() {
    await expect(this.page.locator('body')).toContainText(textPattern(['Packing', '詰口']))
  }

  async createEvent(input: PackingEventInput) {
    await clickButton(this.page, ['新規登録', 'New'])
    const panel = this.activePanel()
    await expect(panel).toBeVisible({ timeout: 30_000 })

    await clickButton(panel, packingTypeLabels[input.type])
    await fillField(panel, ['Event date', '日付', 'Movement Date'], input.eventDate)

    if (input.memo) await fillField(panel, ['Memo', 'メモ', '摘要'], input.memo)

    if (input.type === 'filling') {
      if (input.tankStartVolumeL) {
        await fillField(panel, ['タンク詰め前 容量', 'Tank Fill Start Volume'], input.tankStartVolumeL)
      }
      if (input.tankLeftVolumeL) {
        await fillField(panel, ['タンク残 容量', 'Tank Fill Left Volume'], input.tankLeftVolumeL)
      }
      for (const line of input.fillingLines ?? []) {
        await this.addFillingLine(panel, line)
      }
    } else {
      if (input.quantityL) await fillField(panel, ['Quantity', '数量', 'Volume'], input.quantityL)
      if (input.siteLabel) await selectField(panel, ['Site', 'サイト', '移動先'], input.siteLabel)
    }

    await clickButton(panel, ['保存', 'Save'])
    await expect(this.page.locator('body')).toContainText(textPattern(['成功', '保存', 'success']), { timeout: 45_000 })
  }

  private async addFillingLine(panel: ReturnType<BatchPackingPage['activePanel']>, line: FillingLineInput) {
    const packageSelects = panel.locator('table tbody tr select')
    const before = await packageSelects.count()

    await clickButton(panel, ['詰口を追加', 'Add Filling'])
    await expect(packageSelects).toHaveCount(before + 1, { timeout: 30_000 })

    const row = packageSelects.nth(before).locator('xpath=ancestor::tr')
    await selectField(row, ['Package type', '詰口種別', 'Package'], line.packageLabel)
    await fillField(row, ['lot_code', 'Lot Code', 'ロット'], line.lotCode)
    if (line.containerCount) await fillField(row, ['容器数', 'Container count', 'Unit'], line.containerCount)
    if (line.volumeL) await fillField(row, ['総充填容量', 'Total filled volume', 'Volume'], line.volumeL)
    if (line.sample) {
      const sample = row.getByRole('checkbox', { name: textPattern(['sample', 'サンプル']) }).first()
      await sample.check()
    }
  }
}
