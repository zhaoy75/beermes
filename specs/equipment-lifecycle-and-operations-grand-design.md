# Equipment Lifecycle And Operations Grand Design

## 1. Status And Purpose

This document is the umbrella design for equipment-related behavior across the application.

It covers:

- equipment registration and classification
- tank/storage profiles and calibration
- recipe and released-batch equipment requirements
- planned reservations
- selected equipment assignments
- actual equipment usage
- material stored in equipment
- material allocation and transfer
- transfer-support equipment such as pumps, hoses, and fillers
- maintenance, CIP, cleaning, blocking, correction, relocation, and retirement
- schedule, inventory, movement, and traceability read models

The design is intentionally phased. The first implementation phase hardens the existing tables and commands. Later phases add normalized requirement slots and actual usage sessions without replacing the current inventory ledger.

## 2. Relationship To Existing Designs

This document owns the cross-feature lifecycle and integration rules for equipment.

The following specifications remain authoritative for their detailed areas:

- `docs/UI/master/mst_equipment.md`
  - equipment-master page behavior and calibration editor
- `specs/equipment-schedule-board-page.md`
  - schedule-board layout and timeline interaction
- `specs/mes-execution-inventory-grand-design.md`
  - process-step execution, actual materials, logs, QC, and deviations
- `specs/process-step-material-inventory-grand-design.md`
  - process-step material input/output and equipment inventory dimensions
- `specs/equipment-material-storage-and-movement-grand-design.md`
  - equipment-held stock, allocations, same-site transfers, reversals, and product-movement isolation
- `docs/domain/quantity-and-money.md`
  - durable volume and quantity rules
- `docs/domain/date-and-time.md`
  - durable JST date and timestamp rules
- `docs/db/stored-function-versioning.md`
  - stored-function versioning and deployment requirements

When a cross-feature rule conflicts with an older equipment document, this document takes precedence for:

- the distinction between assignment and actual usage
- equipment lifecycle versus derived utilization
- reservation/usage/material integration
- tank-occupancy scheduling
- permissions and immutable operational history
- fixed JST scheduling behavior

The durable date-and-time document overrides the existing schedule-board statement that browser timezone should be used. All business scheduling uses `Asia/Tokyo`.

The earlier equipment-material design remains correct for its first release. Its one-table limit applied to that material-allocation slice. Additive requirement-slot and usage-session tables proposed here belong to later equipment-lifecycle phases and do not retroactively expand that first-release scope.

## 3. Current Architecture Assessment

### 3.1 Existing Foundation To Preserve

The repository already has the correct broad layers:

| Concern | Current owner |
|---|---|
| Equipment identity and site | `public.mst_equipment` |
| Tank-specific capacity/profile | `public.mst_equipment_tank` |
| Recipe equipment need | recipe `equipment_requirements[]` |
| Planned equipment time | `mes.equipment_reservation` |
| Batch-step equipment record | `mes.batch_equipment_assignment` |
| Planned claim against tank material | `mes.equipment_material_allocation` |
| Physical material movement | `public.inv_movements`, `public.inv_movement_lines` |
| Current projected position | `public.inv_inventory` |
| Material identity/genealogy | `public.lot`, `public.lot_edge` |
| Execution events and deviations | `mes.batch_execution_log`, `mes.batch_deviation` |

The movement ledger must remain the authoritative source of physical quantity. Equipment planning and usage must never create a competing inventory ledger.

### 3.2 Principal Gaps

The current source has these cross-layer gaps:

- equipment base and tank profiles are saved by separate browser writes
- equipment code/type/site/subtype/capacity invariants are incomplete
- `equipment_status` mixes asset condition and current utilization
- reservation, assignment, master status, and tank contents can disagree
- an assignment timestamp is treated as actual usage even before physical use starts
- release/restart can rewrite one usage interval instead of preserving multiple sessions
- actual assignment and material-actual history can be hard-deleted after use
- actual overlap checks are not protected against concurrent commands
- recipe requirements are JSON arrays without stable released requirement-slot identity
- requirement validation counts rows rather than satisfying each type/capability/quantity requirement
- the schedule board does not treat positive tank contents as occupancy
- material output/transfer does not durably identify the reservation and actual usage that authorized it
- source/destination equipment IDs describe storage locations but not pumps/hoses/lines used during transfer
- browser-local scheduling contradicts the fixed-JST domain rule
- direct table DML and lower-level callable RPCs bypass parts of the intended permission/state machine
- posted movement truth can diverge from later-edited execution rows
- idempotency is implemented inconsistently per entity and has no shared persisted command-result owner
- current stable-output posting is one movement per step and legacy rows have no migration-ready output identity
- reservation/equipment writes do not share one operation lock with material receipt/transfer validation
- current lifecycle guards can strand material in failed equipment without an elevated outbound-only recovery path

## 4. Goals

- Make equipment master safe as the durable identity and capability source.
- Keep planned reservations separate from actual use.
- Record actual use as append-only sessions with server-controlled event times.
- Prevent overlapping exclusive use under concurrency.
- Link recipe requirement, reservation, assignment, actual usage, and material movements.
- Treat material in a tank as real equipment occupancy on operational views.
- Record auxiliary transfer equipment without treating it as an inventory location.
- Prevent site changes, archive, subtype removal, or capacity reduction from stranding stock or history.
- Preserve complete operator, timestamp, reason, correction, and movement traceability.
- Use transactional, idempotent, role-checked commands instead of browser table mutations.
- Preserve the current product-movement and liquor-tax compatibility boundary.
- Roll out in phases with explicit reconciliation and production gates.

## 5. Non-Goals

- Do not create another authoritative stock or tank-balance table.
- Do not replace the existing movement ledger or lot genealogy.
- Do not make equipment reservation itself change physical inventory.
- Do not make assignment itself prove that equipment was physically used.
- Do not infer historical actual-use timestamps silently from ambiguous legacy data.
- Do not implement implicit material blending or lot merging.
- Do not implement cross-site partial transfer without a reviewed lot-split design.
- Do not combine equipment transfer with taxable removal, sale, disposal, or current `移入出登録` behavior.
- Do not build an advanced optimization scheduler in the first phases.
- Do not build complete preventive-maintenance work orders, spare-parts inventory, telemetry, PLC, or SCADA integration in the first phases.

## 6. Core Architecture

Use seven explicit ownership layers:

| Layer | Owner | Meaning |
|---|---|---|
| Asset | equipment master/profile | What the physical asset is and where it belongs |
| Requirement | released requirement slot | What capability/quantity a batch step requires |
| Plan | reservation | When an asset is intended or blocked |
| Selection | assignment | Which asset was selected for a requirement/step |
| Actual | usage session | When and how the asset was physically used |
| Material intent | material allocation | Which future operation may consume equipment-held stock |
| Physical truth | movement ledger | What material physically entered, left, or changed position |

```mermaid
flowchart LR
  Master[Equipment master and profiles] --> Requirement[Released requirement slot]
  Requirement --> Reservation[Planned reservation]
  Reservation --> Assignment[Selected equipment assignment]
  Assignment --> Usage[Actual usage session]
  Usage --> Movement[Material movement context]
  Movement --> Ledger[Inventory ledger and lot genealogy]
  Ledger --> Occupancy[Derived tank occupancy]
  Occupancy --> Board[Schedule and operational board]
  Allocation[Material allocation] --> Movement
```

Core rules:

- A reservation is a plan, not an actual.
- An assignment is a selection, not an actual interval.
- A usage session is actual equipment time.
- A material movement is actual material time and quantity.
- Positive equipment-held stock creates storage occupancy even when no process operator is actively working.
- Operational availability is derived from condition, reservations, usage, and storage occupancy.
- No single status column is sufficient to represent all of those dimensions.

## 7. Terminology

### 7.1 Equipment Type

A detailed classification from `public.type_def` with `domain = 'equipment_type'`.

Examples:

- fermenter
- brite tank
- mash tun
- kettle
- pump
- filler
- chiller

### 7.2 Capability

A validated property used to decide whether equipment can satisfy an operation.

Examples:

- stores inventory
- volume capacity
- pressurized
- CIP supported
- temperature controlled
- transfer pump
- food-contact rated

Capabilities that affect correctness must not exist only as unvalidated JSON labels.

### 7.3 Reservation

A planned or blocking half-open time interval `[start_at, end_at)`.

Reservation types remain:

- `batch`
- `maintenance`
- `cip`
- `manual_block`

### 7.4 Assignment

The selected relationship between a batch step/requirement slot and an equipment asset.

It answers: “Which equipment was selected?”

It does not answer: “When was it actually used?”

### 7.5 Usage Session

One uninterrupted actual use interval for one equipment asset.

Examples:

- process operation
- material storage
- transfer support
- cleaning/CIP
- maintenance
- QC/measurement

Multiple usage sessions may belong to one assignment. A pause and restart must not erase the earlier interval.

### 7.6 Storage Equipment

Equipment capable of holding an inventory position. A tank profile is the first supported storage profile, but storage capability must not depend only on the literal legacy `equipment_kind = 'tank'` value.

### 7.7 Handling Equipment

Equipment used to move or process material but not used as the inventory position, such as a pump or hose. Handling equipment is recorded through usage context, not `src_equipment_id` / `dst_equipment_id` inventory dimensions.

## 8. Target Data Model

### 8.1 Equipment Master

Keep:

- `public.mst_equipment`
- `public.mst_equipment_tank`

Make `equipment_type_id` the authoritative detailed classification.

Rules:

- `equipment_type_id` must reference an active tenant-visible `type_def` row with `domain = 'equipment_type'`.
- `equipment_kind` remains a compatibility field during migration, then becomes derived or deprecated.
- Equipment code uniqueness is tenant-wide, trimmed, and case-insensitive: unique `(tenant_id, lower(btrim(equipment_code)))`.
- `industry_id` is classification metadata and does not create another equipment-code namespace. A future industry-specific namespace requires a separately reviewed migration and must not weaken tenant-wide identity silently.
- Equipment and site must belong to the same tenant.
- Equipment code becomes immutable after creation.
- Equipment type, site, and storage profile become controlled-mutation fields after operational history exists.

Attribute ownership:

- validated columns/profiles own capacity, UOM, CIP support, pressure/storage semantics, and other correctness-critical values
- equipment type definitions provide classification and allowed/default capabilities
- equipment-level structured attributes may override only schema-approved type defaults
- `attr_doc` / `tank_attr_doc` are reserved for non-authoritative extension or integration metadata
- the same operational value must not be independently editable in a core column, type attribute, and JSON document

#### 8.1.1 Capability And Template Resolution

Use one versioned capability-profile contract across type definitions, equipment templates, and instance overrides.

Recommended profile shape:

```json
{
  "schema_code": "equipment_capability_profile_v1",
  "values": {
    "stores_inventory": true,
    "cip_supported": true,
    "pressurized": false,
    "temperature_controlled": true,
    "transfer_support": false,
    "food_contact": true
  }
}
```

Capability values are limited to validated boolean, numeric, text/code, or code-array values registered by stable capability code. Each capability definition owns:

- code
- data type
- allowed UOM/dimension when numeric
- allowed values when enumerated
- whether an instance may override it
- whether it affects operational eligibility

Recommended registry:

- `type_def` domain `equipment_capability` for stable codes and value schema, or an equivalent versioned registry definition
- `type_def.meta.capability_profile` for inherited equipment-type defaults
- `mes.mst_equipment_template` for stable template identity/code and its current revision pointer
- an immutable template revision for template requirements/defaults using the same capability schema
- `mst_equipment.attr_doc.capability_overrides` only for allowed instance overrides

The current mutable equipment-template row is not a sufficient version source. Add immutable revisions before a released requirement depends on a template version:

```text
mes.equipment_template_revision
  id uuid primary key
  tenant_id uuid
  equipment_template_id uuid
  version integer
  equipment_type_id uuid
  capacity_min_ml bigint null
  capacity_max_ml bigint null
  resolved_type_profile jsonb
  template_capability_profile jsonb
  capability_registry_version integer
  capability_registry_hash text
  instance_override_policy jsonb
  normalized_revision_doc jsonb
  normalized_hash text
  revision_status draft | published | retired
  effective_from timestamptz
  retired_at timestamptz null
  created_at timestamptz
  created_by uuid

mes.equipment_template_certification
  id uuid primary key
  tenant_id uuid
  equipment_id uuid
  equipment_template_revision_id uuid
  certification_status active | revoked
  equipment_profile_hash text
  certified_at timestamptz
  certified_by uuid
  valid_from timestamptz
  valid_until timestamptz null
  revoked_at timestamptz null
  revoked_by uuid null
  revoke_reason text null
  evidence_json jsonb
```

