# JST Business Timezone Grand Design

## Goal
- Make `Asia/Tokyo` (JST) the single business timezone for all user input, user display, movement business dates, liquor-tax reports, previews, and XML output.
- Prevent midnight-boundary drift such as local `2026-05-28T00:00` being stored as `2026-05-27T15:00:00Z` and later shown, filtered, taxed, or reported as `2026-05-27`.

## Core Decision
- `Asia/Tokyo` is fixed as the v1 business timezone.
- Operational timestamp columns remain `timestamptz` because they represent instants.
- Business-date extraction always converts the instant to JST first.
- Browser timezone and PostgreSQL session timezone must not affect business-date results.

## Definitions
- Date-only value: `YYYY-MM-DD`, no time or timezone.
- JST datetime input: user-facing `YYYY-MM-DDTHH:mm` interpreted as `Asia/Tokyo`.
- Timestamp instant: UTC-equivalent value stored in `timestamptz`.
- JST business date: `(timestamp AT TIME ZONE 'Asia/Tokyo')::date`.

## Scope
- Frontend date and datetime input normalization.
- Frontend date/time display for business records.
- Frontend date-range filtering against timestamp columns.
- Database functions that derive business dates from timestamp columns.
- Liquor-tax period inclusion, tax-rate effective date lookup, tax report previews, and XML output dates.
- Documentation and tests for timezone boundary behavior.

## Non-Goals
- Do not change `timestamptz` columns to plain text or `timestamp`.
- Do not make timezone tenant-configurable in v1.
- Do not rewrite unrelated scheduling features unless they affect movement/tax business dates.
- Do not migrate historical rows unless later analysis finds incorrectly stored instants, not merely correctly stored UTC instants.

## Frontend Rules
- `AppDateTimePicker` date mode continues to emit `YYYY-MM-DD`.
- `AppDateTimePicker` datetime mode continues to emit `YYYY-MM-DDTHH:mm`.
- Pages must not pass datetime input directly to `new Date(value)` when the value came from user input.
- Pages must not use `new Date().toISOString().slice(0, 16)` for datetime inputs, because it renders UTC rather than JST.
- Pages must not use `toISOString().slice(0, 10)` to derive a user-facing or tax-facing date.
- Pages must not filter timestamp columns with string bounds like `${date}T00:00:00` and `${date}T23:59:59`.

## Frontend Helper Design
- Add a shared helper module, for example `beeradmin_tail/src/lib/jstDateTime.ts`.
- Required helper behavior:
  - `formatJstDateTimeInput(value)`: timestamp/string/Date to `YYYY-MM-DDTHH:mm` in JST.
  - `parseJstDateTimeInputToIso(value)`: `YYYY-MM-DDTHH:mm` or `YYYY-MM-DD` to UTC ISO, interpreting input as JST.
  - `formatJstDate(value)`: timestamp/string/Date to `YYYY-MM-DD` in JST.
  - `jstDateRangeToIsoBounds(dateFrom, dateTo)`: returns inclusive start and exclusive end instants for JST local days.
  - `jstNowDateTimeInput()`: current instant rendered as JST `YYYY-MM-DDTHH:mm`.
- Helper implementation must not rely on browser local timezone.
- Because JST has no daylight saving time, parsing can be deterministic:
  - `YYYY-MM-DDTHH:mm` JST -> `Date.UTC(year, month - 1, day, hour - 9, minute)`.
  - Display can use `Intl.DateTimeFormat` with `timeZone: 'Asia/Tokyo'` or a tested equivalent.

## Backend Rules
- Use a constant or local variable for the business timezone:
  - `v_business_timezone constant text := 'Asia/Tokyo';`
- Never use these for business/tax dates:
  - `movement_at::date`
  - `extract(year from movement_at)`
  - `extract(month from movement_at)`
  - timestamp period filters using plain `date` values against `timestamptz`
- Use these patterns instead:
  - business date: `(movement_at AT TIME ZONE 'Asia/Tokyo')::date`
  - year/month: `extract(year from movement_at AT TIME ZONE 'Asia/Tokyo')`
  - month period start instant: `(make_date(year, month, 1)::timestamp AT TIME ZONE 'Asia/Tokyo')`
  - next-month end instant: `((make_date(year, month, 1) + interval '1 month')::timestamp AT TIME ZONE 'Asia/Tokyo')`

## Tax Report Rules
- Tax report source movement inclusion is based on JST month.
- Tax-rate effective-date lookup is based on JST business date.
- Tax report movement references store `source_year` and `source_month` based on JST business date.
- Tax report generated breakdown dates use JST business dates.
- e-Tax XML date elements use JST business dates.
- Stored generated-at timestamps may remain instants, but generated-at display dates should be JST.

## High-Risk Backend Scope
- `DB/function/44_public.product_move.sql`
  - `get_current_tax_rate(..., v_movement_at::date)` must use JST business date.
