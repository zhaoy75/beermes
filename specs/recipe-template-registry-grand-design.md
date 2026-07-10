# Recipe Template Registry Grand Design

## Goal
- Define a reusable JSON-template architecture for recipe definitions and process-step metadata.
- Store reusable schemas/templates in `public.registry_def`.
- Keep actual approved recipe versions in `mes.mst_recipe_version.recipe_body_json`.
- Support multiple process-manufacturing industries while using craft beer as the first concrete industry template.

## Core Decision

`public.registry_def` should store reusable meta/config definitions, not production execution history.

Recommended split:
- `registry_def`: reusable schema, starter recipe template, validation, UI/config definitions
- `mes.mst_recipe_version.recipe_body_json`: immutable recipe version document copied/resolved from templates
- `public.mes_batches` and `mes.batch_step`: released execution snapshot and runtime state
- execution detail tables: actual material lots, equipment assignments, observation rows, deviations, logs

This preserves two important properties:
- template changes can improve future recipes without changing approved historical recipes
- released batches remain interpretable even if registry templates or master data change later

## Registry Definition Strategy

### Recommended `registry_def` Kinds

Use these `kind` values in the first implementation:
- `recipe_schema`
  - JSON Schema for recipe body documents
  - existing example: `recipe_body_v2`
- `recipe_template`
  - starter recipe/process template for an industry or product family
  - first implementation stores the full template in one record
  - first example: `craft_beer_process_v1`
- `batch_template`
  - starter execution template for an industry or product family
  - owns execution trace/data-capture definitions and batch-step capture rules
  - first example: `craft_beer_batch_execution_v1`
- `recipe_template_rule`
  - optional validation/config rules for an industry template
  - example: required root sections for craft beer

Future extraction `kind` values:
- `process_step_template`
  - future extraction option for one process step or step group
  - do not use separate rows in the first implementation
  - examples: `beer_mash_in_v1`, `beer_process_hold_v1`
- `trace_data_template`
  - future extraction option for repeated data-capture templates
  - do not use separate rows in the first implementation
  - first example: `daily_process_observation_v1`

`registry_def.def_key` must follow the current table constraint:
- lowercase letters, numbers, dot, underscore, and hyphen
- 2 to 64 characters
- examples:
  - `recipe_body_v2`
  - `craft_beer_process_v1`
  - `craft_beer_batch_execution_v1`
  - `daily_process_observation_v1`

Inside JSON, business codes can remain uppercase:
- `BREWING`
- `MASH_IN`
- `FERMENTATION`

### Template Scope

Use `scope = 'system'` for built-in templates:
- craft beer starter process
- default step templates
- default data-capture templates

Use `scope = 'tenant'` for customer-specific overrides:
- brewery-specific process tree
- local naming
- equipment-specific defaults
- stricter completion rules

Do not use `scope = 'user'` for production recipe templates in the first implementation. User-scoped templates are too easy to lose or misuse for governed manufacturing definitions.

## Lifecycle

### Template Authoring

1. System ships a reusable template in `registry_def`.
2. Tenant optionally copies and customizes the template.
3. Recipe author creates a recipe version from a template.
4. The UI writes a full `recipe_body_v2` document into `mes.mst_recipe_version.recipe_body_json`.

Hard dependency:
- recipe-template copy must not write fields that the active `recipe_body_v2` schema rejects
- before template copy is enabled, `recipe_body_v2` must accept the process-node extensions defined in this design:
  - `step_type`
  - `description`
  - `duration_sec`
  - `data_capture_templates`
  - `data_capture_template_codes`
  - `material_requirements`
  - `completion_rules`

### Approval

When a recipe version is approved:
- resolve local template codes and copy the executable definitions into `recipe_body_json`
- validate the fully resolved `recipe_body_json`
- freeze `recipe_body_json`
- snapshot resolved labels/ids into the version's resolved reference JSON as audit/read-model metadata only
- prevent edits to the approved version

### Batch Release

When a recipe version is released into a batch:
- copy the approved recipe body into `public.mes_batches.recipe_json`
- release executable leaf nodes from `flow.process_tree[]` into `mes.batch_step`
- copy relevant step template, parameter, material requirement, and trace data definitions from the approved recipe/version snapshot into `mes.batch_step.snapshot_json`
- do not re-read mutable registry templates during execution

## Relationship To `recipe_body_v2`

The existing `recipe_body_v2` direction remains correct:
- `flow.process_tree[]` is the canonical authoring model
- `flow.steps[]` is a generated compatibility view
- only executable leaf nodes become `mes.batch_step` rows
- group status is derived from child executable steps

This design extends process nodes with a stronger step-template contract:
- step metadata
- material requirements
- equipment requirements
- parameter definitions
- trace/data-capture templates
- timed and conditional material execution rules

Core rule:
- no process step receives hardcoded MES behavior by name
- fermentation is a normal process node in a craft beer template
- observations, parameters, equipment requirements, and material requirements are generic capabilities available to any executable process node

## Schema Contracts

This section defines the reusable schema first. Craft beer examples come after the schema contracts.

### Registry Row Contract

Each reusable template is stored as one `public.registry_def` row. The table columns and JSON `spec` must stay conceptually separate.

Registry row columns:

```json
{
  "kind": "recipe_template",
  "def_key": "craft_beer_process_v1",
  "scope": "system",
  "owner_id": null,
  "is_active": true
}
```

Rules:
- `kind` identifies the template family.
- `def_key` is the stable lookup key and must satisfy the current lowercase key constraint.
- `scope` controls visibility.
- `spec` is stored in the table's `spec` JSONB column and must be a JSON object.
- `spec` contains only the definition body, not duplicated row metadata unless explicitly needed for export.

