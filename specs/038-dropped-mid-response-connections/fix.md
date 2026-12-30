# Bug: Dropped-mid-response connections (HttpException) show a generic error instead of offline in several flows

Issue #149, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

Found by Feature Factory #127 (review round 1, branch `034-shared-lists-lose-an-item-s-note-and`).

`dart:io` throws `HttpException` when a connection drops part-way through a response. #144's fix makes `ErrorReportingService.isExpectedConnectivityFailure` treat it as a connectivity failure (not reported), but the app's other local "is this offline?" classifiers still leave it out, so in these flows a dropped connection shows the generic failure message instead of the offline one (and, where the caller reports first, was already being treated as a real fault before #127):

- `lib/pages/shared_list_actions.dart:48` (member removal / leave list)
- `lib/services/account_deletion_service.dart:94` (`_isConnectivity`)
- `lib/services/alexa_connection_service.dart:18`, `:100`, `:335` (Alexa connect check / background refresh retry)
- `lib/services/auth_service.dart:450`
- `lib/pages/recipe_widgets.dart:13` (`isOfflineError`)

This predates #127: none of these classifiers were changed by it, and they excluded `HttpException` before it too.

Suggested direction: one shared `isConnectivityFailure(Object)` helper in `lib/services` (Socket/Timeout/Handshake/HttpException) used by all of these plus `ErrorReportingService`, with a unit test per call site's offline message. Note `auth_service` deliberately reports TLS failures (`AuthTlsException`), so `HandshakeException` handling there must stay as it is.

## Triage findings
<!-- bug-triage:findings -->
## Triage: a connection dropped mid-response (`HttpException`) is shown as a generic failure, not "offline", in several flows

**Confirmed:** code-read only

### Root cause
Each flow has its own private "is this a connectivity failure?" check, and none includes `dart:io`'s `HttpException` (thrown when the socket closes part-way through a response):
- `src/FoodManager.Flutter/lib/pages/shared_list_actions.dart:48` — `offline = MembershipOfflineException || SocketException || TimeoutException`; member removal / leave list shows the generic failure snackbar.
- `src/FoodManager.Flutter/lib/services/account_deletion_service.dart:93-97` — `_isConnectivity` (Socket/Timeout/Handshake/MembershipOffline); also calls `_onError` for it.
- `src/FoodManager.Flutter/lib/services/alexa_connection_service.dart:18`, `:100` (`friendlyAlexaError` falls through to a generic message), `:335` (background refresh does not take the quiet connectivity-retry path).
- `src/FoodManager.Flutter/lib/services/auth_service.dart:448-453` — `_isConnectivity`; a dropped response becomes `AuthFailure.failed` and is reported.
- `src/FoodManager.Flutter/lib/pages/recipe_widgets.dart:13` — `isOfflineError` (Socket/Timeout only).

