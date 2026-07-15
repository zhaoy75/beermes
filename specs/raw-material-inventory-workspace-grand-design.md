# Unified Raw-Material Inventory Workspace Grand Design

## 1. Status and Decision Summary

This document is the approved design and implemented contract for a single raw-material operations workspace and its batch-execution consumption boundary. It connects:

- current physical inventory;
- future material demand and estimated inventory;
- purchase-order creation and lifecycle;
- PO-linked partial and full receiving;
- audited physical stocktake (`棚卸し`);
- batch-step material actuals and inventory-effective material consumption.

The approved information architecture is one workspace with four tabs:

1. `実在庫`
2. `見込在庫`
3. `発注・入荷`
4. `棚卸し`

The approved receipt action is named `入荷登録`. It opens a review workflow; it is not an unconfirmed one-click balance update. Final `受入確定` posts inventory through the existing authoritative purchase-order receipt command.

### 1.1 Implementation Status (2026-07-15)

Delivered in this change:

- the canonical four-tab workspace and compatible legacy-route redirects;
- embeddable existing physical-inventory, estimated-inventory, and purchasing pages;
- the stocktake list/detail, blind count, explicit zero, existing/new unexpected lot, submit, review, recount, preview/post, and cancellation UI;
- exactly three `public.inv_*` stocktake tables, server-blind read models, site freeze/lock enforcement, immutable count rounds, snapshot hashes, and adjustment posting;
- durable used/no-use and issue/reversal/correction claims on `mes.batch_material_actual`;
- exact/estimate preview and `使用確定` on Batch Step Execution, plus versioned backflush claim/completion enforcement;
- terminal-step demand closure in estimated inventory and database regression contracts.

The following design refinements remain deferred and do not weaken the delivered accounting boundary:

- a single visual shared material/site filter bar and cross-tab focus/highlight coordination;
- persistent active-stocktake banners on every embedded tab (server mutations already fail closed);
- batch-step reversal/correction buttons and an admin legacy-repair screen; the versioned backend correction functions are delivered;
- stocktake barcode/offline entry, equipment-held counting, partial-site cycle count, and separation-of-duties approval;
- focused browser/E2E coverage for responsive/focus details beyond lint, type-check, build, and database contracts.

## 2. Goals

- Give operators one predictable place to understand raw-material stock, future shortages, purchase orders, and incoming deliveries.
- Preserve the clear distinction between physical inventory and derived estimated inventory.
- Reduce navigation and repeated filtering between inventory, planning, and purchasing pages.
- Make the normal workflow visible: investigate shortage, create draft, confirm order, receive delivery, verify stock.
- Add inventory from an order without re-entering material, supplier, UOM, destination, or conversion data already fixed on the PO.
- Support partial delivery, multiple receipt events, and multiple destinations safely.
- Keep receipt history auditable and linked to the purchase order and inventory movement.
- Preserve current authorization, row-version, UOM, idempotency, date/time, and ledger controls.
- Let operators count physical site stock without seeing the expected quantity, review differences, recount when necessary, and post one auditable adjustment.
- Make it unmistakable when a batch material actual is only saved and when it has changed physical inventory.

## 3. Non-Goals

- Do not combine physical inventory and estimated inventory into one database balance or one editable grid.
- Do not treat a draft, submitted, or merely status-changed order as physical inventory.
- Do not increase inventory until a user explicitly confirms an actual receipt.
- Do not permit receipt against cancelled, fully received, closed, draft, or submitted orders.
- Do not bypass the existing purchase receipt, inventory movement, lot, or audit commands.
- Do not redesign purchase-order statuses or replenishment formulas. Batch-demand behavior changes only at the explicit durable-consumption and terminal-step eligibility boundaries in sections 14 and 15.
- Do not implement supplier ASN, invoice matching, three-way matching, quality inspection, quarantine, or automatic over-receipt.
- Do not introduce automatic supplier ordering.
- Do not deliver a receipt-reversal button in the first workspace release.
- Do not count equipment-held material in the first stocktake release. The counted boundary is site-held raw-material stock where `equipment_id is null`.
- Do not support partial-site or material-subset cycle counts in the first release; one stocktake covers all site-held raw-material positions at one inventory-counting site.
- Do not silently post saved batch material actuals. Only an explicit consumption command or the existing backflush completion command changes inventory.
- Do not permit mixed `exact` and `backflush` plans on one batch step in the first release.
- Do not make unrelated inventory pages depend on all workspace APIs being healthy.

## 4. Design Principles

### 4.1 One Workspace, Separate Domain Truths

The workspace unifies navigation and context, not storage.

| Concern | Grain | Authoritative source | Editable here |
|---|---|---|---|
| Physical inventory | lot / material / site / UOM | posted inventory movements and lots | only through existing inventory commands |
| Estimated inventory | material / demand site / date / base UOM | derived projection from stock, batch demand, and confirmed open supply | no direct balance editing |
| Purchase order | order header and lines | `mes.proc_purchase_order` and `mes.proc_purchase_order_line` | through existing PO commands |
| Receipt | one posted movement for selected PO lines at one destination | `purchase_order_receipt_post` and linked movement/lot rows | through `入荷登録` workflow |
| Stocktake | one site snapshot plus immutable count rounds | stocktake header/lines/count entries and linked posted adjustments | through the `棚卸し` workflow |
| Material actual | batch step / actual row | `mes.batch_material_actual` | editable until issue posting, correction linkage, or terminal no-use completion |
| Material consumption | posted issue movement linked to batch/step/actual | `production_issue` movement and lot/inventory ledger | through explicit posting or backflush completion |

The UI must never imply that estimated inventory is a second physical inventory balance.

### 4.2 Context Is Shared; Actions Remain Specific

Material and site context may follow the user between tabs. Actions remain attached to the domain where they are valid:

- `新規在庫`, `編集`, `移動`, and `廃棄` belong to `実在庫`.
- `補充方針`, `推移`, and `発注下書き作成` belong to `見込在庫`.
- submit, confirm, cancel, `入荷登録`, and order detail belong to `発注・入荷`.
- `棚卸し開始`, count entry, recount, review, and `差異を確定して在庫反映` belong to `棚卸し`.
- Material actual entry and `使用確定` remain on the batch-step execution page. The inventory workspace shows their history and links; it does not duplicate batch execution.

### 4.3 Physical Receipt Is an Event, Not a Status Shortcut

Changing an order to `受入完了` is not sufficient to add inventory. The physical receipt event must contain actual quantity, receipt time, destination, and line identity and must post a durable inventory movement.

### 4.4 Safe Defaults, Explicit Confirmation

The system should prefill values already known from the order, but the receiver must review the actual delivered quantity and time. The final mutation requires a clear `受入確定` action and confirmation.

The same rule applies to stocktake and consumption:

- a saved count is not an adjustment;
- a saved material actual is not consumption;
- only the clearly labelled final action posts a movement;
- posted facts are corrected through reversal or compensating movements, never overwritten.

## 5. Terminology and Labels

| Concept | Japanese label | Notes |
|---|---|---|
| Parent workspace | `原材料在庫` | Single sidebar entry and page shell |
| Physical inventory tab | `実在庫` | Current posted stock |
| Projection tab | `見込在庫` | Estimated inventory and replenishment actions |
| Procurement tab | `発注・入荷` | PO lifecycle and receipt actions |
| Stocktake tab | `棚卸し` | Site snapshot, blind count, difference review, and posting |
| Open receipt dialog | `入荷登録` | Opens a guided form; does not mutate data |
| Final receipt mutation | `受入確定` | Posts the receipt and inventory atomically |
| Partial status | `一部受入` | Open quantity remains |
| Complete status | `受入完了` | No open quantity remains |
| Start stocktake | `棚卸し開始` | Captures the snapshot and freezes inventory-effective operations at the site |
| Submit count | `カウント提出` | Ends blind entry and opens difference review; no inventory mutation |
| Post differences | `差異を確定して在庫反映` | Approves the reviewed count and posts linked adjustments atomically |
| Saved material actual | `未反映` | Actual row exists but has not changed inventory |
| Posted material consumption | `在庫反映済` | An effective posted issue movement exists |
| Planned no-use outcome | `使用なし` | Explicit zero actual with linked plan and required reason; no inventory movement |
| Confirm material use | `使用確定` | Posts selected non-backflush actual rows after preview |

Avoid `発注完了` and the English-only label `Order Fulfill` because they can be misunderstood as closing an order without recording physical receipt.

## 6. Personas and Authorization

The workspace does not create new roles. It presents existing server permissions clearly.

| Capability | Tenant member | Tenant/system admin | UI policy |
|---|---:|---:|---|
| View physical inventory | existing permission | yes | preserve current access |
| View projection and timelines | yes | yes | read-only derived data |
| Maintain replenishment policy | existing planner/member rule | yes | show only when server-authorized |
| Save PO draft | yes | yes | preserve existing draft-maintenance rule |
| Submit/confirm/cancel PO | no | yes | hide or disable with explanatory text |
| Post receipt | no | yes | `入荷登録` visible only to authorized receivers |
| Start/cancel stocktake | no | yes | admin-only mutation; show a reason when unavailable |
| Enter/recount stock | existing inventory permission | yes | blind read model only; enabled while the stocktake is in counting/recount state |
| Review/post stocktake difference | no | yes | final posting requires reason-complete reviewed lines |
| Save batch material actual | existing batch-execution permission | yes | preserves current rule |
| Post non-backflush consumption | existing batch-execution permission | yes | server revalidates batch, step, source, availability, and versions |
| Reverse uncompleted consumption | existing authorized production rule | yes | exact/estimate only; full event and reason required |
| Correct completed/backflush consumption | no | yes | atomic full-event correction; no standalone reversal |
| Repair ambiguous legacy consumption link | no | yes | blocks posting/completion until repaired |

Server authorization remains authoritative even when the UI hides an action. A stale client must not gain permission from local state.

Use one consistent visibility rule: hide mutation actions from users who lack permission; for an authorized user, keep a normally available action visible but disabled when status, stocktake freeze, validation, or stale data blocks it, and display the concrete reason.

## 7. Information Architecture

### 7.1 Parent Page

The parent page owns:

- breadcrumb and title;
- shared material/site context;
- four-tab navigation;
- cross-tab refresh coordination;
- tab-specific loading isolation;
- deep-link parsing and browser history.

Each existing functional page should become an embeddable child surface rather than being rewritten into one large component.

### 7.2 Recommended Route Contract

Retain `/rawMaterialInventory` as the canonical compatibility route for the first release:

```text
/rawMaterialInventory?tab=actual
/rawMaterialInventory?tab=planning
/rawMaterialInventory?tab=orders
/rawMaterialInventory?tab=stocktake
```

Optional shared context:

```text
material_id=<uuid>
site_id=<uuid>
keyword=<text>
```

