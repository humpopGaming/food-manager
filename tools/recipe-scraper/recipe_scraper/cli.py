"""Command line: `scrape` reads a seed list of page URLs and writes recipe records as JSON lines;
`load` puts those records into a LOCAL API."""

import argparse
import json
import sys

from .fetch import PoliteFetcher
from .load import LoadRefused, load_records
from .parse import parse_page

DEFAULT_MAX_URLS = 100


def read_seed_list(path):
    """One page address per line; blank lines and lines starting with # are ignored."""
    urls = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"):
                urls.append(line)
    return urls


def user_agent_for(contact):
    contact = (contact or "").strip()
    if "@" not in contact and not contact.lower().startswith(("http://", "https://")):
        raise ValueError("--contact must be an email address or a web address so site owners can reach you")
    return f"FoodManagerRecipeIndexer/1.0 (+{contact})"


def scrape(urls, fetcher, out):
    """Fetches each page and writes its recipes to `out` (an open text file). Returns the report:
    {"written": n, "pages": [{"url", "recipes", "skipped": [reasons]}]}. Never raises for one bad page."""
    seen, pages, written = set(), [], 0
    for url in urls:
        entry = {"url": url, "recipes": 0, "skipped": []}
        pages.append(entry)
        result = fetcher.fetch(url)
        if result.html is None:
            entry["skipped"].append(result.reason)
            continue
        records, skipped = parse_page(result.html, result.final_url)
        entry["skipped"].extend(skipped)
        for record in records:
            if record["id"] in seen:
                entry["skipped"].append("duplicate of an earlier page")
                continue
            seen.add(record["id"])
            out.write(json.dumps(record, ensure_ascii=False) + "\n")
            entry["recipes"] += 1
            written += 1
    return {"written": written, "pages": pages}


def _print_report(report):
    for page in report["pages"]:
        note = f"{page['recipes']} recipe(s)"
        if page["skipped"]:
            note += " | skipped: " + "; ".join(page["skipped"])
        print(f"  {page['url']}\n    {note}", file=sys.stderr)
    print(f"Wrote {report['written']} recipe(s) from {len(report['pages'])} page(s).", file=sys.stderr)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="recipe_scraper", description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    s = sub.add_parser("scrape", help="fetch the pages in a seed list and write recipe records (JSON lines)")
    s.add_argument("--seeds", required=True, help="text file of page addresses, one per line")
    s.add_argument("--out", required=True, help="JSON-lines file to write")
    s.add_argument("--contact", required=True, help="your email or web address; sent in the User-Agent")
    s.add_argument("--delay", type=float, default=5.0, help="seconds between requests to one site (default 5; "
                                                             "a longer Crawl-delay in robots.txt wins)")
    s.add_argument("--max-urls", type=int, default=DEFAULT_MAX_URLS,
                   help=f"refuse a seed list longer than this (default {DEFAULT_MAX_URLS}); a guard against accidents")
    s.add_argument("--report", help="also write the per-page report here as JSON")

    l = sub.add_parser("load", help="put scraped records into a LOCAL API (never a deployed one)")
    l.add_argument("--input", required=True, help="JSON-lines file written by `scrape`")
    l.add_argument("--base-url", default="https://localhost:5001", help="a localhost / 127.0.0.1 / 10.0.2.2 address")

    args = parser.parse_args(argv)

    if args.command == "scrape":
        try:
            agent = user_agent_for(args.contact)
        except ValueError as e:
            parser.error(str(e))
        urls = read_seed_list(args.seeds)
        if len(urls) > args.max_urls:
            parser.error(f"the seed list has {len(urls)} addresses, over --max-urls {args.max_urls}")
        with open(args.out, "w", encoding="utf-8") as out:
            report = scrape(urls, PoliteFetcher(agent, delay=args.delay), out)
        _print_report(report)
        if args.report:
            with open(args.report, "w", encoding="utf-8") as f:
                json.dump(report, f, indent=2)
        return 0

    try:
        count = load_records(args.input, args.base_url)
    except LoadRefused as e:
        print(f"Refused: {e}", file=sys.stderr)
        return 2
    print(f"Loaded {count} recipe(s) into {args.base_url}.", file=sys.stderr)
    return 0
