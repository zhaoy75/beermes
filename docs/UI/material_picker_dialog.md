# Shared Material Picker Dialog

## Purpose
- Provide one reusable modal for choosing a material by material-type tree.
- Support lightweight creation of a material type or material when the calling page allows it.
- Keep selection fast and simple for production pages.

## Reuse Targets
- Process step material input rows.
- Process step material output rows.
- Recipe material input/output/action rows.
- Raw-material receipt and site movement pages.
- Inventory pages that need a material or material-type shortcut.

## Data Sources
- Material type tree:
  - `public.type_def`
  - `domain = 'material_type'`
  - visible rows for the current tenant context, including tenant-owned rows and supported system/default rows according to existing type-def rules
- Material list:
  - `mes.mst_material`
  - active rows by default
  - filtered by selected material type subtree
- UOM list for material creation:
  - existing `public.mst_uom`

## Caller Contract
The picker is configured by the page that opens it.

Recommended props:
- `mode`: `material` or `material_type`
- `root_material_type_id` or `root_material_type_code`
- `allowed_material_type_ids`
- `selected_material_type_id`
- `selected_material_id`
- `allow_create_material_type`
- `allow_create_material`
- `require_active_material`
- `title`

Recommended result payload:
```json
{
  "material_type_id": "...",
  "material_type_code": "...",
  "material_type_name": "...",
  "material_id": "...",
  "material_code": "...",
  "material_name": "...",
  "base_uom_id": "...",
  "base_uom_code": "kg"
}
```

When `mode = material_type`, `material_id` fields are omitted.

## Layout
- Header:
  - title from caller
  - keyword search
  - close button
- Body:
  - left: material type tree
  - right: material list under the selected tree node
- Footer:
  - cancel
  - select

## Material Type Tree
- Show a compact expandable tree.
- Selecting a type filters the material list to that type and its descendants.
- Show type code and localized/display name.
- If caller passes `allowed_material_type_ids`, disable or hide unrelated nodes.
- Keep disabled nodes visible only when needed to explain why a planned type cannot be selected.

## Material List
- Columns:
  - material code
  - material name
  - material type
  - base UOM
  - status when inactive rows are shown
- Default filters:
  - active materials only
  - selected material type subtree
- Keyword search matches material code and material name.
- Selecting a material row enables the footer select action.
- Double-click or Enter on a selected row may confirm selection.

## Lightweight Create Material Type
- Only shown when `allow_create_material_type = true`.
- Entry point:
  - small `+ Type` button near the tree header
- Form fields:
  - parent type, default selected tree node
  - type code
  - display name
- Save behavior:
  - create one tenant-owned `public.type_def` row under `domain = 'material_type'`
  - set `scope = tenant` and `owner_id = current tenant`
  - refresh the tree
  - select the newly created type
- Do not expose full type attributes or advanced type-def maintenance here.
- Full material-type maintenance remains on the dedicated material/type master pages.

## Lightweight Create Material
- Only shown when `allow_create_material = true`.
- Entry point:
  - small `+ Material` button above the material list
- Form fields:
  - material type, default selected tree node
  - material code
  - material name
  - base UOM
  - lot managed, default true
  - batch managed, default false
- Save behavior:
  - create one active `mes.mst_material` row
  - store the selected visible material type id on `mes.mst_material.material_type_id`
  - refresh the list
  - select the newly created material
- Keep advanced fields such as specs, attributes, pricing, supplier, and metadata out of this modal.
- Full material master maintenance remains on the dedicated Material Master page.

## Permissions
- Selection follows the caller page permission.
- Creation must be separately permission-checked.
- If the user cannot create material types/materials, hide the create buttons.
- Backend/RLS/RPC rules remain authoritative even if a client enables a button by mistake.

## UX Rules
- The modal should remain small enough for frequent use.
- No nested master-maintenance dialogs.
- Do not mix lot/stock allocation into this picker.
- If a workflow needs stock, open a separate inventory/lot selector after material selection or use a caller-specific stock section.
- After creation, return the user to the same picker context and preselect the created row.
- Show concise validation errors inline.

## Process Step Usage
- Material input:
  - restrict tree to recipe-allowed material types unless the caller explicitly allows broader selection
  - return selected material to the actual input row
  - lot/source inventory selection remains separate
- Material output:
  - allow selecting output material type and material from master data
  - for planned outputs, default the tree and material from the released snapshot
  - destination site/equipment selection remains separate
