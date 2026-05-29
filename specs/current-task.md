# Current Task

## Goal
- Fix `RETURN_FROM_CUSTOMER` / `戻入` posting so it does not fail with `PM006: source lot site mismatch` when the selected source lot is intentionally resolved outside the selected customer/other-brewery source site.
- Add localized `PM006` messages so RPC error formatting does not emit missing-key warnings.

## Scope
- Update `public.product_move(jsonb)` source-lot site validation:
  - keep normal `lot.site_id = src_site` validation for standard inventory-backed movements
  - skip that site equality check only for `RETURN_FROM_CUSTOMER`, which already validates quantity from the lot balance and skips source `inv_inventory`
- Preserve the existing source lot existence, status, UOM, quantity, unit, chronology, rule, and destination inventory validations.
- Add generic `PM006` locale entries because the current stored function still uses `PM006` for several source-lot validation failures.
- Update docs/spec to make the return exception explicit.

## Non-Goals
- Do not split `PM006` into new backend error codes in this change.
- Do not change movement rules or tax decision derivation.
- Do not change UI lot lookup behavior beyond error localization.
- Do not relax source inventory checks for non-return movements.

## Affected Files
- `specs/current-task.md`
- `DB/function/44_public.product_move.sql`
- `docs/db/function/ProductMove.md`
- `docs/UI/product_move.md`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No schema changes.
- No RPC signature changes.
- Stored function behavior change:
  - `RETURN_FROM_CUSTOMER` no longer requires `source_lot.site_id` to equal `src_site`.
  - Other movement intents keep the existing source-lot site equality check.
- Locale behavior change:
  - `PM006` resolves to a user-facing source-lot validation message instead of falling through after a missing translation lookup.

## Validation Plan
- Run SQL validation for `DB/function/44_public.product_move.sql` in a rollback-only local Supabase transaction.
- Parse locale JSON files.
- Run `git diff --check` for touched files.

## Planned File Changes
- Modify the `PM006: source lot site mismatch` guard to exclude `RETURN_FROM_CUSTOMER`.
- Increment the `public.product_move(jsonb)` function version comment.
- Add `PM006` messages to both locales.
- Document that return posting uses lot-balance validation and does not require the source lot's current site to match the external source site.

## Final Decisions
- `public.product_move(jsonb)` now keeps the source-lot site equality check for all non-return movement intents.
- `RETURN_FROM_CUSTOMER` skips only the `lot.site_id = src_site` equality check because return source sites are external/customer-like locations and the UI resolves lots tenant-wide for that flow.
- Return posting still requires the source lot to exist, be active, pass chronology, match UOM, and have enough lot quantity/unit balance.
- `PM006` remains a generic source-lot validation code for now; both locales now provide a generic source-lot validation message.

## Validation Results
- SQL validation passed in a rollback-only local Supabase transaction for `DB/function/44_public.product_move.sql`.
- Locale JSON parse passed for `beeradmin_tail/src/locales/en.json` and `beeradmin_tail/src/locales/ja.json`.
- `npm run type-check` passed in `beeradmin_tail`.
- `git diff --check` passed for touched files.
- Whole-project ESLint dry-run was attempted and failed on existing unrelated files with 93 errors (for example missing Vue `lang`, unused symbols, and `any` in template/demo components). Focused ESLint on touched locale JSON files produced ignore warnings only because JSON locale files are not covered by the ESLint config.
