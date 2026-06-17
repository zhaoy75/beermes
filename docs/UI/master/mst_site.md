## Purpose
- Maintain `mst_sites` master data.
- Maintain site tree relationship (`parent_site_id`) for location/site hierarchy.
- Clearly distinguish own company site vs outside company site.

## Entry Points
- マスターメンテナンス → サイト管理

## Users and Permissions
- Tenant User: edit all `mst_sites` records in the tenant.

## Page Layout
### Header
- Title: サイト管理

### Body
- 2-panel layout
- Left panel: site tree + search + add/delete
- Right panel: site detail edit form

### Modal Dialog
- Address input dialog (common dialog; rule from `registry_def.kind = 'address_rule'`)

## Field Definitions
### Site tree panel (left)
- Search filters:
    - `code` (partial match)
    - `site_type_id` (`registry_def.kind = 'site_type'`)
    - `owner_type` (Own company / Outside company)
- Action buttons:
    - Add Folder
    - Add Site
    - Delete
- Tree:
    - Virtual root node: `サイトルート`
    - Node label: `name (code)`
    - Parent-child relation by `parent_site_id`
    - Folder nodes are stored as `node_kind = 'LOCATION'` and shown with a folder icon even when they have no child nodes.
    - Tree node row GUI should match `種別管理` tree rows:
        - compact rounded row with `px-2 py-1 text-sm`
        - selected row uses `bg-blue-50 text-blue-700`
        - normal row uses `text-gray-700 hover:bg-gray-50`
        - drag-over row uses an emerald ring highlight
        - dragged row uses reduced opacity
        - disclosure control uses text arrows `▾` and `▸`
        - child indentation is depth-based, not produced by nested visible margins
    - Sort order in same parent:
    - `sort_order` ascending, then `code` ascending

### Site information edit panel (right)
- Panel title:
    - Add Folder: shown when creating a `LOCATION` folder node.
    - Add Site: shown when creating a `SITE` node.
    - Edit Site: shown when editing a saved node.
- `code` (required, unique per tenant)
- `name` (required)
- `site_type_id` (required if node_kind = "SITE", dropdown from `registry_def.kind = 'site_type'`, not shown if node_kind = "LOCATION")
- `parent_site_id` (not shown, not editable)
- `node_kind` (not shown, not editable)
- `owner_type` (required, default `OWN`)
    - `OWN`: own company
    - `OUTSIDE`: outside company
- `owner_name` (text, outside company name)
- `sort_order` (not shown, not editable)
- `address` (edit by common address dialog)
- `notes`
- Actions:
    - Save
    - Cancel
        - For unsaved temporary nodes, remove the temporary tree row and reset the form.
        - For saved selected rows, reload the selected row and clear unsaved edits/errors.
        - If no row is selected, reset the form.

## Action
### Add Folder
    - Add `LOCATION` child node.
    - The UI labels this action as folder creation. The database/API value remains `node_kind = 'LOCATION'`.
    - If selected node is `LOCATION`, create under selected node.
    - If selected node is `SITE`, do not create under `SITE`.
      - System must resolve the nearest ancestor node where `node_kind = 'LOCATION'`.
      - Use that resolved `LOCATION` node as `parent_site_id`.
      - If no `LOCATION` ancestor exists, create top-level node (`parent_site_id = null`).
    - For create mode defaults:  
       - `node_kind = 'LOCATION'`
       - `site_type_id = '00000000-0000-0000-0000-000000000000'` because the current column is `NOT NULL`; the database trigger must skip site-type registry validation for `LOCATION` rows.
       - `sort_order = 0`

### Add Site
    - Add `SITE` child node.
    - If selected node is `LOCATION`, create under selected node.
    - If selected node is `SITE`, do not create under `SITE`.
      - System must resolve the nearest ancestor node where `node_kind = 'LOCATION'`.
      - Use that resolved `LOCATION` node as `parent_site_id`.
      - If no `LOCATION` ancestor exists, create top-level node (`parent_site_id = null`).
    - If virtual root is selected, create top-level node (`parent_site_id = null`).
    - For create mode defaults:
        - `node_kind = 'SITE'`
        - `owner_type = 'OWN'`
        - `sort_order = 0`

### Delete button
- Delete selected node and descendant nodes as one operation.
- The UI must not directly issue `delete from mst_sites`.
- The UI must first call a delete preview API/RPC and then call an execute API/RPC after user confirmation.
- The operation target is the selected node plus all descendant nodes.
- Result modes:
    - `physical_delete`: no referencing FK/business data exists for any target site; execute physically deletes target `mst_sites` rows.
    - `logical_delete`: only historical/archived data references the target sites; execute sets `mst_sites.active = false` for the target sites and keeps all history.
    - `blocked`: active operational data references one or more target sites; execute is not allowed.
- Blocked delete must show a readable localized business message with blocker counts instead of raw database objects such as `[object Object]`.
- Confirmation text must distinguish physical delete from logical delete. If the result mode is `logical_delete`, Japanese UI wording should use `無効化` or `論理削除`, not only `削除`.

### Drag And Drop Site Tree
- Users can drag site tree nodes to change hierarchy and sibling order.
- Drag-and-drop updates:
    - `parent_site_id`
    - `sort_order`
- Valid drop rules:
    - Dropping under the virtual root sets `parent_site_id = null`.
    - `LOCATION` can contain `LOCATION` and `SITE`.
    - `SITE` cannot contain child nodes.
    - Dropping before/after a node uses the target node's parent.
    - A node cannot be dropped into itself or into one of its descendants.
    - The moved node keeps its descendants.
