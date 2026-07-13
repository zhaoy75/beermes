# `public.product_move(p_doc jsonb) returns uuid`

## Purpose
Register a product movement from one lot/site to another business destination using dynamic rules from `registry_def` and save inventory, movement, and lot lineage atomically.

## Rule Source
- Table: `public.registry_def`
- Selector:
  - `kind = 'ruleengine'`
  - `def_key = 'beer_movement_rule'`
  - `is_active = true`
- Scope priority:
  - tenant rule first (`scope='tenant' and owner_id=<tenant_id>`)
  - fallback to system rule (`scope='system'`)
- Source payload: `registry_def.spec` JSON.

## Function Signature
```sql
create or replace function public.product_move(p_doc jsonb)
returns uuid
language plpgsql
security invoker;
```

## Input Contract (`p_doc`)
Required fields:
- `movement_intent` text
- `src_site` uuid
- `dst_site` uuid
- `src_lot_id` uuid
- `qty` numeric (`> 0`)
- `uom_id` uuid
- `tax_decision_code` text

Recommended optional fields:
- `unit` numeric (`> 0` when provided): movement unit count for this move line
- `doc_no` text
- `movement_at` timestamptz (default `now()`)
- `reason` text
- `notes` text
- `meta` jsonb
  - when the selected rule/tax decision declares `required_movement_meta_fields`, those keys are required in `meta`
  - current `EXPORT_EXEMPT` metadata keys:
    - `export_destination`
    - `export_customs_office`
    - `exporter_address`
    - `exporter_name`

Not accepted from UI:
- `tax_rate`
  - move pages must not send `tax_rate`
  - `public.product_move` must derive and persist `tax_rate` itself

## Validation (Rule Engine First)
1. Assert tenant context (`public._assert_tenant()`).
2. Load `beer_movement_rule` JSON from `registry_def`.
3. Validate input enums:
   - `movement_intent` in `spec.enums.movement_intent`
   - `tax_decision_code` in `spec.enums.tax_decision_code`
4. Resolve `src_site_type` and `dst_site_type` from site master mapping used by the rule engine.
5. Validate site-type allowance:
   - match `movement_intent_rules[*]`
   - `src_site_type` in `allowed_src_site_types`
   - `dst_site_type` in `allowed_dst_site_types`
6. Read lot (`src_lot_id`) to get `lot_tax_type`.
7. Resolve the matching row in `tax_transformation_rules` by:
   - `movement_intent`, `src_site_type`, `dst_site_type`, `lot_tax_type`
8. Validate `tax_decision_code` is in `allowed_tax_decisions[*].tax_decision_code`.
9. Load `tax_decision_definitions[*].required_movement_meta_fields` for the selected tax decision and validate required `p_doc.meta` keys.
   - Missing required movement metadata raises `PM001`.
   - Values exceeding rule `max_length` raise `PM002`.
10. Derive:
   - `tax_event`
   - `result_lot_tax_type`
   - line constraints (`allow_partial_quantity`, `require_full_lot`, `lot_split_required`, etc.).
11. Derive `tax_rate`:
   - if derived `tax_event <> 'TAXABLE_REMOVAL'`, set `tax_rate = 0`
   - if derived `tax_event = 'TAXABLE_REMOVAL'`:
     - resolve source beer category from source lot batch context
     - required source:
       - batch attr `beer_category`
     - resolve `registry_def.kind = 'alcohol_type'` for that category and read `spec.tax_category_code`
       - match candidates by:
         - `registry_def.def_id`
         - `registry_def.def_key`
         - `registry_def.spec.name`
       - if batch attr uses legacy `entity_attr.value_ref_type_id`, allow fallback lookup from `type_def.meta.tax_category_code`
       - if the resolved beer category is already a numeric tax category code string, accept it directly
     - call `public.get_current_tax_rate(spec.tax_category_code, (v_movement_at at time zone 'Asia/Tokyo')::date)`
     - persist returned value to `inv_movement_lines.tax_rate`

## Lot and Quantity Checks
- Lock source lot row `for update`.
- If the source lot has `batch_id`, lock and validate that live batch through `public._assert_live_batch_for_write` before locking the source lot for update. This serializes new movement writes with controlled batch cancellation.
- Source lot exists, tenant-visible, and status is movable (`active`).
- Source lot belongs to `src_site`.
  - Exception: when `movement_intent = 'RETURN_FROM_CUSTOMER'`, the source site may be an external customer/other-brewery site while the selected lot is resolved tenant-wide. In this path, `lot.site_id` is not required to equal `src_site`.
- `uom_id` is required and must match source lot/inventory UOM context.
- `qty` does not exceed source lot balance.
- If `unit` is provided, it must be `> 0`.
- Source inventory (`inv_inventory`) for `(src_site, src_lot_id, uom_id)` exists and has sufficient quantity.
  - Exception: when `movement_intent = 'RETURN_FROM_CUSTOMER'`, source `inv_inventory` is not required.
  - In that exception path, quantity/unit validation is performed against the locked source lot balance (`lot.qty`, `lot.unit`) instead.
- Source lot chronology is enforced through `public._assert_source_lot_not_after_movement`.
  - A source lot cannot be used by a movement dated before `public.lot_effective_created_at(source_lot_id)`.
  - For lots created or reused as a movement destination, including `RETURN_FROM_CUSTOMER` returned lots, the effective start is the earliest non-void inbound `lot_edge` movement timestamp.
  - Therefore a returned lot cannot be used by a later taxable/removal movement whose `movement_at` is earlier than the return movement timestamp, even when the returned lot inherited the original batch or production date.
