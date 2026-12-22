# Premium / paywall — delivery plan

Single source of truth for the long-running `feature/premium` branch. Written to be fed to **one fresh agent per session, run one at a time, in order**. Each phase below is a self-contained brief: an agent that reads only "Rules for every session" and its own phase section has everything it needs.

## How to start a session

Paste exactly this, changing only the phase id:

> Read `docs/premium-delivery-plan.md`. Execute **phase P2 only** and nothing else. Follow "Rules for every session". Stop at the end of the phase and report.

The maintainer checks each phase before triggering the next. Never start a phase whose "Depends on" phases are not marked `done` in the status table.

## Rules for every session

**Session hygiene**
1. One phase per session. Do not start, prepare or "quickly fix" anything belonging to another phase. If you find something out of scope, add one line to your log entry under "Found, not fixed" and move on.
2. Start by reading, in this order: these rules and your phase brief, `CLAUDE.md`, `CONTEXT.md`, `DESIGN.md` (before any UI), `.specify/memory/constitution.md` (Principles IV and V). Read other files only when the brief points at them or a task needs them. Do not re-read a file you already read.
3. Send large reads (Stitch HTML, big pages, long issue threads) to a subagent that returns a short digest, so the main context stays small.
4. Verify before you rely on anything this file says about code: names and paths were true on 2026-10-09 and may have moved.
5. End the session by (a) updating the status table and writing the log entry, (b) reporting to the maintainer what to look at and what was **not** verified. Do not continue into the next phase even if context remains.
6. **Tick as you go.** Each phase has Scope and Acceptance checkboxes. Change `- [ ]` to `- [x]` in this file the moment an item is finished (Scope) or proven (Acceptance), and commit that edit with the work. Never tick an item you did not demonstrate; leave it `- [ ]` and list it under "Not verified" in your log entry. If you deliberately skip or change an item, leave it unticked and write `(skipped: reason)` or `(changed: how)` on the same line. A phase may be marked `done` in the status table only when every box is ticked or carries such a note.

**Git (non-negotiable)**
- Long-running branch: `feature/premium`. **Never merge `feature/premium` (or any phase branch) into `main`, and never open a PR to `main`: only the maintainer does that.** Pushing `feature/premium` and phase branches to `origin` is fine. Keep `feature/premium` up to date by merging `origin/main` into it (never the other way round) whenever `main` moves, because `main` is being released and gets bug fixes. No version bump, no deploy to dev/prod, no Terraform/AWS commands. Installing a debug build on the maintainer's phone is fine when they ask, against the dev API only.
- Start: `git checkout feature/premium && git status` must be clean. Then `git checkout -b premium/<phase-id>-<slug>`.
- Commit each logical unit as you go (one task or red-green-refactor cycle). End every commit message with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- Finish: when every check below is green, `git checkout feature/premium && git merge --no-ff premium/<phase-id>-<slug>`. Leave the phase branch in place. The maintainer then checks the result and may ask for fixes on top.

**Engineering rules (from CLAUDE.md and the constitution)**
- Test-first: write the failing test, see it fail, then implement. New pages and services need a test before implementation.
- Use the ubiquitous language in `CONTEXT.md` (Shopping List, Item, Category, Categorisation, Strike-through, Delete). Strike-through = still on the list, not collected. "Checked" = collected.
- Pages in `lib/pages` hold UI state only; logic and persistence go in `lib/services`, wired through `AppServices` (constructor injection, **no** state-management or DI package). Give every new service a test-only override parameter on `AppServices`, like `entitlementService`.
- Every paid capability goes through `EntitlementService.has(Feature)` (constitution Principle V). Premium features are online features: if the server cannot be reached they show a plain message with a retry, never a broken screen. The free Shopping List must keep working fully offline.
- All new code must tolerate a slow or missing connection and fail gracefully. Any new `catch` that swallows a non-connectivity error reports it with `ErrorReporter` (`report(error, stack, 'area.action')`). Never report `SocketException`, `TimeoutException`, `HandshakeException` or `HttpException` (connectivity failures).
- UI: follow `DESIGN.md` and the existing `lib/design/` components and tokens (`context.fmColors`). Wrap a new page in `Theme(data: FmAppTheme.of(...))` like the existing pages. 48dp minimum tap targets. If a Stitch design exists for the screen, build from its **HTML** (fetch via the Stitch MCP), not just the screenshot.
- YAGNI: no dependency without a present need. Say so in your report if you add one, and ask first when the brief says to.
- Format at the repo's width: `dart format -l 120 <files>` (the default 80 reflows whole files).
- Do not edit the `+N` build number or bump the version name (this branch is never released from).

**Testing and verification (run at the end of every phase)**
- `flutter test` from `src/FoodManager.Flutter` — all green. Baseline at the end of P1: **708 passing**.
- `flutter analyze --no-fatal-infos` — no new issues. Baseline: **41 infos**, all pre-existing (vendored `third_party/onnxruntime`, widgetbook imports).
- `dotnet test FoodManager.slnx` — baseline on the maintainer's machine: **128 of 432 fail** because DynamoDB Local is not running (`DynamoDbTestFixture` connection refused). A phase must add no new failures beyond that baseline; report the exact counts you saw. If a phase changes .NET code, also run its new tests in isolation (`--filter`) so they are proven independent of DynamoDB Local.
- Emulator suites (`integration_test/`) are required only if the phase touches categorisation, the Alexa/voice path, sync or the Alexa connect flow; otherwise state "not run, not touched". CI does not run them.
- **Show it on the emulator** at the end of any phase with UI (the maintainer will ask). Never touch the connected physical phone: always `adb -s emulator-5554`.
  - Boot without wiping: `powershell -NoProfile -Command "Start-Process \"$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe\" -ArgumentList '-avd FoodManager_API35'"`, then wait for `adb -e shell getprop sys.boot_completed` to return 1. Do **not** use `deploy/run.ps1` (it wipes data).
  - Build and install: `flutter build apk --debug --flavor dev --dart-define=API_BASE_URL=https://10.0.2.2:5001`, then `adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-dev-debug.apk`, then `adb -s emulator-5554 shell monkey -p com.humpopgaming.foodmanager -c android.intent.category.LAUNCHER 1`.
  - Screenshot: `adb -s emulator-5554 exec-out screencap -p > <scratchpad>/x.png`. The screen is 1080x2400; nav bar taps are at y=2204 (My Lists x=112, Meal Planner x=405, Recipes x=675, Settings x=945).
  - Reset to the free state without losing lists: `adb -s emulator-5554 shell am force-stop com.humpopgaming.foodmanager`, then `adb -s emulator-5554 shell "run-as com.humpopgaming.foodmanager sed -i '/premium_until/d' shared_prefs/FlutterSharedPreferences.xml"`.
- **Dev and prod are separate.** Never point any build, script or test at the prod API (`imdefmjo6a…`) or its data. The emulator build above uses a local address on purpose.

**Hand-off discipline**
- If you are blocked on a decision only the maintainer can make (an account, a product choice, a missing design), stop, say what you need, and do not guess.
- Say "done" only if every item in the phase's Acceptance list was demonstrated (test, emulator, or both) and say which. Anything not demonstrated is listed as not verified.

## What already exists (P0–P1, `done`)

- Constitution v2.3.0, Principle V (Premium features are online and gated).
- `lib/services/entitlement_service.dart`: `Feature { adFree, moreIcons, listPrediction, recipes, mealPlanner }`, `EntitlementService.has(Feature)`, `isPremiumListenable`, `purchase()`, `restore()`, the `PurchaseProvider` seam and `StubPurchaseProvider` (grants 365 days; **must be replaced in P7**), cached expiry in `SettingsService` (`premium_until`). Available as `services.entitlementService`; overridable with `AppServices(entitlementService: …)`.
- `lib/pages/paywall_page.dart` ("Go Premium": Subscribe, Restore purchase), `lib/design/premium/house_ad_banner.dart` (house ad above the nav for free users), the Settings "Go Premium / Premium active" card, and `GoPremiumButton` on the Meal Planner and Recipes placeholder tabs (`lib/pages/coming_soon_page.dart`).
- Bottom nav: My Lists / Meal Planner / Recipes / Settings (`lib/pages/root_shell_page.dart`). Meal Planner and Recipes are "on its way" placeholders (`meal_planner_page.dart`, `recipes_page.dart`) that take an `entitlement` argument.
- `RELEASE-CHECKLIST.md` §7 is the pre-release list for this branch: add any new pre-release item there in the same change.

## Decisions already made (do not re-open)