- `DB/function/74_public.tax_report_generate.sql`
  - period inclusion must use JST month bounds converted to `timestamptz`.
  - tax master effective range comparisons must use JST business dates.
  - grouped `movement_at` output must use JST date.
  - `tax_report_movement_refs.source_year/source_month` must use JST year/month.
- `DB/function/77_public._tax_batch_correction_preview_payload.sql`
  - tax master effective range comparisons must use JST business dates.
- `docs/db/function/ProductMove.md` and `docs/UI/product_move.md`
  - update examples that mention `movement_at::date`.

## High-Risk Frontend Scope
- `beeradmin_tail/src/views/Pages/ProductMoveFast.vue`
  - already partially hardened; should move to shared JST helper.
- `beeradmin_tail/src/views/Pages/ProducedBeer.vue`
  - already partially hardened; should move to shared JST helper.
- `beeradmin_tail/src/views/Pages/ProducedBeerMovementEdit.vue`
  - replace raw datetime input parsing with shared JST helper.
- `beeradmin_tail/src/views/Pages/RawMaterialReceipts.vue`
  - replace UTC input initialization/editing.
  - replace local filter string comparisons with JST range bounds or parsed JST comparisons.
- `beeradmin_tail/src/views/Pages/SiteMovement.vue`
  - replace timestamp filter bounds with JST range bounds.
  - replace raw datetime input parsing with shared JST helper.
- `beeradmin_tail/src/views/Pages/BatchPacking.vue` and `beeradmin_tail/src/views/Pages/BatchEdit.vue`
  - review `dateOnlyToUtcStartOfDayIso` use for movement timestamps.
  - decide whether packing event dates are date-only business dates or full timestamps.
- `beeradmin_tail/src/lib/taxLedgerReport.ts` and `beeradmin_tail/src/lib/taxableRemovalReport.ts`
  - ensure report export date columns use JST.
- `beeradmin_tail/src/lib/taxreportxml/RLI0010_232/builders/*`
  - ensure any timestamp-derived dates are converted to JST before XML output.

## Lower-Risk / Follow-Up Scope
- Dashboard/demo pages using sample dates.
- Scheduling board pages may have separate visual timezone requirements; existing spec mentions browser timezone for MVP. Do not change without separate schedule-specific review.
- Audit/log generated timestamps can remain instants, but display should be explicit and consistent.

## Implementation Phases
- Phase 1: shared frontend JST helper and focused frontend replacements.
  - ProductMoveFast
  - ProducedBeer
  - ProducedBeerMovementEdit
  - RawMaterialReceipts
  - SiteMovement
- Phase 2: backend tax and movement business-date fixes.
  - ProductMove tax-rate lookup
  - Tax report generation period bounds and output dates
  - Tax batch correction preview date comparisons
- Phase 3: report/export/XML verification.
  - Tax ledger Excel
  - Taxable removal report Excel
  - RLI0010_232 XML builders
- Phase 4: broader cleanup.
  - Replace duplicated date helpers.
  - Update docs that mention raw `movement_at::date`.
  - Add lint/search guardrails where feasible.

## Test Cases
- JST datetime input:
  - `2026-05-28T00:00` -> stored instant `2026-05-27T15:00:00.000Z`
  - displayed business date -> `2026-05-28`
- Date-only manual input:
  - `2026-05-28` -> interpreted as `2026-05-28T00:00` JST.
- Tax month boundary:
  - `2026-05-01T00:00` JST belongs to May 2026 report.
  - `2026-05-31T23:59` JST belongs to May 2026 report.
  - `2026-06-01T00:00` JST does not belong to May 2026 report.
- Tax-rate effective date:
  - movement at local midnight uses that JST date for rate lookup.
- UI filter:
  - filtering `2026-05-28` includes movements from `2026-05-28T00:00` through `2026-05-28T23:59:59.999` JST and excludes adjacent JST days.
- XML:
  - timestamp-derived movement dates produce JST date elements.

## Validation Plan
- Add unit tests for frontend JST helper.
- Add SQL validation using known boundary timestamps against `product_move`, `tax_report_generate`, and correction preview logic.
- Run frontend type-check and focused ESLint for touched pages/libs.
- Run SQL syntax validation for changed stored functions.
- Generate a tax report for boundary movements and confirm source refs, preview dates, and XML dates.
- Run static searches after implementation:
  - `movement_at::date`
  - `extract(month from movement_at`
  - `toISOString().slice(0, 10)`
  - `toISOString().slice(0, 16)`
  - `T23:59:59`

## Open Questions
- Should tenant metadata timezone remain informational only, or should future tenants be allowed to choose a business timezone?
- Should packing event date remain date-only business input or become a full datetime input?
- Should existing report snapshots generated before this fix remain immutable, or should draft/stale reports be regenerated automatically after backend changes?
