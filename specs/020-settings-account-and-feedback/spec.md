# Feature Specification: Settings — account deletion, About page, Send feedback

**Feature Branch**: `020-settings-account-feedback`
**Created**: 2026-09-25
**Status**: Draft (decisions taken by the maintainer 2026-09-25, see below)

**Why**: Three RELEASE-CHECKLIST.md items land on the same screen and are done as one spec:
Play's User Data policy requires an **in-app** way to start account deletion (§3 blocker),
the 014 P1 "in-app feedback channel" (P1-6) does not exist, and Settings currently exposes
"Open Source Licenses" and the privacy toggle at the top level.

## Decisions (maintainer, 2026-09-25)

- Implement `DELETE /users/me` now.
- Settings shows **no reference to account deletion or licences** until the user taps the
  bottom **"Food Manager"** card. The **version** stays visible on that card.
- Add **Send feedback** at the **top** of Settings.
- Feedback goes to `humpop.gaming@gmail.com`.
- `url_launcher` may be re-added (needed for the mail composer and the privacy-policy link).

## User Scenarios & Testing

### User Story 1 — Send feedback (P1)

A tester taps **Send feedback** at the top of Settings and their mail app opens with a
pre-filled message to `humpop.gaming@gmail.com`: subject "Food Manager feedback", body
containing app version + build, device model, Android version, and a blank area to write in.
No list content, account e-mail or identifiers are added.

**Acceptance**
1. The row is the first thing under the Settings header, above Account.
2. Tapping it launches a `mailto:` URI with the subject/body above. Works with no network
   (a mail app queues the message itself); the app makes no network call.
3. If no mail app can handle the URI, a snackbar says "No email app found. You can write to
   humpop.gaming@gmail.com" — never a silent no-op, never a crash.

### User Story 2 — About page behind the "Food Manager" card (P1)

The bottom card shows "Food Manager" and `Version x (Build n)` and is tappable. Tapping opens
an **About Food Manager** page holding: **Privacy policy** (opens the hosted policy), the
**Share anonymous usage data** toggle (moved from Data & Privacy), **Open Source Licenses**,
and — only when signed in — **Delete account**.

**Acceptance**
1. On the Settings page itself there is no "Open Source Licenses", no "Delete account" and
   no "Data & Privacy" card. The version remains visible.
2. The About page shows the four entries above; "Delete account" is absent when signed out.
3. The analytics toggle keeps its behaviour (persisted, consent gate) — only its location moves.
4. The privacy-policy link is `<API_BASE_URL>/privacy-policy.html` (dev builds open the dev
   API's page, release builds the prod page) — no hard-coded prod URL in the client.

### User Story 3 — Delete account (P1)

A signed-in user can delete their Food Manager account from the About page.

**Flow**: Delete account → confirmation dialog stating exactly what happens → confirm →
progress → signed out, back on Settings, confirmation shown.

**What is deleted (server)**: the user account record, the Alexa link/tokens, every app
session token, the account's Google-identity membership in its designated voice-list
household, and the voice-list designation.

**Shared lists (client-orchestrated, before the server call)**: for each local list that has a
`householdId`: if this device **owns** it → `DELETE /households/{id}` (removes it for
everyone); otherwise → leave it (`MembershipService.leave`). In both cases the list is then
detached locally (`householdId`/`ownerDeviceId` cleared) so the user **keeps their own copy**
as a local-only list. Local lists, categories and corrections are **not** deleted — the
dialog says so.

**Acceptance**
1. Server `DELETE /users/me` accepts a bearer app session token or `googleIdToken` (same auth
   precedence as the other `/users/me` endpoints), returns 204, and afterwards the account,
   its tokens and Alexa link no longer exist in either storage backend. A retry after a lost
   response still succeeds: the stale bearer 401s, the client's existing fallback retries with
   the Google ID token, which re-resolves (and deletes) the account. A 401 with a bad credential
   is a plain failure — the user is not told the account was deleted.
2. Order on the server: Alexa tokens → google membership → user account → session tokens
   (session tokens last, so a mid-way failure can be retried with the same credential).
3. Offline / timeout / 5xx at any step: nothing is half-signed-out locally. The user sees
   "Couldn't delete your account. Check your connection and try again." and can retry; every
   step is idempotent. Non-connectivity failures are reported via `ErrorReporter`
   (`account.delete`) per CLAUDE.md; connectivity failures are not.
4. On success: Google sign-out, session token cleared, Alexa connection state reset, voice-link
   cache cleared, analytics unaffected.
5. The web request path in `data-deletion.html` stays as the fallback and is not removed.

## Out of scope

- Deleting server data for households the user was only a *member* of on other devices, and
  orphaned households from uninstalled devices (there is no index from account → households
  beyond the designated one). The e-mail path covers these.
- Deleting local device data (the user keeps their lists).
- Changing what the privacy policy says beyond the new locations/self-service deletion wording (the page copy was updated; publishing it needs an API deploy).

## Constitution check

Local-first preserved (deletion detaches lists to local-only, never removes them); pages bind
only — orchestration lives in `AccountDeletionService`; test-first; YAGNI: one new dependency
(`url_launcher`) with two present uses.
