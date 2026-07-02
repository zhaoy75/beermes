# Recipe Nested Process Step Grand Design

## Goal
- Support recipes with nested process steps without breaking current batch execution.
- Let recipe authors model real manufacturing structure:
  - process group
  - phase
  - operation
  - executable task
- Keep execution durable, queryable, and compatible with the current `mes.batch_step` workspace.

## Existing Problem
- Current recipe JSON uses a flat list:
  - `recipe_body_json.flow.steps[]`
- Current batch release loops only over top-level `flow.steps[]`.
- Current execution creates one row in `mes.batch_step` per top-level step.
- Current UI assumes one executable step route:
  - `/batches/:batchId/step/:stepId`
- A nested recipe such as `Brew -> Mash -> Rest 1 / Rest 2` cannot be represented cleanly:
  - grouping information is lost if flattened manually
  - execution breaks if nested children are inserted directly into `flow.steps[]`
  - step ordering and dependencies become ambiguous

## Documentation-First Modification Scope
- Specs/docs must be updated before runtime implementation.
- The documentation scope is:
  - recipe schema docs for `recipe_body_v2`
  - registry seed scope for `DB/dml/registry_def/recipe_body_schema_v2.sql`
  - recipe sample docs showing `flow.process_tree[]`
  - recipe list/edit/step-editor UI docs
  - batch creation/edit/step-execution/summary UI docs
  - stored-function docs for additive tree preview/release RPCs
  - grand-design docs that previously referenced only `flow.steps[]`
- The accepted database slice added registry DML and additive stored functions only; it did not add DDL table definitions.
- The completed programming slice then wires the hidden development-mode frontend to that additive DB slice:
  - recipe tree authoring in `RecipeEdit.vue`
  - stable executable-node editing in `RecipeStepEditor.vue`
  - tree-aware batch preview/release from `BatchList.vue`
  - hierarchy display on batch edit, step execution, and execution summary pages

## Design Principle
- Authoring can be hierarchical.
- Execution should remain flat at the executable-leaf level.
- Group nodes organize the recipe but do not become executable `mes.batch_step` rows unless explicitly marked executable.
- Every executable released step must carry enough hierarchy metadata to reconstruct its path.

## Terminology
- Process node: any item in the recipe process tree.
- Group node: a non-executable container, such as brewing, mashing, fermentation, packaging.
- Executable step: a leaf task that operators can start, complete, save actuals for, and post outputs from.
- Node id: stable node identity used by editor routes, dependencies, and generated compatibility rows.
- Path: display hierarchy address from root to the node, for example `BREW/MASH/MASH_REST_65C`; it is not the primary route or dependency key.
- Display sequence: human-friendly order value, for example `10.20.30`.
- Execution sequence: numeric sortable order used by the batch state machine.

## Recommended Model

### Recipe Authoring JSON
- Add `flow.process_tree[]` as the canonical hierarchical model.
- Keep `flow.steps[]` for backward compatibility during migration.
- New recipe versions should write both during the transition:
  - `flow.process_tree[]`: canonical authoring tree
  - `flow.steps[]`: generated compatibility view of executable leaves
- Existing `recipe_body_v1` documents remain valid and flat.
- New nested recipes should use `recipe_body_v2`.
- `recipe_body_v2` must be registered through the existing `public.registry_def` recipe-schema mechanism before the UI exposes it as a selectable schema:
  - `kind = 'recipe_schema'`
  - `def_key = 'recipe_body_v2'`
  - `spec = docs/data/recipe_schema_v2.json` content
- The implementation file follows the v1 seed pattern as `DB/dml/registry_def/recipe_body_schema_v2.sql`.

Example:

```json
{
  "schema_version": "recipe_body_v2",
  "flow": {
    "process_tree": [
      {
        "node_id": "node-brew",
        "node_code": "BREW",
        "node_name": "Brewing",
        "node_type": "process_group",
        "sequence": 10,
        "execution_mode": "group",
        "children": [
          {
            "node_id": "node-mash",
            "node_code": "MASH",
            "node_name": "Mashing",
            "node_type": "phase",
            "sequence": 10,
            "execution_mode": "group",
            "children": [
              {
                "node_id": "node-mash-in",
                "node_code": "MASH_IN",
                "node_name": "Mash In",
                "node_type": "operation",
                "sequence": 10,
                "execution_mode": "executable",
                "step_template_code": "STEP_MASH_IN",
                "duration_sec": 1800,
                "material_inputs": [],
                "material_outputs": [],
                "equipment_requirements": [],
                "parameters": [],
                "quality_checks": []
              }
            ]
          }
        ]
      }
    ],
    "steps": []
  }
}
```

