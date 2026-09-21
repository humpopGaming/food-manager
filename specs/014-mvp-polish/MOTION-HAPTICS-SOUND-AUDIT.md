# Motion, Haptics & Sound Audit

Companion to `polish-backlog.md`. Scope: every screen/component in
`src/FoodManager.Flutter`, judged against `DESIGN.md`'s Motion section
("minimal-functional, with one authored moment") and the app's Creative
North Star — a calm, glanced-at, one-handed grocery list, not a showcase.

**Governing rule for this whole document:** each recommendation below exists
because it *confirms an action already taken* or *directs attention to a
state change the user needs to notice*. If a candidate effect does neither,
it's listed under "Where not to add" instead, even where a competitor or a
generic mobile checklist would suggest it. Sound is the tightest gate of the
three — this is a phone used one-handed in a shop; unexpected sound is the
one channel that embarrasses the user in public, so it defaults to **off**
almost everywhere.

Legend: 🎬 animation · 📳 haptic · 🔊 sound · ✅ already implemented

---

## 1. Shopping List (`shopping_list_page.dart`, `list_row.dart`)

This is the "Operate" surface — the one screen used dozens of times a day.
Effects here earn their place only if they make the *state* of an item
unambiguous at a glance; anything decorative works directly against the
"glanced at, not studied" goal.

| Element | Recommendation | Why |
|---|---|---|
| Checkbox check/uncheck | 🎬 already speced in DESIGN.md (≤120ms fill) · 📳 add `HapticFeedback.selectionClick()` on check | The tap is the single most frequent action in the app. A light tick confirms the tap registered without looking — matches how a physical checkbox or light switch feels, and lets a user checking items off while their eyes are on the shelf, not the phone. |
| The categorisation settle (add → row slides into its category) | 🎬 already speced (DESIGN.md "the one authored moment") — no haptic, no sound | This is the one moment the app is allowed to be a *little* showy, because it's rare (once per add) and it *is* the product's value proposition made visible. Adding a haptic or sound here would compete with it — the visual settle is the whole point, it doesn't need a second channel reinforcing it. |
| Swipe-to-delete, past threshold | 🎬 already speced (row animates out) · 📳 add a firmer `HapticFeedback.mediumImpact()` right at the commit threshold (not on every pixel of swipe) | Swipe-to-delete is destructive and irreversible-*feeling* even though Undo exists. A distinct "point of no return" tap at the threshold — different in weight from the check's light tick — tells the thumb it crossed the line without needing to look at the red background. Matches iOS Mail / Gmail swipe conventions users already know. |
| Swipe-to-delete, toast with Undo appears | 🔊 no · 📳 no (the delete impact above already covered it) · 🎬 already speced (180ms rise) | Double-signalling the same delete with a second haptic on the toast would feel like stutter, not confirmation. One clear tap per action. |
| Struck-through toggle (single tap "noted") | 📳 add a very light `HapticFeedback.selectionClick()`, same as the checkbox | It's a peer state change to checking, same frequency-tier — should feel like the same *class* of action, not a heavier or lighter one, so the amber strike doesn't read as more/less significant than it visually is. |
| Category header appearing (new group forms) | 🎬 already speced (fades in) · no haptic/sound | It's a side-effect of the add, not a user action — nothing to confirm. A haptic here would fire on every single add, several times a shopping trip, and would desensitise the checkbox tick right next to it. |
| "Sorting…" quiet label (slow-categorisation fallback) | no animation beyond the label itself (maybe a slow, subtle opacity pulse, ≥1.5s cycle) · no haptic/sound | DESIGN.md is explicit this must never read as a blocking spinner. Any pulse must be slow enough to disappear into "ambient," not fast enough to read as "loading." |
| Reorder drag (long-press item, drag to new position) | ✅ `HapticFeedback.lightImpact()` on drag start already implemented (`shopping_list_page.dart:1092`) · 🎬 lift shadow + `1.03` scale already speced | Confirms the drag actually started — important because a long-press has no other feedback until the row visibly lifts. Already correct; don't add a second haptic per row crossed during drag, that would turn a calm reorder into a buzzing scroll. |
| Reorder drop (release) | 📳 add a single light tick on release/settle | A quiet bookend to the pickup tick — tells the thumb the item has landed without needing to watch the row settle. Keep it lighter than the pickup tick, not equal or heavier. |
| Quantity stepper (+/− on an item, if present) | 📳 `HapticFeedback.selectionClick()` per tap, same tier as checkbox | Same logic as checkbox: rapid, frequent, eyes-elsewhere interaction. |
| Pull-to-refresh (if/when sync is enabled for a shared list) | 🎬 standard platform refresh spinner only · 📳 one light tick at the release-to-trigger threshold | Matches system conventions (Gmail, most Android list views) users already have muscle memory for — no bespoke effect needed. |

