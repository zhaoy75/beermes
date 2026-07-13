# Equipment Operations Foundation Functions

## Purpose

Phase 1A provides the transactional safety boundary for equipment registration, lifecycle, condition, archive, and planned reservations. Physical inventory remains owned by posted movement lines; this API does not create another material ledger.

## Command Infrastructure

- `audit_internal.equipment_command_receipt` owns idempotent command replay with unique `(tenant_id, command_code, request_key)`.
- `_equipment_command_begin` serializes a request key, rejects payload reuse, and returns a prior successful result.
- `_equipment_command_finish` stores the successful result and entity reference.
- `_equipment_operation_lock` locks distinct equipment rows in UUID order. Later equipment writers must adopt this same lock boundary before the direct-DML cutover.
- Assignment saves, equipment material-position locks, and process-output destination posting now use the same equipment-row lock before final state validation. Active material allocations are lifecycle blockers.
- Internal helpers are revoked from browser roles.

Command results, state events, and business-audit entries reference the same receipt. SQL errors roll the receipt back with the command; only successful commands become replayable.

## Equipment Master Commands

- `equipment_master_save(jsonb)` atomically creates/updates the base row and tank profile.
- `equipment_master_legacy_review_preview(uuid)` reports quarantine blockers.
- `equipment_master_legacy_review_resolve(uuid,jsonb)` requires a fresh preview hash and records the reviewed decommissioned/retired mapping before normal lifecycle use.
- `equipment_master_transition_lifecycle(uuid,jsonb)` supports activate, decommission, and retire.
- `equipment_master_change_condition(uuid,jsonb)` changes operational condition.
- `equipment_master_archive_preview(uuid)` returns blockers without mutation.
- `equipment_master_archive(uuid,jsonb)` archives an unused draft without physical deletion.

Updates require `expected_row_version`. Equipment UUID is the identity; `equipment_code` is a non-unique display/business code and remains immutable for an existing equipment row. Site/type/kind changes are rejected after stock, reservation, assignment, or movement history exists. Calibration points must be numeric, non-negative, depth-strictly-increasing, and volume-non-decreasing.

For an existing tank, capacity UOM cannot change after material history. Capacity or working-volume reduction is rejected when the resulting canonical-mL limit would be below current positive contents.

## Reservation Commands

- `equipment_reservation_preview(jsonb)` returns `can_save` and structured blockers.
- `equipment_reservation_save(jsonb)` creates a draft or updates an editable row without changing status.
- `equipment_reservation_reserve(uuid,jsonb)` moves `draft -> reserved`.
- `equipment_reservation_confirm(uuid,jsonb)` moves `reserved -> confirmed`.
- `equipment_reservation_cancel(uuid,jsonb)` moves an active planned reservation to `cancelled` and records actor/time/reason.

Reservation commands allow authenticated tenant users. They derive tenant and actor server-side, use the shared equipment lock, apply optimistic row versions, and validate half-open `[start,end)` overlaps against active exclusive reservations and `in_use` assignment intervals. An `assigned` row is a selection and does not occupy the actual timeline. Phase 1A treats active exclusive reservations as `reserved`, `confirmed`, or `in_progress`; drafts do not block another plan until reserved.

Multi-step batch reservations normalize selected step IDs into actual batch order and define adjacency by neighboring ordered batch rows. Sparse business numbering such as `10, 20, 30` is therefore consecutive; caller array order does not change the persisted first-step compatibility reference.

Batch-step assignment replacement allows authenticated tenant users as part of normal step execution, requires the parent step's `expected_row_version`, and validates actual-use windows as half-open `[start,end)`. Equipment master/profile/lifecycle/archive commands remain tenant-admin-only. Condition transitions away from `serviceable` reject equipment with positive projected inventory or an effective active material allocation; allocation release remains available through the lock-only cleanup path.

## Deployment Order

1. Apply audit command-receipt DDL.
2. Apply equipment lifecycle/state/location DDL.
3. Apply reservation version/cancellation DDL.
4. Apply `112_public.equipment_operations_foundation.sql`.
5. Deploy migrated Equipment Master and Schedule Board callers.
6. Run the rollback-only contract test.

Direct equipment-master/profile/reservation/assignment insert/update/delete is revoked from browser roles after the caller migration. Reads remain tenant-scoped through RLS.

## Versions and Permissions

Every function has a JSON version comment as required by the stored-function versioning rule. Public command wrappers are executable only by `authenticated` and `service_role`; internal helpers are executable only by `service_role` and security-definer owners.