Revision rules:

- `(tenant_id, equipment_template_id, version)` and `(tenant_id, equipment_template_id, normalized_hash)` are unique
- a published revision is immutable; an edit creates the next draft version and publication freezes the complete normalized document
- the revision owns every value used for matching: equipment type, canonical capacity range, resolved inherited type profile, template capabilities, capability-registry identity, and instance-override policy
- `normalized_hash` is calculated from canonical JSON with stable key ordering, canonical integer-mL quantities, normalized codes, and no timestamps or display labels
- `mst_equipment_template.current_revision_id` is only a convenience pointer and never changes historical resolution
- after revision cutover, mutable type/capacity/UOM/capability columns on `mst_equipment_template` become read-only compatibility projections of the current revision or are deprecated; they are not a second authority
- release stores revision ID, version, normalized hash, and normalized capability snapshot
- assignment to a revision-specific requirement needs an active exact-revision certification
- certification is unique per equipment/revision validity interval; overlapping active certifications for the same pair are rejected
- expiry is derived when `valid_until <= now()`; no scheduler must mutate a row merely to make expiry effective
- certification stores the resolved equipment-profile hash; a later equipment type, capacity, correctness-critical column, or allowed override change invalidates the certification for new assignments until recertified
- revocation/expiry blocks new assignments but does not rewrite historical release or usage evidence

Resolution occurs in two explicit contexts:

Template publication:

1. inherit the then-current parent equipment-type profile from root to leaf
2. apply leaf equipment-type values and template-owned type/capacity/capability rules
3. freeze the fully resolved document plus capability-registry/type-profile identities and canonical hash

Equipment certification/assignment:

1. resolve the equipment's current type hierarchy
2. apply only schema-allowed instance overrides
3. overwrite/validate correctness-critical values from typed columns/profiles
4. compare the resulting current equipment profile/hash to the frozen revision requirement and certification evidence

Mutable current type metadata is never re-applied to change the meaning of a published revision.

Recommended later master link:

```text
mst_equipment.equipment_template_id uuid null
mst_equipment.equipment_template_revision_id uuid null
```

The revision link records the equipment's declared/current template configuration but never replaces certification. Template or revision identity alone does not prove operational conformance.

If `equipment_template_code` is required by a recipe, release resolves it to one immutable revision. The equipment instance must hold an active certification for that exact revision. Matching a code or master link alone is insufficient.

Requirement expressions use one deterministic schema:

```json
{
  "schema_code": "equipment_capability_requirement_v1",
  "all": [
    { "code": "cip_supported", "op": "eq", "value": true },
    { "code": "food_contact", "op": "eq", "value": true }
  ]
}
```

Allowed operators:

- `exists`
- `eq` / `neq`
- `gte` / `lte` for compatible numeric values
- `in` for enumerated values
- `contains_all` for code arrays

Missing capability values fail the requirement except an explicit `exists = false` rule. Unknown codes/operators, type mismatches, and incompatible UOMs are rejected during recipe validation and batch release.

Release snapshots preserve:

- resolved capability requirement document
- capability schema version
- equipment-template ID/revision/version/hash when specified
- normalized hash used by later assignment validation

Assignment validation resolves the current equipment profile with the same engine and stores the resolved profile/hash snapshot used for the decision.

#### 8.1.2 Lifecycle, Condition, And Compatibility

Recommended lifecycle fields for later migration:

```text
asset_lifecycle_status:
  draft | commissioned | active | decommissioned | retired

operational_condition:
  serviceable | cleaning | maintenance | out_of_service

record_status:
  active | archived

row_version bigint not null
archived_at timestamptz null
archived_by uuid null
archive_reason text null
legacy_state_review_required boolean not null default false
legacy_usage_unverified boolean not null default false
```

The existing `is_active`, `equipment_status`, `commissioned_at`, and `decommissioned_at` remain compatibility projections until migration is complete. After the new fields are introduced, ordinary callers cannot write those legacy fields directly.

`record_status` controls list visibility and is independent of physical lifecycle. A new record starts as `record_status = active`, `asset_lifecycle_status = draft`, and `operational_condition = serviceable`. Ordinary master save cannot commission or activate it; transition commands own those changes.

Compatibility mapping:

| Authoritative state | Legacy `is_active` | Legacy `equipment_status` |
|---|---:|---|
| `draft` | `false` | `available` |
| `commissioned` | `false` | `available` |
| `active` + `serviceable`, no open operational usage | `true` | `available` |
| `active` + `serviceable`, open production/handling usage | `true` | `in_use` |
| `active` + `cleaning` | `true` | `cleaning` |
| `active` + `maintenance` or `out_of_service` | `true` | `maintenance` |
| `decommissioned` or `retired` | `false` | `retired` |

An archived draft always projects `is_active = false` and is hidden from ordinary lists, while its lifecycle remains `draft`; historical/admin reads use `record_status` to distinguish it from a visible draft or decommissioned asset.

Rules:

- a database-owned compatibility projector maintains the legacy values from authoritative lifecycle, condition, and open usage
- `in_use` in the legacy column is a derived compatibility value, never a command input or independently editable state
- material occupancy alone does not rewrite `equipment_status`; it is returned separately by the equipment read model
- `commissioned_at` records first commissioning; repeated lifecycle transitions are preserved in event history rather than overwriting the only evidence
- `decommissioned_at` may expose the latest decommissioning time for compatibility, while event history remains authoritative for every cycle

Phase-1 legacy bootstrap:

| Legacy shape | Initial authoritative classification |
|---|---|
| active + `available` | `active` / `serviceable` |
| active + `cleaning` | `active` / `cleaning` |
| active + `maintenance` | `active` / `maintenance` |
| active + `in_use` | `active` / `serviceable` plus `legacy_usage_unverified = true` |
| `retired` | `retired` / `out_of_service` |
| inactive or decommission date without retired status | safe `decommissioned` projection plus `legacy_state_review_required = true` |
| contradictory dates/status/profile | quarantined from operational commands until reviewed |

Rules:

- migration preview reports every row, selected mapping, ambiguity, and blocker before any authoritative column is populated
- Phase 1 may preserve legacy `equipment_status = in_use` from an existing open `batch_equipment_assignment.status = in_use` only as a compatibility signal; it is never migrated as certified actual usage
- after Phase 2, only `equipment_usage_effective` drives the derived `in_use` compatibility value
- operators resolve `legacy_state_review_required` through a reviewed migration command; ordinary master save cannot clear it
- `legacy_usage_unverified` clears only when assignment reconciliation confirms/migrates or explicitly rejects the legacy usage candidate
- additive lifecycle columns remain nullable during preview/backfill, then constraints are validated before write cutover
- the projector and migrated UI are deployed before direct legacy-field writes are revoked

Add append-only state history in the lifecycle phase:

```text
mes.equipment_state_event
  id uuid primary key
  tenant_id uuid
  equipment_id uuid
  event_kind lifecycle_transition | condition_change | archive | relocation | correction
  command_code text
  from_code text
  to_code text
  from_site_id uuid null
  to_site_id uuid null
  effective_at timestamptz
  reason text not null
  request_key text
  request_payload_hash text
  command_receipt_id uuid not null
  correction_of_event_id uuid null
  actor_user_id uuid
  metadata jsonb
  created_at timestamptz
```

The same transaction updates the current master projection and appends the state event. The generic command receipt owns idempotency; the event references that receipt and never attempts to be a second request-result store. Administrative correction links the mistaken event through `correction_of_event_id`.

Add effective-dated location history before relocation is enabled:

```text
mes.equipment_location_history
  id uuid primary key
  tenant_id uuid
  equipment_id uuid
  site_id uuid
  valid_from timestamptz
  valid_to timestamptz null
  relocation_event_id uuid
  correction_of_location_id uuid null
  created_at timestamptz
  created_by uuid
```

Location intervals use `[valid_from, valid_to)`, cannot overlap for one equipment asset, and retain tenant-consistent site FKs. `mst_equipment.site_id` is the current projection. Phases 1-3 forbid future-dated relocation; `effective_at` must be server-now or an authorized backdate so no scheduler is needed to activate a future interval.

Do not store derived values such as `reserved`, `occupied`, or `in_use` as manually editable durable condition.

#### 8.1.3 Tank/Storage Profile

Near-term rules:

- require capacity and maximum-working-volume UOMs to match, or convert before comparison
- require positive capacity
- require positive maximum working volume when present
- require maximum working volume to be less than or equal to capacity after conversion
- block capacity reduction below current positive contents
- block tank-profile removal while stock, allocations, reversible movements, active reservations, or usage history require it

Recommended schema migration:

- replace or supplement free-text `volume_uom` / `max_work_uom` with UOM UUID foreign keys
- require UOM dimension `volume`
- calculate comparisons through canonical integer mL at calculation boundaries

Tank subtype validity must be based on storage/tank capability or subtype presence, not only legacy equipment kind.

#### 8.1.4 Calibration

Short-term:

- distinguish `not_configured` from valid calibration
- do not save `{}` as if calibration were operationally valid
- validate point count, numeric shape, non-negative values, strictly increasing depth, non-decreasing volume, and reasonable temperature coefficients server-side
- store the measured temperature rather than always assuming 20 C
- add a Phase-1 compatibility `calibration_status = not_configured | valid | invalid_legacy`; map existing `{}` to `not_configured` and quarantine malformed non-empty documents as `invalid_legacy`
- preserve `get_volume_by_tank` as a compatibility wrapper while a new calculation command returns calculated volume together with calibration ID/version/hash and measured temperature

Later recommended table:

```text
public.mst_equipment_calibration
  id
  tenant_id
  equipment_id
  calibration_version
  effective_from
  effective_to
  status
  schema_code
  depth_uom_id
  volume_uom_id
  calibration_doc
  calibration_hash
  certified_at
  certified_by
  created_at
```

Actual filling/measurement records should preserve the calibration ID/hash used.

Calibration rules:

- `(tenant_id, equipment_id, calibration_version)` and `(tenant_id, equipment_id, calibration_hash)` are unique
- effective intervals for published calibration versions cannot overlap
- a version referenced by an actual measurement is immutable and cannot be deleted
- status transitions are `draft -> published -> expired | revoked`; only one published version is effective at a measurement timestamp
- Phase 4 cutover backfills valid legacy calibration documents, leaves `not_configured` explicit, and requires review of every `invalid_legacy` row

### 8.2 Released Equipment Requirement Slot

Add in the normalized planning phase:

Equipment-use roles are typed and drive occupancy/compatibility policy:

```text
process_in_place
storage_source
storage_destination
transfer_support
qc
cleaning
maintenance
```

```text
mes.batch_step_equipment_requirement
  id uuid primary key
  tenant_id uuid
  batch_id uuid
  batch_step_id uuid
  requirement_code text
  requirement_index integer
  equipment_type_id uuid null
  equipment_template_id uuid null
  equipment_template_revision_id uuid null
  equipment_template_version integer null
  equipment_template_hash text null
  equipment_template_code_snapshot text null
  equipment_use_role text
  assignment_role text null
  required_qty integer
  exclusive_use boolean
  capability_rules jsonb
  minimum_working_volume_ml bigint null
  planned_load_volume_per_slot_ml bigint null
  planned_material_type_id uuid null
  planned_material_id uuid null
  planned_content_policy empty_required | exact_existing_lot | released_output | none
  source_snapshot jsonb
  created_at timestamptz
```

Rules:

