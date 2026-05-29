# Current Task

## Goal
- Implement the first system-wide JST (`Asia/Tokyo`) business-timezone fixes for user-entered movement datetimes, movement date display/filtering, and liquor-tax date logic.

## Scope
- Add shared frontend JST datetime helpers.
- Replace high-risk frontend movement datetime conversion and date filter patterns.
- Update backend movement/tax report date extraction to use JST business dates.
- Keep prior `docs/domain/date-and-time.md` and `specs/jst-business-timezone-grand-design.md` as source-of-truth design docs.

## Non-Goals
- Do not change database column types.
- Do not migrate historical data.
- Do not decide tenant-configurable timezone behavior; v1 fixes business timezone to `Asia/Tokyo`.
- Do not rewrite scheduling-board timezone behavior.

## Affected Files
- `specs/current-task.md`
- `docs/domain/date-and-time.md`
- `specs/jst-business-timezone-grand-design.md`
- `beeradmin_tail/src/lib/jstDateTime.ts`
- `beeradmin_tail/src/views/Pages/ProductMoveFast.vue`
- `beeradmin_tail/src/views/Pages/ProducedBeer.vue`
- `beeradmin_tail/src/views/Pages/ProducedBeerMovementEdit.vue`
- `beeradmin_tail/src/views/Pages/RawMaterialReceipts.vue`
- `beeradmin_tail/src/views/Pages/SiteMovement.vue`
- `beeradmin_tail/src/lib/taxreportxml/RLI0010_232/builders/lia010.ts`
- `beeradmin_tail/src/lib/taxreportxml/RLI0010_232/builders/lia110.ts`
- `beeradmin_tail/src/lib/taxreportxml/RLI0010_232/builders/lia130.ts`
- `beeradmin_tail/src/lib/taxreportxml/RLI0010_232/builders/lia220.ts`
- `beeradmin_tail/src/lib/taxreportxml/RLI0010_232/builders/lia230.ts`
- `beeradmin_tail/src/lib/taxreportxml/RLI0010_232/builders/lia240.ts`
- `beeradmin_tail/src/lib/taxreportxml/RLI0010_232/builders/lia250.ts`
- `beeradmin_tail/src/lib/taxreportxml/RLI0010_232/builders/lia260.ts`
- `DB/function/44_public.product_move.sql`
- `DB/function/74_public.tax_report_generate.sql`
- `DB/function/77_public._tax_batch_correction_preview_payload.sql`
- `docs/db/function/ProductMove.md`
- `docs/UI/product_move.md`

## Data Model / API Changes
- No schema changes.
- Operational timestamp columns remain `timestamptz`.
- User-entered datetime strings are interpreted as JST business datetimes before conversion to UTC instants.
- Backend tax/business-date extraction uses `AT TIME ZONE 'Asia/Tokyo'`.

## Validation Plan
- Run frontend type-check.
- Run focused ESLint on touched frontend files.
- Run SQL syntax validation for touched stored functions.
- Run `git diff --check` for touched files.
- Run focused Node sanity checks for JST helper boundary cases.

## Planned File Changes
- Add `beeradmin_tail/src/lib/jstDateTime.ts`.
- Replace page-local datetime parsing/formatting/filtering with JST helpers.
- Update backend SQL business-date extraction and tax period bounds.
- Update stale docs that still mention `movement_at::date`.

## Final Decisions
- Pending implementation.

## Validation Results
- Pending implementation.
