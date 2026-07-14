# Purchase Orders

Routes: `/purchase-orders` and `/purchase-orders/:orderId`

The page provides purchase-order list, draft editing, lifecycle actions, and destination-scoped partial receiving.

## List

- Filters: status and supplier.
- Columns/cards: order number, supplier, text status, order date, next delivery date, line count, and total.
- Status is understandable without color.

## Draft Editing

- Header: order number (automatic when blank), supplier, business order date, currency, and note.
- Line: material, destination, ordered quantity, purchase UOM, base conversion factor, scheduled delivery date, unit price, and note.
- Saving sends header and line row versions plus an idempotency request key that remains stable across retry of unchanged form content.
- Destination choices are limited to active inventory-counting sites. Purchase conversion is read-only and derived from the UOM master.
- Fractional JPY input is truncated to integer yen by both client and server.
- A planning draft shows an expedite warning when the policy lead time cannot meet the required pre-shortage delivery date.
- A planning draft with incomplete policy defaults opens with a review warning. Missing purchase-UOM conversion falls back to the material base UOM and factor `1`; missing currency falls back to `JPY`; missing supplier remains blank and must be selected before save.
- Only drafts are editable. Submitted/confirmed/received/cancelled orders are read-only.

## Lifecycle

- Submit: draft to submitted.
- Confirm: submitted to confirmed; only then does open supply enter the conservative estimated inventory.
- Cancel: requires a reason and cancels only the unreceived remainder.
- Receive: available for open confirmed/partially received orders.
- Submit, confirm, cancel, and receive are hidden for non-admin tenant members and require explicit confirmation. Draft maintenance remains available to tenant members.

## Receiving

- The receiver selects one destination site. Only open lines for that destination are shown.
- Quantities default to each selected destination line's open quantity and may be reduced for a partial receipt.
- Each positive quantity is checked against the latest open line quantity and row version.
- The client converts the entered JST local timestamp to an offset-bearing ISO instant before posting.
- Posting creates a purchase movement, durable PO-line links plus immutable conversion metadata, lots/attributes, real inventory, line/header status updates, and audit/idempotency records in one transaction.
- An unchanged failed/timeout submission reuses its request key; editing the payload creates a new key.
- Multi-destination orders require a separate receipt submission per destination.
- The UI does not directly edit received quantities; it displays movement-derived received and open values.

Receipt reversal is implemented as an audited server command and accepts only one complete PO-linked receipt. It rejects mixed/non-PO lines, downstream use, active lot allocations, and insufficient exact balance. A dedicated reversal button is intentionally deferred until the movement-history screen has the required explanation UX.
