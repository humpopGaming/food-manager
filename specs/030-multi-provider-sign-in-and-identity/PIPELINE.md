# Pipeline — #82 Multi-provider sign-in and identity (Microsoft, Amazon, email code)

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | verify |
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