- released rows are immutable snapshots of recipe requirements
- `required_qty > 0`
- each row has stable identity independent of array position
- `equipment_use_role`, exclusivity, and content policy are derived from the released recipe/policy and cannot be weakened by a reservation or assignment caller
- capability and capacity rules are validated during release
- canonical volume requirements are stored as non-negative integer mL; null means the requirement has no volume-capacity rule
- positive `minimum_working_volume_ml` means the assigned equipment working-volume limit must meet that minimum
- `planned_load_volume_per_slot_ml` is the incremental volume claim for each requirement slot/equipment, not a total distributed across `required_qty`
- positive `planned_load_volume_per_slot_ml` must fit within the assigned equipment working-volume limit; zero is allowed for a capacity-neutral continuation, while null means no quantitative claim was declared
- when `required_qty > 1`, one per-slot value applies equally to every slot; unequal loads must be released as separate requirement rows (normally `required_qty = 1`)
- a storage reservation that claims quantitative capacity must reference a requirement with non-null `planned_load_volume_per_slot_ml`; missing volume cannot be interpreted as zero
- in Phases 1-3, every reservation with a positive planned-load claim is exclusive; compatible non-exclusive QC/inspection/handling reservations are capacity-neutral and cannot carry a positive planned-load claim
- a future shared-capacity policy must aggregate all overlapping per-slot claims under the equipment-capacity lock and define realization/invalidation before non-exclusive positive claims are allowed
- one requirement may produce multiple assignable slots when `required_qty > 1`, or assignments may carry a validated slot ordinal
- `storage_source` identifies material expected to be withdrawn and never authorizes an inbound receipt
- `storage_destination` identifies empty-required, exact-lot continuation, or released-output receipt policy
- `process_in_place` requires the current equipment content to match the operation context; `transfer_support` and `qc` never create inventory location identity

Recommended first normalized representation:

- one requirement row plus `required_qty`
- assignment uniqueness on requirement + slot ordinal

Do not validate requirements only by comparing total assignment count. Each requirement must be satisfied by matching type/template/capability/capacity.

#### 8.2.1 Stable Released Output Identity

The first implementation keeps released outputs in `mes.batch_step.snapshot_json.material_outputs[]`, but every released output receives an immutable identity at release:

```json
{
  "released_output_id": "uuid",
  "released_output_code": "FERMENTATION:BEER_OUT:1",
  "material_type_id": "uuid",
  "material_id": "uuid-or-null",
  "output_type": "intermediate",
  "storage_target_kind": "equipment",
  "destination_requirement_code": "FERMENTATION:TANK:1",
  "planned_qty": 1000,
  "uom_id": "uuid"
}
```

Rules:

- `released_output_id` is unique within the batch step and does not depend on array position
- server lookup uses `released_output_id`, never caller-supplied array index
- release rejects duplicate/missing IDs and snapshots the normalized output document/hash
- an equipment-required output references one released `storage_destination` requirement code; each actual split must identify the satisfying requirement slot, assignment, and destination equipment
- a planned output split across multiple tanks uses multiple actual rows that all reference the same `released_output_id`
- each split row has exactly one destination and a stable `output_split_key` unique for the lifetime of `(batch_step_id, released_output_id)`, not merely within one request
- the post command locks `(tenant_id, batch_step_id, released_output_id)` before reading prior output lines or posting any new split
- under that lock, the server converts compatible quantities, sums all existing effective posted output lines plus new unique splits, and rejects a cumulative value above the released policy/tolerance
- effective posted quantity is derived from immutable original output lines net of supported compensating reversals; callers cannot reduce it by editing metadata or execution rows
- an existing `output_split_key` with the same normalized split hash returns the original result; the same key with a different hash is a conflict even when the request key differs
- different split keys may be posted sequentially, but batch-step completion enforces the configured lower/upper completion tolerance against the cumulative effective quantity
- movement-line metadata stores `released_output_id`, `output_split_key`, and normalized split hash
- idempotency hashing sorts normalized rows by `released_output_id` and `output_split_key`, not UI array order
- an ad-hoc/manual output receives a server-issued stable output ID through the approved step-output-definition/amendment command before inventory posting

Persist output post identity separately from the immutable movement ledger:

```text
mes.batch_step_output_post_registry
  id uuid primary key
  tenant_id uuid
  batch_step_id uuid
  released_output_id uuid
  output_split_key text
  payload_hash text
  movement_id uuid
  movement_line_id uuid
  produced_lot_id uuid
  posted_qty numeric
  uom_id uuid
  post_status posted | reversed
  reversal_movement_id uuid null
  command_receipt_id uuid not null
  created_at timestamptz
```

The registry is an identity/idempotency and reconciliation index, not inventory truth. Physical quantity remains authoritative in posted movements. Unique `(tenant_id, batch_step_id, released_output_id, output_split_key)` prevents duplicate split identity, and every registry row must reference exactly one posted movement line.

V1 lot policy:

- each destination split creates one produced lot, preserving the current row-per-destination behavior
- sibling lots share `released_output_id` and batch/step genealogy but remain distinct lot identities
- moving one sibling lot never changes the identity or genealogy of another
- reversal is whole-split in v1: it is allowed only while the produced lot quantity/genealogy/allocations permit full compensation; partial correction reverses the whole split and posts a reviewed replacement split
- a future shared-lot-across-positions policy requires a separately reviewed design

Legacy output migration:

Use an additive immutable compatibility mapping rather than rewriting a released legacy snapshot:

```text
mes.legacy_released_output_identity
  tenant_id uuid
  batch_step_id uuid
  legacy_output_index integer
  frozen_snapshot_hash text
  released_output_id uuid
  normalized_output_doc jsonb
  migration_report_id uuid
  created_at timestamptz

unique (tenant_id, batch_step_id, legacy_output_index, frozen_snapshot_hash)
unique (tenant_id, batch_step_id, released_output_id)
```

1. Generate and persist one stable output ID mapping for every active/unposted legacy snapshot output using `(batch_step_id, legacy_output_index, frozen_snapshot_hash)` as migration identity; do not mutate the original released snapshot.
2. Map already-posted output movement lines into the registry using their batch-step/output-index metadata and immutable movement/line IDs; never mutate the original movement.
3. If one posted line cannot be mapped unambiguously, quarantine the step from v2 posting until an operator resolves it.
4. Reconcile cumulative registered quantity to movement-derived effective quantity before enabling v2 for the step.
5. Keep legacy array callers of the existing `(uuid, jsonb)` routine in one-post-per-step mode. The versioned routine accepts a JSON object envelope only for `schema_code = batch_step_output_post_v2`; sequential split posting is enabled after the step passes migration.
6. The rollout gate requires every existing posted equipment output to be mapped, explicitly quarantined, or permanently closed to further posting.

A later normalized `mes.batch_step_material_output_plan` table may replace the snapshot lookup when reporting or relational constraints justify it. The stable ID contract remains compatible.

### 8.3 Equipment Reservation

Reuse `mes.equipment_reservation`.

Recommended additions:

```text
requirement_id uuid null
requirement_slot_no integer null
equipment_use_role text not null
planned_content_kind existing_lot | released_output | empty_required | none
planned_lot_id uuid null
planned_material_id uuid null
released_output_id uuid null
version integer not null default 1
cancelled_at timestamptz null
cancelled_by uuid null
cancel_reason text null
```

Reservation-type relationship rules:

| Type | Batch | Step | Requirement |
|---|---|---|---|
| `batch` | required | optional | optional but recommended |
| `maintenance` | normally null | null | null |
| `cip` | optional | optional when batch-linked | null |
| `manual_block` | normally null | null | null |

An unbound batch reservation may block time for coarse planning, but it cannot authorize assignment, material receipt/withdrawal, capacity claim, or actual usage. Those actions require requirement/slot ownership and typed content context.

Status transitions:

```text
draft -> reserved -> confirmed -> in_progress -> completed
draft/reserved/confirmed -> cancelled
in_progress -> cancelled only through an override/deviation command
completed/cancelled -> terminal
```

Rules:

- all exclusive intervals use `[start_at, end_at)`
- final overlap enforcement is database-side
- non-exclusive reservations must remain non-exclusive in board and validation logic
- `exclusive_use` and `equipment_use_role` are copied from authoritative policy/requirement; callers cannot submit a weaker value
- draft reservations follow one documented overlap policy; the recommended policy allows draft overlap but visibly marks conflicts
- delete is allowed only for an unreferenced draft with no audit need
- otherwise use cancellation, never physical delete
- updates use optimistic concurrency with `expected_version` or `expected_updated_at`

Occupied-equipment rules:

- `storage_source` may be confirmed against occupied equipment only when `planned_lot_id` identifies a positive current position intended for withdrawal; it authorizes no receipt
- `storage_destination + empty_required` may be confirmed only when the equipment is empty
- `storage_destination + exact_existing_lot` requires the exact current lot and a reviewed continuation policy; capacity uses current contents plus incremental planned load
- `storage_destination + released_output` requires empty equipment in Phases 1-3 and links the stable released output to the destination requirement/slot
- `process_in_place` requires exact current lot/material context and never relies only on batch equality
- `qc` and `transfer_support` are capacity-neutral and cannot claim or change contents
- unrelated destination/process intent remains blocked while positive contents exist

### 8.4 Equipment Assignment

Reuse `mes.batch_equipment_assignment` as the selected equipment relationship.

Target semantic fields:

```text
id
tenant_id
batch_id
batch_step_id
requirement_id
requirement_slot_no
reservation_id
equipment_id
equipment_use_role
assignment_role
assignment_status: assigned | completed | replaced | cancelled
selected_at
selected_by
replaces_assignment_id uuid null
completed_at timestamptz null
completed_by uuid null
cancelled_at timestamptz null
cancel_reason text null
replaced_at timestamptz null
row_version bigint
note
snapshot_json
```

Compatibility migration:

- retain current `status`, `assigned_at`, and `released_at` until usage sessions are introduced
- stop treating `assigned_at` as actual start for new records
- preserve legacy fields read-only after migration
- never hard-delete assignments that have usage, movement, QC, material, or audit references
- `assigned` is the only active selection state
- `completed`, `replaced`, and `cancelled` are terminal
- replacing equipment creates a new assignment linked through `replaces_assignment_id` and marks the former assignment `replaced`
- terminal timestamp/actor/reason fields must match terminal status; callers cannot reopen a terminal assignment

Assignment validation:

- equipment is active/serviceable for the intended operation
- equipment satisfies its exact requirement slot
- linked reservation belongs to compatible equipment, batch, step, requirement, and actionable status
- one reservation cannot be actively assigned twice
- assignment alone does not occupy the actual timeline
- finishing one usage session does not complete the assignment; assignment completion is a separate final action after all intended sessions are finished
- one active assignment is allowed per requirement slot; terminal assignments remain as history
- assignment role/use role is derived from the requirement; ad-hoc assignments use an explicit approved policy and cannot self-declare non-exclusive behavior
- replace/cancel/complete are separate commands, not arbitrary status values accepted by save

### 8.5 Equipment Usage Session

Add in the normalized actual-usage phase:

```text
mes.equipment_usage_session
  id uuid primary key
  tenant_id uuid not null
  equipment_id uuid not null
  usage_kind text not null
  assignment_id uuid null
  reservation_id uuid null
  batch_id uuid null
  batch_step_id uuid null
  started_at timestamptz not null
  ended_at timestamptz null
  status text not null
  exclusive_use boolean not null default true
  source_command text not null
  command_receipt_id uuid not null
  opening_movement_id uuid null
  closing_movement_id uuid null
  reason text null
  notes text null
  meta jsonb not null default '{}'
  created_at timestamptz not null
  created_by uuid null
```

Usage kinds:

```text
process
storage
transfer_support
cip
cleaning
maintenance
qc
```

Status transitions:

```text
in_progress -> completed
in_progress -> cancelled only through correction/override
completed/cancelled -> terminal
```

Rules:

- start time is written by the server from `now()` for ordinary live operations
- an authorized backdated command requires reason and chronology validation
- actual future use is not posted; it remains a reservation
- raw end time is written by the server only during ordinary finish/cancel; a later correction changes the effective projection without mutating the raw session
- one uninterrupted interval equals one row
- restart creates another session
- completed and cancelled sessions are immutable
- corrections create separate correction records rather than overwriting the original interval
- when `assignment_id` is present, equipment/batch/step/reservation/use role are derived and checked from that assignment and cannot be independently supplied
- standalone maintenance/CIP/QC/transfer-support usage is allowed only through its typed command policy; cross-tenant or contradictory redundant links are rejected
- `exclusive_use` is server-derived from requirement/use-role/capability policy and is never trusted from caller JSON
- every session has one transactionally maintained effective-interval projection used for conflicts and normal operational reads
- exclusive effective intervals use a database exclusion constraint on equipment and `[effective_started_at, effective_ended_at)`; an open session uses infinity as its end for conflict enforcement

Suggested exclusion projection:

