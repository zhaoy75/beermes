# Current Task

## Goal
- Fix `RE` appearing as a tax movement type in `移入出登録`.
- Ensure returned-from-customer movement rules use the canonical tax event code that has UI labels and report semantics.

## Scope
- Update the rule-engine source data for beer movement rules.
- Update the corresponding rule documentation sample.
- Keep the movement registration UI label lookup unchanged unless the rule data fix is insufficient.

## Non-Goals
- Do not redesign the `その他移入出登録ウィザード`.
- Do not change `product_move` behavior or stored-function versions.
- Do not add a new tax event code.
- Do not alter unrelated movement rules.

## Affected Files
- `specs/current-task.md`
- `docs/data/movementrule.jsonc`
- `DB/dml/registry_def/movementrule.sql`

## Data Model / API Changes
- No schema changes.
- No API changes.
- Rule data change only: replace the invalid `tax_event = "RE"` with canonical `tax_event = "RETURN_TO_FACTORY"` for the affected return-from-other-brewery rule.

## Validation Plan
- Search for remaining `tax_event: "RE"` occurrences.
- Run `npm run type-check` in `beeradmin_tail` because the frontend consumes this rule payload.
- Run `git diff --check`.
- Full `npx eslint .` may still fail due to existing project-wide lint debt; focused frontend source did not change for this task.

## Planned File Changes
- Update `docs/data/movementrule.jsonc`.
- Update `DB/dml/registry_def/movementrule.sql`.

## Final Decisions
- The displayed `RE` came from rule data, not from the movement registration label component.
- The affected rule was `RETURN_FROM_CUSTOMER` from `OTHER_BREWERY` to `BREWERY_STORAGE` with `lot_tax_type = TAX_PAID`.
- Its decision code already used `RETURN_TO_FACTORY`, but its `tax_event` incorrectly used `RE`.
- Updated the rule to emit canonical `RETURN_TO_FACTORY`, which the existing UI labels as `戻入` / `Return to factory` and reports already understand.
- No frontend label alias or stored-function behavior change was needed.

## Validation Results
- `rg -n '"tax_event"\s*:\s*"RE"' docs/data DB/dml beeradmin_tail/src db -S`: no remaining matches.
- `npm run type-check` in `beeradmin_tail`: passed.
- `git diff --check`: passed after final spec update.
- Full project eslint was not run because no frontend source changed and previous runs show existing unrelated project-wide lint debt.
