# public.inventory_reconciliation_get

## Purpose
- Report projection-versus-ledger inventory drift before enabling the movement-led Phase 2 read model.
- Provide exact lot/site/equipment/UOM positions for explicit operator remediation.

## Signature
```sql
public.inventory_reconciliation_get(p_filter jsonb default '{}'::jsonb) returns jsonb
public.inventory_reconciliation_preview(p_filter jsonb default '{}'::jsonb) returns jsonb
public.inventory_reconciliation_execute(p_doc jsonb) returns jsonb
```

## Inputs
- `lot_id`: optional lot UUID.
- `site_id`: optional site UUID.
- `limit`: optional result limit from 1 to 5000; defaults to 500.

## Security and Behavior
- Requires tenant-admin context.
- Compares aggregated `inv_inventory` rows with posted movement-line deltas using null-safe equipment identity.
- Movement deltas use only inventory-counting sites. A void original remains ledger-effective only when it names an existing posted reversal, allowing the original and inverse to net correctly.
- Side identity uses canonical metadata first, then legacy loss/rollback keys and `lot_edge` lineage.
- Returns `reconciled`, `mismatch_count`, mismatch totals, and detailed rows.
- Does not mutate inventory.
- `public.inventory_cutover_assert_reconciled()` raises `INVRC409` when the tenant still has mismatches.
- `inventory_reconciliation_preview` normalizes the lot/site filter, requires the complete result to fit within 5000 rows, and returns a deterministic SHA-256 `preview_hash`.
- `inventory_reconciliation_execute` requires `filter`, `preview_hash`, `request_key`, and `reason`.
- Execution takes an idempotency advisory lock, locks affected lots/projection rows, recomputes the preview, and rejects stale hashes.
- Execution posts one-sided `adjustment` movements for the exact reviewed differences. It does not update `lot` or `inv_inventory` and does not rewrite the original historical movements.
- Replaying the same request key/hash/reason returns the original movement IDs without another adjustment.

## Command Errors
- `INVRC101`: request/filter is not a JSON object.
- `INVRC102`: more than 5000 positions require a narrower filter.
- `INVRC103`: required execution fields are missing.
- `INVRC104`: preview hash is stale.
- `INVRC105`: request key was reused with a different payload.
- `INVRC106`: preview has no mismatches.
- `INVRC107`: a reviewed row has invalid lot/quantity data.
- `INVRC108`: posted adjustments did not clear the reviewed filter.

## Versions
- `inventory_reconciliation_get(jsonb)`: `{"version":2}`
- `inventory_cutover_assert_reconciled()`: `{"version":2}`
- `inventory_reconciliation_preview(jsonb)`: `{"version":1}`
- `inventory_reconciliation_execute(jsonb)`: `{"version":1}`