### Recipe Template Spec Schema

Recommended `registry_def(kind = 'recipe_template')` shape:

```json
{
  "template_code": "PROCESS_TEMPLATE_CODE",
  "template_name": "Process template name",
  "template_version": 1,
  "industry_type": "industry_or_domain_code",
  "recipe_schema_key": "recipe_body_v2",
  "description": "Reusable process recipe starter template.",
  "base_defaults": {
    "quantity": 1,
    "uom_code": "EA"
  },
  "recipe_defaults": {
    "recipe_info": {},
    "quality": {
      "target_metrics": []
    }
  },
  "definitions": {
    "step_templates": [],
    "data_capture_templates": []
  },
  "process_tree": [],
  "validation_rules": {}
}
```

Required fields:
- `template_code`
- `template_name`
- `template_version`
- `recipe_schema_key`
- `definitions`
- `process_tree`

The template should be industry-independent in structure:
- no hardcoded beer columns in the core schema
- beer-specific defaults live in craft beer template JSON
- other industries can define different process trees and data-capture templates using the same contract
- first implementation keeps reusable step and data-capture definitions embedded in this same `recipe_template` record
- `recipe_defaults` is optional template seed data that is copied into the top-level recipe body sections when a recipe version is created from the template

### Recipe-Level Target Metric Schema

Whole-recipe targets should be stored under top-level `quality.target_metrics[]` in the copied `recipe_body_json`, not as process-node parameters.

```json
{
  "quality": {
    "target_metrics": [
      {
        "metric_code": "OG",
        "label": "Original gravity",
        "data_type": "number",
        "target": 15.0,
        "uom_code": "PLATO",
        "required": true
      }
    ]
  }
}
```

Rules:
- Use `recipe_info` for recipe identity and classification such as name, style, industry type, and description.
- Use `quality.target_metrics[]` for whole-recipe targets such as original gravity, final gravity, color, bitterness, ABV, and first-wort extract.
- Use process-node `parameters[]` for planned process-control targets at a step, such as mash temperature, boil time, or fermentation temperature program values.
- Use process-node `quality_checks[]` for planned step-level measurement checkpoints, such as pre-boil Plato or post-boil amount.
- Numeric target metrics must carry `uom_code` when the value has a physical, analytical, or presentation unit.

### Process Node Schema

Each item in `process_tree[]` is a process node:

```json
{
  "node_id": "stable-node-id",
  "node_code": "NODE_CODE",
  "node_name": "Node name",
  "node_type": "operation",
  "sequence": 10,
  "execution_mode": "executable",
  "step_type": "operation",
  "step_template_code": "OPTIONAL_TEMPLATE_CODE",
  "description": "Optional process-node description.",
  "duration_sec": 3600,
  "material_requirements": [],
  "equipment_requirements": [],
  "parameters": [],
  "quality_checks": [],
  "data_capture_templates": [],
  "data_capture_template_codes": [],
  "completion_rules": {},
  "children": []
}
```

Required fields:
- `node_id`
- `node_code`
- `node_name`
- `node_type`
- `sequence`
- `execution_mode`

Allowed `execution_mode` values:
- `group`
- `executable`
- `milestone`

Allowed initial `step_type` values for executable nodes:
- `operation`
- `inspection`
- `wait`

Rules:
- `group` nodes organize child nodes.
- `executable` nodes release into `mes.batch_step`.
- `milestone` nodes are visible planning/summary markers and do not release into executable rows.
- All step capabilities are generic. They are not tied to node names such as `FERMENTATION`.
- For the first implementation, `execution_mode = "executable"` nodes must be leaf nodes.
- If a future template needs an executable parent with children, that must be introduced as a separate release-mode design because it changes flattening, status derivation, and operator navigation.
- Recipe process nodes may use `duration_sec` as a scheduling/default estimate.
- Planned process-control time, such as hold time or rest time, should be modeled as a parameter when it is an operator-facing target or limit.
- Planned process temperature should be modeled as a parameter.
- Avoid two authoritative values for the same process-control target. If a process-time parameter exists, `duration_sec` should either be derived from that parameter for scheduling or treated as a non-authoritative estimate.
- Embedded step template definitions may use `default_duration_sec`; template copy maps that value into the recipe node's `duration_sec` only as the default schedule duration.
- `step_template_code` resolves against `definitions.step_templates[]` in the same `recipe_template` record.
- Reusable trace/data-capture definitions are execution concerns and resolve from the selected `batch_template` through `data_capture_template_codes[]`.
- A recipe node may also own complete `data_capture_templates[]` definitions for custom fields that apply only to that executable step.
- Custom node definitions are first-class recipe-version content, not registry overrides. They are copied into `mes.batch_step.snapshot_json` during release.
- A custom node template must not use a code also selected through `data_capture_template_codes[]`; reusable and custom ownership must remain unambiguous.
- Actual captured trace rows never belong in the recipe version. They remain batch execution data.

### Embedded Step Template Definition Schema

Recommended shape for objects in `recipe_template.spec.definitions.step_templates[]`:

```json
{
  "template_code": "PROCESS_STEP_TEMPLATE_CODE",
  "template_name": "Process step template name",
  "template_version": 1,
  "industry_type": "industry_or_domain_code",
  "node_type": "operation",
  "step_type": "operation",
  "description": "Reusable process step definition.",
  "default_duration_sec": 3600,
  "material_requirements": [],
  "equipment_requirements": [],
  "parameters": [],
  "quality_checks": [],
  "data_capture_template_codes": [],
  "completion_rules": {},
  "ui_hints": {},
  "extensions": {}
}
```

Required fields:
- `template_code`
- `template_name`
- `template_version`
- `step_type`

