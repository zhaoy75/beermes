# Current Task

## Goal
- Prevent users from editing their own role on the User Management page, even when they are administrators.

## Scope
- Update `beeradmin_tail/src/views/Pages/UserManagement.vue`.
- Disable the edit action for the currently signed-in active user.
- Add defensive guards so self role-edit cannot proceed even if the UI action is invoked programmatically.
- Add localized self-role-edit error messages.
- Update the user-management UI spec to document the constraint.
- Keep existing self-delete protection unchanged.

## Non-Goals
- Do not change Supabase Auth settings.
- Do not change Edge Function contracts.
- Do not change database schema or RLS.
- Do not alter invite, delete, reset-password, or resend-invitation behavior.
- Do not change role editing for other users.

## Affected Files
- `specs/current-task.md`
- `docs/UI/user_mng.md`
- `beeradmin_tail/src/views/Pages/UserManagement.vue`
- `beeradmin_tail/src/locales/en.json`
- `beeradmin_tail/src/locales/ja.json`

## Data Model / API Changes
- No data model changes.
- No API changes.
- UI behavior change:
  - `users` page edit button is disabled when the row's `memberUserId` matches the signed-in user's id.
  - `openEdit` and `saveUser` reject self role-edit with a localized message.

## Validation Plan
- Run `npm run build:prod` in `beeradmin_tail`.
- Run `npm run test --if-present` in `beeradmin_tail`.
- Parse locale JSON files.
- Run targeted non-mutating lint on touched frontend files if feasible.
- Run `git diff --check`.

## Planned File Changes
- Use the existing current-user row helper in the edit button disabled condition.
- Reuse the helper in `openEdit` and `saveUser` guards.
- Add `users.errors.selfRoleEditBlocked` in English and Japanese locales.
- Document the self-role-edit constraint in `docs/UI/user_mng.md`.

## Final Decisions
- The existing current-user row helper is now used for both delete and role-edit protections.
- The edit button is disabled for the signed-in user's own active row.
- `openEdit` rejects self role-edit before opening the role form.
- `saveUser` also rejects self role-edit before calling `user-admin-action`.
- Other users' role edits still use the existing `update_member_role` Edge Function flow.
- The user-management UI spec now documents that callers cannot edit their own role, even as `owner/admin`.

## Validation Results
- `npm run build:prod` passed in `beeradmin_tail`.
- Type-check passed as part of `npm run build:prod`.
- `npm run test --if-present` completed successfully; no explicit unit-test script is defined in `beeradmin_tail/package.json`.
- Locale JSON parse passed for `beeradmin_tail/src/locales/en.json` and `beeradmin_tail/src/locales/ja.json`.
- Targeted ESLint on touched frontend files completed with no errors; locale JSON files produced ignore warnings because the ESLint config does not cover JSON.
- `rg` confirmed the edit button, `openEdit`, and `saveUser` all reference the self-role-edit guard/message.
- Scoped `git diff --check` passed for files touched by this task.
- Whole-worktree `git diff --check` was attempted and failed on an unrelated existing `.gitignore` whitespace issue: `.gitignore:5: new blank line at EOF`.