### Node Contract
- Required for every node:
  - `node_id`
  - `node_code`
  - `node_name`
  - `node_type`
  - `sequence`
  - `execution_mode`
- `execution_mode` values:
  - `group`: contains children, not executable by default
  - `executable`: released to `mes.batch_step`
  - `milestone`: visible in planning/summary, not executed as a step
- Optional hierarchy fields:
  - `children`
  - `dependencies`
  - `parallel_group_code`
  - `min_start_after_sec`
  - `max_hold_before_next_sec`
- Optional executable fields reuse the current flat step contract:
  - `step_template_code`
  - `instructions`
  - `duration_sec`
  - `material_inputs`
  - `material_outputs`
  - `equipment_requirements`
  - `parameters`
  - `quality_checks`
  - `hold_constraints`
  - `notes`

## Release-Time Flattening

### Core Rule
- Batch release traverses `flow.process_tree[]` depth-first by `sequence`.
- Only nodes with `execution_mode = "executable"` become `mes.batch_step` rows.
- Each released `mes.batch_step.snapshot_json` stores the original node plus resolved hierarchy metadata.

### Generated Step Fields
- `mes.batch_step.step_no`:
  - generated as a dense sortable integer, for example 10, 20, 30
  - remains compatible with current state-machine ordering
- `mes.batch_step.step_code`:
  - use leaf `node_code`
  - must be unique among executable leaves in one recipe version
- `mes.batch_step.snapshot_json.node_id`:
  - use leaf `node_id`
  - must remain stable for the life of the recipe version
- `mes.batch_step.step_name`:
  - use leaf `node_name`
- `mes.batch_step.planned_params`:
  - keep existing keys
  - add `hierarchy` object
- `mes.batch_step.snapshot_json`:
  - include original executable node
  - add hierarchy metadata

Example released snapshot metadata:

```json
{
  "node_code": "MASH_IN",
  "node_id": "node-mash-in",
  "node_name": "Mash In",
  "execution_mode": "executable",
  "hierarchy": {
    "path": ["BREW", "MASH", "MASH_IN"],
    "path_names": ["Brewing", "Mashing", "Mash In"],
    "display_sequence": "10.10.10",
    "depth": 2,
    "parent_node_code": "MASH",
    "root_node_code": "BREW"
  }
}
```

## Database Strategy

### Phase 1: JSON-Only Compatibility
- No table changes required.
- Store hierarchy metadata in:
  - `mes.batch_step.planned_params.hierarchy`
  - `mes.batch_step.snapshot_json.hierarchy`
  - `public.mes_batches.released_reference_json.process_tree_summary`
- Add hierarchy-aware release RPCs later rather than modifying existing production functions.

### Phase 2: Query Optimization
- Add nullable columns only after UI/reporting needs prove they are useful:
  - `mes.batch_step.parent_step_code text null`
  - `mes.batch_step.hierarchy_path text[] null`
  - `mes.batch_step.display_sequence text null`
  - `mes.batch_step.depth integer null`
- These columns should be derived from `snapshot_json`, not separately edited by the UI.

### Phase 3: Strong Process Tree Tables
- Only add tables if recipes need cross-version tree analytics, partial release, or reusable sub-process libraries:
  - `mes.recipe_process_node`
  - `mes.batch_process_node`
- This is not recommended for the first implementation because JSONB already matches the current recipe version architecture.

## API Strategy

### New Additive RPCs
- `public.recipe_process_tree_preview(p_recipe_version_id uuid) returns jsonb`
  - requires tenant-admin or release-gated authorization while the feature is hidden
  - post-promotion tenant-user preview access requires an explicit backend permission change
  - validates tree shape
  - returns flattened executable preview
  - returns warnings separately from errors
  - warnings include empty draft groups that are not release-blocking
  - errors include duplicate executable codes, invalid dependencies, missing executable leaves, and circular dependencies
- `public.create_batch_from_recipe_tree_release(p_doc jsonb) returns jsonb`
  - requires tenant-admin or release-gated authorization while hidden
  - selects approved recipe version unless `allow_draft` is explicitly allowed for development
  - traverses `flow.process_tree[]`
  - writes executable leaf rows to `mes.batch_step`
  - writes material plans for leaf `material_inputs`
  - writes hierarchy metadata into snapshots