Embedded step template definitions may use `data_capture_template_codes[]` to express trace intent. Those codes resolve against the selected `batch_template`, not against `recipe_template.spec.definitions`.

### Future Template Reference Schema

Separate template-reference objects are a future extraction option. They are not used by the first implementation because the full recipe template lives in one `registry_def(kind = 'recipe_template')` record.

If templates are later extracted into separate `process_step_template` or `trace_data_template` rows, references should use one common object shape:

```json
{
  "kind": "trace_data_template",
  "def_key": "daily_process_observation_v1",
  "template_code": "DAILY_PROCESS_OBSERVATION",
  "required": false,
  "alias": null
}
```

Required fields:
- `kind`
- `def_key`
- `template_code`

Allowed initial `kind` values:
- `process_step_template`
- `trace_data_template`

Rules:
- `def_key` points to `public.registry_def.def_key`.
- `template_code` points to the template code inside `registry_def.spec`.
- `alias` can be used only for display or local disambiguation; it must not replace `template_code`.
- In the first implementation, use local codes instead:
  - process nodes use `step_template_code`
  - process nodes use `data_capture_template_codes[]`

### Embedded Data-Capture Template Definition Schema

Recommended shape for objects in reusable `batch_template.spec.data_capture_templates[]` and custom executable-node `data_capture_templates[]`:

```json
{
  "template_code": "TRACE_DATA_TEMPLATE_CODE",
  "template_name": "Trace data template name",
  "template_version": 1,
  "repeat_mode": "ad_hoc",
  "timezone": "Asia/Tokyo",
  "required_for_completion": false,
  "fields": []
}
```

Required fields:
- `template_code`
- `template_name`
- `template_version`
- `fields`

Ownership rules:
- Use `batch_template.spec.data_capture_templates[]` when the same definition is reusable across recipes or steps.
- Use executable-node `data_capture_templates[]` when fields are specific to one recipe step.
- Selecting a reusable definition stores only its code in node `data_capture_template_codes[]`.
- Defining a custom template stores its complete object only in node `data_capture_templates[]`.
- Inline custom definitions must survive process-tree normalization, flat-step compatibility generation, recipe copy, version-up, preview, and release.

Supported initial `repeat_mode` values:
- `ad_hoc`
- `daily`
- `per_shift`
- `hourly`
- `per_sample`
- `per_equipment`

### Trace Field Schema

Each trace template field uses this shape:

```json
{
  "field_code": "field_code",
  "label": "Field label",
  "data_type": "number",
  "uom_code": "C",
  "required": false,
  "min": 0,
  "max": 100,
  "precision": 2,
  "allowed_values": [],
  "default_value": null,
  "placeholder": "",
  "source": "operator",
  "readonly": false,
  "display_width": 120,
  "ui_control": "input"
}
```

Required fields:
- `field_code`
- `label`
- `data_type`

Supported initial `data_type` values:
- `text`
- `number`
- `date`
- `time`
- `timestamp`
- `bool`
- `select`
- `json`

### Material Requirement Schema

Material needs and timed/conditional execution behavior use `material_requirements[]`.

```json
{
  "requirement_code": "MATERIAL_REQUIREMENT_CODE",
  "requirement_name": "Material requirement name",
  "sequence": 10,
  "material_type": "MATERIAL_TYPE_CODE",
  "material_role": "process_material",
  "material_code": null,
  "qty": 1,
  "uom_code": "KG",
  "basis": "per_base",
  "attributes": [],
  "planning": {
    "required": true,
    "reservation_mode": "planned"
  },
  "execution": {
    "action_type": "consume",
    "timing": {
      "mode": "manual",
      "source_template_code": null,
      "source_field_code": null,
      "row_selector": null,
      "aggregation": null
    },
    "condition": {
      "type": "always"
    },
    "operator_confirmation_required": true,
    "requires_reason": false
  }
}
```

Required fields:
- `requirement_code`
- `material_type`
- `qty`
- `uom_code`
- `planning`

Rules:
- `requirement_code` is the stable identifier for one material requirement/action within a process node.
- `requirement_code` must be unique within the same process node, including requirements inherited from embedded step templates.
- Use separate `material_requirements[]` entries when the same material is added, consumed, produced, or adjusted more than once in the same process step.
- `sequence` controls display and default execution order when multiple material requirements are due at the same time.
- Runtime confirmation and inventory rows should carry `node_id` plus `requirement_code` so the actual record can be traced back to the recipe definition.
- `attributes[]` stores recipe-specific material analysis or composition values, such as hop alpha acid percentage or malt grist percentage.
- `planning` describes the expected material need for scaling, planning, costing, reservation, and validation.
- `execution` describes if, when, and how the material requirement becomes an operator/system action.
- If there is no runtime action, omit `execution` or set `execution.action_type = "none"`.
- Actual material lots and actual consumed quantities are execution records, not recipe-template fields.

Material requirement attributes use this shape:

```json
{
  "attribute_code": "ALPHA_ACID",
  "label": "Alpha acid",
  "data_type": "number",
  "value": 9.7,
  "uom_code": "PCT"
}
```

Attribute rules:
- `attribute_code` is required when `attributes[]` is used.
- Numeric attributes must carry `uom_code` when the value has a unit.
- Use attributes only for recipe-specific material facts or calculated display values.
- If a value drives step behavior, model it as a process parameter, material timing, condition, or quality check instead of only as an attribute.

Initial `execution.action_type` values:
- `none`
- `consume`
- `produce`
- `adjust`
- `sample`
- `transfer`

Initial `execution.timing.mode` values:
- `step_start`
- `step_end`
- `after_step_start`
- `before_step_end`
- `manual`
- `after_observation`

