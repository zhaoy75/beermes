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

## Security / Validation
- Require tenant-admin authority with `public._assert_tenant_admin()` and derive tenant server-side.
- Reject normal authenticated tenant users while recipe-based release creation remains hidden.
- This is the hidden-validation authorization contract.
- If recipe-based release is promoted beyond tenant-admin users, this spec and SQL implementation must be updated together with an explicit permission decision.
- Validate recipe belongs to tenant.
- By default require selected recipe version to be `approved`.
- If `allow_draft = true`, allow draft/current-version workflows only for gated validation use.

## Side Effects
- Calls the existing `public.create_batch_from_recipe` with server-derived tenant id.
- Sets first created step to `ready` and later `open` steps remain `open`.
- Optionally sets batch status to `ready` when a recipe-backed batch has steps.
- When recipe material inputs include a resolvable concrete material reference, the delegated release stores `material_id`, `material_code`, `material_name`, and `material_type_code` in `mes.batch_material_plan.requirement_json` and `snapshot_json`.
- `mes.batch_material_plan.material_type_id` remains populated for compatibility filtering; the concrete material identity is carried in the JSON snapshot because the plan table has no `material_id` column.

## Compatibility
- Additive wrapper. Existing batch creation function remains signature-compatible.
- For nested `recipe_body_v2` recipes with `flow.process_tree[]`, use `public.create_batch_from_recipe_tree_release` instead of this flat wrapper.
- Do not silently flatten tree recipes inside this wrapper until that behavior is approved in a separate compatibility task.
