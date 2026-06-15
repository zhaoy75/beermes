import { expect, test, type Locator, type Page } from '@playwright/test'
import { isEnabled, requireEnv } from '../fixtures/env'

const PACKAGE_IDS = {
  keg15: '010dd118-a7ec-4cd7-9d4a-7bbc0c9a4073',
  can350: '06eaa26c-09a9-4399-b991-7462fc9e1429',
  package9f: '9f2246f7-4ffd-41e6-a489-3668c664f242',
} as const

function escapeRegExp(value: string) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

function activePackingPanel(page: Page) {
  return page
    .locator('.fixed.inset-0')
    .filter({ has: page.getByRole('heading', { name: '移送詰口管理' }) })
    .last()
}

function taxReportCreatePrompt(page: Page) {
  return page
    .locator('.fixed.inset-0')
    .filter({ has: page.getByRole('heading', { name: '申告書作成' }) })
    .last()
}

function fillingPackageSelects(page: Page) {
  return page.locator(
    Object.values(PACKAGE_IDS)
      .map((packageId) => `table tbody tr select:has(option[value="${packageId}"])`)
      .join(', '),
  )
}

async function addFillingLine(page: Page) {
  const packageSelects = fillingPackageSelects(page)
  const before = await packageSelects.count()

  await page.getByRole('button', { name: '詰口を追加' }).last().click()
  await expect(packageSelects).toHaveCount(before + 1, { timeout: 30_000 })

  const packageSelect = packageSelects.nth(before)
  await expect(packageSelect).toBeVisible({ timeout: 30_000 })
  return packageSelect.locator('xpath=ancestor::tr')
}

async function addFavoriteFillingLine(page: Page, packageLabel: string | RegExp, packageId: string) {
  const packageSelects = fillingPackageSelects(page)
  const before = await packageSelects.count()
  const favoriteButton = page.getByRole('button', { name: packageLabel }).last()

  if (await favoriteButton.isVisible({ timeout: 2_000 }).catch(() => false)) {
    await favoriteButton.click()
  } else {
    const row = await addFillingLine(page)
    await selectFillingLinePackage(row, packageId)
    return row
  }
  await expect(packageSelects).toHaveCount(before + 1, { timeout: 30_000 })

  const packageSelect = packageSelects.nth(before)
  await expect(packageSelect).toBeVisible({ timeout: 30_000 })
  return packageSelect.locator('xpath=ancestor::tr')
}

async function selectFillingLinePackage(row: Locator, packageId: string) {
  const packageSelect = row.locator('select').first()
  await expect(packageSelect).toBeVisible({ timeout: 30_000 })
  await expect(packageSelect.locator(`option[value="${packageId}"]`)).toHaveCount(1, { timeout: 30_000 })
  await packageSelect.selectOption(packageId)
}

async function addFillingLineWithPackage(page: Page, packageId: string) {
  const row = await addFillingLine(page)
  await selectFillingLinePackage(row, packageId)
  return row
}

async function fillFillingLineQuantity(row: Locator, quantity: string) {
  const quantityInput = row.getByRole('spinbutton').first()
  await expect(quantityInput).toBeVisible({ timeout: 30_000 })
  await quantityInput.fill(quantity)
}

async function fillFillingLineTotalVolume(row: Locator, volume: string) {
  const totalVolumeInput = row.locator('td').nth(4).locator('input')
  await expect(totalVolumeInput).toBeVisible({ timeout: 30_000 })
  await totalVolumeInput.fill(volume)
}

async function saveActivePackingPanel(page: Page) {
  const panel = activePackingPanel(page)
  await expect(panel).toBeVisible({ timeout: 30_000 })
  const saveButton = panel.getByRole('button', { name: '保存' }).last()
  await expect(saveButton).toBeEnabled({ timeout: 30_000 })
  await saveButton.click()
}

async function closeActivePackingPanel(page: Page) {
  const panel = activePackingPanel(page)
  await expect(panel).toBeVisible({ timeout: 30_000 })
  await panel.getByRole('button', { name: '閉じる' }).click()
  await expect(panel).toBeHidden({ timeout: 30_000 })
}

