# Alexa connection troubleshooting

Read this before changing or debugging anything in the Alexa path: account linking, the app's
"Connect to Alexa" flow, "Connected" status, the voice list, or the skill itself. It records how
the 2026-10-15 "can't reconnect Alexa" bug was found (PRs #86–#90), including the steps that did
not find it, so the next investigation can start from the steps that worked.

**The short version:** most Alexa bugs here are *state* bugs. Three systems each hold their own idea
of "linked": Amazon's Alexa app, our token table, and the Food Manager app. These can disagree, and
the same person can have more than one Food Manager account. Read the real state in all three
(Alexa app screen, DynamoDB rows, app screen) before reading code. A code-only reading of this bug
looked plausible three different ways, and each of those readings was wrong.

---

## 1. How the link works (what must line up)

```
Alexa app ──(account linking, OAuth)──► FoodManager.Api /oauth/authorize, /oauth/token
   │                                         │ issues access+refresh token for ONE UserAccount
   │ every voice request carries             ▼
   │ session.user.accessToken ──► Alexa Lambda (AlexaController) ──► token row ──► UserAccount
   │                                                                   └─► DesignatedHouseholdId (voice list)
Food Manager app ──(session token, POST /link-status/poll)──► "Connected" if the account has a live token row
```

For an item spoken to Alexa to land in a list, **all of these must be true**:

1. The skill is enabled **and** linked in the Alexa app, to the right environment's skill. Dev is
   "food manager dev"; prod is "food manager". They use separate Lambdas, tables and APIs.
2. Alexa holds a token whose row exists, is not revoked, and is unexpired. If it has expired,
   Amazon refreshes it via `/oauth/token` with the refresh-token grant.
3. That token row's `UserAccountId` is the **same account** the app is signed in to.
   **Accounts are never matched by email.** Signing in to the app with Google and linking Alexa with
   Amazon gives two different accounts, even with the same email address.
4. That account has a `DesignatedHouseholdId`, chosen in the app under Settings → Default Voice
   List, or with the list sheet's Alexa switch.
5. That household exists **in the same environment** as the app build. Dev and prod share one app
   package, so a dev build can hold lists that were shared against prod (spec 013 / PR #86).

Facts that are easy to get wrong:

- **"Disconnect Alexa" in the app cannot unlink the skill on Amazon's side.** It only revokes our
  token rows. Alexa still shows the skill as enabled and "Linked", and keeps sending the dead token.
  The skill then answers "You'll need to link your Food Manager account…".
- **"Link Account" under the skill's Settings only appears after Alexa has been refused once.**
  Until then it shows a non-tappable "Linked". **Disable Skill → Enable to Use** always leads to our
  sign-in page, so that is what the app's help text tells users.
- **Alexa gives a new `userId` every time the skill is re-enabled.** A disable/enable is handled by
  the `SKILL_DISABLED` event, not by matching user ids.
- **"Connected" in the app** = the account has an un-revoked token row (`HasActiveTokenAsync`). It
  does not prove that Alexa currently holds that token. Since #89, the skill events
  `SKILL_ACCOUNT_LINKED`/`SKILL_DISABLED` plus first-use binding keep this honest (see §4). Rows
  created before that can still be stale.
- **"Connected", Alexa says "Added", but nothing arrives in the app: the voice list is not on this phone
  (issue #93).** The voice list belongs to the *account* (`DesignatedHouseholdId`), but only a *device*
  that is a member of that household can see it, and only its owner device can designate it. After a
  reinstall, a data clear or a new phone the account is still linked and still names the list, items are
  still written to that household (`Source = Voice`), and the phone has no list bound to it. Check:
  account META `DesignatedHouseholdId` -> household META `OwnerDeviceId` vs the phone's `deviceId` in
  `household.json`. The app now shows a blocking dialog (`VoiceListGapDialog`, started from `main.dart`)
  asking the user to choose a list on this phone; nothing is lost server-side, but the old list's items
  are not brought across (a claim endpoint was designed and left for a follow-up).
- The Alexa Lambda **logs nothing** when it refuses a request with "link your account", and the API
  has no per-request access log. A refusal leaves no trace in CloudWatch, so you have to reproduce
  it and read DynamoDB.

---

## 2. The troubleshooting order that worked

Do these in order. Steps 2.1–2.4 found the root cause in about 20 minutes; reading code first had
not.

### 2.1 Reproduce on the real device with the real build

The maintainer's phone is a Pixel 8 Pro (`adb devices`, serial `39171FDJG003MX`). The
`FoodManager_API35` emulator is usually connected too (`emulator-5554`), so **always pass `-s` or `-d`**.
Install the build under test from Play (closed testing), not a local build, so the build matches.

```bash
adb -s 39171FDJG003MX shell dumpsys package com.humpopgaming.foodmanager | grep -m2 -E "versionName|versionCode"
adb -s 39171FDJG003MX shell am start -a android.intent.action.VIEW -d "market://details?id=com.humpopgaming.foodmanager"   # then tap Update
```

Drive the phone with a small helper. Flutter exposes its semantics to `uiautomator`, so text-based
tapping works. In Git Bash, set `MSYS_NO_PATHCONV=1`, or `/sdcard/...` gets rewritten to a Windows path.
Set `PYTHONIOENCODING=utf-8` too, because the Alexa app's text contains curly quotes:

```bash
#!/bin/bash
# ph.sh: shot NAME | tap X Y | ui | tapt "label substring" | text "a%sb" | key CODE | back
export MSYS_NO_PATHCONV=1 PYTHONIOENCODING=utf-8
D=39171FDJG003MX; OUT="${OUT:-.}"
case "$1" in
 shot) adb -s $D exec-out screencap -p > "$OUT/$2.png";;
 tap)  adb -s $D shell input tap $2 $3;;
 text) adb -s $D shell input text "$2";;          # spaces as %s
 key)  adb -s $D shell input keyevent $2;;        # 66 = Enter, 67 = backspace
 back) adb -s $D shell input keyevent 4;;
 ui|tapt)
   adb -s $D shell uiautomator dump /sdcard/ui.xml >/dev/null
   adb -s $D exec-out cat /sdcard/ui.xml > "$OUT/ui.xml"
   python - "$1" "$2" "$OUT/ui.xml" "$D" <<'PY'
import re, sys, subprocess
mode, want, path, dev = sys.argv[1:5]
for m in re.finditer(r'<node [^>]*>', open(path, encoding='utf8').read()):
    n = m.group(0)
    t = ' '.join(filter(None, (re.search(r'%s="([^"]*)"' % a, n) or [None, ''])[1] for a in ('text', 'content-desc')))
    b = re.search(r'bounds="([^"]*)"', n).group(1)
    if mode == 'ui' and t.strip(): print(repr(t[:90]), b)
    if mode == 'tapt' and want.lower() in t.lower():
        x1, y1, x2, y2 = map(int, re.findall(r'\d+', b))
        subprocess.run(['adb', '-s', dev, 'shell', 'input', 'tap', str((x1+x2)//2), str((y1+y2)//2)])
        print('tapped', t[:60]); break
else:
    if mode == 'tapt': print('NOT FOUND')
PY
 ;;
esac
```

Tips: `tapt` taps the first match, so a hint paragraph containing "tap Try again" can be matched
before the button itself; tap by coordinates then. Screenshots are 1008×2244 on the Pixel.

### 2.2 Reproduce the voice side yourself, typed, in the Alexa app

Speech is not needed. In the Alexa app, tap **Ask Alexa**, type the request, and press Enter
(keyevent 66):

```bash
adb -s 39171FDJG003MX shell monkey -p com.amazon.dee.app -c android.intent.category.LAUNCHER 1
./ph.sh tapt "Ask Alexa"; ./ph.sh text "ask%sfood%smanager%sdev%sto%sadd%sbananas"; ./ph.sh key 66
./ph.sh ui     # read Alexa's reply
```

Always say **"food manager dev"** for a dev build. Without an invocation name, Alexa puts the item on
its own built-in Shopping list ("I've put squash on your Shopping list"), which proves nothing.
The conversation history on this screen also shows what the user saw before you arrived. In this
case it held "Sorry, I'm having trouble accessing your AppLinkConnectionsSkillService Skill".

What the skill's replies mean (`AlexaController.Post`):

| Reply | Meaning |
|---|---|
| "You'll need to link your Food Manager account in the Alexa app…" | no access token, or its row is unknown, revoked or expired |
| "You're linked, but you haven't chosen a voice list yet…" | the token resolves to an account with no `DesignatedHouseholdId`, which is often **the other account** (§1, point 3) |
| "Added X." but nothing in the app | wrong environment, or a different account/household than the app shows; pull to refresh first (sync is poll-based, 30 s) |

Navigating the Alexa app, new layout (2026-10): the home screen opens a "Favourites" panel. Tap the
chevron at the top left, then the ☰ menu (the page is titled "More") → **Skills & Games** → scroll
down → **Your Skills** → **Dev** tab → **Food Manager (dev)** → **SETTINGS** (shows "Account Linking:
Linked / Link Account") or **DISABLE SKILL / ENABLE TO USE**.

### 2.3 Read the real state in DynamoDB (dev: `ddb-foodmgr-core-dev-euw1`, eu-west-1)

This step found the root cause. Local AWS credentials (`food-manager-deploy` user) can read dev.

```bash
export MSYS_NO_PATHCONV=1
T=ddb-foodmgr-core-dev-euw1
# every Alexa token row: which account, when issued, revoked?, bound Alexa user
aws dynamodb scan --region eu-west-1 --table-name $T \
  --filter-expression "begins_with(SK, :s)" --expression-attribute-values '{":s":{"S":"ALEXATOKEN#"}}' \
  --query "Items[].[PK.S,CreatedAt.S,AccessTokenExpiresAt.S,RevokedAt.S,AlexaUserId.S]" --output text
# which Alexa user holds which link (since #89)
aws dynamodb scan --region eu-west-1 --table-name $T \
  --filter-expression "begins_with(PK, :p)" --expression-attribute-values '{":p":{"S":"ALEXAUSER#"}}' \
  --query "Items[].[UserAccountId.S,TokenId.S]" --output text
# everything for the accounts with this person's email (META, SIGNIN#, SESSIONTOKEN#, ALEXATOKEN#)
aws dynamodb scan --region eu-west-1 --table-name $T \
  --filter-expression "contains(Email, :e) OR begins_with(PK, :a)" \
  --expression-attribute-values '{":e":{"S":"humpop"},":a":{"S":"USER#<account-id>"}}' --output json
```

Read the rows as a timeline. In this case they showed:

- **Two accounts with the same email**: a Google one from 2026-09 (live token row dated 2026-09-22,
  never refreshed) and an Amazon one from 2026-10-14.
- The Amazon account's token was **revoked at 18:43:48**, the same second as a session token's
  `LastSeenAt`, while that session token was *not* revoked. So it was "Disconnect Alexa", not sign-out.
- After that came **five new session tokens in ten minutes** on the same device. The user was going
  round sign-in/sign-out because the help page told them to try a different sign-in method.
- The Google account still showed "Connected" because of the stale September row, even though
  Alexa had since been re-linked to the Amazon account.

`SESSIONTOKEN#` rows include `DeviceId`, so you can tell which phone did what.
`SIGNIN#<provider>#<subject>` items map sign-in methods to accounts.

### 2.4 Walk the app's own connect flow and photograph each screen

Settings → Connect to Alexa → Check connection → help page. Compare what each screen tells the
user with the real state from 2.3. Here the instructions said "enable the skill" (it was already
enabled), and the help page said "Alexa may be linked to a different sign-in" (it wasn't; it had
been disconnected). Wrong guidance was the user-visible bug.

### 2.5 Then try the user's way out on the device

Follow the advice you plan to ship, literally, on the phone, before writing it. That's how the
"Settings → Link Account" advice from #87 was found to be wrong (the button isn't there until
Alexa has been refused) and replaced with "Disable Skill → Enable to Use" in #89.

### 2.6 Logs, for what they are worth

```bash
export MSYS_NO_PATHCONV=1
S=$(( ($(date +%s) - 3600) * 1000 ))
# client error reports + server errors (only reported failures; "not linked" is not an error)
aws logs filter-log-events --region eu-west-1 --log-group-name /aws/lambda/lambda-foodmgr-api-dev-euw1 \
  --start-time $S --filter-pattern '"logged-event"' --query "events[].message" --output text
# was the skill Lambda invoked at all? (START lines; events and refusals log nothing else)
aws logs filter-log-events --region eu-west-1 --log-group-name /aws/lambda/lambda-foodmgr-alexa-dev-euw1 \
  --start-time $S --query "events[].message" --output text | tr '\t' '\n' | grep -E "^START|logged-event"
adb -s 39171FDJG003MX logcat -d | grep -i flutter
```

Log groups: `/aws/lambda/lambda-foodmgr-{api,alexa,smoke}-{dev,prod}-euw1`. In this bug the logs
only showed unrelated noise: membership 404s from the cross-environment list (PR #86), and a
OnePlus Firebase init failure. They confirmed the Lambda was called, but not why it refused.

---

## 3. What was tried, and what each step showed

In order, 2026-10-15, starting from build 123 (0.1.018):

1. **Signed the phone in with Google and opened Settings.** It showed "Connected", with "Asda" as
   the voice list, a list that isn't on the phone. *Lesson: "Connected" can be stale, and Google
   was the wrong account to check with (the user used Amazon).*
2. **Changed the voice list to "Aldi list".** That worked, so the PR #86 fix (re-create a household
   unknown to this environment) was fine. Not the bug.
3. **Read the CloudWatch client/server errors.** Only noise; no failure from the connect path on
   build 123. *Logs don't show this class of bug.*
4. **Typed "ask food manager dev to add bananas" in the Alexa app.** The skill replied "You'll
   need to link your Food Manager account…". Reproduced, but the cause was still ambiguous: no
   token, unknown token, or revoked token.
5. **Read `AlexaController` and `DynamoDbAlexaOAuthTokenRepository`.** That narrowed it to "token not
   found or revoked", but code alone couldn't say which.
6. **Scanned the token, sign-in and session rows in DynamoDB (§2.3).** Root cause: a revoke from
   Disconnect, two accounts with one email, and a stale live row on the Google account.
7. **Opened the skill in the Alexa app.** It offered **Link Account**, which led to the linking chooser,
   then Amazon, then "successfully linked". So re-linking itself works.
8. **Asked Alexa again.** "You're linked, but you haven't chosen a voice list yet": now linked to the
   *Amazon* account, which had no voice list (the earlier change in step 2 went to the Google account).
9. **Signed the app out of Google and in with Amazon, then chose Aldi list.** Alexa "Added bananas."
   and it appeared in the app. *With app and Alexa on the same account, the whole path worked.
   The bug was in how users get into and out of that state.*
10. **Replayed the user's sequence: Disconnect Alexa → Connect to Alexa → Check connection.** Help
    page: "Alexa may be linked to a different sign-in…". **This is the bug the user hit.**
11. **Shipped #87:** the poll returns `alexaPreviouslyLinked`, the app fails with `relinkInAlexa`, and
    the help names the user's method. On the device (build 125) the guidance appeared, **but the skill
    showed "Linked" and no Link Account button**, so the advice was unusable.
12. **Tried Disable Skill → Enable to Use.** It always went to our sign-in page. **Shipped #89** with
    that wording. Verified: Disconnect → Connect → help → disable/enable → Amazon → Try again →
    Connected → "add two pints of milk", "add eggs", "add bread", "add tomatoes" all landed.
13. **Fixed the stale "Connected" (#89).** Subscribed the skill to `SKILL_ACCOUNT_LINKED` and
    `SKILL_DISABLED`, and bound each link to its Alexa user. Verified on dev: disabling revoked the
    Amazon link within seconds, re-linking with Google bound the new token at once, and the
    Amazon-signed-in app showed "Connect to Alexa". This also showed that the Alexa `userId`
    changes on re-enable.

Side issues hit along the way, all fixed:

- Deploy to Dev failed with **"Artifact storage quota has been hit"** while keeping the `.aab`. This
  skipped the Play upload. The dev bundle copy is now non-fatal and kept for 7 days (#88).
  Deleting old artifacts doesn't help quickly, because GitHub recalculates storage every 6–12 hours.
- **Deploy Alexa Skill** with `skip_account_linking=true` didn't pass the API URL, so a dev run
  always failed on the privacy-policy link. Fixed in #90. Never point the dev skill at the prod API.
- Running `dotnet run --project src/FoodManager.Api` while `deploy/test-all.ps1` builds gives
  file-lock errors (`CS2012`). Start the local API only *after* the .NET tests have finished.

---

## 4. The fixes that are now in place (know these before changing anything)

| Piece | Where |
|---|---|
| `POST /link-status/poll` `not_linked` carries `alexaPreviouslyLinked` (account has a revoked row) | `LinkStatusController.NotLinkedAsync`, `IAlexaOAuthTokenRepository.WasEverLinkedAsync` |
| App fails such a check as `ConnectFailureReason.relinkInAlexa`; help page shows "Disable Skill, then Enable to Use, and sign in with <method>" | `alexa_connection_service.dart`, `alexa_diagnosis.dart` (`forReason`) |
| Help page shows **one diagnosis card per failure reason** (not linked, disconnected here, sign-in failed, no connection, our server) instead of a tip list; the old tips are folded under "Still stuck?" with a copyable diagnostics code `FM-<reason>-<version>-<build>-<yyMMddHHmm UTC>` (no personal data) | `alexa_diagnosis.dart` (all Alexa-app wording, `DiagnosticsCode`), `alexa_troubleshooting_page.dart` (spec 031) |
| While the help page is open after a failed check it **re-checks by itself** (every 5 s, at most 24 times, at once on app resume, never offline) and closes onto Connected when the link appears | `LinkRecheckSession` (`link_recheck_session.dart`), `AlexaConnectionService.recheckQuietly` |
| Connect instructions, the "Skill already enabled?" tip and the Disconnect dialog give the same step | `alexa_connect_flow.dart`, `alexa_troubleshooting_page.dart`, `settings_page.dart` |
| Skill subscribes to `SKILL_ACCOUNT_LINKED` / `SKILL_DISABLED` | `src/FoodManager.Alexa/skill-package/skill.json` `manifest.events` (needs a **Deploy Alexa Skill** run per env) |
| Events: link → bind token to Alexa user and revoke that user's other link; disable → revoke | `AlexaController.Post` (event cases), `BindAlexaUserAsync`, `RevokeForAlexaUserAsync` |
| Links made before the events, or missed events, are bound on first voice use | `AlexaController.ResolveLinkedUserAccountAsync` |
| DynamoDB: pointer item `ALEXAUSER#<sha256(userId)>` / `LINK` → `UserAccountId`, `TokenId`; token rows carry `AlexaUserId` | `DynamoDbAlexaOAuthTokenRepository` (no GSI, so no Terraform change) |

Known limits:

- Token rows created before #89 and never used again can still read as "Connected". Revoke them by
  hand on dev if they confuse a test, or let the user Disconnect.
- **The link-account prompt Alexa shows after a refusal is a dead end** (checked 2026-10-19, Alexa app
  2.2.720364.0). When Alexa still shows the skill as linked but our token is revoked, asking it to use
  the skill opens "Food Manager (dev) – Account Setup: …please link your account" by itself, but the
  page has no button or link, only Close. It cannot relink; Disable Skill, then Enable to Use is still
  the way back. The skill already sends this card (`AlexaController.BuildLinkAccountResponse`).
- After an account merge, the `ALEXAUSER#` pointer still names the source account's row, so a later
  `SKILL_DISABLED` won't find it. It's harmless but leaves a stale "Connected".
- Prod needs **Deploy Alexa Skill (prod)** at promotion time, or it gets no events
  (`RELEASE-CHECKLIST.md` §2e).

---

## 5. Things to consider before changing the Alexa path

- **Test the user's way out, not just the happy path.** Disconnect → reconnect, re-link under another
  sign-in method, disable/enable, and sign-out with Alexa linked. The happy path worked all along.
- **Copy is behaviour here.** The guidance text is the only way a user can recover state we can't
  change ourselves (Amazon's side). Check it on a real phone in the current Alexa app layout; menu
  names change (the 2026-10 layout moved "More" behind a ☰ button).
- **One person, several accounts.** Any check that says "linked" must be about the account the app
  is signed in to. Never "fix" this by matching accounts by email; that's a deliberate rule (spec 030).
  Linked sign-in methods and merge are the supported routes.
- **Environment mix-ups look like link bugs.** A dev build plus the prod skill ("food manager"), or a
  list shared against prod, fails the same way. Dev and prod must never be pointed at each other
  (CLAUDE.md).
- **Amazon only talks to us lazily.** It refreshes tokens only when the user speaks, and the access
  token lifetime is 1 h, so `AccessTokenExpiresAt` in the past is normal. Revocation, events and
  first use are the only signals we get.
- **Alexa has an 8-second deadline.** Anything added to the voice request path (like first-use
  binding) must be cheap, and should run once per link, not on every request.
- **Device verification is required** for this area (CLAUDE.md "Definition of done" #2). Run
  `integration_test/multi_provider_sign_in_and_identity_test.dart` (scenario 5 is the connect flow) on
  the emulator against the branch API run locally in Development. The suite also checks UI wording,
  so update it when the copy changes.

## Slow replies after a quiet spell (cold starts), issue #169

Read this before looking into any slow start of the Alexa skill (or the API).

**Cause (diagnosed 2026-12-30, 30 days of CloudWatch).** A cold Alexa Lambda took about 5 s on prod (0.6 s init + 4.5 s first request) against about 0.1 s warm, and 24 of 76 calls were cold. It had 256 MB (CPU scales with memory) and did all first-use loading and compiling inside the person's request. It was not short of memory (about 100 MB peak). The function times out at 7 s; Alexa gives up at 8 s.

**Done**
1. `AlexaWarmUp` runs a read-only pretend request during startup, where AWS gives extra CPU. A change to the request path that adds a first-use cost belongs there too.
2. `PublishReadyToRun` on `FoodManager.AlexaLambda`.
3. `memory_size` 256 → 1024 in `infra/lambda.tf`. Terraform is applied by hand, so **check the live value** before assuming it: `aws lambda get-function-configuration --function-name lambda-foodmgr-alexa-<env>-euw1 --query MemorySize`.

**Measured on dev, five forced cold starts, at 256 MB** (a request from an unlinked account, so one database read; a real add does more):

| | init | first request | total |
|---|---|---|---|
| Before | 0.65 s | 4.2 s | 4.8 s |
| With 1 and 2 | 1.0 s | 0.31 s | 1.3 s |

**Held back, in this order if it is still too slow**
- Provisioned concurrency (one ready copy): about $3/month at 256 MB, $12 at 1024 MB (estimate). It only runs init in advance, so it depends on the warm-up. The skill would have to call an alias of the function, not the function itself. It makes a warm-up ping pointless.
- A scheduled ping every 5 minutes: cheap, but hides the slowness.
- SnapStart was ruled out: it does not support the `provided.al2023` runtime (from memory, check current AWS docs).

**The API is a separate function** (`lambda-foodmgr-api-<env>-euw1`, 1024 MB): about 1.5 s init + 0.3 s on a cold start, not changed by this.

**How to measure.** `REPORT` lines in `/aws/lambda/lambda-foodmgr-alexa-<env>-euw1` carry `Init Duration` on cold starts; Logs Insights is far quicker than `filter-log-events`. On dev, changing the function's description forces the next invoke to be cold.