```text
mes.equipment_usage_effective
  usage_session_id uuid primary key
  tenant_id uuid not null
  equipment_id uuid not null
  effective_started_at timestamptz not null
  effective_ended_at timestamptz null
  effective_status text not null
  exclusive_use boolean not null
  effective_context jsonb not null default '{}'
  head_correction_id uuid null
  version integer not null
  updated_at timestamptz not null
  conflict_range tstzrange generated always as (
    tstzrange(
      effective_started_at,
      coalesce(effective_ended_at, 'infinity'),
      '[)'
    )
  ) stored

EXCLUDE USING gist (
  tenant_id WITH =,
  equipment_id WITH =,
  conflict_range WITH &&
)
WHERE (
  exclusive_use
  AND effective_status IN ('in_progress', 'completed', 'cancelled')
)
```

Effective-status rules:

- allowed values are `in_progress | completed | cancelled | voided`
- `in_progress` requires a null effective end
- `completed` and `cancelled` require an effective end strictly after the effective start and continue to block their historical interval
- `voided` is retained for lineage/readback but is excluded from the partial conflict constraint and normal operational history
- a check constraint rejects any other status/time combination

Some usage kinds may be non-exclusive only when explicitly allowed by equipment type/capability and command policy.

#### 8.5.1 Usage Compatibility

Generic time overlap is not sufficient for every equipment type. Commands use an explicit compatibility matrix:

| Existing state | Requested use | Default rule |
|---|---|---|
| exclusive process use | another process use | block |
| transfer-support use | another transfer-support use | block unless capability explicitly supports sharing |
| cleaning/CIP | production, storage receipt, or transfer | block |
| maintenance/out of service | any operational use | block |
| QC/measurement | matching process/storage context | allow as non-exclusive |
| storage occupancy | `storage_source` withdrawal of exact current lot | allow; outbound only |
| storage occupancy | `process_in_place` for exact current lot/context | allow by explicit policy |
| storage occupancy | `storage_destination` exact-lot continuation | allow only by explicit continuation policy and capacity |
| storage occupancy | unrelated destination/process or receipt of another lot | block under v1 one-lot policy |

The generic exclusion constraint covers rows with `exclusive_use = true`. Ledger-derived storage occupancy has separate content/capacity rules. If a storage usage-session mirror is created, it is system-managed and does not independently block a matching process session; the movement-derived occupancy policy remains authoritative.

#### 8.5.2 Usage Correction

Usage corrections are not replacement usage sessions because a replacement interval could overlap the immutable original and violate/double-count occupancy.

Add when correction support is implemented:

```text
mes.equipment_usage_correction
  id uuid primary key
  tenant_id uuid not null
  target_usage_session_id uuid not null
  correction_type text not null
  corrected_started_at timestamptz null
  corrected_ended_at timestamptz null
  corrected_context jsonb not null default '{}'
  supersedes_correction_id uuid null
  reason text not null
  request_key text not null
  created_at timestamptz not null
  created_by uuid null
```

Correction types:

```text
replace_time
replace_context
void_session
```

Rules:

- the original usage-session row never changes
- correction rows are audit facts and are excluded from occupancy constraints themselves
- at most one correction head is effective for one target session; later correction links the prior head through `supersedes_correction_id`
- start/finish creates or updates the effective projection in the same transaction as the raw session lifecycle; a completed raw session then becomes immutable
- correction insertion through the authorized command is immediate approval; there is no draft correction state in this design
- an accepted correction updates only the correction head and effective projection in one transaction
- the effective projection is rebuildable from the raw session plus ordered correction records and is never an independent audit source
- normal history and conflict reads use the effective projection; raw audit/history reads return the original plus every correction
- correction preview locks the target equipment/session and checks the corrected effective interval against other effective projections, excluding the target projection being replaced
- all start/correction commands share the equipment lock and the effective-table exclusion constraint, so corrected intervals cannot race with new usage
- voiding removes the target only from effective operational views; it does not erase the audit record
- equipment identity cannot be changed by `replace_context`; allowed corrected context is limited to same-equipment assignment/reservation/batch/step links validated as one consistent graph
- correcting wrong equipment requires `void_session` followed by creation of a new authorized backdated session; the command locks both equipment IDs in canonical order and records a deviation linking old and new sessions
- `replace_time` requires corrected start/end and forbids unrelated context fields; `replace_context` forbids time fields; `void_session` forbids replacement fields and produces effective status `voided`
- check constraints and the correction command enforce the correction-type field matrix, same-target supersession chain, expected effective version, and one current head

### 8.6 Storage Occupancy

Storage occupancy is actual equipment use caused by material physically present.

Authoritative quantity remains:

```text
net posted movement quantity by tenant + lot + site + equipment + UOM
```

Rules:

- first positive inbound balance opens storage occupancy context
- occupancy remains active while any positive balance exists in the equipment
- the movement that reduces total equipment balance to zero closes occupancy context
- no browser command directly opens/closes storage occupancy
- a usage-session mirror may support timeline/history, but reconciliation always uses the movement ledger
- one-active-lot policy remains enforced for v1 storage tanks
- different-lot blending requires an explicit future merge/blend command

Schedule behavior:

- current positive storage occupancy appears as an actual/occupied timeline block
- an unknown future empty time is shown as open-ended or “occupied until emptied”
- in Phases 1-3, an occupied tank blocks new `storage_destination` or unrelated `process_in_place` confirmation; it does not block a typed `storage_source` withdrawal of its exact current lot
- exact-lot `process_in_place` or destination continuation may coexist only through an explicit typed continuation policy and remains subject to capacity checks
- a user acknowledgement alone never bypasses current occupancy during reservation confirmation or actual receipt
- predictive `expected_empty_at` planning is deferred until a typed planned-empty/transfer command exists; it must identify the source plan/reservation, expected empty time, plan version, and invalidation behavior rather than infer availability from a reservation end time
- the backend always revalidates ledger occupancy and capacity at actual receipt time

### 8.7 Equipment Material Allocation

Keep `mes.equipment_material_allocation` unchanged as the owner of planned quantity claims.

It is not an equipment time reservation.

Relationship rules:

- reservation claims equipment time
- material allocation claims quantity
- assignment selects equipment for a process requirement
- usage session records actual time
- movement records actual quantity/location change

These records may refer to one business operation but must not substitute for one another.

Current transfer behavior continues to allow only unreserved source quantity. An allocation does not follow material to another equipment position automatically. Moving allocated stock requires release/recreate in the current version or a future explicitly reviewed atomic reallocation command; commands must never silently retarget an allocation.

### 8.8 Movement Context

Inventory movement columns retain storage-location meaning:

- `src_equipment_id`: source storage position
- `dst_equipment_id`: destination storage position

Recommended equipment context metadata contract:

```json
{
  "schema_code": "equipment_material_movement_v1",
  "request_key": "stable-command-key",
  "request_payload_hash": "hash",
  "operation_context": {
    "schema_code": "equipment_operation_context_v1",
    "source_reservation_id": "uuid-or-null",
    "source_assignment_id": "uuid-or-null",
    "source_usage_session_id": "uuid-or-null",
    "target_reservation_id": "uuid-or-null",
    "target_assignment_id": "uuid-or-null",
    "target_usage_session_id": "uuid-or-null",
    "target_batch_id": "uuid-or-null",
    "target_batch_step_id": "uuid-or-null",
    "requirement_id": "uuid-or-null",
    "requirement_slot_no": 1,
    "equipment_use_role": "storage_destination",
    "planned_lot_id": "uuid-or-null",
    "released_output_id": "uuid-or-null",
    "handling_usage_session_ids": ["uuid"]
  }
}
```

Rules:

- the top-level movement-family `schema_code` remains unchanged for existing v1 readers, reversal eligibility, and compatibility filters
- new cross-feature context is nested under `operation_context`; it must not overwrite the movement-family envelope
- other movement families retain their own top-level schema codes and may reuse the nested operation-context contract
- every supplied typed ID is revalidated server-side
- use role/content identity must match the linked requirement, reservation, assignment, usage, lot position, and movement direction; metadata cannot authorize a relationship the command did not validate
- movement context is a snapshot, not authority for current status
- frequently joined references should become typed FK columns later when reporting volume justifies it
- metadata schema is versioned
- source/destination equipment IDs must never be reused to represent pumps or hoses that did not hold the inventory balance

### 8.9 Command Receipt And Audit Ownership

Add one generic idempotency owner for every state-changing equipment command:

```text
audit_internal.command_receipt
  id uuid primary key
  tenant_id uuid not null
  command_code text not null
  request_key text not null
  request_payload_hash text not null
  receipt_status processing | succeeded | blocked
  result_json jsonb null
  primary_entity_type text null
  primary_entity_id uuid null
  created_at timestamptz not null
  completed_at timestamptz null
  actor_user_id uuid null

unique (tenant_id, command_code, request_key)
```

Protocol:

1. Normalize the payload through the command-specific canonical schema before any state-dependent validation.
2. Acquire the request-key lock and insert/read the receipt.
3. Same key/hash with `succeeded` or controlled `blocked` status returns stored `result_json` without re-executing.
4. Same key with a different hash is rejected as an idempotency conflict.
5. Execute business locks and state changes, append business/audit events, then store the authoritative result in the same transaction.
6. Controlled business rejection returns a committed `{ ok: false, error_code, blockers }` result so it can be replayed. Unexpected SQL/system exceptions roll back and are observed through platform logging; they are not falsely recorded as durable business results.

`public.audit_logs` remains the human/security audit trail and references `command_receipt_id` in metadata. It is not the unique request-result store. Entity events, movements, reservations, assignments, usage, and corrections reference the command receipt where practical.

Direct access to `audit_internal.command_receipt` is revoked from browser roles. A retry must still pass current tenant and command permission checks before the stored result is returned; request-key knowledge never grants data access.

Payload normalization defines code trimming/case, UUID text form, fixed-JST timestamp serialization, canonical decimal/UOM representation, set/array ordering where order is not meaningful, and excluded display-only fields. The command schema/version participates in the hash.

### 8.10 Relational And Cardinality Constraints

The implementation must encode these as composite FKs, unique/check/exclusion constraints, or server-owned validation triggers where a cross-row check is unavoidable:

- every site, type, equipment, template revision, requirement, reservation, assignment, usage, lot, movement, and certification reference belongs to the same tenant
- released requirement code is unique per batch step; requirement quantity is positive; slot number satisfies `1 <= slot_no <= required_qty`
- a requirement declares at least one enforceable type/template/capability selector and a valid use-role/content-policy combination
- template revision/version/hash references are mutually consistent and published
- a bound reservation references the same batch/step/requirement and a valid slot; unbound reservations cannot authorize operational commands
- active reservation/usage overlap uses database exclusion constraints; `exclusive_use` is derived server-side
- one active assignment exists per requirement slot and one reservation cannot have two active assignments
- replacement links stay within one requirement slot, cannot cycle, and point to a terminal replaced assignment
- usage assignment/reservation/equipment/batch/step/use-role links form one consistent graph; terminal timestamps match terminal status
- output registry split identity is unique and references one movement line; cumulative quantity is checked under the output-identity lock
- certification effective intervals and equipment location intervals do not overlap
- target reservation/assignment/usage/history FKs use `ON DELETE RESTRICT`; replace the current assignment-reservation `ON DELETE SET NULL` after backfill, and delete only an unreferenced draft through its controlled command

Direct callers cannot bypass these constraints by sending `exclusive_use = false`, omitting a requirement link, changing status, or supplying cross-tenant UUIDs.

## 9. Equipment State Model

Do not expose one combined status as the full truth.

### 9.1 Durable Asset Lifecycle

```text
draft -> commissioned -> active -> decommissioned -> retired
                          ^             |
                          +-------------+
                           reviewed reactivation
```

Transition rules:

- `commission`: `draft -> commissioned` after required master/profile validation
- `activate`: `commissioned -> active`
- `decommission`: `active -> decommissioned` only after stock, open usage, reservations, and allocations satisfy the transition policy
- `reactivate`: `decommissioned -> active` only after administrative review and current master/certification validation
- `retire`: `decommissioned -> retired`; retirement is terminal for physical operations
- a mistaken transition is corrected with a linked administrative correction event; history is never deleted or rewritten

Archive is not an asset lifecycle state. It sets `record_status = archived` and archive actor/time/reason only for an unused `draft` with no operational history or dependent record. It never overloads legacy `is_active`. Equipment with history is decommissioned or retired and remains searchable in history views.

### 9.2 Operational Condition

```text
serviceable
cleaning
maintenance
out_of_service
```

