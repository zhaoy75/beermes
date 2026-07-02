## Purpose
- Edit one executable recipe step or executable process-tree node on a dedicated page.
- Persist the edited step back into `mes.mst_recipe_version.recipe_body_json`.

## Entry Points
- From `レシピ編集` page flow-step grid:
  - add step
  - edit step

## Route
- `/recipeEdit/:recipeId/:versionId/step/:index?`
- Existing route supports flat `flow.steps[]` editing by index.
- For `recipe_body_v2`, add or migrate to a node-address route before implementation:
  - `/recipeEdit/:recipeId/:versionId/step-node/:nodeId?`
  - or an equivalent query route such as `/recipeEdit/:recipeId/:versionId/step-node?nodeId=...`
- Use stable `node_id` as the route key.
- Show hierarchy path as display context only; do not pass slash-delimited paths as ordinary route params.

## Modes
### Create Mode
- v1 flat recipe:
  - route has no `index`
  - creates one new `flow.steps[]` row
- v2 nested recipe:
  - creates one executable node under the selected parent process node
  - updates `flow.process_tree[]`
  - regenerates compatibility `flow.steps[]`

### Edit Mode
- v1 flat recipe:
  - route has `index`
  - edits one existing `flow.steps[]` row
- v2 nested recipe:
  - route has stable `node_id`
  - edits one executable `flow.process_tree[]` node
  - regenerates compatibility `flow.steps[]`

### Group Node Editing
- Group and milestone nodes do not need the full step editor.
- They should use a compact node editor in Recipe Edit or a separate node editor with only:
  - node code
  - node name
  - node type
  - sequence
  - execution mode
  - notes/instructions
- Group nodes must not expose material actuals, parameters, or QC execution fields unless they are converted to executable nodes.

## Layout
### Header
- back to recipe button
- save and return button
- recipe summary
- edit context summary

### Section 1: Main Information
- compact desktop layout:
  - scalar fields are arranged in a denser multi-column grid
  - `instructions` and `notes` sit side by side on wide screens
  - mobile keeps the fields stacked
- `step_no`
  - v1 flat source field
  - v2 generated executable order; not the canonical tree order
- `step_type`
- `step_code`
- `step_name`
- `step_template_code`
- `duration_sec`
- `instructions`
- `notes`

### Section 2: Material Requirements
- v1 compatibility editor:
  - source fields remain `flow.steps[].material_inputs`
  - source fields remain `flow.steps[].material_outputs`
- v2 preferred editor:
  - executable process node `material_requirements`
- this section edits step-level material inputs, outputs, timed additions, conditional additions, and adjustments
- during migration, the page may render legacy input/output rows, but v2 save should write `material_requirements[]` and derive legacy compatibility arrays when needed
- v2 process-tree material action metadata is edited from the main Recipe Edit process-tree section, not this dedicated step editor page
- this page may preserve existing `material_requirements[].execution` metadata while editing material quantities and outputs
- UI flow
  - material requirements / legacy material inputs
    - when add button is pressed, input focus will get to `material_type` then modal dialog of 種別ブラウザ will popup
    - after user chooses `material_type`, default uom will be retrieved from `type_def.meta.default_uom`
  - material requirements / legacy material outputs
    - when add button is pressed, input focus will get to `output _material_type` then modal dialog of 種別ブラウザ will popup
    - after user chooses `material_type`, default uom will be retrieved from `type_def.meta.default_uom`

### Section 3: Equipments
- array editor for:
  - v1: `flow.steps[].equipment_requirements`
  - v2: executable process node `equipment_requirements`
- this section stays step-level only
- it does not reintroduce top-level `recipe_body_json.equipment`
- UI 
  - equipments input
    - when add button is pressed, input focus will get to `o設備種別コード` then modal dialog of 種別ブラウザ will popup. default domain will be equipment.
    - after user chooses `type`, return to original type
- 能力条件 (JSON) is not need at this time

### Section 4: Parameters
- array editor for:
  - v1: `flow.steps[].parameters`
  - v2: executable process node `parameters`

### Section 5: QA
- array editor for:
  - v1: `flow.steps[].quality_checks`
  - v2: executable process node `quality_checks`

## Data Sources
- `mes.mst_recipe`
- `mes.mst_recipe_version`
- `public.recipe_schema_get`
- `mes.mst_material`
- `public.type_def`
- `public.mst_uom`
- `mes.mst_quality_check`

## Save Behavior
- save updates the target version row in `mes.mst_recipe_version`
- only `recipe_body_json` is updated
- v1 save updates `recipe_body_json.flow.steps[]`
- v2 save updates the selected executable node in `recipe_body_json.flow.process_tree[]`
- v2 save regenerates `recipe_body_json.flow.steps[]` as compatibility output
- v2 save must regenerate `flow.steps[]` before schema validation and before persisting the version row
- after save:
  - navigate back to `レシピ編集`

## JSON Handling
- target structure:
  - v1: `recipe_body_json.flow.steps`
  - v2: `recipe_body_json.flow.process_tree`
- compatibility array:
  - v2: `recipe_body_json.flow.steps` is generated from executable process-tree nodes
  - generated rows include source executable `node_id`
- edited on this page:
  - scalar step fields
  - `material_requirements`
  - legacy `material_inputs`
  - legacy `material_outputs`
  - `equipment_requirements`
  - `parameters`
  - `quality_checks`
- preserved on existing-step edit when not explicitly changed:
  - `hold_constraints`

## Validation
- v1:
  - `step_no` must be a positive integer
  - `step_code` is required
  - `step_name` is required
- v2:
  - executable node `node_id` is required
  - `node_id` values must be unique within the recipe version
  - executable node `node_code` is required
  - executable node `node_name` is required
  - sibling `node_code` values must be unique
  - executable leaf codes must be unique within the recipe version
  - `sequence` must be a positive integer
  - executable nodes should not have children in the first implementation
  - generated `step_no` must be a positive integer

## Notes
- step-type options use schema enum values when available
- otherwise the page uses fallback step-type options
- top-level `recipe_body_json.equipment` is not part of this page model
- the page is organized into five sections:
  - main information
  - input materials / output materials
  - equipments
  - parameters
  - QA
- current recipe field names on this page are:
  - `flow.steps[].material_inputs[].material_type`
  - `flow.steps[].material_outputs[].output_material_type`
- nested recipe field names on this page are:
  - executable process node `material_requirements[].requirement_code`
  - executable process node `material_requirements[].material_type`
  - executable process node `material_requirements[].output_material_type`
  - executable process node `material_requirements[].attributes[]`
  - executable process node `parameters[]`
  - executable process node `quality_checks[]`