- One annual subscription "Premium" unlocks every paid feature and removes ads.
- Server and client are built together, locally. Nothing is deployed or pushed.
- Real AdMob and Play Billing come last (P7) and need the maintainer's accounts.
- Fridge & Pantry (#78) was **dropped** on 2026-10-09: do not build it, and do not build "Cook with what I have".
- Premium features need a connection; the free Shopping List stays offline-first.
- Recipes: no sharing at all (no share switch, public recipes or household sharing), no scan-from-photo in v1, favourites are personal, two tabs (My recipes is the default when the user has any, otherwise Browse; adding is a **+** on My recipes). We store facts plus a link only (title, ingredients, times, servings, source site, URL, tags), never the method text from other sites. **Changed 2026-10-19 (maintainer):** the method is shown on demand: tapping "Show directions" fetches it from the source page, shows it credited and linked, and discards it (nothing stored or sent through our servers). Import from website (a pasted URL saved to the user's own My recipes) stays in P4e. **Changed 2026-10-22 (maintainer):** an import now also keeps the **method** (as numbered steps in the recipe's own method field) and a **link to the page's picture** (shown from the source site, never copied or stored by us), because users expect an imported recipe to be complete. The legal view on this is a pre-release item (RELEASE-CHECKLIST §7).
- A global "I usually cook for N" setting (default 2) is shared by Recipes and the Meal Planner.
- Where the Meal Planner adds to a list: strike-through means still to buy; only checked items are collected.

## Status table

Update your phase's row at the end of the session (`todo` → `done`, with the date and merge commit).

| Id | Phase | Issue | Depends on | Status |
|----|-------|-------|-----------|--------|
| P0 | Branch, constitution, checklist | | | done 2026-10-09 |
| P1 | Paywall foundation, house ad, Go Premium tabs | #74 (part 1) | P0 | done 2026-10-09 |
| P2 | More icons and colours | #79 | P1 | done 2026-10-09 |
| P3 | List prediction | #77 | P1 | done 2026-10-14, merged into `feature/premium` 2026-10-16 |
| P4a | Recipes: model, servings setting, Browse and detail with scaling (fake data) | #76 | P1 | done 2026-10-19 (branch `premium/p4a-recipes-browse`, merged into `feature/premium`) |
| P4b | Recipes: My recipes, New recipe form, favourites (local store) | #76 | P4a | done 2026-10-20 (branch `premium/p4b-my-recipes`, photo skipped) |
| P4c | Recipes: server API, account storage, account deletion, client HTTP service | #76 | P4b | done 2026-10-20 (branch `premium/p4c-recipes-server`, merged into `feature/premium`) |
| P4d | Recipes: scraper tool and recipe index seed | #76 | P4c | built 2026-10-21 (branch `premium/p4d-recipe-scraper`, merged into `feature/premium`); **parked 2026-10-21** (no catalogue, see P4f), kept and tested |
| P4f | Recipes: no catalogue, My recipes only | #76 | P4b | done 2026-10-21 (branch `premium/p4f-no-browse`, merged into `feature/premium`) |
| P4e | Recipes: Import from website (on the phone), Add to list | #76 | P4b, P4f | done 2026-10-22 (branch `premium/p4e-import-add-to-list`, merged into `feature/premium`) |
| P4g | Recipes: import also keeps the method and picture link | #76 | P4e | done 2026-10-22 (branch `premium/p4g-import-method-image`, merged into `feature/premium`) |
| P4h | Recipes: Favourites and category filter row on My recipes (like the Shopping List), user-made categories | #76 | P4g | done 2026-10-22 (branch `premium/p4h-recipe-filters`, merged into `feature/premium`) |
| P5 | ~~Fridge & Pantry~~ | #78 | | dropped |
| P6a | Meal Planner: wizard, filters, generate from My recipes, regenerate, reject | #75 | P4f | done 2026-10-22 (branch `premium/p6a-meal-planner`, merged into `feature/premium`) |
| P6b | Meal Planner: Plans and Planner tabs, calendar, weekly menus | #75 | P6a | done 2026-10-22 (same branch) |
| P6c | Meal Planner: add to shopping list, quantity summing, list picker | #75 | P6b, P4e | done 2026-10-22 (same branch) |
| P6d | Paywall: a carousel slide per paid feature (real screenshots), then "How your free trial works" (14 days, £25 a year) | #74 | P6c | done 2026-10-26 (branch `premium/p6d-paywall-carousel`, merged into `feature/premium`) |
| P7 | Real ads and Play Billing | #74 (part 2) | all | todo (needs maintainer accounts) |

Recommended order: P2, P3, P4a, P4b, P4c, P4d (parked), P4f, P4e, P6a, P6b, P6c, P7. P2 and P3 do not depend on the rest and could be swapped or moved.

---

## P2 — More icons and colours (#79)

**Goal.** Free users keep today's small icon and colour choices; Premium unlocks the full set (more icons and colours for categories, and colours for lists).

**Read first.** `gh issue view 79`. `lib/design/lists/customize_category_sheet.dart` (header comment, `_iconCatalog`, `fmCustomizeCategoryPickerIconCount = 12`; icons are stored and drawn as plain emoji strings on `Category.icon`), `lib/design/tokens/category_swatches.dart` (capped at 6 by issue #45), `lib/design/tokens/list_swatches.dart` (capped by issue #26), `lib/design/lists/edit_list_sheet.dart`. Issues #44, #45, #26, #69, #27 and #28 (`gh issue view`) explain why the pickers were capped; the dormant catalog and swatches still exist in code.

**Design input.** Stitch project `5506409629029201803` ("Food manager"). Sheets: "100 Vibrant Food Illustrations Reference Sheet" (screen `3186913f061340ab9547adce030a430a`), "100 Category Customization Icons Design Sheet" (`083f304d951a4e0b882a8f7f00406e95`), "100 Category Customization Icons - Sheet 2" (`e666e9f078854863a108191fceefcb74`), and the "Customize Category Sheet" screen (`51e3b17aa09f4abe9ea3a0ada75ae1ec`). The maintainer said the **Vibrant Food Illustrations sheet is the source of the extra icons**. Fetch with the Stitch MCP (`get_screen`) and delegate reading the HTML and image to a subagent.

**Decision to settle first (ask the maintainer if the sheet does not settle it).** The sheet's illustrations are images or SVG, but `Category.icon` stores an emoji string today. Choose one and say which: (a) bundle the illustrations as assets keyed by a stable id stored in `Category.icon`, with emoji still valid for old data; or (b) keep emoji and only unlock the dormant catalog. Whatever you choose must keep every existing saved category rendering unchanged and sync-safe (the server and other devices store the same string).

**Scope** (tick each box when its work is done and tested):
- [x] Premium-gated: the extra icons (illustration set, plus the dormant emoji catalog if kept), the extra category swatches, and extra list colours. Free keeps exactly today's 12 icons, 6 category swatches and current list swatches.
- [x] A free user can still **see** locked options (greyed with a small lock) and tapping one opens the paywall. (changed: maintainer preferred hiding them behind a "More colours" / "More icons" button that opens the paywall) A downgraded or expired user keeps the icons and colours already chosen (never strip data); they just cannot pick locked ones.
- [x] Fix #69 if it is in the way: the icon grid is a fixed 208px box sized for 12 icons and must grow for the larger set.
- Out of scope: new `Category` fields, and server changes (if the string format forces one, stop and ask).

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] Free: picker capacity unchanged; locked options visible and open the paywall.
- [x] Premium: all icons and colours selectable, saved, shown on the list, round-trip through JSON storage, and survive a shared-list sync payload. (changed: the sync payload carries only category names, never icon or colour, so there is nothing to survive; JSON round-trip is tested)
- [x] Existing categories and the seed categories render identically before and after.
- [x] Widget tests for the free and premium picker states; a model test for any new stored format; a regression test that an old emoji icon still renders.

**Verify.** Standard checks (see "Testing and verification"; record the counts in the log). Emulator: show the free picker, the paywall from a locked tap, then the premium picker. Emulator suites are not needed unless you touched sync models, in which case run the sync suite.

---

## P3 — List prediction (#77)

**Goal.** While typing a new Item, suggest items the user usually buys, based on their own history. Premium only. Fully on-device: no network, no server.

**Read first.** `gh issue view 77`. `lib/design/lists/add_item_bar.dart` (`FmAddItemBar`), `lib/pages/shopping_list_page.dart` (how an Item is added and Categorised), `lib/services/shopping_list_repository.dart`, `lib/services/ai_categorization_service.dart` and `correction_service.dart` (a suggestion must still be Categorised, and the correction flow must be undisturbed), `lib/services/onboarding_milestone_tracker.dart` (an existing counter pattern), `lib/services/json_store.dart`.

**Questions to settle with the maintainer before coding (one short message).** What counts as history (every add, or only Items later checked off), how many suggestions and where they show (chips above the keyboard or a dropdown), and how habit is ranked. Propose defaults: frequency weighted by recency, drawn from adds across all the user's local lists, top 5 chips under the add bar, prefix-matched as they type; with no text typed, show habitual Items not currently on the list.

**Scope** (tick each box when its work is done and tested):
- [x] A new service, for example `lib/services/purchase_history_service.dart`, storing counts and last-added dates by normalised Item name, persisted with `JsonStore` (check whether a bundled seed asset and a `pubspec.yaml` asset entry are required, as for the other stores). Record on add, never on Delete.
- [x] Gate on `Feature.listPrediction`. Free users see nothing new in the add bar.
- [x] Suggestions must not include Items already on the list. Tapping one adds the Item exactly like typing it, including Categorisation.
- [x] Privacy: history stays on the device and goes in no analytics event and no sync payload. If account deletion clears local data (`account_deletion_service.dart`), clear this too. (account deletion keeps all local lists by design, so it clears no local data and this history stays too; `PurchaseHistoryService.clear()` exists but nothing calls it)
- Out of scope: server-side or cross-device history.

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] Ranking tested with a fake clock.
- [x] Prefix matching.
- [x] Excludes Items already on the list.
- [x] Premium-only.
- [x] The add bar is unchanged for free users (test).
- [x] Works with no connection. (demonstrated by construction: no network code in the path, and every test runs with no network)
- [x] Persists across restart.

**Verify.** Standard checks (see "Testing and verification"; record the counts in the log). This touches the add-Item path, so run the categorisation `integration_test/` suites on the emulator if you change how Items reach `AiCategorizationService`; otherwise state "not run, not touched".

---

## P4a — Recipes: model, servings, Browse and detail with fake data (#76)

**Goal.** The Recipes tab, for Premium users, shows a Browse list and a recipe detail page with scaled ingredients, backed by a fake data source behind an interface, so the UI is complete before any server exists.

**Read first.** `gh issue view 76` **including the 2026-10-08 "Decisions" comment**, which supersedes the issue body where they differ. Constitution Principle V. `lib/pages/recipes_page.dart`, `lib/pages/coming_soon_page.dart`.

**Design input.** Stitch screen "Recipes - Sprout Market", id `e8d66553147646c49c054e6860dca41f` (project `5506409629029201803`). Fetch its HTML and screenshot via the Stitch MCP (in a subagent) and build from the HTML. Where the design shows things the decisions removed (sharing, likes ranking, scan from photo), follow the decisions and note it.

