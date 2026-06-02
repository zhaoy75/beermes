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

  async expectLoaded() {
    await expect(this.page.locator('body')).toContainText(textPattern(['Packing', '詰口']))
  }

  async createEvent(input: PackingEventInput) {
    await clickButton(this.page, ['新規登録', 'New'])
    await clickButton(this.page, packingTypeLabels[input.type])
    await fillField(this.page, ['Event date', '日付', 'Movement Date'], input.eventDate)

    if (input.memo) await fillField(this.page, ['Memo', 'メモ', '摘要'], input.memo)

    if (input.type === 'filling') {
      if (input.tankStartVolumeL) {
        await fillField(this.page, ['タンク詰め前 容量', 'Tank Fill Start Volume'], input.tankStartVolumeL)
      }
      if (input.tankLeftVolumeL) {
        await fillField(this.page, ['タンク残 容量', 'Tank Fill Left Volume'], input.tankLeftVolumeL)
      }
      for (const line of input.fillingLines ?? []) {
        await this.addFillingLine(line)
      }
    } else {
      if (input.quantityL) await fillField(this.page, ['Quantity', '数量', 'Volume'], input.quantityL)
      if (input.siteLabel) await selectField(this.page, ['Site', 'サイト', '移動先'], input.siteLabel)
    }

    await clickButton(this.page, ['保存', 'Save'])
    await expect(this.page.locator('body')).toContainText(textPattern(['成功', '保存', 'success']), { timeout: 45_000 })
  }

  private async addFillingLine(line: FillingLineInput) {
    await clickButton(this.page, ['詰口を追加', 'Add Filling'])
    const rows = this.page.locator('table tbody tr')
    const row = rows.last()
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

