# Current Task

## Goal
- Implement the approved recipe-template/material-requirement design for `recipe_body_v2`.
- Make the active schema, docs, sample recipes, frontend editing utilities, and tree release path understand the new model.
- Keep `flow.process_tree[]` as the canonical nested recipe authoring structure.

## Scope
- Update the current task spec before source-code changes.
- Add the missing system craft-beer process template seed as `registry_def(kind = 'recipe_template', def_key = 'craft_beer_process_v1')`.
- The craft-beer template seed must contain the default process step tree in `spec.process_tree[]`.
- New craft-beer recipe creation must populate the initial `recipe_body_v2` process tree from the system `craft_beer_process_v1` template.
- Template population into new recipe versions resolves embedded step/data-capture template definitions into concrete process-node fields before persistence.
- Fix source-review findings from the material-requirement implementation:
  - preserve and edit `material_type_code`-only material requirements without hiding them or releasing stale material type codes
  - preview must reject non-numeric or negative material requirement quantities before release casts them
  - target metric JSON editing must reject invalid rows instead of silently dropping them
- Update recipe schema/docs so `recipe_body_v2` supports:
  - top-level `quality.target_metrics[]`
  - process-node `material_requirements[]`
  - material requirement `attributes[]`
  - process-node `data_capture_templates[]`
  - process-node `data_capture_template_codes[]`
  - process-node `completion_rules`
  - process-node `quality_checks[]`
- Keep legacy `material_inputs[]` and `material_outputs[]` accepted during migration, but make `material_requirements[]` the preferred model.
- Update recipe sample data to demonstrate an image-style craft beer recipe:
  - recipe name and style
  - recipe-level targets
  - malt/water/hop/yeast/adjustment material requirements
  - hop timing and hop alpha-acid attributes
  - process parameters for planned time and temperature
  - step quality checks for pre/post boil values
  - fermentation program represented as parameters
- Update frontend schema-compatible editing for:
  - top-level recipe targets
  - process-node material requirements
  - material requirement attributes
  - process-node parameters and quality checks
- Update backend preview/release compatibility:
  - preview validates new node extension shapes where practical
  - tree release snapshots material requirements
  - tree release derives material plans from `material_requirements[]` while preserving legacy input fallback

## Non-Goals
- Do not add new physical tables in this task.
- Do not implement actual material-requirement confirmation UI or inventory posting beyond existing material-plan generation.
- Do not implement dynamic observation storage tables/RPCs in this task.
- Do not introduce a general-purpose expression engine.
- Do not hardcode beer-specific fields into the industry-independent schema core.
- Do not refactor unrelated recipe, batch, inventory, tax, or master-data behavior.
- Do not delete existing recipe seed/source files or existing recipe versions as part of template population.
- Do not remove `recipe_body_v1` support in this task; template population is scoped to new craft-beer `recipe_body_v2` creation.