**Where not to add, on this screen specifically:**
- No sound of any kind on this screen, full stop — not on check, not on
  delete, not on add. A user standing in a shop aisle checking off milk does
  not want their phone to chime. This is the single highest-traffic screen
  in the app and the one most likely to be used in a public, low-attention
  context; any sound here is a liability, not a delight.
- No animation on plain list scrolling beyond the OS default — momentum
  scrolling is already a solved, expected interaction; a custom parallax or
  bounce effect would just be latency the user feels while scanning for an
  item.
- No haptic on the category header itself, or on a checked item moving down
  into the "checked" section — both are consequences of an action already
  confirmed at its source (the checkbox tap); a second buzz for the same
  tap reads as a bug, not reinforcement.

---

## 2. Add-item bar (bottom of Shopping List)

| Element | Recommendation | Why |
|---|---|---|
| Submit (return key / tap the add button) | 🎬 the settle above covers this · 📳 none beyond what's already on the checkbox-tier controls — a light tick on submit is acceptable but optional | Adding is already visually confirmed instantly (item appears at full opacity, per DESIGN.md) — a haptic is a nice-to-have here, not load-bearing, since the eye is already on the field. If added, keep it identical in weight to the checkbox tick so the whole "quick, frequent action" family feels consistent. |
| Empty submit (user taps add with no text) | no animation, no haptic | Nothing happened; there's nothing to confirm. A shake-to-reject animation (common on login forms) would be over-designed for a shopping list — a no-op should just be a no-op. |
| Voice input to the add bar, if ever added | out of scope for this audit — flag for a dedicated pass when/if built | Not implemented today per the architecture notes; don't speculatively design its feedback now. |

---

## 3. Lists Home (`lists_home_page.dart`)

A lighter-traffic screen than the Shopping List itself (opened once per
session, not dozens of times), so slightly more room for a moment of
personality without it becoming noise — but still an "Operate" surface per
DESIGN.md, not an "Experience" one.

