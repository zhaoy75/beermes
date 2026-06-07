# Current Task

## Goal
- Localize the Lot DAG page title and update the Japanese rule-engine label for MOVE edges.

## Scope
- English Lot DAG page title remains `lot movement diagram for the batch`.
- Japanese Lot DAG page title must display a Japanese title when the UI locale is Japanese.
- Rule-engine `edge_type_labels.MOVE.ja` must display `移入出` instead of `移動`.
- Preserve existing Lot DAG date, status, tax, movement label lookup, and consumed/void gray background behavior.

## Non-Goals
- Do not change Lot DAG data selection rules.
- Do not change route paths, batch entry points, or graph interaction behavior.
- Do not change database tables or rule-engine rule definitions.
- Do not redesign the Lot DAG page.

## Affected Files
- `specs/current-task.md`
- `docs/UI/batchlotdag.md`
- `docs/data/movementrule.jsonc`
- `DB/dml/registry_def/movementrule.sql`
- Expected implementation files:
  - `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No data model changes.
- No API payload changes.
- Rule-engine seed data changes only: `edge_type_labels.MOVE.ja`.

## Validation Plan
- Run `npm run type-check` in `beeradmin_tail`.
- Run lint for changed frontend files if any, and full `npm run lint` if practical.
- Run SQL/JSON syntax-oriented review for the updated rule-engine seed and JSONC source.
- Run `git diff --check`.
- Visually verify that the Lot DAG Japanese title and MOVE edge label are localized when browser verification is available.

## Planned File Changes
- Update `docs/UI/batchlotdag.md` to state the localized title rule and MOVE Japanese label rule.
- Update `beeradmin_tail/src/locales/ja.json` to provide the Japanese title.
- Update `docs/data/movementrule.jsonc` and `DB/dml/registry_def/movementrule.sql` so `MOVE` edge type label is `移入出` in Japanese.

## Final Decisions
- English Lot DAG title remains `lot movement diagram for the batch`.
- Japanese Lot DAG title is `バッチのロット移動図`.
- `MOVE` edge type Japanese label is updated in the rule-engine source/seed from `移動` to `移入出`.
- The Lot DAG page continues to use existing rule-engine label lookup for edge type labels; no page-specific hardcode was added.
- The Lot DAG page force-refreshes rule-engine labels on load so persisted frontend label cache does not keep showing the old `移動` label.

## Validation Results
- Unit tests: not run because `beeradmin_tail/package.json` does not define a unit-test script.
- `npm run type-check` in `beeradmin_tail`: passed.
- `npx eslint src/views/Pages/BatchLotDag.vue` in `beeradmin_tail`: passed.
- `node -e "JSON.parse(...docs/data/movementrule.jsonc...)"`: passed.
- `npm run build-only -- --mode test` in `beeradmin_tail`: passed.
- `git diff --check`: passed.
- `npx eslint .` in `beeradmin_tail`: failed on existing unrelated lint debt in legacy/demo/shared files.
- Browser visual verification was not run because the in-app browser backend was unavailable in this session.
