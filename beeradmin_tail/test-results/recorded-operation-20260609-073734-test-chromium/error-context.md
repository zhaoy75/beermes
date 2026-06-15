# Instructions

- Following Playwright test failed.
- Explain why, be concise, respect Playwright best practices.
- Provide a snippet of code with the fix, if possible.

# Test info

- Name: recorded-operation-20260609-073734.spec.ts >> test
- Location: e2e/specs/recorded-operation-20260609-073734.spec.ts:231:1

# Error details

```
Error: locator.click: Test ended.
Call log:
  - waiting for locator('.fixed.inset-0, .mt-4').filter({ has: getByRole('heading', { name: '移送詰口管理', level: 3 }) }).filter({ has: getByRole('button', { name: '保存' }) }).last().getByRole('button', { name: '閉じる' })
    - locator resolved to <button type="button" class="text-sm px-2 py-1 rounded border hover:bg-gray-100">閉じる</button>
  - attempting click action
    2 × waiting for element to be visible, enabled and stable
      - element is visible, enabled and stable
      - scrolling into view if needed
      - done scrolling
      - <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">…</div> intercepts pointer events
    - retrying click action
    - waiting 20ms
    - waiting for element to be visible, enabled and stable
    - element is visible, enabled and stable
    - scrolling into view if needed
    - done scrolling
    - <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">…</div> intercepts pointer events
  2 × retrying click action
      - waiting 100ms
      - waiting for element to be visible, enabled and stable
      - element is visible, enabled and stable
      - scrolling into view if needed
      - done scrolling
      - <button class="flex items-center text-gray-700 dark:text-gray-400">…</button> from <header class="sticky top-0 w-full bg-white border-gray-200 z-99999 dark:border-gray-800 dark:bg-gray-900 lg:border-b">…</header> subtree intercepts pointer events
  14 × retrying click action
       - waiting 500ms
       - waiting for element to be visible, enabled and stable
       - element is visible, enabled and stable
       - scrolling into view if needed
       - done scrolling
       - <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">…</div> intercepts pointer events
     - retrying click action
       - waiting 500ms
       - waiting for element to be visible, enabled and stable
       - element is visible, enabled and stable
       - scrolling into view if needed
       - done scrolling
       - <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">…</div> intercepts pointer events
     - retrying click action
       - waiting 500ms
       - waiting for element to be visible, enabled and stable
       - element is visible, enabled and stable
       - scrolling into view if needed
       - done scrolling
       - <button class="flex items-center text-gray-700 dark:text-gray-400">…</button> from <header class="sticky top-0 w-full bg-white border-gray-200 z-99999 dark:border-gray-800 dark:bg-gray-900 lg:border-b">…</header> subtree intercepts pointer events
     - retrying click action
       - waiting 500ms
       - waiting for element to be visible, enabled and stable
       - element is visible, enabled and stable
       - scrolling into view if needed
       - done scrolling
       - <button class="flex items-center text-gray-700 dark:text-gray-400">…</button> from <header class="sticky top-0 w-full bg-white border-gray-200 z-99999 dark:border-gray-800 dark:bg-gray-900 lg:border-b">…</header> subtree intercepts pointer events
  2 × retrying click action
      - waiting 500ms
      - waiting for element to be visible, enabled and stable
      - element is visible, enabled and stable
      - scrolling into view if needed
      - done scrolling
      - <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">…</div> intercepts pointer events
  - retrying click action
    - waiting 500ms
    - waiting for element to be visible, enabled and stable

```

# Test source

