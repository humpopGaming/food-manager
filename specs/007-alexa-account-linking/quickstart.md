# Quickstart: Verifying Alexa Account Linking

Manual end-to-end walkthrough of the five user stories, for use once implementation is complete (mirrors the acceptance scenarios in spec.md).

## Prerequisites

- A Google Cloud OAuth client (Web application type) configured with `https://{api-host}/oauth/google-callback` as an authorized redirect URI, plus a second OAuth client (Android type) for the Flutter app's own `google_sign_in` usage. Client ids/secrets set via `dotnet user-secrets` locally (`GoogleSignIn:ClientId`/`ClientSecret`), matching the existing `ApplicationInsights:ConnectionString`/`GoogleWebhook:SharedSecret` configuration pattern.
- An Alexa skill in the developer console with account linking enabled, Authorization URI = `https://{api-host}/oauth/authorize`, Access Token URI = `https://{api-host}/oauth/token`, and a client id/secret matching `Alexa:OAuthClientId`/`Alexa:OAuthClientSecret` in configuration.
- The Food Manager Android app installed and at least one shopping list already created locally.

## US1 — Sign in and choose a list to voice-enable

1. Open Settings → "ALEXA" section → "Sign in with Google". Complete Google sign-in.
2. Open a list's actions sheet (double-tap a list on Lists Home) → "Set as Alexa voice list".
3. **Expect**: confirmation shown; Settings' Alexa section now shows the chosen list's name. No error, regardless of whether that list was ever shared.

## US2 — Link an Alexa account using Google sign-in

1. In the Alexa app, search for and enable the Food Manager skill.
2. Complete account linking — sign in with the **same** Google account used in step 1 above.
3. **Expect**: Alexa app reports "successfully linked."

## US3 — Voice add/edit/delete operate on the linked list

1. Say "Alexa, tell Food Manager to add milk."
2. **Expect**: "milk" appears on the designated list, visible in the app within a few seconds (matching the existing near-real-time sync from 005 if the list is shared).
3. Repeat with a second, separate Google account + separate Alexa account linked to a different list; confirm no cross-contamination.

## US4 — Voice commands from an unlinked account are rejected clearly

1. From an Alexa account that has never completed linking, say "Alexa, tell Food Manager to add milk."
2. **Expect**: Alexa responds that the account needs to be linked, with a card in the Alexa app prompting to link. No item added anywhere.

## US5 — Change the designated voice list

1. With an already-linked account, open a *different* list's actions sheet → "Set as Alexa voice list".
2. Say "Alexa, tell Food Manager to add eggs" (no re-linking).
3. **Expect**: "eggs" appears on the newly designated list, not the original one.

## Spot-checks from Clarifications

- Sign in with Google on a device that already shares a list via an existing invite code (005) → that shared list is selectable in step US1.2, and the members drawer (006) on that list shows the signed-in user's Google name.
- Complete Alexa account linking (US2) *before* ever opening the app or doing US1 → linking still succeeds; voice commands respond with "choose a list in the app" rather than "link your account" until US1.2 is done.
