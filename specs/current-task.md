# Current Task

## Goal
- Fix UUID validation that rejects valid PostgreSQL UUID literals such as `00000000-0000-0000-0000-000000000001`.

## Scope
- Review relevant system-admin and Supabase tenant-context docs before code changes.
- Update Edge Function request validation to accept canonical UUID strings regardless of RFC version nibble.
- Keep validation strict enough to reject non-UUID strings.
- Apply the same UUID format rule to related tenant/user admin Edge Functions so behavior is consistent.
- Check nearby frontend UUID helpers for the same version-nibble issue.

## Non-Goals
- Do not change authorization behavior.
- Do not change tenant lookup or membership checks.
- Do not change database schema.
- Do not alter sentinel UUID values.

## Affected Files
- `specs/current-task.md`
- `supabase/supabase/functions/set-tenant/index.ts`
- `supabase/supabase/functions/invite-member/index.ts`
- `supabase/supabase/functions/accept-invitation/index.ts`
- `supabase/supabase/functions/system-admin-action/index.ts`
- `supabase/supabase/functions/user-admin-action/index.ts`
- Frontend UUID helper files if they use the same version-restricted regex.

## Data Model / API Changes
- No data model changes.
- API validation now accepts any canonical UUID group pattern:
  - `8-4-4-4-12` hex digits
  - no restriction on UUID version/variant nibbles

## Validation Plan
- Run targeted search to confirm old version-restricted UUID regexes are removed from Edge Functions.
- Run `bash -n scripts/deploy_remote.sh` because previous deploy-script edits are still in the worktree.
- Run frontend type-check if frontend UUID helpers are changed.
- Run `git diff --check`.

## Planned File Changes
- Replace version-restricted UUID regexes with canonical PostgreSQL-compatible UUID regexes.
- Update final decisions and validation results after implementation.

## Final Decisions
- Edge Function UUID validation now accepts canonical PostgreSQL UUID strings without enforcing RFC version or variant nibbles.
- The accepted format is still strict: `8-4-4-4-12` hexadecimal groups only.
- The change was applied to:
  - `set-tenant`
  - `invite-member`
  - `accept-invitation`
  - `system-admin-action`
  - `user-admin-action`
- Frontend `isUuidLike` helpers in `FillingReport.vue` and `BatchPacking.vue` now use the same format rule.
- Authorization and database lookup behavior were not changed.

## Validation Results
- Targeted regex search for old version-restricted UUID patterns in changed Edge Function/frontend files: passed; no matches remained.
- `bash -n scripts/deploy_remote.sh`: passed.
- `npm run type-check` in `beeradmin_tail`: passed.
- `git diff --check`: passed.
