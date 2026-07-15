# public.batch_step_complete_backflush_release

## Purpose
- Add release-flow validation before existing backflush completion.
- Preserve existing `public.batch_step_complete_backflush` unchanged.

## Signature
```sql
public.batch_step_complete_backflush_release(
  p_batch_step_id uuid,
  p_patch jsonb default '{}'::jsonb
) returns jsonb
```

## Behavior
- Allows authenticated tenant users and derives tenant server-side with `public._assert_tenant()`.
- Never accepts a client-provided tenant id.
- Reads the current step and validates the patch payload.
- Requires `p_patch.expected_batch_row_version`, locks the parent batch, and rejects a stale batch version.
- Blocks completion when a required HACCP / CCP row has no result status.
- Blocks completion when required trace captures or fields are missing, or numeric trace constraints are violated.
- Delegates inventory posting and completion to `public.batch_step_complete_backflush` under the source-site stocktake guard.
- Stores the returned posted issue movement as the durable claim for every posted material actual and rejects partial or duplicate claim reservation.
- Applies the same terminal material-consumption completeness assertion as normal step completion.
- Returns the durable claims and current batch row version with the completion result.

## Version and Privileges

- Stored-function version 6 adds batch-row-version and durable issue-claim enforcement.
- Authenticated clients execute this release wrapper. The lower-level completion function is reserved for `service_role` so callers cannot bypass release checks.

## Non-Goals
- Does not define the failed critical-limit policy. That remains a business ambiguity.
- Does not define a new quantity allocation policy; allocation remains owned by the lower-level backflush implementation.
