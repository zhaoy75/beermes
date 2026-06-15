# Current Task

## Goal
- Remove unused image files from `beeradmin_tail/public/images`.
- Keep image assets that are referenced by app source or shared components.

## Scope
- Delete only files that were found unused anywhere in `beeradmin_tail/src` and `beeradmin_tail/index.html`.
- Remove unused TailAdmin/template error illustrations, file icons, and task sample images.
- Keep assets used by layout/common/demo components even if not directly used by page components.

## Non-Goals
- Do not remove referenced images.
- Do not remove missing-image references in sample components in this task.
- Do not change routes, components, or image usage.
- Do not remove non-image public assets.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/public/images/error/*.svg`
- `beeradmin_tail/public/images/icons/*.svg`
- `beeradmin_tail/public/images/task/*`

## Data Model / API Changes
- None.

## Validation Plan
- Re-run an exact image-reference scan for deleted files.
- Run `git diff --check`.

## Planned File Changes
- Delete unused error illustration SVGs.
- Delete unused file-type icon SVGs.
- Delete unused task sample images.

## Final Decisions
- Pending implementation.
