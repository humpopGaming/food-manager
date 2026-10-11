# Pipeline — #82 Multi-provider sign-in and identity (Microsoft, Amazon, email code)

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | fix — round 1 of 3 |
| **State** | RUNNING |
| **Why** | — |
| **Next** | `/feature-factory 82` resumes it |
| **Device-test lock** | not held |
| **Links** | [issue #82](https://github.com/humpopGaming/food-manager/issues/82) · [research](market-research.md) · [spec](spec.md) · [plan](plan.md) · [tasks](tasks.md) |

## Gate decisions

| Gate | Decision | By | Notes | Link |
|---|---|---|---|---|
| 1 | /go | @humpopGaming | Notes for the spec (answers to the brief's open questions; Microsoft stays in scope, not reshaped out):  1. **LWA user_id stability:** run the one-day spike first, but do not make the design depend on it. Alexa linking and in-app Amazon login should share one LWA security profile; the spec must still work if ids differ (merge handles it). 2. **Alexa linking page:** keep our own linking page offering all providers (Amazon first). Do not point the skill straight at LWA: that would force existing Google-linked users to re-link. Existing Google users migrate with no action. 3. **Microsoft:** KEEP. A hotmail.co.uk user is the trigger for this feature, so personal-account Microsoft sign-in is a requirement, alongside Amazon, Google and email code. 4. **Account merge:** include in the first cut. The linking page offers every provider, so two different identities can legitimately arrive for one person. Keep it simple: user proves ownership of both, never auto-match on email. 5. **Email one-time code:** use SES, rate-limited per address/IP with short expiry and single use. Storing the email on the server is acceptable: sign-in is opt-in and only needed for sharing and Alexa, so local-first holds. Infra changes (SES, secrets) are written as Terraform but applied by the maintainer, not by the factory. 6. **Premium:** entitlements are tied to the Play account, not the sign-in. Only "restore purchases" is needed after a sign-in change.  Also: signed-out users keep full local list and categorisation. All new network paths must fail gracefully offline/slow. Update the Alexa connect instructions to drop "use the same Google account". | [comment](https://github.com/humpopGaming/food-manager/issues/82#issuecomment-6096192847) |
| 2 | /go | @humpopGaming | Notes for the build (answers to the spec's open questions):  2. **Linking page:** a plain server-rendered page styled to DESIGN.md is fine. No SPA, no extra dependencies. 3. **Merge conflict rule:** keep the current (signed-in) account's Alexa link and voice list, and say so on the confirmation screen before the user commits. No chooser in this release (YAGNI). 4. **GoogleSubject removal:** not in this release. Add a RELEASE-CHECKLIST.md item to remove it one release after the backfill has run on prod. 5. **Analytics:** no new events beyond what exists; fail-reporting through ErrorReporter as already required.  Left for the maintainer, not blocking the build (build behind config so dev and tests work without them): 1. SES sender domain / from-address. 6. Microsoft and Amazon app registrations and which accounts own them. Both are already on RELEASE-CHECKLIST.md §2c as maintainer steps. Do not apply Terraform or push secrets. | [comment](https://github.com/humpopGaming/food-manager/issues/82#issuecomment-6096279753) |

## Fix loop

No findings yet.

## Timeline

### 2026-10-10 09:33 UTC — research · started

Feature Factory started on issue #82: Multi-provider sign-in and identity (Microsoft, Amazon, email code)

### 2026-10-10 09:36 UTC — research · step

Brief written: RESHAPE, 7 pages fetched

### 2026-10-10 09:36 UTC — research · done

research complete

### 2026-10-10 09:37 UTC — research · gate

/go by @humpopGaming: Notes for the spec (answers to the brief's open questions; Microsoft stays in scope, not reshaped out):

1. **LWA user_id stability:** run the one-day spike first, but do not make the design depend on it. Alexa linking and in-app Amazon login should share one LWA security profile; the spec must still work if ids differ (merge handles it).
2. **Alexa linking page:** keep our own linking page offering all providers (Amazon first). Do not point the skill straight at LWA: that would force existing Google-linked users to re-link. Existing Google users migrate with no action.
3. **Microsoft:** KEEP. A hotmail.co.uk user is the trigger for this feature, so personal-account Microsoft sign-in is a requirement, alongside Amazon, Google and email code.
4. **Account merge:** include in the first cut. The linking page offers every provider, so two different identities can legitimately arrive for one person. Keep it simple: user proves ownership of both, never auto-match on email.
5. **Email one-time code:** use SES, rate-limited per address/IP with short expiry and single use. Storing the email on the server is acceptable: sign-in is opt-in and only needed for sharing and Alexa, so local-first holds. Infra changes (SES, secrets) are written as Terraform but applied by the maintainer, not by the factory.
6. **Premium:** entitlements are tied to the Play account, not the sign-in. Only "restore purchases" is needed after a sign-in change.

Also: signed-out users keep full local list and categorisation. All new network paths must fail gracefully offline/slow. Update the Alexa connect instructions to drop "use the same Google account".

### 2026-10-10 09:37 UTC — spec · qa

Q: Scope for this feature vs later? A: First cut = identities table + migration; Google, Microsoft (personal), Amazon (LWA) and email one-time-code sign-in; Alexa linking page offering all providers (Amazon first) linking by UserAccountId; account merge with proof of both; Settings > Linked sign-in methods (add/remove, per-provider deletion); updated Alexa connect instructions. Later: Apple (with iOS), Facebook (skipped).

### 2026-10-10 09:38 UTC — spec · qa

Q: Offline / slow-network behaviour? A: Sign-in, add-provider, merge and email-code requests need the network: show a clear non-blocking message with Retry, never block the local list; the Alexa link-status poll fails silently and retries with backoff, no user message unless the user tapped Check connection; email code resend has a cooldown and survives a slow response without double-sending; signed-out and offline users keep full local list and categorisation.

### 2026-10-10 09:38 UTC — spec · qa

Q: Server changes - how does the app version users have now keep working? A: Backend changes, strictly additive. Old apps send googleIdToken or an existing app session bearer token and poll POST /link-status/poll by Google identity: all keep working. googleIdToken resolves through the new identities table (provider=google); existing session tokens stay valid with no re-link; existing GoogleSubject accounts are backfilled into identities by a migration (SQLite + DynamoDB) and the GoogleSubject field stays readable until a later release removes it. New endpoints are added, none changed or removed in this release.

### 2026-10-10 09:38 UTC — spec · qa

Q: What must the feature device suite prove? A: integration_test/multi_provider_sign_in_and_identity_test.dart against the branch API run locally, one test per quickstart scenario: (1) email-code sign-in end to end using a dev-only code sink; (2) Settings > Linked sign-in methods lists, adds and removes a method, and refuses to remove the last one; (3) merge of two accounts after proof of both; (4) offline sign-in shows the message and Retry while the list stays usable; (5) Alexa connect with a non-Google identity reaches connected via polling by account. Real Google/Microsoft/Amazon logins cannot be automated on the emulator: they go on the manual real-device checklist in RELEASE-CHECKLIST.md along with the real Alexa app test, and the spec must say so.

### 2026-10-10 09:49 UTC — spec · done

spec complete

### 2026-10-10 09:49 UTC — spec · gate

/go by @humpopGaming: Notes for the build (answers to the spec's open questions):

2. **Linking page:** a plain server-rendered page styled to DESIGN.md is fine. No SPA, no extra dependencies.
3. **Merge conflict rule:** keep the current (signed-in) account's Alexa link and voice list, and say so on the confirmation screen before the user commits. No chooser in this release (YAGNI).
4. **GoogleSubject removal:** not in this release. Add a RELEASE-CHECKLIST.md item to remove it one release after the backfill has run on prod.
5. **Analytics:** no new events beyond what exists; fail-reporting through ErrorReporter as already required.

Left for the maintainer, not blocking the build (build behind config so dev and tests work without them):
1. SES sender domain / from-address.
6. Microsoft and Amazon app registrations and which accounts own them.
Both are already on RELEASE-CHECKLIST.md §2c as maintainer steps. Do not apply Terraform or push secrets.

### 2026-10-10 11:26 UTC — code · step

48 tasks done (T049 emulator run left to stage 4), feature suite integration_test/multi_provider_sign_in_and_identity_test.dart

### 2026-10-10 11:26 UTC — code · done

code complete

### 2026-10-10 11:27 UTC — verify · blocked

the change touches infra/, which the factory never applies (SES identity + send permission, three new secret containers, Lambda settings for email-code and Microsoft/Amazon sign-in)

### 2026-10-11 19:55 UTC — verify · unblocked

Block cleared

### 2026-10-11 20:09 UTC — verify · step

Full device suite (pre-merge): fail — 5 suites, 7.3 min

```text
integration_test/multi_provider_sign_in_and_identity_test.dart — never passed on a dev build here
<asynchronous suspension>
#1      _tap (file:///C:/repos/food-manager.worktrees/030-multi-provider-sign-in-and-identity/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart:142:3)
<asynchronous suspension>
#2      _enterEmailAndCode (file:///C:/repos/food-manager.worktrees/030-multi-provider-sign-in-and-identity/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart:170:3)
<asynchronous suspension>
#3      main.<anonymous closure> (file:///C:/repos/food-manager.worktrees/030-multi-provider-sign-in-and-identity/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart:272:5)
<asynchronous suspension>
#4      testWidgets.<anonymous closure>.<anonymous closure> (package:flutter_test/src/widget_tester.dart:192:15)
<asynchronous suspension>
#5      TestWidgetsFlutterBinding._runTestBody (package:flutter_test/src/binding.dart:1952:5)
<asynchronous suspension>
<asynchronous suspension>
(elided one frame from package:stack_trace)

The test description was:
  3. merge after proof of both
════════════════════════════════════════════════════════════════════════════════════════════════════
02:19 +0 -3: 3. merge after proof of both [E]
  Test failed. See exception logs above.
  The test description was: 3. merge after proof of both
  
02:19 +0 -3: 4. offline sign-in shows a message and Retry; the list stays usable
embedder model+vocab loaded OK
02:26 +1 -3: 5. Alexa connect with a non-Google sign-in, by account
03:37 +2 -3: (tearDownAll)
03:38 +2 -3: Some tests failed.

Failing tests:
  C:/repos/food-manager.worktrees/030-multi-provider-sign-in-and-identity/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart: 1. email-code sign-in end to end
  C:/repos/food-manager.worktrees/030-multi-provider-sign-in-and-identity/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart: 2. linked sign-in methods: list, add, remove, refuse last
  C:/repos/food-manager.worktrees/030-multi-provider-sign-in-and-identity/src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart: 3. merge after proof of both

WARNING: Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, flutter_web_auth_2
Future versions of Flutter will fail to build if your app uses plugins that apply KGP.

Please check the changelogs of these plugins and upgrade to a version that supports Built-in Kotlin.
If no such version exists, report the issue to the plugin. If necessary, here is a guide on filing 
an issue against a plugin: https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers#report-incompatible-kotlin-gradle-plugin-usage-to-plugin-authors

… 1 more lines (see the command output)
```

### 2026-10-11 20:23 UTC — verify · step

Evidence: 1.0-light failed, 1.0-dark failed, 2.0-light failed, 2.0-dark failed

```text
1.0-light: Resolving dependencies...
Downloading packages...
  _flutterfire_internals 1.3.59 (1.3.77 available)
  accessibility_tools 2.8.0 (3.0.0 available)
  archive 4.0.9 (4.5.1 available)
  cli_util 0.4.2 (0.6.0 available)
  clock 1.1.2 (1.1.3 available)
  code_assets 1.2.1 (2.1.0 available)
  connectivity_plus 6.1.5 (7.3.2 available)
  cross_file 0.3.5+4 (0.4.0 available)
  cupertino_icons 1.0.9 (2.0.0 available)
  dbus 0.7.15 (0.8.0 available)
  device_info_plus 13.2.0 (13.3.0 available)
  firebase_analytics 11.6.0 (12.6.0 available)
  firebase_analytics_platform_interface 4.4.3 (6.0.7 available)
  firebase_analytics_web 0.5.10+16 (0.6.1+13 available)
  firebase_core 3.15.2 (4.15.0 available)
  firebase_core_platform_interface 6.0.3 (8.1.1 available)
  firebase_core_web 2.24.1 (3.12.0 available)
  flutter_lints 5.0.0 (6.0.0 available)
  flutter_secure_storage 10.0.0 (11.2.0 available)
  flutter_secure_storage_darwin 0.2.0 (0.4.3 available)
  flutter_secure_storage_linux 3.0.2 (3.0.3 available)
  flutter_secure_storage_platform_interface 2.0.3 (2.1.1 available)
  google_sign_in 6.3.0 (7.2.0 available)
  google_sign_in_android 6.2.1 (7.2.17 available)
  google_sign_in_ios 5.9.0 (6.3.6 available)
  google_sign_in_platform_interface 2.5.0 (3.1.0 available)
  google_sign_in_web 0.12.4+4 (1.1.3 available)
  hooks 2.0.2 (2.2.0 available)
  image 4.9.1 (4.10.2 available)
  jni 1.0.0 (1.1.0 available)
  jni_flutter 1.0.1 (1.0.4+1 available)
  lints 5.1.1 (6.1.0 available)
  matcher 0.12.19 (0.12.20 available)
  material_color_utilities 0.13.0 (0.13.1 available)
  meta 1.18.0 (1.19.0 available)
  mime 2.0.0 (2.1.0 available)
  nm 0.5.0 (0.6.0 available)
  objective_c 9.4.1 (9.6.2 available)
… 994 more lines (see the command output)
```

### 2026-10-11 20:23 UTC — verify · step

FAIL: multi_provider_sign_in_and_identity_test scenarios 1-3 fail (reproduced on rerun); flutter unit pass (857, 90.14% cov); dotnet 228 DynamoDB tests failed (DynamoDB Local not running); evidence unavailable; agent-checks not drivable

```text
VERIFY SUMMARY - issue #82 (spec 030 multi-provider sign-in and identity)
SHA tested: 568826669411427ecfedaacba6d204fa3f5b68d4
Result: FAIL (device suite). Unit tests: flutter PASS, dotnet FAIL (environment: DynamoDB Local not running).

UNIT RESULTS
- flutter test (src/FoodManager.Flutter): PASS, 857 tests.
- flutter test --coverage: PASS, line coverage 90.14% (7758 / 8607 lines, coverage/lcov.info).
- dotnet test FoodManager.slnx: FAIL. Passed 518, failed 228, total 746.
  All 228 failures are DynamoDB-backed contract tests (and their class-cleanup) that could not connect to
  localhost:8000 ("No connection could be made because the target machine actively refused it").
  DynamoDB Local was not running in this environment, so these were NOT run. Non-DynamoDB tests all passed.
  Needs: start DynamoDB Local on :8000 and re-run dotnet test before merge.
  Failing classes (DynamoDB only): DynamoDbUserAccountRepositoryContractTests, DynamoDbWebAuthRepositoryContractTests,
  DynamoDbAlexaOAuthTokenRepositoryContractTests, DynamoDbSignInMethodRepositoryContractTests,
  DynamoDbEmailCodeRepositoryContractTests, DynamoDbAppSessionTokenRepositoryContractTests,
  DynamoDbPendingAuthorizationRepositoryContractTests, DynamoDbMembershipRepositoryContractTests, and others.

DEVICE SUITE (pre-merge, emulator-5554, local API https://10.0.2.2:5001, Development)
| suite                                                   | result | time        |
| alexa_voice_list_option_test.dart                       | PASS   | not reported by ff |
| categorization_accuracy_test.dart                       | PASS   | not reported by ff |
| embedder_parity_test.dart                               | PASS   | not reported by ff |
| multi_provider_sign_in_and_identity_test.dart           | FAIL   | ~3.6 min (rerun) |
| shopping_list_crud_test.dart                            | PASS   | not reported by ff |
ff total: 7.3 minutes. Result "fail" (not incomplete); no re-run of regression needed.

FAILURES
Suite: integration_test/multi_provider_sign_in_and_identity_test.dart
Failing scenarios: 1 "email-code sign-in end to end", 2 "linked sign-in methods: list, add, remove, refuse last", 3 "merge after proof of both".
Scenario 4 "offline sign-in shows a message and Retry" and scenario 5 "Alexa connect with a non-Google sign-in, by account" passed.
Failed the same way on a single re-run (flaky check: NOT intermittent, a real failure):
- Scenario 1: line ~210 of the test: "Expected: at least one matching candidate. Found 0 widgets with text 't1791749379437-0@example.test'" (the entered email text not found).
- Scenario 2: "Timed out waiting for Found 0 widgets with key [<'sign-in-email'>]" (via _tap at test line 142, called from _enterEmailAndCode line 170 / main line 244).
- Scenario 3: same "Timed out waiting for ... key [<'sign-in-email'>]" (via _enterEmailAndCode line 170, main line 272).
lastPassedOnMain: null (ff reports no prior pass on main). Never passed on this branch, so likely pre-existing or a branch problem; must be fixed either way.
Notes for triage: the email chooser/email field is not appearing (scenario 2/3) and the email text is not present after entry (scenario 1). Check the SignInPage email step and the Settings "Sign in" entry path for the Development build against the local API.

EVIDENCE
ff evidence: not available. All four variants failed (1.0-light, 1.0-dark, 2.0-light, 2.0-dark) with a Flutter driver timeout ("request_data message is taking a long time to complete"). Not a reason to stop; recorded here.

… 13 more lines (see the command output)
```

### 2026-10-11 20:23 UTC — verify · done

verify complete

### 2026-10-11 20:24 UTC — review · started

Fix round 1 of 3

### 2026-10-11 20:29 UTC — review · step

Round 1: 7 code-quality, 10 ux, 9 security, 2 tests

### 2026-10-11 20:29 UTC — review · done

review complete
