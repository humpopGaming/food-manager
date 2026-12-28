# Bug: Shared lists lose an Item's note and Strike-through after syncing

Issue #127, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

On a shared or voice list, an Item's note and Strike-through disappear after the app syncs.

**Expected:** both survive a sync and show on every phone on the list.

**Actual:** the next refresh of the list clears them on the phone, including the phone that set them.

Found by code-read while fixing #123.

## Triage findings
<!-- bug-triage:findings -->
## Triage: the server's item list leaves out Note, IsStruck and CheckedAt, so sync clears them

**Confirmed:** code-read only. Not reproduced on a device.

### Root cause
`src/FoodManager.Shared/Dtos/ShoppingItemDto.cs` has no `Note`, `IsStruck` or `CheckedAt`, and `HouseholdItemsController.ToDtoAsync`/`ToDtosAsync` don't send them. The server does store all three (`DynamoDbShoppingListRepository` `ToItem`/`FromItem`) and accepts them on update. `HouseholdSyncService.reconcile` replaces the local Items with the response, and `ShoppingItem.fromJson` defaults them to null / false / null.

### Repro
1. Share a list (or make it the voice list).
2. Add a note to an Item, or Strike-through it.
3. Pull to refresh. Observed: the note or Strike-through is gone. Expected: kept.

### Suggested fix direction
Add the three fields to `ShoppingItemDto` and every place that builds it (also the household join response). Test first: a controller test that they round-trip through `GET /households/{id}/items`, and a step in `household_sync_test.dart`. Check that `AddItem` stores them too.

Once an app write has sent a cleared value back, the server's copy is overwritten, so already-lost notes can't be recovered reliably.

### Open questions for the maintainer
None.

---

# Bug: [auto] MembershipRequestException at membership.get_members

Issue #130, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

<!-- error-signature: 4da419318f -->
Found by the automated error-log scan (`/error-scan`), not reported by a person.

| | |
|---|---|
| Environment | prod |
| Origin | client (client-error) |
| Error | `MembershipRequestException` |
| Where | `membership.get_members` |
| Message (normalised) | `MembershipRequestException(404)` |
| Seen | 2 time(s) in the last 24 h, first 2026-12-08 22:01 UTC, last 2026-12-08 22:05 UTC |
| App versions | 0.1.047+1541 |


<details><summary>Sample stack</summary>

```
#0      MembershipService._get (package:food_manager/services/membership_service.dart:141)
<asynchronous suspension>
#1      MembershipService.getMembers (package:food_manager/services/membership_service.dart:87)
<asynchronous suspension>
#2      ListsHomePageState._refreshMemberCounts (package:food_manager/pages/lists_home_page.dart:153)
<asynchronous suspension>

```
</details>

Next: `/bug-triage` investigates this, then the maintainer approves with `factory:bug-approved`. Nothing is fixed automatically.

## Triage findings
<!-- bug-triage:findings -->
## Triage: Lists Home reports a 404 every time it loads for a list whose household no longer exists on the server

**Confirmed:** code-read only

### Root cause
`src/FoodManager.Flutter/lib/services/membership_service.dart:94-96`: `getMembers` reports every non-2xx answer through `_onError(..., 'membership.get_members')` and then falls back to the cache. The server's `GET /households/{id}/members` (`HouseholdsController.cs:214-221`) answers **404 "Household not found"** only when no household with that id exists. A 403 means the household exists but this device is not a member.

So a list on this device still holds a `householdId` the prod server doesn't have. The app already knows this can happen: `household_repository.dart:200-206` handles the same 404 in the Alexa designation path, giving these reasons: *local data carried over from another environment, or the household was deleted*. For example, the owner deleted the shared list from another device (`DELETE /households/{id}`, `HouseholdsController.cs:186-208`, removes the household and all its memberships). `getMembers` has no such handling. `ListsHomePageState._refreshMemberCounts` (`lists_home_page.dart:149-157`) calls it on every Lists Home load, so the same device reports this error each time the home page opens, and will keep doing so. That fits the 2 events 4 minutes apart on 0.1.047+1541.

User impact is low. The page never blocks, and the member count comes from the cache, or 0 if nothing is cached. But it is a known, expected state being reported as an error, and the list keeps pointing at a household that will never answer.

