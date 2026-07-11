# Equipment Management UI Specification (mst_equipment / mst_equipment_tank)

## Purpose

This page is used to manage physical equipment assets in the system, including tanks and non-tank equipment (pump, filler, etc.).

The page supports:
- creating and editing equipment master data through one atomic command
- activating/decommissioning equipment through explicit lifecycle transitions
- archiving unused drafts without deleting historical records
- managing tank-specific attributes when equipment is a tank
- providing reliable equipment status for batch, transfer, filling, and maintenance operations
- serving as the single source of truth for equipment availability

## Entry Points

- Main navigation: Master Data → Equipment
- Contextual navigation:
  - From Batch Edit (read-only reference)
  - From Maintenance module (jump to equipment detail)

## Users and Permissions


Permissions are enforced by:
- application role control
- RLS on mst_equipment / mst_equipment_tank

## Page Layout

### Header
- Page title:
  - Japanese: 設備管理
  - English: Equipment Management
- Breadcrumb navigation
- Optional global actions:
  - Refresh
  - Language switch (EN / JA)

### Body

Split layout (List + Detail):

```
┌──────────────┬─────────────────────────────┐
│ A Panel      │ B Panel                     │
│ (List)       │ (Detail / Edit)             │
└──────────────┴─────────────────────────────┘
```

### Modal Dialog
- Maintenance Dialog
- Delete Confirmation Dialog

## Field Definitions

### A panel (left side panel)

**Purpose:** browse and select equipment

**Filter fields**
- Equipment Code (partial match)
- Site (dropdown)
- Equipment Kind (Tank / Other)
- Status (Available / Cleaning / Maintenance)

**List columns**
- Equipment Code
- Equipment Type
- Site
- Status (badge)
- Action (Edit / Maintenance)

### B panel

#### Base Equipment Fields (mst_equipment)

| Field | Required | Editable | Notes |
|------|----------|----------|-------|
| Equipment Code | Yes | Create only | Immutable after create |
| Name | Yes | Yes | Multilanguage |
| Equipment Kind | Yes | Yes | Determines tank UI |
| Site | Yes | Yes | mst_sites |
| Status | No | No | Read-only badge |
| Active | Yes | Yes | Compatibility control backed by explicit activate/decommission commands |

#### Tank Profile Section (mst_equipment_tank)

Displayed only when Equipment Kind = Tank

| Field | Required | Notes |
|------|----------|-------|
| Capacity Volume | Yes | Must be > 0 |
| Volume UOM | Yes | Volume domain |
| Max Working Volume | No | ≤ Capacity |
| Pressurized | No | Boolean |
| Jacketed | No | Boolean |
| CIP Supported | No | Boolean |
| Tank Attributes | No | Advanced JSON |
| Calibration Table | No | Table editor backed by JSONB (depth/volume calibration map) |

#### Calibration Table Editor

The calibration table must be entered through a dedicated row-based editor, not a raw JSON textarea as the primary UI.

**Header fields**
- Reference Temperature C (`reference_temperature_c`)
- Thermal Expansion Coefficient per C (`thermal_expansion_coef_per_c`)

**Grid columns**
- Row No
- Depth (mm)
- Volume (L)
- Action
  - Delete row

**Grid actions**
- Add row
- Paste CSV / TSV rows
- Sort by Depth
- Reset to template
- Optional raw JSON preview / advanced editor in collapsed area

**Default row template**
- first row should default to `depth_mm = 0`, `volume_l = 0`
- editor should start with at least 2 rows

**Keyboard behavior**
- Enter on the last row adds a new row
- Tab moves across editable cells
- Paste of two-column spreadsheet data should map to `depth_mm`, `volume_l`

**JSON mapping**
- UI rows are converted to `calibration_table.points`
- header fields are converted to top-level JSON keys
- saved JSON contract must remain compatible with `public.get_volume_by_tank`

## Action

### add button
- Located in A panel
- Opens B panel in Create mode
- Default status: available
- Equipment Kind must be selected before saving

### archive button
- Enabled only when equipment is selected
- Confirmation required
- The UI first calls `equipment_master_archive_preview`.
- Only active-record drafts without stock, reservations, assignments, or movements can be archived.
- No browser workflow physically deletes equipment.
- If equipment cannot be archived or decommissioned because it is referenced by operational records, the UI shows a readable business error rather than a raw database object.

## Business Rules

1. Normalized Equipment Code must be unique per tenant and is immutable after create
2. Tank must have capacity before use
3. Equipment under cleaning or maintenance must not be selectable in operations
4. Operational condition is changed only via `equipment_master_change_condition`
5. Switching Equipment Kind:
   - Non-tank → Tank requires tank profile
   - Tank → Non-tank requires confirmation
6. Tank max working volume must not exceed capacity
7. Calibration table must have at least 2 valid points
8. `depth_mm` values must be numeric, non-negative, unique, and strictly increasing after sort
9. `volume_l` values must be numeric, non-negative, and non-decreasing
10. Invalid calibration rows must block save with row-level error display
11. Capacity mismatch against the last calibration point may show warning but does not have to block save
12. Existing tank capacity/UOM changes must preserve current contents: UOM is immutable after material history, and the working limit cannot be reduced below current canonical-mL contents

## Data Handling

### Tables
- mst_equipment
- mst_equipment_tank

### Save behavior
- One `equipment_master_save` command atomically upserts base + tank profile
- Every submit carries a stable request key; a safe retry returns the stored command result
- Updates carry `expected_row_version`; stale edits are rejected
- Failure in tank validation or persistence rolls back the entire command
- Lifecycle changes run after the master save as a distinct transition command
- Calibration table editor rows must be serialized into `mst_equipment_tank.calibration_table`
- Raw JSON input is optional advanced mode only; normal users should complete calibration entry through the table editor

### Read behavior
- List view joins equipment + tank profile
- Filters apply to base fields
- Existing `calibration_table` JSON must be expanded into header fields + point rows on load

## Lifecycle and Compatibility

- Authoritative asset lifecycle: `draft`, `commissioned`, `active`, `decommissioned`, `retired`.
- Authoritative operational condition: `serviceable`, `cleaning`, `maintenance`, `out_of_service`.
- `is_active` and `equipment_status` remain read compatibility projections during Phase 1A.
- New equipment is created as a visible `draft` and is explicitly activated when the Active control is selected.
- Decommission requires a reason and is blocked by positive stock, active reservations, or active assignments.
- Archive is a record-state change and does not erase state or location history.

## Validation UX

- Row-level validation errors must be shown inline near the affected row
- Page-level validation summary may show calibration issues in aggregated form
- Empty optional rows should be ignored until user enters data
- Save must be blocked if calibration JSON shape would violate `public.get_volume_by_tank` contract

## Integration Note

- `mst_equipment_tank.calibration_table` must continue to follow the JSON contract documented in [`public.get_volume_by_tank`](/Users/zhao/dev/other/beer/docs/db/function/get_volume_by_tank.md)
- This UI change is a presentation/input improvement only; no DB schema change is required for the calibration table itself

## Other

- This page must support multilanguage UI (English / Japanese)
- Equipment name uses name_i18n
- All labels and messages must be localized
- Error toasts must be localized and user-facing. They must not show raw JavaScript object coercions like `[object Object]`.