async function openProducedBeerInventory(page: Page) {
  await page.getByRole('button', { name: '在庫管理' }).click()
  await Promise.all([
    page.waitForURL(/\/producedBeerInventory(?:\?.*)?$/, { timeout: 30_000 }),
    page.getByRole('link', { name: 'ビール在庫管理' }).click(),
  ])
  await expect(page.getByLabel('非パッケージを表示')).toBeVisible({ timeout: 30_000 })
}

async function showNonPackageInventory(page: Page) {
  const showNonPackage = page.getByLabel('非パッケージを表示')
  await expect(showNonPackage).toBeVisible({ timeout: 30_000 })
  await showNonPackage.check()
  await expect(showNonPackage).toBeChecked()
}

async function openAndCloseBatchLotDagForBatch(page: Page, batchCode: string) {
  const batchInventoryRow = page.getByRole('row', { name: new RegExp(escapeRegExp(batchCode)) }).first()
  await expect(batchInventoryRow).toBeVisible({ timeout: 30_000 })

  const lotButton = batchInventoryRow.locator('td').nth(1).getByRole('button').first()
  await expect(lotButton).toBeVisible({ timeout: 30_000 })
  const lotCode = (await lotButton.textContent())?.trim()
  if (!lotCode) throw new Error(`Visible lot code for batch ${batchCode} was not found`)
  const siteLabel = (await batchInventoryRow.locator('td').nth(11).textContent())?.trim()
  if (!siteLabel) throw new Error(`Visible site label for batch ${batchCode} was not found`)

  await lotButton.click()

  const lotDagDialog = page
    .locator('.fixed.inset-0')
    .filter({ has: page.getByRole('heading', { name: 'バッチのロット移入出図' }) })
    .last()
  await expect(lotDagDialog).toBeVisible({ timeout: 30_000 })
  await lotDagDialog.getByRole('button', { name: '閉じる' }).click()
  await expect(lotDagDialog).toBeHidden({ timeout: 30_000 })
  return { lotCode, siteLabel }
}

async function selectInventorySearchRowForLot(page: Page, lotCode: string, batchCode: string) {
  const dialog = page.getByRole('dialog', { name: '在庫検索' })
  await expect(dialog).toBeVisible({ timeout: 30_000 })

  const showNonPackage = dialog.getByLabel('非パッケージを表示')
  await expect(showNonPackage).toBeVisible({ timeout: 30_000 })
  await showNonPackage.check()

  const keywordInput = dialog.getByPlaceholder('ロットコード、バーコード、バッチコードなどで検索')
  await expect(keywordInput).toBeVisible({ timeout: 30_000 })
  await keywordInput.fill(lotCode)

  const selectableRows = dialog.locator('tbody tr:has(input[type="checkbox"])')
  let resultEntry = selectableRows.filter({ hasText: lotCode }).first()
  if (!(await resultEntry.isVisible({ timeout: 10_000 }).catch(() => false))) {
    await keywordInput.fill(batchCode)
    resultEntry = selectableRows.filter({ hasText: batchCode }).first()
  }
  await expect(resultEntry).toBeVisible({ timeout: 30_000 })

  const selectRowCheckbox = resultEntry.getByLabel('在庫行を選択')
  await expect(selectRowCheckbox).toBeVisible({ timeout: 30_000 })
  await selectRowCheckbox.check()

  await expect(dialog.getByText('1件選択中')).toBeVisible({ timeout: 30_000 })
  await dialog.getByRole('button', { name: '移出登録' }).click()
  await expect(dialog).toBeHidden({ timeout: 30_000 })
}

async function openInventorySearchDialog(page: Page) {
  const dialog = page.getByRole('dialog', { name: '在庫検索' })
  if (await dialog.isVisible().catch(() => false)) return

  await page.getByRole('heading', { name: '明細入力' }).click()
  await page.keyboard.press('ControlOrMeta+I')
  await expect(dialog).toBeVisible({ timeout: 30_000 })
}

