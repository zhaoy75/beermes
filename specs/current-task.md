# Current Task

## Goal
- Write a project spec for production Vue frontend debugging without exposing source code.
- Cover private source-map upload plus structured frontend error logging.
- Tailor the recommendation to the current Vue/Vite frontend.
- Clarify that hidden source maps are required only for production builds.

## Scope
- Document the target production debugging architecture.
- Document current build risk where production source maps may be generated publicly.
- Specify recommended source-map, release, logging, privacy, and deployment controls.
- Make production-only hidden source-map behavior explicit.
- Keep this as a documentation-only task.

## Non-Goals
- Do not implement Sentry, Rollbar, or any other vendor integration yet.
- Do not change `vite.config.ts`, deployment scripts, or application code yet.
- Do not choose final paid vendor contract terms.

## Affected Files
- `specs/current-task.md`
- `specs/frontend-production-diagnostics.md`

## Data Model / API Changes
- None.

## Validation Plan
- Review the new document for project-specific accuracy.
- Run `git diff --check`.

## Planned File Changes
- Add a new production diagnostics spec.
- Include recommended phased implementation steps.
- Include acceptance criteria and security/privacy rules.
- Clarify production-only hidden map behavior.

## Final Decisions
- Added `specs/frontend-production-diagnostics.md`.
- Documented the current `sourcemap: true` production risk in `beeradmin_tail/vite.config.ts`.
- Recommended Sentry as the default service, with Rollbar as an acceptable alternative.
- Specified hidden source maps, private upload, post-upload `.map` deletion, and static server/CDN `*.map` blocking.
- Clarified that `sourcemap: 'hidden'` is the production build target, not a requirement for local development.
- Specified structured frontend error logging with release, route, tenant, user role, action, and API/RPC context.
- Documented privacy rules for fields that must never be sent to frontend error logging.
- Validation completed:
  - reviewed the production-only hidden source-map clarification
  - `git diff --check` passed
