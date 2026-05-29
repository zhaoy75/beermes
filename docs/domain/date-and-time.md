# Date and Timestamp Rules

## Purpose
- Keep business-date fields separate from operational timestamp fields.
- Avoid timezone drift when users input or view dates that have day-level meaning.

## Business Timezone
- The application business timezone is fixed to `Asia/Tokyo` (JST) for v1.
- User-entered dates and datetimes must be interpreted as JST unless a field explicitly says otherwise.
- User-facing display of business dates, movement dates, and liquor-tax report dates must use JST.
- Browser timezone and PostgreSQL session timezone must not change business-date outcomes.
- Locale controls language and formatting style only; it does not change the business timezone.

## Date-Only Fields
- Store and send date-only values as `YYYY-MM-DD`.
- Render date-only values without time.
- Do not parse `YYYY-MM-DD` through `new Date(...)` for display or comparison.
- Compare and filter date-only values by normalized `YYYY-MM-DD` strings or date-only helpers.
- Inclusive end-date filters should use `< next day`, not `23:59:59`.

## Timestamp Fields
- Keep operational events as full timestamps.
- Examples include movement times, rollback times, batch step execution times, equipment reservations, lot chronology, and audit fields.
- Do not truncate timestamp fields to day unless a specific business rule says the field is date-only.
- Timestamp columns should remain `timestamptz` where they represent an instant.
- A user-entered local datetime such as `2026-05-28T00:00` must be converted as `Asia/Tokyo` time, not browser-local time.
- Lot chronology uses full movement timestamps. Lots created or reused as movement destinations start at their earliest non-void inbound movement timestamp, not at an inherited batch or production date.
- Business-date extraction from a timestamp must use JST:
  - PostgreSQL: `(movement_at AT TIME ZONE 'Asia/Tokyo')::date`
  - Frontend: shared JST helpers, not raw `toISOString().slice(0, 10)`
- Date-range filters for timestamp columns must convert JST local-day bounds to timestamp instants and use an exclusive upper bound (`< next day`).

## Liquor Tax Reporting
- Monthly tax report inclusion, tax-rate effective-date lookup, XML output dates, and report preview dates must use JST business dates.
- PostgreSQL functions must not rely on `movement_at::date` or `extract(month from movement_at)` without `AT TIME ZONE 'Asia/Tokyo'`.
- Report period filters should compare `timestamptz` values against JST period start/end instants, for example:
  - `start_at := (tax_month_start::timestamp AT TIME ZONE 'Asia/Tokyo')`
  - `end_at := (next_month_start::timestamp AT TIME ZONE 'Asia/Tokyo')`
  - `movement_at >= start_at AND movement_at < end_at`

## Current Date-Only Fields
- `mes_batches.planned_start`
- `mes_batches.planned_end`
- `mes_batches.actual_start`
- `mes_batches.actual_end`
- `mst_equipment.commissioned_at`
- `mst_equipment.decommissioned_at`
- `type_def.valid_from`
- `type_def.valid_to`
- `entity_attr.value_date` when `attr_def.data_type = 'date'`
- `registry_def.spec.start_date`
- `registry_def.spec.expiration_date`

## Compatibility
- Some current date-only business fields are still stored in `timestamptz` columns for compatibility.
- Until those columns are migrated, UI and RPC payloads should still normalize them to `YYYY-MM-DD` and backend functions should truncate them to the day before storing.
