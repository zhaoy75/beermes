# public.recipe_process_tree_preview

## Purpose
- Validate a nested recipe process tree before batch release.
- Return the flattened executable-step preview without writing business rows.
- Keep tree validation separate from current flat release functions.

## Signature
```sql
public.recipe_process_tree_preview(
  p_recipe_version_id uuid
) returns jsonb
```

## Inputs
- `p_recipe_version_id`: required `mes.mst_recipe_version.id`.

## Security / Validation
- Derive tenant server-side.
- Validate the recipe version belongs to the current tenant.
- While the feature is hidden, require the same gated tenant-admin authority as other unreleased recipe execution RPCs.
- This is the hidden-validation authorization contract.
- If recipe preview is promoted to ordinary tenant users, this spec and SQL implementation must be updated together with an explicit permission decision.
- Reject non-object `recipe_body_json`.
- Require `recipe_body_json.flow.process_tree` to be an array for tree preview.

## Tree Validation
- Every node must have:
  - `node_id`
  - `node_code`
  - `node_name`
  - `node_type`
  - `sequence`
  - `execution_mode`
- Sibling `node_code` values must be unique.
- `node_id` values must be unique across the recipe version.
- Executable node codes must be unique across the recipe version.
- Executable nodes should not have children in the first implementation.
- Empty group nodes are warnings in draft preview and release-blocking errors unless `allow_empty = true`.
- Dependencies must not contain cycles.
- Dependencies should resolve to executable nodes or be expanded to executable descendants.

## Output
- `recipe_version_id`
- `schema_version`
- `version_status`
- `has_process_tree`
- `node_count`
- `executable_steps`
  - generated `step_no`
  - `node_id`
  - `step_code`
  - `step_name`
  - `step_type`
  - `path`
  - `path_names`
  - `display_sequence`
  - `hierarchy`
  - `source_node`
- `warnings`
- `errors`
- `can_release`

## Error Contract
- Raised exceptions:
  - `RPTP001`: recipe version id is required.
  - `RPTP002`: recipe version was not found for the current tenant.
  - `RPTP003`: `recipe_body_json` is not an object.
  - `RPTP004`: `flow.process_tree` is missing or not an array.
- Returned validation error codes:
  - `RPTP010`: required node field missing.
  - `RPTP011`: duplicate `node_id`.
  - `RPTP012`: duplicate sibling `node_code`.
  - `RPTP013`: duplicate executable `node_code`.
  - `RPTP014`: executable node has children.
  - `RPTP015`: no executable leaf exists.
  - `RPTP016`: dependency shape or relation type invalid.
  - `RPTP017`: dependency endpoint is not executable.
  - `RPTP018`: dependency cycle.
  - `RPTP019`: empty group node.
  - `RPTP020`: invalid sequence.
  - `RPTP022`: `children` is not an array.
  - `RPTP023`: invalid `execution_mode`.
  - `RPTP024`: `material_requirements` is not an array.
  - `RPTP025`: duplicate material `requirement_code` within one process node.
  - `RPTP026`: material requirement is missing required fields.
  - `RPTP027`: `data_capture_templates` or `data_capture_template_codes` has an invalid shape.
  - `RPTP028`: duplicate quality-check `check_code` within one process node.
  - `RPTP029`: material requirement quantity is not a non-negative JSON number.

## Side Effects
- None.
- This function is read-only except for normal PostgreSQL function execution metadata.

## Compatibility
- Does not replace `public.create_batch_from_recipe`.
- Does not write `mes.batch_step`.
- Flat `recipe_body_v1` recipes should continue using the current flat release path.
