# Industry-Independent Process Materials and Observation Grand Design

## Goal
- Extend the MES recipe and batch execution design so it can support:
  - planned input/output materials on group process nodes
  - repeated execution observations such as daily fermentation readings
- Keep the core model industry-independent.
- Avoid making beer fermentation, daily logs, or brewery-specific columns hardcoded system concepts.

## Existing Architecture
- Recipe authoring can be hierarchical through `recipe_body_v2.flow.process_tree[]`.
- Batch execution remains flat:
  - only executable leaf nodes are released into `mes.batch_step`
  - group nodes organize the recipe and do not currently become executable rows
- Existing step execution supports:
  - step status
  - planned parameters
  - actual parameters
  - quality checks
  - planned material rows
  - actual material rows
  - equipment assignments
  - execution logs
  - deviations
- Existing design should be preserved:
  - `flow.steps[]` remains a generated compatibility view during migration
  - `mes.batch_step.step_no` remains dense and flat
  - hierarchy metadata is stored in JSON snapshots

## Design Principles
- Keep recipe structure industry-neutral.
- Treat brewing fermentation as one use case of generic repeated observation capture.
- Let group nodes describe planning context, but keep execution ownership explicit.
- Do not overload `mes.batch_step.actual_params` with large tabular time-series data.
- Keep date-only values and operational timestamps separate.
- Always preserve units with numeric values.
- Prefer additive JSON conventions and additive tables/RPCs before modifying existing production contracts.

## Feature 1: Group Node Materials and Outputs

### Problem
- Some real processes plan materials and outputs at phase/group level.
- Example:
  - `Mashing` owns all mash water and malt inputs
  - `Lautering` owns sweet wort output
  - `Fermentation` owns yeast and dry-hop additions
- The current first implementation says group nodes do not become executable `mes.batch_step` rows.
- Without a group-level material convention, users must attach every material to a leaf step even when the business plan belongs to the phase.

### Recommended Recipe JSON Contract
- Allow these arrays on any process node, including group nodes:
  - `material_inputs`
  - `material_outputs`
  - `equipment_requirements`
  - `parameters`
  - `quality_checks`
  - `data_capture_templates`
- For group nodes, these arrays describe planning context and inherited requirements.
- Group-node arrays must not by themselves imply a directly executable row.

Example:

```json
{
  "node_id": "node-mashing",
  "node_code": "MASHING",
  "node_name": "Mashing",
  "node_type": "phase",
  "sequence": 20,
  "execution_mode": "group",
  "material_inputs": [
    {
      "material_type": "WATER",
      "material_name": "Mashing water",
      "qty": 659,
      "uom_code": "L",
      "basis": "per_batch",
      "group_material_policy": "allocate_to_children"
    }
  ],
  "material_outputs": [
    {
      "output_material_type": "INTERMEDIATE_PRODUCT",
      "output_name": "Wort",
      "qty": 918,
      "uom_code": "L",
      "basis": "target",
      "group_output_policy": "reference_only"
    }
  ],
  "children": []
}
```

### Group Material Policies
- `reference_only`
  - Display on the group.
  - Do not create `mes.batch_material_plan` rows during release.
  - Useful for documentation and operator context.
- `copy_to_children`
  - Copy the full planned requirement to each selected child.
  - Only valid when child selection is explicit.
  - Risk: double counting unless carefully marked.
- `allocate_to_children`
  - Split planned quantity across children by allocation rules.
  - Requires `allocation_targets[]`.
  - Good for distributing water, ingredients, labor, or packaging materials.
- `issue_at_group_start`
  - Create a generated executable issue/check step at release.
  - Good when material is physically issued once for the phase.
  - The generated step must be visibly marked as system-generated.
- `batch_level`
  - Create planned material rows linked to the batch but not a batch step.
  - Requires `mes.batch_material_plan.batch_step_id` to remain nullable, which already matches the table shape.

