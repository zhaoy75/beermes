# Current Task

## Goal
- Remove the Vite/esbuild CSS minification warnings caused by invalid generated scrollbar selectors.

## Scope
- Update the Tailwind custom scrollbar utilities in `beeradmin_tail/src/assets/main.css`.
- Replace nested pseudo-element rules inside `@utility` with normal CSS utility classes.
- Preserve the existing `no-scrollbar` and `custom-scrollbar` class behavior.

## Non-Goals
- Do not change app layout or component markup.
- Do not change Tailwind theme colors or global design tokens.
- Do not address unrelated large chunk warnings.
- Do not change frontend feature behavior.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/assets/main.css`

## Data Model / API Changes
- No data model changes.
- No API changes.
- CSS generation change only:
  - avoid `::-webkit-scrollbar-thumb:is()` output during minification.

## Validation Plan
- Run `npm run build:prod` in `beeradmin_tail` and confirm the unexpected `)` CSS warnings are gone.
- Run `npm run test --if-present` in `beeradmin_tail`.
- Confirm scrollbar utility definitions with `rg`.
- Run scoped `git diff --check` for changed files.

## Planned File Changes
- Rewrite `@utility no-scrollbar` as `.no-scrollbar` rules under `@layer utilities`.
- Rewrite `@utility custom-scrollbar` as `.custom-scrollbar` rules under `@layer utilities`.
- Keep the dark scrollbar thumb override.

## Final Decisions
- Rewrote `no-scrollbar` and `custom-scrollbar` from nested `@utility` definitions into normal CSS selectors under `@layer utilities`.
- Removed `custom-scrollbar` from the `@apply` list on `.fc .fc-view-harness` because it is no longer a Tailwind utility candidate.
- Applied the same scrollbar pseudo-element styling directly to `.fc .fc-view-harness` to preserve the previous FullCalendar scrollbar behavior.
- The generated CSS no longer contains the invalid `::-webkit-scrollbar-thumb:is()` selector that caused esbuild's unexpected `)` warning.

## Validation Results
- `npm run build:prod` passed in `beeradmin_tail`; type-check passed as part of this command.
- The previous CSS minification warnings for `Unexpected ")"` did not appear after the scrollbar utility rewrite.
- `npm run build:prod` still emitted the existing large chunk-size warning, which is unrelated to this CSS syntax fix.
- `npm run test --if-present` completed successfully; no test script output was produced.
- `rg` confirmed scrollbar utility selectors are now normal CSS selectors, not `@utility` blocks.
- Scoped `git diff --check` passed for `specs/current-task.md` and `beeradmin_tail/src/assets/main.css`.