Tab-specific filters remain namespaced in component state or explicit query keys; switching tabs must not incorrectly apply a lot-level filter to a material/site projection.

### 7.3 Legacy Route Compatibility

- `/rawMaterialInventory` without `tab` opens `actual`.
- `/material-planning` redirects to `/rawMaterialInventory?tab=planning` while preserving supported filters.
- `/purchase-orders` redirects to `/rawMaterialInventory?tab=orders`.
- `/purchase-orders/:orderId` redirects to the orders tab with the order detail open.
- A stocktake deep link uses `tab=stocktake&stocktake_id=<uuid>` and opens its current workflow stage.
- Existing named routes used by edit/create flows remain valid during migration.

Use redirects rather than breaking bookmarked URLs or links from audit/history screens.

### 7.4 Sidebar

Use one primary sidebar item: `原材料在庫`.

Do not show separate first-level sidebar entries for Material Planning and Purchase Orders after the unified workspace is proven. During rollout, old entries may remain temporarily as aliases to the correct tab.

## 8. Shared Page Layout

### 8.1 Header

The header contains:

- page title `原材料在庫`;
- short explanation based on the active tab;
- last refreshed time;
- one refresh action scoped to the active tab;
- optional contextual primary action for the active tab.

Primary action examples:

- `実在庫`: `新規在庫`
- `見込在庫`: no global create action; row suggestions drive drafts
- `発注・入荷`: `発注書新規作成`
- `棚卸し`: `棚卸し開始` when no active count exists at the selected site; otherwise `棚卸しを再開`

### 8.2 Tabs

- Tabs must use text labels and an active indicator; color alone is insufficient.
- Tab changes update browser history and preserve compatible shared context.
- Tabs should be keyboard accessible with standard arrow/tab behavior.
- A tab may show a small count badge:
  - physical materials/lots;
  - shortage/data-issue count;
  - confirmed orders awaiting receipt;
  - stocktakes requiring counting or review.
- Counts are informational and must not block rendering if one API is unavailable.

### 8.3 Shared Context Bar

Recommended shared controls:

- material search/selection;
- inventory-counting site selection;
- `Clear context` action.

Rules:

- Material selection follows the user between all tabs.
- Site selection follows the user where the selected site is valid.
- On `棚卸し`, material context filters the visible count lines but never narrows the captured first-release full-site scope. An opened stocktake fixes its site until post/cancel.
- Each tab may add local filters below the shared bar.
- Hidden local filters must not silently affect another tab.
- The active filter state must be visible and removable.

### 8.4 Independent Tab Loading

- Lazy-load the active tab.
- Cache inactive tab component state during normal switching.
- A failure in purchasing must not prevent physical inventory from loading.
- Refresh only the affected tab unless a successful command changes cross-tab data.

### 8.5 List Table Design

The four tabs keep distinct row grains. They must not be flattened into one misleading table.

| Tab | Row grain | First-release columns | Row action policy |
|---|---|---|---|
| `実在庫` | material summary with expandable lot/site positions | material code/name, actual quantity and UOM, location/lot summary, expiry/warning | inventory view/edit actions only |
| `見込在庫` | material + demand site | actual, future need, confirmed incoming, minimum estimated balance, shortage date, suggested order quantity, completeness/status | timeline, policy, or safe PO draft |
| `発注・入荷` | purchase-order header | order no., supplier, status, scheduled delivery, destination/open summary, update time | one state-valid primary action; `入荷登録` for open confirmed supply |
| `棚卸し` | stocktake header | stocktake no., site, status, counted/total and accepted progress, updated time, action | resume/view the current stage |

Table headers use a gray background and bold type. Desktop uses one stable header and horizontal scrolling rather than collapsing business fields. Mobile may render cards, but keeps the same labels and primary action. Quantity columns are right-aligned and always paired with UOM. Status is text (optionally with color), never color alone. Loading, empty, and error rows span the table without shifting column meaning.

The stocktake detail list is stage-sensitive: `counting` omits expected and variance fields at the API and UI boundary; `review` adds expected/latest/variance/reason/recount; terminal views are read-only. The list view itself never exposes editable inventory quantity.

## 9. `実在庫` Tab

The existing Raw Material Inventory page specification remains authoritative for its lot/material behavior. In the unified workspace it becomes the `実在庫` child surface.

### 9.1 Core Content

- Material-level summary rows.
- Expandable positive lot/site/UOM rows.
- Material type tree/filter.
- Current quantity and location summary.
- Material detail with inventory by location and movement history.

### 9.2 Actions

- `新規在庫`
- `編集`
- `移動`
- `廃棄`
- `発注から入荷登録` as a contextual shortcut to the orders queue, not a generic receipt mutation

`新規在庫` means a manual opening/adjustment workflow and must be visually separate from `発注から入荷登録`. PO receiving is initiated from an eligible order so that order-line identity and open quantity cannot be lost.

When the selected site has an active stocktake freeze, inventory-effective actions remain visible but disabled with `棚卸し中のため在庫を変更できません`. A link opens the active stocktake. Read-only inventory and movement history remain available.

### 9.3 Post-Receipt Highlight

After successful receipt, returning to `実在庫` should:

- refresh affected material/site data;
- optionally focus or briefly highlight the received material;
- show a success message with order number, received quantity/UOM, and movement reference;
- provide `移動履歴を表示` or equivalent detail link.

The highlight is transient; the movement and audit records are durable.

## 10. `見込在庫` Tab

The existing Material Planning behavior remains authoritative and is embedded inside the workspace.

### 10.1 Core Content

- real on-hand quantity;
- committed batch demand;
- optional forecast batch demand;
- confirmed open incoming quantity;
- minimum projected inventory;
- first shortage date;
- suggested base/purchase quantity;
- severity and data-quality warnings.

### 10.2 Actions

- `推移`
- `補充方針`
- `発注下書き作成`
- contextual `発注を表示` when related orders exist.

### 10.3 Draft Creation

Draft creation follows the approved estimating-inventory policy:

- only a positive, safe suggestion with a base UOM is eligible;
- missing optional supplier/purchasing defaults do not block opening the draft;
- complete purchase conversion uses the server suggestion;
- missing conversion falls back to base UOM/factor `1` with a review warning;
- missing supplier remains blank and required before save;
- draft creation does not count as incoming supply.

Opening the editor switches to `発注・入荷` with an unsaved, clearly labelled editor state. The tab change itself creates no data. After the first successful save, replace the temporary editor route/state with the durable order ID. Navigating away with unsaved changes requires a discard confirmation.

### 10.4 Incoming Event Link

A confirmed incoming event in the timeline may link to the related order detail. If the order is eligible for receiving and the user is authorized, the order detail exposes `入荷登録`.

Do not place a one-click receipt mutation directly on the timeline event.

## 11. `発注・入荷` Tab

This tab embeds the existing Purchase Orders capability and makes open receipt work prominent.

### 11.1 Default View

Open the operational filter `要対応` by default. It includes overdue/today arrivals, other confirmed or partially received open orders, and submitted orders awaiting admin action. Users can switch to `すべて` without clearing shared material/site context.

Default ordering:

1. confirmed/partially received orders with scheduled delivery today or overdue;
2. other confirmed/partially received orders;
3. submitted orders;
4. drafts;
5. terminal orders when explicitly included.

Default filters should emphasize operational work without hiding access to all orders.

### 11.2 Summary Cards

Recommended cards:

- `入荷待ち`: confirmed/partially received open orders;
- `本日入荷予定`;
- `入荷遅延`;
- `下書き・申請中`.

Cards filter the list when activated and always display their active state.

### 11.3 Order Row/Card

Show:

- order number;
- supplier;
- status text;
- next scheduled delivery;
- destination summary;
- open line/quantity summary;
- late indicator;
- primary valid next action.

For confirmed/partially received open orders, `入荷登録` is the primary action for authorized receivers.

### 11.4 Status and Action Matrix

| PO state | Counts as incoming | Editable | `入荷登録` | Other primary action |
|---|---:|---:|---:|---|
| `draft` | no | yes | no | save / submit |
| `submitted` | no in conservative projection | no | no | confirm or cancel |
| `confirmed` | yes | no | yes when open | receive or cancel remainder |
| `partially_received` and open | yes for open remainder | no | yes | receive remainder or cancel remainder |
| `received` | no open remainder | no | no | view history |
| `cancelled` | no | no | no | view history |
| closed partial | no open remainder | no | no | view receipt/cancellation history |

## 12. `入荷登録` Workflow

### 12.1 Entry Conditions

Enable `入荷登録` only when all are true:

- the user has existing receipt authorization;
- the order status is `confirmed` or `partially_received`;
- the order is not closed;
- at least one line has positive open quantity;
- the destination site remains active and inventory-counting;
- no active stocktake freezes the selected destination.

The server revalidates all conditions. UI eligibility is guidance, not authority.

### 12.2 Dialog Structure

Use one large modal on desktop and a full-screen dialog on mobile. Do not alternate between modal and side-panel patterns for the same task. The dialog has four sections.

#### A. Order Context — Read-Only

- order number;
- supplier;
- current order status;
- order date;
- scheduled delivery date/late state.

#### B. Destination — Selected from Order Lines

- Show only destination sites present on currently open lines.
- Default to the only destination when there is one.
- For multiple destinations, require the receiver to choose one.
- One receipt submission contains lines for exactly one destination.
- The receiver cannot substitute an unrelated destination.

#### C. Receipt Lines

For each open line at the selected destination, show:

- material name/code;
- ordered quantity;
- already received quantity;
- cancelled quantity when applicable;
- open quantity;
- purchase UOM;
- base-UOM conversion as read-only reference;
- a line-selection checkbox;
- actual receipt quantity input;
- lot/expiry/attribute inputs for that line.

Quantity behavior:

- for a one-line order, select the line and default actual quantity to open quantity;
- for a multi-line order, begin with no line selected and provide `全て選択`; selecting a line defaults it to open quantity;
- allow reducing it for partial receipt;
- clearing selection excludes a line; do not use an ambiguous zero quantity as the main selection control;
- reject negative quantity;
- reject total above the latest server open quantity;
- preserve decimal input as a string and enforce the durable quantity precision policy;
- always display the UOM beside the value.

One order line may be split into multiple receipt rows when delivery contains multiple supplier lots or expirations. The sum of split rows must not exceed the latest open quantity. Each split row owns its lot number, expiry, attributes, and actual quantity.

#### D. Receipt Details

- receipt timestamp, defaulted to current JST local time;
- receipt note.

Existing lot selection must be limited to matching tenant, material, destination, UOM, active status, and server compatibility rules.

### 12.3 Review Step

Before final posting, show a concise review:

- `受入後の実在庫増加` by material/UOM;
- `発注残数` before and after;
- resulting order state: `一部受入` or `受入完了`;
- movement timestamp and destination;
- warning that this posts an auditable inventory movement.

