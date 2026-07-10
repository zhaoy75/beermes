## Purpose
- Maintain one recipe header and one selected recipe version in the `mes` schema model.
- Edit recipe body content through `mes.mst_recipe_version.recipe_body_json`.
- Load recipe schema from `public.registry_def` through `public.recipe_schema_get`.

## Entry Points
- MES -> Recipe Management -> Recipe List -> open recipe
- Direct route:
  - `/recipeEdit/:recipeId/:versionId`

## Users and Permissions
- While recipe management is hidden:
  - route/menu/action access requires development mode plus tenant-admin or release-gated validation access
  - normal tenant users must not reach the page through navigation or direct URL
  - preview validation calls must follow the same hidden-feature backend authorization
- After recipe management is promoted:
  - the tenant-user permissions below become the target behavior
- Tenant user:
  - can edit recipe header fields
  - can edit recipe version metadata
  - can edit outputs in recipe-body JSON
  - can edit materials in recipe-body JSON
  - can edit process tree nodes and executable steps in recipe-body JSON
  - can edit global quality checks and release criteria in recipe-body JSON
  - can edit document references in recipe-body JSON
  - can version up
- Admin:
  - same as tenant user

## Page Layout
- Top-level section headers should be compact:
  - use narrow vertical padding so the page scans as a dense editor
  - keep section title, display switch, and primary actions on one short header row when viewport width allows
  - show only the section name and header controls; do not show descriptive detail text under the section name
  - use compact action-button padding in section headers
  - keep body/table spacing unchanged unless a section explicitly needs further density tuning

### Section 1: Recipe Header
- Purpose:
  - maintain `mes.mst_recipe`
  - maintain selected `mes.mst_recipe_version`
- Layout:
  - use compact field height and narrow grid gaps to keep the header section short
  - keep the schema summary card dense with reduced padding and smaller vertical spacing
  - do not show editable `Industry Type` or `Schema Code` fields in the header form
  - keep industry type and schema code as internal metadata loaded from recipe/version records
  - provide the same `表示` ON/OFF switch control used by the other section headers
  - when display is OFF, fold the recipe header form and schema summary while keeping the section header visible
  - do not show a subtitle under the section name
- Header actions:
  - `Refresh`
  - `Load Schema`
  - `Save`
  - `Version Up`

### Section 2: Target Metrics
- Purpose:
  - maintain `recipe_body_json.quality.target_metrics`
- Position:
  - render immediately after Recipe Header
  - render before Materials
- UI intent:
  - keep recipe-level targets separate from quality check/release-criteria editing
  - use the same section display switch pattern as the other top-level sections
  - template-provided rows show `コード` and `指標名` as read-only values
  - template-provided rows cannot be deleted
  - manually added rows may edit `コード` and `指標名`
  - manually added rows may be deleted

### Section 3: Materials
- Purpose:
  - maintain `recipe_body_json.materials.required`
  - maintain `recipe_body_json.materials.optional`

### Section 4: Outputs
- Purpose:
  - maintain `recipe_body_json.outputs.primary`
  - maintain `recipe_body_json.outputs.co_products`
  - maintain `recipe_body_json.outputs.waste`

### Section 5: Process Tree / Flow Steps
- Purpose:
  - maintain `recipe_body_json.flow.process_tree` for nested recipes
  - maintain or regenerate `recipe_body_json.flow.steps` as a compatibility flat executable-step view during migration
  - edit process-node material-action metadata stored under `material_requirements[].execution`
- Header:
  - show the section title and primary actions only
  - do not show explanatory subtitle text such as `recipe_body_json.flow.steps`
  - do not show the summary panel containing node/group/executable/compatibility counts and expand/collapse-all buttons
- UI intent:
  - make `工程ステップ` feel like a structured operation editor, not a raw JSON table
  - let users understand hierarchy, execution order, missing details, and validation state without opening every node
  - keep frequent edits available from the row while moving detailed executable-step editing to `RecipeStepEditor`
  - default this section to display OFF when the editor opens

### Section 6: Quality
- Purpose:
  - maintain `recipe_body_json.quality.global_checks`
  - maintain `recipe_body_json.quality.release_criteria`
- Current UI:
  - hidden from Recipe Edit
  - existing JSON data is preserved on save

### Section 7: Documents
- Purpose:
  - maintain `recipe_body_json.documents`
- Current UI:
  - hidden from Recipe Edit
  - existing JSON data is preserved on save

### Section 8: Schema Summary
- Purpose:
  - show schema key, scope, and visible top-level sections

