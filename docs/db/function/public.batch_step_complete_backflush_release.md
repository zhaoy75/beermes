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
- Blocks completion when a required HACCP / CCP row has no result status.
- Blocks completion when required trace captures or fields are missing, or numeric trace constraints are violated.
- Delegates inventory posting and completion to existing `public.batch_step_complete_backflush`.

## Non-Goals
- Does not define the failed critical-limit policy. That remains a business ambiguity.
- Does not change existing backflush behavior for callers still using `public.batch_step_complete_backflush`.