**Scope** (tick each box when its work is done and tested):
- [x] `lib/models/recipe.dart`: `Recipe` (id, title, imageUrl?, prepMinutes?, cookMinutes?, servings, ingredients [quantity, unit, name], tags, sourceName?, sourceUrl?, method as free text only for the user's own recipes, notes), with JSON round-trip tests. Indexed recipes carry facts plus a link only.
- [x] `lib/services/recipe_service.dart` (interface) and `fake_recipe_source.dart` (fake, 25 fixtures): an interface (for example `RecipeSource`) with `search(query, filters, page)` and `get(id)`, plus a `FakeRecipeSource` serving at least 20 varied fixture recipes so paging and filters can be exercised. P4c's HTTP client implements this same interface.
- [x] "I usually cook for N" setting (default 2) in `SettingsService`, shown in Settings. (changed: the Settings card is shown to Premium users only, like Smart suggestions, since free users have no recipes)
- [x] Browse tab: lazy-loaded paged list, search bar (title and ingredients), and a filter bar with two groups (Main ingredient = any of the selected; Diet = every selected must match). Filters persist on the device and are obvious when on ("2 filters on · Clear", a count badge, and an empty state naming the filters with "Clear filters"). Row: picture (placeholder if absent), name, prep time, cook time, favourite heart (inert until P4b).
- [x] Detail page: image on top, then details; ingredients scaled to N with a stepper; a banner "Scaled for 4 · original serves 2"; scaled amounts visibly marked; one-tap Reset to original; sensible rounding (never "0.333 cups"); and a **View method on [site]** button that opens `sourceUrl` in an in-app browser tab (`url_launcher` is already a dependency; use its in-app mode).
- [x] Offline: a plain message with retry. Ingredients and scaling still work for a recipe that is already open.
- [x] Gate the whole tab on `Feature.recipes`; free users keep the existing "Go Premium" placeholder.
- [x] Tabs are **My recipes** and **Browse**. Build the tab bar now, with My recipes showing an empty state until P4b. My recipes is the default only when the user has recipes, otherwise Browse.

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] Models tested (JSON, scaling and rounding, filter semantics).
- [x] Paging tested with the fake.
- [x] Filters persist across restart and are visibly on. (restart simulated in a widget test over the same stored preferences)
- [x] Offline message and retry.
- [x] Free users still see the upsell.
- [x] A new user lands on Browse.

**Verify.** Standard checks (see "Testing and verification"; record the counts in the log). Emulator screenshots: Browse, filters on, the empty-filter state, detail with scaling, and offline (`adb -s emulator-5554 shell cmd connectivity airplane-mode enable`).

---

## P4b — Recipes: My recipes, New recipe form, favourites (local store) (#76)

**Goal.** A Premium user can create their own recipe, see it under My recipes, edit and delete it, and favourite recipes. Storage is behind an interface with a local implementation now; P4c swaps in account storage.

**Read first.** The #76 decisions comment (New recipe form, Storage, signed-out behaviour). P4a's `Recipe` model and `RecipeSource`.

**Scope** (tick each box when its work is done and tested):
- [x] `lib/services/my_recipes_repository.dart`: an interface plus a local JSON implementation (`JsonStore`), covering own recipes and favourite ids.
- [x] **+** button on My recipes opens a menu: **New recipe**, and **Import from website** shown but disabled ("Coming soon") until P4e.
- [x] New recipe form: required title, servings and ingredients; optional photo, prep and cook time, method (free text), tags, notes, source URL. Ingredients are quantity / unit / name rows with name autocomplete (reuse seed Item names where useful); pasting a block of lines splits into rows. A preview-then-confirm step before saving is required by the issue. (skipped: photo, see the Photo item)
- [x] Favourite heart works on Browse rows and detail; My recipes can show favourites. (done early on 2026-10-19 at the maintainer's request, as a local JSON store; signed-out gating added in P4b)
- [x] Signed-out users can browse, but saving and favouriting show a short explanation and route to the existing sign-in page (`SignInPage`, which now offers every method, not only Google); no new auth built.
- [ ] (skipped: no picker plugin is a dependency, asked the maintainer) Photo: use a picker plugin only if one is already a dependency; otherwise **ask** before adding one.

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] Form validation tests.
- [x] Paste-to-rows splitting tested.
- [x] Own recipes and favourites persist across restart.
- [x] Signed-out gating explains and routes to sign-in.
- [x] Free users cannot reach any of it.

**Verify.** Standard checks (see "Testing and verification"; record the counts in the log). Emulator walkthrough: create, preview, save, edit, favourite.

---

## P4c — Recipes: server API, account storage, account deletion, client HTTP service (#76)

**Goal.** The recipe index, the user's own recipes and favourites live on the server, and the app uses them. Built and tested **locally only**. No Terraform apply, no deploy.

**Read first.** `CLAUDE.md` Architecture (API, DynamoDB single table, session-token auth); `specs/013-aws-infra-migration/data-model.md` (key schema); `src/FoodManager.Api/Controllers/UserAccountsController.cs` and `HouseholdItemsController.cs` (auth and error patterns); `src/FoodManager.Api/Services/DynamoDb*Repository.cs` and `I*Repository.cs` (repository pattern with local and `DynamoDb*` implementations selected by `Storage:Backend`); `tests/FoodManager.Api.Tests/*ContractTests.cs` (contract tests run against both backends); `lib/services/household_repository.dart` and `events_client.dart` (client HTTP and session-token pattern); `lib/services/account_deletion_service.dart`.

**Scope** (tick each box when its work is done and tested):
- [x] Server: a `RecipesController` with search (text on title and ingredients, filters, paging; pick a sensible default order and document it), get-by-id, and authenticated create/read/update/delete of the caller's own recipes plus favourites. A repository interface with a local implementation and a DynamoDB implementation, with contract tests running against both.
- [x] Search algorithm: start simple (case-insensitive token match on title and ingredient names, prefix allowed). **Record the limit in RELEASE-CHECKLIST §7**: DynamoDB cannot do efficient ad-hoc text search, so choosing an index or search service is a pre-release decision for the maintainer. Do not add a search dependency now.
- [x] Account deletion removes the user's recipes and favourites on the server, and the client clears local copies. Extend the existing deletion tests.
- [x] Privacy: log nothing from recipe content to CloudWatch; follow the sanitising rules of `ErrorReportingService`.
- [x] Client: `HttpRecipeSource` implementing P4a's interface and an HTTP implementation of P4b's repository, using the existing base URL and session token. Offline or timeout produces the plain "can't reach recipes" state with retry. Switch `AppServices` to the HTTP implementations, keeping the fakes as test overrides.
- [x] Terraform: write any needed table index or route changes **as files only** in `infra/`, and list "apply by hand" in RELEASE-CHECKLIST §7. Do not run terraform. (changed: none needed: the index and each account's recipes live in the existing single table under new key prefixes with no new GSI, and the API Gateway `$default` route already forwards every path; noted in RELEASE-CHECKLIST §7)

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] New .NET tests pass with `--filter` (and against DynamoDB Local if available).
- [x] Client service tests with a fake HTTP server.
- [x] Account deletion covers recipes.
- [x] The P4a and P4b tests still pass against the fakes.

**Verify.** Standard checks (see "Testing and verification"; record the counts in the log). Run the API locally (`dotnet run` in `src/FoodManager.Api`, default `Storage:Backend`) and drive it from the emulator build via `https://10.0.2.2:5001`; show Browse populated from the local server. State plainly that none of it is deployed.

---

## P4d — Recipes: scraper tool and recipe index seed (#76)

**Goal.** A tool the maintainer runs to build the curated recipe index. Facts plus a link only.

**Read first.** #76 decisions comment ("Source of recipes"). `tools/categorization/README.md` for the house style of one-off, non-shipping tooling.

**Scope** (tick each box when its work is done and tested):
- [x] A new tool under `tools/recipe-scraper/` (use a language the repo already uses for tooling, and justify the choice in its README). It reads the **schema.org `Recipe`** JSON-LD from a list of URLs, **honours robots.txt**, rate-limits, sends an identifying User-Agent, and writes normalised records (title, ingredients as quantity/unit/name where parseable, prep and cook times, servings, source site name, URL, tags, image URL). It must **not** store the method or instruction text.
- [x] A seed-list file format for URLs, and a loader that puts the output into the local API (P4c). Seed with a small sample chosen by the maintainer: **ask which sites to use and do not bulk-scrape third-party sites in this session**. (changed: format (`seed-urls.example.txt`) and loader done and shown working on a local fixture site; the sample from real sites is not run because the maintainer is still choosing the sites)
- [x] Parser tests on saved HTML fixtures, including pages with no Recipe data, malformed JSON-LD, and robots-disallowed paths.
- [x] README: how to run, a legal note ("not legal advice; check each site's terms and robots.txt before running"), and add the legal review to RELEASE-CHECKLIST §7 if it is not already there.

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] Parser tests pass on fixtures.
- [x] Robots.txt disallow is respected (tested).
- [x] No instruction text appears in the output (tested).
- [x] A documented command produces a seed file that the local API serves to the app. (shown through the API the app calls, from a local fixture site; not looked at in the app on the emulator)

**Verify.** Standard checks for anything else touched, plus the tool's own tests.

---

## P4e — Recipes: Import from website, Add to list (#76)

**Goal.** (1) Paste a recipe URL and review and edit the extracted recipe before saving. (2) One tap turns a recipe into Shopping List Items.

**Read first.** #76 decisions comment ("Add to list", "Import from website"). P4b's form and P4d's schema.org parser (reuse its logic; do not duplicate it).

