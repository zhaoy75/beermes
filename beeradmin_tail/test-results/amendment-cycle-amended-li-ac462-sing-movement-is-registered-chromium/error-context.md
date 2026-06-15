# Instructions

- Following Playwright test failed.
- Explain why, be concise, respect Playwright best practices.
- Provide a snippet of code with the fix, if possible.

# Test info

- Name: amendment-cycle.spec.ts >> amended liquor-tax report cycle >> creates an amended report after a missing movement is registered
- Location: e2e/specs/amendment-cycle.spec.ts:12:3

# Error details

```
Error: Could not find field: 理由 / Reason
```

# Page snapshot

```yaml
- generic [ref=e1]:
  - generic [ref=e3]:
    - complementary [ref=e4]:
      - link "Logo" [ref=e6] [cursor=pointer]:
        - /url: /
        - img "Logo" [ref=e7]
      - navigation [ref=e9]:
        - generic [ref=e11]:
          - heading "メニュー" [level=2] [ref=e12]
          - list [ref=e13]:
            - listitem [ref=e14]:
              - button "製造管理" [ref=e15] [cursor=pointer]:
                - img [ref=e17]
                - generic [ref=e19]: 製造管理
                - img [ref=e20]
            - listitem [ref=e22]:
              - button "在庫管理" [ref=e23] [cursor=pointer]:
                - img [ref=e25]
                - generic [ref=e28]: 在庫管理
                - img [ref=e29]
            - listitem [ref=e31]:
              - button "税務管理" [ref=e32] [cursor=pointer]:
                - img [ref=e34]
                - generic [ref=e38]: 税務管理
                - img [ref=e39]
              - list [ref=e42]:
                - listitem [ref=e43]:
                  - link "移入出登録" [ref=e44] [cursor=pointer]:
                    - /url: /producedBeer
                    - img [ref=e46]
                    - text: 移入出登録
                - listitem [ref=e51]:
                  - link "酒税申告" [ref=e52] [cursor=pointer]:
                    - /url: /taxReports
                    - img [ref=e54]
                    - text: 酒税申告
                - listitem [ref=e57]:
                  - button "帳票一覧" [ref=e58] [cursor=pointer]:
                    - img [ref=e60]
                    - text: 帳票一覧
                    - img [ref=e63]
                - listitem [ref=e65]:
                  - link "年間課税概要" [ref=e66] [cursor=pointer]:
                    - /url: /taxYearSummary
                    - img [ref=e68]
                    - text: 年間課税概要
            - listitem [ref=e70]:
              - button "マスタ管理" [ref=e71] [cursor=pointer]:
                - img [ref=e73]
                - generic [ref=e75]: マスタ管理
                - img [ref=e76]
            - listitem [ref=e78]:
              - button "システム管理" [ref=e79] [cursor=pointer]:
                - img [ref=e81]
                - generic [ref=e84]: システム管理
                - img [ref=e85]
            - listitem [ref=e87]:
              - button "ユーザー管理" [ref=e88] [cursor=pointer]:
                - img [ref=e90]
                - generic [ref=e94]: ユーザー管理
                - img [ref=e95]
    - generic [ref=e98]:
      - banner [ref=e99]:
        - generic [ref=e100]:
          - generic [ref=e101]:
            - button [ref=e102] [cursor=pointer]:
              - img [ref=e103]
            - generic [ref=e107]:
              - button [ref=e108] [cursor=pointer]:
                - img [ref=e109]
              - textbox "検索またはコマンドを入力..." [ref=e111]
              - button "⌘ K" [ref=e112] [cursor=pointer]:
                - generic [ref=e113]: ⌘
                - generic [ref=e114]: K
          - generic [ref=e115]:
            - combobox "Language selector" [ref=e117]:
              - option "EN"
              - option "日本語" [selected]
            - button "beer-icon.svg a@b.com" [ref=e119] [cursor=pointer]:
              - img "beer-icon.svg" [ref=e121]
              - generic [ref=e122]: a@b.com
              - img [ref=e123]
      - generic [ref=e125]:
        - generic [ref=e126]:
          - heading "酒税申告" [level=2] [ref=e127]
          - navigation [ref=e128]:
            - list [ref=e129]:
              - listitem [ref=e130]:
                - link "Home" [ref=e131] [cursor=pointer]:
                  - /url: /
                  - text: Home
                  - img [ref=e132]
              - listitem [ref=e134]: 酒税申告
        - generic [ref=e136]:
          - banner [ref=e137]:
            - generic [ref=e138]:
              - heading "酒税申告" [level=1] [ref=e139]
              - paragraph [ref=e140]: クラフトビールの酒税申告を作成・管理します。
            - generic [ref=e141]:
              - button "フィルタ解除" [disabled] [ref=e142]
              - button "申告書作成" [ref=e143] [cursor=pointer]
              - button "更新" [ref=e144] [cursor=pointer]
          - generic [ref=e146]:
            - generic [ref=e147]:
              - generic [ref=e148]: 課税種別
              - combobox [ref=e149]:
                - option "すべて" [selected]
                - option "月次"
            - generic [ref=e150]:
              - generic [ref=e151]: 年
              - combobox [ref=e152]:
                - option "すべて" [selected]
                - option "2027"
                - option "2026"
                - option "2025"
                - option "2024"
                - option "2023"
            - generic [ref=e153]:
              - generic [ref=e154]: 月
              - combobox [ref=e155]:
                - option "すべて" [selected]
                - option "4"
                - option "5"
                - option "6"
                - option "7"
                - option "8"
                - option "9"
                - option "10"
                - option "11"
                - option "12"
                - option "1"
                - option "2"
                - option "3"
            - generic [ref=e156]:
              - generic [ref=e157]: 申告区分
              - combobox [ref=e158]:
                - option "すべて" [selected]
                - option "期限内申告書"
                - option "期限後申告書"
                - option "修正申告書"
            - generic [ref=e159]:
              - generic [ref=e160]: ステータス
              - combobox [ref=e161]:
                - option "すべて" [selected]
                - option "下書き"
                - option "要再生成"
                - option "提出済み"
                - option "承認済み"
                - option "取消済み"
            - generic [ref=e162]:
              - checkbox "取消済みを表示" [ref=e163]
              - generic [ref=e164]: 取消済みを表示
          - table [ref=e166]:
            - rowgroup [ref=e167]:
              - row "課税種別 操作 対象期間 操作 申告区分 操作 ステータス 操作 酒税額合計 操作 申告内訳（税務移出種別・ABV別） 操作 申告ファイル 操作 添付ファイル 操作 操作" [ref=e168]:
                - columnheader "課税種別 操作" [ref=e169]:
                  - button "課税種別 操作" [ref=e172] [cursor=pointer]:
                    - generic [ref=e173]: 課税種別
                - columnheader "対象期間 操作" [ref=e174]:
                  - button "対象期間 操作" [ref=e177] [cursor=pointer]:
                    - generic [ref=e178]: 対象期間
                    - generic [ref=e179]: ▼
                - columnheader "申告区分 操作" [ref=e180]:
                  - button "申告区分 操作" [ref=e183] [cursor=pointer]:
                    - generic [ref=e184]: 申告区分
                - columnheader "ステータス 操作" [ref=e185]:
                  - button "ステータス 操作" [ref=e188] [cursor=pointer]:
                    - generic [ref=e189]: ステータス
                - columnheader "酒税額合計 操作" [ref=e190]:
                  - button "酒税額合計 操作" [ref=e193] [cursor=pointer]:
                    - generic [ref=e194]: 酒税額合計
                - columnheader "申告内訳（税務移出種別・ABV別） 操作" [ref=e195]:
                  - button "申告内訳（税務移出種別・ABV別） 操作" [ref=e198] [cursor=pointer]:
                    - generic [ref=e199]: 申告内訳（税務移出種別・ABV別）
                - columnheader "申告ファイル 操作" [ref=e200]:
                  - button "申告ファイル 操作" [ref=e203] [cursor=pointer]:
                    - generic [ref=e204]: 申告ファイル
                - columnheader "添付ファイル 操作" [ref=e205]:
                  - button "添付ファイル 操作" [ref=e208] [cursor=pointer]:
                    - generic [ref=e209]: 添付ファイル
                - columnheader "操作" [ref=e210]
            - rowgroup [ref=e211]:
              - 'row "月次 2026 / 6 期限内申告書 下書き ￥631,119 課税移出 · ビール (5.0%): 3,486.850 L R8年6月_納税申告.xtx 課税移出一覧表_2026.xlsx 未納税移出帳_2026.xlsx 未納税移入帳_2026.xlsx 戻入帳_2026.xlsx 輸出免税帳_2026.xlsx — 削除" [ref=e212]':
                - cell "月次" [ref=e213]
                - cell "2026 / 6" [ref=e214]:
                  - button "2026 / 6" [ref=e215] [cursor=pointer]
                - cell "期限内申告書" [ref=e216]
                - cell "下書き" [ref=e217]
                - cell "￥631,119" [ref=e218]
                - 'cell "課税移出 · ビール (5.0%): 3,486.850 L" [ref=e219]':
                  - generic [ref=e221]: "課税移出 · ビール (5.0%): 3,486.850 L"
                - cell "R8年6月_納税申告.xtx 課税移出一覧表_2026.xlsx 未納税移出帳_2026.xlsx 未納税移入帳_2026.xlsx 戻入帳_2026.xlsx 輸出免税帳_2026.xlsx" [ref=e222]:
                  - generic [ref=e223]:
                    - button "R8年6月_納税申告.xtx" [ref=e224] [cursor=pointer]
                    - button "課税移出一覧表_2026.xlsx" [ref=e225] [cursor=pointer]
                    - button "未納税移出帳_2026.xlsx" [ref=e226] [cursor=pointer]
                    - button "未納税移入帳_2026.xlsx" [ref=e227] [cursor=pointer]
                    - button "戻入帳_2026.xlsx" [ref=e228] [cursor=pointer]
                    - button "輸出免税帳_2026.xlsx" [ref=e229] [cursor=pointer]
                - cell "—" [ref=e230]
                - cell "削除" [ref=e231]:
                  - button "削除" [ref=e233] [cursor=pointer]
          - generic [ref=e235]:
            - banner [ref=e236]:
              - heading "申告書作成" [level=3] [ref=e237]
            - generic [ref=e238]:
              - paragraph [ref=e239]: 課税種別と対象期間を選択してください。
              - generic [ref=e240]:
                - generic [ref=e241]: 申告情報
                - generic [ref=e242]: 税務訂正
                - generic [ref=e243]: 生成
              - generic [ref=e244]:
                - generic [ref=e245]:
                  - generic [ref=e246]: 課税種別
                  - combobox [ref=e247]:
                    - option "月次" [selected]
                - generic [ref=e248]:
                  - generic [ref=e249]: 年
                  - spinbutton [active] [ref=e250]: "2026"
                - generic [ref=e251]:
                  - generic [ref=e252]: 月
                  - combobox [ref=e253]:
                    - option "4"
                    - option "5"
                    - option "6" [selected]
                    - option "7"
                    - option "8"
                    - option "9"
                    - option "10"
                    - option "11"
                    - option "12"
                    - option "1"
                    - option "2"
                    - option "3"
                - generic [ref=e254]:
                  - generic [ref=e255]: 申告区分
                  - combobox [ref=e256]:
                    - option "期限内申告書"
                    - option "期限後申告書"
                    - option "修正申告書" [selected]
                - generic [ref=e257]:
                  - generic [ref=e258]: 元申告
                  - combobox [ref=e259]:
                    - option "提出済みまたは承認済みの申告を選択" [selected]
                - generic [ref=e260]:
                  - generic [ref=e261]: 修正理由
                  - combobox [ref=e262]:
                    - option "修正理由を選択"
                    - option "バッチ追加・削除"
                    - option "移入出取消"
                    - option "移入出追加" [selected]
                    - option "酒類分類・ABV訂正"
                    - option "その他"
                - generic [ref=e263]:
                  - generic [ref=e264]: 理由
                  - textbox [ref=e265]
            - contentinfo [ref=e266]:
              - button "キャンセル" [ref=e267] [cursor=pointer]
              - button "生成" [ref=e268] [cursor=pointer]
  - generic [ref=e269]:
    - generic "Toggle devtools panel" [ref=e270] [cursor=pointer]:
      - img [ref=e271]
    - generic "Toggle Component Inspector" [ref=e276] [cursor=pointer]:
      - img [ref=e277]
```

