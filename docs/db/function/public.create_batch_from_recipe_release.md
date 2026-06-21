# public.create_batch_from_recipe_release

## Purpose
- Provide an additive batch creation wrapper for released recipe execution.
- Preserve the current `public.create_batch_from_recipe` compatibility contract.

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
- Validate recipe belongs to tenant.
- By default require selected recipe version to be `approved`.
- If `allow_draft = true`, allow draft/current-version workflows only for gated validation use.

## Side Effects
- Calls the existing `public.create_batch_from_recipe` with server-derived tenant id.
- Sets first created step to `ready` and later `open` steps remain `open`.
- Optionally sets batch status to `ready` when a recipe-backed batch has steps.

## Compatibility
- Additive function. Existing batch creation function remains unchanged.
