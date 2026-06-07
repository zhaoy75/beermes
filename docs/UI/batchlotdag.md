# Batch Lot DAG Modal UI Specification

## Purpose
- Show lot DAG history for one batch in a modal dialog.

## Entry Points
- Batch Edit page -> button: `移動履歴`
- Batch Packing page -> button: `移動履歴`
- 移入出登録 movement table -> batch-code entry
- ビール在庫管理 table -> lot-code entry
- Global keyboard shortcut:
  - `Ctrl+L` on Windows/Linux
  - `Cmd+L` on macOS
- On click, open the Lot DAG modal for the selected/current batch.
- The keyboard shortcut opens the Lot DAG modal without a selected batch; the user enters a batch code in the search section.
- Keep the existing Lot DAG route as a direct-link fallback, but primary UI entry points should use the modal instead of navigation.

## Data Source
- RPC: `public.lot_dag_get_by_batch`
- Parameter: `p_batch_id = current batch id`
- Batch-code search resolves `public.mes_batches.batch_code` to `public.mes_batches.id` before calling the Lot DAG RPC.

## Dialog Layout
- Header:
  - Title:
    - English: `lot movement diagram for the batch`
    - Japanese: `バッチのロット移動図`
  - Subtitle: show lot DAG related to current batch
  - Close button: dismiss the dialog and return to the current page/table state
- Body:
  - Compact search section above the DAG diagram:
    - batch code text input
    - search button
    - keep vertical height minimal; avoid large helper text or oversized padding
    - submitting the search reloads batch summary and DAG data for the exact entered batch code
    - if multiple active batches have the same batch code, show an ambiguity message and do not choose one automatically
  - Error message area
  - Loading state
  - No data message
  - DAG canvas (nodes and edges)

## Rendering Rules
- Node:
  - label: `lot_no` (fallback: `id`)
  - sub label: `qty / localized lot status`
  - meta label: `site_name / localized lot tax status`
  - creation label: localized/JST lot creation movement timestamp
  - source lot highlighted
  - `consumed` and `void` lots use a gray background color
  - lot block corners/edges should be small/sharp, not strongly rounded
- Edge:
  - line between source and target
  - primary label on the line: localized `edge_type` / `qty`
  - secondary label under the line: localized `movement_tax_type`
  - arrow head shows direction from source lot to target lot
- Interaction:
  - `Escape` closes the dialog.
  - on first render, nodes should be auto-arranged to reduce obvious edge crossings
  - user can drag individual DAG nodes to rearrange the diagram
  - edge lines and arrow heads must follow the moved node positions immediately

## Label Rules
- Do not show raw table/status codes to users when a Japanese or English label is available.
- Lot status:
  - source field: `lot.status`
  - known values: `active`, `consumed`, `void`
  - label source: app locale keys, because this is table state and not rule-engine data
- Lot tax status:
  - source field: `lot.lot_tax_type`
  - label source: rule engine `lot_tax_type_labels`
- Edge movement type:
  - source field: `lot_edge.edge_type`
  - label source: rule engine `edge_type_labels`
  - Japanese `MOVE` label: `移入出`
- Edge tax movement/status:
  - source field: RPC `movement_tax_type`
  - primary label source: rule engine `tax_event_labels`
  - fallback label source: rule engine `lot_tax_type_labels`, because the RPC may derive the value from movement `meta.tax_type`
- Lot create date:
  - source field: RPC node `created_movement_at`
  - backend source: `public.lot_effective_created_at(lot.id)`, which follows lot chronology rules and uses the earliest non-void inbound movement timestamp when available
  - display as a timestamp in the application business timezone, JST (`Asia/Tokyo`)

## Error Handling
- If RPC fails, show localized load error message.
