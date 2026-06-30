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
### Section 1: Recipe Header
- Purpose:
  - maintain `mes.mst_recipe`
  - maintain selected `mes.mst_recipe_version`
- Header actions:
  - `Refresh`
  - `Load Schema`
  - `Save`
  - `Version Up`

### Section 2: Materials
- Purpose:
  - maintain `recipe_body_json.materials.required`
  - maintain `recipe_body_json.materials.optional`

### Section 3: Outputs
- Purpose:
  - maintain `recipe_body_json.outputs.primary`
  - maintain `recipe_body_json.outputs.co_products`
  - maintain `recipe_body_json.outputs.waste`

### Section 4: Process Tree / Flow Steps
- Purpose:
  - maintain `recipe_body_json.flow.process_tree` for nested recipes
  - maintain or regenerate `recipe_body_json.flow.steps` as a compatibility flat executable-step view during migration

### Section 5: Quality
- Purpose:
  - maintain `recipe_body_json.quality.global_checks`
  - maintain `recipe_body_json.quality.release_criteria`

### Section 6: Documents
- Purpose:
  - maintain `recipe_body_json.documents`

### Section 7: Schema Summary
- Purpose:
  - show schema key, scope, and visible top-level sections

### Section Visibility Control
- Each top-level editor section has a display switch in the section header.
- Supported sections:
  - `Materials`
  - `Outputs`
  - `Process Tree / Flow Steps`
  - `Quality`
  - `Documents`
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
- Tree controls:
  - expand/collapse group nodes
  - add child node
  - add sibling node
  - duplicate node
  - move up/down within siblings
  - delete node
  - convert group to executable only when validation allows it
- Add/edit behavior:
  - group and milestone nodes may be edited in a compact node editor
  - executable nodes open the dedicated step editor page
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
- Release criteria editor:
  - `recipe_body_json.quality.release_criteria`
  - edited as JSON object text

### Documents Grid
- Source:
  - `recipe_body_json.documents`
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
- `recipe_body_json.quality.release_criteria`
  - JSON object
- `recipe_body_json.documents`
  - array of document-reference objects
- step parameters
  - stored in `flow.steps[].parameters` for v1
  - stored in executable `flow.process_tree[]` nodes for v2, then copied to generated flat steps
- quality checks
  - stored in `flow.steps[].quality_checks` for v1
  - stored in executable `flow.process_tree[]` nodes for v2, then copied to generated flat steps

## Notes
- This page is already aligned to the `mes` schema model rather than the deleted legacy recipe tables.
- Top-level schema sections `outputs`, `quality`, and `documents` now have editable UI sections in addition to schema badges.
- Detailed flow-step editing is documented separately in:
  - [recipe_step_editor.md](/Users/zhao/dev/other/beer/docs/UI/mes/recipe_step_editor.md)
- Nested process-tree design is documented in:
  - [recipe-nested-process-step-grand-design.md](/Users/zhao/dev/other/beer/specs/recipe-nested-process-step-grand-design.md)