### Section Visibility Control
- Each top-level editor section has a display switch in the section header.
- Supported sections:
  - `Recipe Header`
  - `Target Metrics`
  - `Materials`
  - `Outputs`
  - `Process Tree / Flow Steps`
- Default state:
  - `Recipe Header`: ON
  - `Target Metrics`: ON
  - `Process Tree / Flow Steps`: OFF
  - all other supported sections: ON
- When the switch is turned off:
  - the section stays on the page
  - the section body is folded
  - add/edit controls inside the section are hidden
- When the switch is turned on:
  - the section body expands again
- Sections unsupported by the loaded schema remain unavailable and do not render.

### Dialog / Dedicated Page
- `Global Quality Check Edit`
- `Document Edit`
- dedicated page:
  - `RecipeStepEditor`

## Field Definitions
### Recipe Header Fields
- `Recipe Code`
  - bound to `mes.mst_recipe.recipe_code`
  - required
- `Recipe Name`
  - bound to `mes.mst_recipe.recipe_name`
  - required
- `Recipe Category`
  - bound to `mes.mst_recipe.recipe_category`
- `Industry Type`
  - bound to `mes.mst_recipe.industry_type`
  - internal metadata; not shown as an editable header field
- `Recipe Status`
  - bound to `mes.mst_recipe.status`
  - values:
    - `active`
    - `inactive`

### Recipe Version Fields
- `Version`
  - selected from `mes.mst_recipe_version`
- `Version Label`
  - bound to `mes.mst_recipe_version.version_label`
- `Schema Code`
  - bound to `mes.mst_recipe_version.schema_code`
  - required for schema-driven behavior
  - internal metadata; not shown as an editable header field
- `Version Status`
  - bound to `mes.mst_recipe_version.status`
  - values:
    - `draft`
    - `in_review`
    - `approved`
    - `obsolete`
    - `archived`
- `Effective From`
  - bound to `mes.mst_recipe_version.effective_from`
- `Effective To`
  - bound to `mes.mst_recipe_version.effective_to`
- `Change Summary`
  - bound to `mes.mst_recipe_version.change_summary`

### Materials Grid
- Source:
  - `recipe_body_json.materials.required`
  - `recipe_body_json.materials.optional`
- Lookup source for selection:
  - `mes.mst_material`
  - `public.type_def` domain `material_type`
  - `public.entity_attr_set`
  - `public.attr_set`
  - `public.attr_set_rule`
  - `public.attr_def`
  - `public.mst_uom`
- Main fields per row:
  - material
  - material role
  - quantity
  - UOM code
  - basis
  - notes
  - attr-values summary
- Row density:
  - use compact vertical padding for material rows
  - show material type/class code such as `BASE_MALT` in a compact column immediately left of the material name column
  - keep primary material name/code in a compact material column
  - row actions use icon-only buttons, matching the process-tree row action style
- Material actions:
  - each material row exposes a material-action icon button
  - opening the button shows the material-action modal filtered to that material
  - each action row must select the process step where the action occurs
  - saved action rows are written back to the selected process nodes under `material_requirements[]`
  - the process-tree row does not expose a separate material-action button
- Add/edit behavior:
  - add and edit actions open the dedicated recipe item editor page
  - the detail editor is no longer embedded in `RecipeEdit.vue`

### Material / Output Editor Page
- Detailed material and output editing is handled by:
  - [recipe_material_output_editor.md](/Users/zhao/dev/other/beer/docs/UI/mes/recipe_material_output_editor.md)

### Outputs Grid
- Source:
  - `recipe_body_json.outputs.primary`
  - `recipe_body_json.outputs.co_products`
  - `recipe_body_json.outputs.waste`
- Main fields per row:
  - output code
  - output name
  - output type
  - quantity
  - UOM code
  - basis
  - notes
- Add/edit behavior:
  - add and edit actions open the dedicated recipe item editor page

### Process Tree / Flow Steps Grid
- Source:
  - canonical for `recipe_body_v2`:
    - `recipe_body_json.flow.process_tree`
  - compatibility for `recipe_body_v1` and migration:
    - `recipe_body_json.flow.steps`
- Section header:
  - shows total node count
  - shows executable leaf count
  - shows group count
  - shows validation state from the latest preview, when available
  - provides actions:
    - preview validation
    - add root group
    - add root executable step
    - expand all
    - collapse all
- Main fields for tree rows:
  - display sequence
  - node code
  - node name
  - node type
  - execution mode
  - depth/path
  - executable flag
  - duration
  - parameter count
  - quality-check count