async function selectOptionByPartialLabel(select: Locator, labelPart: string) {
  const option = select.locator('option').filter({ hasText: labelPart }).first()
  await expect(option).toBeAttached({ timeout: 30_000 })
  const value = await option.getAttribute('value')
  if (!value) throw new Error(`Option containing "${labelPart}" was not found`)
  await select.selectOption(value)
  return value
}

async function selectProductMoveRoute(page: Page, fromSiteLabel: string) {
  const fromSiteSelect = page.locator('select').nth(1)
  const toSiteSelect = page.locator('select').nth(2)
  const fromSiteValue = await selectOptionByPartialLabel(fromSiteSelect, fromSiteLabel)
  const preferredToSiteValue = 'fb13f7bd-94ae-48ca-bad1-96d3c4abc721'
  const fallbackToSiteValue = 'c7f93411-97be-4a28-a3eb-4eaf79c6ba7e'
  await toSiteSelect.selectOption(fromSiteValue === preferredToSiteValue ? fallbackToSiteValue : preferredToSiteValue)
}

async function createTaxReportForMonth(page: Page, taxYear: string, taxMonth: string) {
  await page.getByRole('button', { name: '申告書作成' }).click()

  const prompt = taxReportCreatePrompt(page)
  await expect(prompt).toBeVisible({ timeout: 30_000 })
  const yearInput = prompt.locator('input[type="number"]').first()
  await expect(yearInput).toBeVisible({ timeout: 30_000 })
  await yearInput.fill(taxYear)

  const monthSelect = prompt.locator('select').nth(1)
  await expect(monthSelect).toBeVisible({ timeout: 30_000 })
  await monthSelect.selectOption(taxMonth)

  const generateButton = prompt.locator('footer').getByRole('button').last()
  await expect(generateButton).toBeEnabled({ timeout: 30_000 })
  await Promise.all([
    page.waitForURL(/\/taxReports\/(new|[^/]+)/, { timeout: 45_000 }),
    generateButton.click(),
  ])
}

async function saveTaxReportDraft(page: Page) {
  const saveButton = page.getByRole('button', { name: '保存' }).last()
  await expect(saveButton).toBeEnabled({ timeout: 30_000 })
  await saveButton.click()
  await expect(page.locator('body')).toContainText(/保存|成功|success/i, { timeout: 45_000 })
}

