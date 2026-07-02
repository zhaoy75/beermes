## Purpose
- Render a selected recipe version as a read-only Excel-like craft-beer recipe sheet.
- Use `mes.mst_recipe_version.recipe_body_json` as the source.
- Match the B0349-style layout for craft-beer recipes where the data is available.

## Entry Points
- Recipe List row action: Preview
- Recipe Edit header action: Preview
- Direct route:
  - `/recipePreview/:recipeId/:versionId`

## Layout
- The page shows a single centered sheet with fixed millimeter sizing.
- Blocks:
  - name/style header
  - target metrics
  - malt table
  - hop table
  - malt-to-water ratio
  - water and adjustment tables
  - yeast table
  - mashing table
  - boiling table
  - fermentation and memo block
- Missing values render as blank cells, not raw JSON keys.

## Data Mapping
- Recipe name/style:
  - `mes.mst_recipe.recipe_name`
  - `recipe_body_json.recipe_info.name`
  - `recipe_body_json.recipe_info.style`
- Targets:
  - `recipe_body_json.quality.target_metrics[]`
  - legacy `recipe_body_json.recipe_info.targets` only as fallback when a target metric is absent or blank
- Materials:
  - top-level `recipe_body_json.materials.required[]`
  - top-level `recipe_body_json.materials.optional[]`
  - process-node `material_requirements[]`
- Process parameters:
  - executable process-node `parameters[]`
  - generated flat `flow.steps[].parameters[]` as fallback
- Quality checks:
  - executable process-node `quality_checks[]`
  - generated flat `flow.steps[].quality_checks[]` as fallback

## Non-Goals
- Do not generate or download a physical `.xlsx` file in this pass.
- Do not introduce new recipe tables.
- Do not mutate recipe data from the preview page.