- Sibling order is persisted by assigning deterministic `sort_order` values under the affected parent.
- The UI must show valid/invalid drop feedback before commit.
- The UI must not mutate the saved tree permanently until the backend reorder call succeeds.
- If reorder fails, the UI must restore the previous tree and show a localized error.
- Reorder request payload:
    - `move_site_id`: moved `mst_sites.id`
    - `drop_mode`: `inside`, `before`, or `after`
    - `target_site_id`: target `mst_sites.id`; nullable only when `drop_mode = 'inside'` means virtual root
- Reorder response should include the affected parent ids and updated sibling rows.
- Backend sort order strategy:
    - Lock the moved row, target row if any, old siblings, and new siblings for the current tenant.
    - Compute the final sibling list from existing order plus the requested move.
    - Persist deterministic `sort_order` values such as `(index + 1) * 10`.
    - Validate again inside the transaction that the move does not create a cycle and does not put children under a `SITE`.

## Business Rules
- `owner_type` must be selected.
- When `owner_type = 'OUTSIDE'`, `owner_name` is required.
- When `owner_type = 'OWN'`, `owner_name` is optional (normally blank).
- Tree structure must be maintained by `parent_site_id` for site hierarchy.
- User cannot create `LOCATION` or `SITE` directly under a node where `node_kind = 'SITE'`.
- For both Add Folder and Add Site, when selected node is `SITE`, UI must auto-resolve the nearest parent `LOCATION` and create under it.
- UI must show ownership clearly so users can identify own-company vs outside-company sites.
- Inactive sites (`mst_sites.active = false`) are logically deleted sites.
- Normal operational selectors should exclude inactive sites unless they are resolving historical data.
- Site Management should allow an authorized tenant user to view inactive sites with an explicit include-inactive control.

## Delete / Archive Reference Rules
- The delete preview and execute logic must inspect the selected site and all descendants.
- Physical delete is allowed only when no FK/business references exist for the target sites.
- Logical delete is allowed when all references are historical/archived and no active blocker exists.
- Active blockers include:
    - `lot` rows where `site_id` is in the target sites and (`status = 'active'` or `qty > 0`).
    - `inv_inventory` rows where `site_id` is in the target sites and `qty > 0`.
    - `inv_movements` rows where `src_site_id` or `dest_site_id` is in the target sites and `status = 'open'`.
    - `mes_batches` rows where `archived_at is null` and the batch is linked by one of:
        - `lot.batch_id = mes_batches.id` and `lot.site_id` is in the target sites
        - `inv_movement_lines.batch_id = mes_batches.id` joined through `inv_movements`, where movement `src_site_id` or `dest_site_id` is in the target sites
        - `inv_movement_lines.lot_id = lot.id` where `lot.batch_id = mes_batches.id` and `lot.site_id` is in the target sites
    - `tax_reports` rows where status is active (`draft`, `stale`, `submitted`, or `approved`) and the report is linked by `tax_report_movement_refs` to target-site transaction data.
- Historical references include:
    - archived batches where `mes_batches.archived_at is not null`
    - posted or voided movements
    - consumed or void lots with zero quantity
    - voided tax reports
- A tax report is linked to target-site transaction data when:
    - `tax_report_movement_refs.tax_report_id = tax_reports.id`
    - and `tax_report_movement_refs.movement_id = inv_movements.id`
    - and either movement header site (`src_site_id` or `dest_site_id`) is in the target sites, or the referenced `movement_line_id` joins to `inv_movement_lines.lot_id -> lot.id` where `lot.site_id` is in the target sites
- Tax batch correction rows must be treated as report-related references:
    - active corrections (`status in ('draft', 'approved')`) block delete through their report/batch linkage
    - historical corrections (`status in ('used', 'void')`) can allow logical delete but must prevent physical delete
- Other FK references, including equipment, recipes, and future site-linked tables, must still be checked before physical delete.
- If any active blocker exists, the preview result must be `blocked`.
- If there are references but no active blocker exists, the preview result must be `logical_delete`.
- If there are no references, the preview result must be `physical_delete`.

## Data Handling
- Main table: `mst_sites`
- Site type master: `registry_def` with `kind = 'site_type'`
- `mst_sites` columns used on this page:
- Existing: `code`, `name`, `site_type_id`, `parent_site_id`, `address`, `contact`, `notes`, `active`
- Added:
- `node_kind text not null default 'SITE'`
- `owner_type text not null default 'OWN'`
- `owner_name text null`
- `sort_order int4 not null default 0`
- Logical delete audit columns:
    - `deactivated_at timestamptz null`
    - `deactivated_by uuid null`
    - `deactivation_reason text null`
- Planned backend functions:
    - `public.site_delete_preview(p_site_id uuid) returns jsonb`
    - `public.site_archive_or_delete(p_site_id uuid, p_reason text default null) returns jsonb`
    - `public.site_tree_reorder(p_doc jsonb) returns jsonb`
- `site_delete_preview` response should include:
    - `action`: `physical_delete`, `logical_delete`, or `blocked`
    - `target_site_ids`
    - `blockers` counts by source table/rule
    - `historical_references` counts by source table/rule
    - localized-message keys or stable reason codes for UI translation
- `site_archive_or_delete` must repeat the same validation inside one transaction before changing data.
- `site_tree_reorder` must validate tenant ownership, lock affected `mst_sites` rows, reject cycles, and update parent/order atomically.
- Backend functions must derive tenant identity from the authenticated session/JWT and must not accept tenant id from client input.
- If any backend function uses `security definer`, it must set a fixed `search_path` and must still enforce tenant ownership explicitly.
- New stored functions in `DB/function/*.sql` must follow `docs/db/stored-function-versioning.md` and include matching `comment on function ... is '{"version":1}'`.

## Other
- This page must support multilanguage (English/Japanese).
- Error toasts must be localized and user-facing. They must not show raw JavaScript object coercions like `[object Object]`.