The review is mandatory and calls `purchase_order_receipt_preview` with the exact proposed rows. Keep the review inline in the same dialog so users can return to editing without losing input. The preview is advisory until the final command locks and revalidates the order; any edit invalidates it and requires preview again.

### 12.4 Final Confirmation

The final button is `受入確定`.

Confirmation text should identify the order and the number of positive receipt lines. Disable the button while posting and prevent double submission.

### 12.5 Authoritative Command

`public.purchase_order_receipt_post(p_order_id, p_doc)` remains the only mutation boundary for PO receipt.

To support split lots without a new RPC, the existing preview/post functions require a versioned additive enhancement: accept multiple receipt rows for one PO line, assign a unique receipt row/line number, retain the original PO line number separately, and validate the cumulative quantity across all split rows against current open quantity. The current command's one-row-per-PO-line behavior remains valid for existing callers.

The command document retains:

- order row version;
- selected destination site;
- explicit offset-bearing movement timestamp;
- line IDs, line row versions, and quantities;
- optional existing lot/new lot metadata supported by the current API;
- stable request key for idempotency.

### 12.6 Atomic Success Outcome

One successful command transaction must:

1. lock and validate the order and relevant lines;
2. validate destination, status, row versions, quantities, and UOM snapshots;
3. save and post one purchase receipt movement;
4. link movement lines durably to purchase-order lines;
5. create or update compatible lots and lot attributes;
6. refresh physical inventory projections;
7. reconcile received/open/cancelled quantities;
8. advance the order/line receipt state;
9. record audit and idempotency history;
10. return movement, lot, and reconciliation references.

No client-side direct inventory insert or optimistic balance mutation is permitted.

## 13. `棚卸し` Grand Design

### 13.1 First-Release Boundary

One stocktake covers:

- one active inventory-counting site;
- every raw-material lot/UOM position held directly at that site;
- only `public.inv_inventory` positions where `equipment_id is null`;
- positive expected positions captured when counting starts, plus unexpected positions entered by the counter.

Equipment/tank-held material, partial-site cycle counts, material-subset counts, offline synchronization, barcode hardware integration, and simultaneous overlapping counts are deferred. A site may have only one active stocktake in `counting`, `review`, or the transaction-internal `posting` state.

### 13.2 Three New Durable Tables

Stocktake requires three inventory-domain tables. The approved `mes.proc_*` procurement tables are unchanged; stocktake is not procurement and therefore uses the existing `public.inv_*` naming convention.

#### `public.inv_stocktake`

One header per stocktake.

| Column | Policy |
|---|---|
| `id uuid` | primary key |
| `tenant_id uuid` | required tenant scope; tenant is derived by commands |
| `stocktake_no text` | generated durable display number, unique within tenant |
| `site_id uuid` | required inventory-counting site |
| `status text` | `draft`, `counting`, `review`, internal-only `posting`, `posted`, or `cancelled` |
| `blind_count boolean` | `true` in the first release |
| `snapshot_at timestamptz` | set exactly once by `棚卸し開始` |
| `freeze_started_at timestamptz` | movement-freeze start; null while draft |
| `snapshot_ledger_hash text` | SHA-256 of the canonical effective site-held movement-side set at start |
| `snapshot_projection_hash text` | SHA-256 of the canonical site-held `inv_inventory` position set at start |
| `submitted_at timestamptz`, `submitted_by uuid` | count submission audit |
| `approved_at timestamptz`, `approved_by uuid` | final reviewer/approver recorded by posting |
| `posted_at timestamptz`, `posted_by uuid` | adjustment posting audit |
| `cancelled_at timestamptz`, `cancelled_by uuid`, `cancel_reason text` | mandatory cancellation audit |
| `increase_movement_id uuid` | optional positive adjustment movement |
| `decrease_movement_id uuid` | optional negative adjustment movement |
| `notes text` | optional header note |
| `row_version bigint` | positive, server-incremented optimistic token |
| `created_at timestamptz`, `created_by uuid`, `updated_at timestamptz`, `updated_by uuid` | standard audit fields |

Constraints and indexes:

- one partial unique active record per tenant/site for statuses `counting`, `review`, and `posting`;
- `snapshot_at`, `freeze_started_at`, and both snapshot hashes are required in `counting`, `review`, `posting`, and `posted`; a draft cancelled before start may keep them null;
- clients cannot request or persist `posting`; only `inventory_stocktake_post` may hold that state inside its transaction;
- posted records have `approved_at/by` and `posted_at/by`;
- cancelled records have a nonblank reason;
- IDs use ordinary single-column foreign keys with `ON DELETE RESTRICT`; commands cancel rather than physically delete durable stocktakes;
- normal foreign keys are sufficient for the first release. Composite tenant-safe foreign keys are explicitly not required; RLS remains enabled and security-definer commands still derive and validate tenant scope server-side.

#### `public.inv_stocktake_line`

One captured or unexpected physical position.

| Column | Policy |
|---|---|
| `id uuid`, `tenant_id uuid`, `stocktake_id uuid` | identity and parent |
| `line_no integer` | stable display/order number within the stocktake |
| `line_kind text` | `expected` or `unexpected` |
| `material_id uuid`, `uom_id uuid` | required count identity |
| `lot_id uuid` | required for captured positions; nullable until an unexpected new lot is resolved |
| `site_id uuid` | copied from the header for indexed scope checks |
| `position_snapshot jsonb` | immutable material code/name, lot number, expiry, UOM label, and relevant lot attributes captured at start/addition |
| `expected_qty numeric(24,6)` | immutable ledger snapshot; zero for unexpected lines |
| `latest_count_entry_id uuid` | latest immutable count attempt used for candidate review |
| `latest_counted_qty numeric(24,6)` | read-optimized quantity from the latest count entry |
| `accepted_count_entry_id uuid` | accepted immutable count attempt; null until accepted |
| `final_counted_qty numeric(24,6)` | quantity from the accepted entry only; null until accepted |
| `variance_qty numeric(24,6)` | accepted `final_counted_qty - expected_qty`; null until accepted |
| `count_status text` | `pending`, `counted`, `recount_required`, or `accepted` |
| `variance_reason_code text`, `variance_reason text` | required for accepted non-zero differences |
| `new_lot_doc jsonb` | material-compatible lot number, expiry, and attributes for a new unexpected lot |
| `adjustment_movement_line_id uuid` | populated after a non-zero difference posts |
| `row_version bigint` | positive server-incremented optimistic token |
| `created_at timestamptz`, `created_by uuid`, `updated_at timestamptz`, `updated_by uuid` | standard audit fields |

Captured lines are unique by stocktake and site-held lot/UOM position. Unexpected lines receive a stable server `count_key`; duplicate compatible positions are merged deliberately rather than through client-side arithmetic. The accepted entry must belong to the same line and cannot differ from the line's latest entry at acceptance time. Quantity is never binary floating point.

#### `public.inv_stocktake_count_entry`

An immutable count attempt. Recounting inserts another row instead of overwriting history.

| Column | Policy |
|---|---|
| `id uuid`, `tenant_id uuid`, `stocktake_line_id uuid` | identity and parent |
| `count_round integer` | starts at 1 and increases per line |
| `counted_qty numeric(24,6)` | non-negative; zero is an explicit physical count |
| `counted_at timestamptz`, `counted_by uuid` | server audit timestamp/user |
| `note text` | optional count observation |
| `request_key text` | stable idempotency key for retry of the same entry |
| `created_at` | immutable creation timestamp |

The `(stocktake_line_id, count_round)` and tenant/request-key pairs are unique. Entries are insert-only through commands. Saving a count updates `latest_count_entry_id/latest_counted_qty`; accepting it copies the same entry/quantity to `accepted_count_entry_id/final_counted_qty` and derives `variance_qty`.

### 13.3 Status and Command State Machine

```text
draft
  -> counting       棚卸し開始: snapshot + movement freeze
counting
  -> review         カウント提出
  -> cancelled      admin cancel with reason
review
  -> counting       selected lines returned for recount
  -> [posting]      internal transaction-only adjustment state
       -> posted    approve + post differences atomically
  -> cancelled      admin cancel with reason
posted / cancelled  terminal and read-only
```

Recommended read/command contracts:

| Contract | Responsibility |
|---|---|
| `inventory_stocktake_list_get(jsonb)` | active/recent queue and summary counts |
| `inventory_stocktake_count_get(uuid, jsonb)` | counter-safe blind identity, progress, and own/latest entry state; never expected/variance data |
| `inventory_stocktake_detail_get(uuid)` | role/status-filtered review/history detail; expected values require reviewer authorization after submission |
| `inventory_stocktake_create(jsonb)` | create/update a draft for one site |
| `inventory_stocktake_start(uuid, jsonb)` | validate versions, freeze site, capture deterministic snapshot |
| `inventory_stocktake_unexpected_add(uuid, jsonb)` | add a server-validated raw-material position for an existing compatible lot or a new lot document |
| `inventory_stocktake_count_save(uuid, jsonb)` | append count entries and update line summaries |
| `inventory_stocktake_submit(uuid, jsonb)` | require every captured line to have an explicit count |
| `inventory_stocktake_review_save(uuid, jsonb)` | save variance reasons and accept reviewed lines without posting |
| `inventory_stocktake_recount(uuid, jsonb)` | return selected lines to counting with a reason |
| `inventory_stocktake_post_preview(uuid, jsonb)` | deterministic increases/decreases and preview hash |
| `inventory_stocktake_post(uuid, jsonb)` | approve and post reviewed differences atomically |
| `inventory_stocktake_cancel(uuid, jsonb)` | release freeze with mandatory reason; never post inventory |

Every mutation accepts the expected header `row_version`; line-changing commands also accept expected line versions. Count append uses an immutable per-entry request key, and final post uses the existing command-receipt idempotency infrastructure. Start, submit, review, recount, and cancel are serialized, version-checked state transitions with no duplicate inventory effect. Stocktake therefore does not need a fourth business table. New or changed stored functions start at/increment the required JSON version comment immediately after the function definition.

Blind counting is enforced by data access, not CSS:

- authenticated application roles receive no direct `SELECT` or mutation grant on the three stocktake tables;
- tenant scoping remains RLS defense-in-depth, but RLS is not treated as column secrecy;
- counters use `inventory_stocktake_count_get`, which omits `expected_qty`, candidate/final variance, snapshot hashes, and other counters' notes;
- `inventory_stocktake_detail_get` returns expected/final values only to an authorized reviewer while status is `review`, `posting`, `posted`, or `cancelled`; cancellation before submission does not reveal expected quantities to ordinary counters;
- count/recount commands never accept expected quantity or variance from the client; the server derives both from the stored snapshot and count entry.

