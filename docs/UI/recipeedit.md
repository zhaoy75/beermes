# Recipe Edit Legacy Note

This file is retained as a compatibility pointer for older references.

Current recipe edit specification:
- [docs/UI/mes/recipeedit.md](/Users/zhao/dev/other/beer/docs/UI/mes/recipeedit.md)

Nested process-step grand design:
- [specs/recipe-nested-process-step-grand-design.md](/Users/zhao/dev/other/beer/specs/recipe-nested-process-step-grand-design.md)

Current direction:
- `recipe_body_v1` keeps flat `flow.steps[]`.
- `recipe_body_v2` uses canonical `flow.process_tree[]`.
- `flow.steps[]` remains a generated compatibility view for executable leaf nodes during migration.
- Recipe authoring may be tree-structured.
- Batch execution remains flat by releasing only executable leaves to `mes.batch_step`.