test('test', async ({ page }) => {
  // test.skip(!isEnabled('E2E_RUN_RECORDED_OPERATION'), 'Set E2E_RUN_RECORDED_OPERATION=1 to run the write-heavy recorded operation.')

  const batchCode = `BAUTOMATICTEST${Date.now()}`
  let firstLotCode = batchCode
  let firstLotSiteLabel = ''

  await page.goto('/signin?redirect=%2F');
  await page.getByRole('textbox', { name: 'メールアドレス*' }).click();
  await page.getByRole('textbox', { name: 'メールアドレス*' }).fill(requireEnv('E2E_USER_EMAIL'));
  await page.getByRole('textbox', { name: 'メールアドレス*' }).press('Tab');
  await page.getByRole('textbox', { name: 'パスワード*' }).fill(requireEnv('E2E_USER_PASSWORD'));
  await page.getByText('ログイン状態を保持').click();
  await page.getByRole('button', { name: 'サインイン' }).click();
  await page.getByRole('button', { name: 'バッチ作成' }).click();
  await page.getByRole('textbox', { name: 'バッチコード' }).click();
  await page.getByRole('textbox', { name: 'バッチコード' }).fill(batchCode);
  const recipeSelect = page.locator('#recipeId')
  if (await recipeSelect.isVisible()) {
    const firstRecipeOption = recipeSelect.locator('option[value]:not([value=""])').first()
    await expect(firstRecipeOption).toBeAttached({ timeout: 30_000 })
    await recipeSelect.selectOption((await firstRecipeOption.getAttribute('value')) ?? '')
  }
  const createButton = page.getByRole('button', { name: '作成', exact: true })
  await expect(createButton).toBeEnabled({ timeout: 30_000 })
  await createButton.click();
  await expect(createButton).toBeHidden({ timeout: 30_000 })
  const createdBatchRow = page.getByRole('row', { name: new RegExp(batchCode) }).first()
  await expect(createdBatchRow).toBeVisible({ timeout: 30_000 })
  const createdBatchEditButton = createdBatchRow.getByRole('button', { name: /編集|Edit/i }).first()
  await Promise.all([
    page.waitForURL(/\/batches\/[^/]+$/, { timeout: 30_000 }),
    (async () => {
      if (await createdBatchEditButton.isVisible().catch(() => false)) {
        await createdBatchEditButton.click()
      } else {
        await createdBatchRow.locator('td').nth(1).click()
      }
    })(),
  ])
  await expect(page.getByLabel('ステータス')).toBeVisible({ timeout: 30_000 })
  await page.getByLabel('ステータス').selectOption('in_progress');
  await page.getByRole('button', { name: '変更する' }).click();
  await page.getByRole('textbox', { name: '製品名' }).click();
  await page.getByRole('textbox', { name: '製品名' }).fill('AAA');
  await page.getByRole('button', { name: '保存' }).click();
  await page.getByRole('textbox', { name: '計画開始日' }).fill('2026-01-01');
  await page.getByRole('button', { name: '保存' }).click();
  await page.getByRole('textbox', { name: '実績開始日' }).click();
  await page.getByRole('textbox', { name: '実績開始日' }).fill('2026-01-01');
  await page.getByRole('button', { name: '保存' }).click();
  await page.getByRole('combobox').nth(2).selectOption('b4b1f695-2b7f-45ad-8c31-41c2c0f4aa4d');
  await page.getByRole('button', { name: '保存' }).click();
  await page.getByRole('button', { name: '実績生産量を入力' }).click();
  await page.getByRole('spinbutton').first().click();
  await page.getByRole('spinbutton').first().fill('55');
  await page.getByRole('spinbutton').nth(1).click();
  await page.getByRole('spinbutton').first().click();
  await page.getByRole('spinbutton').first().fill('5');
  await page.getByRole('spinbutton').first().press('Enter');
  await page.getByRole('spinbutton').first().press('Tab');
  await page.getByRole('spinbutton').nth(1).fill('5');
  await page.getByRole('button', { name: '保存' }).click();
  await page.getByRole('button', { name: '実績生産量を入力' }).click();
  await page.getByRole('spinbutton', { name: '実績生産量' }).click();
  await page.getByRole('spinbutton', { name: '実績生産量' }).fill('2000');
  await page.getByLabel('製造サイト').selectOption('c7f93411-97be-4a28-a3eb-4eaf79c6ba7e');
  await page.getByRole('contentinfo').getByRole('button', { name: '保存' }).click();
  await page.getByRole('button', { name: '移送詰口管理' }).click();
  await page.getByRole('button', { name: '新規' }).click();
  await page.getByRole('textbox', { name: '日時' }).fill('2026-01-02');
  const fillingLine1 = await addFillingLineWithPackage(page, PACKAGE_IDS.keg15);
  await fillingLine1.getByRole('spinbutton').first().click();
  await fillingLine1.getByRole('spinbutton').first().fill('6');
  await saveActivePackingPanel(page);
  await page.getByRole('textbox', { name: '日時' }).click();
  await page.getByRole('textbox', { name: '日時' }).fill('2026/01/02');
  await page.getByRole('textbox', { name: '日時' }).press('Enter');
  await page.getByRole('textbox', { name: '日時' }).fill('2026-01-02');
  const fillingLine2 = await addFillingLineWithPackage(page, PACKAGE_IDS.package9f);
  await fillingLine2.getByRole('spinbutton').first().click();
  await fillingLine2.getByRole('spinbutton').first().fill('20');
  await saveActivePackingPanel(page);
  await fillingLine2.getByRole('button', { name: '削除' }).click();
  await saveActivePackingPanel(page);
  await page.getByRole('button', { name: '戻る' }).click();
  await closeActivePackingPanel(page);
  await page.getByRole('button', { name: '移送詰口管理' }).click();
  await page.getByRole('button', { name: '新規' }).click();
  await page.getByRole('textbox', { name: '日時' }).fill('2026-02-02');
  const fillingLine3 = await addFillingLineWithPackage(page, PACKAGE_IDS.keg15);
  await fillingLine3.getByRole('spinbutton').first().click();
  await fillingLine3.getByRole('spinbutton').first().fill('2');
  const fillingLine4 = await addFillingLineWithPackage(page, PACKAGE_IDS.can350);
  await selectFillingLinePackage(fillingLine4, PACKAGE_IDS.keg15);
  await fillingLine4.getByRole('spinbutton').first().click();
  await fillingLine4.getByRole('spinbutton').first().fill('1');
  await selectFillingLinePackage(fillingLine4, PACKAGE_IDS.can350);
  await fillFillingLineTotalVolume(fillingLine4, '10');
  const fillingLine5 = await addFillingLineWithPackage(page, PACKAGE_IDS.package9f);
  await fillingLine5.getByRole('spinbutton').first().click();
  await fillingLine5.getByRole('spinbutton').first().fill('2');
  await page.getByRole('spinbutton', { name: 'タンク残 容量(L)' }).click();
  await page.getByRole('spinbutton', { name: 'タンク残 容量(L)' }).fill('1900');
  await saveActivePackingPanel(page);
  await page.getByRole('textbox', { name: '日時' }).fill('2026-04-04');
  await addFillingLine(page);
  await saveActivePackingPanel(page);
  await activePackingPanel(page).getByRole('button', { name: 'キャンセル' }).click();
  await closeActivePackingPanel(page);
  await page.getByRole('button', { name: '戻る' }).click();
  await page.getByRole('button', { name: '実績生産量を入力' }).click();
  await page.getByRole('textbox', { name: '実績入力日' }).fill('2026-02-02');
  await page.getByRole('contentinfo').getByRole('button', { name: '保存' }).click();
  await page.getByRole('button', { name: '移送詰口管理' }).click();
  await page.getByRole('button', { name: '新規' }).click();
  const manualKegLine = await addFillingLine(page);
  const favoriteCanLine = await addFavoriteFillingLine(page, /CAN_350.*350缶/, PACKAGE_IDS.can350);
  await fillFillingLineQuantity(favoriteCanLine, '1');
  await selectFillingLinePackage(manualKegLine, PACKAGE_IDS.keg15);
  await fillFillingLineQuantity(manualKegLine, '10');
  await page.getByRole('spinbutton', { name: 'タンク残 容量(L)' }).click();
  await page.getByRole('spinbutton', { name: 'タンク残 容量(L)' }).click();
  await page.getByRole('spinbutton', { name: 'タンク残 容量(L)' }).fill('1800');
  await saveActivePackingPanel(page);
  await page.getByRole('textbox', { name: '日時' }).fill('2026-03-02');
  await saveActivePackingPanel(page);
  await openProducedBeerInventory(page);
  await showNonPackageInventory(page);
  ({ lotCode: firstLotCode, siteLabel: firstLotSiteLabel } = await openAndCloseBatchLotDagForBatch(page, batchCode));
  await page.getByRole('button', { name: '税務管理' }).click();
  await page.getByRole('link', { name: '移入出登録' }).click();
  await page.getByRole('button', { name: '社内移入出' }).click();
  await selectProductMoveRoute(page, firstLotSiteLabel);
  await openInventorySearchDialog(page);
  await selectInventorySearchRowForLot(page, firstLotCode, batchCode);
  await page.getByPlaceholder('0', { exact: true }).last().fill('5');
  await page.getByRole('button', { name: '確定して次へ(Ctrl+Enter)' }).click();
  await page.getByRole('button', { name: '追加' }).click();
  await page.getByRole('textbox', { name: 'ビールコード、名称、スタイル、属性で検索' }).press('ControlOrMeta+Enter');
  await page.getByRole('button', { name: '確定して次へ(Ctrl+Enter)' }).click();
  await page.getByRole('link', { name: '酒税申告' }).click();
  await expect(page.getByRole('button', { name: '申告書作成' })).toBeVisible({ timeout: 30_000 })
  await createTaxReportForMonth(page, '2026', '3');
  await saveTaxReportDraft(page);
});