### 13.4 Starting and Freezing a Count

`棚卸し開始` is the authoritative snapshot boundary. In one transaction it must:

1. acquire the site's exclusive stocktake transaction lock;
2. reject another active stocktake at the site;
3. validate the site is active and inventory-counting;
4. call a stocktake-specific snapshot helper that compares only site-held positions (`equipment_id is null`), without the equipment-held rows included by the general reconciliation API;
5. reject site-held ledger/projection drift and any affected lot-total inconsistency, then calculate canonical movement-side and projection-position SHA-256 hashes;
6. capture every positive site-held lot/UOM balance plus its immutable `position_snapshot` as an expected line;
7. store both hashes, set `snapshot_at`, activate the freeze, and transition to `counting`;
8. retain the exclusive lock until transaction commit;
9. return the first blind count page and the new header version.

An unresolved site-held ledger/projection mismatch blocks start and links an admin to inventory reconciliation. The existing general reconciliation API may still report equipment-held mismatches, but those are not part of the first-release stocktake start predicate. Reconciliation itself is not stocktake: `inventory_reconciliation_execute` aligns the ledger with the existing projection, while stocktake records a new physical fact and adjusts both ledger and projection.

The concurrency protocol uses one deterministic advisory-lock key derived from tenant and site:

- `public._inventory_stocktake_lock_sites_shared(p_tenant uuid, p_site_ids uuid[])` sorts/deduplicates sites and acquires transaction-level shared locks;
- `public._inventory_stocktake_lock_site_exclusive(p_tenant uuid, p_site_id uuid)` acquires the matching transaction-level exclusive lock;
- `public._inventory_assert_no_active_stocktake(p_tenant uuid, p_site_ids uuid[], p_error_code text)` checks `counting`, `review`, and `posting` after the shared locks are held;
- stocktake start/post/cancel acquire an exclusive transaction-level site lock;
- an ordinary inventory-effective command acquires shared transaction-level locks for every site-held source/destination it will change, sorted by site UUID, before checking active stocktake state;
- if a movement obtained the shared lock first, start waits and snapshots its committed result; if start obtained the exclusive lock first, the movement waits and then sees the active freeze;
- commands that affect equipment-only positions do not pass that site as a site-held position; transitions between site-held and equipment-held stock do;
- site deactivate/delete commands acquire the exclusive site lock and reject an active stocktake so a count cannot become stranded on an invalid site.

From snapshot until post/cancel, every inventory-effective command must reject a change that touches a counted site-held position. A shared server guard is required and must be called early by, at minimum:

- manual raw-material create/adjust/move/dispose;
- PO receipt and receipt reversal;
- batch exact/estimated issue, backflush, and production receipt;
- moves between site-held stock and equipment/tanks;
- inventory reversal, reconciliation execution, and other adjustment commands.

The guard evaluates the actual positions a command would change. Because first-release scope is the whole site, it also blocks creation of a new site-held position at the counted site even when no snapshot line existed. Operations entirely outside the counted site remain available. Saving a PO draft, batch actual draft, note, or other non-inventory-effective record remains allowed.

Command checks are for early errors, not the final invariant. `trg_inv_movement_line_stocktake_freeze` on posted movement-line insert/update/delete and `trg_inv_movement_header_stocktake_freeze` on status/source/destination transition must derive site-held sides with the same canonical direction rules as the inventory ledger. `trg_inv_inventory_stocktake_freeze` guards site-held projection insert/update/delete. All acquire/check the same lock protocol and reject a frozen-site change. Application roles keep no direct mutation grant on `lot`, `inv_inventory`, movement headers, or movement lines. These database boundaries protect the freeze when an existing or future security-definer command omits the early helper or ledger write.

`public._inventory_stocktake_site_snapshot(p_tenant uuid, p_site_id uuid) returns jsonb` returns the complete unpaginated site-held position set, ledger/projection reconciliation result, canonical movement-side hash, projection hash, and current full-ledger-versus-`lot.qty` consistency for every affected lot. The movement-side hash includes movement/line identity, effective status/reversal identity, direction, lot, UOM, and quantity, so an out-and-back site-held movement cannot evade detection merely because the ending balance is unchanged. Full lot consistency is revalidated rather than hashed across the count, allowing legitimate equipment-only movements on the same lot while still rejecting direct lot drift. `movement_at` is never used as the concurrency watermark because callers may legitimately backdate it.

### 13.5 Blind Count UX

The `棚卸し` tab starts with:

- an active-stocktake card for the shared site;
- progress: counted positions / total captured positions;
- freeze start time and elapsed duration so a forgotten active count is conspicuous;
- `棚卸しを再開` when counting is active;
- `差異確認を再開` when review is active;
- recent posted/cancelled history;
- `棚卸し開始` only when no active count exists.

Starting uses a concise confirmation dialog showing site, included boundary, excluded equipment-held stock, and the operational freeze warning. It never starts from a single unconfirmed click.

The blind count surface:

- shows material, lot number, UOM, location/site, expiry, and identifying attributes;
- hides expected quantity, current projected quantity, and variance;
- provides one large numeric input with UOM and `0として記録`;
- preserves decimal text and normalizes only on the server;
- supports material/lot search and `未入力のみ`;
- saves each entry independently so one validation error does not lose other work;
- displays saving/saved/error state per row; offline editing/synchronization is not supported in the first release;
- uses cards with a sticky save/next action on mobile and a keyboard-friendly table on desktop.

`見つからない在庫を追加` creates an unexpected line. The user must choose a material and a UOM from the same dimension/base-code conversion family, then either select an existing compatible lot or supply new-lot data. The new-lot form renders the active attributes assigned to the selected material type and sends them as typed `new_lot_doc.attr_values`; the server rejects duplicate/unassigned attributes, missing required attributes, value columns inconsistent with `attr_def.data_type`, definition-UOM mismatches, range/regex/allowed-value failures, and inactive or wrong-domain references. Date values remain `YYYY-MM-DD`, and timestamp values require an explicit timezone. The server captures the immutable values in `position_snapshot`, requires a positive count before submission, and repeats full attribute validation immediately before lot creation so a definition change during counting fails closed. Posting persists the attributes atomically with the increase adjustment. Expected stock not found must be explicitly counted as zero; omission is not interpreted as zero.

Each successful count append advances only `latest_count_entry_id/latest_counted_qty` and sets the line to `counted`. It does not populate final quantity or variance and does not adjust inventory. A retry with the same per-entry request key returns the original count round.

### 13.6 Review, Recount, and Approval UX

`カウント提出` is enabled only when every expected line has a latest count and every unexpected line has valid identity data. Submission calculates candidate variance from `latest_counted_qty - expected_qty` server-side and reveals it only through the authorized review read model. Zero-difference lines atomically copy the latest entry/quantity to the accepted/final fields and become `accepted`; difference lines remain `counted` until `inventory_stocktake_review_save` accepts that exact latest entry with a reason or requests recount.

The review view defaults to `差異あり` and sorts by operational risk, then absolute difference. It shows:

- material/lot/site/UOM;
- expected, latest count, and difference;
- count round and counter;
- expiry/lot warnings;
- variance reason and note;
- `再カウント依頼` for selected lines.

Recommended reason codes are `破損`, `廃棄漏れ`, `こぼれ・減耗`, `期限切れ`, `未記録入荷`, `未記録使用`, `計数誤り`, `単位誤り`, `不明`, and `その他`. A non-zero accepted difference requires a reason; `不明` and `その他` also require details. Zero differences can be accepted in bulk.

A recount clears `accepted_count_entry_id`, `final_counted_qty`, and `variance_qty`, marks the line `recount_required`, and returns the header to `counting` without deleting any count round. The next count appends a higher round and becomes the new latest entry. The recount entry panel again hides expected and difference values while entering the new number, although the prior review remains in the audit history.

The final action is `差異を確定して在庫反映`. It opens a mandatory preview showing increase/decrease totals, affected lots, new lots, reason completeness, and resulting balances. Posting records the current admin as approver and poster. If stronger separation of duties is later required, an explicit `approved` status can be added without changing the count-entry model; it is not required in the first release.

### 13.7 Authoritative Posting Rules

`inventory_stocktake_post` must execute in one transaction and:

1. acquire the site's exclusive stocktake transaction lock;
2. lock the header, all lines, accepted count entries, affected lots, and site inventory positions in deterministic order;
3. revalidate header/line versions, `review` state, permission, every line's accepted-entry identity, mandatory reasons, and every to-be-created lot's current assigned/required/typed attribute contract;
4. recompute the exact preview and reject a stale preview hash;
5. recompute the stocktake-specific snapshot, require both stored hashes to match, and require current full-ledger-versus-lot totals/status/UOM to be consistent before creating any stocktake movement;
6. transition the locked header to transaction-internal `posting`;
7. resolve every unexpected line to one compatible existing lot or create a new lot;
8. post at most two `adjustment` movement headers: one site-destination increase and one site-source decrease;
9. insert movement lines and `PRODUCE`/`CONSUME` lot edges linked through stocktake/line metadata;
10. apply each delta to total lot quantity, preserving any excluded equipment-held quantity;
11. mark a lot `consumed` only when its total effective balance becomes zero; otherwise keep it active;
12. rebuild affected `inv_inventory` positions from the ledger and assert non-negative exact results;
13. store movement references, approve/post audit, transition to `posted`, and release the freeze;
14. return stocktake, movement, affected material/site, and reconciliation references.

The database movement/projection guards permit a frozen-site write only inside the locked stocktake-post transaction: the named stocktake must be in internal `posting` state and match the transaction-local post context. Application callers cannot request `posting`, set that context through an exposed RPC, or execute the internal helpers. The stocktake command itself derives every adjustment line from the locked accepted rows, constrains the movement type/site/direction/quantity/UOM/lot metadata, applies the corresponding lot/projection delta, and revalidates non-negative and full-lot consistency. Any failure rolls back movements, lot/projection changes, and internal state together, leaving the durable header in `review` and the freeze active.

A mixed count may need both movement headers because movement direction is carried by the header; positive and negative lines must not be incorrectly placed in one directionless movement. Zero differences create no movement line. Counted zero is valid. Negative adjustments may reduce only the counted site-held position, not equipment-held stock. Inventory history shows `棚卸差異` and links back to the stocktake number.

Direct writes to `lot.qty` or `inv_inventory.qty` from the UI are prohibited. The stocktake command updates the lot and projection only as part of the linked adjustment transaction.

### 13.8 Cancellation, Recovery, and Cross-Page State

