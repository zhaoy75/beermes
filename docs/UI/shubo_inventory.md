# Shubo Inventory

## Purpose
- Provide a first `酒母管理` page under `在庫管理`.
- Show current positive `SHUBO` stock and posted starter ledger rows.
- Allow authorized tenant-admin users to add manual/opening stock and dispose full or partial stock through server-side RPCs in the first release.

## Route
- `/shuboInventory`

## Source Data
- Current stock:
  - `public.inventory_lot_balance_search(jsonb)`
  - filter: `material_type_root_code = SHUBO`
- Ledger:
  - `public.shubo_ledger_get(jsonb)`
- Manual add:
  - `public.shubo_receive(jsonb)`
- Dispose:
  - `public.shubo_dispose(jsonb)`
- Write RPCs enforce tenant-admin authority in the first release.

## Page Behavior
- Current stock shows only positive balances.
- Partial disposal is allowed when the disposal quantity is less than the current lot balance.
- Add and dispose dialogs collect a business date and submit it to the RPC as `movement_at`.
- After add or dispose succeeds, refresh both current stock and ledger rows.
- Transfer/split actions are hidden in this slice.
- Excel export generates `酒母受払管理表_YYYYMMDD.xlsx` from the currently loaded and filtered ledger rows.
- The export uses bordered table rows with gray bold header cells.

## Current Stock Columns
- `酒母名`
- `ロット`
- `世代`
- `在庫量`
- `単位`
- `保管先/容器`
- `状態`
- `最終移動日`
- actions

## Ledger Columns
- `年月日`
- `酒母名`
- `ロット`
- `区分`
- `受入元`
- `受入時世代`
- `受入先/容器`
- `受入量 (L)`
- `払出先`
- `払出Batch`
- `払出量 (L)`
- `払出後在庫`
- `備考`

## Excel Export Columns
- `年月日`
- `酒母名`
- `区分`
- `受入元`
- `受入時世代`
- `受入先/容器`
- `受入量 (L)`
- `払出先`
- `払出Batch`
- `払出量 (L)`
- `払出後在庫`
- `備考`

## Validation
- Add requires starter material, receipt date, destination site, generation, quantity, reason, and L UOM.
- Destination site choices are limited to site types whose `inventory_count_flg = true`.
- Dispose requires source lot, disposal date, positive quantity, reason, and quantity not greater than current balance.
- The UI must not update `lot`, `inv_movements`, `inv_movement_lines`, or `inv_inventory` directly.