Only `ErrorReportingService.isExpectedConnectivityFailure` (changed by #144, in the #127 batch) now includes it, so these call sites no longer *report* it centrally but still show the wrong message. Pre-existing: none of these classifiers changed in #127.

### Repro
1. Shared list → members → remove a member (or Settings → delete account / Check Alexa connection) on a connection that drops after the request is sent (e.g. toggle airplane mode while the response is in flight, or a proxy that closes mid-body).
2. Observed: the generic "couldn't …" failure message (and for account deletion/auth, a client-error report attempt).
3. Expected: the offline message with Retry, like a `SocketException`.

### Suggested fix direction
Add one shared `isConnectivityFailure(Object)` in `lib/services` (Socket, Timeout, Handshake, HttpException) and have these call sites (plus `ErrorReportingService`) use it, keeping each site's own extra types (`MembershipOfflineException`, `AuthOfflineException`, the `network_error` `PlatformException`). Unit test per call site that `HttpException` gives the offline outcome. `friendlyAlexaError` should map it to the "Can't reach the Food Manager server" text. Note `recipe_widgets.isOfflineError` omits `HandshakeException` too — decide whether to align it in the same change.

### Open questions for the maintainer
- Should `recipe_widgets.isOfflineError` also start treating `HandshakeException` as offline (it is the only classifier that does not)? Default if unanswered: yes, align it with the others.

---

# Bug: [auto] MembershipRequestException at membership.remove

Issue #152, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

<!-- error-signature: 348ffab909 -->
Found by the automated error-log scan (`/error-scan`), not reported by a person.

| | |
|---|---|
| Environment | dev |
| Origin | client (client-error) |
| Error | `MembershipRequestException` |
| Where | `membership.remove` |
| Message (normalised) | `MembershipRequestException(404)` |
| Seen | 1 time(s) in the last 24 h, first 2026-12-22 21:03 UTC, last 2026-12-22 21:03 UTC |
| App versions | 0.1.055+1630 |


<details><summary>Sample stack</summary>

```
#0      MembershipService._delete (package:food_manager/services/membership_service.dart:160)
<asynchronous suspension>
#1      MembershipService.removeMember (package:food_manager/services/membership_service.dart:108)
<asynchronous suspension>
#2      _attempt (package:food_manager/pages/shared_list_actions.dart:45)
<asynchronous suspension>
#3      ListsHomePageState._openCollaborators.<anonymous closure>.<anonymous closure>.<anonymous closure> (package:food_manager/pages/lists_home_page.dart:557)
<asynchronous suspension>
#4      FmCollaboratorsSheet._askRemove (package:food_manager/design/lists/collaborators_sheet.dart:119)
<asynchronous suspension>

```
</details>

Next: `/bug-triage` investigates this, then the maintainer approves with `factory:bug-approved`. Nothing is fixed automatically.

## Triage findings
<!-- bug-triage:findings -->
## Triage: removing a collaborator from a list whose household no longer exists on the server reports a 404 and tells the owner "Couldn't remove them"

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/services/membership_service.dart:163-176` — `_delete` throws `MembershipRequestException` for every non-2xx answer, and `removeMember` (`:112-122`) lets it escape. `pages/shared_list_actions.dart:47-50` (`_attempt`) then reports it as `membership.remove` and shows "Couldn't remove them. Please try again."

The server's `DELETE /households/{id}/members/{memberId}` (`src/FoodManager.Api/Controllers/HouseholdsController.cs:291-325`) answers **404 only when the household itself does not exist** (`:297-301`). The device check comes first and fails with 400/401, never 404, and an unknown member id already returns 204 (idempotent). So a 404 here means the household is gone. Retrying can never succeed, and the member the owner wants removed is already gone.

This is the same stale-household situation as #130 (`membership.get_members` 404), on the remove path. PR #150 (the fix for #130) only changes `getMembers`. It does not touch `removeMember`/`leave`, so this report will keep coming after #150 merges. The collaborators sheet is opened from cached members (#130's cache), which is how the owner can try to remove someone from a dead household.

### Repro
1. Own a shared list on dev, with at least one other member. Open the collaborators sheet once so the members are cached.
2. Have the household removed server-side (e.g. `DELETE /households/{id}`, or data reset on dev) while the app still holds the list as shared.
3. Lists Home → the list's collaborators → remove a member.
4. Observed: snackbar "Couldn't remove them. Please try again.", and a `MembershipRequestException(404)` client-error report. Expected: no error report. The member is treated as removed (or the user gets a message that the list is no longer shared), not asked to retry something that can never work.

### Suggested fix direction
In `MembershipService.removeMember`, treat a 404 as "already gone": return normally (matching the endpoint's own idempotent contract for an unknown member) and drop that household's cached members, as #150 does for `getMembers`. `leave()` goes through `removeMember` with `me`, so it gets the same behaviour. A 404 on leave also means "nothing left to leave". Add a service test for the 404 path in `test/services/membership_service_test.dart`. Best done on top of #150 (or in the same batch) so both 404 paths share one helper.

### Open questions for the maintainer
- Same product question #130's triage left open: when the server says the household is gone, should the app also **detach the list** (make it local-only again) instead of only silencing the error? This fix only stops the false error and the pointless retry message. It does not decide that.
- Seen once on dev (app 0.1.055+1630), likely from test data being reset. It is not on prod.

---

# Bug: My Lists header overflows by 14px at 200% text size

Issue #154, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

**What happens:** with the phone's text size at 200%, the header at the top of My Lists is too short for its two lines ("FOOD MANAGER" / "My Lists"). The content overflows by 14 px (`A RenderFlex overflowed by 14 pixels on the bottom`), so part of the title is cut off.

**Cause:** `_header` in `src/FoodManager.Flutter/lib/pages/lists_home_page.dart` is a `Container` with a fixed `height: 64`. The text grows with the phone's text size, the box does not. It has been like this since the September redesign (d6381a4).

**Rule:** WCAG 2.1 AA 1.4.4, resize text.

**Suggested fix:** make 64 the minimum height (`BoxConstraints(minHeight: 64)` plus a little vertical padding) so normal size looks the same, with a widget test at `TextScaler.linear(2.0)` that expects no overflow. Check other fixed-height headers for the same pattern.

**Side effect:** every device-suite test that shows My Lists is reported as failed in a 200% text evidence run, which hides real failures there.

Found by Feature Factory #143.

## Triage findings
<!-- bug-triage:findings -->
## Triage: the My Lists header is a fixed 64 px tall, so its two-line title overflows at 200% text size

**Confirmed:** code-read only. The issue already quotes the overflow from a 200% text evidence run, and the app does not limit text scaling anywhere (no `textScaler` in `lib/`), so the emulator was not needed.

### Root cause
`src/FoodManager.Flutter/lib/pages/lists_home_page.dart:600-602`: `_header` is a `Container(height: 64, ...)` holding a `Column` with "FOOD MANAGER" (10 sp) and "My Lists" (17 sp). Both lines grow with the phone's text size; the box does not, so at 2.0x the `Column` needs about 78 px and overflows by 14 px.

The same fixed `height: 64` header pattern is in two more places:
- `lib/pages/coming_soon_page.dart:87` (same "FOOD MANAGER" / title stack; used by the Recipes and Meal planner tabs), same overflow expected.
- `lib/pages/about_page.dart:217` (one 17 sp line plus a 48 px back button, so it probably fits at 2.0x, but it is the same pattern).

`lib/pages/settings_page.dart:440-445` already fixed this exact problem for bug #16 with `constraints: const BoxConstraints(minHeight: 64)`; that fix was never carried over to the other headers.

### Repro
1. On the emulator, set Settings > Display > Font size to the largest (or run a widget test with `MediaQuery(textScaler: TextScaler.linear(2.0))`).
2. Open the app on the List tab (My Lists).
3. Observed: "A RenderFlex overflowed by 14 pixels on the bottom", title cut off. Expected: the header grows to fit; at normal size it stays 64 px.

### Suggested fix direction
Use Settings' fix in `lists_home_page.dart` and `coming_soon_page.dart` (and `about_page.dart` for consistency): replace `height: 64` with `constraints: const BoxConstraints(minHeight: 64)` plus a small vertical padding so the grown text does not touch the edges. Add a widget test per header at `TextScaler.linear(2.0)` that asserts no overflow exception, and one at 1.0 that asserts the header is still 64 px high.

### Open questions for the maintainer
None. This is a clear-cut fix.

---

# Bug: [auto] PlatformException at appUpdate.check

Issue #165, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

<!-- error-signature: 5dcfe4d4ae -->
Found by the automated error-log scan (`/error-scan`), not reported by a person.

| | |
|---|---|
| Environment | dev |
| Origin | client (client-error) |
| Error | `PlatformException` |
| Where | `appUpdate.check` |
| Message (normalised) | `PlatformException(TASK_FAILURE, Failed to bind to the service., null, null)` |
| Seen | 1 time(s) in the last 24 h, first 2026-12-28 09:16 UTC, last 2026-12-28 09:16 UTC |
| App versions | 0.1.059+1680 |


<details><summary>Sample stack</summary>

```
#0      StandardMethodCodec.decodeEnvelope (package:flutter/src/services/message_codecs.dart:653)
#1      MethodChannel._invokeMethod (package:flutter/src/services/platform_channel.dart:366)
<asynchronous suspension>
#2      InAppUpdate.checkForUpdate (package:in_app_update/in_app_update.dart:62)
<asynchronous suspension>
#3      Future.timeout.<anonymous closure> (dart:async/future_impl.dart:1061)
<asynchronous suspension>
#4      PlayAppUpdatePlatform.check (package:food_manager/services/app_update_service.dart:89)
<asynchronous suspension>
#5      AppUpdateService._check (package:food_manager/services/app_update_service.dart:156)
<asynchronous suspension>
#6      AppUpdateService.checkForUpdate.<anonymous closure> (package:food_manager/services/app_update_service.dart:150)
<asynchronous suspension>

```
</details>

Next: `/bug-triage` investigates this, then the maintainer approves with `factory:bug-approved`. Nothing is fixed automatically.

## Triage findings
<!-- bug-triage:findings -->
## Triage: Play in-app update check reports ""Failed to bind to the service""

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/services/app_update_service.dart:76-83`: `_unavailableCodes` only matches Play's numbered codes `(-3|-6|-9|-10)`. A bind failure (`TASK_FAILURE, Failed to bind to the service.`) has no code, so it is rethrown and `_reportUnexpected` (line 206) reports it, although it only means the Play Store service was not available. The user sees nothing.

### Repro
1. Release build on a phone where the Play Store cannot be bound (updating, disabled or killed).
2. Open the app. Expected: silent. Observed: a client-error report at `appUpdate.check`.

### Suggested fix direction
Treat the bind-failure message as `AppUpdateUnavailableException`, with a unit test.

### Open questions for the maintainer
None. Low priority.

---

# Bug: [auto] DuplicateItemException at package:food_manager/services/shopping_list_repository.dart

Issue #167, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

<!-- error-signature: 6234d0ca88 -->
Found by the automated error-log scan (`/error-scan`), not reported by a person.

| | |
|---|---|
| Environment | prod |
| Origin | client (client-error) |
| Error | `DuplicateItemException` |
| Where | `package:food_manager/services/shopping_list_repository.dart` |
| Message (normalised) | `An item named "â€¦" is already on the list.` |
| Seen | 1 time(s) in the last 24 h, first 2026-12-28 14:40 UTC, last 2026-12-28 14:40 UTC |
| App versions | 0.1.053+1611 |


<details><summary>Sample stack</summary>

```
#0      ShoppingListRepository.add.<anonymous closure> (package:food_manager/services/shopping_list_repository.dart:51)
#1      ListRepository.updateItems.<anonymous closure> (package:food_manager/services/list_repository.dart:321)
#2      JsonStore._readMutateWrite (package:food_manager/services/json_store.dart:73)
<asynchronous suspension>
#3      _ShoppingListPageState._undoDelete (package:food_manager/pages/shopping_list_page.dart:807)
<asynchronous suspension>

```
</details>

Next: `/bug-triage` investigates this, then the maintainer approves with `factory:bug-approved`. Nothing is fixed automatically.

## Triage findings
<!-- bug-triage:findings -->
## Triage: Undo after delete throws if the same name is already back on the list

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/pages/shopping_list_page.dart:1003` (`_undoDelete`) calls `_shoppingListRepository.add(item)` with no `catch`. `add` throws `DuplicateItemException` (`shopping_list_repository.dart:54`) when an Item with that name is already on the list. The exception goes unhandled, so Undo silently does nothing. The add path at line 781 does catch it.

### Repro
1. Delete an Item.
2. Before the Undo bar goes, add an Item with the same name (or have it arrive on a shared list).
3. Tap Undo. Observed: nothing happens and an error is reported. Expected: a ""already on your list"" message.

### Suggested fix direction
Catch `DuplicateItemException` in `_undoDelete` and show the same toast as the add path, with a widget test.

### Open questions for the maintainer
None, this is a clear-cut fix.