Recommended first implementation:
- Support `reference_only` and `batch_level`.
- Add `allocate_to_children` later when UI allocation is designed.
- Defer `issue_at_group_start` until generated release steps have clear UX.

### Group Output Policies
- `reference_only`
  - Output target is visible on the group only.
- `post_from_child`
  - Child executable steps post the output.
- `batch_level`
  - Output is planned at batch level.
- `generated_posting_step`
  - Release creates a generated executable output-posting step.

Recommended first implementation:
- Support `reference_only`.
- Keep inventory posting from executable child steps.
- Add `batch_level` only if reporting requires group-level planned output totals.

### Release Behavior
- Release traverses process tree as today.
- Executable leaf nodes still become `mes.batch_step`.
- Group nodes do not become `mes.batch_step` unless a future policy explicitly creates a generated step.
- For each group material/output:
  - validate material type and UOM codes
  - snapshot the original group node data in `mes_batches.released_reference_json.group_materials`
  - optionally write batch-level `mes.batch_material_plan` rows when policy is `batch_level`
- Released executable steps should include inherited context in snapshots:
  - `snapshot_json.inherited_material_context[]`
  - `snapshot_json.inherited_output_context[]`
- Inherited context is display/reference data unless a selected policy says it creates plan rows.

### Validation Rules
- Group material/output rows must include:
  - material/output type or code
  - quantity when planned quantity is meaningful
  - `uom_code` when quantity is present
  - policy field when node is non-executable
- Reject release if:
  - policy is unsupported
  - quantity is negative
  - UOM code cannot be resolved
  - allocation policy is selected without allocation target rules
- Warn, but do not reject, when:
  - group has materials with `reference_only`
  - group output has no posting policy

## Feature 2: Repeated Observation Data Capture

### Problem
- Some execution data is a table of repeated rows, not a single parameter value.
- Example fermentation fields:
  - Date
  - Time
  - Sample
  - Tank Temp
  - Sample Temp
  - S.G.
  - Extract
  - pH
  - Name
  - Memo
- Similar patterns exist in other industries:
  - reactor hourly readings
  - cooking temperature logs
  - cleaning/sanitation checks
  - packaging line checks
  - environmental monitoring
  - QC sampling runs

### Recommended Recipe JSON Contract
- Add `data_capture_templates[]` to process nodes.
- A template defines a repeated row schema.
- Templates may be attached to executable nodes first.
- Group-node templates are allowed as planning definitions, but release must assign them to one or more executable steps or batch-level observation context.

Example:

```json
{
  "node_code": "FERMENTATION",
  "node_name": "Fermentation",
  "execution_mode": "executable",
  "data_capture_templates": [
    {
      "template_code": "DAILY_PROCESS_OBSERVATION",
      "template_name": "Daily fermentation log",
      "repeat_mode": "daily",
      "timezone": "Asia/Tokyo",
      "fields": [
        { "field_code": "business_date", "label": "Date", "data_type": "date", "required": true },
        { "field_code": "observed_time", "label": "Time", "data_type": "time", "required": true },
        { "field_code": "sample_volume", "label": "Sample", "data_type": "number", "uom_code": "L" },
        { "field_code": "tank_temp", "label": "Tank Temp", "data_type": "number", "uom_code": "C" },
        { "field_code": "sample_temp", "label": "Sample Temp", "data_type": "number", "uom_code": "C" },
        { "field_code": "sg", "label": "S.G.", "data_type": "number" },
        { "field_code": "extract", "label": "Extract", "data_type": "number", "uom_code": "P" },
        { "field_code": "ph", "label": "pH", "data_type": "number" },
        { "field_code": "operator_name", "label": "Name", "data_type": "text" },
        { "field_code": "memo", "label": "Memo", "data_type": "text" }
      ]
    }
  ]
}
```

### Template Fields
- Required template fields:
  - `template_code`
  - `template_name`
  - `fields[]`
