# Play Store listing copy

The title, short description and full description live in
`src/FoodManager.Flutter/android/fastlane/metadata/android/en-GB/` (`title.txt`, `short_description.txt`,
`full_description.txt`) and are pushed to Play by the **play-metadata** workflow. Edit them there, not here.

Rewritten 2026-11-11 for Google Play ASO (title 27/30, short 76/80, full 2551/4000): keyword in the title,
Premium recipes and meal planner described and labelled as Premium, wording checked against the paywall and
the code. Basis: the top "shopping list" results on Google Play UK (Bring!, AnyList, OurGroceries, Listonic,
Google Keep) that day. No Play Console or keyword-volume data was used, so revisit once the listing has
impressions data (Play Console → Store listing experiments is the way to test variants).

## Privacy policy URL

https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com/privacy-policy.html

Served by the AWS prod API from `src/FoodManager.Api/wwwroot/privacy-policy.html` (spec 013).
This URL is stable. Verified reachable 2026-09-07.
Replace with a custom-domain URL here once one exists.