### Repro
1. On device A, share a list (it gets a `householdId`), open Lists Home once so the member count is cached.
2. Remove that household on the server, e.g. by deleting the shared list as owner from another install, or point the install at an environment that doesn't have it.
3. Reopen Lists Home on device A. `GET /households/{id}/members` returns 404, and `membership.get_members` reports `MembershipRequestException(404)` on every load. Expected: no error report for a household that is known to be gone.

### Suggested fix direction
In `MembershipService.getMembers`, treat a 404 as an answer rather than an error. Don't report it. Return an empty list and clear that household's cache entry, so a stale collaborators badge doesn't linger. Keep reporting other non-2xx statuses. Add a unit test with a fake 404 response.

Needs a product decision before going further: should the app also **detach** such a list locally, so it becomes local-only again? That would mirror `account_deletion_service.dart`'s `detachList`, and stop sync/members calls against a dead household. Or should it leave the list as-is and only stop the noise?

### Open questions for the maintainer
- Detach the list locally on 404, or only stop reporting? The minimal fix is to only stop reporting.
- Does `GET /households/{id}/items` (the 30 s sync poll) have the same 404-reported-every-time pattern for these lists? It's worth checking in the same fix. It isn't in this scan, but the scan only covers 24 h.

---

# Bug: [auto] HttpException at membership.get_members

Issue #144, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

<!-- error-signature: af69377c06 -->
Found by the automated error-log scan (`/error-scan`), not reported by a person.

| | |
|---|---|
| Environment | prod |
| Origin | client (client-error) |
| Error | `HttpException` |
| Where | `membership.get_members` |
| Message (normalised) | `HttpException: Software caused connection abort, uri = https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com/households/[opaque]/members?[query]` |
| Seen | 1 time(s) in the last 24 h, first 2026-12-19 09:17 UTC, last 2026-12-19 09:17 UTC |
| App versions | 0.1.053+1611 |


<details><summary>Sample stack</summary>

```

```
</details>

Next: `/bug-triage` investigates this, then the maintainer approves with `factory:bug-approved`. Nothing is fixed automatically.

## Triage findings
<!-- bug-triage:findings -->
## Triage: a dropped connection while loading list members is reported as an app error

**Confirmed:** code-read only (emulator not needed: the error path and the reporting filter are both fully visible in source)

### Root cause
`src/FoodManager.Flutter/lib/services/error_reporting_service.dart:88-89`: `isExpectedConnectivityFailure` treats only `SocketException`, `TimeoutException` and `HandshakeException` as connectivity failures. When the connection drops after the request is sent (Android: "Software caused connection abort", typically while reading the body at `membership_service.dart:139`, `utf8.decoder.bind(response)`), `dart:io` throws an **`HttpException`**, not a `SocketException`. `MembershipService.getMembers` (`lib/services/membership_service.dart:94-96`) catches everything and calls `_onError(..., 'membership.get_members')`, so the filter at `error_reporting_service.dart:81` lets it through and it lands in the logs as a client error.

User impact: none visible. `getMembers` already falls back to the cached member list. This is reporting noise, which goes against the project rule that connectivity failures are not reported. Other code already treats `HttpException` as "offline": `auth_api.dart:187` and `:260` map it to `AuthOfflineException`, and `http_my_recipes_repository.dart:132` skips reporting it. The central filter is the one place that was missed.

### Repro
1. Open a shared list's members view (prod app 0.1.053+1611) on a flaky mobile connection.
2. The connection drops mid-response, so `dart:io` throws `HttpException: Software caused connection abort`.
3. Observed: one `client-error` report `membership.get_members`. Expected: no report, because it is a connectivity failure, and the cached members are shown (which already happens).

### Suggested fix direction
Add `HttpException` (from `dart:io`) to `ErrorReportingService.isExpectedConnectivityFailure`. `dart:io` uses `HttpException` for transport-level failures (connection closed or aborted while receiving), not for HTTP status codes, which the app's own `*RequestException` types carry. A single change there covers every `report()` call site, not just membership. Add a case to `test/services/error_reporting_call_sites_test.dart:45-48` first (test-first). The duplicated per-service helpers (`alexa_connection_service.dart:17`, `account_deletion_service.dart:93`, `auth_service.dart:448`) could be aligned in the same change, but that is optional.

### Open questions for the maintainer
None. This is a clear-cut fix.