- A draft can be cancelled without a freeze; it is retained as audit history rather than physically deleted.
- Cancelling `counting` or `review` is admin-only, acquires the site's exclusive transaction lock, requires a reason, preserves all counts, posts no movement, and releases the freeze atomically. The internal `posting` state cannot be cancelled by another request.
- A stale version keeps the user's unsaved input visible, reloads authoritative progress, and asks for review before retry.
- A timeout re-queries by request key before another post attempt.
- Posted and cancelled stocktakes are immutable.
- All four workspace tabs and affected batch-step pages show a persistent site-level `棚卸し中` banner with a link to the active count.
- After post, refresh actual inventory, estimated inventory, stocktake history, tab badges, and affected batch material source candidates. Purchase orders themselves need refresh only if an open receipt dialog was blocked/stale.

## 14. Material Consumption Grand Design

### 14.1 Supported Boundary Today and Target Decision

Current behavior already supports saving actual material rows in `mes.batch_material_actual`. Those rows do not by themselves post inventory. The existing backflush completion path posts `production_issue` movements for `backflush` steps. The missing boundary is inventory-effective posting for non-backflush `exact` and `estimate` actuals.

The target keeps these concerns separate:

```text
Actual entry/save
  -> mes.batch_material_actual (`未反映`)
Explicit use confirmation OR backflush step completion
  -> posted production_issue linked to actual rows (`在庫反映済`)
Correction
  -> audited reversal/compensation; original actual and movement remain visible
```

Material consumption stays on the batch-step execution page because that is where the operator knows what was actually used. The inventory workspace displays the resulting movement, batch, step, and actual links but does not provide a second consumption form.

### 14.2 Consumption Modes

| Mode | Operator behavior | Inventory posting point | Allocation policy |
|---|---|---|---|
| `exact` | select exact lot/site or equipment/allocation and enter actual quantity | explicit `使用確定` before step completion | consume exactly the selected position |
| `estimate` | enter actual material/quantity/source site; lot may remain unselected | explicit `使用確定` before step completion | server FIFO preview and locked allocation |
| `backflush` | review/default actual quantities; lot may be explicit or server FIFO | atomically with `工程完了` | existing backflush behavior |

One step must not mix `exact` and `backflush` plans in the first release. Recipe release validation should reject new mixed steps. Existing mixed steps remain viewable but completion is blocked with a repair message. `estimate` and `exact` rows may be posted together only when they share the already-required common source site; each row still uses its own allocation rule.

### 14.3 Durable Actual Posting Claim and States

No new consumption business table is required, but metadata alone is not a sufficient one-time posting claim or no-use outcome. Add these columns to `mes.batch_material_actual`:

| Column | Policy |
|---|---|
| `inventory_issue_movement_id uuid` | one claimed `production_issue` header; ordinary FK with `ON DELETE RESTRICT` |
| `inventory_posted_at timestamptz` | server posting instant; required with issue movement |
| `inventory_reversal_movement_id uuid` | one posted inverse movement; ordinary FK with `ON DELETE RESTRICT` |
| `inventory_reversed_at timestamptz` | server reversal instant; required with reversal movement |
| `inventory_correction_of_movement_id uuid` | original issue corrected by this replacement/no-use row; ordinary FK with `ON DELETE RESTRICT` |
| `consumption_outcome text` | required after migration; `used` for positive actual usage or `no_use` for a reasoned zero outcome |
| `no_use_reason text` | required and nonblank only when `consumption_outcome = 'no_use'` |

Constraints require reversal to have an issue claim, require each timestamp with its corresponding movement, and forbid clearing/changing any claim or correction reference after it is set. A positive actual must have `consumption_outcome = 'used'` and no no-use reason. A zero actual must have `consumption_outcome = 'no_use'`, a typed `batch_material_plan_id`, a nonblank reason, and no issue/reversal claim. Install the outcome check as `NOT VALID`, backfill/repair legacy rows, then validate it before enabling completion. Index all movement references. One movement may claim several actuals, and one FIFO-split actual may have several movement lines, but one actual can claim only one issue header and one subsequent reversal header.

The read state is:

- `使用なし`: zero quantity, linked plan, durable `no_use` outcome/reason, and no issue claim;
- `未反映`: positive quantity with no issue claim and no unresolved legacy issue metadata;
- `在庫反映済`: issue claim exists, has an effective posted issue, and no reversal claim exists;
- `取消済`: issue and effective posted reversal claims both exist;
- `要確認`: references/statuses are inconsistent, or legacy movement metadata cannot be resolved to exactly one issue/reversal chain.

Each issue movement line still identifies tenant, batch, step, material actual, optional material plan, material, lot, source site/equipment, allocation, quantity, and UOM. Commands write and UUID-validate `meta.batch_material_actual_id`; read models expose it as typed UUID data. The actual's movement columns are the authoritative claim, while metadata supplies line-level traceability and FIFO split allocation.

The migration first sets positive actuals to `used`. It classifies a zero row as `no_use` only when a typed plan and an existing nonblank no-use reason can be proven from current structured data; unresolved zero rows enter the repair report and block completion until corrected. It then groups existing `production_issue` metadata by material actual. Exactly one distinct issue movement is backfilled only when its tagged lines sum exactly to `actual_qty` at six-decimal precision and every tagged line matches the actual material, UOM, and batch; its one effective reversal is also backfilled. On replay, an older claim that fails those same conditions has only its issue/reversal pointer and timestamps cleared under an exclusive table lock; movement and actual facts are retained and the row becomes `要確認`. Multiple issue movements, wrong quantities/identities, invalid UUIDs, multiple reversals, or inconsistent zero rows remain `要確認`, appear in the migration diagnostic before constraint validation, and block posting/completion until repaired. A plan-linked positive actual with ambiguous issue metadata also makes the projection incomplete and disables included-demand purchase suggestions. The migration and projection never guess among ambiguous links.

Draft actuals remain editable through `batch_step_save_material_actuals`, which writes and validates `consumption_outcome`/`no_use_reason` server-side. It acquires the batch row lock before the step row lock and reads terminal state only from those locked rows. Therefore a concurrent batch finish or step completion either commits first and makes the save fail, or waits until the already-authorized draft save commits. Ordinary saving/posting is rejected after the step becomes `completed`, `skipped`, or `cancelled`, and after the batch is `finished`; a client-provided correction flag cannot bypass that boundary. Once `inventory_issue_movement_id` or `inventory_correction_of_movement_id` is set, material, lot, quantity, UOM, source, allocation, plan identity, consumed timestamp, outcome/reason, and all claim references remain immutable. A planned no-use row also becomes immutable when its step completes. Additional or corrected usage is a new actual row created only by the atomic correction command, not an edit to a claimed row.

`trg_batch_material_actual_inventory_claim` runs before insert/update/delete, validates plan/material/UOM identity, claim/outcome immutability and referenced movement type/tenant, and rejects cascade deletion of claimed, correction, or terminal no-use history. A deferred constraint check verifies by commit that every issue claim names a posted/validly reversed `production_issue`, that the rounded sum of matching movement lines exactly equals the actual quantity, every reversal claim names its effective posted inverse, and every correction reference names the same-tenant `production_issue` event being corrected. This permits the open-header/claim/line/post sequence inside one transaction without permitting an orphan or partial claim to commit.

### 14.4 Read and Command Contracts

Keep:

- `batch_step_save_material_actuals(p_batch_step_id, p_rows)` for editable actual rows;
- `batch_step_complete_backflush_release(...)` / current backflush completion boundary for atomic backflush and step completion.

Add for non-backflush modes:

| Contract | Responsibility |
|---|---|
| `batch_step_material_consumption_preview(p_batch_step_id uuid, p_doc jsonb)` | validate selected actuals and return exact source allocations, shortages, and preview hash |
| `batch_step_material_consumption_post(p_batch_step_id uuid, p_doc jsonb)` | lock/revalidate and post one issue event for selected unposted actuals |
| `batch_step_material_consumption_reverse(p_movement_id uuid, p_doc jsonb)` | pre-completion full-event reversal for exact/estimate issues only |
| `batch_step_material_consumption_correction_preview(p_movement_id uuid, p_doc jsonb)` | review a completed-step/backflush full-event replacement or no-use correction |
| `batch_step_material_consumption_correction_post(p_movement_id uuid, p_doc jsonb)` | atomically reverse the original and post/record its complete correction |

The preview/post document contains:

- `expected_batch_row_version` from `public.mes_batches.row_version`;
- `expected_step_row_version` from `mes.batch_step.row_version`;
- selected material-actual IDs plus the preview's stable identity fingerprints; saving actuals advances the parent step version;
- explicit offset-bearing consumption timestamp where not already fixed;
- preview hash and stable request key for post;
- reason for unplanned rows and any required material-action confirmation.

The batch row version is mandatory in addition to the step version. It prevents posting against a batch whose recipe/plan/status changed while the operator was editing. Every new/changed stored function follows `docs/db/stored-function-versioning.md`.

### 14.5 Exact and Estimated Posting

Preview must:

1. lock/read the live batch and step consistently for calculation;
2. reject cancelled/archived batches and invalid step states;
3. reject already posted, zero/negative, invalid, or cross-step actual rows;
4. validate material, plan/unplanned classification, UOM compatibility, source site, lot, equipment, and allocation;
5. for `exact`, require and validate the exact source position;
6. for `estimate`, calculate deterministic FIFO lot allocations at the common source site;
7. report shortages and stocktake freezes without mutating inventory;
8. return an exact allocation list and deterministic preview hash.

Post must re-lock the batch, step, selected material-actual rows, lots, allocations, and inventory positions in deterministic order, compare both row versions and preview hash, and then recheck every actual's issue claim and legacy ambiguity under those locks. It rejects any existing claim, stale allocation, or `要確認` row rather than silently consuming again or selecting another source.

One successful event creates an open `production_issue` header, reserves that movement ID and server posting instant into every selected actual while the rows are locked, inserts one or more lines/`CONSUME` lot edges, decreases exact `inv_inventory` positions and lot totals, applies allocation consumption through the existing equipment/allocation boundary, and finally posts the header. The movement status boundary verifies that every `batch_material_actual_id` line points to an actual claimed by that same movement. The transaction updates depleted lot status, records audit/idempotency metadata, and returns current batch/step versions plus consumed allocations. Any failure rolls back the header, claims, lines, and quantities together.

The versioned backflush completion path must use the same open-header/actual-claim/post sequence. Its step lock and existing per-step idempotency remain, but the durable actual claim becomes the cross-path protection against duplicate issue posting.

Estimated FIFO order is the existing authoritative lot policy (expiry/effective chronology and stable ID tie-break). The UI may suggest candidates but never chooses authoritative availability through client arithmetic.

### 14.6 Backflush and Step-Completion Gate

For a backflush step:

- actual rows are saved first and shown as `工程完了時に在庫反映`;
- `工程完了` previews completion consequences and posts consumption plus step completion atomically;
- retry reuses the existing step-linked movement and does not consume twice;
- an active stocktake freeze or shortage blocks the whole completion transaction.

