# Raw-Material Inventory Workspace

## Purpose

`/rawMaterialInventory` is the canonical raw-material operations page. It unifies navigation and workflow while preserving separate sources of truth for physical inventory, projected inventory, purchase orders, and stocktake.

Tabs:

1. `実在庫` (`tab=actual`)
2. `見込在庫` (`tab=planning`)
3. `発注・入荷` (`tab=orders`)
4. `棚卸し` (`tab=stocktake`)

Legacy `/material-planning`, `/purchase-orders`, and `/purchase-orders/:orderId` routes redirect to the corresponding tab and preserve supported query context. A stocktake can be reopened with `tab=stocktake&stocktake_id=<uuid>`.

## Domain Boundaries

- `実在庫` is derived from posted inventory movements, lots, and `inv_inventory`.
- `見込在庫` is a read-only projection: on-hand minus eligible future demand plus confirmed open incoming.
- `発注・入荷` owns purchase-order lifecycle. An order status change never adds stock.
- `棚卸し` owns blind counting and posts reviewed differences as linked adjustment movements.
- Batch material usage remains on Batch Step Execution; it is not a fifth workspace tab.

## List-Table Policy

Tables use a gray, bold header, sticky or horizontally scrollable presentation where practical, text status labels, visible loading/empty/error states, and one clear primary row action. Quantity values show their UOM and retain at most six decimal places.

| Tab | Row grain | Required columns | Primary row action |
|---|---|---|---|
| `実在庫` | material summary, expandable lot/site position | material code/name, total actual quantity, UOM, location/lot summary, expiry/warning | view/edit inventory |
| `見込在庫` | material + demand site projection | actual quantity, future demand, confirmed incoming, minimum estimated quantity, first shortage date, suggested order quantity, completeness/status | create PO draft or view timeline |
| `発注・入荷` | purchase-order header | order no., supplier, status, scheduled delivery, destination/open summary, updated time | receive eligible order or open detail |
| `棚卸し` | stocktake header | stocktake no., site, status, counted/total and accepted progress, updated time, actions | resume/view current stage |

The stocktake detail table changes by stage:

- `counting`: material, lot, UOM, count input; expected quantity and variance are absent from the server response and DOM.
- `review`: material, lot, expected, latest count, variance, acceptance/reason, recount.
- `posted`/`cancelled`: read-only historical values and status.

On small screens the page permits horizontal table scrolling; destructive or posting actions remain labelled buttons and are never represented by color alone.

## Primary Workflow

1. Review a shortage on `見込在庫`.
2. Select `発注下書き作成`; optional missing purchasing defaults open the editor with a review warning rather than blocking a safe positive suggestion.
3. Save, submit, and confirm the purchase order through existing versioned commands.
4. On `発注・入荷`, use `入荷登録` for a confirmed or partially received order.
5. Preview and explicitly confirm the receipt. `purchase_order_receipt_post` atomically adds inventory, reduces open incoming, and updates order status.
6. Refresh affected physical and projected views from the server.

Partial receipts remain open. Repeating the workflow receives the remainder. A receipt submission targets one destination site, and retry uses a stable request key.

## Stocktake Workflow

1. Create a draft for one active inventory-counting site.
2. `棚卸し開始` takes the snapshot and freezes inventory-effective changes at that site.
3. Enter blind counts. Expected values and variances are unavailable until submission.
4. Use `見つからない在庫を追加` for an existing compatible lot or a new lot. UOM choices are limited to the material's compatible conversion family. A new lot shows its material-type-assigned attribute fields, requires every mandatory value, and then requires a positive count.
5. Submit only after every captured line has an explicit count; zero must be entered explicitly.
6. Review differences, add required reasons, or request a recount. Recount appends a new immutable count round.
7. Preview and post accepted differences. Posting creates zero, one, or two adjustment movements and releases the freeze.
8. Cancelling requires a reason, retains the audit history, creates no adjustment, and releases the freeze.

While the freeze is active, normal receipt, adjustment, transfer, disposal, production issue/receipt, reversal, and reconciliation operations that touch site-held stock fail closed. Read-only pages and draft-only edits remain available.

## Error and Concurrency Policy

- Every stocktake mutation uses header `row_version`; line mutation also uses line `row_version`.
- Posting uses a server preview hash and stable request key.
- A stale response reloads the stocktake instead of applying client arithmetic.
- A timeout does not imply success or release the freeze; refresh the authoritative state.
- Tab failures are isolated. A projection failure does not substitute estimated inventory for physical inventory.
- Ambiguous legacy material-usage linkage marks estimated inventory incomplete and disables purchase-draft suggestions until repaired.

## Accessibility and Usability

- Tabs expose `tablist`/`tab` semantics and `aria-selected`.
- Blind-count inputs have explicit labels and numeric constraints.
- Confirmation text names the inventory-changing action.
- Disabled actions keep their context and explain the current-state or freeze blocker where the embedded page supports it.
- Dates/timestamps render in JST; stored values remain offset-bearing instants.
