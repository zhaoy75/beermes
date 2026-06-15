# Current Task

## Goal
- Show the active tenant name in the shared application header so users can confirm which tenant context they are operating in.
- Reuse the tenant metadata already cached in the auth store and avoid adding header-triggered Supabase calls.
- Place the tenant name immediately to the left of the user menu as contextual text, not as a button-like control.
- Remove the craft beer icon between the tenant name and signed-in user email in the header.
- Remove the visible tenant label text and make the tenant name itself visually prominent.
- Use a neutral tenant-name color instead of the brand accent color.

## Scope
- Add a compact tenant context label to the header action area.
- Use the existing auth-store fallback order: tenant name, tenant code, then tenant id.
- Keep the existing system-admin tenant-context banner as the stronger warning when a system admin is viewing tenant-scoped pages.
- Hide the compact header label when the existing system-admin tenant-context banner is shown to avoid duplicate tenant labels.
- Keep the language selector separate from tenant identity display.
- Keep the user menu dropdown behavior unchanged while simplifying the visible trigger.
- Keep the localized tenant label only for accessibility metadata.
- Avoid button-like styling and strong accent colors for the tenant identity text.

## Non-Goals
- Do not add tenant switching in the header.
- Do not change authentication, tenant context resolution, or API calls.
- Do not add new tenant metadata queries from `AppHeader.vue`.
- Do not change the system-admin tenant management workflow.

## Affected Files
- `specs/current-task.md`
- `beeradmin_tail/src/components/layout/AppHeader.vue`
- `beeradmin_tail/src/components/layout/header/UserMenu.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- None.

## Validation Plan
- Run frontend type-check.
- Run lint for the modified header component if the project script supports it.
- Run JSON parse validation for modified locale files.
- Run `git diff --check`.

## Planned File Changes
- Keep localized header tenant label text for `aria-label`.
- Move the compact, truncated tenant label directly before the user menu.
- Restyle the tenant name as plain but more prominent header context text without border/background/button-like treatment.
- Replace the brand-colored tenant name with a neutral high-contrast text color.
- Remove the beer icon/avatar from the visible user-menu trigger.
- Remove the visible `Tenant` / `テナント` label from the header.
- Add computed visibility so the compact label appears only when a tenant context exists and the system-admin tenant banner is not already visible.

## Final Decisions
- The shared header now shows a compact tenant label when `auth.tenantId` is present.
- The label displays tenant name first, then tenant code, then tenant id as a fallback.
- The compact tenant label is placed immediately before the user menu and uses plain text styling.
- The visible tenant label text is removed; the tenant name itself is emphasized.
- The tenant name uses neutral header text color instead of the brand accent.
- The user-menu trigger no longer shows the craft beer icon before the user email.
- The compact label is hidden while the existing system-admin tenant-context banner is visible, avoiding duplicate tenant context display.
- `AppHeader.vue` does not issue tenant metadata requests; it only reads the existing auth store state.
- Validation completed:
  - `npm run type-check` passed after the tenant-name color update
  - `npx eslint src/components/layout/AppHeader.vue` passed after the tenant-name color update
  - locale JSON parse validation passed in the prior header-label change; locale files were not changed for this placement update
  - `git diff --check` passed after the tenant-name color update