The target backflush release/completion request must also compare the current batch and step row versions before posting and populate the durable actual issue claims. This is a versioned enhancement to the existing command, not a second backflush implementation.

Completion evaluates each required plan and the current effective state, not merely whether historical actual rows exist:

| Actual/link state | Satisfies completion | Rule |
|---|---:|---|
| positive `未反映` | no | post or remove/correct the draft before completion |
| effective `在庫反映済` | yes | counts once toward the linked plan |
| historical `取消済` | no by itself | ignored for fulfillment; a replacement posted actual or explicit no-use outcome is required |
| `要確認` | no | blocks posting and completion until admin repair |
| `使用なし` | yes | `actual_qty = 0`, linked plan, durable no-use classification, and reason are required |

For `exact`/`estimate` steps, any positive unposted actual or unresolved legacy link blocks completion. A reversed historical row does not permanently block the step when the same plan has a valid replacement/no-use outcome. Already claimed usage is never posted again during completion.

The existing versioned `batch_step_save_execution` command is the authoritative non-backflush transition to `completed` and must call this completion assertion while the batch, step, plans, and actuals are locked. Application roles may not update `mes.batch_step.status` directly. The backflush completion command applies the same assertion inside its inventory-posting transaction. A transition to `skipped` or `cancelled` requires the existing lifecycle authorization/reason and rejects unresolved `要確認` linkage or positive unposted drafts; effective posted/reversed history is preserved rather than rewritten.

When a step becomes `completed`, `skipped`, or `cancelled`, its linked material plans remain immutable history but stop contributing future remaining demand on the next projection read. Completion and the step-status update commit atomically; backflush posts its issue before the same completion commit. A completed-step correction changes effective on-hand/actual history but does not reopen the plan as future demand.

### 14.7 Batch-Step UI/UX

In the expanded `実績材料` section, each row shows:

- consumption mode badge;
- material, plan/unplanned state, actual quantity/UOM, and consumed time;
- exact source site/lot/equipment/allocation or `FIFO自動割当`;
- posting/outcome badge: `使用なし`, `未反映`, `在庫反映済`, `取消済`, or `要確認`;
- movement reference after posting.

Workflow:

1. The operator edits and saves actual rows.
2. For exact usage, `在庫から選択` captures the precise position. For estimate usage, the source site is shown and the lot remains `確定時にFIFO`.
3. The operator selects one or more eligible unposted rows and chooses `使用内容を確認`.
4. A mandatory inline preview shows allocations, before/after availability, shortages, planned versus actual difference, and unplanned reasons.
5. `使用確定` posts the event. The button is disabled while posting and the request key is retained for unchanged retries.
6. Success locks posted identity fields, displays the movement link, refreshes material-source candidates, and updates actual/estimated inventory.

Do not label the ordinary save button as consumption. Use `実績を保存` for the draft action and `使用確定` for inventory posting. When a stocktake freeze applies, keep draft save enabled, disable preview/post and backflush completion, and show the active stocktake link. An unsaved-navigation guard applies to edited actual rows and a valid preview is invalidated by any edit.

For an authorized user, an uncompleted exact/estimate issue offers `使用取消・再入力`; a completed-step or backflush issue offers `使用内容を訂正`. `取消済` shows its inverse and replacement/no-use link. `要確認` shows no posting/completion action and instead links to an admin repair view. The UI never presents standalone reversal for a completed or backflush issue.

On mobile, actual rows are cards with quantity/UOM and status together; preview is full screen; the final action stays visible without covering shortages or validation. Status is always text plus icon, never color only.

### 14.8 Corrections and Reversal

- Unposted actual rows may be edited or deleted under existing row-version and allocation validation.
- Posted actual identity/quantity is never edited or deleted.
- Every reversal/correction operates on one complete issue event, not arbitrary client-computed movement lines. The UI should therefore let operators post a small coherent selection when separate correction units are desirable.
- `batch_step_material_consumption_reverse` is allowed only for an `exact`/`estimate` issue while the batch is live and the step is not completed. It requires authorized production permission, a reason, current batch/step versions, a fresh preview hash, a stable request key, and no downstream/position/capacity/allocation blocker.
- Pre-completion reversal locks the original movement and all claimed actuals, creates/posts the exact inverse, sets each original actual's reversal movement/time once, then marks the original void. The step remains in its existing non-completed state. The operator must add/post replacement actuals or record a planned no-use outcome before completion.
- Standalone reversal is prohibited for a completed step and for a backflush issue because it would invalidate the completed-step material invariant.
- A completed-step or backflush correction uses `batch_step_material_consumption_correction_preview/post`. The correction document contains the complete replacement actual set or explicit planned no-use outcomes, reason, expected batch/step versions, preview hash, and stable request key. Correction authority is internal to this tenant-admin command and is not accepted from a client `correction_mode` flag.
- Correction post atomically locks and revalidates the batch, completed step, and original issue; rejects an issue with any effective reversal or existing correction row; derives plan-linked replacement material/UOM from the plan and validates the lot against it; posts the exact inverse and records reversal claims; inserts immutable replacement/no-use actual rows with `inventory_correction_of_movement_id` pointing to the original issue; posts one replacement issue when quantities are positive; and increments the step version while preserving `completed` status.
- If replacement posting or no-use validation fails, the original remains effective because the entire correction transaction rolls back. Existing downstream, traceability, capacity, allocation, stocktake-freeze, and availability blockers remain authoritative.
- The old actuals, issue, inverse, replacement/no-use rows, and replacement issue remain linked and visible as one correction chain.

If exact restoration is unsafe, reversal is blocked and the UI explains the blocker; users must not work around it by rewriting the original actual.

### 14.9 Planning and Batch-Mutation Consequences

- Only an effective posted issue matching the actual's durable issue claim and lacking an effective claimed reversal reduces remaining committed demand; saved actuals do not.
- A claimed posted actual linked to a plan reduces that plan once even when FIFO creates multiple movement lines. Unplanned posted use changes on-hand but not another plan's remaining demand and requires a reason.
- While a step is still eligible for execution, remaining demand is planned quantity minus effective claimed consumption. Once its step is completed/skipped/cancelled, that plan contributes no future demand even when actual usage was below plan or explicitly `使用なし`; the plan row remains for audit.
- `要確認` legacy linkage marks the affected projection incomplete and does not guess a plan reduction. Admin repair/backfill resolves it before posting or completion.
- Deleting or modifying an unposted batch/plan immediately changes the next derived projection through existing row-version rules.
- A batch with posted or subsequently reversed consumption cannot cascade-delete its actuals or movements. Archive/delete handling preserves the issue/reversal chain; demand changes according to the remaining plan state, while physical consumption remains historical fact.
- Pre-completion reversal removes the issue's effective consumption exactly once. Completed/backflush correction atomically replaces the original effect with the replacement/no-use outcome; both refresh physical and estimated inventory in the same transaction.
- Inventory movement history links `batch -> step -> actual -> plan` and the batch step links back to movement/lot history.

## 15. Projection Consequences of Receipt, Stocktake, and Consumption

Before receipt, confirmed open quantity contributes future incoming supply. After receipt:

- physical on-hand increases by the received base-equivalent quantity;
- confirmed open incoming decreases by the same received base-equivalent quantity;
- the remaining open quantity continues to count as incoming;
- the timeline replaces part of future incoming with current physical stock;
- fully received orders contribute no open incoming quantity.

This movement between components may leave the projected ending balance unchanged while improving current on-hand and timing. The UI should explain this rather than implying that receipt adds both real stock and incoming supply.

After a posted stocktake, the adjustment changes on-hand at the posting instant and therefore shifts all later projected balances by the difference. It does not create or close purchase supply and does not rewrite past demand.

After posted material consumption, on-hand decreases immediately. Linked committed demand remaining decreases exactly once by the effective posted amount, so the projection must not subtract both a fulfilled demand event and the same actual indefinitely. Unplanned usage reduces on-hand without reducing another plan. Draft actuals have no projection effect.

## 16. Partial and Multi-Destination Receipt Policy

### 16.1 Partial Receipt

- A quantity below open quantity creates a partial receipt.
- Order status becomes or remains `partially_received`.
- The remaining open quantity stays eligible for later receipt.
- Each receipt event has its own movement timestamp and movement ID.

### 16.2 Repeated Partial Receipt

Each later attempt reloads authoritative open quantity and row versions. Previously received quantity is display-only and cannot be edited through the new receipt.

### 16.3 Multiple Destinations

- Select exactly one destination per receipt submission.
- Show only open lines for that destination.
- After success, offer `次の入荷先を処理` when another destination still has open lines.
- Do not silently combine multiple destinations into one inventory movement.

### 16.4 Cancelled Remainder

A cancelled remainder cannot be received. A partially received order with cancelled remainder is terminal and shows receipt history plus closure information.

## 17. Concurrency, Retry, and Failure Recovery

### 17.1 Row-Version Conflict

If the order or any selected line changed:

- do not post partial client-side results;
- keep the dialog open;
- explain that order quantities changed;
- reload order detail and open quantities;
- require the user to review the refreshed receipt before retrying.

### 17.2 Duplicate Click and Timeout

- Disable `受入確定` while the request is active.
- Keep one request key for an unchanged receipt payload across retry.
- Rotate the key only after success, reset, or payload change.
- If the network times out, re-query the order/movement result before encouraging another attempt.
- Server idempotency must return the original success result for an identical replay.

### 17.3 Validation Failure

Display field-level guidance where possible:

- quantity exceeds open quantity;
- destination no longer valid;
- incompatible existing lot;
- invalid/offset-free timestamp;
- missing required lot attribute;
- permission denied.

Do not clear the user's receipt quantities for a recoverable validation error.

### 17.4 Server Failure

Because the receipt command is transactional, the UI must assume either authoritative success or no posted receipt. Never fabricate an updated inventory state from the submitted form.

## 18. Post-Success UX

After receipt success:

- close the receipt dialog;
- show order number, received line count, movement reference, and resulting order status;
- refresh the order detail and order list;
- invalidate affected physical inventory material/site rows;
- invalidate affected estimating-inventory summary/timeline rows;
- update tab badges;
- offer actions:
  - `実在庫を確認`;
  - `移動履歴を表示`;
  - `残りを受入` when open quantity remains.

Do not automatically move the user away from the orders tab unless they choose a follow-up action.

## 19. Responsive UX

### 19.1 Desktop

- Persistent horizontal tabs.
- Tables for inventory, projection, and orders.
- The large receipt dialog may use two columns: context/lines and receipt details/review.
- Keep material and primary action columns visible where practical.

### 19.2 Mobile

- Scrollable or segmented tab control with full text labels.
- Cards instead of horizontally compressed tables.
- `入荷登録` remains visible as the primary action on eligible order cards.
- Receipt lines stack vertically with quantity and UOM together.
- Final confirmation button remains reachable without obscuring validation messages.