- Preferred row layout:
  - drag handle
  - expand/collapse button for group nodes
  - indentation only for hierarchy depth; do not draw vertical guide/grid lines
  - primary node cell:
    - node name as the main clickable edit entry point
    - validation warning/error icon beside the name when preview results match the node
  - execution badge:
    - group
    - milestone
    - executable
  - compact metrics:
    - planned duration
    - material input/output count
    - parameter count
    - quality-check count
    - reusable/custom trace-template count
  - metrics must render as separate compact columns, not as one combined `指標` cell
  - row actions:
    - limited to duplicate and delete icons inside each row
    - add actions are merged into the existing `工程ステップ` header action row with `ツリー確認`, `グループ追加`, `子グループ追加`, and `ステップ追加`
    - `グループ追加` always creates a root-level group
    - `子グループ追加` uses the selected group/milestone row as the parent and is disabled when no valid parent row is selected
    - `ステップ追加` uses the selected group/milestone row as the parent when one is selected
    - duplicate and delete are shown as icons in each row's `操作` column and apply directly to that row
- Visual hierarchy:
  - render `recipe_body_json.flow.process_tree[]` through a recursive process-tree node component, following the compact interaction pattern used by the Site Management tree
  - group rows use a stronger section-like background and show child count
  - executable rows use normal row styling and show operational metrics
  - milestone rows use a distinct badge but do not display duration as an executable operation
  - child rows are indented consistently by depth
  - do not show vertical guide/grid lines for depth; use whitespace indentation only
  - row cells should avoid noisy secondary labels such as group label, child-count chip, node code, display-sequence text, and full hierarchy path
  - row height should be narrow; controls, chips, and cell padding should use compact sizing so each row scans like a dense operations table
  - collapsed groups may hide child rows, but row text should remain compact
- Empty state:
  - shown when `flow.process_tree[]` is empty
  - offers `Add Root Group` and `Add First Step`
  - explains only that steps are organized as a tree; detailed instructions stay out of the main UI
- Tree controls:
  - expand/collapse group nodes
  - add child node
  - add sibling node
  - duplicate node
  - delete node
  - convert group to executable only when validation allows it
- Drag-and-drop behavior:
  - dragging starts only from a dedicated drag handle
  - each node exposes explicit before/after drop zones like the Site Management tree
  - drag-and-drop is used only for moving rows up/down within the same parent group in this pass
  - cross-group movement is not supported in this UI pass
  - invalid drop targets must be visibly disabled
  - a node cannot be dropped onto itself
  - approved recipe versions remain immutable, so drag handles are disabled unless the selected version can be edited
- Drag-and-drop visual states:
  - dragged row uses a lightweight ghost row
  - between-row drops show an insertion line
  - selected row uses a clear selected-row background, and header operations apply only to that selected row
  - invalid targets show a blocked cursor/state
  - after a successful drop, the moved row remains selected
- Drag-and-drop persistence rules:
  - accepted drops update only `recipe_body_json.flow.process_tree`
  - sibling sequences are normalized after movement
  - compatibility `recipe_body_json.flow.steps` is regenerated from executable leaves before save/version-up
  - latest preview results are cleared or marked stale after any tree movement
  - identity is always stable `node_id`; hierarchy path is recomputed display metadata
- Suggested rollout:
  - first beautify row layout and section header without changing behavior
  - then support sibling reorder by drag-and-drop
  - then persist collapsed/expanded state as local UI state if users need it
- Add/edit behavior:
  - row action buttons should not include a separate `Edit` action
  - clicking the node name opens the correct editor
  - clicking a row selects it without necessarily opening the editor
  - group and milestone node names open the compact node editor in a right-side drawer
  - executable node names open the dedicated step editor page
  - row action buttons should not include move up/down because same-group ordering is handled by drag-and-drop
  - tree preview and add buttons should share one header action row instead of rendering in a separate operation cluster
  - duplicate and delete should use recognizable icons with hover titles/accessible labels in each row's `操作` column
  - add-child actions should not be duplicated in rows; `子グループ追加` and selected-parent `ステップ追加` live only in the header action row
  - preview warnings/errors should surface as compact row-level icons with a tooltip/title; the full preview panel remains available for details
  - existing flat v1 recipes may continue to open steps by flat index until migrated
  - v2 tree editing must use stable `node_id`, not array index or slash-delimited hierarchy path