For `execution.timing.mode = "after_observation"`:
- `source_template_code` is required
- `source_field_code` is required when the condition reads a field value
- in the first implementation, `source_template_code` must reference either a code selected in `data_capture_template_codes[]` or a custom `data_capture_templates[].template_code` on the same process node; after release, it must resolve to a template on the same released step
- `row_selector` defines which observation row is used:
  - `latest`
  - `first`
  - `all`
  - `by_row_no`
- `aggregation` is required when `row_selector = "all"`:
  - `min`
  - `max`
  - `avg`
  - `sum`
  - `count`

For `after_observation` conditions, `execution.timing.source_field_code` is the canonical field reference. Do not also set `execution.condition.field_code` for the same comparison.

Initial `execution.condition.type` values:
- `always`
- `manual_decision`
- `field_less_than`
- `field_less_than_or_equal`
- `field_greater_than`
- `field_greater_than_or_equal`
- `field_between`
- `field_equals`

For the first implementation, do not use `execution.condition.field_code`. Field-based material conditions should be expressed through `execution.timing.mode = "after_observation"` with `source_template_code` and `source_field_code`.

Do not introduce a general-purpose expression engine in the first implementation.

## Craft Beer Samples

The following samples instantiate the schema above for craft beer. They are examples, not special MES core behavior.

### Single Registry Record Sample

The first implementation stores the craft beer template in one registry row:

```json
{
  "kind": "recipe_template",
  "def_key": "craft_beer_process_v1",
  "scope": "system",
  "owner_id": null,
  "is_active": true,
  "spec": {
    "template_code": "CRAFT_BEER_PROCESS_V1",
    "template_name": "Craft beer process template",
    "template_version": 1,
    "industry_type": "craft_beer",
    "recipe_schema_key": "recipe_body_v2",
    "base_defaults": {
      "quantity": 1000,
      "uom_code": "L"
    },
    "definitions": {
      "step_templates": [],
      "data_capture_templates": []
    },
    "process_tree": [],
    "validation_rules": {}
  }
}
```

The following sample sections fill the `spec.definitions` and `spec.process_tree` parts of that one row.

### Craft Beer Process Tree Sample

First system template:
- `kind = 'recipe_template'`
- `def_key = 'craft_beer_process_v1'`

Recommended tree:

```json
[
  {
    "node_id": "node-brewing",
    "node_code": "BREWING",
    "node_name": "Brewing",
    "node_type": "process_group",
    "sequence": 10,
    "execution_mode": "group",
    "children": [
      {
        "node_id": "node-milling",
        "node_code": "MILLING",
        "node_name": "Milling",
        "node_type": "operation",
        "sequence": 10,
        "execution_mode": "executable",
        "step_type": "operation",
        "step_template_code": "BEER_MILLING"
      },
      {
        "node_id": "node-mashing",
        "node_code": "MASHING",
        "node_name": "Mashing",
        "node_type": "phase",
        "sequence": 20,
        "execution_mode": "group",
        "children": [
          {
            "node_id": "node-mash-in",
            "node_code": "MASH_IN",
            "node_name": "Mash In",
            "node_type": "operation",
            "sequence": 10,
            "execution_mode": "executable",
            "step_type": "operation",
            "step_template_code": "BEER_MASH_IN"
          },
          {
            "node_id": "node-saccharification-1",
            "node_code": "SACCHARIFICATION_1",
            "node_name": "1st Saccharification",
            "node_type": "operation",
            "sequence": 20,
            "execution_mode": "executable",
            "step_type": "wait",
            "step_template_code": "BEER_SACCHARIFICATION"
          },
          {
            "node_id": "node-saccharification-2",
            "node_code": "SACCHARIFICATION_2",
            "node_name": "2nd Saccharification",
            "node_type": "operation",
            "sequence": 30,
            "execution_mode": "executable",
            "step_type": "wait",
            "step_template_code": "BEER_SACCHARIFICATION"
          },
          {
            "node_id": "node-saccharification-3",
            "node_code": "SACCHARIFICATION_3",
            "node_name": "3rd Saccharification",
            "node_type": "operation",
            "sequence": 40,
            "execution_mode": "executable",
            "step_type": "wait",
            "step_template_code": "BEER_SACCHARIFICATION"
          },
          {
            "node_id": "node-mash-out",
            "node_code": "MASH_OUT",
            "node_name": "Mash Out",
            "node_type": "operation",
            "sequence": 50,
            "execution_mode": "executable",
            "step_type": "operation",
            "step_template_code": "BEER_MASH_OUT"
          }
        ]
      },
      {
        "node_id": "node-lautering",
        "node_code": "LAUTERING",
        "node_name": "Lautering",
        "node_type": "phase",
        "sequence": 30,
        "execution_mode": "group",
        "children": [
          {
            "node_id": "node-transfer-from-mt",
            "node_code": "TRANSFER_FROM_MT",
            "node_name": "Transfer from MT",
            "node_type": "operation",
            "sequence": 10,
            "execution_mode": "executable",
            "step_type": "operation"
          },
          {
            "node_id": "node-lauter-letting-sit",
            "node_code": "LAUTER_LETTING_SIT",
            "node_name": "Letting sit",
            "node_type": "operation",
            "sequence": 20,
            "execution_mode": "executable",
            "step_type": "wait"
          },
          {
            "node_id": "node-circulation",
            "node_code": "CIRCULATION",
            "node_name": "Circulation",
            "node_type": "operation",
            "sequence": 30,
            "execution_mode": "executable",
            "step_type": "operation"
          },
          {
            "node_id": "node-transfer-to-kw",
            "node_code": "TRANSFER_TO_KW",
            "node_name": "Transfer to KW",
            "node_type": "operation",
            "sequence": 40,
            "execution_mode": "executable",
            "step_type": "operation"
          }
        ]
      },
      {
        "node_id": "node-boiling",
        "node_code": "BOILING",
        "node_name": "Boiling",
        "node_type": "operation",
        "sequence": 40,
        "execution_mode": "executable",
        "step_type": "operation",
        "step_template_code": "BEER_BOILING"
      },
      {
        "node_id": "node-whirlpool-group",
        "node_code": "WHIRLPOOL_GROUP",
        "node_name": "Whirlpool",
        "node_type": "phase",
        "sequence": 50,
        "execution_mode": "group",
        "children": [
          {
            "node_id": "node-whirlpool",
            "node_code": "WHIRLPOOL",
            "node_name": "Whirlpool",
            "node_type": "operation",
            "sequence": 10,
            "execution_mode": "executable",
            "step_type": "operation"
          },
          {
            "node_id": "node-whirlpool-letting-sit",
            "node_code": "WHIRLPOOL_LETTING_SIT",
            "node_name": "Letting sit",
            "node_type": "operation",
            "sequence": 20,
            "execution_mode": "executable",
            "step_type": "wait"
          }
        ]
      },
      {
        "node_id": "node-cooling",
        "node_code": "COOLING",
        "node_name": "Cooling",
        "node_type": "operation",
        "sequence": 60,
        "execution_mode": "executable",
        "step_type": "operation",
        "step_template_code": "BEER_COOLING"
      }
    ]
  },
  {
    "node_id": "node-fermentation",
    "node_code": "FERMENTATION",
    "node_name": "Fermentation",
    "node_type": "phase",
    "sequence": 20,
    "execution_mode": "executable",
    "step_type": "operation",
    "step_template_code": "BEER_CONTROLLED_PROCESS"
  }
]
```

