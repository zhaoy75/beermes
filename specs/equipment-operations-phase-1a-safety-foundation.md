# Equipment Operations Phase 1A Safety Foundation

## 1. Status And Relationship

This specification is the first runtime implementation slice of `specs/equipment-lifecycle-and-operations-grand-design.md`.

It hardens the current equipment master and reservation paths without introducing normalized requirement slots or actual usage sessions. The grand design remains authoritative for later phases.

## 2. Goals

- Make equipment base/profile save atomic.
- Separate durable lifecycle/condition/archive compatibility from caller-written legacy status.
- Make equipment reservation writes transactional, versioned, and concurrency-safe.
- Persist replayable successful command results.
- Establish one shared equipment-operation lock for later writers.
- Move current Vue writers to RPCs before a later privilege-revocation gate.

## 3. Non-Goals

- No actual usage-session model.
- No equipment-template revision/certification model.
- No stable output-post registry or output reversal.
- No emergency evacuation or scheduled relocation.
- No direct-table mutation remains for migrated equipment master/profile/reservation/assignment tables; unrelated table privileges are out of scope.
- No changes to the inventory ledger, material allocations, product movement, tax, or lot genealogy.

## 4. Current Source Problems Addressed

- `EquipmentMaster.vue` saves base equipment and tank profile through separate browser writes.
- Equipment maintenance/archive state is written directly to legacy columns.
- `EquipmentScheduleBoard.vue` inserts, updates, and deletes reservations directly.
- Existing equipment code uniqueness permits duplicate null-industry codes.
- Reservation writes rely on UI preflight plus the exclusion constraint but have no stable command result or optimistic row version.
- No command-level lock is shared between equipment master state and reservation changes.

## 5. Data Model

### 5.1 Command Receipt

Add `audit_internal.equipment_command_receipt`:

```text
id uuid primary key
tenant_id uuid not null
command_code text not null
request_key text not null
request_payload_hash text not null
result_json jsonb not null
primary_entity_type text null
primary_entity_id uuid null
created_at timestamptz not null
completed_at timestamptz not null
actor_user_id uuid null

unique (tenant_id, command_code, request_key)
```

Only security-definer helpers may read/write this table. Browser roles receive no table privileges.

Successful commands store the authoritative response in the same transaction as the state change. Same command/key/hash returns that response. Same command/key with a different hash raises a controlled conflict. Unexpected SQL errors roll back both state and receipt.

### 5.2 Equipment Compatibility Columns

Add to `public.mst_equipment`:

```text
asset_lifecycle_status draft | commissioned | active | decommissioned | retired
operational_condition serviceable | cleaning | maintenance | out_of_service
record_status active | archived
row_version bigint
legacy_state_review_required boolean
legacy_usage_unverified boolean
calibration_status not_configured | valid | invalid_legacy
archived_at timestamptz null
archived_by uuid null
archive_reason text null
```

Backfill:

| Legacy shape | New projection |
|---|---|
| active + available | active/serviceable |
| active + cleaning | active/cleaning |
| active + maintenance | active/maintenance |
| active + in_use | active/serviceable + legacy usage unverified |
| retired | retired/out_of_service |
| inactive/decommission date | decommissioned + legacy review required |

New rows created through the RPC start as active-record/draft-lifecycle/serviceable.

Legacy `is_active` and `equipment_status` remain compatibility projections. This slice stops the migrated UIs from writing them, but final table-write revocation is deferred.

### 5.3 Equipment History

Add:

- `mes.equipment_state_event` for lifecycle/condition/archive events.
- `mes.equipment_location_history` with non-overlapping `[valid_from, valid_to)` intervals.

This slice seeds one current location row and does not enable relocation commands.

### 5.4 Reservation Compatibility Columns

Add to `mes.equipment_reservation`:

```text
row_version bigint not null default 1
cancelled_at timestamptz null
cancelled_by uuid null
cancel_reason text null
```

The existing exclusion constraint remains authoritative for active exclusive `[start,end)` windows.

## 6. Shared Helpers

### 6.1 `public._equipment_operation_lock(uuid[])`

- Resolve only current-tenant equipment.
- Reject missing/cross-tenant IDs.
- Lock `mst_equipment` rows in stable UUID order with `FOR UPDATE`.
- Return the locked count.

All Phase-1A master and reservation commands use it before mutable-state validation.

### 6.2 Command Receipt Helpers

Internal helpers:

- normalize/hash the command payload through `jsonb::text`
- acquire a transaction advisory lock for tenant/command/request key
- return a prior stored result or validate that a new execution may continue
- store the final result

## 7. Command Contracts

Every write payload includes a nonblank `request_key`.

### 7.1 `public.equipment_master_save(jsonb)`

Payload:

