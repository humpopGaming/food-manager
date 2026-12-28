# Pipeline — #143 Categorisation quality data: richer analytics, opt-in item-name sharing and a maintainer report

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | pr |
| **State** | WAITING for you to merge |
| **Why** | — |
| **Next** | Review and merge PR #155, then run `/feature-factory 143` |
| **Device-test lock** | not held |
| **Links** | [issue #143](https://github.com/humpopGaming/food-manager/issues/143) · [PR #155](https://github.com/humpopGaming/food-manager/pull/155) · [research](market-research.md) · [spec](spec.md) · [plan](plan.md) · [tasks](tasks.md) |

## Gate decisions

| Gate | Decision | By | Notes | Link |
|---|---|---|---|---|
| 1 | /go | @humpopGaming |  | [comment](https://github.com/humpopGaming/food-manager/issues/143#issuecomment-7926777495) |
| 2 | /go | @humpopGaming | Accepting all eight proposed defaults in the Gate 2 summary. | [comment](https://github.com/humpopGaming/food-manager/issues/143#issuecomment-7968143509) |

## Fix loop

| Finding | Source | Triage | Rounds |
|---|---|---|---|
| Delete loses its record: `_deleteItem` calls `itemDiscarded` unawaited and then `delete`, but `itemDiscarded` awaits `_shareUnfiled` (and, for an Uncategorised Item, the settings read) before `updateSuggestion`, so the Item is already gone and neither `unfiled` (FR-011 case 3) nor the in-window `accepted` is recorded, which most likely explains S4 seeing 3 of 4 outcomes (app bug, assuming 'vvkq' was categorised); the unit tests miss it because they await `itemDiscarded` before `repo.delete`. | code-quality | fix-now | 1 |
| Test bug behind S5-S8: `_toggleSharing` scrolls `find.byType(Scrollable).last`, which on Settings is most likely the invite-code TextField's scrollable (settings_page.dart:691) rather than the page ListView, so `settings-about-card` is never found and `scrollUntilVisible` throws 'No element' (use `.first`, as the settings widget tests do; not run to confirm). | code-quality | fix-now | 1 |
| When the embedder is unavailable, `_ensureCategoryEmbeddings` returns before the seed dictionary loads, so `suggestWithDetails` sends modelSha/seedSha 'unknown', which the server's 12-hex check rejects with 400 and the sender drops, so the spec's model-failure edge case (`not_sure`, source `none`) never reaches the report. | code-quality | fix-now | 1 |
| Deleting a Shopping List within the observation window leaves its timers running, and `_resolve` then has `updateItems` throw `StateError('List ... not found')`, which `_guarded` sends to error reporting for each pending Item (the same happens if the list goes through a remote delete). | code-quality | fix-now | 1 |
| The auto-delete sweep of purchased Items (`_sweepAutoDelete`) removes Items without calling `itemDiscarded`, so a never-filed not-sure Item is not shared as `unfiled`, and with a sweep delay shorter than 2 minutes a pending Item's `accepted` is lost. | code-quality | fix-now | 1 |
| The new share-names methods were inserted between `getAnalyticsDisclosureSeen` and its doc comment, so that comment now documents `getShareCategorisationNames` and the original method has none. | code-quality | fix-now | 1 |
| Production no longer passes `categoriseVoiceItem` to HouseholdSyncService (only the fallback path and tests use it), and the `suggestCategoryWithConfidence` doc still says CategorisationTelemetryService needs it for the confidence bucket, although it now uses `suggestWithDetails`. | code-quality | fix-now | 1 |
| `margin` is 0 when only one Category voted (seen on the emulator: 'bread' → bakery, similarity 0.8, margin 0), the same value as a dead heat, so the report cannot tell a unanimous vote from a toss-up; with no runner-up the formula (winner - 0) / winner gives 1, which is what should be recorded, and research.md/data-model.md/tests should say so. | code-quality | fix-now | 1 |
| The evidence has no screenshot or accessibility dump of the About page (all 12 pairs show the shopping list), so the new toggle's contrast, 200% text wrapping, TalkBack label and focus order were checked from code only. | ux | fix-now | 1 |
| The new consent text is 13px `colors.outline` (#707A6E) on the white card, about 4.47:1 in light mode and just under the 4.5:1 minimum, using the same style as the neighbouring analytics subtitle. | ux | fix-now | 1 |
| The copy says names may include "anything you type" but does not say that items added before opting in are sent if later moved, struck through or deleted, or that voice-added (Alexa) names, possibly spoken by another household member, are sent too. | ux | fix-now | 1 |
| The toggle copy does not say what the names are used for beyond the title, although spec FR-010 requires it (for example, "We use them to fix how items are sorted"). | ux | fix-now | 1 |
| If purging the queue throws while turning sharing off, the preference is already saved as off but the page flips the switch back to on and says the setting could not be changed, so the toggle shows the wrong state. | ux | fix-now | 1 |
| The privacy policy linked from the same card does not yet mention sharing Item names or the 90-day retention; RELEASE-CHECKLIST.md section 2l tracks this as due before an app build with the toggle ships, and a merge to main sends such a build to internal testing. | ux | fix-now | 1 |
| Still: hidden characters get through, because filtering by Cc/Cf/Zl/Zp plus the tag block misses invisible characters in other Unicode categories (variation selectors U+FE00-FE0F and U+E0100-E01EF, U+034F, U+180B-180D, Hangul fillers U+115F/U+1160/U+3164/U+FFA0, unassigned U+2065), so an unauthenticated sender can still store a name that carries hidden text (the 240 supplementary selectors can encode arbitrary bytes) or looks blank or identical to another name in the maintainer's console, JSON and CSV report. The gap is the same in the app's SharedNameCleaner, whose regex was run against these code points, and it makes the 'so none is missed' comments wrong. A fix should still allow U+FE0F (and U+FE0E) directly after a visible non-ASCII character or in a keycap, since emoji need it. | security | fix-now | 1, 2 |
| On a shared list the name sent is the Item's current name, and synced copies keep the local suggestion, so text another household member typed (a rename) or spoke (a voice Item) is sent once this user has opted in, although that other person never did. | security | fix-now | 1 |
| The new telemetry catch-all reports raw exceptions from reading lists.json, and a Dart FormatException from jsonDecode includes an excerpt of the source text that sanitize() does not remove, so with a corrupted list file Item names can reach an error report and CloudWatch even with name sharing off (needs a corrupt file; writes are atomic, so unlikely). | security | fix-now | 1 |
| A shared name is stored with a sub-second receivedAt plus the same similarity, source, Category keys, fingerprints and app version that are sent at about the same moment in the GA4 late_correction/categorisation_outcome event, so someone with access to both could link a name to a GA4 app-instance id; storing only the day (all the report uses) would weaken the link. | security | fix-now | 1 |
| The API Lambda role is granted DeleteItem, TransactWriteItems and Query on the quality table, though the deployed code only needs GetItem, PutItem and UpdateItem (Query and Delete are used only by Development-only endpoints), so a compromised API could read or erase every shared name, and the repository comment saying the deployed role may not delete is wrong. | security | fix-now | 1 |
| The GitHub deploy role is newly given read, write and delete on the quality table holding users' Item names and the daily salts, and nothing in this change's deploy or report code needs it. | security | fix-now | 1 |
| The 10/s throttle is bound to the exact API Gateway route key, but ASP.NET routing also accepts a different case or a trailing slash, so POST /categorisation/shared-names/ goes through the $default route and skips that throttle, leaving only the 200-a-day per-sender cap (the existing /events route has the same pattern and no per-sender cap). | security | fix-now | 1 |
| categorisation_quality_data_richer_test.dart fails: S4 "Server never had the expected records" (3 of 4 outcomes; the deleted Item's record is missing); S5, S6, S7 and S8 "Bad state: No element" in scrollUntilVisible from _toggleSharing (test line 166) | tests | fix-now | 1 |
| Deleting a list from the Shopping List page records `_allItems`, but undo restores `widget.list.items`, older separate objects that never get the resolved/unfiled state, so after an undo an Item can record `accepted` or share its `unfiled` name a second time (the stale undo snapshot predates this change; recording on list Delete is new in round 1). | code-quality | fix-now | 2 |
| Deleting a list and auto-delete now record outcomes and send `unfiled` names (the privacy policy says so), but spec FR-011 and acceptance scenario US2-4 mention only Strike-through or Delete of an Item, and the data-model.md state transitions likewise omit list deletion and auto-delete. | code-quality | fix-now | 2 |
| The toggle copy was rewritten, but spec.md Gate 2 decision 2 still quotes the old wording as the decided copy (and tasks.md T025 points to it), so the maintainer's approval at PR review has no matching spec text. | code-quality | fix-now | 2 |
| tasks.md T005 still says `suggestCategoryWithConfidence` keeps its signature, although round 1 removed that method. | code-quality | fix-now | 2 |
| The new `_suggestion` helper was inserted between the doc comment about the server storing voice Items Uncategorised and `main()`, so that comment now documents the helper. | code-quality | fix-now | 2 |
| The new usage-data bullet says the data includes "how long it took", which reads as how long sorting took, but the value sent is `secondsSinceAdd`, the time between adding the item and the recorded outcome (such as a later move), so it should say that. | ux | fix-now | 2 |
| The new third bullet ("How well items are sorted") leaves the following paragraph saying "Neither includes ... neither is used for advertising. You can turn both off", so it is unclear which of the three kinds of data those promises and the off switch cover. | ux | fix-now | 2 |
| The rewritten toggle subtitle dropped the advice "leave this off if your list has personal details", which is part of the copy recorded in spec.md as decided at Gate 2 (Open questions, item 2); the privacy policy still gives that advice, and spec.md still shows the old wording. | ux | fix-now | 2 |
| At 200% text (evidence run only; the suite passes at normal size) S5 never delivers the `unfiled` name for "Grandma's pills": the not_sure record arrives but the Strike-through does not record anything within 30 s, so either the test's `_strike` tap misses the Item once rows are taller (no ensureVisible, unlike `_openEditSheet`) or the app loses the record; find out which (log: scratchpad logcat-r2.txt line 59262). | code-quality | fix-now | 2 |
| The My Lists header is a fixed 64px high Container, so its two-line title overflows by 14px at 200% text; this fails every test in the 2.0 evidence run. | ux | out-of-scope | 2 |
| The s5-about-sharing-on evidence screenshot is taken while the switch is still animating, so it does not show the toggle clearly on; wait for the animation before the screenshot. | ux | fix-now | 2 |
| integration_test/household_sync_test.dart fails: after Join, the shared list never appears on My Lists (timed out at line 207), on 3 of 3 runs at 2ae4f74. | tests | fix-now | 3 |
| The hidden-characters finding is closed, but the server still accepts ordinary spaces at the start or end of a shared name, which the app trims, so a caller who skips the app can make "Milk" and "Milk " separate, identical-looking rows in the report. | security | fix-now | 3 |

## Timeline

### 2026-12-19 12:54 UTC — research · started

Feature Factory started on issue #143: Categorisation quality data: richer analytics, opt-in item-name sharing and a maintainer report

### 2026-12-20 08:10 UTC — research · step

Brief written: BUILD, 4 pages fetched

### 2026-12-20 08:10 UTC — research · done

research complete

### 2026-12-21 21:15 UTC — research · gate

/go by @humpopGaming

### 2026-12-21 21:16 UTC — spec · qa

Q: Scope for this feature vs later? A: Both phases now (richer anonymous GA4 analytics, opt-in item-name sharing to our own API) plus the maintainer report script and guide. Later: actual categorisation fixes, a strike-through-based signal for overstated 'accepted'. (Maintainer, in chat 2026-12-19.)

### 2026-12-21 21:24 UTC — spec · qa

Q: How does the server count distinct senders of a shared item name (no user id)? A: Server derives a scrambled, daily-rotating hash of the sender's IP (HMAC with a daily salt), used only to tell senders apart; the raw IP is never stored. An item name appears in the maintainer report only once 5 distinct senders have sent it. Accepted trade-off: people on one home Wi-Fi count as one sender.

### 2026-12-21 21:27 UTC — spec · qa

Q: Retention for shared item-name records on our server? A: 90 days, enforced automatically (DynamoDB TTL). Phase 1 GA4 data keeps the Firebase project's existing retention.

### 2026-12-21 21:52 UTC — spec · qa

Q: Which events send a shared item name (opt-in only)? A: (1) a wrong suggestion the user moved to another category (from + to); (2) a not-sure Item left Uncategorised that the user later filed (to category); and (3) an Item left Uncategorised and never filed, sent when it is struck through or deleted while still Uncategorised (no 'to' category, outcome unfiled).

### 2026-12-21 21:56 UTC — spec · qa

Q: How are item names cleaned before sending? A: Cleaned for safety only, never for privacy: keep the text the user typed (case, digits, words all kept) so the maintainer sees exactly what caused the issue. Safety cleaning: strip control and invisible characters, trim, cap length at the app's Item name limit, reject non-text; the server validates the same and never interprets the text; the report escapes it on output so it cannot inject script or spreadsheet formulas. Consequence: raw names may contain personal details, so the opt-in copy, privacy policy and Play Data Safety must say so (RELEASE-CHECKLIST item).

### 2026-12-21 22:44 UTC — spec · qa

Q: Should the report show item names sent by fewer than 5 distinct senders? A: Yes - show every name, sorted by distinct-sender count; 5+ senders is a 'seen widely' marker, not a filter. (Supersedes the filtering part of Q1; the daily hashed-IP sender counting stays.)

### 2026-12-21 23:03 UTC — spec · qa

Q: Where does the report read phase 1 (outcome) data from? A: Our own server. The app sends the phase 1 categorisation events to the existing POST /events endpoint as well as GA4, via the existing offline-safe outbox, only when analytics consent is on. The report script reads only our server's data (phase 1 + phase 2); no BigQuery export and no GA4 custom-dimension setup needed for the report.

### 2026-12-21 23:04 UTC — spec · qa

Q: Offline/slow network and backward compatibility? A: All new events and shared names go through the existing outbox, sent in the background when online; no user-facing message; a server rejection drops the record (no endless retry); turning sharing off purges queued shared-name records. Server changes are additive only (new shared-names endpoint, new record type on /events); currently installed app versions keep working unchanged and simply don't send the new data; API deploys before the app.

### 2026-12-21 23:06 UTC — spec · qa

Q: What must the feature's device suite prove? A: One test each: (1) analytics on: adding an Item records a phase 1 event with source/score/versions that reaches the server; (2) Item left Uncategorised records not_sure; (3) recategorising records a correction, including after app restart (late_correction); (4) sharing off (default): no item name reaches the server; (5) sharing on: each of the three cases sends the exact typed name; (6) offline: records queue and arrive when back online; (7) turning sharing off purges queued names; (8) the report script against the local server shows outcomes and names with sender counts.

### 2026-12-21 23:15 UTC — spec · done

spec complete

### 2026-12-22 21:21 UTC — spec · gate

/go by @humpopGaming: Accepting all eight proposed defaults in the Gate 2 summary.

### 2026-12-22 22:36 UTC — code · step

33 of 34 tasks done (T034 device run is the verify stage), feature suite src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart

### 2026-12-22 22:36 UTC — code · done

code complete

### 2026-12-22 22:37 UTC — verify · blocked

the change touches infra/, which the factory never applies

### 2026-12-22 22:48 UTC — verify · unblocked

Block cleared

### 2026-12-22 23:04 UTC — verify · step

Full device suite (pre-merge): fail — 9 suites, 8.3 min

```text
integration_test/categorisation_quality_data_richer_test.dart — never passed on a dev build here
  win32 6.3.0 (6.4.0 available)
  window_to_front 0.0.4 (1.0.0 available)
  xml 7.0.1 (7.2.0 available)
  yaml 3.1.3 (3.1.4 available)
Got dependencies!
84 packages have newer versions incompatible with dependency constraints.
Try `flutter pub outdated` for more information.
00:00 +0: loading C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart
Running Gradle task 'assembleDevDebug'...                       
Running Gradle task 'assembleDevDebug'...                          39.6s
√ Built build\app\outputs\flutter-apk\app-dev-debug.apk
Installing build\app\outputs\flutter-apk\app-dev-debug.apk...      2,527ms
00:00 +0: S1 an outcome with details reaches the server
00:04 +0: S1 an outcome with details reaches the server - did not complete [E]
00:04 +0: S2 an Item left Uncategorised records not_sure - did not complete [E]
00:04 +0: S3 a correction, and a late correction after a restart - did not complete [E]
00:04 +0: S4 sharing off: no Item name leaves the device - did not complete [E]
00:04 +0: S5 sharing on: the exact typed name for all three cases - did not complete [E]
00:04 +0: S6 offline records queue silently and arrive when back online - did not complete [E]
00:04 +0: S7 turning sharing off purges queued names - did not complete [E]
00:04 +0: S8 the report source holds outcomes and names from two senders - did not complete [E]
00:04 +0: (tearDownAll) - did not complete [E]
00:04 +0: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: (tearDownAll) (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S1 an outcome with details reaches the server (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S2 an Item left Uncategorised records not_sure (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S3 a correction, and a late correction after a restart (did not complete)
  ... and 5 more

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

If you are a plugin author, please migrate your plugin to Built-in Kotlin using this guide: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-plugin-authors
… 1 more lines (see the command output)
```

### 2026-12-22 23:17 UTC — verify · step

Full device suite (pre-merge): fail — 9 suites, 13.7 min

```text
integration_test/categorisation_quality_data_richer_test.dart — never passed on a dev build here
  win32 6.3.0 (6.4.0 available)
  window_to_front 0.0.4 (1.0.0 available)
  xml 7.0.1 (7.2.0 available)
  yaml 3.1.3 (3.1.4 available)
Got dependencies!
84 packages have newer versions incompatible with dependency constraints.
Try `flutter pub outdated` for more information.
00:00 +0: loading C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart
Running Gradle task 'assembleDevDebug'...                       
Running Gradle task 'assembleDevDebug'...                          39.6s
√ Built build\app\outputs\flutter-apk\app-dev-debug.apk
Installing build\app\outputs\flutter-apk\app-dev-debug.apk...      2,527ms
00:00 +0: S1 an outcome with details reaches the server
00:04 +0: S1 an outcome with details reaches the server - did not complete [E]
00:04 +0: S2 an Item left Uncategorised records not_sure - did not complete [E]
00:04 +0: S3 a correction, and a late correction after a restart - did not complete [E]
00:04 +0: S4 sharing off: no Item name leaves the device - did not complete [E]
00:04 +0: S5 sharing on: the exact typed name for all three cases - did not complete [E]
00:04 +0: S6 offline records queue silently and arrive when back online - did not complete [E]
00:04 +0: S7 turning sharing off purges queued names - did not complete [E]
00:04 +0: S8 the report source holds outcomes and names from two senders - did not complete [E]
00:04 +0: (tearDownAll) - did not complete [E]
00:04 +0: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: (tearDownAll) (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S1 an outcome with details reaches the server (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S2 an Item left Uncategorised records not_sure (did not complete)
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/categorisation_quality_data_richer_test.dart: S3 a correction, and a late correction after a restart (did not complete)
  ... and 5 more

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

If you are a plugin author, please migrate your plugin to Built-in Kotlin using this guide: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-plugin-authors
… 1 more lines (see the command output)
```

### 2026-12-22 23:40 UTC — verify · step

Verify: unit green (Flutter 1811, .NET 1027, coverage 92.53%); regression 8/9 pass; categorisation_quality_data_richer FAILS (S1-S3 pass, S4-S8 fail)

```text
# Verify summary: issue #143 (branch 033-categorisation-quality-data-richer, sha d81f609)

## Result: FAILED (one suite). Findings go to the fix loop.

### Unit (not device)
- Flutter `flutter test --coverage` (src/FoodManager.Flutter): PASS, 1811 passed, 0 failed. Log: scratchpad/flutter-unit.log (4m38s)
- .NET `dotnet test FoodManager.slnx`: PASS, 1027 passed, 0 failed, 0 skipped. DynamoDB Local already up on :8000. Log: scratchpad/dotnet-unit.log (40s)
- Coverage: line coverage 92.53% (13910 / 15033 lines, from coverage/lcov.info)
- Infra: FF changed reports infraChanged=true; per maintainer, Terraform already applied to dev. Not blocked on it.

### Pre-merge emulator regression (FF regression --target pre-merge, sha d81f609, emulator-5554, local API https://10.0.2.2:5001)
| Suite | Result |
|---|---|
| alexa_voice_list_option_test.dart | PASS |
| categorisation_quality_data_richer_test.dart | FAIL (see below) |
| categorization_accuracy_test.dart | PASS |
| embedder_parity_test.dart | PASS |
| household_sync_test.dart | PASS |
| multi_provider_sign_in_and_identity_test.dart | PASS |
| paywall_screenshots_test.dart | PASS |
| shopping_list_crud_test.dart | PASS |
| store_screenshots_test.dart | PASS |

Run 1 stopped after the quality suite, leaving 4 suites unrun. Run 2 completed all 9 (13.7 min total). Only the quality suite fails.

### FAILURE: integration_test/categorisation_quality_data_richer_test.dart (spec 033 S1-S8)
Two runs both failed, the same way.
- FF regression run 1 and run 2: every test "did not complete [E]" at 00:04, right after the APK installed. No assertion text captured. Logs: scratchpad/regression-1.json, scratchpad/regression-2.json.
- Direct run `flutter test --flavor dev integration_test/categorisation_quality_data_richer_test.dart --dart-define=API_BASE_URL=https://10.0.2.2:5001` (scratchpad/quality-direct.log), which gives the real errors:
  - S1 an outcome with details reaches the server: PASS
  - S2 an Item left Uncategorised records not_sure: PASS
  - S3 a correction, and a late correction after a restart: PASS
  - S4 sharing off: no Item name leaves the device: FAIL. TestFailure "Server never had the expected records": `_delivered` (test line 181, called at line 281) waited for three outcome records (corrected, not_sure, late_correction, source seed) and the server export had none. Export at that point: outcomes [] and sharedNames [].
  - S5 sharing on: the exact typed name for all three cases: FAIL. StateError "Bad state: No element" in WidgetController.dragUntilVisible (scrollUntilVisible from the test helper). The finder target is not in the scrollable.
  - S6 offline records queue silently and arrive when back online: FAIL, same dragUntilVisible "No element".
  - S7 turning sharing off purges queued names: FAIL, same dragUntilVisible "No element".
  - S8 the report source holds outcomes and names from two senders: FAIL, same dragUntilVisible "No element".
- Local API check: POST /dev/categorisation/reset returns 204, GET /dev/categorisation/export?days=2 returns 200 with JSON. The endpoints work, so the S4 failure is not an unreachable API.
- Not a flaky test: both FF runs and the direct run failed the same tests. No `FF flaky` record filed.
- Not checked: whether `lastPassedOnMain` applies. These tests are new on this branch.
… 18 more lines (see the command output)
```

### 2026-12-22 23:40 UTC — verify · done

verify complete

### 2026-12-22 23:40 UTC — review · started

Fix round 1 of 3

### 2026-12-22 23:44 UTC — review · step

Round 1: 8 code-quality, 6 ux, 7 security, 1 tests

### 2026-12-22 23:44 UTC — review · done

review complete

### 2026-12-23 00:06 UTC — fix · started

Fix round 2 of 3

### 2026-12-23 00:26 UTC — fix · step

Full device suite (pre-merge): pass — 9 suites, 12.9 min

### 2026-12-23 00:50 UTC — fix · step

Evidence: 1.0-light ok, 1.0-dark ok, 2.0-light failed, 2.0-dark failed

```text
2.0-light: Resolving dependencies...
Downloading packages...
  _flutterfire_internals 1.3.59 (1.4.0 available)
  accessibility_tools 2.8.0 (3.0.0 available)
  archive 4.0.9 (4.8.0 available)
  cli_util 0.4.2 (0.6.2 available)
  clock 1.1.2 (1.1.3 available)
  code_assets 1.2.1 (2.2.0 available)
  connectivity_plus 6.1.5 (7.3.2 available)
  cross_file 0.3.5+4 (0.4.1 available)
  crypto 3.0.7 (3.0.8 available)
  cupertino_icons 1.0.9 (2.0.0 available)
  dbus 0.7.15 (0.8.1 available)
  desktop_webview_window 0.3.0 (0.4.3 available)
  device_info_plus 13.2.0 (13.3.0 available)
  firebase_analytics 11.6.0 (13.2.0 available)
  firebase_analytics_platform_interface 4.4.3 (6.1.0 available)
  firebase_analytics_web 0.5.10+16 (0.6.4+16 available)
  firebase_core 3.15.2 (5.3.0 available)
  firebase_core_platform_interface 6.0.3 (8.2.0 available)
  firebase_core_web 2.24.1 (4.3.0 available)
  flutter_lints 5.0.0 (6.0.0 available)
  flutter_secure_storage 10.0.0 (11.2.0 available)
  flutter_secure_storage_darwin 0.2.0 (0.4.3 available)
  flutter_secure_storage_linux 3.0.2 (3.0.3 available)
  flutter_secure_storage_platform_interface 2.0.3 (2.1.1 available)
  flutter_web_auth_2 5.1.0 (6.1.0 available)
  flutter_web_auth_2_platform_interface 5.0.0 (6.0.0 available)
  google_mobile_ads 9.2.0 (9.3.0 available)
  google_sign_in 6.3.0 (7.2.0 available)
  google_sign_in_android 6.2.1 (7.2.20 available)
  google_sign_in_ios 5.9.0 (6.4.1 available)
  google_sign_in_platform_interface 2.5.0 (3.1.0 available)
  google_sign_in_web 0.12.4+4 (1.1.3 available)
  hooks 2.0.2 (2.2.0 available)
  http 1.6.0 (1.7.0 available)
  http_parser 4.1.2 (4.1.3 available)
  image 4.9.1 (4.13.1 available)
  in_app_purchase 3.3.1 (3.3.2 available)
  in_app_purchase_storekit 0.4.15 (0.4.17+1 available)
… 2899 more lines (see the command output)
```

### 2026-12-23 00:51 UTC — fix · step

Round 2 re-verify: unit 1826 Flutter + 1053 .NET pass; FF pre-merge 9/9 suites pass; S1-S8 8/8 and accuracy 3/3 pass on direct re-run; evidence 1.0 captured, 2.0 capture failed

```text
# Round 2 re-verify, issue #143

Commit under test: 2aaea98 (branch 033-categorisation-quality-data-richer). Worktree: C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer

## Unit runs

- Flutter (`flutter test --coverage`): **1826 passed, 0 failed, 0 skipped** ("All tests passed!"). Log: C:/Users/atSim/AppData/Local/Temp/claude/s/308313726116/scratchpad/flutter-unit-r2.txt
- Coverage (from coverage/lcov.info): lines 13954 / 15061 = **92.6%**
- .NET (`dotnet test FoodManager.slnx`, DynamoDB Local on :8000, already running): **1053 passed, 0 failed, 0 skipped**. Log: C:/Users/atSim/AppData/Local/Temp/claude/s/308313726116/scratchpad/dotnet-unit-r2.txt

## Device run (emulator-5554, FoodManager_API35, dev flavour, local API https://10.0.2.2:5001)

FF regression, pre-merge, two calls:
- Call 1: `incomplete`, 6 suites passed, 3 not run (paywall_screenshots, shopping_list_crud, store_screenshots). No failures.
- Call 2: `result: pass`, all 9 suites passed, `failed: []`. Total about 22 min across both calls.

| Suite | FF result |
|---|---|
| alexa_voice_list_option_test.dart | pass |
| categorisation_quality_data_richer_test.dart | pass |
| categorization_accuracy_test.dart | pass |
| embedder_parity_test.dart | pass |
| household_sync_test.dart | pass |
| multi_provider_sign_in_and_identity_test.dart | pass |
| paywall_screenshots_test.dart | pass |
| shopping_list_crud_test.dart | pass |
| store_screenshots_test.dart | pass |

Direct runs (FF reports suite level only, so these give per-test names):
- categorisation_quality_data_richer_test.dart: **8 of 8 passed** ("All tests passed!", 02:53)
  - S1 an outcome with details reaches the server: pass
  - S2 an Item left Uncategorised records not_sure: pass
  - S3 a correction, and a late correction after a restart: pass
  - S4 sharing off: no Item name leaves the device: pass
  - S5 sharing on: the exact typed name for all three cases: pass
  - S6 offline records queue silently and arrive when back online: pass
  - S7 turning sharing off purges queued names: pass
  - S8 the report source holds outcomes and names from two senders: pass
- categorization_accuracy_test.dart: **3 of 3 passed** ("All tests passed!")

… 39 more lines (see the command output)
```

### 2026-12-23 00:55 UTC — fix · blocked

the same finding survived 2 rounds — security: "Still: hidden characters get through, because filtering by Cc/Cf/Zl/Zp plus the tag block misses invisible characters in other Unicode categories (variation selectors U+FE00-FE0F and U+E0100-E01EF, U+034F, U+180B-180D, Hangul fillers U+115F/U+1160/U+3164/U+FFA0, unassigned U+2065), so an unauthenticated sender can still store a name that carries hidden text (the 240 supplementary selectors can encode arbitrary bytes) or looks blank or identical to another name in the maintainer's console, JSON and CSV report. The gap is the same in the app's SharedNameCleaner, whose regex was run against these code points, and it makes the 'so none is missed' comments wrong. A fix should still allow U+FE0F (and U+FE0E) directly after a visible non-ASCII character or in a keycap, since emoji need it."

```text
security low src/FoodManager.Api/Services/CategorisationRecordValidator.cs: Still: hidden characters get through, because filtering by Cc/Cf/Zl/Zp plus the tag block misses invisible characters in other Unicode categories (variation selectors U+FE00-FE0F and U+E0100-E01EF, U+034F, U+180B-180D, Hangul fillers U+115F/U+1160/U+3164/U+FFA0, unassigned U+2065), so an unauthenticated sender can still store a name that carries hidden text (the 240 supplementary selectors can encode arbitrary bytes) or looks blank or identical to another name in the maintainer's console, JSON and CSV report. The gap is the same in the app's SharedNameCleaner, whose regex was run against these code points, and it makes the 'so none is missed' comments wrong. A fix should still allow U+FE0F (and U+FE0E) directly after a visible non-ASCII character or in a keycap, since emoji need it. (rounds 1, 2)
```

### 2026-12-23 07:08 UTC — fix · unblocked

Block cleared

### 2026-12-23 07:22 UTC — fix · started

Fix round 3 of 3

### 2026-12-23 07:37 UTC — fix · step

Full device suite (pre-merge): fail — 9 suites, 9.8 min

```text
integration_test/household_sync_test.dart — never passed on a dev build here
Timed out waiting for Found 0 widgets with widget matching predicate: []. On screen: FOOD MANAGER |
My Lists |  |  | All Lists (1) | Personal (1) | Shared (0) |  | Start a Fresh List | Give it a
name to get started. | 󰓶 | e.g. Supermarket, Market, Pharmacy | Create |  | ML | My List |  |
Updated 219 days ago |  | Empty | View items |  | Ad | Enjoying Food Manager? Go Premium for
recipes, meal planning and no ads. | Remove ads |  | My Lists | 󰔟 | Meal Planner |  | Recipes | 
| Settings

When the exception was thrown, this was the stack:
#0      _waitFor (file:///C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/household_sync_test.dart:154:7)
<asynchronous suspension>
#1      main.<anonymous closure> (file:///C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/household_sync_test.dart:207:5)
<asynchronous suspension>
#2      testWidgets.<anonymous closure>.<anonymous closure> (package:flutter_test/src/widget_tester.dart:192:15)
<asynchronous suspension>
#3      TestWidgetsFlutterBinding._runTestBody (package:flutter_test/src/binding.dart:1952:5)
<asynchronous suspension>
<asynchronous suspension>
(elided one frame from package:stack_trace)

The test description was:
  a shared list stays in step with another phone, in both directions
════════════════════════════════════════════════════════════════════════════════════════════════════
00:59 +0 -1: a shared list stays in step with another phone, in both directions [E]
  Test failed. See exception logs above.
  The test description was: a shared list stays in step with another phone, in both directions
  
00:59 +0 -1: (tearDownAll)
01:01 +0 -1: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/household_sync_test.dart: a shared list stays in step with another phone, in both directions

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

… 1 more lines (see the command output)
```

### 2026-12-23 07:44 UTC — fix · step

Full device suite (pre-merge): fail — 9 suites, 16.8 min

```text
integration_test/household_sync_test.dart — never passed on a dev build here
Timed out waiting for Found 0 widgets with widget matching predicate: []. On screen: FOOD MANAGER |
My Lists |  |  | All Lists (1) | Personal (1) | Shared (0) |  | Start a Fresh List | Give it a
name to get started. | 󰓶 | e.g. Supermarket, Market, Pharmacy | Create |  | ML | My List |  |
Updated 219 days ago |  | Empty | View items |  | Ad | Enjoying Food Manager? Go Premium for
recipes, meal planning and no ads. | Remove ads |  | My Lists | 󰔟 | Meal Planner |  | Recipes | 
| Settings

When the exception was thrown, this was the stack:
#0      _waitFor (file:///C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/household_sync_test.dart:154:7)
<asynchronous suspension>
#1      main.<anonymous closure> (file:///C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/household_sync_test.dart:207:5)
<asynchronous suspension>
#2      testWidgets.<anonymous closure>.<anonymous closure> (package:flutter_test/src/widget_tester.dart:192:15)
<asynchronous suspension>
#3      TestWidgetsFlutterBinding._runTestBody (package:flutter_test/src/binding.dart:1952:5)
<asynchronous suspension>
<asynchronous suspension>
(elided one frame from package:stack_trace)

The test description was:
  a shared list stays in step with another phone, in both directions
════════════════════════════════════════════════════════════════════════════════════════════════════
00:59 +0 -1: a shared list stays in step with another phone, in both directions [E]
  Test failed. See exception logs above.
  The test description was: a shared list stays in step with another phone, in both directions
  
00:59 +0 -1: (tearDownAll)
01:01 +0 -1: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/033-categorisation-quality-data-richer/src/FoodManager.Flutter/integration_test/household_sync_test.dart: a shared list stays in step with another phone, in both directions

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

… 1 more lines (see the command output)
```

### 2026-12-23 08:23 UTC — fix · step

Evidence: 1.0-light ok, 1.0-dark ok, 2.0-light failed, 2.0-dark failed

```text
2.0-light: Resolving dependencies...
Downloading packages...
  _flutterfire_internals 1.3.59 (1.4.0 available)
  accessibility_tools 2.8.0 (3.0.0 available)
  archive 4.0.9 (4.8.0 available)
  cli_util 0.4.2 (0.6.2 available)
  clock 1.1.2 (1.1.3 available)
  code_assets 1.2.1 (2.2.0 available)
  connectivity_plus 6.1.5 (7.3.2 available)
  cross_file 0.3.5+4 (0.4.1 available)
  crypto 3.0.7 (3.0.8 available)
  cupertino_icons 1.0.9 (2.0.0 available)
  dbus 0.7.15 (0.8.1 available)
  desktop_webview_window 0.3.0 (0.4.3 available)
  device_info_plus 13.2.0 (13.3.0 available)
  firebase_analytics 11.6.0 (13.2.0 available)
  firebase_analytics_platform_interface 4.4.3 (6.1.0 available)
  firebase_analytics_web 0.5.10+16 (0.6.4+16 available)
  firebase_core 3.15.2 (5.3.0 available)
  firebase_core_platform_interface 6.0.3 (8.2.0 available)
  firebase_core_web 2.24.1 (4.3.0 available)
  flutter_lints 5.0.0 (6.0.0 available)
  flutter_secure_storage 10.0.0 (11.2.0 available)
  flutter_secure_storage_darwin 0.2.0 (0.4.3 available)
  flutter_secure_storage_linux 3.0.2 (3.0.3 available)
  flutter_secure_storage_platform_interface 2.0.3 (2.1.1 available)
  flutter_web_auth_2 5.1.0 (6.1.0 available)
  flutter_web_auth_2_platform_interface 5.0.0 (6.0.0 available)
  google_mobile_ads 9.2.0 (9.3.0 available)
  google_sign_in 6.3.0 (7.2.0 available)
  google_sign_in_android 6.2.1 (7.2.20 available)
  google_sign_in_ios 5.9.0 (6.4.1 available)
  google_sign_in_platform_interface 2.5.0 (3.1.0 available)
  google_sign_in_web 0.12.4+4 (1.1.3 available)
  hooks 2.0.2 (2.2.0 available)
  http 1.6.0 (1.7.0 available)
  http_parser 4.1.2 (4.1.3 available)
  image 4.9.1 (4.13.1 available)
  in_app_purchase 3.3.1 (3.3.2 available)
  in_app_purchase_storekit 0.4.15 (0.4.17+1 available)
… 2750 more lines (see the command output)
```

### 2026-12-23 08:25 UTC — verify · step

Verify r3 NOT PASSED: unit green (Flutter 1830, .NET 1056); household_sync fails twice at Join (line 207); 2.0 evidence S1-S8 fail (14px overflow plus secondary); 1.0 evidence ok

```text
# Verify summary, issue 143, round 3

HEAD 2ae4f7462aee8a067e6fc625c169ebffd4d49a61 (branch 033-categorisation-quality-data-richer). Result: NOT PASSED. One integration suite fails on two separate runs (household_sync_test.dart), and the 2.0 text-size evidence variants fail.

## Unit tests

| Suite | Result |
|---|---|
| Flutter `flutter test --coverage` (src/FoodManager.Flutter) | 1830 passed, 0 failed, 0 skipped |
| .NET `dotnet test FoodManager.slnx` (DYNAMODB_LOCAL_URL=http://localhost:8000) | 1056 passed, 0 failed, 0 skipped (FoodManager.Api.Tests.dll, 20 s) |

Logs: `C:/Users/atSim/AppData/Local/Temp/claude/s/308313726116/scratchpad/flutter-unit-r3.txt`, `.../dotnet-unit-r3.txt`

Coverage (from `src/FoodManager.Flutter/coverage/lcov.info`): 13981 of 15088 lines hit = 92.66%.

## Integration regression (`ff regression --target pre-merge`, emulator-5554, local API https://10.0.2.2:5001)

Pass 1 (`regression-r3-1.json`): result `fail`, 9.8 min. Suites 1 to 4 passed. household_sync failed. Suites 5 to 9 never ran (listed as `remaining`).

Pass 2 (`regression-r3-2.json`): result `fail`, 16.8 min, all 9 suites ran (pass 2 re-ran suites 1 to 4 too, so they are two runs each).

| Suite | Pass 1 | Pass 2 |
|---|---|---|
| alexa_voice_list_option_test.dart | passed | passed |
| categorisation_quality_data_richer_test.dart | passed | passed |
| categorization_accuracy_test.dart | passed | passed |
| embedder_parity_test.dart | passed | passed |
| household_sync_test.dart | FAILED | FAILED |
| multi_provider_sign_in_and_identity_test.dart | not run | passed |
| paywall_screenshots_test.dart | not run | passed |
| shopping_list_crud_test.dart | not run | passed |
| store_screenshots_test.dart | not run | passed |

Per-suite times were not reported by ff; totals are above.

### Failure: household_sync_test.dart ("a shared list stays in step with another phone, in both directions")

Real failure, not flaky: same error on both runs. Not recorded with `ff flaky`.

First failing assertion, `integration_test/household_sync_test.dart:207` (`await _waitFor(tester, _text(listName));`, after tapping Join at line 202 and a 3 s pump):
… 64 more lines (see the command output)
```

### 2026-12-23 08:31 UTC — fix · blocked

the fix loop hit its cap with failing tests: integration_test/household_sync_test.dart

### 2026-12-23 08:35 UTC — fix · unblocked

Block cleared

### 2026-12-23 09:04 UTC — fix · step

Full device suite (pre-merge): pass — 9 suites, 15.4 min

### 2026-12-23 09:05 UTC — fix · done

fix complete

### 2026-12-23 09:06 UTC — pr · done

pr complete
