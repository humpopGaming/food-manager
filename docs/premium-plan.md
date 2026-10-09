# Premium / paywall plan

Long-running local branch `feature/premium`. Feature branches `premium/<nn>-<name>` branch off it and merge back with `--no-ff`. **Never merge to `main`, never push** until the maintainer says so. Agreed 2026-10-09.

## Decisions
- One annual subscription ("Premium"): removes ads and unlocks every paid feature. Gate API (`EntitlementService.has(Feature)`) leaves room for more tiers.
- Bottom nav: My Lists / Meal Planner / Recipes / Settings.
- Premium features are online features (constitution Principle V); the free Shopping List stays offline-first.
- Server and client built together locally; nothing deployed.
- Ads and billing stubbed (house ad banner, fake purchase provider) until the last phase.
- Fridge & Pantry (#78) dropped 2026-10-09.
- Extra icons come from the Stitch "100 Vibrant Food Illustrations Reference Sheet".
- Where the planner adds to a list: strike-through means still on the list but not collected; only "checked" means bought.

## Phases
| # | Work | Issue | Depends on |
|---|------|-------|-----------|
| 0 | Branch, constitution v2.3.0, release-checklist section | | |
| 1 | Paywall foundation: EntitlementService, Feature enum, paywall screen, stub purchase provider, house-ad banner above nav | #74 | 0 |
| 2 | More icons/colours (food illustration sheet) behind the gate | #79 | 1 |
| 3 | List prediction | #77 | 1 |
| 4 | Recipes (client + server + scraper) | #76 | 1 |
| 5 | ~~Fridge & Pantry~~ dropped | #78 | |
| 6 | Meal Planner | #75 | 4 |
| 7 | Real AdMob + Play Billing (needs maintainer accounts) | #74 | 1-6 |

Each phase ends with `dotnet test FoodManager.slnx`, `flutter test`, `flutter analyze`, and an explicit list of any emulator suites not run.