```json
{
  "request_key": "uuid-or-compatible-key",
  "equipment_id": "uuid-or-null",
  "expected_row_version": 3,
  "equipment": {
    "equipment_code": "FV-01",
    "name_i18n": { "ja": "発酵タンク1" },
    "description": null,
    "equipment_type_id": "uuid-or-null",
    "equipment_kind": "tank",
    "site_id": "uuid",
    "sort_order": 10
  },
  "tank_profile": {
    "capacity_volume": 1000,
    "volume_uom": "L",
    "max_work_volume": 900,
    "max_work_uom": "L",
    "is_pressurized": false,
    "is_jacketed": true,
    "cip_supported": true,
    "tank_attr_doc": {},
    "calibration_table": {}
  }
}
```

Rules:

- Require tenant admin.
- Normalize code and enforce tenant-wide case-insensitive uniqueness.
- Validate site tenant and equipment-type domain/visibility.
- For tank kind, require a valid tank profile.
- For non-tank kind, remove an existing profile only when no stock/reservation/assignment/movement dependency exists.
- Validate capacity/UOM and calibration JSON shape.
- Update only with matching row version.
- Write base/profile/event/receipt atomically.

### 7.2 `public.equipment_master_change_condition(uuid, jsonb)`

- Require tenant admin.
- Accept `serviceable | cleaning | maintenance | out_of_service`.
- Reject operational changes for archived/draft/retired records except safe serviceable/out-of-service compatibility.
- Lock equipment and require expected row version.
- Project legacy `equipment_status`, increment row version, and append state event.

### 7.2A Legacy State Review

- `equipment_master_legacy_review_preview(uuid)` returns the quarantined projection and current blockers.
- `equipment_master_legacy_review_resolve(uuid,jsonb)` requires the fresh preview hash, a reviewed decommissioned/retired target, expected row version, reason, and request key.
- Positive stock, active reservations, or active assignments block resolution.
- Explicit activation from Equipment Master resolves a safe legacy inactive projection to decommissioned/serviceable before invoking the normal activation command.

### 7.3 `public.equipment_master_transition_lifecycle(uuid, jsonb)`

- `activate` moves draft/commissioned/decommissioned equipment to active after validation; draft activation records commissioning in the same command.
- `decommission` requires active equipment with no positive stock, active reservation, or active assignment.
- `retire` requires decommissioned, empty, unreserved equipment.
- Every transition requires expected row version, request key, and reason where operationally significant.

### 7.4 Archive Commands

- `equipment_master_archive_preview(uuid)` returns stock/reservation/assignment/movement/profile blockers.
- `equipment_master_archive(uuid, jsonb)` requires draft lifecycle, no blockers, expected row version, request key, and reason.
- Archive sets record status/actor/time/reason and compatibility `is_active = false`; it does not delete history.

### 7.4 Reservation Commands

- `equipment_reservation_preview(jsonb)` validates tenant/site/equipment/time/status overlap without writing.
- `equipment_reservation_save(jsonb)` creates draft or updates fields on an existing draft/reserved/confirmed row without changing its status.
- `equipment_reservation_reserve(uuid, jsonb)` transitions draft to reserved.
- `equipment_reservation_confirm(uuid, jsonb)` transitions reserved to confirmed.
- `equipment_reservation_cancel(uuid, jsonb)` terminally cancels draft/reserved/confirmed with reason.

Rules:

- Allow authenticated tenant users as normal equipment-scheduling operators.
- Continue deriving tenant and actor server-side; never accept a client-provided tenant id.
- Use fixed `timestamptz` values supplied by the JST-aware UI.
- Require `start_at < end_at` and active-record/active-lifecycle/serviceable equipment for batch reservations.
- Maintenance/CIP/manual-block allow the matching condition policy but still reject archived/retired equipment.
- Lock equipment before final overlap/state validation.
- Use expected row version for updates/transitions.
- Never hard-delete a reservation through the UI.

## 8. Frontend Changes

### 8.1 Equipment Master

- Keep current form/layout.
- Load row version and new component state.
- Save base/profile through `equipment_master_save` only.
- Maintenance dialog uses `equipment_master_change_condition`.
- The existing Active control invokes the separate lifecycle transition command after master save when the requested active state differs.
- Delete action becomes archive preview + archive command.
- Use stable request keys for one submission/retry.
- Reload authoritative rows after every command.

### 8.2 Equipment Schedule Board

- Keep existing direct read queries in Phase 1A.
- Drag/edit/create uses reservation save/transition commands; the save command performs final server-side planning validation.
- Delete action becomes cancellation with a localized default reason.
- Preserve the request key during an unchanged retry.
- Reload the board after authoritative command response.

## 9. Permissions And Deployment