Condition is changed only through command RPCs. Time-bounded maintenance/CIP also creates or links the relevant reservation/usage session.

Allowed lifecycle/condition matrix:

| Lifecycle | Allowed condition | Operational notes |
|---|---|---|
| `draft` | `serviceable` | not operational |
| `commissioned` | `serviceable`, `out_of_service` | activation requires serviceable |
| `active` | all conditions | only serviceable accepts ordinary production operations |
| `decommissioned` | `serviceable`, `out_of_service` | no new ordinary operations; outbound evacuation may be allowed |
| `retired` | `out_of_service` | terminal and read-only except correction |

Maintenance/CIP/cleaning commands own condition projection:

- starting the first active condition-changing session transitions the condition atomically
- finishing one of several compatible open maintenance sessions does not return equipment to serviceable
- condition returns to `serviceable` only when no open cleaning/CIP/maintenance session remains and the completion result declares the asset serviceable
- a failed inspection or incomplete work leaves `out_of_service`
- draft/decommissioned/retired assets cannot start ordinary cleaning/CIP sessions; an administrative remediation command is required when historical cleanup is necessary

### 9.3 Derived Utilization

Derived at read time:

```text
idle
reserved
in_use
material_occupied
blocked
conflict
```

Suggested priority for a single display badge:

1. retired/decommissioned
2. out of service/maintenance
3. cleaning/CIP
4. conflicting integrity state
5. active actual usage
6. material occupied
7. reserved
8. idle

The API should still return the component states, not only the combined badge.

## 10. Cross-Layer Invariants

### 10.1 Master Integrity

- equipment, site, type, profiles, reservations, assignments, and usage rows share one tenant
- operational equipment has a nonblank unique code and valid type
- operational commands require `record_status = active` and no unresolved legacy-state/profile quarantine
- storage equipment has a valid storage/tank profile and compatible UOM
- decommissioned/retired equipment cannot accept new reservations, assignments, usage, receipts, or allocations; a decommissioned/out-of-service asset may only participate as source in the elevated evacuation workflow
- maintenance/cleaning equipment cannot start production use or receive material except through specifically allowed maintenance/CIP commands

### 10.2 Controlled Master Mutation

Block or use a dedicated migration command for:

- site change with stock or open operational history
- storage-profile removal with stock/history/reversal dependency
- capacity reduction below current contents or confirmed planned quantity
- deactivation/retirement with positive stock, active allocations, open usage, or active reservations
- type/capability change that invalidates existing requirement/history meaning

Relocation is a workflow, not a field edit.

### 10.3 Plan And Actual Integrity

- planned times never become actual times merely because equipment was selected
- start validates equipment condition, active conflicting usage, maintenance/CIP blocks, and linked reservation ownership
- finish closes only an open session owned by the command context
- start transitions a linked confirmed reservation to `in_progress`; ordinary usage finish records a pause/end interval but does not complete the reservation
- final assignment completion atomically completes the linked reservation after verifying no open usage remains
- plan/actual mismatch is preserved as a deviation, not silently rewritten

### 10.4 Inventory Integrity

- posted movements remain the physical source of truth
- equipment stock decreases use the shared allocation-aware position guard
- capacity/content checks use authoritative ledger-derived balances or a projection reconciled under the same transaction lock
- future-dated events are reservations, not immediately posted stock movements
- backdated movements require lot chronology and intervening-movement validation
- posted execution/material facts cannot be edited to disagree with their movement; corrections use explicit amendment/reversal

### 10.5 Immutable History

Do not hard-delete or overwrite:

- completed/cancelled reservations with operational relevance
- assignments referenced by actuals or usage
- started/completed usage sessions
- cancelled usage sessions
- posted movement headers/lines
- terminal allocations
- calibration versions used by actual measurements

Corrections must link original and compensating records.

## 11. End-To-End Workflows

### 11.1 Register Equipment

1. User chooses equipment type.
2. UI derives required profiles/capabilities.
3. User enters code, names, site, and profile data.
4. UI submits one request with stable request key and expected version when editing.
5. Server validates tenant/site/type, uniqueness, subtype, UOM, capacity, calibration, and operational-mutation guards.
6. Server writes base/profile atomically as active-record/draft-lifecycle, records the command receipt and business audit event, and does not accept caller-written lifecycle/status projections.
7. UI reloads the authoritative saved record.
8. Authorized users commission/activate through explicit lifecycle commands, which own effective timestamps and compatibility dates.

### 11.2 Release Batch Equipment Requirements

1. Recipe version contains equipment requirements by type/template/capability/quantity.
2. Batch release copies them into immutable requirement rows.
3. Each requirement receives a stable requirement code/ID and source snapshot.
4. Each equipment-required released output links its destination requirement code and typed content policy.
5. Optional planning logic creates draft reservation proposals; it does not auto-confirm equipment without policy.

### 11.3 Plan Equipment

1. Scheduler selects a requirement slot, typed equipment-use/content context, equipment, and `[start,end)` window.
2. Preview returns capability, capacity, condition, reservation, actual-usage, and current storage-occupancy conflicts.
3. Scheduler saves draft, then uses explicit reserve/confirm transition commands; callers cannot write status directly.
4. Database rechecks overlap under equipment lock.
5. Matching reservation becomes selectable by the batch step.

### 11.4 Select And Start Actual Equipment

1. Operator selects a valid reserved or ad-hoc equipment item for a requirement slot.
2. Assignment is saved without claiming actual time.
3. Operator presses Start.
4. `equipment_usage_start` locks the equipment and validates condition, capability, assignment, reservation, and overlap.
5. Server creates a usage session at server `now()` and transitions the linked reservation to `in_progress` when appropriate.
6. Any start outside the planned window is returned as a mismatch and may require a deviation/override reason.

### 11.5 Receive Process Output Into A Tank

1. Released output has a stable output ID and storage policy.
2. Operator selects a matching destination assignment/reservation/tank.
3. Server validates output identity without trusting caller array index.
4. Server validates tank condition, actual/planned context, contents, UOM, capacity, and concurrent occupancy.
5. Server posts one production receipt movement and one new produced lot per destination split; sibling lots remain linked by released output/batch/step context.
6. Movement context records requirement/reservation/assignment/usage IDs.
7. Positive inventory opens or maintains storage occupancy.

### 11.6 Transfer Equipment-Held Material

1. Operator selects exact source position.
2. Operator selects destination tank or site stock.
3. Optional target reservation/assignment/usage and handling equipment are selected.
4. Handling equipment must have active `transfer_support` usage at post time when the policy requires it.
5. Preview validates source unreserved availability, target authorization, lot/content policy, capacity, condition, occupancy, chronology, and permission.
6. Post serializes on request key, rechecks after locks, and records one movement.
7. Source/destination occupancy is recalculated from posted ledger balances.
8. A source tank reaching zero becomes storage-idle only if no other blocking condition exists.

V1 remains same-site only and does not blend different lots.

Reservation context rules:

- a matching reservation/assignment/usage may authorize the intended inbound or outbound operation
- an unrelated active exclusive reservation blocks the operation
- an elevated schedule/deviation override may address reservation mismatch but cannot bypass lifecycle, lot/content, allocation, or capacity rules; failed-equipment outbound movement uses the dedicated evacuation command
- a reservation alone never proves that physical transfer occurred

### 11.7 Consume Material From Equipment

1. Actual-material row selects exact lot/equipment/UOM and optional allocation.
2. A `storage_source` requirement/reservation/assignment identifies that exact positive source lot/equipment position; a downstream batch may consume it without changing `lot.batch_id`.
3. Optional equipment usage must match the selected source equipment when the step requires active operational context.
4. Save preflight uses allocation-aware grouped availability.
5. Completion posts the issue through the guarded command.
6. Movement metadata identifies allocation and actual usage.
7. Posted actual rows become immutable except through correction workflow.

### 11.8 Finish, Release, And Restart

1. Finish/release command closes the current open usage at server time.
2. The assignment remains `assigned` when another session may be started later.
3. Restart creates a new usage session; it never clears the prior end time.
4. A separate final assignment-complete action requires no open session and changes the assignment to `completed`.
5. Linked reservation moves to `completed` only during final assignment/operation completion, not during a temporary pause.
6. Equipment becomes operationally idle only when condition, usage, reservation, and storage occupancy all allow it.

### 11.9 CIP, Cleaning, And Maintenance

Planned downtime:

- represented by maintenance/CIP/manual-block reservation

Actual downtime work:

- represented by maintenance/CIP/cleaning usage session

Rules:

- starting actual maintenance/CIP transitions condition atomically
- production usage and material receipt are blocked unless an explicit policy permits the operation
- completion records actor/time/result/note and updates condition
- CIP capability is validated before a CIP reservation/session is accepted
- ordinary CIP/cleaning start requires empty equipment, no positive material balance, no active material allocation, and no open production/process usage
- a reviewed clean-in-place-with-product policy is out of scope for Phases 1-3 and cannot be enabled by note/override alone
- a future maintenance-work-order module may link to `source_type/source_id`; it does not replace reservation/usage

### 11.10 Emergency Evacuation From Failed Equipment

Use a dedicated elevated workflow when material is stranded in `out_of_service` or decommission-pending equipment:

1. Preview locks source/destination equipment and exact source positions, then reports stock, allocations, destination capacity/content, chronology, and blockers.
2. Source may be `out_of_service` or decommissioned only for outbound movement; it cannot receive material or start production usage.
3. Active allocations block evacuation unless the same reviewed command atomically releases/recreates them against the destination position with full audit linkage.
4. Post requires `equipment.emergency.evacuate`, reason, incident/deviation reference, stable request key, and fresh preview hash.
5. The movement preserves lot identity, uses normal destination validation, and records before/after source position plus incident context.
6. Retirement/relocation remains blocked until evacuation and reconciliation leave the equipment empty.

### 11.11 Correction And Reversal

- preview is mandatory for material reversal and operational-history correction
- reversal scope is limited to supported original intents, never another reversal unless an explicit redo command is designed
- original posted movement is not mutated to represent correction state; reversal relation is derived from the compensating movement or a dedicated immutable link
- usage corrections create correction records plus a rebuildable effective projection and preserve the original session/timestamps
- wrong-equipment usage is corrected by voiding the original and creating a linked backdated session, never by changing effective equipment in untyped JSON
- posted output reversal uses a dedicated preview/post command, compensating movement, output-registry status transition, and cumulative-quantity recalculation
- posted material-actual correction requires preview; quantity/location changes reverse the original movement and post a replacement before effective execution rows change
- reasons and actor are mandatory
- stale preview hashes are rejected

### 11.12 Archive, Retirement, And Relocation

Archive/retire preview returns blockers:

- positive equipment stock
- active material allocation
- active/open reservation
- open usage session
- unresolved maintenance/CIP
- reversible movement dependency

Relocation requires:

- empty equipment
- no open allocation/reservation/usage
- an effective date and reason
- history preserving the former site
- server-now or authorized backdated effective time; future-dated relocation is rejected in Phases 1-3

Physical equipment history remains associated with the same equipment ID. The command closes the current location-history interval, inserts the new interval, and updates the current `site_id` projection atomically.

## 12. Command And Read API Design

All operational writes use versioned RPCs, derive tenant/actor server-side, and revoke direct browser table mutation. Every new function starts with the required JSON version comment, and every behavior/signature change increments that comment according to `docs/db/stored-function-versioning.md`; version numbers are not encoded in routine names.

### 12.1 Equipment Master Commands

```text
equipment_master_save(jsonb)
equipment_master_transition_lifecycle(uuid, jsonb)
equipment_master_change_condition(uuid, jsonb)
equipment_master_correct_state_event(uuid, jsonb)
equipment_master_legacy_review_preview(jsonb)
equipment_master_legacy_review_resolve(uuid, jsonb)
equipment_master_archive_preview(uuid)
equipment_master_archive(uuid, jsonb)
equipment_master_relocate_preview(uuid, jsonb)
equipment_master_relocate(uuid, jsonb)
```

### 12.2 Template And Certification Commands

```text
equipment_template_revision_create(jsonb)
equipment_template_revision_publish(uuid, jsonb)
equipment_template_revision_retire(uuid, jsonb)
equipment_certification_issue(jsonb)
equipment_certification_revoke(uuid, jsonb)
equipment_template_revision_get(jsonb)
equipment_certification_get(jsonb)
```