Fermentation is shown as one executable node in this starter template only as a sample authoring choice. The same node could be modeled as a group with child executable steps, and the same trace, equipment, parameter, and material requirement capabilities can be attached to any executable node.

### Embedded Step Template Sample

Example embedded step template definition for a craft beer step:
In the first implementation, this object lives inside `recipe_template.spec.definitions.step_templates[]`, not in a separate registry row.

```json
{
  "template_code": "BEER_CONTROLLED_PROCESS",
  "template_name": "Beer controlled process step",
  "template_version": 1,
  "industry_type": "craft_beer",
  "node_type": "phase",
  "step_type": "operation",
  "description": "Hold or transform beer-in-process under controlled temperature, pressure, time, or measurement targets.",
  "default_duration_sec": 604800,
  "material_requirements": [],
  "equipment_requirements": [],
  "parameters": [],
  "quality_checks": [],
  "data_capture_template_codes": [],
  "completion_rules": {}
}
```

### Material Requirement Sample

Material requirements should use business codes at design time and keep planning/execution behavior separate:

```json
{
  "material_requirements": [
    {
      "requirement_code": "MALT_CHARGE",
      "requirement_name": "Base malt charge",
      "material_type": "MALT",
      "material_role": "main_substrate",
      "qty": 180,
      "uom_code": "KG",
      "basis": "per_base",
      "planning": {
        "required": true,
        "reservation_mode": "planned"
      },
      "execution": {
        "action_type": "consume",
        "timing": {
          "mode": "step_start"
        },
        "condition": {
          "type": "always"
        },
        "operator_confirmation_required": true
      }
    },
    {
      "requirement_code": "WORT_OUTPUT",
      "requirement_name": "Wort output",
      "output_material_type": "WORT",
      "material_role": "intermediate_output",
      "output_type": "intermediate",
      "qty": 760,
      "uom_code": "L",
      "basis": "target",
      "planning": {
        "required": true,
        "reservation_mode": "none"
      },
      "execution": {
        "action_type": "produce",
        "timing": {
          "mode": "step_end"
        },
        "condition": {
          "type": "always"
        },
        "operator_confirmation_required": true
      }
    }
  ]
}
```

Rules:
- physical quantities must be numeric
- every quantity must carry `uom_code`
- beer volume presentation must follow the durable quantity rules
- actual lot IDs must not be stored in recipe templates
- actual lot usage belongs to execution tables
- do not double-count: one material requirement can have both planning and execution behavior

### Equipment Requirement Sample

Design-time equipment requirements should express capability, not actual equipment assignment:

```json
{
  "equipment_requirements": [
    {
      "equipment_type": "FERMENTATION_TANK",
      "equipment_role": "primary_vessel",
      "required": true,
      "min_capacity": 1000,
      "capacity_uom_code": "L",
      "capabilities": ["temperature_control", "pressure_rated"]
    }
  ]
}
```

Rules:
- default to equipment type/capability, not equipment instance
- actual equipment assignment happens during planning/execution
- release snapshots should include the requirement that was used

### Parameter Definition Sample

Step parameters define planned target values and limits:

```json
{
  "parameters": [
    {
      "parameter_code": "PROCESS_TIME",
      "label": "Process time",
      "data_type": "number",
      "target": 3600,
      "min": 3000,
      "max": 4200,
      "uom_code": "SEC",
      "required": true
    },
    {
      "parameter_code": "PROCESS_TEMP",
      "label": "Process temperature",
      "data_type": "number",
      "target": 20,
      "min": 18,
      "max": 22,
      "uom_code": "C",
      "required": true
    }
  ]
}
```

Use parameters for planned controls such as:
- process time target
- temperature target
- pressure target
- hold duration
- pH target
- gravity target

Use trace/data-capture templates for repeated actual observations.

### Quality Check Definition Sample

Step quality checks define planned measurement checkpoints for one process node:

```json
{
  "quality_checks": [
    {
      "check_code": "PRE_BOIL_PLATO",
      "label": "Pre-boil Plato",
      "check_type": "measurement",
      "data_type": "number",
      "target": 13.2,
      "min": 12.8,
      "max": 13.6,
      "uom_code": "PLATO",
      "required": false,
      "sample_timing": {
        "mode": "step_start"
      }
    },
    {
      "check_code": "POST_BOIL_AMOUNT",
      "label": "Post-boil amount",
      "check_type": "measurement",
      "data_type": "number",
      "target": 810,
      "uom_code": "L",
      "required": false,
      "sample_timing": {
        "mode": "step_end"
      }
    }
  ]
}
```

Use quality checks for planned step-level measurements such as:
- pre-boil amount
- pre-boil Plato
- post-boil amount
- post-boil Plato
- required inspection result

Do not use `quality_checks[]` for process-control setpoints that operators use to run the step. Use `parameters[]` for those values.

### Embedded Data-Capture Template Sample

Example reusable trace/data-capture template:

```json
{
  "template_code": "DAILY_PROCESS_OBSERVATION",
  "template_name": "Daily process observation",
  "template_version": 1,
  "repeat_mode": "daily",
  "timezone": "Asia/Tokyo",
  "required_for_completion": false,
  "fields": [
    { "field_code": "business_date", "label": "Date", "data_type": "date", "required": true },
    { "field_code": "observed_time", "label": "Time", "data_type": "time", "required": true },
    { "field_code": "sample", "label": "Sample", "data_type": "text" },
    { "field_code": "tank_temp", "label": "Tank Temp", "data_type": "number", "uom_code": "C" },
    { "field_code": "sample_temp", "label": "Sample Temp", "data_type": "number", "uom_code": "C" },
    { "field_code": "sg", "label": "S.G.", "data_type": "number" },
    { "field_code": "extract", "label": "Extract", "data_type": "number" },
    { "field_code": "ph", "label": "pH", "data_type": "number" },
    { "field_code": "operator_name", "label": "Name", "data_type": "text" },
    { "field_code": "memo", "label": "Memo", "data_type": "text" }
  ]
}
```

Attach by reference or by copy:

```json
{
  "node_code": "FERMENTATION",
  "data_capture_template_codes": [
    "DAILY_PROCESS_OBSERVATION"
  ]
}
```

At batch release, the system should resolve local template codes and batch-template step rules against the selected `batch_template`, then copy concrete template content into `mes.batch_step.snapshot_json.data_capture_templates`. The released batch step remains self-contained after snapshotting.

Resolution rules:
- `data_capture_template_codes[]` may exist while authoring.
- `batch_template.spec.data_capture_templates[]` is the canonical reusable definition source.
- executable-node `data_capture_templates[]` is the canonical source for recipe-specific custom definitions.
- `mes.batch_step.snapshot_json.data_capture_templates[]` is the canonical released runtime definition array.
- Release resolves reusable codes from the selected batch template, appends custom node definitions in authoring order, and rejects conflicting duplicate `template_code` values.
- A custom template does not need an entry in `data_capture_template_codes[]` and must not be validated as a registry reference.
- After release, execution must read trace definitions from the batch-step snapshot, not from the active registry row.

### Trace Field Runtime Rules

Required field properties:
- `field_code`
- `label`
- `data_type`

Supported `data_type` values:
- `text`
- `number`
- `date`
- `time`
- `timestamp`
- `bool`
- `select`
- `json`

Optional field properties:
- `uom_code`
- `required`
- `min`
- `max`
- `precision`
- `allowed_values`
- `default_value`
- `placeholder`
- `source`
- `readonly`
- `display_width`
- `ui_control`

Date/time rules:
- `date` means date-only business date stored as `YYYY-MM-DD`
- `time` means time-only local business time
- `timestamp` means operational instant stored as `timestamptz`
- v1 business timezone is `Asia/Tokyo`
- do not parse date-only values through browser-local `Date`

### Material Requirement Timing And Condition Samples

Timed and conditional additions should be modeled in `material_requirements[].execution`, not hidden in instructions.

Example timed addition:

```json
{
  "material_requirements": [
    {
      "requirement_code": "HOP_ADDITION_60MIN",
      "requirement_name": "60 minute hop addition",
      "material_type": "HOP",
      "material_role": "bittering_hop",
      "qty": 1.5,
      "uom_code": "KG",
      "basis": "per_base",
      "attributes": [
        {
          "attribute_code": "ALPHA_ACID",
          "label": "Alpha acid",
          "data_type": "number",
          "value": 9.7,
          "uom_code": "PCT"
        }
      ],
      "planning": {
        "required": true,
        "reservation_mode": "planned"
      },
      "execution": {
        "action_type": "consume",
        "timing": {
          "mode": "before_step_end",
          "offset_sec": 3600
        },
        "condition": {
          "type": "always"
        },
        "operator_confirmation_required": true
      }
    }
  ]
}
```

Boil hop timing rules:
- Recipe sheets often express boil-hop timing as minutes remaining in the boil. In that convention, use `execution.timing.mode = "before_step_end"` with `offset_sec`.
- If a brewery expresses timing as elapsed time after boil start, use `execution.timing.mode = "after_step_start"` with `offset_sec`.
- Whirlpool temperature labels such as `78C WP` should attach the material requirement to the Whirlpool node and model `78 C` as that node's planned `PROCESS_TEMP` parameter.
- Dry-hop labels such as `DH` should attach the material requirement to the Fermentation node or to a Dry Hop child node if the recipe template later splits fermentation into child steps.

Example conditional adjustment:

