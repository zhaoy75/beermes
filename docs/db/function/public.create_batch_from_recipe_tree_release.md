# public.create_batch_from_recipe_tree_release

## Purpose
- Release a nested recipe process tree into executable batch steps.
- Preserve current flat recipe release functions as compatibility contracts.
- Keep batch execution flat by creating one `mes.batch_step` row per executable leaf node.

## Signature
```sql
public.create_batch_from_recipe_tree_release(
  p_doc jsonb
) returns jsonb
```

## Inputs
- `p_doc.recipe_id`: required `mes.mst_recipe.id`.
- `p_doc.batch_code`: required batch code.
- `p_doc.planned_start`: optional timestamp.
- `p_doc.process_version`: optional recipe version number.
- `p_doc.notes`: optional notes.
- `p_doc.allow_draft`: optional boolean, default `false`, development-gated only.
- `p_doc.batch_template_key`: optional `registry_def(kind = 'batch_template').def_key` override for execution trace/data-capture resolution.
- `p_doc.manufacturing_site_id`: optional active tenant site; `source_site_id` is accepted as a compatibility alias.

## Security / Validation
- Allow authenticated tenant users to create a batch from an approved recipe.
- Derive tenant server-side with `public._assert_tenant()` and never accept a client-provided tenant id.
- Require tenant-admin authority when `allow_draft = true`.
- Validate recipe and selected recipe version belong to tenant.
- Require approved selected version unless `allow_draft = true` in a tenant-admin workflow.
- Validate `recipe_body_json.flow.process_tree[]` using the same rules as `public.recipe_process_tree_preview`.
- Reject release when preview has release-blocking errors.
- Validate the selected manufacturing/source site belongs to the tenant and is active.

## Release Behavior
- Insert `public.mes_batches` with the selected immutable recipe snapshot and canonical manufacturing/source site.
- Mirror the canonical site to compatible batch-meta site keys.
- Traverse `flow.process_tree[]` depth-first by `sequence`.
- Insert only executable leaf nodes into `mes.batch_step`.
- Generate dense integer `mes.batch_step.step_no` values for execution order.
- Preserve source executable `node_id` in each generated step snapshot and hierarchy metadata.
- Store dotted/tree display order separately in hierarchy metadata.
- Insert step-level material plans from executable-node `material_requirements[]` first.
- For step-level `material_requirements[]`, resolve concrete material identity from `material_id`, `material_code`, or material-code-shaped `material_type` when possible.
- Store resolved `material_id`, `material_code`, `material_name`, and `material_type_code` in `mes.batch_material_plan.requirement_json` and `snapshot_json` while continuing to populate `material_type_id` for compatibility filtering.
- Fall back to executable-node `material_inputs[]` for legacy v2 recipes.
- Snapshot `material_requirements[]` into `mes.batch_step.snapshot_json`.
- Derive legacy `material_inputs[]` and `material_outputs[]` snapshot fields from material requirements where needed for existing execution consumers.
- Resolve the batch template before creating executable steps:
  - explicit `p_doc.batch_template_key`
  - recipe body `batch_template_key`
  - recipe body `default_batch_template_key`
  - recipe body `batch_template_ref.def_key`
  - recipe body `execution.batch_template_key`
  - recipe body `recipe_info.batch_template_key`
  - craft-beer fallback `craft_beer_batch_execution_v1` when `recipe_info.industry_type = craft_beer`
- Resolve step trace/data-capture templates from:
  - executable-node `data_capture_template_codes[]`
  - matching `batch_template.spec.step_capture_rules[]`
  - legacy executable-node `data_capture_templates[]` only as migration fallback
- Validate selected batch template array fields before resolving steps:
  - `spec.data_capture_templates[]`
  - `spec.step_capture_rules[]`
  - `spec.step_capture_rules[].data_capture_template_codes[]`
- Reject release when a requested step `data_capture_template_codes[]` value is not found in the selected batch template.
- `step_capture_rules[].match.has_material_actions = true` applies only to non-`produce` material requirements that have execution metadata and can produce a planned material row.
- Copy resolved concrete trace templates into:
  - `mes.batch_step.planned_params.data_capture_templates`
  - `mes.batch_step.snapshot_json.data_capture_templates`
- Store the selected batch template key in:
  - `public.mes_batches.released_reference_json.batch_template_key`
  - `mes.batch_step.planned_params.batch_template_key`
  - `mes.batch_step.snapshot_json.batch_template_key`
- Use recipe-level material fallback only for material requirements not represented by executable nodes, matching current flat release behavior.
- Set first executable step to `ready` and later steps to `open`.

## Hierarchy Snapshot
- Store hierarchy metadata in:
  - `mes.batch_step.planned_params.hierarchy`
  - `mes.batch_step.snapshot_json.hierarchy`
  - `public.mes_batches.released_reference_json.process_tree_summary`
- Required hierarchy fields:
  - `node_id`
  - `path`
  - `path_names`
  - `display_sequence`
  - `depth`
  - `parent_node_code`
  - `root_node_code`

## Output
- `batch_id`
- `recipe_id`
- `recipe_version_id`
- `first_step_id`
- `step_count`
- `process_tree_summary`
- `warnings`

## Error Contract
- `CBTR001`: `p_doc` must be a JSON object.
- `CBTR002`: `recipe_id` is required or invalid.
- `CBTR003`: `batch_code` is required.
- `CBTR004`: selected recipe version was not found.
- `CBTR005`: selected recipe version must be approved unless `allow_draft = true`.
- `CBTR006`: process-tree validation failed; `DETAIL` contains the preview payload.
- `CBTR007`: `recipe_body_json` is not an object.
- `CBTR008`: `flow.process_tree` is missing or not an array.
- `CBTR024`: selected batch template was not found.
- `CBTR025`: selected batch template has an invalid registry definition.
- `CBTR026`: requested data capture template code was not found in the selected batch template.
- `CBTR029`: reusable and custom data-capture template codes conflict on the same step.
- `CBTR030`: `manufacturing_site_id` is invalid.
- `CBTR031`: manufacturing/source site is not an active site owned by the tenant.
- `CBTR020`: material requirement/input is missing material type.
- `CBTR021`: material requirement/input is missing UOM code.
- `CBTR022`: material type was not found.
- `CBTR023`: UOM code was not found.

## Compatibility
- Additive function.
- Does not change `public.create_batch_from_recipe`.
- Does not change `public.create_batch_from_recipe_release` unless a later task explicitly routes tree recipes through this function.
- Existing flat recipes continue using the flat release path.