- If rule requires full-lot movement, enforce `qty = source_lot_qty`.
- If derived `tax_event = 'TAXABLE_REMOVAL'` and batch attr `beer_category` or tax category mapping cannot be resolved, posting must fail.
- If derived `tax_event = 'TAXABLE_REMOVAL'` and `public.get_current_tax_rate` does not return exactly one valid tax rate for the resolved tax category and JST movement date, posting must fail.

## Tables Affected
- Write: `public.inv_inventory`
- Write: `public.inv_movement_lines`
- Write: `public.inc_movements` (movement header)
- Update/Insert: `public.lot`
- Write: `public.lot_edge`

## Transaction Behavior (Atomic)
1. Normalize payload and resolve rule result.
2. Insert movement header to `inc_movements` with:
   - source/destination site
   - movement timestamp
   - `movement_intent`, `tax_decision_code`, derived `tax_event`, derived `tax_rate` in `meta`.
3. Insert one line in `inv_movement_lines`:
   - `meta.src_lot_id`, `qty`, `unit`, derived `tax_rate`, `uom_id`
   - include rule snapshot in `meta` (rule version + matched rule keys)
   - include resolved `beer_category` and `tax_category_code` in `meta` when taxable derivation runs.
4. Apply lot movement:
   - Decrease source lot qty.
   - If `unit` is provided, decrease source lot `unit` consistently.
   - If destination lot is required:
     - create destination lot or reuse mapped destination lot
     - preserve the ultimate original lot as `root_lot_id = coalesce(source.root_lot_id, source.id)`; a reused destination receives this value only when its root is still unassigned
     - destination lot will inherit src lot package information
     - if auto-created, destination `lot_no` should prefer src `lot_no` and may apply suffixing to reduce ambiguity
     - if `unit` is provided, set/increase destination lot `unit` consistently
     - set `lot_tax_type` to derived `result_lot_tax_type` when rule changes tax type.
   - update the movement line with destination `lot_id` / `meta.dst_lot_id`; consume-style lines retain the source lot and are marked `source_only`.
5. Insert `lot_edge`:
   - `edge_type = 'MOVE'` for lot-to-lot movement.
   - `from_lot_id = src_lot_id`.
   - `to_lot_id = dst_lot_id` (or `NULL` for consume-style intents if applicable).
6. Update `inv_inventory`:
  - decrement source inventory when source site uses inventory ledger rows
  - skip source inventory decrement for `RETURN_FROM_CUSTOMER`
  - attempt to increment destination inventory when destination lot exists
  - destination `inv_inventory` may be suppressed by `trg_inv_inventory_site_inventory_count_flg` for destination site types that do not maintain inventory rows; the destination lot is still created for lineage/reporting
7. If source lot qty becomes `0`, set source lot status to `consumed`.
8. Return created movement id.

## Output
- Returns `movement_id uuid`.

## Suggested Error Codes
- `PM001`: missing required input
- `PM002`: invalid qty
- `PM003`: rule definition not found (`ruleengine/beer_movement_rule`)
- `PM004`: movement_intent not allowed for site types
- `PM005`: tax_decision_code not allowed for resolved transformation rule
- `PM006`: source lot not found or not movable
- `PM007`: insufficient source lot/inventory qty
- `PM008`: full-lot movement required by rule
- `PM009`: destination lot creation/validation failed
- `PM010`: batch attr `beer_category` or tax category code could not be resolved for taxable movement
- `PM011`: tax rate could not be derived from tax master for taxable movement

## Example Input
```json
{
  "doc_no": "PM-20260214-0001",
  "movement_at": "2026-02-14T10:30:00Z",
  "movement_intent": "SHIP_DOMESTIC",
  "src_site": "11111111-1111-1111-1111-111111111111",
  "dst_site": "22222222-2222-2222-2222-222222222222",
  "src_lot_id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
  "qty": 120,
  "unit": 240,
  "uom_id": "44444444-4444-4444-4444-444444444444",
  "tax_decision_code": "TAXABLE_REMOVAL",
  "notes": "Domestic shipment",
  "meta": {
    "idempotency_key": "product_move:20260214:0001"
  }
}
```

## Notes
- This specification uses your requested header table name `inc_movements`.
- In current repository schema, movement headers are stored in `inv_movements`; implementers should map `inc_movements` to the active table name if needed.
- `inv_movement_lines` persists `unit` when provided and persists `tax_rate` from backend derivation; lot quantity movement continues to apply `unit` when provided.
- For `product_move`, `tax_rate` is `0` for all non-taxable movements and only resolves from tax master when derived `tax_event = 'TAXABLE_REMOVAL'`.
- `product_move` must treat batch attr `beer_category` as the only business source of taxable category resolution.
- Fixed-volume packaged source lots must be moved in whole package units:
  - payload `unit` is required and must be a positive integer package count
  - payload `qty` must match `unit * mst_package.unit_volume`, converted from package `volume_uom` to the source lot UOM
  - non-fixed-volume packages remain volume-first and are not subject to the whole-package check
- `RETURN_FROM_CUSTOMER` is the only intent allowed to post without a source `inv_inventory` row.
- Destination lot creation and destination `inv_inventory` are not the same guarantee. Some destination site types keep lot lineage but suppress `inv_inventory`; rollback must reverse the destination lot and only inspect/update destination inventory when the destination site type maintains inventory rows.
- `lot_no` is a non-unique business-visible label; the function and downstream UI must use `src_lot_id` / `lot.id` as the canonical identifier.
- When UI searches by `lot_no`, duplicate candidates must be explicitly disambiguated by additional attributes and final selection must bind by `lot.id`.
- `root_lot_id` is a durable search aid, not the immediate edge parent. Immediate movement ancestry remains in `lot_edge`.