**Scope** (tick each box when its work is done and tested):
- [x] Import: paste a URL; the **server** fetches and extracts (so robots, User-Agent and safety logic live in one place) through an authenticated, rate-limited endpoint that returns a draft recipe and **never stores the page**. It fills P4b's form for review and keeps ingredients, times, servings, title and link only. (changed 2026-10-21 by the maintainer: the **phone** fetches and extracts, like "Show directions", so there is no server endpoint, no server cost and no server-side request forgery risk; robots.txt, the User-Agent, https-only, size and redirect limits live in `HttpPageFetcher`) Handle each failure with a plain message: not a recipe page, blocked or disallowed, timeout or offline. **SSRF protection is mandatory** on the server fetch (block private, loopback and link-local addresses; limit redirects and response size; allow http and https only) and must have tests.
- [x] Add to list: a checklist of the recipe's ingredients, all ticked by default (no pantry feature exists); Items already on the chosen list are skipped and labelled "Already on your list"; amounts go in as text notes with **no summing** in v1; the list is the user's default list if set, otherwise ask. (changed 2026-10-22: the list chosen last time; else the Alexa-connected list; else the only list; with several lists and none chosen, ask once and remember; Change in the sheet. Amounts are the Item's note, scaled to the servings shown.) New Items go through the normal add path so they are Categorised. If a "default list" concept does not exist yet, ask the maintainer rather than inventing one. P6c needs it too, so record the decision in the log.
- [x] Enable the **Import from website** entry in P4b's **+** menu.

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] Importer tests with fixtures plus SSRF tests. (changed: parser and importer tests with fixtures; there is no server fetch, so no SSRF surface)
- [x] The client handles every failure state. (widget tests for each; the "no recipe found" and write-it-yourself path also on the emulator)
- [x] Add-to-list skips duplicates, keeps amounts as notes, Categorises, and works against a shared list (household sync records are enqueued as for any add).

**Verify.** Standard checks (see "Testing and verification"; record the counts in the log). Run the categorisation and sync `integration_test/` suites on the emulator if you changed those paths; otherwise state "not run, not touched".

---

## P6a — Meal Planner: wizard, filters, generate, regenerate, reject (#75)

**Goal.** A first-run configuration wizard, saved filters, and meal suggestions the user can accept, regenerate or reject.

**Read first.** `gh issue view 75` (its requirements list is authoritative; the #76 decisions comment wins where they overlap, for example servings). P4a–P4c outputs: `Recipe`, `RecipeSource`, "I usually cook for N".

**Design input.** Stitch screen "Weekly Meal Planner - Sprout Market", id `e0488e5d005649159bccdd430edac543` (project `5506409629029201803`). Fetch its HTML and screenshot via the Stitch MCP in a subagent. The issue says a row shows `{day} {recipe name} {♻️} {❤️}` and "must align with the design". The design shows a "Fridge & Pantry" button and pantry coverage chips: **omit them** (feature dropped).

**Scope** (tick each box when its work is done and tested):
- [x] Wizard shown the first time: meal type (family favourites, high protein, quick and easy, healthy comfort, and so on), intolerances, number of people (defaulting to "I usually cook for N"), excluded foods, number of days, and which meals (breakfast, lunch, dinner). Saved, then shown at the top of the page as an editable filter list; editing a filter changes the configuration.
- [x] Suggestion generation from the recipe index by tags, filters and exclusions: a server endpoint (extend P4c's API) returning distinct suggestions. A fun loading component with changing text while generating. (changed: from the user's own recipes and favourites, on the phone, since there is no recipe index (P4f); no server endpoint for generation; the loading component is done)
- [x] Row actions: regenerate (♻️) — a suggestion regenerated away must not reappear for that day within the session; after **3 rejections** of the same recipe show the "never show this again" popup (fun copy); favourite (❤️).
- [x] A context-menu item opens the **excluded recipes** page: search bar, lazy loaded.
- [x] Accepting the plan stores it locally and to the account; populating the calendar is P6b. (changed: stored on the account only, as one planner document (`GET`/`PUT /users/me/planner`); no local copy, since Premium features are online)
- [x] Gate on `Feature.mealPlanner`; offline shows a plain message and retry.

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] Wizard persistence.
- [x] Regeneration never repeats within the session (tested).
- [x] The 3-rejection popup and exclusion list (tested).
- [x] The loading state. (tested; not seen on the emulator)
- [x] Free users see the upsell.
- [x] The offline message.

**Verify.** Standard checks (see "Testing and verification"; record the counts in the log). Emulator walkthrough: wizard, generate, regenerate, reject three times, exclusions page.

---

## P6b — Meal Planner: Plans and Planner tabs, calendar, weekly menus (#75)

**Goal.** Turn an accepted plan into a calendar, and support reusable weekly menus.

**Scope** (tick each box when its work is done and tested):
- [x] Two tabs, "Planner" and "Plans". Plans is the default after the first completed wizard.
- [x] On accept, ask for the start date (default tomorrow) and populate the calendar for the chosen days. A day can hold several meals; never overwrite existing days, but warn ("Mon, Tue already have dinner suggestions planned", actions Okay / Stop).
- [x] Plans page: dates across the top on a 7-day basis with a date picker opening when the range is tapped; a row per day with breakfast, lunch and dinner each in their own row.
- [x] A user can mark a planned week as a **weekly menu**; once any exist, the Planner offers "use a weekly menu" or "new plan".
- [x] Persist to the account through the API (extend P4c's server work). A local cache for offline reading is optional: **ask** before adding it, since premium features are online. (done as the planner document endpoints; no local cache added, so asking is still open)

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] Overlap warning.
- [x] Multiple meals per day.
- [x] Weekly menu save and reuse.
- [x] Date range selection.
- [x] Persistence across restart and across a second sign-in (API test).

**Verify.** Standard checks (see "Testing and verification"; record the counts in the log). Emulator walkthrough including the overlap warning.

---

## P6c — Meal Planner: add to shopping list, quantity summing, list picker (#75)

**Goal.** Once Items are in the planner, offer to add all ingredients to a Shopping List with consolidated quantities.

**Scope** (tick each box when its work is done and tested):
- [x] After a plan or weekly menu is added, show the "add to shopping list" popup. No: nothing is added. Yes: add, **consolidating duplicates and summing quantities** (three recipes needing 1 kg chicken become one entry "3 kg chicken"). This needs a quantity and unit parser that handles compatible units (g/kg, ml/l) and falls back safely for incompatible or missing units (keep both amounts in the note rather than guess).
- [x] An Item already on the list has its quantity **increased** (the user has bananas and recipes need 6: existing plus 6); show a message that existing quantities will be updated. An Item with no quantity counts as 1.
- [x] List picker defaults per the issue: a list connected to a smart device (voice-designated list); otherwise the only list; otherwise the only list that has Items. The user can change it.
- [x] After adding, ask whether to make that list the default; the choice is changeable from a context-menu option. If P4e already introduced "default list", reuse it and read its log entry. (changed: the P4e rule is reused: the list is remembered when the user picks it, and Change in the sheet picks another; no separate question afterwards)
- [x] Items go through the normal add path (Categorised, household sync enqueued for shared lists). A checked (collected) Item is not incremented; add a new Item instead.

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [x] Summing and unit tests including conversions and fallbacks.
- [x] Each picker default rule tested.
- [x] Existing-Item increment.
- [x] Works for shared lists.
- [x] A failed add never leaves a half-added list from the user's point of view.

**Verify.** Standard checks, plus the categorisation and sync `integration_test/` suites on the emulator (this phase writes Items in bulk): run them, or state exactly which were not run and why.

---

## P6d — Paywall carousel and trial screen (#74)

**Goal.** Raise the chance a free user starts the trial: one carousel slide per paid feature, each a real screenshot or two with a title that sells the benefit, then a "How your free trial works" screen. Design source: the Stitch project's "Behind paywall" (carousel) and "How your free trial works" screens, restyled to `DESIGN.md` (Stitch's blue-green palette, Fridge & Pantry and Apple wording are not carried over).

**Decisions (maintainer, 2026-10-26).** 14-day free trial, then £25 a year. Carousel, Continue, then the trial screen holds Start trial and Restore. Real emulator screenshots. Five slides, one per `Feature`, headlines drafted by the agent.

**Scope** (tick each box when its work is done and tested):
- [x] `PaywallPage` is the carousel (page dots, close, docked price card, Continue); `PaywallTrialPage` is the timeline, included list, price, Start trial and Restore. Failed purchase or restore keeps the page open with the offline message.
- [x] `paywallSlides`: one slide per `Feature`, enforced by a test so a new Feature cannot ship without one.
- [x] `PaywallOffer` (trial days, price) on `EntitlementService`; P7 replaces `PaywallOffer.standard` with Play's own terms.
- [x] Real screenshots in `assets/paywall/`, from a repeatable emulator capture (`integration_test/paywall_screenshots_test.dart`, not part of any suite; steps in `integration_test/README.md`).

**Acceptance.**
- [x] Widget tests: every slide, swipe, close, Continue, back, start (success, cancelled, failed), restore (none, success), a missing screenshot never breaks a slide.
- [x] Shown on the emulator with the real screenshots; the maintainer approved the look (2026-10-26).

**Verify.** Standard checks. No server change; no emulator suite is touched (the capture test is not a suite).

---

## P7 — Real ads and Play Billing (#74 part 2)

**Goal.** Replace the house ad and `StubPurchaseProvider` with the real thing. **Do not start without the maintainer supplying:** an AdMob app id and banner unit id, the Play subscription product id and base plan, and a decision on server-side receipt validation.

**Supplied so far (2026-10-27).** These ids are public (they ship inside the app):
- AdMob app id (`Food Manager`, Android): `ca-app-pub-4858044288211740~6299001722`
- AdMob banner unit id (`shopping-list-banner`): `ca-app-pub-4858044288211740/8625782167`
- AdMob payment profile is not complete yet. Apps stay "in review" and real ads may not serve until it is done. The maintainer must finish it before release.
- Play subscription: **not created yet, blocked.** Play Console says "upload a new APK", because it only allows subscriptions once an uploaded build declares the billing permission, and no build does (no `in_app_purchase` dependency yet). Agreed plan: product id `premium`, name "Food Manager Premium", one yearly base plan at £25 with a 14-day free trial (matches `PaywallOffer.standard`).
- Server-side receipt validation: not decided yet.

**Unblocking the Play subscription (in order).**
1. Maintainer: merge **PR #95** (`chore/add-billing-library` → `main`): it adds the `in_app_purchase` dependency (which puts `com.android.vending.BILLING` in the merged manifest) and bumps the version, and nothing uses it yet. Checks green; the APK's billing permission was confirmed with `aapt`.
2. Maintainer: let **Deploy to Dev** upload that build to the closed testing track. Paused until GitHub Actions minutes reset at the start of November 2026 (free-plan limit reached in October).
3. Maintainer: once Play has processed the build, go to Play Console → Food Manager → Monetize with Play → Products → Subscriptions → **Create subscription** and create the subscription and base plan above. Then decide on server-side validation, and P7 can start.

