## Purpose
- Search, browse, create, copy, open, and delete recipes using the `mes` schema recipe master model.
- Show either the current version per recipe or every version row.
- Resolve the effective schema key before creating or copying a recipe.

## Entry Points
- MES -> Recipe Management -> Recipe List

## Users and Permissions
- While recipe management is hidden:
  - only development-mode users with tenant-admin or release-gated validation access can create, copy, edit, or delete recipes
  - normal tenant users must not see recipe management navigation or direct routes
- After recipe management is promoted:
  - the tenant-user permissions below become the target behavior
- Tenant user:
  - can browse recipe headers and versions
  - can create a new recipe
  - can copy a selected recipe version into a new recipe
  - can open recipe edit
  - can delete a recipe header if backend policy allows it
- Admin:
  - same as tenant user

## Page Layout
### Header
- Title: `Recipe List`
- Actions:
  - `New`
  - `Refresh`
  - `Reset`

### Search Section
- Fields:
  - keyword
  - category
  - industry
  - version status
  - show all versions

### List Section
- Desktop:
  - table
- Mobile:
  - card list

### Modal Dialog
- `New Recipe`
- `Copy Recipe`
- `Delete Confirmation`

## Field Definitions
### Search Fields
- `Keyword`
  - target fields:
    - `mes.mst_recipe.recipe_code`
    - `mes.mst_recipe.recipe_name`
- `Category`
  - source:
    - distinct values from `mes.mst_recipe.recipe_category`
- `Industry`
  - source:
    - distinct values from `mes.mst_recipe.industry_type`
- `Version Status`
  - values:
    - `draft`
    - `in_review`
    - `approved`
    - `obsolete`
    - `archived`
- `Show All Versions`
  - unchecked:
    - show one row per recipe using `current_version_id` when available
  - checked:
    - show every `mst_recipe_version` row

### List Columns
- `Recipe Code`
  - from `mes.mst_recipe.recipe_code`
- `Recipe Name`
  - from `mes.mst_recipe.recipe_name`
  - clickable to open recipe edit
- `Version`
  - from `mes.mst_recipe_version.version_no`
- `Version Status`
  - from `mes.mst_recipe_version.status`
- `Recipe Status`
  - from `mes.mst_recipe.status`
- `Category`
  - from `mes.mst_recipe.recipe_category`
- `Industry`
  - from `mes.mst_recipe.industry_type`
- `Schema`
  - from `mes.mst_recipe_version.schema_code`
  - fallback:
    - `recipe_body_v1`
  - nested-process recipes should use:
    - `recipe_body_v2`
- `Updated`
  - from recipe-version `updated_at`
  - fallback to recipe-header update time
- `Actions`
  - `Copy`
  - `Delete`

### New Recipe Dialog
- Fields:
  - `Recipe Code` required
  - `Recipe Name` required
- Internal defaults (not user-entered in this dialog):
  - `recipe_category = null`
  - `industry_type = craft_beer`
  - `schema_key = recipe_body_v2`
- Existing flat recipes and the Copy Recipe dialog retain their current metadata behavior.
- Save behavior:
  - create `mes.mst_recipe`
  - create initial `mes.mst_recipe_version`
  - set `mes.mst_recipe.current_version_id`

### Copy Recipe Dialog
- Fields:
  - `Recipe Code` required
  - `Recipe Name` required
  - `Recipe Category` optional
  - `Industry Type` optional
  - `Schema Key` required
- Save behavior:
  - create a new recipe header
  - clone the selected source version body into version `1`
  - set the new header `current_version_id`
- Copy behavior for schema changes:
  - copying v1 to v1 keeps `flow.steps[]`
  - copying v2 to v2 keeps `flow.process_tree[]` and generated `flow.steps[]`
  - converting v1 to v2 should create a default process tree from the flat steps only when an explicit conversion action is implemented
  - converting v2 to v1 should be blocked or require an explicit flatten-only conversion

## Actions
### Refresh
- Reload:
  - `mes.mst_recipe`
  - `mes.mst_recipe_version`

### New
- Validate the schema key through `public.recipe_schema_get`.
- Create recipe header and initial version.
- Navigate to:
  - `/recipeEdit/:recipeId/:versionId`

### Open
- Open the selected recipe/version row.
- Pass `schemaKey` in route query for immediate schema loading.

### Copy
- Copy the selected version body into a new recipe/version pair.

### Delete
- Delete the recipe header from `mes.mst_recipe`.
- Recipe versions follow FK cascade rules.

## Business Rules
- Recipe list source of truth is:
  - `mes.mst_recipe`
  - `mes.mst_recipe_version`
- The page does not depend on:
  - `public.mes_recipes`
  - `mes_ingredients`
  - `public.mst_materials`
  - `public.mst_category`
- New recipes start as:
  - recipe status `active`
  - version status `draft`
  - version number `1`
- Schema selection belongs to registry-managed configuration in `registry_def`.
- `recipe_body_v2` must exist in `registry_def` before it is offered as a valid schema option:
  - `kind = 'recipe_schema'`
  - `def_key = 'recipe_body_v2'`
  - seed file: `DB/dml/registry_def/recipe_body_schema_v2.sql`
- The craft beer starter process template is seeded separately:
  - `kind = 'recipe_template'`
  - `def_key = 'craft_beer_process_v1'`
  - seed file: `DB/dml/registry_def/craft_beer_recipe_template_v1.sql`
- If `public.recipe_schema_get('recipe_body_v2')` fails, the UI must not create a v2 recipe body.
- New recipe defaults are craft-beer focused:
  - `industry_type = craft_beer`
  - `schema_key = recipe_body_v2`
  - these values are applied internally and are not shown as fields in the New Recipe dialog
- For a new craft-beer `recipe_body_v2`, the initial recipe body must copy the active system `craft_beer_process_v1` template:
  - copy `spec.process_tree[]` into `flow.process_tree[]`
  - resolve embedded `definitions.step_templates[]` into concrete node fields such as `parameters[]`, `quality_checks[]`, and `completion_rules`
  - keep `data_capture_template_codes[]` as trace intent; concrete trace/data-capture definitions are resolved from the selected batch template during batch release
  - regenerate `flow.steps[]` from `flow.process_tree[]`
  - save `mes.mst_recipe_version.template_code` from `spec.template_code`
- For non-template create paths, the initial recipe body may still include empty flow arrays.
- `flow.process_tree[]` is canonical for nested authoring.
- `flow.steps[]` is a generated compatibility view for release paths that still read flat steps.
- Any v2 create/copy/conversion path that changes `flow.process_tree[]` must regenerate `flow.steps[]` before schema validation and persistence.
- Existing recipe versions are never deleted or backfilled by the create flow.

## Data Handling
- Recipe header:
  - `mes.mst_recipe`
- Recipe versions:
  - `mes.mst_recipe_version`
- Schema retrieval:
  - `public.recipe_schema_get(p_def_key)`
- Initial recipe body:
  - written to `mes.mst_recipe_version.recipe_body_json`

## Notes
- This page is intentionally lightweight.
- Detailed editing of materials and flow steps belongs to the recipe edit page.
- Recipe list does not validate process tree details beyond schema-key lookup; tree validation belongs to the recipe editor and `public.recipe_process_tree_preview`.