- Optional template fields:
  - `repeat_mode`
  - `min_rows`
  - `max_rows`
  - `required_for_completion`
  - `timezone`
  - `sort_order`
  - `default_rows`
  - `industry_hint`
- Supported `repeat_mode` values:
  - `ad_hoc`
  - `daily`
  - `per_shift`
  - `hourly`
  - `per_sample`
  - `per_equipment`

### Field Contract
- Required field properties:
  - `field_code`
  - `label`
  - `data_type`
- Optional field properties:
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
- Supported `data_type` values:
  - `text`
  - `number`
  - `date`
  - `time`
  - `timestamp`
  - `bool`
  - `select`
  - `json`

### Batch Storage Recommendation
- Do not store repeated observations only inside `mes.batch_step.actual_params`.
- Add an additive table when implementing:

```sql
create table mes.batch_step_observation (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null default app_current_tenant_id(),
  batch_id uuid not null references public.mes_batches(id) on delete cascade,
  batch_step_id uuid not null references mes.batch_step(id) on delete cascade,
  template_code text not null,
  row_no integer not null,
  business_date date null,
  observed_at timestamptz null,
  values_json jsonb not null default '{}'::jsonb,
  snapshot_json jsonb not null default '{}'::jsonb,
  note text null,
  created_at timestamptz not null default now(),
  created_by uuid null,
  updated_at timestamptz not null default now(),
  updated_by uuid null
);
```

Recommended indexes:
- `(tenant_id, batch_step_id, template_code, row_no)`
- `(tenant_id, batch_id, template_code, business_date)`
- `(tenant_id, observed_at)`

Recommended constraints:
- `values_json` must be a JSON object.
- `snapshot_json` must be a JSON object.
- `row_no >= 1`.
- `business_date` and `observed_at` can both exist because they answer different questions.

### Date and Time Rules
- Date-only `Date` field:
  - store as `business_date` in `YYYY-MM-DD` semantics
  - interpret in `Asia/Tokyo` for v1
- Time-only `Time` field:
  - store in `values_json.observed_time` as `HH:mm` or `HH:mm:ss`
  - optionally combine with `business_date` to produce `observed_at`
- Full operational timestamp:
  - store in `observed_at` as `timestamptz`
  - convert from JST local date/time bounds
- Do not parse date-only values through browser-local `Date`.

### Quantity and UOM Rules
- Numeric values must remain numeric in JSON.
- Every numeric physical measurement should carry a field-level `uom_code` in the template or row snapshot.
- Beer volumes should follow existing durable rules:
  - calculation/output boundaries use mL where applicable
  - aggregate beer volumes display in L
- Observation values are measurements, not inventory quantities, unless a separate posting workflow converts them into movement lines.

## Release-Time Snapshot
- When a recipe is released into a batch:
  - copy each executable node's `data_capture_templates[]` into `mes.batch_step.snapshot_json.data_capture_templates`
  - optionally copy into `mes.batch_step.planned_params.data_capture_templates` for read-model convenience
  - if a group template is assigned to children, include origin metadata:
    - `source_node_id`
    - `source_node_code`
    - `source_path_names`
- Observation rows created during execution should snapshot the template field definitions used at that time.
- Editing the recipe later must not change released batch observation definitions.

## API Strategy

### Additive RPCs
- `public.batch_step_observation_get(p_batch_step_id uuid) returns jsonb`
  - returns templates and current rows for one step
  - enforces tenant and permission checks
- `public.batch_step_observation_save(p_batch_step_id uuid, p_template_code text, p_rows jsonb) returns jsonb`
  - validates row shape against the released template snapshot
  - replaces or upserts rows transactionally
  - derives tenant server-side
  - rejects writes to archived/deleted batches
- `public.batch_step_observation_append(p_batch_step_id uuid, p_template_code text, p_row jsonb) returns jsonb`
  - optional convenience endpoint for one-row entry

