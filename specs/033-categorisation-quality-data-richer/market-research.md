# Research brief — #143 Categorisation quality data: richer analytics, opt-in item-name sharing and a maintainer report

## Verdict: BUILD

Both phases fit the app, and nothing comparable is published by list apps, so the design rests on the app's own constraints. The maintainer has already asked for both phases. Phase 2 is opt-in and never touches the list path, so it can be built as written with the guardrails below.

## Comparable apps

| App | How it handles this | Source |
|---|---|---|
| Apple Reminders (Grocery lists) | Auto-sorts items into sections. Users fix a wrong category by hand. No public feedback or data-donation loop for categories. | [AEPC guide](https://aepc.co.nz/blogs/news/reminders-grocery-item-category-entry-position), [r/ios](https://www.reddit.com/r/ios/comments/1gxzmb3/grocery_lists_automatic_categories_are/) |
| Bring! | Remembers the user's own categories and order. I found nothing public on collecting corrections centrally. | [r/google thread](https://www.reddit.com/r/google/comments/167980y/raise_your_hand_if_you_shop_for_groceries/) |
| AnyList / OurGroceries / Listonic | No public information found on correction telemetry or opt-in sharing. Treat as "none known". | search only, no source |
| Apple (emoji and web-usage stats) | Differential privacy: frequent items are counted but no individual's usage can be read. This is the model for a k-threshold. | [iDownloadBlog](https://www.idownloadblog.com/2017/07/07/apple-differential-privacy-web-browsing-health-data/), [NosillaCast](https://www.facebook.com/groups/nosillacast/posts/493965324145980/) |
| Gboard | Learns from on-device typing through federated learning with differential privacy. Nothing identifiable leaves the phone. | [HN discussion](https://news.ycombinator.com/item?id=45298417), [Superpower Daily](https://superpowerdaily.com/posts/google-moves-gboard-ai-training-to-protected-servers-with-auditable-privacy-rules) |

Finding: no list app I could find publishes a categorisation feedback loop. The privacy-preserving pattern comes from keyboards and OS vendors: count only what many people share, and keep anything that identifies a person off the server.

## What users say

- Apple's auto-categories are "hilariously bad", yet "fine 95% of the time" for another user. Quality is uneven and the user can't see why. — [r/ios](https://www.reddit.com/r/ios/comments/1gxzmb3/grocery_lists_automatic_categories_are/)
- The auto-sort by department "routinely creates duplicate categories". — [r/ios](https://www.reddit.com/r/ios/comments/1kfimjd/why_does_my_grocery_list_do_this/)
- Bring! users complain they cannot edit an item once added, after produce lands in the wrong place. — [Facebook group](https://www.facebook.com/groups/960564869431586/posts/1549142170573850/)
- Other list apps keep one aisle order for every store, so lists are wrong elsewhere. — [Indie Hackers](https://www.indiehackers.com/post/my-carefully-sorted-grocery-list-was-wrong-at-every-store-but-one-66wH7SOnBl8r8wycOFqF)
- People ask for shopping apps with end-to-end encryption, so privacy matters to this audience. — [Privacy Guides](https://discuss.privacyguides.net/t/groceries-shopping-list-app/40517)

## Fit with this app

- **Principles**:
  - IV (Local-first, opt-in server sync): phase 1 sends only anonymous GA4 events, and phase 2 sends item names to our API only after an explicit toggle that is off by default. Categorisation stays on-device and nothing is added to the list path, so this holds. The constitution is about list sync, and phase 2 is new "opt-in data leaving the device". Record it as an explicit decision, because it is the first time item text is sent for a non-sync reason.
  - VI (YAGNI): the new API endpoint, DynamoDB records and retention job are justified by a present need, the maintainer's report. Keep the schema minimal and add no BigQuery pipeline unless the report needs it.
  - III (Test-first): the emulator accuracy gate must still pass for any fix this data prompts, per CLAUDE.md.
  - V (Premium is online and gated): not affected.
- **Design**: one new Settings toggle with plain-language copy, which needs a DESIGN.md check. No other UI.
- **Risks to name**:
  - Item names can be personal (a medicine, a name). The cap, the lowercasing and the "seen from at least N distinct submissions" rule are what protect people. Without a stable id, N can only count submissions, not people.
  - Phase 2 data is only as unlinkable as the API's logs and IPs. Do not store the source IP, and use the IP only for rate limiting.
  - "Accepted" is overstated and the data shows where categorisation fails. It cannot prove a fix helped on its own. Early figures with few users are hints.
- **Size**: L. Phase 1 touches the Flutter analytics and item model. Phase 2 adds an outbox record type, a toggle, an API endpoint, DynamoDB and JSON/SQLite storage, Terraform and a retention rule. The report script and guide come on top.

## Open questions for the spec

1. How is "distinct submissions" counted without any stable id? If it is only a raw count, one device could push a name over the threshold. Is a per-day cap per IP at ingest enough, or do we accept that?
2. Retention period for phase 2 records (30, 90, 180 days)?
3. Should the report read GA4 through BigQuery export (maintainer must enable it, and it costs setup) or read only our own API data? Phase 1 events live in GA4, so some GA4 route is needed.
4. Is the name length cap and normalisation rule (e.g. 40 characters) acceptable, and should names containing digits or an "@" be dropped?
5. Does the toggle copy need a privacy-policy and Play Data Safety update before release? This probably needs adding to `RELEASE-CHECKLIST.md`.

---
Sources fetched: 4 pages scraped (5 attempted, 1 blocked by the tool) plus 5 searches, of 15.
