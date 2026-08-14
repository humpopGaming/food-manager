# Alexa voice pipeline regression script

Re-runnable check for the Food Manager Alexa voice commands (`AddItemIntent`,
`EditItemIntent`, `DeleteItemIntent`), driven by invoking the deployed Lambda
proxy directly with prebuilt request fixtures — no Alexa device, no Alexa app,
no `ask smapi` quota needed for the token-independent half.

## Quick start

```powershell
cd deploy/alexa-lambda/regression
./run-regression.ps1
```

With no arguments this only runs the checks that don't need a linked account:
- **no-token**: a request with no `accessToken` at all must get a "link your
  account" response (an Alexa `LinkAccount` card), never an error.
- **bogus-token**: a syntactically-present but unrecognized `accessToken`
  must behave identically — confirms an unknown/expired/revoked token fails
  closed with a normal voice prompt, not a 500 or a crash.

Both currently pass against the live `food-manager-alexa-proxy` Lambda /
Azure API.

## Running the full suite (add/edit/delete)

The add/edit/delete checks need a **real, currently-valid Alexa
account-linking access token** for a Food Manager account that has a
designated Alexa voice list (Settings → sign in with Google → open a list's
menu → "Set as Alexa voice list" in the app). Pass it with `-AccessToken`:

```powershell
./run-regression.ps1 -AccessToken "Atza|...your-token..."
```

This additionally runs:
- **add-item**: adds a uniquely-named item (`RegressionMilk-####`), expects
  `"I've added ..."`.
- **edit-item**: renames that item, expects `"I've updated ..."`.
- **delete-item**: removes it, expects `"I've removed ..."`.
- **out-of-slot-item**: `AddItemIntent` with item name `"beans"`, which is
  outside the ~19-word closed `ItemName` slot list. See the caveat below —
  this only tests half of the real behavior.

### Getting a fresh access token

Access tokens from this flow expire after ~1 hour, so there's no fixture for
"the token" — you have to mint one per run:

1. On the emulator/device, open Chrome and start the OAuth authorize flow:
   `https://app-foodmanager-prod-42pt3vaj7pm3u.azurewebsites.net/oauth/authorize?...`
   (see `AlexaController`/`OAuthController` and the Alexa skill's account
   linking config in the developer console for the exact client id/redirect
   URI — the skill's account linking screen shows the authorize/token URLs
   it's configured with).
2. Sign in with Google when prompted (the emulator has a cached Google
   account, so this is normally silent — see the main QA report for a caveat
   about the in-app Google Sign-In button behaving differently from this
   browser-based OAuth flow; they are different code paths).
3. Capture the `code` query param from the redirect, either from the
   browser's address bar (`adb exec-out screencap`) or by dumping the UI:
   `adb shell uiautomator dump //sdcard/ui.xml && adb pull //sdcard/ui.xml`.
4. Exchange the code for an access token:
   ```powershell
   curl -X POST https://app-foodmanager-prod-42pt3vaj7pm3u.azurewebsites.net/oauth/token `
     -d "grant_type=authorization_code&code=<CODE>&client_id=fm-alexa-e2fb2a5c3d0354f2&client_secret=<Alexa__OAuthClientSecret>"
   ```
5. Take the `access_token` from the response and pass it as `-AccessToken`.

If this flow stalls (e.g. account-linking redirect issues, matching the
"unable to reach the requested skill" HTTPS-endpoint issue noted in the main
QA report), that's a known environment rough edge — the token-independent
half of this script still gives useful signal on its own.

## Why "beans" only proves half the story

`out-of-slot-item` calls the Lambda directly with a hand-built JSON payload
where `slots.item.value` is already the literal string `"beans"`. That
bypasses Alexa's own speech-to-slot resolution entirely — in the real
pipeline, a spoken word has to first resolve against the skill's closed
`ItemName` slot type before `AddItemIntent` ever fires.

To test the real thing, use `ask smapi simulate-skill`, which runs actual NLU:

```powershell
ask smapi simulate-skill `
  --skill-id amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4 `
  --stage development `
  --input-content "tell food manager to add beans" `
  --device-locale en-GB --full-response
# then poll:
ask smapi get-skill-simulation `
  --skill-id amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4 `
  --simulation-id <id-from-previous-command>
```

When this was run manually during the QA pass, "beans" resolved with
`ER_SUCCESS_NO_MATCH` against the `ItemName` slot type, but Alexa still
passed the literal spoken text through as `slots.item.value`, and
`AlexaController.GetSlotValue` reads that value directly without checking
the resolution status. So — contrary to the assumption that out-of-slot-list
items are "a known likely gap" — they should work fine for accounts with a
linked, designated voice list. This script's `out-of-slot-item` check
exists to catch a regression in the *controller* half of that behavior;
`ask smapi simulate-skill` is what to reach for if the *NLU* half is ever in
question.

## Files

- `run-regression.ps1` — the runner (PowerShell; this repo's primary shell).
- `fixtures/*.template.json` — request bodies with `{{ACCESS_TOKEN}}`,
  `{{TIMESTAMP}}`, `{{ITEM}}`, `{{NEW_ITEM}}` placeholders filled in per run.
- `fixtures/no-token.json` — static fixture, no placeholders except timestamp.
- `.work/` (created on first run, gitignored-worthy scratch output) — the
  filled-in fixtures actually sent, and raw Lambda responses, per run. Safe
  to delete between runs.

## Relationship to the Flutter integration tests

`src/FoodManager.Flutter/integration_test/shopping_list_crud_test.dart`
covers everything that happens *inside* the app (list/item CRUD, on-device
categorization, check-off/strike-through). This script covers everything
that happens *outside* the app (Alexa → Lambda → API). Neither one drives
the other; run both for full coverage of the flows in the QA report.