| Element | Recommendation | Why |
|---|---|---|
| List reorder (drag a list card) | ✅ haptic already implemented (`lists_home_page.dart:717`, `:1165`) | Already matches the Shopping List reorder pattern — consistent. |
| Create new list (via sheet) | 🎬 the new card animates into place in the list (short, 150–250ms per DESIGN.md's "short" tier) · 📳 light tick on confirm | Confirms the list now exists without the user having to visually hunt for it in the grid/list — same logic as the categorisation settle, scaled down. |
| Delete a list (confirm dialog → confirm) | 📳 `HapticFeedback.mediumImpact()` on confirm, matching the swipe-delete weight on the Shopping List | Consistency: "delete," anywhere in the app, should feel like the same class of commitment. |
| Duplicate list (`duplicate_list_sheet.dart`) | 🎬 short slide/fade of the new duplicate into the list · no haptic beyond the sheet's own confirm tap | It's a copy, not a destructive or high-stakes action — treat with the same light touch as list creation, not a stronger one. |
| Swipe between lists / tab switching, if present | none beyond OS default | Same reasoning as list-screen scrolling — don't invent bespoke motion for a solved interaction. |

---

## 4. Root shell / bottom navigation (`root_shell_page.dart`)

| Element | Recommendation | Why |
|---|---|---|
| Tab switch (List / Fridge / Recipes / Settings) | 🎬 keep the existing `IndexedStack` instant switch, no transition animation · 📳 none | A bottom-nav tab switch is a wayfinding action, not a state change worth confirming — every major app (Gmail, Maps, the OS itself) treats this as instant. Adding a slide/fade here would make basic navigation feel *slower*, working against "operate," and haptic-on-every-tab-tap would be one of the most frequent taps in the app, guaranteeing it turns into unwanted buzzing within a day of use. |
| Navigating into a sub-page (e.g. Lists Home → Shopping List) covering the shell full-screen | 🎬 standard platform push transition (already Flutter default) · no haptic | Same logic — this is wayfinding, and platform-standard push/pop transitions are exactly what a "calm, not showy" app should use. Don't replace them with a custom transition. |
| "Coming soon" tap on Fridge/Recipes placeholder tabs | no animation, no haptic, no sound | These are inert placeholders. Any feedback here risks implying more functionality exists than does — the honest response to a not-yet-built feature is nothing happening, not a manufactured moment. |

---

## 5. Sheets — Edit Item, Edit List, Category management, Duplicate List

| Element | Recommendation | Why |
|---|---|---|
| Sheet open/close | 🎬 already speced in DESIGN.md (250–400ms "medium" tier, upward shadow) · no haptic on open | The visual rise is already the confirmation that the sheet opened — a haptic here would double up on something the eye already caught, since the user just tapped the thing that opened it. |
| Destructive control *inside* a sheet (e.g. "Delete list" confirm button in Edit List Sheet) | 📳 `HapticFeedback.mediumImpact()`, same weight as list/item delete elsewhere | Consistency again: delete should feel identical wherever it's triggered from. |
| Category drag-to-reorder inside management page | ✅ haptic already implemented (`category_management_page.dart:662`) | Matches pattern established elsewhere. |
| Category colour/icon picker (if present) | 📳 light `selectionClick()` per option tap | Same tier as any other quick, frequent single-tap selection (checkbox, quantity stepper) — keeps the haptic vocabulary small and consistent rather than inventing a new weight per screen. |
| Form validation error (e.g. empty list name on save) | 🎬 a brief, subtle shake or red-outline flash on the offending field (≤200ms) · 📳 none | The error needs a visual anchor so the user knows *which* field is wrong without reading an error toast first — but it's a correction nudge, not an achievement or a destructive action, so no haptic. Adding a haptic to every validation miss risks feeling punitive on a form the user is already frustrated with. |

---

## 6. Empty states, first-run, onboarding

DESIGN.md explicitly marks these as the one place the app shifts from
"Operate" to "Experience" — the display face and generous space are allowed
to carry a moment. This is where the more expressive end of the animation
budget belongs, though still not sound.

| Element | Recommendation | Why |
|---|---|---|
| Empty shopping list ("Nothing to grab.") | 🎬 a single gentle fade/rise-in of the display headline on first appearance (one-time per view, ≤400ms) · no haptic, no sound | This is the one screen DESIGN.md names as allowed to have personality — a quiet, one-shot entrance suits "calm" without becoming a loading-screen-style loop. It must not repeat or loop; a static empty state that animates every time the user glances at it would read as broken, not delightful. |
| First-run / onboarding sequence (if one exists or is added) | 🎬 measured, one-time step transitions (the "medium" 250–400ms tier) · 📳 one light tick on completing the final step | A first-run flow is seen exactly once (or rarely) per install, so it can afford slightly more choreography than the daily-use screens — but "measured" still means DESIGN.md's duration ceiling applies; this is not the place for a splashy multi-second brand moment either, since the goal is still "get me to my list," not a marketing intro. |

---

## 7. Alexa connect flow (`alexa_connect_flow.dart`, `alexa_troubleshooting_page.dart`)

A flow the user is actively anxious about ("is this working?") — motion and
haptics here should reduce uncertainty, not add flourish.

| Element | Recommendation | Why |
|---|---|---|
| "Check connection" tap → polling state | 🎬 a calm indeterminate progress indicator only (no bespoke animation) · no haptic while polling | The user is waiting on a network round-trip they can't see; over-animating the wait implies more is happening than a poll request. Keep it boring and legible. |
| Poll succeeds → "Connected" | 🎬 a clear, one-time success state transition (check icon fade/scale in, ≤250ms) · 📳 a single `HapticFeedback.mediumImpact()` (this is a genuine milestone — the whole point of the flow) | This is a rare, high-stakes success the user has been actively waiting for, sometimes after retrying — it deserves a distinctly more confident confirmation than a routine checkbox tick. This is one of the few places in the app where a *stronger* haptic than the checkbox tier is justified precisely because it's rare. |
| Poll fails → pushed into Troubleshooting | 🎬 standard push transition only · no haptic | The push-to-troubleshooting *is* the feedback (the failure state is inherently visible) — a haptic here would land as a "penalty buzz" for something not the user's fault (Alexa app setup can legitimately take a few minutes to propagate). Piling a negative-feeling haptic on top of an already-anxious moment works against the user, not for them. |
| "Try again" tap | none beyond the same polling treatment above | Reuse the exact same feedback vocabulary as the first check — a different treatment on retry would suggest retry is a different, riskier action than it is. |
| Offline / no network detected (`ConnectivityService`) | 🎬 the existing muted "No network connection" caption + `Icons.cloud_off` glyph fade in, no attention-grabbing motion · no haptic, no sound | Per CLAUDE.md's standing rule, connectivity failures must fail gracefully and quietly — this is explicitly a "background graceful fail" case, so it should read as calm information, not an alert. A haptic or sound on going offline would treat a common, expected condition (phone in a shop with bad signal) as an alarm. |

---

## 8. Settings (`settings_page.dart`)

A low-frequency, low-stakes "Operate" surface — mostly toggles and
navigation rows.

| Element | Recommendation | Why |
|---|---|---|
| Toggle switches (e.g. analytics consent) | 📳 `HapticFeedback.selectionClick()`, matching the platform's own switch feedback convention | Users expect a toggle to have a tactile click on Android already (many OEM keyboards/switches do); matching it keeps Settings feeling native rather than under- or over-built relative to the OS. |
| Navigating into a settings sub-page | 🎬 standard push transition only, no haptic | Same wayfinding logic as root-shell navigation — a settings row tap is not an achievement or a destructive act. |
| Sign out | 📳 light tick only (not the medium-impact "delete" weight) | Sign-out is reversible and low-stakes compared to deleting a list — using the strong delete haptic here would miscalibrate its perceived severity. |

---

## Cross-cutting rules

**Haptic vocabulary — keep it to three weights, used consistently everywhere:**
1. **Light / `selectionClick()`** — frequent, reversible, low-stakes taps:
   checkbox, strike toggle, quantity stepper, toggle switches, reorder
   drop, category picker options.
2. **Medium / `mediumImpact()`** — destructive or highly deliberate
   commitments: delete (item swipe, list delete, sheet delete confirm).
3. **Reserved-strong / `heavyImpact()`** — the Alexa "Connected" success
   only. Deliberately a distinct API call from tier 2, not just a
   heavier-sounding label on the same `mediumImpact()` — flagged in
   implementation review (2026-09-18) that describing this tier as
   "stronger than checkbox-tier" while leaving it on the same call as
   delete would make it haptically indistinguishable from a routine
   delete confirm, undermining the entire point of reserving it. Don't
   spend `heavyImpact()` anywhere else, or it stops feeling special.

Never invent a fourth weight or a screen-specific one-off — the whole point
of a haptic vocabulary is that the *hand* learns it, not the eye.

**Sound — default off across the entire app**, with no exceptions
recommended in this pass. If the user later wants an optional sound theme
(some to-do apps ship a satisfying "check-off" chime as an opt-in), it must
ship behind its own settings toggle, off by default, never assumed — this
app's context (in-store, one-handed, often in a queue or a quiet aisle)
makes ambient sound a liability far more often than a delight, unlike a
home-only habit-tracker where sound is low-risk.

**Where not to add motion, anywhere in the app, as a general rule:**
- Anything on plain scroll (list, settings, category list) — platform
  scroll physics are already correct and expected; a custom bounce/parallax
  only adds perceived latency to a "glanced at" screen.
- Anything that repeats or loops on a static, already-settled state (a
  breathing empty-state illustration, a pulsing icon with no pending
  operation behind it) — DESIGN.md's "no page-load choreography" rule
  extends to "no idle choreography" too; motion should always mean
  something changed or is changing, never just be present as texture.
- Anything on the bottom-nav tab bar beyond the current instant
  `IndexedStack` swap — it's the single most-tapped chrome element in the
  session and the fastest way to make "operate" feel like "wait."
- A second effect confirming the same action twice (e.g. a toast *and* a
  haptic *and* a sound all for one checkbox tap) — per action, pick exactly
  one channel unless the action is rare and high-stakes (the Alexa
  "Connected" moment is the sanctioned exception).

## Accessibility

All of the above must respect the OS reduce-motion setting per DESIGN.md
(animations collapse to instant/fade) and the OS haptic/vibration setting
(if the user has disabled system haptics, `HapticFeedback` calls already
no-op correctly on Android — no extra guard needed, but don't add a
redundant in-app haptics toggle that fights the OS-level one unless a future
spec calls for it).