**Read first.** `gh issue view 74`; `lib/services/entitlement_service.dart`, `lib/design/premium/house_ad_banner.dart`, `lib/pages/root_shell_page.dart`; `docs/google-play/`; `RELEASE-CHECKLIST.md` §3, §4, §7.

**Scope** (tick each box when its work is done and tested):
- [ ] A `PlayBillingPurchaseProvider` implementing `PurchaseProvider` (the `in_app_purchase` plugin; annual subscription; restore; handle pending, cancelled and refunded). Validating the purchase token on the server with the Play Developer API is the safe design; do it only if the maintainer chooses it (it needs a service-account secret). The entitlement cache stays local.
- [ ] A `google_mobile_ads` banner for free users where the house ad is today. Use Google's **test ad unit ids** in dev builds and the real id only through build config. Wire the UMP consent flow and keep the analytics and ads disclosure honest. Keep the house ad as the fallback when an ad fails to load or the user is offline.
- [ ] Remove the stub from production wiring, with a test that fails if a release build can resolve `StubPurchaseProvider`.
- [ ] Update RELEASE-CHECKLIST §3, §4 and §7: Data safety form (ads, purchases), privacy policy, subscription listing and pricing, and `app-ads.txt` if required.

**Acceptance** (tick a box only after it is demonstrated by a test or on the emulator, and say which in the log):
- [ ] Purchase, cancel, restore and expiry behaviours tested with fakes and, with the maintainer, on the closed testing track using a licence-tester account.
- [ ] Ads load with test ids and fall back to the house ad offline.

**Verify.** Standard checks; list the maintainer-run steps explicitly in the report.

---

## Log

Append one entry per finished session, newest last, about 10 lines each.

```
### <phase id> — <date>
Branch / merge commit:
Boxes ticked / total (Scope, Acceptance):
Done:
Not verified / not run (and why):
Found, not fixed (out of scope):
Decisions made (so later phases can rely on them):
Test counts (flutter / dotnet / analyze):
```

### P0–P1 — 2026-10-09
Branches `premium/00-foundation-docs`, `01-paywall-foundation`, `01b-tab-upsell`, `01c-go-premium-label`, all merged into `feature/premium`.
Done: see "What already exists".
Not verified / not run: the emulator `integration_test/` suites (not touched); 127 of the 128 .NET failures were not individually inspected (one was traced to DynamoDB Local not running).
Decisions made: the entitlement is cached locally with its expiry so paying users never see ads offline; every paid feature is unlocked by the single subscription; the tab upsell button and the Settings card read "Go Premium", while the house ad strip reads "Remove ads".
Test counts: flutter 708 pass; analyze 41 infos (pre-existing).

