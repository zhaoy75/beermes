# Frontend Production Diagnostics

## Goal

Provide production-level debugging for the Vue frontend without exposing application source code or public source maps.

The recommended approach is:

1. Generate production source maps in CI only.
2. Upload source maps privately to an error tracking service.
3. Deploy only minified assets, not `.map` files.
4. Add structured frontend error logging with release, route, tenant, user, action, and API/RPC context.

## Current State

The frontend is a Vue/Vite application under `beeradmin_tail`.

Current build config in `beeradmin_tail/vite.config.ts` detects production build modes:

```ts
const isProductionBuild = command === 'build' && (mode === 'production' || mode === 'prod')
```

Implemented behavior:

- Vite default production builds use hidden source maps.
- This repo's `npm run build:prod` uses `--mode prod`, and also uses hidden source maps.
- Non-production build modes keep normal source maps.
- JavaScript minification uses Terser.
- `scripts/deploy_remote.sh --env prod` removes `.map` files from `beeradmin_tail/dist` before transferring the Vue app to the server.
- `scripts/deploy_remote.sh --env prod` removes existing `.map` files from the remote app root after transfer.

Remaining production risk:

- Private source-map upload is still a separate deploy task.
- Server/CDN `*.map` blocking is still recommended as defense in depth even though the deploy script removes maps.
- If another deploy path bypasses `scripts/deploy_remote.sh`, it must also prevent `.map` deployment.

## Target Architecture

Use private uploaded source maps plus structured error logging.

```text
Vue app runtime error
  -> error tracking SDK captures exception
  -> event includes release/build id and structured context
  -> vendor uses privately uploaded source map for that release
  -> developer sees original Vue/TypeScript stack trace

Production browser
  -> downloads only minified JS/CSS
  -> cannot download source maps
```

## Recommended Vendor

Default recommendation: Sentry.

Reasons:

- Strong Vue and browser JavaScript support.
- Vite plugin support for source-map upload and release management.
- Good issue grouping, releases, environments, tags, breadcrumbs, and user feedback workflows.

Acceptable alternative: Rollbar.

Use Rollbar if the team already uses it or prefers its workflow. The architecture is the same: private source-map upload, release id matching, structured runtime context, and no public `.map` deployment.

## Source Map Policy

Production builds must not expose source maps publicly.

Environment policy:

| Environment | Source map target | Notes |
| --- | --- | --- |
| Local development | Vite/devtool default | Optimize for developer speed and local debugging. |
| Test/staging | Team decision | May use normal or hidden maps depending on who can access the environment. |
| Production | `hidden` | Required. Generate maps for private upload without exposing source-map comments in bundled files. |

Required behavior:

- Use Vite hidden source maps for production diagnostics only.
- Upload source maps to the private error tracking service during CI/deploy.
- Remove `.map` files from the deploy artifact after upload.
- Block `*.map` access at the static server/CDN as defense in depth.
- Do not commit generated source maps.

Recommended Vite behavior for production:

```ts
build: {
  sourcemap: 'hidden',
}
```

`hidden` still creates map files for upload, but suppresses source-map comments in bundled output.

## Release Identity

Every frontend build must have a stable release id.

Recommended release id:

```text
frontend@<git-sha>
```

Alternative:

```text
frontend@<date>-<short-git-sha>
```

Rules:

- The same release id must be used by the frontend runtime SDK and the source-map upload command.
- The release id must be available in error events.
- The release id must be included in the deploy log.
- The release id should be shown in a hidden diagnostics area or support screen if one is added later.

## Build And Deploy Flow

Recommended production flow:

```bash
npm run build:prod

# Upload dist source maps to private error tracking service.
# Example service: Sentry or Rollbar.

find dist -name '*.map' -type f -delete

# Verify no source maps remain in deploy artifact.
find dist -name '*.map' -type f -print

# Deploy dist.
```

Acceptance requirements:

- `dist` contains no `.map` files after the upload/delete step.
- Built JavaScript files do not contain public `sourceMappingURL=` references.
- Production static server or CDN returns 404/403 for `*.map`.
- Error tracking service can resolve minified stack traces back to original source for the deployed release.

## Static Server / CDN Rule

Even after deleting `.map` files, block source-map access at the server or CDN layer.

Example Nginx rule:

```nginx
location ~* \.map$ {
  return 404;
}
```

This is defense in depth in case a future deploy accidentally includes map files.

## Runtime Error Capture

The Vue app should capture:

- Vue component errors via `app.config.errorHandler`.
- Promise errors via `window.unhandledrejection`.
- Global browser errors via `window.error`.
- API/RPC failures through the app's API wrapper or Supabase call wrapper.

Minimum event fields:

```ts
type FrontendErrorEvent = {
  eventId: string
  release: string
  environment: 'production' | 'staging' | 'test' | 'development'
  occurredAt: string
  route: string
  routeName?: string
  tenantId?: string
  tenantCode?: string
  userId?: string
  userRole?: string
  action?: string
  apiName?: string
  rpcName?: string
  httpStatus?: number
  errorName?: string
  errorMessage?: string
}
```