### Completion Integration
- `batch_step_save_execution` can remain unchanged initially.
- Before promotion, completion readiness UI can call a read model that checks:
  - required observation templates
  - `min_rows`
  - required fields in each row
- Later, server-side completion should block when:
  - `required_for_completion = true`
  - no rows exist
  - required fields are missing
  - invalid numeric/date values exist

## UI Strategy

### Recipe Editor
- Group nodes:
  - show materials/outputs as group planning context
  - require explicit policy for group-level material/output rows
  - show warning labels for `reference_only`
- Executable nodes:
  - keep existing material/input/output editors
  - add a `Data Capture` section for templates
- Template editor:
  - table of fields
  - field type selector
  - required toggle
  - UOM selector for numeric measurements
  - min/max controls for numeric fields
  - repeat mode selector

### Batch Step Execution
- Add an `Observations` tab or section.
- Render each released `data_capture_template` as a compact editable table.
- For the fermentation example, render columns:
  - Date
  - Time
  - Sample
  - Tank Temp
  - Sample Temp
  - S.G.
  - Extract
  - pH
  - Name
  - Memo
- Use date-only picker for `Date`.
- Use time input for `Time`.
- Use numeric inputs with visible unit labels for measurements.
- Support add row, duplicate row, delete row, and save.
- Do not force daily rows to be exactly one per calendar day unless the template says so.

### Batch Summary and Reports
- Summary pages should show:
  - observation row count per step
  - latest observed date/time
  - missing required observation warning
- Detailed reports can render observation templates as worksheet-like tables.
- Industry-specific exports can map template fields to workbook columns without changing the MES core model.

## Security and Audit
- Server derives tenant from JWT/context.
- Server validates:
  - batch belongs to tenant
  - step belongs to batch
  - selected template exists in the released step snapshot
  - field codes are allowed by the template
  - required fields and field data types
- Observation writes should record audit events if the audit-log policy classifies execution observations as business mutations.
- Avoid direct table grants for normal clients; use narrow RPCs.

## Reporting and Analytics
- `values_json` keeps the design flexible.
- If one observation field becomes heavily queried, add a generated read model or materialized projection later.
- Do not create columns for beer-only fields in the core table.
- Example future projections:
  - fermentation gravity trend
  - reactor temperature trend
  - packaging DO trend
  - cleaning verification history

## Migration and Rollout Plan

### Phase 1: JSON Convention Only
- Allow group node materials/outputs in recipe JSON.
- Allow `data_capture_templates[]` in recipe JSON.
- Keep UI hidden/development-gated.
- No DDL yet.

### Phase 2: Release Snapshot Support
- Update tree preview/release RPCs to validate and snapshot:
  - group-level material/output policies
  - data capture templates
- Preserve compatibility with flat recipes.

### Phase 3: Observation Table and RPCs
- Add `mes.batch_step_observation`.
- Add read/save RPCs.
- Add observations tab to batch step execution.

### Phase 4: Completion Rules and Reporting
- Add completion readiness checks.
- Add report/export support.
- Add optional projections for high-value fields.

## Open Decisions
- Should `batch_level` group material plans write `mes.batch_material_plan.batch_step_id = null`, or should a generated group issue step be preferred?
- Should group-level data-capture templates be assignable to all child executable steps, selected child steps, or batch-level observations?
- Should `Name` in observation rows be free text, linked to user, or both?
- Should observation row deletion be physical delete, soft delete, or append-only correction?
- Should required observation rows block completion immediately, or only after feature promotion?

## Recommended First Implementation
- Add recipe JSON support for:
  - group-node `material_inputs`
  - group-node `material_outputs`
  - executable-node `data_capture_templates`
- Support group material/output policy:
  - `reference_only`
  - `batch_level`
- Add `mes.batch_step_observation` and two RPCs:
  - get
  - save
- Add a generic observations tab in `BatchStepExecution`.
- Implement the fermentation daily log as a template seeded in the B0349 recipe, not as a hardcoded page.
