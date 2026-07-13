# public.create_batch_from_recipe_release

## Purpose
- Provide an additive batch creation wrapper for released recipe execution.
- Preserve the current `public.create_batch_from_recipe` compatibility contract.
- Handle flat `recipe_body_v1` / `flow.steps[]` release only unless a later task explicitly routes tree recipes elsewhere.

## Signature
```sql
public.create_batch_from_recipe_release(
  p_doc jsonb
) returns jsonb
```

## Inputs
- `p_doc.recipe_id`: required MES recipe id.
- `p_doc.batch_code`: required batch code.
- `p_doc.planned_start`: optional timestamp.
- `p_doc.process_version`: optional recipe version number.
- `p_doc.notes`: optional notes.
- `p_doc.allow_draft`: optional boolean, default `false`.
- `p_doc.manufacturing_site_id`: optional active tenant site; `source_site_id` is accepted as a compatibility alias.

## Security / Validation
- Allow authenticated tenant users to create a batch from an approved recipe and derive tenant server-side with `public._assert_tenant()`.
- Require tenant-admin authority when `allow_draft = true`.
- Never accept a client-provided tenant id.
- Validate recipe belongs to tenant.
- By default require selected recipe version to be `approved`.
- Lock the selected recipe header/version for the transaction and delegate with its validated `version_no`; do not let the legacy release function re-resolve a different current version.
- Validate the selected manufacturing/source site belongs to the tenant and is active.
- If `allow_draft = true`, allow draft/current-version workflows only for tenant-admin validation use.

## Side Effects
- Calls the existing `public.create_batch_from_recipe` with server-derived tenant id.
- Passes the exact validated recipe version number to the compatibility function.
- Sets first created step to `ready` and later `open` steps remain `open`.
- Optionally sets batch status to `ready` when a recipe-backed batch has steps.
- Persists the selected site in `mes_batches.manufacturing_site_id` and mirrors it to the compatible batch-meta site keys.
- When recipe material inputs include a resolvable concrete material reference, the delegated release stores `material_id`, `material_code`, `material_name`, and `material_type_code` in `mes.batch_material_plan.requirement_json` and `snapshot_json`.
- `mes.batch_material_plan.material_type_id` remains populated for compatibility filtering; the concrete material identity is carried in the JSON snapshot because the plan table has no `material_id` column.

## Compatibility
- Additive wrapper. Existing batch creation function remains signature-compatible.
- For nested `recipe_body_v2` recipes with `flow.process_tree[]`, use `public.create_batch_from_recipe_tree_release` instead of this flat wrapper.
- Do not silently flatten tree recipes inside this wrapper until that behavior is approved in a separate compatibility task.