### Compatibility RPCs
- Keep these unchanged until a release task explicitly migrates callers:
  - `public.create_batch_from_recipe`
  - `public.create_batch_from_recipe_release`
- Existing flat recipes continue to release through current behavior.
- Tree-aware release should fall back to `flow.steps[]` only when `flow.process_tree[]` is absent.
- `public.create_batch_from_recipe_release` may later route to tree release when a caller explicitly requests tree mode, but that should be documented as a separate compatibility decision before implementation.

## Validation Rules

### Tree Validation
- `flow.process_tree[]` must be an array.
- Every node must have unique sibling `node_code`.
- Every node must have globally unique `node_id` within the recipe version.
- Every executable leaf must have a globally unique executable `node_code` within the recipe version.
- `children` is allowed on group and milestone nodes.
- Executable nodes may have children only if a future policy explicitly allows compound executable steps.
- Empty group nodes are warnings in draft and errors on approval/release unless marked `allow_empty = true`.

### Ordering
- Siblings sort by `sequence`, then `node_code`.
- Generated `display_sequence` joins ancestor sequence values.
- Generated `step_no` is dense and stable for a given recipe version at release time.
- Never use decimal numbers for `mes.batch_step.step_no`; current schema expects integer ordering.

### Dependencies
- Dependency references use stable executable `node_id`.
- Dependency payloads may include `from_node_code` and `to_node_code` as denormalized labels only.
- Hierarchy paths are display metadata and must not be the canonical dependency key.
- Dependencies cannot reference group nodes for execution blocking unless converted into all descendant executable leaves.
- Circular dependencies are release-blocking errors.
- The first implementation should support only linear depth-first execution and store dependency metadata for display.

### Quantities and Time
- Quantities must stay numeric with explicit `uom_code`.
- Do not infer unit conversions during tree flattening.
- Operational timestamps remain `timestamptz`.
- Business dates and date-only fields follow JST rules from `docs/domain/date-and-time.md`.

## UI Design

### Recipe Editor
- Tenant-user editing permissions are the post-promotion target.
- While the route is hidden, recipe list/edit/preview actions remain development-mode and tenant-admin or release-gated.
- Replace the flat process table with a beautified process-tree editor:
  - expand/collapse groups
  - add child node
  - add sibling node
  - duplicate node
  - move up/down within siblings
  - drag-and-drop reorder
  - drag-and-drop movement into group nodes
  - convert group to executable only when validation allows it
- Show executable leaf count separately from total node count.
- Preserve the current step editor for executable nodes.
- Add a lightweight group editor:
  - code
  - name
  - type
  - sequence
  - instructions/notes
- Do not put all child details in one huge nested form. Open one node editor at a time.
- Tree rows should be optimized for scanning:
  - render with a recursive process-tree node component patterned after the Site Management tree component
  - a dedicated drag handle
  - depth indentation and expand/collapse affordance without vertical guide/grid lines
  - node name as the primary clickable edit entry point
  - row-level preview warning/error icon when validation messages match the node
  - compact separate metric columns for duration, materials, parameters, and quality checks
  - avoid noisy repeated row labels such as node type label, child count, node code, display sequence, and full hierarchy path in the main row
  - keep row height narrow with compact padding and controls
  - include a compact `操作` column for duplicate and delete icons only
- Section chrome should stay minimal:
  - no explanatory flow subtitle under the `工程ステップ` heading
  - no summary panel for node/group/executable/compatibility counts
  - no expand-all/collapse-all controls in the summary area
  - selected-parent add operations are merged into the existing right-side `工程ステップ` header action row with tree preview, root group add, subgroup add, and step add
- Drag-and-drop rules:
  - use stable `node_id` as identity for every move
  - expose explicit before/after drop zones on each recursive node
  - support only sibling reorder within the same parent group in this UI pass
  - reject cross-group movement, drops into groups, root-level movement, and self drops
  - resequence siblings and regenerate compatibility `flow.steps[]` after accepted moves
  - do not show move up/down row buttons while drag-and-drop is the ordering control
- Editing rules:
  - do not show a separate row `Edit` button
  - selecting a row marks the active process node for header operations
  - clicking an executable node name opens the dedicated step editor
  - clicking a group or milestone name opens the compact node editor in a right-side drawer
  - add-child actions must not be duplicated in a row
  - `グループ追加` should always create a root-level group
  - `子グループ追加` should use the selected group/milestone row as parent and be disabled without a valid parent
  - `ステップ追加` should use the selected group/milestone row as parent when available
  - duplicate and delete actions should sit in each row's `操作` column with hover titles and disabled states
  - keep the full preview result panel, but use row icons to point users to affected nodes