## Affected Files
- `specs/current-task.md`
- `specs/recipe-template-registry-grand-design.md`
- `docs/data/recipe_schema_v2.json`
- `docs/data/recipe_sample_v2.json`
- `docs/mes_recipe.md`
- `docs/UI/mes/recipeedit.md`
- `docs/UI/mes/recipe_step_editor.md`
- `docs/db/function/public.recipe_process_tree_preview.md`
- `docs/db/function/public.create_batch_from_recipe_tree_release.md`
- `docs/db/function/stored-function-error-catalog.md`
- `DB/dml/registry_def/recipe_body_schema_v2.sql`
- `DB/dml/registry_def/craft_beer_process_template_v1.sql`
- `DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql`
- `DB/function/104_public.recipe_process_tree_preview.sql`
- `DB/function/105_public.create_batch_from_recipe_tree_release.sql`
- `beeradmin_tail/src/lib/recipeProcessTree.ts`
- `beeradmin_tail/src/views/Pages/RecipeEdit.vue`
- `beeradmin_tail/src/views/Pages/RecipeList.vue`
- `beeradmin_tail/src/views/Pages/RecipeStepEditor.vue`
- `beeradmin_tail/src/views/Pages/components/RecipeProcessTreeNode.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No new tables are introduced.
- `recipe_body_v2` JSON Schema is extended additively.
- `material_requirements[]` becomes the preferred step-level material contract.
- Existing `material_inputs[]` and `material_outputs[]` remain accepted as legacy compatibility fields.
- Tree release snapshots both:
  - `snapshot_json.material_requirements`
  - legacy `snapshot_json.material_inputs` / `snapshot_json.material_outputs` derived from material requirements when needed for existing execution code.
- Tree release material planning reads `material_requirements[]` first and falls back to `material_inputs[]`.
- `public.recipe_process_tree_preview(uuid)` and `public.create_batch_from_recipe_tree_release(jsonb)` function comments are bumped after behavior changes.
- `public.recipe_process_tree_preview(uuid)` is bumped again when material quantity validation is added after source review.
- `public.create_batch_from_recipe_tree_release(jsonb)` is bumped again when step-level material requirement type-code precedence is corrected after source review.
- System craft-beer default process steps are stored in `public.registry_def.spec.process_tree[]` for `def_key = 'craft_beer_process_v1'`.
- Recipe creation may read the active system `recipe_template` row and copy its defaults into the new recipe version body.
- No existing recipe version rows are changed by the template seed.

## Validation Plan
- Validate JSON files:
  - `jq empty docs/data/recipe_schema_v2.json docs/data/recipe_sample_v2.json`
- Validate registry schema SQL embedded JSON matches or parses.
- Validate sample SQL embedded `$json$` bodies parse as JSON where practical.
- Run static checks:
  - `git diff --check -- <touched files>`
- Run frontend checks after source changes:
  - `npm run type-check` in `beeradmin_tail`
  - lint changed frontend files where practical
  - `npm run build` in `beeradmin_tail`
- If local PostgreSQL is unavailable, report SQL apply as not run.

## Final Decisions
- Implement in this order:
  - current-task spec update
  - JSON schema and docs update
  - sample recipe JSON/SQL update
  - frontend schema-compatible editing
  - backend preview/release compatibility
  - full validation
- Planned process time and planned process temperature are represented as step `parameters[]`.
- Whole-recipe targets such as first wort, OG, FG, SRM, IBU, ABV, and GV are represented as `quality.target_metrics[]`.
- Step-level planned measurements such as pre-boil Plato and post-boil amount are represented as process-node `quality_checks[]`.
- Materials, timed additions, conditional adjustments, and outputs are represented as `material_requirements[]`.
- Each material requirement has a stable `requirement_code` unique within its process node.
- Recipe-specific material analysis and composition values, such as hop alpha acid and malt grist percentage, are represented as `material_requirements[].attributes[]`.
- Hop timing is represented in `material_requirements[].execution.timing`; boil-hop minutes remaining use `before_step_end`.
- Fermentation program logic is represented as `parameters[]` in the first implementation.
- Process tree material badges count `material_requirements[]` when present and use legacy material arrays only as fallback.
- Step editing treats `material_type` and `material_type_code` as equivalent display inputs, and saves both values together for input material requirements.
- Target metric JSON rows must be valid objects with `metric_code`; invalid rows block apply/save.
- The first craft-beer template seed stores default process hierarchy and embedded step/data-capture definitions in one `registry_def` record.
- Recipe creation copies `craft_beer_process_v1.spec.process_tree[]` into new craft-beer `recipe_body_v2` recipe bodies and regenerates `flow.steps[]`.
- Recipe creation resolves `step_template_code` and `data_capture_template_codes[]` from embedded template definitions into concrete node fields so release does not depend on registry lookup.
- Existing/current recipe source and `recipe_body_v1` compatibility are retained until a separate migration plan explicitly removes them.
- The existing Copy action keeps copying the selected source recipe version unchanged; it does not replace source process data with the craft-beer template.

## Validation Results
- Craft beer template seed validation:
  - `DB/dml/registry_def/craft_beer_process_template_v1.sql` embedded JSON parses: passed.
  - Internal template reference check passed: 19 process nodes, 15 executable steps, 12 embedded step templates, 1 embedded data-capture template.
  - `git diff --check -- specs/current-task.md specs/recipe-template-registry-grand-design.md docs/UI/mes/recipelist.md DB/dml/registry_def/craft_beer_process_template_v1.sql`: passed.
  - SQL apply test: not run because no local PostgreSQL server is listening on `/tmp/.s.PGSQL.5432`.
- Template-populated create flow validation:
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/views/Pages/RecipeList.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
  - `DB/dml/registry_def/craft_beer_process_template_v1.sql` embedded JSON parses: passed; 19 process nodes, 15 executable steps, 12 embedded step templates, 1 embedded data-capture template.
  - `git diff --check -- specs/current-task.md docs/UI/mes/recipelist.md beeradmin_tail/src/views/Pages/RecipeList.vue DB/dml/registry_def/craft_beer_process_template_v1.sql`: passed.
  - Full `npm run lint` was not run because the package script is `eslint . --fix`; targeted lint was run on the changed Vue file instead.
  - Unit tests: not run because the available package scripts do not define a unit-test command.
- Review-fix validation:
  - `jq empty beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json docs/data/recipe_schema_v2.json docs/data/recipe_sample_v2.json`: passed.
  - `git diff --check -- <review-fix touched files>`: passed.
  - B0349 sample recipe SQL embedded JSON parses: passed.
  - `npm run type-check` in `beeradmin_tail`: passed.
  - `npx eslint src/lib/recipeProcessTree.ts src/views/Pages/RecipeEdit.vue src/views/Pages/RecipeStepEditor.vue src/views/Pages/components/RecipeProcessTreeNode.vue --max-warnings=0`: passed.
  - `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
- `jq empty docs/data/recipe_schema_v2.json docs/data/recipe_sample_v2.json beeradmin_tail/src/locales/en.json beeradmin_tail/src/locales/ja.json`: passed.
- Registry schema SQL embedded JSON parses and matches `docs/data/recipe_schema_v2.json`: passed.
- B0349 sample recipe SQL embedded JSON parses: passed.
- `git diff --check -- <touched files>`: passed.
- `npm run type-check` in `beeradmin_tail`: passed.
- `npx eslint src/lib/recipeProcessTree.ts src/views/Pages/RecipeEdit.vue src/views/Pages/RecipeStepEditor.vue src/views/Pages/components/RecipeProcessTreeNode.vue --max-warnings=0`: passed.
- `npm run build` in `beeradmin_tail`: passed with the existing large-chunk Vite warning.
- Unit tests: not run because the available package scripts do not define a unit-test command.
- SQL apply/transaction test: not run because no local PostgreSQL server is listening on `/tmp/.s.PGSQL.5432`.
- Ajv sample schema validation: not run because the installed Ajv does not support the schema's draft 2020-12 meta-schema and `ajv2020` is unavailable.
