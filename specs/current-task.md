# Current Task

## Goal
- Fix the Vue I18n message compiler error in the system-admin tenant pages.

## Scope
- Identify locale messages that break Vue I18n compilation.
- Fix the system-admin email placeholder strings without changing page behavior.

## Non-Goals
- Do not change system-admin feature behavior.
- Do not change Vite build configuration in this task.
- Do not modify unrelated localization text.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- None.

## Validation Plan
- Parse locale JSON.
- Search for raw example email placeholders that contain `@`.
- Run frontend type-check if feasible.
- Run `git diff --check`.

## Planned File Changes
- Replace the raw `admin@example.com` locale placeholder with an I18n-safe value.

## Final Decisions
- The runtime error was caused by raw `@` in Vue I18n locale strings.
- Replaced `admin@example.com` with `admin{'@'}example.com` in English and Japanese locale placeholders.
- Vue I18n compiles the escaped placeholder back to `admin@example.com` for display.

## Validation Results
- Parsed `en.json` and `ja.json`: passed.
- Searched locale JSON for remaining raw email examples: none found.
- Direct `@intlify/message-compiler` compile smoke test for `admin{'@'}example.com`: passed.
- `npm run type-check` in `beeradmin_tail`: passed.
- `git diff --check`: passed.
