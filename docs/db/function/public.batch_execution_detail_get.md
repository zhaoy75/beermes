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
- Require tenant-admin authority with `public._assert_tenant_admin()` and derive tenant server-side.
- Reject normal authenticated tenant users while the execution summary remains hidden.
- This is the hidden-validation authorization contract.
- If the execution summary is promoted to ordinary tenant users, this spec and SQL implementation must be updated together with an explicit permission decision.
- Return only rows belonging to the current tenant.
- Raise if the batch is not found.

## Compatibility
- Read-only additive function. Does not replace `public.batch_get_detail`.
- Does not require nested process tables.
- Group node status must be derived from executable `mes.batch_step` rows, not stored independently.