### Compatibility Flat Steps
- For `recipe_body_v2`, `recipe_body_json.flow.steps` is not the authoring source of truth.
- It is generated from executable process-tree nodes for compatibility with current release code.
- Generated flat rows should contain:
  - `node_id`: source executable process node id
  - `step_no`: dense integer execution order
  - `step_code`: executable node code
  - `step_name`: executable node name
  - existing step fields
  - `hierarchy` metadata copied from the process tree path
- The UI must make clear that group nodes do not become executable steps.

### Process Tree Validation / Preview
- The page should offer preview validation before release.
- Preview source:
  - `public.recipe_process_tree_preview(p_recipe_version_id uuid)`
- While hidden, the preview action is visible only to users that can call the gated preview RPC.
- Post-promotion tenant-user preview access requires a matching backend permission change.
- Preview output should show:
  - flattened executable step order
  - hierarchy path for each executable step
  - warnings for empty groups
  - errors for duplicate executable codes, missing executable leaves, invalid dependencies, and circular dependencies

### Step Editor Page
- Detailed flow-step editing is handled by:
  - [recipe_step_editor.md](/Users/zhao/dev/other/beer/docs/UI/mes/recipe_step_editor.md)

### Quality Grid
- Source:
  - `recipe_body_json.quality.global_checks`
- Lookup source for selection:
  - `mes.mst_quality_check`
- Main fields per row:
  - check code
  - check name
  - sampling point
  - frequency
  - required flag
  - acceptance-criteria JSON
  - notes
- Target metrics section:
  - edits `quality.target_metrics[]` as structured table rows
  - renders as a top-level section between Recipe Header and Materials
  - fields:
    - metric code
    - label
    - data type
    - target
    - min
    - max
    - UOM code
    - required flag
  - blank numeric target/min/max cells save as `null`/omitted values rather than deleting the row
  - metric code must be present and unique
  - template-provided target metric rows show `コード` and `指標名` as read-only values
  - rows added manually in the editor may edit `コード` and `指標名`
- Release criteria editor:
  - `recipe_body_json.quality.release_criteria`
  - edited as JSON object text

### Documents Grid
- Source:
  - `recipe_body_json.documents`
- Current UI:
  - hidden from Recipe Edit
  - existing JSON data is preserved on save
- Main fields per row:
  - document code
  - document type
  - title
  - revision
  - URL
  - required flag
  - notes

## Actions
### Refresh
- Reload:
  - recipe header
  - recipe version list
  - selected version body
  - schema

### Load Schema
- Call `public.recipe_schema_get(p_def_key)`.
- Use the result to:
  - show schema metadata
  - decide visible section badges
  - derive step-type options when enum metadata exists
  - decide which section switches are available

### Save
- Update `mes.mst_recipe`.
- Update the selected `mes.mst_recipe_version`.
- Persist the current `recipe_body_json`.
  - material rows may include `attr_values` for selected type-specific attributes

### Version Up
- Save current data first.
- Create a new `mes.mst_recipe_version` with:
  - incremented `version_no`
  - status `draft`
  - cloned `recipe_body_json`
- Update `mes.mst_recipe.current_version_id`.
- Navigate to the new version.

### Add Material / Edit Material / Delete Material
- Edit recipe materials directly inside body JSON.
- No separate `mes_ingredients` table is used.

### Add Output / Edit Output / Delete Output
- Edit top-level recipe outputs directly inside body JSON.

### Add Node / Edit Node / Delete Node
- For v2 recipes, edit process tree nodes directly inside body JSON.
- For v1 recipes, edit flat recipe flow steps directly inside body JSON.
- No separate `mes_recipe_steps` table is used.

### Add Global Quality Check / Edit Global Quality Check / Delete Global Quality Check
- Edit top-level global quality checks directly inside body JSON.

### Apply Release Criteria
- Validate release criteria JSON and keep it in `recipe_body_json.quality.release_criteria`.

### Add Document / Edit Document / Delete Document
- Edit document references directly inside body JSON.

## Business Rules
- Source of truth is:
  - `mes.mst_recipe`
  - `mes.mst_recipe_version`
  - `mes.mst_recipe_version.recipe_body_json`
- The page does not depend on:
  - `public.mes_recipes`
  - `mes_ingredients`
  - `public.mst_materials`
  - `public.mst_category`