- Implementation should use a proven Vue drag-and-drop library when source work starts, unless the existing frontend stack already provides an equivalent local pattern.

### Batch Edit
- Tenant-user execution visibility is the post-promotion target.
- While hidden, execution detail and summary actions require development-mode and tenant-admin or release-gated access.
- Keep the compact execution table.
- Display group/path context:
  - `Brewing / Mashing / Mash In`
- Keep row click behavior on executable steps only.
- Group rows can appear as non-clickable section headers if useful.

### Batch Step Execution
- Keep one page per executable `mes.batch_step`.
- Header shows hierarchy path.
- Previous/next navigation follows generated executable order.
- Group nodes are not execution pages.

### Execution Summary
- Show both:
  - tree view grouped by hierarchy
  - flat execution status list for operators
- Aggregated group status is derived:
  - all children complete -> complete
  - any child in progress -> in progress
  - any child blocked/hold -> attention
  - no children started -> pending

## Migration Plan

### Step 1: Design and Schema
- Add `recipe_body_v2` JSON schema with `flow.process_tree[]`.
- Require stable `node_id` on every process node.
- Keep `recipe_body_v1` schema valid.
- Add a compatibility generator that builds `flow.steps[]` from executable tree leaves.

### Step 2: Read-Only Preview
- Add preview UI and RPC.
- Show flattened executable steps before release.
- Do not create batches yet from the new tree path.

### Step 3: Additive Tree Release
- Add `create_batch_from_recipe_tree_release`.
- Keep it development-gated.
- Release tree recipes into existing `mes.batch_step` rows.

### Step 4: UI Authoring
- Update `RecipeEdit.vue` to edit `process_tree[]`.
- Continue saving generated `flow.steps[]` until all release paths are migrated.

### Step 5: Reporting and Promotion
- Update execution summary to group steps by hierarchy metadata.
- Promote only after:
  - flat recipes still release correctly
  - tree recipes release correctly
  - step execution, material plans, quality checks, and intermediate output posting still work

## Recommended Implementation Slices

### Slice A: Spec and Preview
- Add `recipe_body_v2` schema.
- Add tree validation utility.
- Add preview RPC.
- Add tests for flattening and validation.
- Update docs before SQL/Vue changes:
  - `docs/data/recipe_schema_v2.json`
  - `docs/data/recipe_sample_v2.json`
  - new stored-function docs for preview/release
  - UI docs for tree authoring and hierarchy display

### Slice B: Recipe Editor Tree UI
- Add tree table and node editor.
- Save both `process_tree[]` and generated `steps[]`.
- Route executable node editing by `node_id`; use hierarchy path only for display.
- Keep existing flat recipes editable by converting flat steps into a default tree on load.
- Beautify `工程ステップ` before adding complex movement:
  - add section summary counts and preview status
  - distinguish group, milestone, and executable rows visually
  - move dense node metadata into a primary row cell
  - keep operational metrics compact and aligned
- Add drag-and-drop in phases:
  - phase 1: sibling reorder only
  - phase 2: drop onto group nodes and root drop zone
  - phase 3: keyboard parity and optional persisted expand/collapse UI state
- Preserve current release and execution contracts while improving the authoring UI.

### Slice C: Tree Release RPC
- Add additive release RPC.
- Release executable leaves into `mes.batch_step`.
- Store hierarchy metadata in snapshots.
- Add SQL tests or local DB apply checks.

### Slice D: Execution Display
- Show hierarchy path in `BatchEdit.vue`, `BatchStepExecution.vue`, and summary.
- Keep execution state machine unchanged.

## Risks
- Users may expect group nodes to have independent status. The first implementation should derive group status, not store it.
- Reordering nested nodes after approval would change generated executable order. Approved recipe versions must remain immutable.
- Duplicate leaf codes are easy in large trees. Release must block them.
- Parallel branches are a real future need, but the first implementation should not change the state machine until dependency semantics are approved.

## Final Recommendation
- Use `flow.process_tree[]` as the canonical authoring model.
- Continue releasing only executable leaves into `mes.batch_step`.
- Store hierarchy metadata in JSON snapshots first.
- Add physical hierarchy columns only when reporting or filtering needs justify them.
- Keep all changes additive and gated until flat and nested recipes both pass release and execution validation.
