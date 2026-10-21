# tools/recipe-scraper

One-off, non-shipping, developer-machine tooling that builds the curated recipe index for the app's
Recipes tab (#76, premium plan P4d). Nothing here is imported by Dart or shipped in the app, and the
app never scrapes anything: it only ever talks to our own API.

It reads the **schema.org `Recipe`** data that recipe sites publish for search engines
(`<script type="application/ld+json">`), and keeps **facts plus a link only**: title, ingredients
(quantity / unit / name), prep and cook time, servings, source site name, page URL, tags and an
image link. It does **not** read or store the method (`recipeInstructions`) or the description, and
it keeps no HTML. The recipe page in the app sends people to the source site for the method.

## Legal note (not legal advice)

Facts about a recipe (what is in it, how long it takes) are generally not protected, but a site's
written method, photographs and database as a whole can be, and a site's terms of service can forbid
automated access even where the law would not. **Check each site's terms and its `robots.txt` before
running this against it, and get a proper legal view before the index is used in a released app.**
This is tracked in `RELEASE-CHECKLIST.md` §7. The tool is built to be a polite visitor, not to get
around anyone saying no (see "What it will and will not do").

## Why Python's standard library, and not Scrapling (or another framework)

Python is already how this repo does one-off tooling (`tools/categorization`). The whole job is: GET
a static page, find one JSON blob in it, normalise it. That needs `urllib`, `html.parser`, `json` and
`urllib.robotparser`, all in the standard library, so there is **nothing to install** and nothing to
keep patched.

[Scrapling](https://github.com/D4Vinci/Scrapling) was considered (2026-10-21). It can do the fetching,
parsing and crawling, but its value is in what we do not want: stealth browsers, anti-bot and
Cloudflare-challenge bypass, proxy rotation and browser fingerprint spoofing, behind a Playwright
browser download. Its robots.txt support is an opt-in flag (off by default). For a tool whose
promise is "identify ourselves and obey the site", features whose purpose is to avoid being
identified or stopped are a liability, not a convenience. If a future source turns out to need
JavaScript to render its recipe data, add a browser-driven fetcher for that one source then, behind the same
`PoliteFetcher` rules.

## What it will and will not do

- **Identifies itself.** The `User-Agent` is `FoodManagerRecipeIndexer/1.0 (+your contact)`. `--contact`
  (an email or a web address) is required, so a site owner can always reach whoever is running it.
- **Obeys `robots.txt`**, including a rule written for our own name and `Crawl-delay`. A path it
  disallows is never requested. A `robots.txt` it cannot read (401, 403, a server error, unreachable)
  counts as "do not crawl"; a missing one (404) means no restrictions. Redirects are followed by hand
  (at most 3) and `robots.txt` is checked again for each new address.
- **Rate-limits.** At least `--delay` seconds (default 5) between any two requests to one site, or the
  site's `Crawl-delay` if that is longer. One request at a time.
- **Backs off.** After a 401, 403, 429 or 503 from a site it makes no further requests to that site in
  the run.
- **Does not** disguise itself, solve challenges, use proxies, ignore a refusal, or fetch anything
  that is not a seed-list address. A seed list longer than `--max-urls` (default 100) is refused as an
  accident guard. **Do not bulk-scrape third-party sites**; use a small, chosen sample.
- **Never guesses a diet.** `gluten-free`, `vegetarian`, `vegan` and `dairy-free` tags appear only when
  the page declares them (`suitableForDiet`, or the category/keywords). An ingredient list that merely
  lacks meat is not "vegetarian": a wrong tag matters to someone with an allergy. (`vegan` also adds
  `vegetarian` and `dairy-free`, which it implies.) Main-ingredient tags (`chicken`, `beef`, `pork`,
  `fish`, `pasta`, `beans`) are read from the ingredient names, conservatively.
- **One recipe per page.** The recipe id is derived from the page address (`ix-` + a hash), so loading
  the same page again updates it rather than duplicating it, and a roundup page listing several
  recipes keeps only its first usable one.
- A page is skipped, with the reason in the report, when it has no recipe data, malformed JSON-LD
  (other scripts on the page still count), no title, no servings (a guess would mis-scale every
  ingredient), or no ingredients.

## Run it

From this folder (`tools/recipe-scraper`). Needs Python 3.10 or newer; no packages.

```powershell
# 1. Copy the example and list the pages you chose, one address per line.
copy seed-urls.example.txt my-urls.txt

# 2. Fetch them. Output is JSON lines, one recipe per line (the API's recipe shape).
python -m recipe_scraper scrape --seeds my-urls.txt --out out.jsonl --contact you@example.com --report report.json

# 3. Put them into a LOCAL API (the Development one: dotnet run in src/FoodManager.Api).
python -m recipe_scraper load --input out.jsonl --base-url https://localhost:5001
```

`load` refuses any address that is not `localhost`, `127.0.0.1`, `::1` or the emulator's `10.0.2.2`: dev
and prod are always separate, so this tool cannot write to a deployed environment. It posts to the
local API's Development-only `POST /dev/recipes/import` (a plain 404 anywhere but Development),
50 recipes at a time. How the real index is populated in dev and prod is a maintainer-run step still
to be decided (`RELEASE-CHECKLIST.md` §7).

Keep `out.jsonl`, `report.json` and your URL list out of git (they are gitignored here); only the
tool, its tests and the made-up fixtures are committed.

## Tests

```powershell
python -m unittest discover -s tests -t .
```

The tests use saved, made-up HTML pages in `tests/fixtures/` (a plain recipe page, a `@graph` page,
a page with no recipe data, a malformed script, and diet cases) and a fake network and clock, so they
make no requests and do not wait. They cover the JSON-LD parser, ingredient lines, the method never
being kept, diets never being guessed, `robots.txt` (disallowed paths, our own name, `Crawl-delay`,
unreadable file), the delay between requests, backing off, redirects and the local-only loader.