```ts
  4   | const PACKAGE_IDS = {
  5   |   keg15: '010dd118-a7ec-4cd7-9d4a-7bbc0c9a4073',
  6   |   can350: '06eaa26c-09a9-4399-b991-7462fc9e1429',
  7   |   package9f: '9f2246f7-4ffd-41e6-a489-3668c664f242',
  8   | } as const
  9   | 
  10  | function escapeRegExp(value: string) {
  11  |   return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
  12  | }
  13  | 
  14  | function activePackingPanel(page: Page) {
  15  |   return page
  16  |     .locator('.fixed.inset-0, .mt-4')
  17  |     .filter({ has: page.getByRole('heading', { name: '移送詰口管理', level: 3 }) })
  18  |     .filter({ has: page.getByRole('button', { name: '保存' }) })
  19  |     .last()
  20  | }
  21  | 
  22  | function taxReportCreatePrompt(page: Page) {
  23  |   return page
  24  |     .locator('.fixed.inset-0')
  25  |     .filter({ has: page.getByRole('heading', { name: '申告書作成' }) })
  26  |     .last()
  27  | }
  28  | 
  29  | function fillingPackageSelects(page: Page) {
  30  |   return page.locator(
  31  |     Object.values(PACKAGE_IDS)
  32  |       .map((packageId) => `table tbody tr select:has(option[value="${packageId}"])`)
  33  |       .join(', '),
  34  |   )
  35  | }
  36  | 
  37  | async function addFillingLine(page: Page) {
  38  |   const packageSelects = fillingPackageSelects(page)
  39  |   const before = await packageSelects.count()
  40  | 
  41  |   await page.getByRole('button', { name: '詰口を追加' }).last().click()
  42  |   await expect(packageSelects).toHaveCount(before + 1, { timeout: 30_000 })
  43  | 
  44  |   const packageSelect = packageSelects.nth(before)
  45  |   await expect(packageSelect).toBeVisible({ timeout: 30_000 })
  46  |   return packageSelect.locator('xpath=ancestor::tr')
  47  | }
  48  | 
  49  | async function addFavoriteFillingLine(page: Page, packageLabel: string | RegExp, packageId: string) {
  50  |   const packageSelects = fillingPackageSelects(page)
  51  |   const before = await packageSelects.count()
  52  |   const favoriteButton = page.getByRole('button', { name: packageLabel }).last()
  53  | 
  54  |   if (await favoriteButton.isVisible({ timeout: 2_000 }).catch(() => false)) {
  55  |     await favoriteButton.click()
  56  |   } else {
  57  |     const row = await addFillingLine(page)
  58  |     await selectFillingLinePackage(row, packageId)
  59  |     return row
  60  |   }
  61  |   await expect(packageSelects).toHaveCount(before + 1, { timeout: 30_000 })
  62  | 
  63  |   const packageSelect = packageSelects.nth(before)
  64  |   await expect(packageSelect).toBeVisible({ timeout: 30_000 })
  65  |   return packageSelect.locator('xpath=ancestor::tr')
  66  | }
  67  | 
  68  | async function selectFillingLinePackage(row: Locator, packageId: string) {
  69  |   const packageSelect = row.locator('select').first()
  70  |   await expect(packageSelect).toBeVisible({ timeout: 30_000 })
  71  |   await expect(packageSelect.locator(`option[value="${packageId}"]`)).toHaveCount(1, { timeout: 30_000 })
  72  |   await packageSelect.selectOption(packageId)
  73  | }
  74  | 
  75  | async function addFillingLineWithPackage(page: Page, packageId: string) {
  76  |   const row = await addFillingLine(page)
  77  |   await selectFillingLinePackage(row, packageId)
  78  |   return row
  79  | }
  80  | 
  81  | async function fillFillingLineQuantity(row: Locator, quantity: string) {
  82  |   const quantityInput = row.getByRole('spinbutton').first()
  83  |   await expect(quantityInput).toBeVisible({ timeout: 30_000 })
  84  |   await quantityInput.fill(quantity)
  85  | }
  86  | 
  87  | async function fillFillingLineTotalVolume(row: Locator, volume: string) {
  88  |   const totalVolumeInput = row.locator('td').nth(4).locator('input')
  89  |   await expect(totalVolumeInput).toBeVisible({ timeout: 30_000 })
  90  |   await totalVolumeInput.fill(volume)
  91  | }
  92  | 
  93  | async function saveActivePackingPanel(page: Page) {
  94  |   const panel = activePackingPanel(page)
  95  |   await expect(panel).toBeVisible({ timeout: 30_000 })
  96  |   const saveButton = panel.getByRole('button', { name: '保存' }).last()
  97  |   await expect(saveButton).toBeEnabled({ timeout: 30_000 })
  98  |   await saveButton.click()
  99  | }
  100 | 
  101 | async function closeActivePackingPanel(page: Page) {
  102 |   const panel = activePackingPanel(page)
  103 |   await expect(panel).toBeVisible({ timeout: 30_000 })
> 104 |   await panel.getByRole('button', { name: '閉じる' }).click()
      |                                                    ^ Error: locator.click: Test ended.
  105 |   await expect(panel).toBeHidden({ timeout: 30_000 })
  106 | }
  107 | 
  108 | async function openProducedBeerInventory(page: Page) {
  109 |   await page.getByRole('button', { name: '在庫管理' }).click()
  110 |   await Promise.all([
  111 |     page.waitForURL(/\/producedBeerInventory(?:\?.*)?$/, { timeout: 30_000 }),
  112 |     page.getByRole('link', { name: 'ビール在庫管理' }).click(),
  113 |   ])
  114 |   await expect(page.getByLabel('非パッケージを表示')).toBeVisible({ timeout: 30_000 })
  115 | }
  116 | 
  117 | async function showNonPackageInventory(page: Page) {
  118 |   const showNonPackage = page.getByLabel('非パッケージを表示')
  119 |   await expect(showNonPackage).toBeVisible({ timeout: 30_000 })
  120 |   await showNonPackage.check()
  121 |   await expect(showNonPackage).toBeChecked()
  122 | }
  123 | 
  124 | async function openAndCloseBatchLotDagForBatch(page: Page, batchCode: string) {
  125 |   const batchInventoryRow = page.getByRole('row', { name: new RegExp(escapeRegExp(batchCode)) }).first()
  126 |   await expect(batchInventoryRow).toBeVisible({ timeout: 30_000 })
  127 | 
  128 |   const lotButton = batchInventoryRow.locator('td').nth(1).getByRole('button').first()
  129 |   await expect(lotButton).toBeVisible({ timeout: 30_000 })
  130 |   const lotCode = (await lotButton.textContent())?.trim()
  131 |   if (!lotCode) throw new Error(`Visible lot code for batch ${batchCode} was not found`)
  132 |   const siteLabel = (await batchInventoryRow.locator('td').nth(11).textContent())?.trim()
  133 |   if (!siteLabel) throw new Error(`Visible site label for batch ${batchCode} was not found`)
  134 | 
  135 |   await lotButton.click()
  136 | 
  137 |   const lotDagDialog = page
  138 |     .locator('.fixed.inset-0')
  139 |     .filter({ has: page.getByRole('heading', { name: 'バッチのロット移入出図' }) })
  140 |     .last()
  141 |   await expect(lotDagDialog).toBeVisible({ timeout: 30_000 })
  142 |   await lotDagDialog.getByRole('button', { name: '閉じる' }).click()
  143 |   await expect(lotDagDialog).toBeHidden({ timeout: 30_000 })
  144 |   return { lotCode, siteLabel }
  145 | }
  146 | 
  147 | async function selectInventorySearchRowForLot(page: Page, lotCode: string, batchCode: string) {
  148 |   const dialog = page.getByRole('dialog', { name: '在庫検索' })
  149 |   await expect(dialog).toBeVisible({ timeout: 30_000 })
  150 | 
  151 |   const showNonPackage = dialog.getByLabel('非パッケージを表示')
  152 |   await expect(showNonPackage).toBeVisible({ timeout: 30_000 })
  153 |   await showNonPackage.check()
  154 | 
  155 |   const keywordInput = dialog.getByPlaceholder('ロットコード、バーコード、バッチコードなどで検索')
  156 |   await expect(keywordInput).toBeVisible({ timeout: 30_000 })
  157 |   await keywordInput.fill(lotCode)
  158 | 
  159 |   const selectableRows = dialog.locator('tbody tr:has(input[type="checkbox"])')
  160 |   let resultEntry = selectableRows.filter({ hasText: lotCode }).first()
  161 |   if (!(await resultEntry.isVisible({ timeout: 10_000 }).catch(() => false))) {
  162 |     await keywordInput.fill(batchCode)
  163 |     resultEntry = selectableRows.filter({ hasText: batchCode }).first()
  164 |   }
  165 |   await expect(resultEntry).toBeVisible({ timeout: 30_000 })
  166 | 
  167 |   const selectRowCheckbox = resultEntry.getByLabel('在庫行を選択')
  168 |   await expect(selectRowCheckbox).toBeVisible({ timeout: 30_000 })
  169 |   await selectRowCheckbox.check()
  170 | 
  171 |   await expect(dialog.getByText('1件選択中')).toBeVisible({ timeout: 30_000 })
  172 |   await dialog.getByRole('button', { name: '移出登録' }).click()
  173 |   await expect(dialog).toBeHidden({ timeout: 30_000 })
  174 | }
  175 | 
  176 | async function openInventorySearchDialog(page: Page) {
  177 |   const dialog = page.getByRole('dialog', { name: '在庫検索' })
  178 |   if (await dialog.isVisible().catch(() => false)) return
  179 | 
  180 |   await page.getByRole('heading', { name: '明細入力' }).click()
  181 |   await page.keyboard.press('ControlOrMeta+I')
  182 |   await expect(dialog).toBeVisible({ timeout: 30_000 })
  183 | }
  184 | 
  185 | async function selectOptionByPartialLabel(select: Locator, labelPart: string) {
  186 |   const option = select.locator('option').filter({ hasText: labelPart }).first()
  187 |   await expect(option).toBeAttached({ timeout: 30_000 })
  188 |   const value = await option.getAttribute('value')
  189 |   if (!value) throw new Error(`Option containing "${labelPart}" was not found`)
  190 |   await select.selectOption(value)
  191 |   return value
  192 | }
  193 | 
  194 | async function selectProductMoveRoute(page: Page, fromSiteLabel: string) {
  195 |   const fromSiteSelect = page.locator('select').nth(1)
  196 |   const toSiteSelect = page.locator('select').nth(2)
  197 |   const fromSiteValue = await selectOptionByPartialLabel(fromSiteSelect, fromSiteLabel)
  198 |   const preferredToSiteValue = 'fb13f7bd-94ae-48ca-bad1-96d3c4abc721'
  199 |   const fallbackToSiteValue = 'c7f93411-97be-4a28-a3eb-4eaf79c6ba7e'
  200 |   await toSiteSelect.selectOption(fromSiteValue === preferredToSiteValue ? fallbackToSiteValue : preferredToSiteValue)
  201 | }
  202 | 
  203 | async function createTaxReportForMonth(page: Page, taxYear: string, taxMonth: string) {
  204 |   await page.getByRole('button', { name: '申告書作成' }).click()
```