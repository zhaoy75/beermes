# Password Reset Page Specification

## Purpose
- Provide a dedicated password reset page at `/reset-password`.
- Keep invite acceptance at `/accept-invite`.
- Avoid showing invite-specific title/copy such as `招待を承認` during password recovery.
- Reuse the existing password setup mechanics where possible.

## Recommended Design
- Add a dedicated frontend route:
  - Path: `/reset-password`
  - Route name: `ResetPassword`
  - Meta:
    - `title: 'Reset Password'`
    - `public: true`
- Keep the existing invite route:
  - Path: `/accept-invite`
  - Route name: `AcceptInvite`
  - Meta:
    - `title: 'Accept Invite'`
    - `public: true`
- Reuse the same password setup UI and validation logic for both flows.
- Select the flow by route, not only by Supabase query/hash parameters:
  - `/accept-invite` defaults to invite mode.
  - `/reset-password` defaults to recovery mode.
  - If Supabase provides `type=recovery`, recovery mode should still be honored.
  - If Supabase provides `type=invite`, invite mode should still be honored.

## Why a Separate Route
- The two flows have different user intent:
  - Invite acceptance creates a first password and joins a tenant.
  - Password recovery updates an existing account password.
- A dedicated route makes browser history, logs, support screenshots, and QA clearer.
- Supabase redirect configuration becomes explicit:
  - invite emails redirect to `/accept-invite`
  - recovery emails redirect to `/reset-password`
- The page title and copy can be correct before query/hash parsing completes.

## UI Contract

### Invite Mode
- Route: `/accept-invite`
- Title:
  - Japanese: `招待を承認`
  - English: `Accept Invitation`
- Subtitle:
  - Japanese: `招待されたテナントに参加するため、パスワードを設定してください。`
  - English: `Set your password to join the invited tenant.`
- Primary action:
  - Japanese: `パスワードを設定して参加`
  - English: `Set Password and Join`
- Submit behavior:
  - Verify invite link with `supabase.auth.verifyOtp({ token_hash, type: 'invite' })`.
  - Call `accept-invitation` Edge Function with the new password.
  - Refresh session and redirect to the app.

### Recovery Mode
- Route: `/reset-password`
- Title:
  - Japanese: `パスワード再設定`
  - English: `Reset Password`
- Subtitle:
  - Japanese: `アカウントの新しいパスワードを設定してください。`
  - English: `Set a new password for your account.`
- Primary action:
  - Japanese: `新しいパスワードを設定`
  - English: `Set New Password`
- Submit behavior:
  - Verify recovery link with `supabase.auth.verifyOtp({ token_hash, type: 'recovery' })` when `token_hash` exists.
  - Ensure a Supabase session exists.
  - Call `supabase.auth.updateUser({ password })`.
  - Refresh session and redirect to the app or sign-in page according to the existing auth flow.

## Component Design
- Preferred implementation:
  - Extract shared logic from `AcceptInvite.vue` into a route-aware password setup component, for example `PasswordSetup.vue`.
  - Use the shared component from both `/accept-invite` and `/reset-password`.
- Minimal acceptable implementation:
  - Keep using `AcceptInvite.vue`, but make it derive mode from the route path as well as `type` query/hash.
  - Add `/reset-password` as another route pointing to the same component.
- The page must not rely only on the parsed Supabase `type` value for the first visible title.

## Router/Auth Guard Requirements
- Public unauthenticated routes must include:
  - `/signin`
  - `/accept-invite`
  - `/reset-password`
- Auth redirect guards must not force users away from `/reset-password` while Supabase is establishing the recovery session.
- Existing `/signup` redirect to `/signin` should remain unchanged.

## Supabase Redirect Configuration
- Invite redirect:
  - `INVITE_REDIRECT_URL=https://craftbeer.aierp.jp/accept-invite`
- Password recovery redirect:
  - `RESET_PASSWORD_REDIRECT_URL=https://craftbeer.aierp.jp/reset-password`
- Additional redirect URLs should include both:
  - `https://craftbeer.aierp.jp/accept-invite`
  - `https://craftbeer.aierp.jp/reset-password`
- Local development should include equivalent localhost URLs when testing locally.

## Email Template Contract
- Recovery email buttons should continue using Supabase's `{{ .ConfirmationURL }}`.
- The effective redirect is controlled by Supabase recovery redirect configuration, not by hardcoding app URLs in the email template.

## Error Copy Requirements
- Invite errors should mention invitation:
  - invalid or expired invite link
  - missing invite session
  - failed to accept invitation
- Recovery errors should mention password reset:
  - invalid or expired password reset link
  - missing password reset session
  - failed to reset password
- Shared validation messages can stay shared:
  - password required
  - minimum length
  - password mismatch

## Non-Goals
- No new database tables or columns.
- No changes to `accept-invitation` Edge Function behavior.
- No user-facing self-service password reset request form on sign-in.
- No change to the rule that users should contact an administrator to request password reset.

## Validation Plan For Implementation
- Opening `/accept-invite` shows invite title/copy before and after link verification.
- Opening `/reset-password` shows password reset title/copy before and after link verification.
- Invite links still call `accept-invitation`.
- Recovery links call `supabase.auth.updateUser({ password })` and never call `accept-invitation`.
- Auth guards allow `/reset-password` without redirecting to `/signin`.
- Production config sends invite links to `/accept-invite` and recovery links to `/reset-password`.
