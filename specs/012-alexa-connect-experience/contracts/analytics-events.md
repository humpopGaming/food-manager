# Contract: Analytics Events (GA4)

> **REVISED 2026-09-04.** With the in-app Alexa launch removed (no intro screen, no hand-off), the
> connect funnel drops `alexa_connect_intro_continued` and `alexa_connect_handoff_launched` and the
> `launch_failed` failure reason. It is now: `alexa_connect_started`, `alexa_link_confirmed`,
> `alexa_voice_list_set` (`mode`), `alexa_connect_completed`, `alexa_connect_failed` (`reason`:
> `sign_in_failed`|`network`|`not_linked`|`relink_in_alexa`|`server`), `alexa_connect_abandoned`, `alexa_disconnected`,
> `alexa_voice_list_changed`. See spec.md "Revision 2026-09-04".
>
> **REVISED 2026-09-01.** With App-to-App removed the connect funnel was (superseded above):
> `alexa_connect_started`, `alexa_connect_intro_continued`, `alexa_connect_handoff_launched`
> (`web_fallback` bool), `alexa_link_confirmed`, `alexa_voice_list_set` (`mode`),
> `alexa_connect_completed`, `alexa_connect_failed` (`reason`:
> `sign_in_failed`|`launch_failed`|`network`|`not_linked`), `alexa_connect_abandoned`,
> `alexa_disconnected`, `alexa_voice_list_changed`. The `a2a_*`, `fallback_*` and
> `reconciliation_*` events are gone. See spec.md "Revision 2026-09-01".

Provider: **Firebase Analytics (GA4)** (research.md §9). Every call goes through
`AnalyticsService` in `lib/services`; **no page calls `FirebaseAnalytics` directly** (constitution
Principle II). The service takes an injectable `AnalyticsSink` so `flutter_test` asserts on
recorded events without a platform channel — the same seam shape as `GoogleAuthClient` in
`google_sign_in_service.dart`.

## Hard privacy rules (FR-037 / FR-041, verified by SC-007)

- **No PII in any event**: no email, no name, no Google subject, no list name, no item name.
- **`setUserId` is never called.** Not with the account id, not with a hash of it, not ever. Only
  GA4's automatic pseudonymous app-instance id identifies a device.
- No advertising id, no ad-personalisation signals. In `AndroidManifest.xml`:
  ```xml
  <meta-data android:name="google_analytics_adid_collection_enabled" android:value="false" />
  <meta-data android:name="google_analytics_default_allow_ad_personalization_signals" android:value="false" />
  ```
- Every parameter value is drawn from a **closed enum** below. A free-text parameter is a
  contract violation — this is what makes "no PII" checkable by inspecting the schema rather than
  by auditing call sites, which is exactly what SC-007 asks for.
- `AnalyticsService` short-circuits when consent is off, so no event is even constructed — belt
  and braces alongside `setAnalyticsCollectionEnabled(false)`.

## Automatic events

GA4's `screen_view` via `FirebaseAnalyticsObserver` registered on the navigator in `main.dart`,
plus the SDK's built-in `first_open`/`session_start`. These satisfy FR-036's "app-wide, including
automatic screen-view events" without hand-instrumenting every screen.

## The 15 connect-journey events (FR-040)

`snake_case` names, exactly as listed. Together they reconstruct the funnel for any attempt,
completed or abandoned (SC-008).

| # | Event | Parameters | Fired when |
|---|---|---|---|
| 1 | `alexa_connect_started` | `entry_point` | User taps "Connect to Alexa" |
| 2 | `alexa_connect_intro_continued` | — | User continues past the intro screen |
| 3 | `alexa_a2a_launched` | — | The authorize URL is successfully handed to the Alexa app |
| 4 | `alexa_a2a_returned` | `result` | The App Link fires back into the app |
| 5 | `alexa_link_confirmed` | `via` | `/link-status` returns `linked` |
| 6 | `alexa_voice_list_set` | `mode` | A list is designated as part of the flow |
| 7 | `alexa_connect_completed` | `entry_point`, `used_fallback` | The journey reaches its success state |
| 8 | `alexa_fallback_shown` | `reason` | The hidden fallback wizard is entered |
| 9 | `alexa_fallback_signin_done` | — | In-app Google sign-in completes inside the wizard |
| 10 | `alexa_connect_failed` | `stage`, `reason` | Any terminal failure |
| 11 | `alexa_connect_abandoned` | `last_stage` | The 1-hour resume window elapses unresolved |
| 12 | `alexa_reconciliation_shown` | — | Returned identity ≠ current identity |
| 13 | `alexa_reconciliation_resolved` | `choice` | User picks a reconciliation branch |
| 14 | `alexa_disconnected` | `from` | Alexa is disconnected |
| 15 | `alexa_voice_list_changed` | `from` | The designation is re-pointed outside the connect flow |

