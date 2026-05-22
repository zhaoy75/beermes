# `public._assert_live_batch_for_write(p_batch_id uuid) returns public.mes_batches`

## Purpose
- Shared guard for RPCs that attach inventory or MES history to a batch.
- Locks the batch row before the caller writes batch-linked history.
- Rejects writes to archived/cancelled batches.

## Rules
- Tenant is resolved by `public._assert_tenant()`.
- `p_batch_id` is required.
- The batch must exist in the current tenant.
- `archived_at` must be null.
- The function uses `for update`, so concurrent controlled cancellation and new batch-linked writes serialize on the batch row.

## Errors
- `BLB001`: batch id is required.
- `BLB002`: batch not found.
- `BLB003`: archived batch cannot accept new history.
