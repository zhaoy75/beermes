# Current Task

## Goal
- Implement the `サイト管理` changes:
  - drag-and-drop site tree editing
  - site delete behavior that chooses physical delete, logical delete, or blocked error based on references

## Scope
- Add table support for auditable logical site deletion.
- Add transactional backend RPCs for delete preview, delete/archive execution, and tree reorder.
- Update the Site Management UI to use those RPCs.
- Add an include-inactive switch so logically deleted sites can be inspected.
- Keep changes scoped to Site Management and required shared locale/DB artifacts.

## Non-Goals
- Do not change unrelated alcohol type behavior.
- Do not change batch, lot, movement, or tax-report workflow behavior outside the site delete reference checks.
- Do not add a generic master-data archive framework.
- Do not change tenant membership permissions beyond existing RLS/RPC tenant checks.

## Affected Files
- `specs/current-task.md`
- `docs/UI/master/mst_site.md`
- `DB/ddl/mst_site.sql`
- `DB/function/96_public.site_master_operations.sql`
- `beeradmin_tail/src/views/Pages/SiteMaster.vue`
- `beeradmin_tail/src/views/Pages/components/SiteTreeNode.vue`
- `beeradmin_tail/src/locales/ja.json`
- `beeradmin_tail/src/locales/en.json`

## Data Model / API Changes
- `mst_sites.active` is normalized to `not null default true`.
- `mst_sites` logical delete audit columns are added:
  - `deactivated_at timestamptz`
  - `deactivated_by uuid`
  - `deactivation_reason text`
- `mst_sites` validation constraints are added for:
  - `node_kind in ('LOCATION', 'SITE')`
  - `owner_type in ('OWN', 'OUTSIDE')`
- Site tree indexes are added for tenant/parent/sort and tenant/active/parent/sort access.
- Added backend functions:
  - `public._site_delete_plan(p_site_id uuid) returns jsonb`
  - `public.site_delete_preview(p_site_id uuid) returns jsonb`
  - `public.site_archive_or_delete(p_site_id uuid, p_reason text default null) returns jsonb`
  - `public.site_tree_reorder(p_doc jsonb) returns jsonb`
- New stored functions include matching version comments per `docs/db/stored-function-versioning.md`.
- Backend RPCs derive tenant identity from the authenticated session/JWT and do not accept tenant id from client input.

## Functional Rules
- Delete target is the selected site tree node and all descendants.
- Physical delete is allowed only when no FK/business references exist for target sites.
- Logical delete is allowed when references exist but all are historical/archived.
- Delete is blocked when active operational references exist, including:
  - active or non-zero lots
  - non-zero inventory
  - open movements
  - non-archived batches linked through `lot.batch_id`, `inv_movement_lines.batch_id`, or `inv_movement_lines.lot_id`
  - active tax reports linked through `tax_report_movement_refs -> inv_movements` or the referenced movement line lot
  - draft or approved tax batch corrections linked through affected reports or batches
- Historical references allow logical delete but prevent physical delete.
- Drag-and-drop updates `parent_site_id` and sibling `sort_order` atomically.
- Drag-and-drop rejects cycles and children under `SITE` nodes.
- Drag-and-drop RPC payload includes:
  - `move_site_id`
  - `drop_mode`: `inside`, `before`, or `after`
  - `target_site_id`, nullable only for virtual-root `inside` drops

## Implementation Notes
- `SiteMaster.vue` no longer directly deletes `mst_sites`.
- `authenticated` has direct `SELECT`, `INSERT`, and `UPDATE` on `mst_sites`; direct table `DELETE` is not granted to app roles.
- Delete button now calls `site_delete_preview`, shows a physical-delete or logical-delete confirmation, then calls `site_archive_or_delete`.
- Blocked delete shows localized blocker counts.
- Site tree nodes use native drag/drop events and send only move intent to `site_tree_reorder`.
- `site_tree_reorder` locks affected rows, validates target ownership and hierarchy, computes final sibling order, and writes deterministic `sort_order` values.
- Inactive sites are hidden by default and visible when `無効化済みを表示` / `Show inactive` is enabled.

## Validation Plan
- Completed:
  - `npm run type-check`
  - `npx eslint src/views/Pages/SiteMaster.vue src/views/Pages/components/SiteTreeNode.vue`
  - `git diff --check`
- Not run:
  - project-wide `npm run lint`, because it runs `eslint . --fix` and can rewrite unrelated files
  - DB execution against a live Supabase/PostgreSQL instance in this session

## Final Decisions
- Implemented auditable logical delete using `mst_sites.active = false` plus `deactivated_at`, `deactivated_by`, and `deactivation_reason`.
- Implemented transactional backend RPCs for delete preview, delete/archive execution, and tree reorder.
- Kept reference classification in the backend so the frontend does not need to inspect transaction tables.
- Kept physical delete available only when the preview finds no references.
- Kept logical delete available for historical references.
- Kept active blockers as hard stop errors.
- Implemented native drag/drop in the recursive site tree without adding a new UI dependency.
