## Purpose
- Edit one executable recipe step or executable process-tree node on a dedicated page.
- Persist the edited step back into `mes.mst_recipe_version.recipe_body_json`.
- Reuse the same page source to define a new manual process step launched from Batch Edit.

## Entry Points
- From `レシピ編集` page flow-step grid:
  - add step
  - edit step
- From Batch Edit:
  - `工程を追加` opens this shared page in batch-manual-step create mode

## Route
- `/recipeEdit/:recipeId/:versionId/step/:index?`
- Existing route supports flat `flow.steps[]` editing by index.
- For `recipe_body_v2`, add or migrate to a node-address route before implementation:
  - `/recipeEdit/:recipeId/:versionId/step-node/:nodeId?`
  - or an equivalent query route such as `/recipeEdit/:recipeId/:versionId/step-node?nodeId=...`
- Use stable `node_id` as the route key.
- Show hierarchy path as display context only; do not pass slash-delimited paths as ordinary route params.
- Batch manual create route: `/batches/:batchId/step-definition/new`.
- The batch manual create route requires tenant-admin access while the feature is development-gated.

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

### Section 6: Trace Definitions
- Purpose:
  - define which trace values operators can capture later on `工程実行`
  - edit trace definitions only; actual trace values remain execution data
- The section supports two non-overlapping sources:
  - reusable trace templates selected from the recipe's effective `batch_template`
    - save only their codes in `data_capture_template_codes[]`
  - custom trace templates used by this step only
    - save their complete definitions in `data_capture_templates[]`
- Do not add a custom template code to `data_capture_template_codes[]`; reusable codes are resolved from the batch-template registry, while custom definitions are released directly from the recipe node.
- Recommended first UI:
  - `再利用テンプレート` multi-select/checklist
  - `カスタムトレース` editor below it
  - one custom template per step by default
  - advanced add-template action may support multiple custom templates
- Custom template fields:
  - template code
  - template name
  - repeat mode
  - required for completion
  - ordered field rows
- The editor sets `template_version = 1` for a new custom template and keeps it as system-managed metadata.
- The editor defaults `timezone` to the recipe/business timezone (`Asia/Tokyo` in v1).
- Repeat mode is selected from `ad_hoc`, `daily`, `per_shift`, `hourly`, `per_sample`, and `per_equipment`.
- Each field row contains:
  - field code
  - display label
  - data type
  - UOM code
  - required flag
  - `allowed_values` when `data_type = select`
  - minimum, maximum, and precision when `data_type = number`
  - delete action
- Supported first-pass field types:
  - `text`
  - `number`
  - `date`
  - `time`
  - `timestamp`
  - `bool`
  - `select`
- Do not expose `json` until `工程実行` has a dedicated JSON editor and validation behavior.
- Preserve field-array order because `工程実行` uses it as display order.
- Reusable definitions should not be copied into the recipe node. This keeps registry updates separate from recipe-specific custom definitions.
- Material, lot, consumption, and material-action confirmation fields must not be authored here. Their canonical design and actual-entry paths remain `material_requirements[]` and `原材料計画 / 実績`.

Example custom trace definition:

```json
{
  "data_capture_templates": [
    {
      "template_code": "FERMENTATION_OBSERVATION",
      "template_name": "発酵観察",
      "template_version": 1,
      "repeat_mode": "daily",
      "required_for_completion": false,
      "fields": [
        {
          "field_code": "tank_temp",
          "label": "タンク温度",
          "data_type": "number",
          "uom_code": "C",
          "required": true
        },
        {
          "field_code": "appearance",
          "label": "外観",
          "data_type": "select",
          "required": false,
          "allowed_values": ["正常", "要確認"]
        }
      ]
    }
  ]
}
```

## Data Sources
- `mes.mst_recipe`
- `mes.mst_recipe_version`
- `public.recipe_schema_get`
- `public.registry_def`
  - effective `batch_template` resolved from the recipe's batch-template key/default by the same rule used during batch release
  - reusable `spec.data_capture_templates[]` options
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
- save writes reusable trace selections to `data_capture_template_codes[]`
- save writes step-specific custom trace definitions to `data_capture_templates[]`
- process-tree conversion and compatibility-step generation must carry both trace arrays without dropping unknown properties
- batch-manual-step mode submits the complete definition to `public.batch_step_manual_create`
- the RPC creates `mes.batch_step` and related `mes.batch_material_plan` rows atomically
- reusable trace selections are resolved to concrete definitions before the batch RPC call
- after save:
  - recipe mode navigates back to `レシピ編集`
  - batch mode navigates to `工程実行` for actual-result entry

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
  - `data_capture_template_codes`
  - `data_capture_templates`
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
- trace templates:
  - `template_code`, `template_name`, and `fields[]` are required
  - template codes are unique within the executable node
  - custom template codes must not conflict with selected reusable template codes
  - each field requires `field_code`, `label`, and a supported `data_type`
  - field codes are unique within their template
  - template and field codes use stable ASCII code values
  - `select` fields require at least one non-empty unique `allowed_values` entry
  - numeric `min` must not exceed `max`, and `precision` must be a non-negative integer when present
  - `uom_code`, when present, must resolve to an available UOM
  - empty custom templates are not saved
  - reusable codes must exist in the effective batch template used by release

## Notes
- step-type options use schema enum values when available
- otherwise the page uses fallback step-type options
- top-level `recipe_body_json.equipment` is not part of this page model
- the page is organized into six sections:
  - main information
  - input materials / output materials
  - equipments
  - parameters
  - QA
  - trace definitions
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
  - executable process node `data_capture_template_codes[]`
  - executable process node `data_capture_templates[]`
