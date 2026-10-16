# Research brief — #82 Multi-provider sign-in and identity (Microsoft, Amazon, email code)

## Verdict: RESHAPE

Build the provider-agnostic identities table plus Amazon (Login with Amazon) and email one-time code; drop Microsoft from the first cut. Every Alexa user has an Amazon account, and email code covers hotmail/outlook/Yahoo/iCloud, so Microsoft adds a third SDK and a third review for little extra reach.

## Comparable apps

| App | How it handles this | Source |
|---|---|---|
| Bring! | Account required; log in with Facebook, Google, Apple or email | [Fango comparison](https://fango.fi/en/blog/best-shopping-list-app-without-account/), citing Bring! help centre |
| AnyList | Own email account; deliberately refused Sign in with Apple because several login systems make account management "a rat's nest" and lock-outs unsupportable | [AnyList blog](https://blog.anylist.com/2020/06/sign-in-with-apple/) |
| OurGroceries | Email-address account only; the same email on each device finds your lists | [OurGroceries guide](https://www.ourgroceries.com/user-guide) |
| Listonic / That Shopping List | Usable without an account; Listonic wants one for sync | [Fango comparison](https://fango.fi/en/blog/best-shopping-list-app-without-account/) |
| Alexa skills generally | Use Login with Amazon as the account-linking provider when the service has no own auth server | [Alexa requirements](https://developer.amazon.com/docs/alexaplus/account-linking/requirements-account-linking.html) |

No comparable app found offering Microsoft sign-in; the market norm is email plus Google/Apple/Facebook. I found no shopping-list app whose own Alexa linking uses several identity providers.

## What users say

- Third-party logins confuse people: "Did I use my email address? Facebook account? Sign in with Apple?" and password resets then depend on which one — AnyList's own support experience, [blog](https://blog.anylist.com/2020/06/sign-in-with-apple/).
- Apple "Hide My Email" relay addresses break sharing by email and create duplicate accounts — [AnyList blog](https://blog.anylist.com/2020/06/sign-in-with-apple/). This supports the issue's "never auto-match on email".
- Sharing apps are account-first because sharing needs it; people who only want a private list prefer no account — [Fango](https://fango.fi/en/blog/best-shopping-list-app-without-account/).
- I found no Play Store or Reddit posts about Google-only sign-in blocking Alexa linking; the only evidence is the tester in the issue. Treat demand as one data point.

## Can Login with Amazon be the Alexa account-linking provider? Yes.

- Alexa docs: "If you don't have your own authorization server, you can use Login with Amazon (LWA) or any OAuth 2.0 provider" with an approved certificate — [requirements](https://developer.amazon.com/docs/alexaplus/account-linking/requirements-account-linking.html). A skill using LWA shows an Amazon login page in the Alexa app — [custom skills](https://developer.amazon.com/docs/alexaplus/account-linking/account-linking-for-custom-skills.html). There is also a voice-forward LWA linking flow — [flow](https://developer.amazon.com/docs/alexaplus/account-linking/use-voice-forward-account-linking.html).
- Identity: the LWA profile endpoint returns a `user_id` (`amznl.account....`) for server-side identification — [obtain customer profile](https://developer.amazon.com/docs/login-with-amazon/obtain-customer-profile.html). Apps sharing one security profile share data — [security profile](https://developer.amazon.com/docs/login-with-amazon/security-profile.html). The docs do not say in as many words that `user_id` is stable across different security profiles. If the Alexa linking and the in-app Login with Amazon both use one security profile, the id should match; this needs a one-day spike to confirm.
- Catch: the skill has a single authorization server. Pointing it straight at LWA would break existing Google-linked users unless they re-link. Keeping our own linking page and offering Amazon there avoids that, but then the Alexa side is not "identical identity" by construction, only by the same Amazon login on both sides.

## Fit with this app

- **Principles**: Local-first / opt-in sync (IV): fine. Sign-in stays only for sharing and Alexa; signed-out users keep the full local list and on-device categorisation. Simplicity/YAGNI (V): the identities table is justified; three providers plus email code plus merge plus unlink-per-provider is a lot of surface. AnyList's blog is the cautionary tale. Test-first (III) applies to the auth server paths. All new paths need graceful offline handling per CLAUDE.md.
- **Design**: no strain; the sign-in method chooser and Settings > Linked sign-in methods are new screens to design in DESIGN.md's calm-utility style.
- **Other**: Email one-time code needs outbound email (e.g. SES, sandbox exit, deliverability, abuse limits) and stores an email address on a server. Account merge and per-provider deletion are Play account-deletion-policy work. Existing Google subjects need a DynamoDB and SQLite migration with no re-linking. Needs emulator sync + Alexa connect suites and a real Alexa device test.
- **Size**: L — identity refactor across API repos (SQLite and DynamoDB) and migration, three auth flows, merge, settings UI, release-checklist items. Reshaped (Amazon + email code, no Microsoft, merge deferred) is M-L.

## Open questions for the spec

1. Is `user_id` from LWA identical between the Alexa linking login and the in-app login if both use one security profile? (Spike needed.)
2. Keep our own Alexa linking page (all providers, no forced re-link) or switch the skill to LWA directly (simplest, forces existing users to re-link)?
3. Microsoft: defer, or keep for people without an Amazon account who still want sharing? Email code already covers them.
4. Is account merge needed in the first cut, or can the Alexa path avoid ambiguity by Amazon-on-both-sides and merge ship later?
5. Email code: which sender (SES?), rate limits, and is storing the email on the server acceptable under the local-first principle?
6. Premium entitlements: confirm they are tied to the Play account and need only "restore purchases" after a sign-in change.

---
Sources fetched: 7 of 15 (plus 5 search queries).