### 19.3 Accessibility

- Status and severity always include text.
- All fields have visible labels.
- Dialog focus is trapped and returns to the initiating order action on close.
- Errors use `role="alert"` or equivalent live announcements.
- Loading states preserve context and do not move focus unexpectedly.
- Disabled actions include a discoverable reason where the reason is not obvious.

## 20. Loading, Empty, and Error States

Each tab owns its state independently.

### `実在庫`

- Empty: no positive stock matches filters; keep `新規在庫` visible.
- Error: explain that physical inventory could not be loaded and offer retry.

### `見込在庫`

- Empty: no projection rows match filters.
- Projection incomplete: keep rows visible, show repair count, disable unsafe suggestions.
- Error: preserve filter context and offer retry.

### `発注・入荷`

- Empty operational queue: `入荷待ちの発注はありません` with access to all orders.
- No permission: show order data but omit lifecycle/receipt mutation actions according to current policy.
- Error: do not affect the other tabs.

### `棚卸し`

- Empty history: explain the included site-held boundary and keep `棚卸し開始` available to an admin.
- Counting empty: if the snapshot has no expected stock, show `見つからない在庫を追加` and allow a reviewed zero-line submission.
- Active freeze load error: fail closed for inventory-effective UI actions until the server confirms whether the site is frozen.
- Detail error: keep the stocktake number/site visible and offer retry; never infer that the freeze is released.

## 21. Data and API Composition

The workspace shell and receipt flow require no new table. Stocktake adds exactly the three durable tables in section 13. Material consumption reuses actuals and the inventory ledger.

Concrete persistence impact:

| Change type | Objects | Decision |
|---|---|---|
| Add tables | `public.inv_stocktake`, `public.inv_stocktake_line`, `public.inv_stocktake_count_entry` | required for durable snapshot, review state, and immutable count rounds |
| Modify existing table schema | `mes.batch_material_actual` | add durable issue/reversal claims, correction-of reference, timestamps, and explicit `used`/`no_use` outcome fields; reuse existing batch/step row versions |
| Modify existing data behavior | `mes.batch_material_actual` migration, guard, and save checks | backfill only exact quantity/identity legacy claims; clear invalid older claim pointers without changing ledger facts; report unresolved links; claimed/reversed actuals remain immutable |
| Modify movement metadata contract | `public.inv_movements`, `public.inv_movement_lines`, `public.lot_edge` writes | add validated stocktake and material-actual trace keys without adding a new consumption table |
| Add stocktake lock/guard helpers | `_inventory_stocktake_lock_sites_shared`, `_inventory_stocktake_lock_site_exclusive`, `_inventory_assert_no_active_stocktake` | serialize start/post/cancel against every site-held writer and provide early command errors |
| Add database freeze enforcement | movement-line/header and `inv_inventory` freeze triggers plus affected-lot reconciliation | reject frozen-site ledger/projection changes even when a command omits its early helper; detect lot drift at start/post without blocking valid equipment-only movement; permit only validated internal stocktake posting |
| Add stocktake snapshot helper | `_inventory_stocktake_site_snapshot` | return complete site-held ledger/projection hashes plus current affected-lot consistency, exclude equipment positions from the count, detect net-zero/direct-write bypass activity, and avoid `movement_at` as a watermark |
| Version existing RPCs | receipt preview/post, `batch_step_save_material_actuals`, `batch_step_save_execution`, and backflush release/completion | add split-lot cumulative validation, durable outcome writes, completion gates, stocktake freeze checks, and batch/step version checks |
| Add RPCs | stocktake read/commands and exact/estimate consumption preview/post/pre-completion reverse plus completed/backflush correction preview/post | authoritative new workflow boundaries described in sections 13 and 14 |

The three approved `mes.proc_*` procurement tables remain unchanged in count and naming. No composite tenant-safe relational redesign is included.

| UI need | Existing contract |
|---|---|
| Physical stock list/details | existing lot/movement-based Raw Material Inventory queries |
| Projection summary | `raw_material_supply_projection_get` |
| Projection timeline | `raw_material_supply_timeline_get` |
| Policy save | existing replenishment-policy command |
| PO list/detail | `purchase_order_list_get`, `purchase_order_detail_get` |
| PO save/transition | existing purchase-order save/transition commands |
| Receipt validation/review | `purchase_order_receipt_preview` |
| Receipt mutation | `purchase_order_receipt_post` |
| Stocktake list/detail | new stocktake read models |
| Stocktake count/post | new versioned stocktake commands |
| Material actual draft | `batch_step_save_material_actuals` |
| Backflush posting | existing backflush release/completion command |
| Exact/estimated consumption | new preview/post/pre-completion reverse commands plus completed/backflush correction preview/post |

The UI may introduce shared client-side types and context events, but it must not duplicate server quantity/status formulas.

## 22. Quantity, UOM, Money, and Time Policy

- Preserve quantity values as server strings at API boundaries.
- Display no more than the supported quantity precision and always include UOM.
- The receipt quantity is entered in the purchase-order line's purchase UOM.
- Base-UOM consequences use the immutable PO-line conversion snapshot validated by the server.
- Do not recompute authoritative conversion through binary floating point in the UI.
- JPY unit prices remain integer/truncated according to the durable money policy; receiving itself does not edit price.
- Receipt timestamp is a full operational timestamp.
- Interpret user input as JST and send an explicit offset-bearing instant.
- Scheduled delivery remains a date-only value and must not be parsed as a browser-local instant.
- Stocktake and consumption quantities use the position/lot UOM, preserve strings at API boundaries, and permit explicit stocktake zero; neither permits a negative entered quantity.
- `snapshot_at`, count audit, consumption time, approval, posting, and cancellation are instants stored as `timestamptz` and displayed in JST.
- A lot expiry date remains date-only when the material model defines it as a date; do not convert it through a browser-local timestamp.

## 23. Audit and Traceability

From an order receipt, users should be able to trace:

```text
Purchase order
  -> purchase-order line
    -> receipt movement line
      -> movement header
        -> lot
          -> current physical inventory and movement history
```

From a physical inventory movement, users should be able to navigate back to the PO and supplier context when the movement is PO-linked.

The UI must not allow editing posted receipt quantity in place. Corrections use the existing audited reversal/compensation model; dedicated reversal UX remains deferred.

Stocktake traceability:

```text
Stocktake header
  -> captured position
    -> immutable count round(s)
      -> accepted difference and reason
        -> increase/decrease adjustment movement line
          -> lot and current physical inventory
```

Consumption traceability:

```text
Batch -> step -> material plan (optional)
  -> material actual
    -> claimed production_issue movement
      -> movement line(s)
        -> source lot/site/equipment/allocation
    -> claimed inverse movement when reversed/corrected
      -> replacement actual/no-use outcome and replacement issue when applicable
```

The inventory movement screen labels and links PO receipt, stocktake difference, exact/estimated issue, and backflush sources distinctly.

## 24. Performance and Refresh Policy

- Lazy-load inactive tabs.
- Keep existing server pagination for projection and order lists.
- Do not load all lot history merely to show summary badges.
- Use targeted invalidation after successful commands:
  - receipt: order, affected inventory rows, affected projection rows;
  - draft/transition: order and affected projection incoming state;
  - inventory move/dispose: affected inventory and projection on-hand state;
  - stocktake count save: active stocktake progress only;
  - stocktake post: stocktake, affected inventory/projection, movement history, and batch source pickers;
  - material consumption/reversal/correction: batch step, affected inventory/projection, movement history, and stocktake eligibility.
- Do not rely on long-lived optimistic quantities for inventory or open PO amounts.
- Load stocktake lines by stable server pages, retain local unsaved row text, and save per row/batch rather than requiring one very large form payload.

## 25. Rollout and Degradation Plan

### Phase 1 — Parent Workspace and Existing Capabilities

- Add the parent shell.
- Embed existing pages with minimal behavior change.
- Preserve old routes as redirects/aliases.
- Keep existing receipt dialog behavior available.

### Phase 2 — Guided PO-Linked Receipt

- Promote `入荷登録` in the orders tab.
- Add order context, clearer destination handling, preview/review, lot metadata where already supported, and cross-tab success actions.

### Phase 3 — Stocktake Foundation

- Deploy the three stocktake tables, server-blind read models, snapshot-hash helper, shared/exclusive site-lock helpers, and commands.
- Deploy database movement-boundary freeze triggers and prove every inventory-effective command also calls the early guard before exposing `棚卸し開始`.
- Prove the controlled internal stocktake-post bypass cannot be requested by an application caller.
- Add the fourth tab, blind count/review/post UX, banners, and linked movement history.

### Phase 4 — Material Consumption Completion

- Add material-actual outcome fields and issue/reversal claim columns plus conservative legacy backfill/report before enabling new posting or completion actions.
- Add exact/estimated preview/post, pre-completion reversal, and completed/backflush correction boundaries.
- Add batch/step row-version contracts, completion-state rules, and posting/correction badges/actions to batch execution.
- Preserve existing backflush behavior, then align shared preview/freeze/linkage behavior.

### Phase 5 — Cross-Tab Context and Traceability

- Shared material/site context.
- Links between projection events, orders, movements, and inventory details.
- Targeted post-command highlights.

### Degradation Rules

- If projection is unavailable, `実在庫` and `発注・入荷` remain usable.
- If order APIs are unavailable, `実在庫` and projection reading remain usable; receipt actions are unavailable.
- If physical inventory list loading fails, do not infer physical stock from estimated inventory.
- If stocktake detail/read models fail, inventory-effective commands for a possibly frozen site fail closed; read-only inventory remains available.
- If stocktake mutation APIs fail, do not release a freeze client-side. Only a successful post/cancel response changes the active state.
- If non-backflush consumption APIs are unavailable, actual drafts remain saveable but `使用確定` is unavailable; do not fall back to direct inventory updates.
- Old routes remain available until tab routes are proven in stage and production.
- The parent-shell/receipt phases can roll back without database rollback. Once stocktake is enabled, its tables and server freeze guard remain backward-compatible even if the tab UI is rolled back; administrators need an operational path to finish or cancel every active count.

## 26. Acceptance Scenarios

### 26.1 Full Receipt

Given a confirmed one-line order with open quantity 10 kg, when an authorized receiver posts 10 kg, then:

- one posted PO-linked purchase movement exists;
- physical inventory increases by 10 kg;
- open quantity becomes zero;
- order becomes `received`;
- the receipt action disappears;
- inventory and projection views refresh.

### 26.2 Partial Receipt

Given open quantity 10 kg, when 4 kg is received, then:

- physical inventory increases by 4 kg;
- open quantity becomes 6 kg;
- order becomes `partially_received`;
- `入荷登録` remains available for the remaining 6 kg.

