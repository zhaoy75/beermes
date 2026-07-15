# Batch-Step Material Consumption Functions

## Purpose

Saving `mes.batch_material_actual` records what an operator entered; it does not itself change inventory. These functions make selected `exact` or `estimate` actuals inventory-effective through a posted `production_issue`. Existing backflush consumption remains part of the atomic step-completion path.

## Durable State

Each actual has explicit outcome and movement claims:

- `consumption_outcome`: `used` or `no_use`;
- `no_use_reason`: mandatory for a planned zero/no-use result;
- `inventory_issue_movement_id` / `inventory_posted_at`;
- `inventory_reversal_movement_id` / `inventory_reversed_at`;
- `inventory_correction_of_movement_id`.

The issue reference is the one-time posting claim. Movement metadata alone is not authoritative. A claimed row cannot be deleted or have its inventory identity edited.

Migration backfills only one unambiguous issue whose tagged lines sum exactly to the actual quantity at six-decimal precision and whose material, UOM, and batch all match the actual. A replay conservatively clears invalid issue/reversal claim pointers installed by older migration logic while retaining the source movements and actual row; the row then remains unresolved for explicit business repair. The migration emits repaired/linked/reversed/unresolved diagnostics before validating the final outcome/claim constraints.

## Preview and Post

```sql
batch_step_material_consumption_preview(uuid, jsonb) returns jsonb
batch_step_material_consumption_post(uuid, jsonb) returns jsonb
```

Preview accepts distinct `actual_ids` and returns the deterministic source plan, batch/step versions, source site, totals, and `preview_hash`. Duplicate IDs are rejected before allocation so one actual cannot be applied twice in one issue.

Post requires:

- the same actual IDs;
- current `expected_batch_row_version` and `expected_step_row_version`;
- the preview hash;
- a stable request key.

`exact` requires the saved lot/source position. `estimate` allocates deterministically using the server FIFO policy. A post locks batch, step, actuals, lots, positions, and allocations; checks the site stocktake freeze; reserves each actual's durable issue claim; posts one issue; updates lot/inventory; and returns the authoritative references. The deferred claim guard requires the sum of matching issue lines, rounded to six decimals, to equal the actual quantity. Stale preview, quantity, version, duplicate ID, or prior claim fails atomically.

Ordinary preview/post rejects a `completed`, `skipped`, or `cancelled` step and a `finished` batch. `correction_mode` is not client authority: completed-step posting is enabled only by transaction-local context set inside the tenant-admin correction command.

## Reversal and Correction

- `batch_step_material_consumption_reverse(uuid,jsonb)` performs a reasoned reversal only for an effective exact/estimate issue before step completion.
- `batch_step_material_consumption_correction_preview(uuid,jsonb)` previews a full replacement event.
- `batch_step_material_consumption_correction_post(uuid,jsonb)` is the only correction path for completed or backflush usage. It atomically reverses the original and records replacement used/no-use actuals without reopening completed-step future demand.

Correction locks and revalidates the batch, step, and original issue before reversing it. An issue with an effective reversal or any existing correction row is not eligible for another correction. For a plan-linked replacement, material and UOM are derived from the locked plan; supplied material/UOM and the selected lot must match that identity. Posted facts are never updated in place. Every correction retains issue, inverse adjustment, and correction-of claims.

## Completion Gate

`_batch_step_material_consumption_assert_complete` rejects a terminal step when:

- a positive actual is unposted or reversed without replacement;
- an active material plan lacks effective posted use and lacks an explicit reasoned no-use row;
- legacy movement linkage is ambiguous.

Both normal step completion and backflush completion use this gate. A terminal step (`completed`, `skipped`, or `cancelled`) no longer contributes future demand.

## Error Families

- `BMC001`-`BMC016`: durable row/claim/completion and linked-plan identity invariants.
- `BMC101`-`BMC123`: exact/estimate preview, posting, duplicate selection, and correction authority.
- `BMC201`-`BMC217`: reversal, one-time correction, and replacement identity.
- `BMC409`: stale batch/step version.
