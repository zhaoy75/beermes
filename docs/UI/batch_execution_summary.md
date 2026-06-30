# Batch Execution Summary

## Purpose
- Show a read-only single-batch execution result summary.
- Keep detailed execution entry on `BatchStepExecution.vue`.
- Avoid changing the existing Batch Edit actual-yield, filling, packing, and relation flows.

## Entry Points
- Batch Edit page -> execution summary button.
- Direct route: `/batches/:batchId/execution-summary`.

## Users and Permissions
- While the execution summary is hidden:
  - requires development mode plus tenant-admin or release-gated validation access
  - normal tenant users must not see the route, menu entry, or action button
  - server-side tenant and authorization validation is handled by `public.batch_execution_detail_get`; the page must not rely on client-provided tenant ids
- After execution summary promotion:
  - authenticated tenant-user access is allowed only if the backend RPC permission is explicitly updated to match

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
  - hierarchy path when available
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
- Optional tree view:
  - group executable steps by `hierarchy.path_names`
  - show group headers for process/phase nodes
  - group rows are derived display rows only
  - group rows do not navigate to step execution

## Data Handling
- Read-only source:
  - `public.batch_execution_detail_get(p_batch_id uuid)`
- The page does not write execution data.
- The page does not call direct `mes` schema table reads.
- Hierarchy metadata source:
  - `steps[].planned_params.hierarchy`
  - fallback `steps[].snapshot_json.hierarchy`

## Business Rules
- Show empty state when a batch has no released execution steps.
- Do not expose this page when development mode routing is disabled.
- Step detail navigation remains routed to `/batches/:batchId/step/:stepId`, which is also development-mode gated.
- For tree-released recipes, group status is derived from child executable steps:
  - all executable children complete/skipped/cancelled -> complete
  - any executable child in progress -> in progress
  - any executable child hold or open deviation -> attention
  - no executable child started -> pending

## Validation
- Type-check and lint the new page.
- Verify route metadata includes `requiresDevelopmentMode: true`.
