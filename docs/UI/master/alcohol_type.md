# Alcohol Type Master / 酒類種別管理

## Purpose
- Maintain alcohol type rows stored in `public.registry_def`.
- This page is a master-data maintenance UI for `kind = 'alcohol_type'`.

## Entry Points
- マスターメンテナンス → 酒類種別管理
- Route: `/alcoholTypeMaster`

## Current Source Behavior
### Layout
- Header shows:
  - title: `alcoholType.title`
  - subtitle: `alcoholType.subtitle`
  - `New` button
  - `Refresh` button
- Filter area has:
  - name filter
  - tax category code filter
- Desktop table columns:
  - name
  - tax category code
  - description
  - created at
  - actions
- Mobile layout shows one card per row with the same core fields and actions.

### Data Source
- Table: `public.registry_def`
- Query:
  - select `def_id, def_key, scope, owner_id, spec, created_at`
  - filter `kind = 'alcohol_type'`
  - order by `created_at desc`
- The page displays the rows returned by Supabase/RLS.
- The current source does not filter by `is_active`.

### Fields
- `spec.name`
  - UI label: `名称` / `Name`
  - required by page validation
  - fallback display value is `def_key`
- `spec.tax_category_code`
  - UI label: `税区分コード` / `Tax category code`
  - optional in the current form
  - no numeric validation in the current page source
- `spec.description`
  - UI label: `説明` / `Description`
  - optional
- `created_at`
  - displayed in the table/card
- `scope`
  - fetched by the page
  - not displayed as a column in the current UI
  - used to decide whether a row can be edited/deleted
- `owner_id`
  - fetched by the page
  - not displayed as a column in the current UI

### Filtering And Sorting
- Name filter matches lowercase text from `spec.name` or `def_key`.
- Tax category code filter matches lowercase text from `spec.tax_category_code`.
- Sorting is handled by `useTableSort`.
- Default sort is `createdAt desc`.

### Create
- Opens a modal.
- Required field:
  - name
- Optional fields:
  - tax category code
  - description
- Insert payload:
  - `kind = 'alcohol_type'`
  - `def_key` generated from the entered name
  - `scope = 'tenant'`
  - `owner_id = current tenant id`
  - `spec = { name, tax_category_code, description }`

### Edit
- Opens the same modal with values from the selected row.
- If `scope = 'system'`, the page requires the current user to be admin according to existing `canEdit()` behavior.
- Tenant rows are editable according to existing page behavior.
- Update payload:
  - `spec`
  - `updated_at = current timestamp`

### Delete
- Opens a delete confirmation modal.
- If `scope = 'system'`, the page requires the current user to be admin according to existing `canEdit()` behavior.
- Delete executes against `registry_def.def_id`.

## New Requirement
### Display Mode Toggle
- Add a checkbox or toggle near the existing filters.
- Default mode is tenant-over-system scope mode.
- The toggle must allow switching between:
  - `テナント優先` / tenant-over-system scope mode
  - `すべて表示` / show-all mode

### Tenant-Over-System Scope Mode
- This is the default mode.
- Before applying the existing name and tax category filters, build the display list as follows:
  - collect current-tenant rows where:
    - `scope = 'tenant'`
    - `owner_id = current tenant id`
    - trimmed `spec.tax_category_code` is not empty
  - hide a `system` row when its trimmed `spec.tax_category_code` matches one of those collected tenant tax category codes
  - keep all tenant rows visible
  - keep system rows visible when no current-tenant row has the same non-empty tax category code
- Tenant rows with empty `spec.tax_category_code` must not hide any system row.
- Matching uses trimmed string equality.

### Show-All Mode
- Show all rows returned by the current `registry_def(kind = 'alcohol_type')` query and RLS.
- In this mode, system and tenant rows with the same tax category code are both visible.

## Non-Goals
- Do not change `registry_def` schema or RLS.
- Do not change `v_alcohol_type_options`.
- Do not delete, mutate, or deactivate system rows when a tenant override exists.
- Do not change tax-report, filling-report, or product-movement category resolution.
- Do not make `spec.tax_category_code` required in this task.

## Validation
- Confirm default mode hides a system row when current tenant has a tenant row with the same non-empty tax category code.
- Confirm default mode keeps system rows when the tenant does not have the same tax category code.
- Confirm tenant rows with empty tax category code do not hide system rows.
- Confirm show-all mode shows both tenant and system rows for the same tax category code.
- Confirm existing name/tax-category filters and table sorting still work in both modes.
