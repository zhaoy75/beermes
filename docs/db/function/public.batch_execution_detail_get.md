# public.batch_execution_detail_get

## Purpose
- Provide an additive read model for batch execution details.
- Avoid changing the existing `public.batch_get_detail` return payload.

## Signature
```sql
public.batch_execution_detail_get(
  p_batch_id uuid
) returns jsonb
```

## Output
- `batch`: `public.mes_batches` row as JSON.
- `steps`: ordered `mes.batch_step` rows with lightweight counts.
- `relations`: current batch relation rows.
- `inventory_movements`: posted inventory movement headers linked by batch or batch-step metadata.
- `execution_summary`: aggregate step/equipment/material/quality/deviation counts.
- For tree-released recipes, each step row should expose hierarchy metadata already stored in:
  - `planned_params.hierarchy`
  - `snapshot_json.hierarchy`
- Optional future output:
  - `process_tree_summary`: derived grouped status for display only.

## Security / Validation
- Allow authenticated tenant users and derive the tenant server-side with `public._assert_tenant()`.
- Never accept a client-provided tenant id.
- Return only rows belonging to the current tenant.
- Raise if the batch is not found.

## Compatibility
- Read-only additive function. Does not replace `public.batch_get_detail`.
- Does not require nested process tables.
- Group node status must be derived from executable `mes.batch_step` rows, not stored independently.