The error tracking vendor will also capture stack trace, browser, OS, and breadcrumbs.

## Structured Context

Add context intentionally. Avoid sending full application state.

Recommended tags:

- `release`
- `environment`
- `route`
- `tenant_id`
- `tenant_code`
- `user_role`
- `action`
- `api_name`
- `rpc_name`
- `http_status`

Recommended breadcrumbs:

- route changes
- form submit action names
- modal open/close action names
- API/RPC names and status
- important workflow actions such as movement save, batch update, tax report generate, tenant update

Do not include raw payloads by default.

## Privacy And Security Rules

Never send these values to frontend logging:

- passwords
- access tokens
- refresh tokens
- Supabase JWTs
- service role keys
- authorization headers
- invite/recovery links
- full request bodies
- full business documents
- uploaded file contents
- personally sensitive notes
- tax report full XML/PDF content

Allowed with care:

- tenant id
- tenant code
- user id
- user role
- route path
- API/RPC name
- record id when needed for support

Use email address only if the privacy policy and operational need allow it. Prefer user id over email.

## User-Facing Support Flow

When a fatal or important error is captured, the UI should expose a short diagnostic id.

Example message:

```text
An unexpected error occurred.
Diagnostic ID: 01J...
```

Support workflow:

1. User reports diagnostic id, time, page, and action.
2. Operator searches the error tracking service by event id.
3. Developer sees original source stack trace using private source maps.
4. Developer uses structured context to reproduce the workflow.

## Environment Variables

Recommended build-time variables:

```bash
VITE_APP_RELEASE=frontend@<git-sha>
VITE_APP_ENVIRONMENT=production
SENTRY_ORG=<org>
SENTRY_PROJECT=<project>
SENTRY_AUTH_TOKEN=<ci-secret>
```

Rules:

- `SENTRY_AUTH_TOKEN` or Rollbar upload token must exist only in CI/deploy secrets.
- Do not expose upload tokens through `VITE_*` variables.
- Runtime DSN/client token may be public only if the vendor expects it to be public and rate limits are configured.

## Implementation Phases

### Phase 1: Safe Source Map Build

Tasks:

- Change only production Vite source maps from `true` to `hidden`. Done.
- Do not require hidden source maps for local development builds.
- Use Terser for JavaScript minification. Done.
- Add CI source-map upload step.
- Delete `.map` files after upload. Production deploy currently deletes them before transfer; when private upload is added, upload must run before this deletion step.
- Add deploy verification that fails if `.map` files remain.
- Add server/CDN `*.map` deny rule.

Acceptance:

- Production errors resolve to original files in the private error tracker.
- Public production site does not expose `.map` files.

### Phase 2: Runtime Error SDK

Tasks:

- Add the selected frontend error tracking SDK.
- Initialize SDK with `release` and `environment`.
- Capture Vue errors, unhandled promise rejections, and global browser errors.
- Show diagnostic id for important captured errors.

Acceptance:

- A test production error appears in the error tracking service.
- Event has release, environment, route, tenant id/code, and user role.
- Stack trace resolves to source.

### Phase 3: Structured Workflow Context

Tasks:

- Add lightweight action tracking for important workflows.
- Add API/RPC context for Supabase calls.
- Add breadcrumbs for route changes and major UI actions.
- Mask sensitive fields.

Priority workflows:

- authentication and tenant selection
- system-admin tenant edit
- batch create/update/delete
- lot and movement registration
- production, filling, unpacking, movement reversal
- tax report generation and correction

Acceptance:

- Error events show what workflow and API/RPC were active.
- No sensitive raw payloads are captured.

### Phase 4: Operations Runbook

Tasks:

- Document how to search errors by diagnostic id.
- Document how to search by tenant id, route, release, and action.
- Document how to link release id to deployed git commit.
- Document response steps for high-severity production issues.

Acceptance:

- Operator can find a user-reported error within one minute using diagnostic id.
- Developer can identify source file and line without public source maps.

## Recommended Initial Decision

Use Sentry for the first implementation.

Initial implementation should:

- use `build.sourcemap: 'hidden'` for production builds only. Done.
- upload source maps in CI with Sentry Vite plugin or Sentry CLI
- delete `.map` files before deploy
- initialize Sentry in the Vue app with release/environment
- capture Vue runtime errors and unhandled promise rejections
- add route, tenant, user role, action, and API/RPC tags

Rollbar remains acceptable if the team chooses it before implementation starts.

## Open Questions

- Which service will be used: Sentry or Rollbar?
- Where is the production deploy artifact assembled: local script, CI, or server-side deploy script?
- Which server/CDN serves `craftbeer-aierp.jp`, and where should the `*.map` deny rule live?
- What user identity fields are allowed by policy: user id only, or email also?
- Should diagnostic ids be shown in all error toasts or only fatal dialogs?

## References

- Vite `build.sourcemap` supports `true`, `inline`, and `hidden`.
- Sentry Vite plugin supports source-map upload and release management.
- Rollbar supports JavaScript source-map upload.