- New write functions are security definer with safe search path and server-derived tenant/actor.
- Internal helpers are executable only by service role/function owner.
- Authenticated users may execute public wrappers; wrappers require tenant admin.
- Master/profile/reservation/assignment mutation privileges are revoked from browser roles after known callers are verified.
- Browser roles retain tenant-scoped reads; lower-level internal function execution remains revoked.

## 10. Validation

Database contracts cover:

- command same-key replay and changed-payload conflict
- cross-tenant equipment/site/type rejection
- normalized duplicate code rejection
- atomic base/profile failure rollback
- stale row version rejection
- condition projection and event history
- archive blockers and no hard delete
- reservation `[)` adjacency, overlap, transition, cancellation, and concurrency
- shared equipment-operation lock use
- stored-function version comments and grants

Frontend validation:

- focused ESLint on both changed views
- `npm run type-check`
- `npm run build`

## 11. Rollout And Rollback

1. Deploy additive DDL and functions.
2. Run backfill/contract checks.
3. Deploy Vue callers.
4. Verify command receipts and audit/state events.
5. Revoke direct master/profile/reservation/assignment DML after the command callers are deployed and verified in the same release gate.

Rollback keeps additive columns/history/receipts and restores old callers if needed. It does not delete audit evidence.

## 12. Acceptance Criteria

- Equipment base/profile save is one transaction.
- Current equipment master writes use RPCs and optimistic versions.
- Current schedule reservation writes use RPCs and cancellation instead of delete.
- Same command retry returns the original result.
- Conflicting reservation writes cannot pass final database validation.
- New equipment starts draft; the Active control can explicitly activate it through the lifecycle command after atomic master save.
- Existing operational equipment remains available through deterministic compatibility backfill.
- No inventory, lot, product, tax, or existing equipment-material behavior changes.

## 13. Final Implementation Decisions

- Duplicate normalized equipment codes stop the migration with a controlled preflight error; the migration never chooses a winner silently.
- Calibration backfill classifies structurally unsafe legacy documents without evaluating invalid array operations.
- Legacy inactive equipment is quarantined. Explicit activation first obtains a blocker/hash preview, records a reviewed decommissioned mapping, and then uses the normal activation transition.
- Decommission distinguishes active assignments from historical assignment rows; archive and structural master changes still consider all history.
- Reservation save never changes status. Forward transitions and cancellation are separate idempotent commands, and direct legacy cancellation receives compatibility audit fields while cancelled rows cannot reactivate.
- Reservation validation covers active exclusive reservations and active assignments using half-open intervals.

## 14. Validation Results

- Focused ESLint, Vue type-check, and production build passed.
- Static database checks confirmed 18 stored functions and 18 matching version comments, browser-role revocations for helpers, migrated caller RPC use, and no direct table mutation in the two changed pages.
- `git diff --check` and the trailing-whitespace scan passed.
- The rollback-only PostgreSQL equipment-operations and equipment-material contracts passed against local Supabase PostgreSQL.

## 15. Source-Review Remediation

The reviewed implementation must also satisfy these release gates:

- Browser roles retain equipment-master/profile/reservation/assignment SELECT only; insert/update/delete are command-only after the migrated callers deploy.
- Assignment and current equipment-material writers acquire `_equipment_operation_lock` before final equipment-state validation. Active material allocations block decommission/archive.
- An `assigned` row is selection only. Only `in_use` assignment intervals block reservation windows and actual occupancy.
- Tank capacity/UOM changes lock the equipment, convert current positive contents to canonical mL, reject a working limit below contents, and reject UOM changes after material history.
- Every business-audit call includes tenant, action, group, and kind; contracts check the archive payload.
- UI retries resume from authoritative state after a successful legacy review or draft creation. Changed reservation input updates the existing draft rather than creating another.
- Legacy calibration is `valid` only when every point is numeric/non-negative, depth is strictly increasing, and volume is non-decreasing.
- Database tests execute replay, changed-payload conflict, forward transitions, cancellation retention, stale versions, and direct-DML denial when an administrator fixture exists.

## 16. Second Source-Review Remediation

- Equipment material locking has two layers: a lock-only position serializer and a normal-movement validator requiring active, serviceable equipment. Terminal allocation release uses the lock-only layer so cleanup cannot be stranded by a later condition change.
- A transition away from `serviceable` is rejected while the equipment has positive inventory or an effective active material allocation. Emergency evacuation remains outside Phase 1A.
- Batch-step equipment assignment replacement requires tenant-administrator authorization inside the security-definer RPC; possession of an authenticated tenant session is insufficient.
- Schedule actuals include `in_use` assignments only. An `assigned` row neither creates an actual interval nor hides its linked reservation.
- Calibration compatibility classification is rerunnable independently from lifecycle bootstrap and repairs previously classified legacy rows.
- Lock claims require executable two-session coverage in addition to stored-function definition inspection; the test may report an explicit environmental skip when `dblink` cannot be installed or used.
