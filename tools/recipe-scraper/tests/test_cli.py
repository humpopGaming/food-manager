import io
import json
import os
import tempfile
import unittest

from recipe_scraper.cli import main, read_seed_list, scrape, user_agent_for
from recipe_scraper.fetch import FetchResult
from recipe_scraper.load import LoadRefused, check_local, load_records

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures")


def fixture(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as f:
        return f.read()


class FakeFetcher:
    def __init__(self, results):
        self.results = results
        self.asked = []

    def fetch(self, url):
        self.asked.append(url)
        return self.results[url]


class ScrapeTests(unittest.TestCase):
    def test_writes_one_json_line_per_recipe_and_reports_every_page(self):
        fetcher = FakeFetcher({
            "https://a.example.com/good": FetchResult(html=fixture("recipe_basic.html"), final_url="https://a.example.com/good"),
            "https://a.example.com/none": FetchResult(html=fixture("no_recipe.html"), final_url="https://a.example.com/none"),
            "https://a.example.com/robots-no": FetchResult(reason="disallowed by robots.txt"),
            "https://a.example.com/diets": FetchResult(html=fixture("diets.html"), final_url="https://a.example.com/diets"),
        })
        out = io.StringIO()

        report = scrape(list(fetcher.results), fetcher, out)

        lines = [json.loads(line) for line in out.getvalue().splitlines()]
        self.assertEqual(len(lines), 2)  # "good", and the first usable recipe on "diets"
        self.assertEqual(report["written"], 2)
        by_url = {p["url"]: p for p in report["pages"]}
        self.assertEqual(by_url["https://a.example.com/good"]["recipes"], 1)
        self.assertEqual(by_url["https://a.example.com/none"]["skipped"], ["no recipe data"])
        self.assertEqual(by_url["https://a.example.com/robots-no"]["skipped"], ["disallowed by robots.txt"])
        self.assertEqual(by_url["https://a.example.com/diets"]["recipes"], 1)
        self.assertIn("no servings", by_url["https://a.example.com/diets"]["skipped"])

    def test_the_same_page_listed_twice_is_written_once(self):
        result = FetchResult(html=fixture("recipe_basic.html"), final_url="https://a.example.com/good")
        fetcher = FakeFetcher({"https://a.example.com/good": result, "https://a.example.com/good?utm=1": result})
        out = io.StringIO()

        report = scrape(list(fetcher.results), fetcher, out)

        self.assertEqual(report["written"], 1)
        self.assertIn("duplicate of an earlier page", report["pages"][1]["skipped"])


class SeedListAndUserAgentTests(unittest.TestCase):
    def test_seed_list_ignores_comments_and_blank_lines(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "seeds.txt")
            with open(path, "w", encoding="utf-8") as f:
                f.write("# a comment\n\nhttps://a.example.com/1\n  https://a.example.com/2  \n#https://skipped\n")

            self.assertEqual(read_seed_list(path), ["https://a.example.com/1", "https://a.example.com/2"])

    def test_the_user_agent_must_carry_a_way_to_reach_us(self):
        self.assertEqual(user_agent_for("me@example.com"), "FoodManagerRecipeIndexer/1.0 (+me@example.com)")
        self.assertEqual(user_agent_for("https://example.com/about"), "FoodManagerRecipeIndexer/1.0 (+https://example.com/about)")
        for bad in ("", None, "just a name"):
            with self.assertRaises(ValueError):
                user_agent_for(bad)

    def test_a_missing_contact_or_an_over_long_list_stops_before_any_request(self):
        with tempfile.TemporaryDirectory() as d:
            seeds = os.path.join(d, "seeds.txt")
            with open(seeds, "w", encoding="utf-8") as f:
                f.write("https://a.example.com/1\nhttps://a.example.com/2\n")
            out = os.path.join(d, "out.jsonl")
            for extra in (["--contact", "nope"], ["--contact", "me@example.com", "--max-urls", "1"]):
                with self.assertRaises(SystemExit):
                    main(["scrape", "--seeds", seeds, "--out", out] + extra)
            self.assertFalse(os.path.exists(out))


class LoadTests(unittest.TestCase):
    def test_only_local_addresses_are_accepted(self):
        for ok in ("https://localhost:5001", "https://127.0.0.1:5001", "https://10.0.2.2:5001"):
            check_local(ok)
        for bad in ("https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com", "https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com",
                    "https://example.com", "https://localhost.evil.com"):
            with self.assertRaises(LoadRefused):
                check_local(bad)

    def test_records_go_in_batches_of_fifty_and_the_count_is_summed(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "out.jsonl")
            with open(path, "w", encoding="utf-8") as f:
                for i in range(120):
                    f.write(json.dumps({"id": f"ix-{i}", "title": "T"}) + "\n")
            sent = []

            def post(url, payload):
                sent.append((url, len(payload)))
                return len(payload)

            count = load_records(path, "https://localhost:5001/", post=post)

            self.assertEqual(count, 120)
            self.assertEqual(sent, [("https://localhost:5001/dev/recipes/import", n) for n in (50, 50, 20)])

    def test_a_deployed_address_is_refused_before_anything_is_read_or_sent(self):
        sent = []
        with self.assertRaises(LoadRefused):
            load_records("does-not-exist.jsonl", "https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com", post=lambda *a: sent.append(a))
        self.assertEqual(sent, [])


if __name__ == "__main__":
    unittest.main()