# Test source

```ts
  1  | import { expect, type Locator, type Page } from '@playwright/test'
  2  | 
  3  | const CONTROL_TIMEOUT = 30_000
  4  | 
  5  | export function textPattern(labels: string[]) {
  6  |   return new RegExp(labels.map((label) => label.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|'), 'i')
  7  | }
  8  | 
  9  | export async function clickButton(page: Page | Locator, labels: string[]) {
  10 |   const button = page.getByRole('button', { name: textPattern(labels) }).first()
  11 |   await expect(button).toBeVisible({ timeout: CONTROL_TIMEOUT })
  12 |   await expect(button).toBeEnabled({ timeout: CONTROL_TIMEOUT })
  13 |   await button.click()
  14 | }
  15 | 
  16 | export async function fillField(page: Page | Locator, labels: string[], value: string) {
  17 |   const pattern = textPattern(labels)
  18 |   const byLabel = page.getByLabel(pattern).first()
  19 |   if (await byLabel.isVisible({ timeout: 5_000 }).catch(() => false)) {
  20 |     await byLabel.fill(value)
  21 |     return
  22 |   }
  23 | 
  24 |   const byPlaceholder = page.getByPlaceholder(pattern).first()
  25 |   if (await byPlaceholder.isVisible({ timeout: 5_000 }).catch(() => false)) {
  26 |     await byPlaceholder.fill(value)
  27 |     return
  28 |   }
  29 | 
> 30 |   throw new Error(`Could not find field: ${labels.join(' / ')}`)
     |         ^ Error: Could not find field: 理由 / Reason
  31 | }
  32 | 
  33 | export async function selectField(page: Page | Locator, labels: string[], valuePattern: RegExp | string) {
  34 |   const control = page.getByLabel(textPattern(labels)).first()
  35 |   await expect(control).toBeVisible({ timeout: CONTROL_TIMEOUT })
  36 |   const valueText = typeof valuePattern === 'string' ? valuePattern : undefined
  37 |   if (valueText) {
  38 |     await control.selectOption({ label: valueText }).catch(async () => {
  39 |       await control.selectOption({ value: valueText })
  40 |     })
  41 |     return
  42 |   }
  43 | 
  44 |   const optionPattern = valuePattern instanceof RegExp ? valuePattern : textPattern([valuePattern])
  45 |   const options = control.locator('option')
  46 |   const count = await options.count()
  47 |   for (let index = 0; index < count; index += 1) {
  48 |     const option = options.nth(index)
  49 |     const label = (await option.textContent()) ?? ''
  50 |     if (optionPattern.test(label)) {
  51 |       const value = await option.getAttribute('value')
  52 |       if (value) {
  53 |         await control.selectOption(value)
  54 |         return
  55 |       }
  56 |     }
  57 |   }
  58 |   throw new Error(`Could not select option for: ${labels.join(' / ')}`)
  59 | }
  60 | 
  61 | export async function expectToastOrBody(page: Page, labels: string[]) {
  62 |   await expect(page.locator('body')).toContainText(textPattern(labels), { timeout: CONTROL_TIMEOUT })
  63 | }
  64 | 
```