Publication validates the complete normalized revision and freezes it. Certification issue resolves the current equipment profile, stores its hash/evidence, and rejects invalid lifecycle, type, capacity, override, tenant, or effective-window combinations.

### 12.3 Requirement And Reservation Commands

```text
equipment_requirement_get(jsonb)
equipment_reservation_preview(jsonb)
equipment_reservation_save(jsonb)
equipment_reservation_reserve(uuid, jsonb)
equipment_reservation_confirm(uuid, jsonb)
equipment_reservation_cancel(uuid, jsonb)
```

Reservation save creates draft or updates fields on an existing draft/reserved/confirmed row without changing status. Reserve/confirm/cancel own status transitions and return the authoritative row plus conflict details. Start moves confirmed to `in_progress`; final assignment completion moves it to `completed`.

### 12.4 Assignment And Usage Commands

```text
batch_step_equipment_assignment_save(uuid, jsonb)
batch_step_equipment_assignment_replace(uuid, jsonb)
batch_step_equipment_assignment_cancel(uuid, jsonb)
batch_step_equipment_assignment_complete(uuid, jsonb)
equipment_usage_start(jsonb)
equipment_usage_finish(uuid, jsonb)
equipment_usage_cancel(uuid, jsonb)
equipment_usage_correction_preview(uuid, jsonb)
equipment_usage_correct(uuid, jsonb)
```

Do not keep a replace-all RPC that hard-deletes used rows.

### 12.5 Material Commands

Retain and version the current equipment-material RPC family.

```text
batch_step_output_definition_amend_preview(uuid, jsonb)
batch_step_output_definition_amend(uuid, jsonb)
batch_step_post_inventory_outputs(uuid, jsonb)
batch_step_output_reverse_preview(uuid, jsonb)
batch_step_output_reverse(uuid, jsonb)
batch_step_material_actual_amend_preview(uuid, jsonb)
batch_step_material_actual_amend(uuid, jsonb)
equipment_emergency_evacuate_preview(jsonb)
equipment_emergency_evacuate(jsonb)
```

The amendment command is the only way to introduce an ad-hoc released output identity after release. It requires authorization, reason, expected snapshot version/hash, and no incompatible posted-output history.

Add context without breaking existing v1 callers:

- reservation/assignment/usage IDs
- stable released output ID
- target batch/step
- handling usage session IDs

The existing lower-level `batch_step_complete_backflush` must not remain callable by application roles when a stricter public wrapper owns authorization and completion validation.

### 12.6 Read Models

```text
equipment_detail_get(uuid)
equipment_operational_state_get(jsonb)
equipment_schedule_board_get(jsonb)
equipment_availability_preview(jsonb)
equipment_usage_history_get(jsonb)
equipment_material_inventory_get(jsonb)
equipment_material_movement_get(jsonb)
equipment_plan_actual_reconciliation_get(jsonb)
```

State-changing JSON commands use a common envelope containing `schema_code`, `request_key`, command-specific expected row/effective version, optional fresh `preview_hash`, reason/override fields when required, and the typed command payload. Responses return `ok`, command receipt ID, authoritative entity/result, warnings/blockers, and stable controlled error code.

`equipment_schedule_board_get` should return one merged contract:

- equipment master/component state
- reservations
- actual usage sessions
- storage occupancy
- maintenance/CIP blocks
- conflicts and mismatch reasons

This avoids duplicating occupancy predicates in multiple Vue components.

## 13. Idempotency And Concurrency

Every write command accepts a stable `request_key`; the command receipt persists the normalized request hash and authoritative replay result.

Command behavior:

- same key + same normalized payload returns the original result
- same key + different normalized payload is rejected
- command serializes on `tenant + command + request_key` before checking for existing result
- after business locks are acquired, idempotency is rechecked before state-dependent failure

Add one shared `_equipment_operation_lock(uuid[])` helper. It resolves tenant-owned equipment, sorts IDs, and obtains the same database row/advisory lock class for master lifecycle/condition, reservation, assignment/usage, output, consumption, transfer, reversal, relocation, CIP/maintenance, and emergency-evacuation commands. Every command acquires it before validating mutable equipment condition, occupancy authorization, or destination eligibility.

### 13.1 Canonical Lock Order

All command families use one global order and omit classes they do not need:

```text
request-key lock
-> released requirement/output identity locks in stable ID order
-> equipment lifecycle/operation locks in stable equipment-ID order
-> lots in stable lot-ID order
-> equipment inventory positions in stable position order
-> equipment capacity locks in stable equipment-ID order
-> allocation rows
-> reservation / assignment / usage rows in stable ID order
```

The existing material invariant `lot -> equipment position -> allocation` remains intact inside this expanded order. No callable command may acquire the same lock classes in reverse order.

Because current material functions use older lock sequences, the new operation-lock order is deployed as one coordinated database gate across every equipment-addressing writer. Mixed old/new lock order is not allowed in production. Static lock-order tests enumerate all callable command functions and fail on a reversed or omitted lock class.

Database constraints remain the last defense for:

- reservation overlap
- actual usage overlap
- request-key uniqueness
- one active assignment per requirement slot

Preview is helpful UX but never the final concurrency authority.

## 14. Time And Interval Rules

- Business timezone is fixed to `Asia/Tokyo`.
- Browser timezone never changes stored or displayed business scheduling outcomes.
- UI local datetime input is parsed as JST through shared helpers.
- Operational events use `timestamptz`.
- Date-only commissioning/decommissioning fields use `YYYY-MM-DD`.
- All reservation and usage overlap logic uses half-open `[start,end)` intervals.
- An open actual usage interval ends at infinity for conflict enforcement and at `now()` for current display.
- Adjacent intervals where one ends exactly when another begins are allowed.
- Future activity remains a plan/reservation and does not post current inventory.
- Backdated actual commands require permission, reason, lot/equipment chronology checks, and conflict replay.

## 15. Quantity, UOM, And Capacity Rules

- Allocation quantity remains in the exact source inventory-position UOM.
- Volume-capacity calculation converts through canonical integer mL at calculation/output boundaries.
- Aggregate displayed beer volume uses L; unit/container volume uses mL when appropriate.
- Capacity UOM is a validated volume UOM, preferably a UUID FK.
- Do not compare numeric capacity values across different UOMs without conversion.
- Capacity checks include every positive lot/UOM position in the destination equipment.
- A non-convertible positive position is an integrity blocker, not zero volume.
- The authoritative capacity read uses posted movements or a synchronously reconciled projection under the same equipment-capacity lock.
- Reservation confirmation checks `current movement-derived contents + planned_load_volume_per_slot_ml <= working-volume limit` for allowed exact-lot destination/process continuation. `storage_source` withdrawal validates the exact positive source position instead; unrelated occupied destination/process intent is rejected before capacity calculation.
- Capacity reduction validates both current contents and confirmed future reservations through the linked released requirement's `planned_load_volume_per_slot_ml`; a capacity-dependent reservation without that value cannot be treated as quantitatively safe.

## 16. Permissions

Define capabilities independently of UI visibility:

| Capability | Typical holder | Actions |
|---|---|---|
| `equipment.read` | tenant user | view master, board, occupancy, history |
| `equipment.master.manage` | tenant admin | create/edit profile, lifecycle/condition transitions, calibration, relocation/archive preview and execution |
| `equipment.template.manage` | process/equipment admin | create/publish/retire immutable equipment-template revisions |
| `equipment.certify` | qualified supervisor/admin | issue/revoke exact-revision equipment certification |
| `equipment.schedule.manage` | scheduler/admin | create/confirm/cancel reservations |
| `equipment.usage.operate` | operator/admin | assign, start, finish actual usage |
| `equipment.material.move` | authorized operator/admin | preview/post same-site transfers |
| `equipment.material.allocate` | planner/admin | create/release material allocations |
| `equipment.correct` | admin/supervisor | backdate, correct usage, reverse movements |
| `equipment.maintenance.manage` | maintenance/admin | maintenance/CIP reservation and actual work |
| `equipment.emergency.evacuate` | incident supervisor/admin | outbound-only evacuation from failed equipment |

Rules:

- route/sidebar gates are UX only
- RPC permission checks are authoritative
- direct insert/update/delete on operational tables is revoked from normal application roles
- read RLS remains tenant-scoped
- security-definer functions set a safe search path and derive actor/tenant
- internal helpers and lower-level core functions are not executable by browser roles

## 17. Audit, Observability, And Reconciliation

Every command records a business event with:

- tenant
- actor
- command and schema version
- command receipt ID, request key, and normalized payload hash
- entity IDs
- before/after lifecycle state where applicable
- reason/notes
- reservation/assignment/usage/movement links
- success/failure code where supported

Committed success and controlled business-block results are recorded with the command receipt. Unexpected database/system exceptions roll back transactional audit writes and must be captured by database/platform observability with request/correlation ID; the design does not claim PostgreSQL can autonomously persist a failed transaction's audit row.

Required alerts/read checks:

- negative equipment inventory
- allocation deficit
- tank content above working capacity
- positive stock in inactive/retired/non-storage equipment
- active usage on maintenance/retired equipment
- overlapping actual usage
- assignment without satisfied requirement
- linked actual outside reservation window
- stale active reservation after completed usage
- projected inventory differing from movement-derived balance
- storage occupancy mirror differing from movement-derived positive balance
- output registry cumulative quantity differing from movement-derived effective output
- certification whose stored equipment-profile hash no longer matches current correctness-critical equipment data
- overlapping/missing equipment location-history intervals

Daily or on-demand reconciliation must not mutate ledger truth silently. It reports and routes corrections through approved commands.

## 18. UI Grand Design

### 18.1 Equipment Master

Show:

- authoritative equipment type
- derived capabilities/profiles
- site and lifecycle
- operational condition
- current derived utilization
- current contents and allocation summary
- active/upcoming reservations
- recent usage/movements
- calibration state/version
- record archive state and legacy-migration review blockers

Actions are disabled or redirected to controlled workflows when stock/history blocks ordinary editing.

Base/profile save is one transaction. Save is disabled while the selected detail/profile is still loading, and stale detail responses cannot overwrite a newer selection.

### 18.2 Equipment Template And Certification

Provide controlled administration for:

- draft revision creation and complete normalized diff
- publication/retirement with immutable revision hash
- equipment certification issue/revoke/expiry and evidence
- current equipment-profile hash versus certification hash mismatch
- impacted released requirements and future assignments

Publishing and certification actions require their dedicated permissions and cannot be performed through ordinary equipment master save.

### 18.3 Recipe And Release Authoring

Recipe/step editors expose equipment use role, type/template/capability selector, quantity, exclusivity policy, planned per-slot load, content policy, and output destination-requirement link. Batch release and manual-step creation issue stable requirement/output IDs server-side and display validation errors before activation.

### 18.4 Schedule Board

Render separate visual types:

- planned reservation
- actual usage
- storage occupancy
- maintenance/CIP
- conflict/mismatch

Do not render an assigned-but-not-started row as actual usage.

The board uses one backend merged read model and fixed JST. It models `exclusive_use`, draft policy, open usage, and linked mismatch consistently.

Reservation editing shows the typed use role/content identity. Occupied source withdrawal is visually distinct from occupied destination/process conflict; the UI cannot downgrade exclusivity or remove authoritative requirement/slot links.

### 18.5 Batch Step Execution

Separate actions:

- Select/Assign Equipment
- Start Use
- Finish Use
- Start Another Session

Display requirement satisfaction per requirement row, not only total counts.

Material input/output selectors show:

- requirement match
- reservation match
- active usage match
- equipment condition
- occupancy/lot
- available/capacity
- explicit reason when disabled

Posting an equipment-required output requires a valid stable released-output ID and appropriate equipment context.

### 18.6 Equipment Material Inventory

Continue to show exact positions and allocations.

Add:

- derived occupancy status/start
- reservation/assignment/current-usage context
- capacity utilization percentage
- integrity warnings
- paginated server query

### 18.7 Equipment Material Movements

Add:

- reservation/assignment/usage context selection
- optional handling equipment selection/start
- localized blocker codes
- movement detail and audit links
- signed equipment-relative quantities
- real server pagination and date/intent/material/lot/batch filters
- elevated emergency-evacuation preview/post entry only for authorized incident roles

### 18.8 Equipment Detail / Operational View

Provide a unified read-only view accessible from all equipment-related pages:

- master/profile
- component state
- current contents
- material allocations
- current/upcoming reservations
- open/recent usage
- recent movements/reversals
- calibration
- warnings and reconciliation status