```json
{
  "material_requirements": [
    {
      "requirement_code": "PH_ADJUSTMENT",
      "requirement_name": "pH adjustment",
      "material_type": "LACTIC_ACID",
      "material_role": "process_adjustment",
      "qty": 0.1,
      "uom_code": "L",
      "basis": "operator_entered",
      "planning": {
        "required": false,
        "reservation_mode": "none"
      },
      "execution": {
        "action_type": "consume",
        "timing": {
          "mode": "after_observation",
          "source_template_code": "DAILY_PROCESS_OBSERVATION",
          "source_field_code": "ph",
          "row_selector": "latest"
        },
        "condition": {
          "type": "field_greater_than",
          "value": 5.6
        },
        "operator_confirmation_required": true,
        "requires_reason": true
      }
    }
  ]
}
```

### Craft Beer Recipe Sheet Mapping

The paper recipe sheet style shown in brewery recipes maps into the design as follows:

| Sheet Section | Example | JSON Destination |
| --- | --- | --- |
| Header | recipe name, style | `recipe_info.name`, `recipe_info.style` |
| Target row | 1st wort, OG, FG, SRM, IBU, ABV | `quality.target_metrics[]` |
| Malt table | malt name, kg, percentage | process-node `material_requirements[]`, with kg as `qty` and percentage as an attribute such as `GRIST_PERCENT` |
| Malt:Water | mash ratio | Mashing or Mash In `parameters[]` such as `MASH_RATIO` |
| Water table | mashing, under-plate, sparge water | process-node `material_requirements[]` on Mash In, Lautering, or Sparge-related nodes |
| Adjustment water | CaSO4, CaCl2, MgSO4, acids, other additions | `material_requirements[]` with `material_role = "water_adjustment"` or `process_adjustment` |
| Hop table | hop name, AA, grams, timing | `material_requirements[]`; AA is an attribute, grams are `qty`, timing is `execution.timing` |
| Mashing table | mash step temperature and minutes | process-node `parameters[]` on Mash In and Saccharification nodes |
| Boiling table | boil time | Boiling node `PROCESS_TIME` parameter |
| Pre/Post boiling | amount and Plato | Boiling node `quality_checks[]` |
| Yeast | yeast name and amount | Fermentation node `material_requirements[]` |
| Fermentation program | temperature, Plato trigger, dry-hop method/time | Fermentation node `parameters[]` in the first implementation |
| Fermentation memo | free text note | node `description` or a memo field in a data-capture template |
| GV | recipe-specific target or calculation | `quality.target_metrics[]` when the business meaning is defined |

### Execution Behavior

For the first implementation, only `execution.action_type = "consume"` should post inventory consumption. Other action types can remain planning/display metadata until the execution model is ready.

Do not implement a general-purpose expression engine in the first slice. Expressions are hard to validate, hard to audit, and can become unsafe. If expression support is needed later, it should use a restricted rule DSL with server-side validation and versioned snapshots.

At batch release:
- snapshot `material_requirements[]` into the released step
- optionally create planned material rows from `material_requirements[].planning`
- do not create actual consumption rows yet

At execution:
- show due material requirements with executable actions in the step workspace
- require operator confirmation before posting inventory
- record actual lot, actual quantity, timestamp, operator, and reason/deviation if needed
- keep the original material requirement definition in snapshot JSON for audit

## Validation Layers

Validation should be layered:

1. Registry spec validation
- `registry_def.spec` is a JSON object
- required template fields exist
- `def_key` matches table constraint

2. JSON Schema validation
- validate `recipe_body_v2`
- validate embedded step template definition shape
- validate embedded data-capture template definition shape

3. Reference validation
- material type codes exist
- equipment type codes exist
- UOM codes are compatible
- active `recipe_body_v2` schema accepts every field emitted by template copy
- local `step_template_code` values exist in `definitions.step_templates[]`
- local `data_capture_template_codes[]` values exist in the selected `batch_template.spec.data_capture_templates[]`
- custom executable-node `data_capture_templates[]` satisfy the active recipe schema

4. Semantic validation
- process node IDs are unique within recipe version
- executable node codes are unique within recipe version
- `quality.target_metrics[].metric_code` is unique within one recipe version
- `material_requirements[].requirement_code` is unique within one process node and one released step
- `material_requirements[].attributes[].attribute_code` is unique within one material requirement
- `quality_checks[].check_code` is unique within one process node and one released step
- `data_capture_templates[].template_code` is unique within one process node and one released step
- `definitions.step_templates[].template_code` values are unique within one `recipe_template` record
- `batch_template.spec.data_capture_templates[].template_code` values are unique within one `batch_template` record
- `data_capture_template_codes[]` and `data_capture_templates[]` do not contain unresolved conflicts for the same `template_code`
- `data_capture_templates[].fields[].field_code` values are unique within each template
- custom template and field codes are stable non-empty ASCII codes
- `select` fields contain non-empty unique `allowed_values` entries
- custom material/lot/consumption confirmation fields are rejected; those belong to material requirements and actual-material execution
- executable nodes are leaves in the first implementation
- group nodes do not create execution rows unless explicitly configured
- required data-capture templates have required fields
- material requirement execution conditions reference existing fields/templates
- `after_observation` material requirements include a valid `source_template_code`, `source_field_code`, `row_selector`, and aggregation when required
- `after_observation.source_template_code` references a data-capture template on the same process node/released step
- material requirement execution does not use `execution.condition.field_code` in the first implementation
- material planning and execution must not create duplicate planned/actual inventory rows for the same requirement
- numeric target metrics, material attributes, parameters, and quality checks carry `uom_code` when the value has a unit

5. Release validation
- recipe version is approved
- executable leaves can be flattened
- required equipment/material definitions resolve
- step snapshots are self-contained

