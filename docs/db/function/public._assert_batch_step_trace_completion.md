# public._assert_batch_step_trace_completion

## Purpose
- Provide one internal validator for trace data when a batch step is completed.
- Keep normal completion and backflush completion under the same rules.

## Signature
```sql
public._assert_batch_step_trace_completion(
  p_snapshot_json jsonb,
  p_planned_params jsonb,
  p_actual_params jsonb
) returns void
```

## Behavior
- Resolves concrete trace templates from `snapshot_json`, falling back to `planned_params`.
- Requires a captured row for each template marked `required_for_completion`.
- Requires configured mandatory fields on captured rows.
- Validates numeric type, minimum, maximum, and decimal precision constraints.
- Raises `BSTC001`-`BSTC008` on invalid definitions or results.

## Security
- Internal helper; direct execution is revoked from `public`, `anon`, and `authenticated`.

## Version
- Version 1.