## 19. Compatibility Rules

- Existing `mst_equipment.id` remains stable.
- Current routes remain available during phased migration unless explicitly gated.
- Current equipment-material/output v1 APIs remain available until v2 callers are deployed, the affected step/data passes migration, and regression tests pass. V1 remains one-post-per-step and cannot opt into sequential split semantics accidentally.
- Existing assignment rows remain readable as legacy records.
- Existing `equipment_status` remains a compatibility value; new commands prevent ordinary UI from manually using it as the full utilization truth.
- Existing `equipment_kind` remains a derived compatibility classification until every tank/storage consumer uses the authoritative `stores_inventory`/profile-capability read model. EquipmentMaster, Batch Packing, output posting, inventory, and measurement callers are included in the cutover inventory.
- Current `移入出登録`, product movement, tax decisions, lot split/reuse, rollback, and fast-post contracts remain site-level and equipment-isolated.
- No migration may rewrite `lot.batch_id` when material is used by another batch.
- No migration may reinterpret ambiguous planned assignment timestamps as certified actual usage.
- No caller cutover may occur before its replacement command/read model is deployed; no write privilege is revoked before the matching UI/RPC path is live.

## 20. Migration And Rollout Plan

### Phase 0: Documentation And Production Gate

- approve this grand design
- inventory all equipment-related direct table writes and executable RPC ACLs
- inventory all movement writers that can address equipment positions
- inventory every direct reservation/equipment/assignment write and every literal `equipment_kind = 'tank'` consumer
- capture current production signatures, grants, and representative equipment/material behavior
- run master/lifecycle, UOM/profile/calibration, template, reservation/assignment, and output-identity migration previews; classify every ambiguous row
- keep incomplete equipment write routes gated

### Phase 1: Harden Existing Model

No new usage table is required yet. Command receipt, output registry, lifecycle/location compatibility, and safety structures may be added.

- add the generic command receipt and shared equipment-operation lock to every equipment-addressing writer
- add transactional equipment master save/lifecycle/condition/archive/relocation commands, record archive fields, location history, and deterministic reviewed legacy-status bootstrap
- fix code uniqueness and tenant/site/type constraints
- fix capacity/UOM validation
- add Phase-1 calibration status and compatibility calculation wrapper
- block dangerous master mutation with stock/history
- add reservation draft/reserve/confirm/cancel commands and migrate schedule-board writes
- add the authoritative storage/profile-capability read model and migrate literal-kind safety consumers
- standardize JST and `[)` intervals
- stop hard-deleting used assignments/material actuals
- add request-key serialization and payload-hash validation
- add stable released-output IDs, output registry, legacy output reconciliation, output-identity locking, cumulative tolerance, and output reversal
- close caller-index output-policy bypass and posted-actual divergence
- add outbound-only emergency evacuation before stricter failed-equipment lifecycle guards can strand material
- add audit events and focused contract tests
- deploy in this order: additive schema/helpers -> preview/backfill/quarantine -> replacement RPC/read models -> compatible UI -> dual-read verification -> privilege/core-RPC revocation -> final constraints
- revoke direct operational DML and lower-level backflush execution only after every current caller has passed the replacement-path gate

Exit gate:

- current behavior is safe even before richer usage-session UI is enabled
- no active caller depends on revoked table/core-function writes, every legacy output is mapped/quarantined/closed, and no unresolved master row is operational

### Phase 2: Normalize Requirements And Actual Usage

- add immutable equipment-template revisions and equipment certification
- add template revision/certification commands, permissions, administration UI, and invalidation checks
- create released requirement rows
- update recipe/step authoring, batch release, and manual-step creation to emit typed use/content policy and stable IDs
- add requirement/reservation/assignment links
- create usage session, effective-interval, and correction structures
- migrate unambiguous legacy usage rows
- classify ambiguous legacy rows as `legacy_unverified`; do not fabricate actual times
- add atomic assign/start/finish/correct commands
- add the partial actual-usage exclusion constraint on effective intervals
- change schedule board to render usage sessions, not assignment timestamps

Exit gate:

- planned selection and actual time are fully distinct and traceable

### Phase 3: Integrate Material And Occupancy

- link stable-ID output, consumption, transfer, and reversal to reservation/assignment/usage context
- add storage occupancy to the schedule read model
- add optional handling-equipment usage for transfers
- add plan-versus-actual reconciliation
- enforce allocation-aware preflight at material-actual save

Exit gate:

- a movement can be traced from requirement and plan through actual equipment and material positions

### Phase 4: Calibration And Operational Maturity

- version calibration records
- store calibration ID/hash and measured temperature on actual measurements
- add maintenance work-order integration if required
- add predictive availability/expected-empty planning only after operational data quality is proven

## 21. Legacy Data Reconciliation

Migration is preview-first and produces a durable report with source row, proposed target, ambiguity code, blocker, and operator resolution. Apply uses the reviewed report hash; it never guesses a different mapping at execution time.

### 21.1 Equipment Master And Lifecycle

Reconcile:

- tenant-wide normalized duplicate equipment codes
- nullable/invalid equipment type and legacy kind-to-type mapping
- cross-tenant site/type references and missing storage profiles
- text capacity UOM to tenant/global UOM UUID, including ambiguous codes
- invalid maximum-working-volume relationships and capacity below current content
- legacy lifecycle/status/date combinations through the Phase-1 truth table
- `{}` calibration as `not_configured` and malformed non-empty calibration as `invalid_legacy`

Ambiguous or unsafe rows are quarantined from operational commands, not silently forced active. Add columns nullable, backfill reviewed rows, validate `NOT VALID` constraints where supported, cut over callers, then enforce not-null/final constraints.

### 21.2 Template And Certification

- create an initial immutable revision from each current template's complete type/capacity/UOM/resolved-capability document
- freeze the capability-registry/type-profile snapshot used for its normalized hash
- do not auto-certify equipment merely because type/template codes match
- create grandfathered certification only from reviewed evidence; otherwise require normal certification before revision-specific assignment

### 21.3 Released Output And Movement

- create immutable stable-ID compatibility mappings for active/unposted legacy snapshots without rewriting them
- backfill the output-post registry from posted movement lines and legacy output-index metadata
- reconcile registry quantity/lot/movement identity to ledger truth
- quarantine ambiguous mapping and forbid additional v2 post until resolved
- keep completed legacy one-post steps closed when no safe split identity can be reconstructed

### 21.4 Reservation And Assignment

Classify existing `batch_equipment_assignment` rows:

| Legacy shape | Migration |
|---|---|
| `in_use`, credible start, no end | create open usage candidate requiring operator confirmation |
| `done`, credible start/end | create completed usage session with `legacy_migrated` source |
| `assigned`, linked reservation, no confirmed physical event | keep assignment only; create no actual usage |
| released/restarted or contradictory times | mark `legacy_unverified`; preserve original row and require review |
| cancelled before use | keep terminal assignment; no usage session |

Migration records source IDs and never deletes the legacy source until acceptance and retention policy are approved.

Existing reservations receive typed use-role/content context only when it is provable from released requirement, assignment, and movement evidence. Otherwise they remain legacy display/block records and cannot authorize new material or usage commands.

### 21.5 Location And Inventory

- seed one current location-history interval from existing equipment site and created/commissioned evidence; mark uncertain start as legacy-derived
- movement rows retain their posted site and are never rewritten to follow current equipment location
- derive existing tank contents only from posted movements/projection reconciliation; do not create quantity from assignments or reservations
- require empty/current-position reconciliation before relocation or emergency-evacuation cutover

No legacy source column/table is dropped until acceptance, rollback window, and retention policy are approved.

## 22. Validation Strategy

### 22.1 Database Contract Tests

Command receipt and locking:

- create/update/terminal commands replay the stored authoritative result for same command/key/hash after state advances
- same command/key with changed normalized payload conflicts; the same key may be used safely by a different command code
- controlled blocker result is committed/replayed while unexpected SQL failure rolls back the receipt
- concurrent same-key and different-key requests serialize correctly
- every equipment-addressing command acquires the shared operation lock in canonical order before mutable-state validation
- mixed/reversed legacy lock order is rejected by static/runtime concurrency coverage

Equipment master:

- tenant-wide trimmed/case-insensitive duplicate equipment code rejected regardless of industry
- cross-tenant site/type rejected
- non-volume capacity UOM rejected
- cross-UOM capacity correctly converted or rejected
- partial base/profile save impossible
- site/profile/archive/capacity mutation blocked with live stock/history
- lifecycle commands produce the defined legacy-field projection and one append-only state event under retry
- archive accepts only an unused draft; decommission/reactivate/retire follow the allowed transition graph
- direct writes to legacy `is_active` / `equipment_status` compatibility fields are rejected
- every legacy lifecycle combination maps, quarantines, or requires review according to the bootstrap truth table
- new master begins active-record/draft-lifecycle and cannot activate through ordinary save
- archive persists record status/actor/time/reason and cannot be confused with draft/inactive lifecycle
- relocation closes/inserts non-overlapping location intervals and rejects future effective time
- `{}` calibration maps to not-configured; malformed legacy calibration is quarantined; measurement returns calibration identity/hash
- condition/lifecycle matrix and multiple maintenance-session completion behavior are enforced

Requirement and capability:

- parent type, leaf type, immutable template revision, allowed instance override, and typed-column precedence resolve deterministically
- unknown capability/operator, invalid value type, and incompatible numeric UOM are rejected
- a template edit creates a new immutable revision/hash and does not change a released requirement or existing certification
- assignment requiring a template revision rejects missing, expired, revoked, different-revision, or hash-mismatched certification
- published template revision remains unchanged after mutable type/template edits because its complete type/capacity/UOM/registry/profile document is frozen
- revision create/publish/retire and certification issue/revoke enforce permissions, uniqueness, effective intervals, and invalidation
- recipe release and manual-step creation emit stable requirement/output IDs and destination-requirement links
- active assignment uniqueness is enforced per requirement slot while completed/replaced/cancelled history remains
- requirement/slot, tenant ownership, type/template selector, use-role/content-policy, and server-derived exclusivity constraints reject malformed direct calls

Reservation and usage:

- adjacent `[)` intervals allowed
- overlapping exclusive intervals rejected
- non-exclusive policy honored
- concurrent starts serialize correctly
- invalid/maintenance/retired equipment rejected
- linked reservation ownership/status/time validated
- reservation draft/reserve/confirm/cancel and assignment save/replace/cancel/complete transitions reject skipped or caller-written statuses
- restart creates a second session
- finishing one session is a pause when the assignment remains active; only final assignment completion closes the assignment/reservation
- completed usage cannot be overwritten/deleted
- correction changes the effective interval without mutating the raw session or double-counting time
- correction-head supersession is linear and a stale head/version is rejected
- void correction excludes the effective projection from conflicts while cancelled/completed history continues to block its actual interval
- corrected effective intervals and concurrent starts cannot overlap under the same equipment lock/constraint
- wrong-equipment correction requires void plus linked backdated replacement and locks both assets
- occupied `storage_source` exact-lot withdrawal may confirm, while unrelated destination/process intent is blocked
- empty-required, exact-lot continuation, released-output destination, process-in-place, QC, and transfer-support content rules are independently tested
- planned load is per slot, checked against the selected equipment working-volume limit, and positive claims require exclusive reservations in Phases 1-3
- multi-slot equal-load and separately released unequal-load requirements validate without total/per-slot ambiguity

Material integration:

- required output policy cannot be bypassed by caller index
- top-level movement-family schema remains unchanged while nested operation context round-trips through reads and reversal eligibility
- split actual outputs preserve one released output ID, globally unique split keys, and validated cumulative effective quantity
- duplicate/reordered split retries return the original result, while same-key changed payloads conflict
- sequential and concurrent different-key splits serialize on output identity and cannot exceed released tolerance
- reversal reduces effective cumulative output without mutating the original output line
- each output split creates one distinct sibling produced lot linked by released output/batch/step context
- active/unposted legacy output receives stable identity; posted legacy lines map to registry or quarantine; unmapped quantity cannot be reposted
- v1 one-post and v2 sequential-split callers remain isolated during cutover
- output reversal and posted-material-actual amendment use compensating movements and preserve original rows
- output-definition amendment rejects unauthorized callers, stale snapshot hash/version, duplicate identity, and incompatible posted history
- existing posted output rejects changed payload
- allocation-aware preflight matches completion behavior
- matching reservation can authorize intended transfer
- unrelated reservation blocks transfer
- handling equipment context validated
- backdated-before-lot transfer rejected
- future actual movement rejected or routed to planning
- concurrent same-key request returns original success
- reversal-of-reversal rejected unless an explicit redo command exists
- posted movement remains immutable
- occupied CIP is rejected; failed-equipment outbound evacuation succeeds only with elevated permission and valid allocation/destination handling