## Parameter enums (closed)

| Parameter | Values |
|---|---|
| `entry_point` | `list_drawer` \| `settings` |
| `result` | `success` \| `cancelled` \| `error` |
| `via` | `redirect` \| `resume_poll` \| `identity_poll` |
| `mode` | `auto` \| `manual` |
| `used_fallback` | `true` \| `false` |
| `reason` (fallback) | `no_alexa_app` \| `launch_failed` \| `user_cancelled` \| `link_failed` |
| `stage` / `last_stage` | `started` \| `intro` \| `launched` \| `returned` \| `confirming` \| `designating` |
| `reason` (failure) | `expired_nonce` \| `pkce_mismatch` \| `network` \| `server_error` \| `cancelled` \| `not_linked` |
| `choice` | `adopt_new` \| `relink_current` |
| `from` | `list_drawer` \| `settings` |

## Consent (FR-038 / FR-039)

- Default **on**. First-run: a one-line disclosure with a single **"Got it"** acknowledgement —
  not a blocking accept/reject — pointing at the Settings toggle. Tracked by
  `SettingsService.analyticsDisclosureSeen`.
- Settings → Privacy → **"Share anonymous usage data"** writes `SettingsService.analyticsEnabled`
  and calls `FirebaseAnalytics.setAnalyticsCollectionEnabled(value)`.
- Turning it off mid-journey stops further events immediately; the connect flow itself is
  unaffected (spec Edge Cases) — analytics is never on the critical path, and an analytics failure
  must never surface to the user or block a connect.

## Core-loop events (spec 018, added 2026-09-22)

> Note: the connect-journey table above (§"The 15 connect-journey events") documents an
> earlier App-to-App design and has drifted from the 8-event funnel actually shipped in
> `analytics_service.dart` (`alexa_connect_started`, `alexa_link_confirmed`,
> `alexa_voice_list_set`, `alexa_connect_completed`, `alexa_connect_failed`,
> `alexa_connect_abandoned`, `alexa_disconnected`, `alexa_voice_list_changed`) — that's
> pre-existing drift, out of scope to reconcile here. The table below is scoped to the
> new events this spec adds; it's accurate as written.

Same hard privacy rules apply (no PII, no `setUserId`, closed enums only, consent-gated).
Day-1/3/7 retention is answered by Firebase's automatic `first_open`/`session_start`
events (spec 018 §Clarifications 2026-09-22) — no bespoke session event is added.

| Event | Parameters | Fired when |
|---|---|---|
| `onboarding_milestone` | `milestone`, `seconds_since_previous` | First launch, first list created, first item added, 5th item added (each fires once, ever) |
| `categorisation_outcome` | `outcome`, `confidence_bucket`, `seconds_since_add` | The AI suggests a category and the user accepts or corrects it |
| `item_added` | `submit_method`, `quantity_touched` | An item is successfully added |
| `add_abandoned` | — | The add-item input closes with no successful add in that open/close cycle (back, tap-away, sheet dismiss, or navigating away) |

### New parameter enums (closed)

| Parameter | Values |
|---|---|
| `milestone` | `first_launch` \| `first_list` \| `first_item` \| `fifth_item` |
| `outcome` | `accepted` \| `corrected` |
| `confidence_bucket` | `low` \| `medium` \| `high` (low 0.35–0.55, medium 0.55–0.75, high 0.75–1.0, off `kConfidenceThreshold` in `category_matcher.dart`) |
| `submit_method` | `keyboard` \| `button` |
| `quantity_touched` | `true` \| `false` |

`seconds_since_previous` / `seconds_since_add` are numeric (not enum) — elapsed wall-clock
seconds since the previous milestone / since the item's add action, computed client-side.

## Verification

GA4 **DebugView** for low-volume development verification:
`adb shell setprop debug.firebase.analytics.app com.humpopgaming.foodmanager`. Events appear within seconds.
The SC-007 evidence is: (a) the closed-enum schema above, and (b) a captured DebugView sample
showing no PII in any parameter.
