# Batch Execution Summary

## Purpose
- Show a read-only single-batch execution result summary.
- Keep detailed execution entry on `BatchStepExecution.vue`.
- Avoid changing the existing Batch Edit actual-yield, filling, packing, and relation flows.

## Entry Points
- Batch Edit page -> execution summary button.
- Direct route: `/batches/:batchId/execution-summary`.

## Users and Permissions
- Requires authenticated tenant user.
- Requires development mode because recipe execution features are still hidden from normal users.
- Server-side tenant validation is handled by `public.batch_execution_detail_get`; the page must not rely on client-provided tenant ids.

## Page Layout
- Header:
  - page title
  - batch code
  - Back to batch button
- Summary cards:
  - batch status
  - progress
  - current step
  - open deviation count
  - equipment assignment count
  - material actual count
- Step table:
  - step no
  - step code
  - step name
  - status
  - started at
  - ended at
  - planned material count
  - actual material count
  - equipment assignment count
  - open deviation count
  - action to open step execution detail

## Data Handling
- Read-only source:
  - `public.batch_execution_detail_get(p_batch_id uuid)`
- The page does not write execution data.
- The page does not call direct `mes` schema table reads.

## Business Rules
- Show empty state when a batch has no released execution steps.
- Do not expose this page when development mode routing is disabled.
- Step detail navigation remains routed to `/batches/:batchId/step/:stepId`, which is also development-mode gated.

## Validation
- Type-check and lint the new page.
- Verify route metadata includes `requiresDevelopmentMode: true`.
