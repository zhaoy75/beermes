# Raw-Material Stocktake Functions

## Purpose

These versioned functions implement a full-site, site-held raw-material stocktake without directly overwriting inventory. They use `public.inv_stocktake`, `public.inv_stocktake_line`, and `public.inv_stocktake_count_entry`; reviewed differences are ordinary posted adjustment movements.

Equipment-held positions and partial/material-subset cycle counts are outside the first-release boundary.

## Read Functions

- `inventory_stocktake_list_get(jsonb)` returns header rows and progress.
- `inventory_stocktake_count_get(uuid, jsonb)` returns the counter-safe blind model.
- `inventory_stocktake_detail_get(uuid)` returns the stage-appropriate model. During `counting` it delegates to the blind model even for an administrator, so expected and variance fields do not cross the API boundary.

Authenticated application roles have no direct table `SELECT`; reads go through these functions.

## Command Functions

| Function | Required document fields | Result |
|---|---|---|
| `inventory_stocktake_create(jsonb)` | `site_id`; optional draft id/version and notes | creates or edits a draft |
| `inventory_stocktake_start(uuid,jsonb)` | `expected_row_version` | captures the snapshot and starts the site freeze |
| `inventory_stocktake_unexpected_add(uuid,jsonb)` | header version, raw material, material-compatible UOM, existing lot or `new_lot_doc` | adds an unexpected line |
| `inventory_stocktake_count_save(uuid,jsonb)` | header version and rows with line version, non-negative quantity, request key | appends immutable count rounds |
| `inventory_stocktake_submit(uuid,jsonb)` | header version | validates completeness and opens review |
| `inventory_stocktake_review_save(uuid,jsonb)` | header/line versions, reason fields | accepts the latest count round |
| `inventory_stocktake_recount(uuid,jsonb)` | header version, line IDs, reason | clears acceptance, retains history, returns to counting |
| `inventory_stocktake_post_preview(uuid,jsonb)` | stocktake id | returns totals, authoritative version, and preview hash |
| `inventory_stocktake_post(uuid,jsonb)` | version, preview hash, request key | posts differences atomically |
| `inventory_stocktake_cancel(uuid,jsonb)` | version and reason | preserves history and releases the freeze without movement |

All quantities are PostgreSQL `numeric(24,6)`. Clients send decimal strings and must not recompute variances using binary floating point.

For a new unexpected lot, `new_lot_doc.attr_values` is an array of typed lot-attribute values. The server rejects duplicate or unassigned attributes, requires exactly one value column per attribute, and requires every active material-type-required attribute. It also validates the value column against `attr_def.data_type`, definition UOM, numeric bounds, text regex/allowed values, date/timestamp shape, and active `type_def`/`registry_def` reference domain. A timestamp attribute must contain an explicit timezone; a date attribute remains `YYYY-MM-DD`. Submission also requires a positive latest count for an unresolved new lot.

Because a stocktake may remain open while attribute definitions change, posting repeats the complete assigned/required/typed validation under the locked stocktake immediately before creating each new lot. It then persists the accepted attribute payload through the normal lot-attribute helper in the same transaction as its increase adjustment. A compatible inventory UOM is the material base UOM or a UOM with the same dimension, base code, and valid conversion factors.

## Snapshot and Freeze

`_inventory_stocktake_site_snapshot(uuid,uuid)` captures every positive raw-material `inv_inventory` position at the site with `equipment_id is null`, plus canonical movement/projection hashes and affected-lot reconciliation state.

The concurrency protocol is:

- stocktake start/post/cancel take an exclusive transaction advisory lock for tenant + site;
- normal inventory-effective commands take the corresponding shared lock and assert that no stocktake is active;
- movement header/line and inventory projection triggers enforce the same freeze at the database boundary;
- only the locked stocktake in internal `posting` state may bypass the freeze for its validated adjustment rows.

Post revalidates preview, snapshot hashes, accepted entry identity, lot totals, and non-negative results. Positive and negative differences use separate movement headers because direction belongs to the header.

## State Machine

```text
draft -> counting -> review -> posting -> posted
           ^          |
           +-- recount+
draft/counting/review -> cancelled
```

`posting` is transaction-internal. It is not an application-requestable state. Posted and cancelled records are immutable audit history.

## Security

- Functions derive tenant and actor from authentication context.
- Direct table mutation is revoked from authenticated roles.
- Tables use forced RLS; commands still validate ownership and referenced objects.
- Composite tenant-safe foreign keys are intentionally not part of this release.

## Error Families

- `IST001`-`IST004`: internal lock/snapshot preconditions.
- `IST101`-`IST103`: read-model state/not-found errors.
- `IST201`-`IST250`: command input, state, reconciliation, reason, UOM, new-lot attribute, and posting errors.
- `IST409`: stocktake freeze or optimistic concurrency conflict.

All public functions carry JSON version comments as required by `docs/db/stored-function-versioning.md`.