Permissions:

- direct DML rejected
- internal/core RPC rejected for browser roles
- each capability allows only its intended commands
- cross-tenant references rejected even when UUID is known
- template/certification and emergency-evacuation capabilities are independently enforced
- schedule/equipment/assignment UI cutover passes before direct DML and lower-level RPC execution are revoked

### 22.2 Frontend Tests

- rapid master-row selection cannot cross-load tank profiles
- save disabled while detail/profile is loading
- new equipment save remains draft; lifecycle, condition, archive, relocation, and legacy-review actions use commands and display blockers
- template revision publication/certification UI shows immutable hash, evidence, permissions, and stale-profile invalidation
- planned assignment does not render as actual
- Start uses server-returned actual time
- release/restart preserves prior session
- JST display/input is invariant under browser timezone
- requirement satisfaction is per requirement slot
- occupied tank appears on board
- occupied source withdrawal and occupied destination conflict render differently and retain typed content context during drag/edit
- caller cannot toggle authoritative exclusivity/use role or remove requirement/slot linkage
- disabled equipment/material options show localized reason
- stale version and stale preview conflicts produce recoverable UX
- pagination reaches records beyond the first 500 rows
- v1 closed output and v2 sequential split UI cannot invoke the wrong posting contract
- failed-equipment evacuation is hidden from ordinary roles and requires incident/reason/preview confirmation

### 22.3 Reconciliation Tests

- movement-derived and projected balances match by equipment position
- storage occupancy matches positive movement-derived equipment balance
- schedule merged read returns identical conflict decisions to write commands
- plan/actual reconciliation identifies early/late/different-equipment/unplanned cases
- output registry effective quantity/lot identity matches immutable movement/reversal truth
- location history has one current interval matching master site
- command receipts link to entity events/audit and reproduce stored command results
- certification profile hashes reconcile to current correctness-critical master values

### 22.4 Migration And Performance Tests

- production-like preview classifies every master, lifecycle, template, reservation, assignment, output, calibration, and location row with no silent omission
- apply requires the reviewed preview hash and is repeatable/idempotent
- rollback before final constraint/write revocation restores old callers without deleting new audit/mapping evidence
- merged schedule/occupancy query, output cumulative lookup, equipment detail, and reconciliation remain within agreed latency on production-scale movement/history volume
- exclusion constraints, output identity locks, and shared equipment-operation locks are exercised under multi-session contention without deadlock

## 23. Rollout Gates

Do not promote unrestricted equipment writes until all are true:

- transactional equipment master commands are deployed
- command receipt and shared operation lock are deployed across every equipment writer
- dangerous master mutations are guarded
- legacy master/lifecycle/UOM/calibration/template/location rows are mapped, resolved, or operationally quarantined
- lower-level/backdoor RPC and direct-table writes are closed
- actual usage overlap is concurrency-safe
- posted execution history cannot diverge from movement truth
- JST and `[)` rules are consistent
- allocation-aware equipment decreases have complete coverage
- product-movement isolation regression passes
- request-key concurrency tests pass
- reservation/assignment replacement APIs and schedule/UI cutover pass before DML revocation
- every existing posted output is registry-mapped, explicitly quarantined, or closed to new posting
- template publication/certification and recipe/manual-step stable-ID release paths pass authorization and contract tests
- storage occupancy reconciliation passes
- occupied-CIP rejection and failed-equipment evacuation tests pass
- location-history and output-registry reconciliation pass
- permissions and audit events pass contract tests
- production-like data migration preview reports no unexplained blocking rows
- production-scale schedule/occupancy/output reads and contention tests meet the approved operational threshold

## 24. Acceptance Criteria

### Registration

- An authorized user can create equipment and required profiles atomically.
- Invalid type/site/UOM/capacity/calibration combinations are rejected server-side.
- Used equipment cannot be relocated, deactivated, retyped, or stripped of profile in a way that strands stock/history.
- Lifecycle, condition, derived utilization, and legacy compatibility state remain distinguishable and auditable.
- New equipment is draft until explicit commissioning/activation; archive is separately represented and relocation preserves non-overlapping location history.
- Legacy equipment is either safely mapped, reviewed, or quarantined before becoming operational under the new model.

### Planning

- Each released requirement is stable and independently satisfiable.
- Template-bound requirements preserve an immutable template revision/hash and validate exact equipment certification.
- Published revisions are self-contained for type/capacity/UOM/capability matching and have controlled administration/certification paths.
- Reservation conflict decisions use JST and `[)` consistently in UI and database.
- Draft, exclusive, non-exclusive, maintenance, and CIP semantics are explicit.
- Occupied storage allows exact-lot source withdrawal and approved exact-content process/continuation, while unrelated destination/process intent remains blocked.

### Actual Usage

- Assignment does not create actual time.
- Start/finish is server-controlled, auditable, and concurrency-safe.
- Pause/restart preserves multiple sessions.
- Completed history cannot be hard-deleted or silently reopened.
- Corrections preserve raw history while all normal reads and conflict checks use one corrected effective interval.
- Wrong-equipment correction is represented by void plus linked replacement, never by silently moving an interval to another asset.

### Material Operations

- Equipment output/consumption/transfer identifies valid operational context when required.
- Storage endpoints and handling equipment have distinct semantics.
- Capacity, content, allocation, chronology, and reservation checks are authoritative.
- Cumulative split output posting is serialized by stable output identity and cannot exceed released tolerance under retries or concurrency.
- Each destination split has explicit produced-lot identity; output reversal and posted-material correction use compensating movements.
- Posted physical truth cannot diverge from editable UI rows.

### Maintenance, Failure, And Relocation

- Ordinary CIP/cleaning cannot start over positive material, active allocations, or open process use.
- Failed/out-of-service equipment can evacuate material outbound through one elevated audited command without reopening inbound/production eligibility.
- Relocation is empty-only, effective-history preserving, and not future-dated before scheduled relocation is designed.

### Scheduling And Visibility

- The board shows plan, actual use, storage occupancy, maintenance/CIP, and conflicts separately.
- A tank with positive contents is not shown as simply idle.
- Equipment detail traces requirement -> reservation -> assignment -> usage -> movement -> lot.

### Security And Audit

- Normal browser roles cannot bypass commands through direct DML or lower-level RPCs.
- Every state-changing command records actor, time, reason/context, request key, and linked entities.
- Same-key retries are deterministic under concurrency.
- A durable command receipt, not a best-effort audit row, owns payload-hash comparison and authoritative replay result.

### Migration And Compatibility

- Existing callers remain functional until replacement RPC/UI deployment and data reconciliation complete.
- Direct DML/core-RPC privileges are revoked only after caller cutover verification.
- Legacy output, lifecycle, template, calibration, assignment, and location data is mapped, quarantined, or closed according to reviewed migration evidence.

## 25. Expected Implementation File Areas

Later implementation is expected to touch, after a new implementation spec is approved:

- `DB/ddl/mst_equipment.sql`
- `DB/ddl/mes_recipe.sql`
- `DB/ddl/audit_logs.sql` or an additive command-receipt DDL file
- additive equipment template-revision/certification, requirement, usage/effective/correction, lifecycle-event, and calibration DDL files
- additive output-identity compatibility/output-post-registry and equipment-location-history DDL files
- batch release/manual-step/recipe-validation functions that create released requirements and stable outputs
- equipment template revision/certification and equipment reservation transition function files
- shared command-receipt and equipment-operation-lock helpers
- `DB/function/73_public.batch_step_save_equipment_assignments.sql`
- `DB/function/72_public.batch_step_complete_backflush.sql`
- `DB/function/95_public.transactional_rpc_security_hardening.sql`
- `DB/function/98_public.batch_step_save_material_actuals.sql`
- `DB/function/100_public.batch_step_post_inventory_outputs.sql`
- `DB/function/109_public.equipment_material_position.sql`
- `DB/function/110_public.equipment_material_commands.sql`
- `DB/function/111_public.equipment_material_read_models.sql`
- `DB/function/65_public.get_volume_by_tank.sql` and additive calibration-aware calculation function
- new equipment master/reservation/usage/read-model function files
- equipment contract and concurrency tests
- `beeradmin_tail/src/views/Pages/EquipmentMaster.vue`
- recipe/step/template editing components that author equipment requirements and output destination links
- `beeradmin_tail/src/views/Pages/EquipmentScheduleBoard.vue`
- `beeradmin_tail/src/views/Pages/BatchStepExecution.vue`
- `beeradmin_tail/src/views/Pages/EquipmentMaterialInventory.vue`
- `beeradmin_tail/src/views/Pages/EquipmentMaterialMovements.vue`
- `beeradmin_tail/src/views/Pages/BatchPacking.vue` and every literal tank-kind/storage-capability consumer
- shared JST, request-key, error, and permission helpers
- router/sidebar/locale files

Implementation must be split into phase-specific tasks; this file list is not authorization for one large unreviewed change.

## 26. Final Decisions

- Preserve the current master -> reservation -> assignment foundation, but give assignment selection semantics rather than actual-time semantics.
- Add append-only actual usage sessions in the normalized phase because one assignment may have multiple uninterrupted use intervals.
- Keep inventory movements as physical truth and material allocation as quantity intent.
- Derive storage occupancy from posted equipment-held balances; any session mirror is non-authoritative and reconciled.
- Make `equipment_type_id` authoritative and treat `equipment_kind` as compatibility/derived classification.
- Make normalized equipment code unique tenant-wide; industry does not create a second namespace.
- Separate durable lifecycle/condition from derived reserved/in-use/occupied utilization.
- Maintain legacy `is_active` / `equipment_status` through one database-owned compatibility projection; callers cannot edit them independently.
- Bootstrap legacy lifecycle through preview/review/quarantine, keep record archive separate from physical lifecycle, and preserve state/location history.
- Resolve template-bound requirements against self-contained immutable equipment-template revisions/hashes and exact controlled equipment certification.
- Use stable released requirement IDs and stable output IDs; never trust caller array position as domain identity.
- Persist output split identity in a registry linked to immutable movement lines; create one produced sibling lot per destination split and migrate/quarantine every legacy posted output before v2.
- Treat planned load as a per-slot claim; positive claims are exclusive until a separately designed shared-capacity policy exists.
- Serialize every split output against its released output identity and enforce cumulative posted tolerance across request keys.
- Represent pumps/hoses/fillers used for transfer as handling usage, not inventory source/destination positions.
- Preserve each movement family's top-level metadata schema and nest versioned equipment operation context within it.
- Apply usage corrections through append-only correction events and one constrained effective-interval projection; never create overlapping replacement sessions that double-count use.
- Use typed equipment-use/content roles: exact-lot source withdrawal may use occupied equipment, while unrelated destination/process intent remains blocked until a typed planned-empty contract exists.
- Use fixed JST and half-open `[start,end)` intervals everywhere.
- Use one durable command receipt for idempotent replay and one shared operation lock across every equipment-addressing command.
- Use transactional, role-checked command RPCs and revoke direct operational mutation only after data/caller cutover gates pass.
- Require empty-safe CIP and provide an elevated outbound-only evacuation workflow for failed equipment.
- Preserve started/completed/posted history through append-only correction and reversal.
- Serialize command request keys before state-dependent checks so concurrent retries return the original result.
- Keep current product movement and liquor-tax behavior isolated from equipment-held inventory.
- Implement safety hardening before adding normalized planning/actual tables or promoting equipment writes.

## 27. Open Product Decisions

These choices require business confirmation before the related phase:

- whether all transfer-support operations require recorded pump/hose usage or only configured high-risk operations
- whether Phase 4 should allow a production tank to be confirmed for future use while currently occupied under a typed, versioned planned-empty/transfer contract
- which equipment usage kinds may be non-exclusive
- whether CIP can be batch-linked by default or only manually linked
- which roles may backdate actual usage or movements, and the allowed backdate window
- whether calibration versioning is legally/audit required for every filling measurement or only configured equipment
- whether historical ambiguous assignment rows need operator reconciliation or can remain legacy-only display records