- Materials and steps are JSON-body structures, not relational child tables.
- Nested process tree nodes are JSON-body structures, not relational child tables.
- Schema remains registry-managed configuration loaded by RPC.
- The page may use fallback step-type options when the schema does not define machine-readable enums.
- Section display on/off is UI state only. It folds or expands the editor section and does not delete recipe-body JSON data.
- `recipe_body_v2.flow.process_tree[]` is canonical for nested recipes.
- `recipe_body_v2.flow.steps[]` is generated compatibility data and must not be treated as the canonical authoring tree.
- Because `flow.steps[]` is required in the persisted v2 schema, every v2 create/save path must:
  - update `flow.process_tree[]`
  - regenerate `flow.steps[]` from executable nodes
  - run schema validation after regeneration
  - persist the combined body only after both structures are present

## Data Handling
- Recipe header:
  - `mes.mst_recipe`
- Recipe version:
  - `mes.mst_recipe_version`
- Schema:
  - `public.recipe_schema_get(p_def_key)`
- Material lookup:
  - `mes.mst_material`
  - `public.type_def`
  - `public.entity_attr_set`
  - `public.attr_set`
  - `public.attr_set_rule`
  - `public.attr_def`
  - `public.mst_uom`

## JSON Handling
- `recipe_body_json.materials.required`
  - array of required material requirement objects
- `recipe_body_json.materials.optional`
  - array of optional material requirement objects
- `recipe_body_json.outputs.primary`
  - array of primary output objects
- `recipe_body_json.outputs.co_products`
  - array of co-product output objects
- `recipe_body_json.outputs.waste`
  - array of waste output objects
- `recipe_body_json.flow.steps`
  - array of flow-step objects for v1
  - generated executable-step compatibility array for v2
- `recipe_body_json.flow.process_tree`
  - tree of process nodes for v2 nested recipes
- `recipe_body_json.quality.global_checks`
  - array of global quality-check objects
- `recipe_body_json.quality.target_metrics`
  - array of whole-recipe target metrics such as OG, FG, SRM, IBU, ABV, and first wort
- `recipe_body_json.quality.release_criteria`
  - JSON object
- `recipe_body_json.documents`
  - array of document-reference objects
- step parameters
  - stored in `flow.steps[].parameters` for v1
  - stored in executable `flow.process_tree[]` nodes for v2, then copied to generated flat steps
- step material requirements
  - stored in executable `flow.process_tree[]` nodes as `material_requirements[]` for v2
  - legacy `material_inputs[]` and `material_outputs[]` remain accepted during migration
  - generated flat steps should include `material_requirements[]` and compatibility material input/output arrays where needed
- step material actions
  - edited in a modal window opened from each Materials grid row
  - modal layout should stay compact: constrained width, tight table cells, and reduced control padding so the many action columns remain scannable
  - users can add and delete material-action rows in the modal
  - users assign each material-action row to an executable process step
  - all modal labels, validation messages, and action/timing/condition option labels are locale-driven through i18n keys
  - saved rows are stored as process-node `material_requirements[]`
  - action metadata is stored in `material_requirements[].execution`
  - fields owned by this page:
    - `execution.action_type`
    - `execution.timing.mode`
    - `execution.timing.offset_sec`
    - `execution.timing.source_template_code`
    - `execution.timing.source_field_code`
    - `execution.timing.row_selector`
    - `execution.condition.type`
    - `execution.operator_confirmation_required`
    - `execution.requires_reason`
  - actual material confirmations and trace rows remain execution-workspace data, not recipe-design data
- quality checks
  - stored in `flow.steps[].quality_checks` for v1
  - stored in executable `flow.process_tree[]` nodes for v2, then copied to generated flat steps
- step trace definitions
  - reusable trace intent is stored as executable-node `data_capture_template_codes[]`
  - one-step custom trace fields are stored as executable-node `data_capture_templates[]`
  - reusable options come from the recipe's effective batch template using the same key/default resolution as batch release
  - both are edited on the dedicated `RecipeStepEditor` page
  - actual captured rows remain execution data in `mes.batch_step.actual_params.data_capture`
  - material-action confirmation is not a custom trace field; it remains tied to actual material rows

## Notes
- This page is already aligned to the `mes` schema model rather than the deleted legacy recipe tables.
- Top-level schema section `outputs` has an editable UI section in addition to schema badges; `quality` and `documents` are currently hidden while their JSON data is preserved.
- Detailed flow-step editing is documented separately in:
  - [recipe_step_editor.md](/Users/zhao/dev/other/beer/docs/UI/mes/recipe_step_editor.md)
- Nested process-tree design is documented in:
  - [recipe-nested-process-step-grand-design.md](/Users/zhao/dev/other/beer/specs/recipe-nested-process-step-grand-design.md)