6. Completion validation
- required parameters captured
- required trace rows exist if promoted to blocking behavior
- required material requirements with executable actions are confirmed or skipped with approved reason

## UI Strategy

### Recipe Template Selection

Recipe creation should allow:
- select industry template
- preview process tree
- copy template into a new recipe version
- then edit recipe-specific materials, parameters, equipment, and data-capture templates

The UI must make it clear that editing a recipe version edits the copied recipe document, not the system template.

### Step Editor

The step editor should expose:
- basic step fields
- material requirement definitions
- equipment requirements
- parameter definitions
- trace/data-capture templates
- material requirement timing/condition behavior

For `recipe_body_v2`, editing should target process tree nodes. `flow.steps[]` remains generated compatibility data.

Trace authoring in the step editor has two modes:
- reusable-template selection:
  - options come from the recipe's effective `batch_template`, resolved from the recipe's batch-template key/default by the same rule used during release
  - selected values persist as `data_capture_template_codes[]`
- custom field authoring:
  - template metadata and ordered field rows persist as full `data_capture_templates[]`
  - new definitions receive system-managed `template_version = 1` and the recipe/business timezone
  - `select` choices persist as `allowed_values[]`; numeric fields may define `min`, `max`, and `precision`
  - initial field types are `text`, `number`, `date`, `time`, `timestamp`, `bool`, and `select`
  - `json` remains hidden until the execution workspace has a dedicated JSON control

The editor shows a read-only field preview for reusable templates and editable rows only for custom templates. It must not offer `MATERIAL_ACTION_CONFIRMATION` as a trace authoring option because material-action confirmation is canonical on actual-material rows.

Batch Edit reuses the same full process-step definition page source rather than maintaining a reduced add-step form. In batch-manual-create mode, the page persists the complete definition atomically through `public.batch_step_manual_create`, then navigates to `工程実行` so definition entry and actual-result entry remain separate phases.

### Execution Workspace

The batch step workspace should show:
- instructions
- planned parameters
- material requirements due now or upcoming
- trace/data-capture tabs
- material actuals and lot selections
- equipment assignment
- deviations/reasons

Observation rows should render like a small worksheet table when the template uses repeated rows.

## Storage Recommendation For Trace Rows

Do not store repeated trace rows only in `mes.batch_step.actual_params`.

When implemented, use an additive execution table such as `mes.batch_step_observation` with:
- `batch_id`
- `batch_step_id`
- `template_code`
- `row_no`
- `business_date`
- `observed_at`
- `values_json`
- `snapshot_json`
- audit columns

This keeps repeated data queryable and avoids unbounded JSON mutation inside a step row.

## Rollout Plan

### Phase 1: Documentation And Schema
- Add this grand design.
- Extend `recipe_body_v2` schema to include:
  - `step_type`
  - `description`
  - `duration_sec`
  - `data_capture_templates`
  - `data_capture_template_codes`
  - `material_requirements`
  - `completion_rules`
- Add registry seed docs for template kinds.
- Keep `definitions.step_templates[].ui_hints` and `definitions.step_templates[].extensions` template-only unless a later schema update explicitly allows copying them into recipe nodes.

### Phase 2: Registry Seeds
- Seed `recipe_schema = recipe_body_v2`.
- Seed one `recipe_template = craft_beer_process_v1` record containing:
  - process tree
  - embedded step template definitions
  - embedded data-capture template definitions
- The concrete craft beer template seed lives at `DB/dml/registry_def/craft_beer_recipe_template_v1.sql`.

### Phase 3: Recipe Authoring
- Add template selection to recipe creation.
- Copy template content into `mst_recipe_version.recipe_body_json`.
- Resolve local `step_template_code` into concrete recipe-node fields before or during approval.
- Resolve local `data_capture_template_codes[]` into concrete batch-step snapshot fields during batch release from the selected batch template.
- Add step-level custom trace-field authoring backed by executable-node `data_capture_templates[]`.
- Preserve both trace arrays in `convertStepsToProcessTree()` and `buildCompatibilityStepsFromProcessTree()`.
- Make the execution workspace consume `allowed_values[]` when rendering custom `select` trace fields.
- Keep `flow.process_tree[]` canonical.
- Generate `flow.steps[]` from executable leaves.
- Do not enable template copy until the active `recipe_body_v2` schema accepts the new process-node fields.

### Phase 4: Release Snapshot
- Resolve local template codes no later than recipe-version approval.
- Release snapshots step templates, data-capture templates, and material requirements from the approved recipe/version snapshot into released `mes.batch_step`.
- Keep group nodes as hierarchy/context only.

### Phase 5: Execution Capture
- Add observation storage/RPCs.
- Add material requirement confirmation UI.
- Add server-side validation before inventory posting.
- Add completion readiness warnings, then promote selected rules to blocking validation.

## Open Questions

- Should fermentation remain one executable step, or become a group with primary fermentation, rest, crash cooling, and conditioning child steps?
- Should `Name` in trace rows be free text, linked user, or both?
- Should trace row corrections be append-only, soft delete, or normal edit with audit log?
- Which material requirement execution action types should post inventory in the first runtime slice?
- Should tenant-specific templates inherit from system templates by copy only, or keep an explicit `extends_def_key` relationship?

## Recommended First Implementation Boundary

First runtime slice should be conservative:
- registry seeds only for craft beer template and a generic daily process observation template
- recipe creation can copy from template
- step editor can display and edit copied template fields
- step editor can select reusable trace templates and edit recipe-step custom trace fields
- release snapshots template definitions into batch steps
- no general expression engine
- only operator-confirmed material requirement execution can post inventory
- trace rows are stored in a dedicated observation table, not inside actual params

This gives craft beer the needed process detail while keeping the core design usable for other process industries.
