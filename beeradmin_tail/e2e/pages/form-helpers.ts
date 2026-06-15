import { expect, type Locator, type Page } from '@playwright/test'

const CONTROL_TIMEOUT = 30_000

export function textPattern(labels: string[]) {
  return new RegExp(labels.map((label) => label.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|'), 'i')
}

export async function clickButton(page: Page | Locator, labels: string[]) {
  const button = page.getByRole('button', { name: textPattern(labels) }).first()
  await expect(button).toBeVisible({ timeout: CONTROL_TIMEOUT })
  await expect(button).toBeEnabled({ timeout: CONTROL_TIMEOUT })
  await button.click()
}

export async function fillField(page: Page | Locator, labels: string[], value: string) {
  const pattern = textPattern(labels)
  const byLabel = page.getByLabel(pattern).first()
  if (await byLabel.isVisible({ timeout: 5_000 }).catch(() => false)) {
    await byLabel.fill(value)
    return
  }

  const byPlaceholder = page.getByPlaceholder(pattern).first()
  if (await byPlaceholder.isVisible({ timeout: 5_000 }).catch(() => false)) {
    await byPlaceholder.fill(value)
    return
  }

  throw new Error(`Could not find field: ${labels.join(' / ')}`)
}

export async function selectField(page: Page | Locator, labels: string[], valuePattern: RegExp | string) {
  const control = page.getByLabel(textPattern(labels)).first()
  await expect(control).toBeVisible({ timeout: CONTROL_TIMEOUT })
  const valueText = typeof valuePattern === 'string' ? valuePattern : undefined
  if (valueText) {
    await control.selectOption({ label: valueText }).catch(async () => {
      await control.selectOption({ value: valueText })
    })
    return
  }

  const optionPattern = valuePattern instanceof RegExp ? valuePattern : textPattern([valuePattern])
  const options = control.locator('option')
  const count = await options.count()
  for (let index = 0; index < count; index += 1) {
    const option = options.nth(index)
    const label = (await option.textContent()) ?? ''
    if (optionPattern.test(label)) {
      const value = await option.getAttribute('value')
      if (value) {
        await control.selectOption(value)
        return
      }
    }
  }
  throw new Error(`Could not select option for: ${labels.join(' / ')}`)
}

export async function expectToastOrBody(page: Page, labels: string[]) {
  await expect(page.locator('body')).toContainText(textPattern(labels), { timeout: CONTROL_TIMEOUT })
}