### P2 — 2026-10-09
Branch `premium/p2-more-icons-colours` (289ec7b) merged into `feature/premium`; follow-up commits for the upsell chip directly on `feature/premium` (7291fc9, dda0ceb, b8b7891, 7113b84).
Boxes ticked / total: Scope 3/3, Acceptance 4/4 (one with a `changed:` note).
Done: category picker (12 free emoji, 36 Premium; 6 free swatches, 12 Premium) and Edit List colours (6 free background + White/Black accents, 6 Premium) gated on `Feature.moreIcons`. Free users do not see Premium options at all: a Quick-suggestions-sized chip ("🎨 +N More" for colours, "✨ +N More" for icons; Edit List: Background row only) opens the paywall instead, styled after the Stitch Edit List Sheet (changed from the first version, which showed dimmed locked tiles); subscribing there unlocks the open sheet in place. A saved Premium icon or colour stays visible, selected and saved after a lapse. Icon grid grows with the catalog (#69).
Not verified / not run: on the emulator the final chip version was shown in the free state for both sheets; the paywall from the chip and the unlocked states were shown only with earlier versions (locked tiles / first button), the final chip's unlock flow only through widget tests. The chip is 28dp tall like Quick suggestions, below the 48dp tap-target rule (maintainer asked for that size). Emulator `integration_test/` suites not run, not touched (no sync or categorisation code changed). Tests for the sheets were written after the implementation, not before (departure from test-first).
Found, not fixed: none.
Decisions made: (b) emoji only, no SVG illustrations and no new dependency (the 100 Vibrant Food Illustrations are inline SVGs and the app has no SVG renderer; adding `flutter_svg` was declined). Category.icon and colour stay plain strings, so storage and the server are unchanged; the sync payload carries only category names. Lists have no icon picker any more (letter badges), so only list colours are gated. Premium ids live in `fmPremiumCategorySwatches` / `fmPremiumListSwatches`; by-id lookups resolve both.
Test counts: flutter 726 pass; dotnet 128 failed / 304 passed (same 128 as baseline, DynamoDB Local not running; no .NET code touched); analyze 41 infos (unchanged).

### P3 — 2026-10-14
Branch `premium/p3-list-prediction` (built in its own worktree, `C:\repos\food-manager-premium`, because another agent was using the main checkout). **Not yet merged into `feature/premium`**: the maintainer asked me not to interfere with the other work, so the merge is left to them (`git merge --no-ff premium/p3-list-prediction` on `feature/premium`).
Boxes ticked / total: Scope 4/4, Acceptance 7/7 (one with a `demonstrated by construction` note).
Done: `PurchaseHistoryService` (every add, all local lists; per Item a count, last-add time and a score that halves every 30 days; at most 300 Items; corrupt file recovers to empty), a chip row in `FmAddItemBar` (one horizontally scrolling row above the field, 48dp tap targets, empty = no row at all), page wiring in `ShoppingListPage`, and a Premium-only "Smart suggestions" card in Settings (on/off switch, plus 0 to 10 stepper, default 5).
Not verified / not run: not shown on the emulator (the other agent may be using it; the plan asks for a walkthrough, so please ask for one or run it). No emulator `integration_test/` suites: the Item still reaches `AiCategorizationService` exactly as before, so not touched. `dotnet test` not run: no .NET code touched.
Found, not fixed: none.
Decisions made: history is recorded for every add whether or not the user is Premium (so subscribing gives instant suggestions) but only while the "Suggest items as I type" switch is on; switching it off stops recording and hides the chips and the count stepper. An empty field shows only habitual Items (added 2+ times); typing shows any match, names starting with the text first, then names with a word starting with it. Chips sit above the field, not below, because below is the keyboard; they show only while the field is focused. Tapping a chip adds with the current quantity and counts as a button add for `item_added`. Account deletion keeps local lists by design, so it clears no history either; `clear()` exists unused (YAGNI: no UI). Added `JsonStore.overwrite` for recovering an unparseable file.
Test counts: flutter 758 pass (726 + 32 new); dotnet not run; analyze 41 infos (unchanged).

### P4a — 2026-10-19
Branch `premium/p4a-recipes-browse`, merged `--no-ff` into `feature/premium` (merge commit is the tip of `feature/premium`).
Boxes ticked / total: Scope 8/8 (one with a `changed:` note), Acceptance 6/6 (one with a note).
Done: `Recipe`/`RecipeIngredient` model (JSON round trip, `method` only for own recipes), kitchen-fraction scaling and rounding (`formatQuantity`: "⅓ cup" never "0.333", whole numbers from 10, steps of 5 from 100), `RecipeFilters` (main ingredient = any, diet = all, groups ANDed, persisted as `recipe_filters`), `RecipeSource` interface plus `FakeRecipeSource` (25 made-up fixtures, word-prefix search over titles and ingredients, paging, an `unavailable` switch), "I usually cook for N" (default 2, 1 to 12, `cook_for_count`) with a Premium-only Settings card, and the Recipes tab: My recipes / Browse switch (lands on Browse unless `hasOwnRecipes`), search (300 ms debounce), two chip rows, "N filters on · Clear" summary with a count badge, lazy paging, a no-results state naming the filters with "Clear filters", an offline state with Retry (and an in-place retry if a later page fails), and a detail page with a stepper, "Scaled for N · original serves M" banner, marked scaled amounts, Reset to original, and **View method on [site]** in the in-app browser. Free users still see the upsell and never touch the source.
Not verified / not run: **not shown on the emulator.** `FoodManager_API35` was started (not wiped) but adb kept it `offline` for over 20 minutes, so none of the plan's emulator screenshots (Browse, filters on, empty-filter state, detail with scaling, airplane-mode offline) were taken; the debug dev APK did build. Everything above is demonstrated by widget and unit tests only. The physical phone was not touched. Emulator `integration_test/` suites not run, not touched. `dotnet test` not run, no .NET code touched. Pictures were never exercised (all fixtures have no image, so only the placeholder path ran); the network image path has an error fallback but is untested.
Found, not fixed: none. The Stitch Recipes screen has no detail page, so the detail layout is my own from the same tokens. The Stitch screen shows pantry chips, "Add missing to list", a share button and Import/New menu; all omitted (dropped or later phases).
Decisions made: Stitch's Plus Jakarta palette was not copied; the app's existing `FmColorScheme` tokens were used, so the screen matches the rest of the app. Browse is a list of compact rows, not Stitch's large image cards (the brief asks only for picture, name, prep, cook, heart). The favourite heart is a disabled `IconButton` until P4b. The cook-for count is read when a recipe is opened; the stepper on the detail page is per visit and not saved. `RecipesPage` takes `source`, `settings`, `hasOwnRecipes`, `openUrl` and `onError`; P4b should feed `hasOwnRecipes` from its store. `AppServices.recipeSource` is the P4c swap point and defaults to the fake (checklist item added in §7). Search tokens match the start of any word in the title or an ingredient name.
Test counts: flutter 1070 pass (the plan's last recorded count was 758 after P3; this phase added about 80 tests, and I did not account for the rest of the difference, likely main merged in since); dotnet not run; analyze 41 infos (unchanged).

### P4a follow-up — 2026-10-19 (maintainer feedback after trying it on the phone)
Branch `premium/p4a-feedback-fixes`, merged into `feature/premium`.
Done: (1) **Favourites pulled forward from P4b**: the heart works on Browse rows, the recipe page and My recipes. `MyRecipesRepository` keeps a copy of each favourite's facts (no method text) in `my_recipes.json`, so favourites open with no connection; a failed save leaves the heart as it was and tells the user. A user with favourites lands on My recipes, otherwise Browse. The filled heart is `primary` green, not red: DESIGN.md reserves the clay red for Delete. (2) **Scaling audit and fixes.** The arithmetic was already right (linear: amount x wanted / original). The display had bugs, now fixed and tested: "2 cup" / "1 tins" (units now pluralise: 2 cups, 4 tins, 3 bunches), metric amounts could show fractions ("¼ kg") and now switch between g/kg and ml/l with no fractions, fractions had no ⅜/⅝ so ⅓ could be 20% off (now never more than about 15%, the limit of kitchen fractions), and fixture units were embedded in ingredient names. A note ("add less, then taste; cooking times and pan size may change") appears when a recipe is scaled to double or more, or half or less.
Not changed, needs a decision: **salt, spices and raising agents do not scale in a straight line.** Sources suggest about 75 to 85 percent of the straight amount above 2x, plus less liquid in a big pot. The app shows the straight amount and the note; it does not shrink those amounts, because that needs a guess from the ingredient name. Also **method text**: the "facts plus a link only" decision stands; the maintainer asked why the method is not shown. Not changed, see the chat for the options.
Not verified: not seen on the phone or emulator yet at the time of writing (see below if updated). Signed-out favouriting does not yet route to sign-in (P4b decision), and account deletion does not yet clear local favourites (P4c).
Test counts: flutter 1097 pass; dotnet not run, no .NET touched; analyze 41 infos (unchanged).

### P4a follow-up 2 — 2026-10-19 (directions on demand, option B)
Branch `premium/p4a-directions-on-demand`, merged into `feature/premium`.
Done: **Show directions** on the recipe page. Tapping fetches the source page **from the phone itself** (no recipe page passes through our servers, so no server SSRF surface, and nothing is stored), reads the schema.org `Recipe` JSON-LD (`recipeInstructions`: strings, `HowToStep`, `HowToSection`, `@graph`), and shows numbered steps (section names as headings) under "Directions", credited "From {site}, shown here at your request", with "Open the full recipe on {site}" always available. `HttpDirectionsFetcher` is a careful guest: reads robots.txt first (RFC 9309: groups merged, longest rule wins, 4xx = allowed, 5xx or unreachable = do not fetch; re-checked on every redirect hop; cached per site), identifies itself (`FoodManagerApp/0.1 (Android; fetched at a user's request)`), https only, at most 3 redirects, 3 MB cap, 15 s timeout, HTML only, no cookies. Failures are plain: no connection gives a message and "Try again"; a site that disallows or refuses says so and offers the link; a page with no directions says so. When the ingredient amounts are scaled, the directions say their amounts are for the original recipe. Checked once against the real BBC Good Food page used as the example (7 steps, matching the Just the Recipe app). One fixture (`fx26`, Best Yorkshire puddings) links to that real page so the flow can be tried; the other fixtures' links are placeholders and say "couldn't find the directions".
Not verified: not seen on the phone yet when written; one live fetch of one page was done from the dev machine, no other sites were tried (selectors differ per site, so P4d should test a sample of sites). No legal sign-off: see the new RELEASE-CHECKLIST §7 items.
Test counts: flutter 1145 pass; analyze 41 infos (unchanged); dotnet not run, no .NET touched.

### P4a follow-up 3 - 2026-10-19 (source link)
Branch premium/p4a-source-link, merged into feature/premium. The bottom "Open the full recipe on {site}" button is gone. The recipe page now shows the name, prep and cook time, then the source as a clickable link showing the site address (leading www. dropped, e.g. bbcgoodfood.com) that opens the original in the in-app browser. The link stays when directions fail. Test counts: flutter 1148 pass; analyze 41 infos (unchanged). Not seen on the phone when written.

### P4b — 2026-10-20
Branch `premium/p4b-my-recipes` (merge into `feature/premium` pending the maintainer's check).
Boxes ticked / total: Scope 5/6 (photo skipped: no picker plugin is a dependency, asked the maintainer), Acceptance 5/5.
Done: own recipes in `MyRecipesRepository` (`own`, `saveOwn`, `deleteOwn`, `isOwn`, `hasAny`; an edit also updates the favourite copy and a delete removes it; one JSON file keeps `favourites` and `own` side by side). `lib/models/ingredient_parser.dart` (a pasted line becomes amount / unit / name, fractions and unicode fractions, bullets stripped) and `lib/models/recipe_draft.dart` (the form rules: name, servings 1 to 24 and at least one ingredient required, whole-minute times, web-address source link, tags). `RecipeFormPage` (New and Edit: ingredient rows with name suggestions from the seed grocery names, "Paste a list", Preview then Save, a failed save keeps the user on the preview with a message and a report). The **+** on My recipes opens a menu with New recipe and a disabled "Import from website - Coming soon". The recipe page shows an own recipe's method and notes, with an Edit / Delete menu (delete asks first). `RecipeAccountGate`: saving a recipe or adding a favourite while signed out explains in a dialog and routes to the existing `SignInPage`; browsing and removing a favourite never ask. The Recipes tab opens on My recipes when the user has any own recipe or favourite.
Not verified / not run: **not shown on the emulator or phone** (tests only). Emulator `integration_test/` suites not run, not touched. `dotnet test` not run, no .NET touched. Signed-out gating was tested with a fake gate; the real `AuthService` / `SignInPage` hand-off in `root_shell_page.dart` was not exercised.
Found, not fixed: favourites made before this phase are not re-checked against sign-in (only new adds are gated).
Decisions made: no photo field (no picker dependency; asked, see RELEASE-CHECKLIST §7). Servings a new recipe starts at come from "I usually cook for N". An own recipe that is also a favourite is listed once, under My recipes. When an own recipe has method text it is shown instead of the "Show directions" fetch. Own recipes are device-only until P4c.
Test counts: flutter 1210 pass; analyze 41 infos (unchanged); dotnet not run, no .NET touched.
### P4c — 2026-10-20
Branch `premium/p4c-recipes-server`, merged `--no-ff` into `feature/premium`. Nothing deployed, no Terraform run.
Boxes ticked / total: Scope 6/6, Acceptance 4/4.
Done: **Server.** `Recipe`/`RecipeIngredient` models (shared project), `IRecipeRepository` with `SqliteRecipeRepository` (Local) and `DynamoDbRecipeRepository` (curated index in one partition `RECIPEINDEX`; an account's own recipes and favourites under `USER#{id}` with `RECIPEOWN#`/`RECIPEFAV#` keys), and `RecipesController`: public `GET /recipes` (q, main = any, diet = all, page, pageSize up to 50; ordered by title, then id) and `GET /recipes/{id}`; with the session token `GET /users/me/recipes`, `PUT`/`DELETE /users/me/recipes/{id}` (the app chooses the id, so a retry cannot duplicate) and `PUT`/`DELETE /users/me/favourite-recipes/{id}`. Input is validated (id pattern, lengths, servings, http(s) links only) with caps of 500 own recipes and 2000 favourites. Account deletion removes the account's recipes and favourites; account merge moves them (the target's copy wins on a clash). Nothing from recipe content is logged (request logging is off at the Warning level; no API Gateway access log exists). `DevSampleRecipes` seeds 10 made-up recipes in Development only so Browse has data locally. **App.** `RecipeApiClient` (dart:io, 15 s timeout), `HttpRecipeSource` (any failure becomes `RecipeSourceUnavailable`, so the existing "Can't reach recipes" + Retry shows), `HttpMyRecipesRepository` (server first, then a local copy, so a failed save throws and changes nothing; reading is quiet and the copy stays when offline). `AppServices` now uses these by default; the fakes are test overrides only. Signing out or deleting the account clears the device's copy; signing in refreshes it from the account.
Maintainer check (2026-10-20): walked the signed-in flow on the emulator against the local API (sign-in, favourite, New recipe, edit, delete, restore, sign-out, offline, account deletion) and reported it all good; I did not see those runs myself. Earlier, I showed only: on the emulator **Browse against the local API** (10 recipes, in title order) and the **offline state** (API stopped, a filter tapped: "Can't reach recipes" with Retry) were shown. **Not shown on the emulator:** signing in and then saving, editing, deleting or favouriting against the local API, and a second device restoring them; those paths are covered by the server tests and by app tests against a local HTTP server only. Emulator `integration_test/` suites not run, not touched (no categorisation, Alexa, sync or connect-flow code changed). The DynamoDB code ran only against DynamoDB Local, never real AWS. Favourites and own recipes made on the device before this phase (P4a/P4b) are not uploaded: the account's copy replaces the device's on the next refresh.
Found, not fixed: a favourite toggled after the session token was revoked server-side reports a `RecipeApiException(401)` to error reporting and shows the generic "Couldn't save" snackbar rather than asking to sign in again.
Decisions made: search is a word-prefix match over titles and ingredient names, in memory, over the whole index partition (fine for a small curated set; the limit is recorded in RELEASE-CHECKLIST §7). Recipes went into the existing table rather than a new index so no infra change is needed.
Test counts: flutter 1233 pass; analyze 41 infos (unchanged); dotnet 829 pass, 0 fail (DynamoDB Local was running); the recipe tests were also run on their own with `--filter Recipe` (48 pass).
### P4d — 2026-10-21
Branch `premium/p4d-recipe-scraper`, merged `--no-ff` into `feature/premium`. Nothing deployed, no real third-party site fetched.
Boxes ticked / total: Scope 3/4 (the sample from real sites waits on the maintainer's site list), Acceptance 4/4.
Done: `tools/recipe-scraper/` (Python standard library only, nothing to install; Scrapling was considered and rejected, reasons in its README). `python -m recipe_scraper scrape --seeds <urls> --out out.jsonl --contact <email or url>` reads the schema.org `Recipe` JSON-LD of each listed page (plain, in a list, or in an `@graph`; a malformed script is skipped and the rest of the page still counts) and writes facts plus a link only: title, ingredients as quantity / unit / name (a Python port of the app's own ingredient parser), prep and cook time (ISO 8601), servings, source site name, page URL, tags, image link. The method and description are never read or stored. Diet tags appear only when the page declares them, never guessed from the ingredients. `PoliteFetcher`: identifying User-Agent (a contact is required), robots.txt obeyed (including our own name and Crawl-delay; an unreadable robots.txt means do not crawl), at least 5 s between requests to a site, hand-followed redirects with robots.txt re-checked, backs off a site after 401/403/429/503, refuses a seed list over `--max-urls`. `load` posts to a new Development-only `POST /dev/recipes/import` (404 elsewhere; validates with the same rules as the account endpoints, drops any method or notes) and refuses any address that is not localhost, 127.0.0.1, ::1 or 10.0.2.2. The recipe id is a hash of the page address, so re-loading updates rather than duplicates; one recipe per page. `RecipeValidation` was pulled out of `RecipesController` so both endpoints share it.
Verified: 42 Python tests (parser, ingredient lines, no method text in the output, diets never guessed, robots.txt disallow / own-name rule / Crawl-delay / unreadable file, politeness delay, back-off, redirects, loader refusals and batching) and 6 .NET tests for the import endpoint (works in Development; 404 in Production and Staging). A real run of the CLI against a small local fixture site with a robots.txt blocking one path: 6 addresses listed, the blocked one never requested, 3 recipes written, a 404 and a page with no recipe data reported; loading into the local API worked, a load aimed at the dev API's address was refused, and the API served the recipes with no method text. I then removed those 3 test recipes from the local index.
Not verified / not run: **no real recipe site was fetched** (the sites are the maintainer's to choose); the scraped recipes were not looked at in the app on the emulator, only through the API the app calls; behaviour on real pages (odd JSON-LD, sites that render recipes with JavaScript) is untested until the sample run. Emulator `integration_test/` suites not run, not touched.
Found, not fixed: how the real dev and prod indexes get populated is undecided: the Development-only import cannot do it, and there is no public write endpoint by design (RELEASE-CHECKLIST §7). A page listing several recipes keeps only its first.
Decisions made: standard library over Scrapling (its stealth and challenge-bypass features are what a polite crawler should not use, and its robots.txt support is opt-in); one recipe per page; skip a recipe with no servings rather than guess; vegan implies vegetarian and dairy-free, nothing else is inferred.
Test counts: python 42 pass; dotnet 835 pass, 0 fail (DynamoDB Local had stopped overnight with Docker; I started it, as the test script does); flutter not rerun this phase (no Dart touched; last run 1233 pass).
### P4f — 2026-10-21
Branch `premium/p4f-no-browse`, merged `--no-ff` into `feature/premium`.
Decision (maintainer, 2026-10-21): **no recipe catalogue.** A catalogue of other sites' recipes carries too much legal risk (site terms and database rights; the one site we checked, bbcgoodfood.com, forbids commercial use), and licensed recipe APIs cost money the company does not have. Recipes in the app are the user's own: written, and (P4e) imported from a website by the user's own phone, for their own use. The meal planner (P6) therefore plans from the user's own recipes. Plan rows changed accordingly (P4d parked, P4e no longer depends on it, P6a reads My recipes).
Done: `RecipesPage.source` is optional; with none (the app's setting) the Recipes tab shows My recipes only: no My recipes / Browse switch, an empty state that says to write one or bring one in from a website, and a new upsell wording ("Your recipes, in one place"). `RootShellPage` no longer passes a source. Browse, `HttpRecipeSource`, the server search, the scraper and the Development import are **parked, kept and still tested**; passing a source brings Browse back.
Verified: 4 new widget tests for the Browse-less tab (no tab bar, add a first recipe, recipes listed straight away, free user still sees the upsell); the existing Browse tests still pass, since they pass a source.
Not verified / not run: not shown on the emulator this phase (shown with the later phases).
### P4e — 2026-10-22
Branch `premium/p4e-import-add-to-list`, merged `--no-ff` into `feature/premium`.
Decisions (maintainer, 2026-10-21/22): the import runs **on the phone**, not on our server (recommended: no server cost, no server-side fetching to secure, nothing passes through us). **Default list** rule for "Add to shopping list" (also P6c's rule): the list the user chose last time; otherwise the list connected to Alexa; otherwise the only list; with several lists and none chosen, ask once ("Which list should recipes go to?") and remember the answer; "Change" in the sheet picks another and remembers that.
Done: **Import from website.** `PageFetcher` / `HttpPageFetcher` (the careful-guest fetching that "Show directions" already used, moved out and shared: robots.txt for every hop, honest User-Agent, https only, size and redirect limits, never throws), `recipe_jsonld.dart` (the shared schema.org reader), `extractRecipeForImport` (title, servings 1 to 24, prep/cook/total time, ingredients through the same line parser as pasted lists, site name, link; the method and description are never read), `RecipeImporter` (address tidy-up: adds https, upgrades http, drops the fragment, refuses anything else; four named failures), `RecipeImportPage` (paste address with a Paste button, progress, a plain message per failure with Try again or "Write it myself" which opens the form with the link filled in) and a prefilled `RecipeFormPage` with a notice ("Imported from X. Only the ingredients, times and a link are kept"; a note when servings could not be found). Saving keeps facts and a link, never a method. `AppServices.recipeImporter`. **Add to list.** `RecipeToListService` (list choice rule above, "already on your list" matching by name ignoring case, struck-through counts as on the list and collected does not, repeated and over-long names handled, amounts as the Item's note scaled to the servings shown, Categorised through the normal path, shared lists queue their sync records, all-or-nothing with rollback), `RecipeToListSheet` (checklist, all ticked, already-there ones greyed with a label, list row with Change, Add N items, failure message that says nothing was changed), "Add to shopping list" button on the recipe page, `SettingsService` remembers the chosen list. The "Import from website" entry in the + menu is on; the gate dialog wording no longer mentions Browse.
Verified: 53 new tests (parser 10, importer 7, to-list service 15, import page 13, add-to-list sheet 12, app wiring 1) plus the existing directions and robots tests, which still pass after the fetcher move. flutter 1295 pass, analyze 41 infos (unchanged). **On the emulator (against the local API):** the + menu shows Import enabled; a real fetch of example.com (robots.txt read, no recipe found) showed "We couldn't find a recipe on that page" with "Write it myself", which opened the form with the link filled in; I wrote a recipe, signed in with email (code from the dev endpoint), saved it to the account, opened it and used Add to shopping list: "Added 2 items to My List", and the list showed Tomatoes under Produce and Spaghetti with "200 g" as its note.
Not verified / not run: **a successful import from a real recipe site was not tried** (no site chosen, and I did not fetch recipe sites from the emulator); the several-lists chooser, the Alexa-list rule and a shared list were covered by tests, not shown on the emulator. Emulator `integration_test/` categorisation and sync suites were not run, although Add to list writes Items through the normal path (it does not change the categorisation or sync code itself). The emulator has a "Test pasta" recipe and two list Items left from the walkthrough.
Found, not fixed: "Spaghetti" is Categorised as Snacks by the on-device model (the same as typing it; the seed categories have no pasta or dry-goods group).
Test counts: flutter 1295 pass; analyze 41 infos (unchanged); dotnet not run, no .NET touched.
### P6a, P6b, P6c — 2026-10-22
Branch `premium/p6a-meal-planner` (one branch for the three phases, since the maintainer asked for them together and they share the planner document), merged `--no-ff` into `feature/premium`. Nothing deployed, no Terraform run.
Boxes ticked / total: P6a Scope 6/6, Acceptance 6/6; P6b Scope 5/5, Acceptance 5/5; P6c Scope 5/5, Acceptance 5/5 (changes noted on the lines).
Decisions (maintainer): the planner works from the user's **own recipes** (no catalogue, see P4f); plans are kept **on the account**. Mine: the whole planner is one JSON document per account (filters, planned meals, weekly menus, never-show list) that the server stores as opaque text with a revision, so a save from an out-of-date copy is refused (409) and the app loads the newer one instead of overwriting; the picking of meals runs on the phone (instant, no server cost); a recipe fits a meal by its tags (a recipe with no meal tag can be used for lunch and dinner, never breakfast) and an intolerance only matches a recipe the user tagged that way, never guessed from the ingredients.
Done: **Server.** `IPlannerRepository` (SQLite and DynamoDB: item `USER#{id}` / `PLANNER`, revision checked with a condition), `PlannerController` (`GET`/`PUT /users/me/planner`, 128 KB cap, 401 / 400 / 409), account deletion removes the planner, account merge keeps the target's or moves the source's. **App.** `meal_plan.dart` (config, entries by date, weekly menus, excluded recipes; a damaged document still opens), `MealPlanGenerator` (filters, styles favourites / quick / a tag, excluded foods by whole word with plurals, no repeats while there are enough recipes, never the same meal two days running if avoidable), `MealPlannerController` (load states, every change saved to the account first and only then shown, conflict handling, overlap messages, accept from any start date, add dish, remove, weekly menus), `HttpPlannerRepository`. Screens: wizard (meals, days, people defaulting to "I usually cook for", kind of meal, intolerances, foods to leave out), Planner tab (filter chips with an edit menu, a changing "picking your meals" screen, a row per day and meal with Try another and a favourite heart, "never show this again" offered on the third turn-away, Excluded recipes page with search and Allow again, accept with a start date defaulting to tomorrow and a warning that names days that already have that meal: Stop / Okay), Plans tab (a week from any date with a date picker, day strip, breakfast / lunch / dinner each holding several dishes, add dish from your recipes with servings, remove, save the week as a weekly menu and use it again). **Shopping list (P6c).** `shopping_amounts.dart` adds amounts of the same kind (g with kg, ml with l, tsp with tbsp, counts rounded up, same word units) and keeps different kinds side by side in the Item's note instead of guessing; `RecipeToListService.planMany` / `add` sum a whole plan, increase an Item already on the list (no quantity counts as 1; a different kind goes in its note), add a collected Item again as a new one, queue sync records for a shared list, and undo everything if one step fails. The one-recipe "Add to shopping list" now stores quantity and unit too (it used the note before). Shopping List rows show fractional quantities ("Qty 1.5 kg"). The recipe form has one-tap Breakfast / Lunch / Dinner and diet tags; an import takes meal and diet tags only if the page declares them.
Verified: 49 new .NET tests (planner repository contract on both backends, controller, account deletion and merge); app: generator 17, controller 34, planner screens 45, HTTP repository 8, models 8, amounts 17, to-list service 26 (11 new) and sheet 16; flutter 1441 pass, analyze 41 infos (unchanged); dotnet 861 pass, 0 fail (DynamoDB Local running); python 42 pass. **On the emulator against the local API:** the wizard (answers saved), suggestions for "Lunch & Dinner, 3 days, 2 people", accept with the date picker defaulting to tomorrow, the calendar for 22 to 28 Oct with a dot on planned days, the "add the ingredients to a list?" offer, the plan sheet adding six meals of 200 g into "1.2 kg", an Item with no amount left alone ("Already on your list"), and the result "Updated 1 item on My List" with the list showing "200 g + 1.2 kg" in the note of an Item that had a unit-less quantity.
Not verified / not run: on the emulator I did **not** see the "picking your meals" screen (only in tests), the overlap warning, Try another / the never-show offer, Excluded recipes, weekly menus, the week-to-list button on the Plans tab, several lists with Change, the Alexa-connected list rule, or a shared list; all are covered by widget or service tests. Emulator `integration_test/` categorisation and sync suites were **not run**, although a plan's shopping writes and updates Items through the normal path. The DynamoDB planner code has only run against DynamoDB Local. A second device picking up a plan was tested through the repository and the 409 path, not on two real devices. No local copy of the plan is kept for offline viewing (Premium features are online; ask before adding one).
Found, not fixed: the filter chips on the Planner tab use the default outlined chip look (the choice chips use the app's green pills). Many own recipes are needed before the planner has variety: with one recipe every meal is that recipe. A weekly menu stores recipe ids and titles, so deleting a recipe leaves a "No longer in your recipes" row.
Decisions made: one JSON document per account rather than several endpoints (small, simple, one revision to check); suggestions are made on the phone from the user's own recipes and favourites; the list rule from P4e is reused (last chosen, else the Alexa list, else the only list, else ask once) and the "ask whether to make this the default list" step was dropped because the choice is already remembered when it is made.
Test counts: flutter 1441 pass; analyze 41 infos (unchanged); dotnet 861 pass, 0 fail; python 42 pass.
### P4g — 2026-10-22 (maintainer request: import the method and picture too)
Branch `premium/p4g-import-method-image` (from `feature/premium`), merged `--no-ff` into `feature/premium` after the maintainer tried it on the emulator and approved.
Decision (maintainer, 2026-10-22): an imported recipe keeps the **method** and the **picture**, reversing "facts plus a link only" for imports. Mine: the picture is kept as a **link** to the source site's image (shown with `Image.network`, placeholder if it cannot load), not downloaded, because no image storage or picker exists; the method is saved into the recipe's existing `method` field, which the server already accepted for own recipes (20,000 characters), so **no server change**.
Done: `directionStepsOf` (the directions reader, now reusable per recipe), `ImportedRecipe.method` (numbered steps, section names as lines, numbering runs across sections, cut at a whole step under the server's cap) and `ImportedRecipe.imageUrl` (a string, list or ImageObject; resolved against the page, made https, dropped if not a web address or over 2000 characters), `validateRecipeDraft(imageUrl:)`, the form keeps the picture link through preview and save (and edits), and the import notice now says what was imported.
Verified: 6 new tests (parser 3 including picture shapes, draft 1, import page 3 replacing the old "never the method" test); flutter 1447 pass, analyze 41 infos (unchanged). Shown on the emulator against the local API: see the chat.
Not verified / not run: no real recipe site was imported in tests (fixtures only); the picture shown from a real site depends on that site allowing hotlinking; emulator `integration_test/` suites not run, not touched. No legal sign-off: see the checklist.
Found, not fixed: a recipe's own **method text may now be copied from another site into the user's account**, which is a stronger position than "shown on demand"; a per-site block list may be needed if a site complains.
Test counts: flutter 1447 pass; analyze 41 infos (unchanged); dotnet not run, no .NET touched.
### P4h — 2026-10-22 (maintainer request: Favourites filter, and recipes grouped by category)
Branch `premium/p4h-recipe-filters` (from `feature/premium`), merged `--no-ff` into `feature/premium` after the maintainer tried it on the emulator and approved.
Decisions (maintainer, 2026-10-22): a Favourites filter; recipes grouped as Main, Sides, Desserts and so on; users can make their own categories and tag recipes with them; the filters on the recipe page must conform to the Shopping List's. A recipe can be in **several** categories (asked, answered). A first version (a chip per tag in use, meal and diet included) was rejected as confusing and replaced.
Mine: a recipe category is a **tag** (its name) on the recipe, so there is **no new recipe field and no server change**; the category list (name and emoji) is on the **device** (`SharedPreferences` key `recipe_categories`), starting from Main, Sides, Desserts, Starters, Snacks, Drinks, Sauces. The filter row is a sibling of the Shopping List's `FmCategoryFilterChips` (same `FmChip`, 48dp row, `icon name (count)`, every category shown even when empty): **All (N)**, **Favourites (N)**, then the categories, **one at a time**. Meal and diet tags (Breakfast, Lunch, Dinner, the four diets) stay as tags for the Meal Planner, in a separate "Meal and diet" block in the form, and are no longer filter chips. Renaming a category is **not offered** (the name is the tag, and renaming would mean rewriting every tagged recipe on the account); changing the icon and removing are. Removing a category keeps the tag on its recipes (adding the same name brings it back). Reused the Shopping List's customise sheet and add bar, with two small options on the sheet (`showColor`, `nameEditable`).
Done: `RecipeCategory` and `RecipeCategoryService`, `RecipeListFilter` (all / favourites / one category), `FmRecipeFilterChips`, the filter row and "no recipes in X yet" states on My recipes, a **Recipe categories** page (tag icon beside the + on My recipes; add by name at the bottom, tap one to change its icon or remove it), category chips plus "＋ New category" in the New/Edit recipe form, and the import mapping (a page's `recipeCategory` or keywords: "Main course" to Main, "Side dish" to Sides, "Appetizer" to Starters, and so on; "Pudding" is deliberately not Desserts).
Verified: new and rewritten tests (filter model, category service 6, My recipes filter row 12, categories page 6, form 3, import mapping 1); flutter 1481 pass, analyze 41 infos (unchanged). On the emulator against the local API: the row (All, Favourites, Main, Sides, Desserts, Starters, Snacks, Drinks, Sauces with counts), the categories page, adding "Slow Cooker", ticking it and Main on one recipe in the edit form, and the "Slow Cooker (1)" chip.
Not verified / not run: the add-category bar's look beside the Shopping List's was judged by eye only; the Premium icon gating in the customise sheet is bypassed (Recipes is already Premium); no real page's category was imported (fixtures only); emulator `integration_test/` suites not run, not touched.
Follow-up (maintainer, 2026-10-22): the add field and button on the Recipe categories page are now the Shopping List's own `FmAddItemBar` (same tinted field, green rounded-square button), with two new options on that bar (`showQuantity: false`, `hintText`, `maxLength`) so the quantity stepper is left out; rows have no arrows and open the Customize Category card on **double-tap**, as an Item does, with a one-line hint above the list; a locked name shows no pencil. Verified on the emulator (double-tap on Sides opens the card). flutter 1485 pass, analyze 41 infos (unchanged).
Found, not fixed: **the category list is on this device only**: the tag travels with each recipe, but a second device shows no chip for a custom category until it is added there too (a chip needs its icon and place in the list); existing recipes have no category until edited; **the Meal Planner ignores categories** (a dessert with no meal tag can still be picked for dinner); the add bar title-cases names ("Slow Cooker") as on the Shopping List.
Test counts: flutter 1481 pass; analyze 41 infos (unchanged); dotnet not run, no .NET touched.
### P6d — 2026-10-26 (maintainer request: a better paywall)
Branch `premium/p6d-paywall-carousel` (from `feature/premium`), merged `--no-ff` into `feature/premium` after the maintainer tried it on the emulator and approved.
Done: `PaywallPage` is a carousel that rotates for ever (2 s a slide, the current dot fills like a loading bar, swipe either way, a held finger pauses, reduced motion turns it off), one slide per `Feature` with real emulator screenshots (`assets/paywall/`, regenerate steps in `integration_test/README.md`); `PaywallTrialPage` ("How your free trial works", fits one screen, no scrolling); the Meal Planner and Recipes tabs show the carousel in place of the Coming soon page for a free user (starts on that feature's slide; the house ad is hidden there); `PaywallOffer` (14 days, £25 a year); `EntitlementService.refresh()` so a trial that ends while the app is open reverts the user to free (on resume and on tab change; nothing deleted).
Decisions (maintainer, 2026-10-26): 14-day trial then £25 a year; carousel then trial screen; real emulator screenshots; endless rotation with a 2 s pause per slide.
Not verified / not run: Play Billing and a real Play trial (P7; see RELEASE-CHECKLIST §7 'End of the free trial' and 'Paywall terms'); emulator `integration_test/` suites (none touched; the capture test is not a suite). The root-shell navigation widget test failed twice in full runs and passed alone and on re-runs (real-IO timing, cause not traced).
Found, not fixed: the Recipes tab and the slide screenshots show a placeholder picture because the demo recipes have no photos.
Test counts: flutter 1521 pass; analyze 41 infos (unchanged); dotnet not run, no .NET touched.