### 26.3 Repeated Partial Receipt

After the prior 4 kg receipt, a later 6 kg receipt uses refreshed row versions and completes the order without editing the first movement.

### 26.4 Multiple Destinations

An order with open lines for sites A and B requires separate receipt submissions. Receiving site A must not change site B inventory or close site B lines.

### 26.5 Over-Receipt

If another user reduces the open quantity before confirmation, the stale receipt is rejected, the order reloads, and no inventory is added from the rejected attempt.

### 26.6 Duplicate Submission

Two identical submissions with the same request key create one receipt movement and return the same authoritative result.

### 26.7 Permission Denied

A normal tenant member may view open orders but cannot post receipt. Direct RPC attempts remain rejected by the server.

### 26.8 Projection Integrity

After receipt, received quantity moves from confirmed open incoming to on-hand without double counting. Remaining confirmed open quantity continues to appear as incoming.

### 26.9 Route Compatibility

Existing Material Planning and Purchase Orders bookmarks open the correct workspace tab and preserve supported material/site/order context.

### 26.10 Partial API Failure

Failure of one tab's API shows a local error without preventing the other tabs from loading or operating.

### 26.11 Blind Count with Zero and Unexpected Stock

Given a snapshot with expected lot A and no position for material B, the counter read RPC and network response contain no expected/variance fields, direct table access is unavailable, the counter records A as zero, adds a positive unexpected lot B with required attributes, and submits only after both lines are complete.

### 26.12 Recount and Difference Posting

Given a non-zero difference, the latest count is visible as a candidate but final fields remain null, the reviewer requests recount, a new immutable latest round is saved, and acceptance copies that exact entry into final fields. Posting creates the correct directional adjustment line(s), updates lot/inventory exactly once, and preserves every round.

### 26.13 Mixed Positive and Negative Stocktake

Given one positive and one negative difference, final posting creates one increase movement and one decrease movement under the same stocktake. An identical retry returns the same result and never creates duplicate movements.

### 26.14 Stocktake Freeze

When a movement gets the shared site lock first, stocktake start waits and includes its committed result. When start gets the exclusive lock first, later movements wait and then reject against the active freeze. While site A is counting/review, receipt, manual adjustment, move, batch issue/backflush, output receipt, reversal, and reconciliation that would change a counted site-held position are rejected at both command and database boundaries. The stocktake's validated internal `posting` adjustments alone are allowed. Draft actual/order saves and inventory operations entirely outside site A remain available.

### 26.15 Stocktake Cancellation

Cancelling an active stocktake requires admin permission and a reason, preserves the snapshot/count history, posts no movement, and releases the site freeze atomically.

### 26.16 Material Actual Draft

Saving a positive exact/estimate actual displays `未反映` and does not change lot, inventory, movement history, or posted-consumption demand. Navigating away with unsaved edits warns the user.

### 26.17 Exact and Estimated Consumption

Exact use consumes only the reviewed lot/position. Estimated use previews deterministic FIFO allocation. Posting locks the selected actual rows, reserves one durable issue claim, and rejects a stale hash, existing claim, legacy ambiguity, or changed availability instead of consuming twice or silently selecting another source.

### 26.18 Backflush Completion

A backflush step reserves durable claims for its actuals, posts one idempotent issue movement, and completes the step atomically. Shortage, active stocktake, existing claim, or invalid actual data leaves claims, inventory, and step status unchanged.

### 26.19 Mixed Mode and Completion Gate

New recipe release rejects one step containing both exact and backflush plans. A step cannot complete while a positive actual is `未反映`, any linkage is `要確認`, or a plan lacks effective posted use or a reasoned no-use outcome. A `取消済` row does not satisfy the plan by itself. A reasoned no-use row persists `consumption_outcome = 'no_use'`, a typed plan link, and a nonblank reason. `batch_step_save_execution` and backflush completion enforce the same locked rule; direct status update is unavailable. Successful completion removes that step's remaining future demand in the same commit.

### 26.20 Consumption Correction

A claimed actual cannot be edited or deleted. Before completion, authorized exact/estimate reversal restores the original positions once and requires replacement/no-use before completion. For completed or backflush steps, standalone reversal is rejected; atomic correction either reverses and posts the full replacement or rolls back without changing the original. Completed-step correction does not reactivate future demand. All claims and links remain auditable.

### 26.21 Batch Mutation Integrity

Posting requires current batch and step row versions. Deleting or modifying an unposted batch/plan refreshes projection demand, while a batch with posted usage preserves its actuals/movements and never restores inventory implicitly.

### 26.22 Snapshot Drift and Audit Stability

Stocktake start stores canonical site-held movement-side/projection hashes plus immutable material/lot/UOM identity snapshots. A site-held movement-side change, direct projection drift, or net-zero out-and-back activity before posting changes a hash and rejects posting. Full affected-lot consistency is revalidated at post, so legitimate equipment-only movement can continue without allowing direct lot drift. Later master/lot descriptive edits do not rewrite the historical count display.

### 26.23 Concurrent Actual Posting Claim

Two different requests attempt to post the same material actual. Both serialize on the actual/step locks; exactly one reserves `inventory_issue_movement_id`, while the second observes the claim and posts no movement or quantity change.

## 27. Validation Matrix for Implementation

Implementation must include:

- focused component tests for tab/context behavior and receipt eligibility;
- route redirect/deep-link tests;
- receipt-form validation tests;
- server contract tests for full, partial, repeated, multi-destination, stale, over-receipt, idempotent replay, and permission scenarios;
- stocktake contract tests for snapshot completeness/hashes, immutable position snapshots, server-omitted blind fields, direct-access rejection, explicit zero, unexpected/new lot, typed attribute columns/UOM/ranges/regex/allowed values/reference domains plus post-time revalidation, latest/accepted transitions, immutable recount rounds, reason validation, mixed-direction posting, cancellation, version conflict, stale preview, idempotent replay, and permissions;
- movement-freeze race tests for both lock acquisition orders plus coverage over every inventory-effective command, movement/projection trigger bypass attempts, direct-lot consistency drift, internal posting allowance, receipt, manual adjustment/move/dispose, issue/backflush/output, equipment transfer, reversal, reconciliation, and site deactivation;
- material-consumption contract tests for conservative exact-quantity/identity legacy claim backfill and invalid-pointer repair, valid/invalid no-use checks, concurrent one-time claim, claimed-row cascade-delete rejection, draft no-effect, batch-then-step locked terminal-state evaluation, exact position, estimated FIFO, shortage, stale allocation, duplicate actual rejection, step/batch row versions, unplanned reason, backflush claims/idempotency, all completion states through both authoritative commands, direct step-status mutation rejection, pre-completion reversal, completed/backflush atomic correction, rollback-on-correction-failure, and permissions;
- projection reconciliation assertions before/after receipt, stocktake, consumption, and reversal;
- keyboard/focus and mobile layout review;
- unsaved-navigation, mandatory-preview, disabled-reason, fail-closed freeze, and independent-tab failure tests;
- locale review for Japanese and English labels;
- lint, type-check, stage build, and scoped diff checks.

## 28. Resolved Product Decisions

- One parent workspace is approved.
- The workspace uses four tabs: `実在庫`, `見込在庫`, `発注・入荷`, and `棚卸し`.
- Material consumption remains in batch-step execution and is linked from inventory history; it is not a fifth workspace tab.
- The receipt entry action is `入荷登録`.
- The final posting action is `受入確定`.
- Partial receipts are supported.
- PO information prefills the receipt; users do not re-enter immutable order identity data.
- Actual quantity and receipt time remain reviewable because delivery may differ from the plan.
- Receipt creates inventory automatically only through the PO-linked authoritative command.
- Multi-line receipt starts with explicit selection, supports per-line split lots, and always requires preview; the editor uses a large desktop/full-screen mobile dialog.
- Stocktake adds exactly three `public.inv_*` tables, covers one full inventory-counting site's site-held raw-material stock, and excludes equipment-held stock in the first release.
- Starting stocktake captures canonical site-held movement-side/projection hashes and immutable position snapshots under the exclusive site lock; affected-lot totals are reconciled at start/post without blocking valid equipment-only movement. Counters receive a server-redacted blind read.
- Shared movement locks plus database movement-boundary guards freeze every inventory-effective operation touching counted site-held positions until post/cancel; only the internal validated stocktake adjustment bypass is allowed.
- Count rounds are immutable; latest and accepted/final quantities are distinct. Reviewed differences post as zero-to-two linked adjustment movements, and quantity is never directly overwritten from the UI.
- `batch_step_save_material_actuals` remains a non-inventory draft boundary. Current backflush posting remains valid; exact/estimate gain an explicit preview/`使用確定` boundary.
- Batch and step row versions plus locked material-actual issue claims are mandatory for consumption posting. Claimed actuals remain immutable after reversal.
- `使用なし` is an explicit typed-plan outcome with a mandatory reason, not an inferred zero or metadata convention. Normal and backflush completion commands enforce the same locked state matrix, and direct step-status updates remain unavailable.
- Pre-completion exact/estimate reversal requires replacement/no-use before completion. Completed and backflush issues use atomic full-event correction; standalone reversal is prohibited.
- Draft actuals do not change on-hand or reduce projected demand; only effective posted consumption does so exactly once.

## 29. Relationship to Existing Specifications

- `specs/raw-material-inventory-page.md` remains authoritative for the internal behavior of the `実在庫` tab. Its statement that generic receipt posting is not performed from the physical-stock list remains valid.
- `specs/estimating-inventory-grand-design.md` remains authoritative for projection formulas, replenishment policy, procurement data, status consequences, and receipt accounting.
- `docs/UI/material-planning.md` remains authoritative for the embedded projection interaction policy.
- `docs/UI/purchase-orders.md` remains authoritative for the embedded PO editor and receipt lifecycle; `docs/UI/raw-material-inventory-workspace.md` defines its unified navigation context.
- `docs/UI/batch_step_execution.md` is authoritative for the delivered `未反映`/`在庫反映済` lifecycle and explicit non-backflush posting UX.
- `docs/db/function/public.batch_step_save_material_actuals.md` confirms that actual save does not post inventory.
- `docs/db/function/public.batch_step_complete_backflush.md` and its release-wrapper document define the delivered backflush posting, freeze, version, and claim behavior.
- `docs/db/function/public.inventory_reconciliation_get.md` remains authoritative for ledger/projection repair and must not be used as a substitute for physical stocktake.
- `docs/db/stored-function-versioning.md` remains binding for every proposed read/command function.
- `docs/domain/quantity-and-money.md` and `docs/domain/date-and-time.md` remain binding.

Where older route/navigation text differs, this grand design and `docs/UI/raw-material-inventory-workspace.md` define the delivered unified-workspace information architecture. Legacy URLs remain compatibility redirects, not separate sources of UI truth.
