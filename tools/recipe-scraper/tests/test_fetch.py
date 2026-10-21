import unittest

from recipe_scraper.fetch import PoliteFetcher, Response

UA = "FoodManagerRecipeIndexer/1.0 (+me@example.com)"
HTML = {"content-type": "text/html; charset=utf-8"}


class FakeWeb:
    """A pretend internet: url -> Response (or an exception to raise). Records every request."""

    def __init__(self, pages):
        self.pages = pages
        self.requests = []

    def __call__(self, url, user_agent, timeout=20):
        self.requests.append((url, user_agent))
        result = self.pages.get(url, Response(404))
        if isinstance(result, Exception):
            raise result
        return result


class FakeTime:
    def __init__(self):
        self.now = 1000.0
        self.slept = []

    def clock(self):
        return self.now

    def sleep(self, seconds):
        self.slept.append(seconds)
        self.now += seconds


def make(pages, delay=5.0):
    web, time_ = FakeWeb(pages), FakeTime()
    fetcher = PoliteFetcher(UA, delay=delay, http_get=web, sleep=time_.sleep, clock=time_.clock)
    return fetcher, web, time_


def page(body="<html>ok</html>", headers=HTML):
    return Response(200, headers, body.encode("utf-8"))


class RobotsTests(unittest.TestCase):
    def test_a_disallowed_path_is_never_requested(self):
        fetcher, web, _ = make({
            "https://a.example.com/robots.txt": Response(200, {}, b"User-agent: *\nDisallow: /private/\n"),
            "https://a.example.com/private/r": page(),
        })

        result = fetcher.fetch("https://a.example.com/private/r")

        self.assertIsNone(result.html)
        self.assertEqual(result.reason, "disallowed by robots.txt")
        self.assertEqual([u for u, _ in web.requests], ["https://a.example.com/robots.txt"])

    def test_a_rule_for_our_own_name_is_obeyed(self):
        fetcher, _, _ = make({
            "https://a.example.com/robots.txt": Response(
                200, {}, b"User-agent: FoodManagerRecipeIndexer\nDisallow: /\n\nUser-agent: *\nAllow: /\n"),
            "https://a.example.com/r": page(),
        })

        self.assertEqual(fetcher.fetch("https://a.example.com/r").reason, "disallowed by robots.txt")

    def test_an_allowed_path_is_fetched_and_we_say_who_we_are(self):
        fetcher, web, _ = make({
            "https://a.example.com/robots.txt": Response(200, {}, b"User-agent: *\nDisallow: /private/\n"),
            "https://a.example.com/r": page("<html>hello</html>"),
        })

        result = fetcher.fetch("https://a.example.com/r")

        self.assertEqual(result.html, "<html>hello</html>")
        self.assertEqual(result.final_url, "https://a.example.com/r")
        self.assertTrue(all(agent == UA for _, agent in web.requests))

    def test_no_robots_file_means_no_restrictions(self):
        fetcher, _, _ = make({"https://a.example.com/r": page()})  # robots.txt is a 404

        self.assertIsNotNone(fetcher.fetch("https://a.example.com/r").html)

    def test_a_robots_file_we_cannot_read_means_we_do_not_crawl(self):
        for status in (401, 403, 500, 503):
            fetcher, web, _ = make({
                "https://a.example.com/robots.txt": Response(status),
                "https://a.example.com/r": page(),
            })
            self.assertEqual(fetcher.fetch("https://a.example.com/r").reason, "disallowed by robots.txt", status)
            self.assertEqual(len(web.requests), 1, status)

    def test_an_unreachable_robots_file_means_we_do_not_crawl(self):
        fetcher, _, _ = make({"https://a.example.com/robots.txt": OSError("down"), "https://a.example.com/r": page()})

        self.assertEqual(fetcher.fetch("https://a.example.com/r").reason, "disallowed by robots.txt")

    def test_robots_is_fetched_once_per_site(self):
        fetcher, web, _ = make({"https://a.example.com/1": page(), "https://a.example.com/2": page()})

        fetcher.fetch("https://a.example.com/1")
        fetcher.fetch("https://a.example.com/2")

        self.assertEqual([u for u, _ in web.requests].count("https://a.example.com/robots.txt"), 1)


class PolitenessTests(unittest.TestCase):
    def test_it_waits_between_requests_to_the_same_site(self):
        fetcher, _, time_ = make({"https://a.example.com/1": page(), "https://a.example.com/2": page()}, delay=5)

        fetcher.fetch("https://a.example.com/1")
        fetcher.fetch("https://a.example.com/2")

        self.assertGreaterEqual(len(time_.slept), 2)
        self.assertTrue(all(s <= 5 for s in time_.slept))
        self.assertGreaterEqual(sum(time_.slept), 10 - 0.001)  # robots, page 1, page 2: at least 2 gaps

    def test_a_longer_crawl_delay_wins(self):
        fetcher, _, time_ = make({
            "https://a.example.com/robots.txt": Response(200, {}, b"User-agent: *\nCrawl-delay: 30\n"),
            "https://a.example.com/1": page(),
            "https://a.example.com/2": page(),
        }, delay=5)

        fetcher.fetch("https://a.example.com/1")
        fetcher.fetch("https://a.example.com/2")

        self.assertIn(30, [round(s) for s in time_.slept])

    def test_different_sites_do_not_wait_for_each_other(self):
        fetcher, _, time_ = make({"https://a.example.com/1": page(), "https://b.example.com/1": page()}, delay=5)

        fetcher.fetch("https://a.example.com/1")
        fetcher.fetch("https://b.example.com/1")

        # One wait per site (between its robots.txt and its page), none for the other site's traffic.
        self.assertEqual(time_.slept, [5, 5])

    def test_a_site_that_says_slow_down_or_no_is_left_alone_for_the_rest_of_the_run(self):
        for status in (401, 403, 429, 503):
            fetcher, web, _ = make({
                "https://a.example.com/1": Response(status),
                "https://a.example.com/2": page(),
            })
            first = fetcher.fetch("https://a.example.com/1")
            second = fetcher.fetch("https://a.example.com/2")

            self.assertIn(f"HTTP {status}", first.reason)
            self.assertTrue(second.reason.startswith("stopped for this site"), status)
            self.assertNotIn("https://a.example.com/2", [u for u, _ in web.requests])


class PageTests(unittest.TestCase):
    def test_a_redirect_is_followed_and_robots_is_checked_for_the_new_site(self):
        fetcher, web, _ = make({
            "https://a.example.com/old": Response(301, {"location": "https://b.example.com/new"}),
            "https://b.example.com/robots.txt": Response(200, {}, b"User-agent: *\nDisallow: /new\n"),
            "https://b.example.com/new": page(),
        })

        result = fetcher.fetch("https://a.example.com/old")

        self.assertEqual(result.reason, "disallowed by robots.txt")
        self.assertNotIn("https://b.example.com/new", [u for u, _ in web.requests])

    def test_a_followed_redirect_reports_the_final_address(self):
        fetcher, _, _ = make({
            "https://a.example.com/old": Response(302, {"location": "/new"}),
            "https://a.example.com/new": page(),
        })

        self.assertEqual(fetcher.fetch("https://a.example.com/old").final_url, "https://a.example.com/new")

    def test_a_redirect_loop_gives_up(self):
        fetcher, _, _ = make({
            "https://a.example.com/a": Response(302, {"location": "/b"}),
            "https://a.example.com/b": Response(302, {"location": "/a"}),
        })

        self.assertEqual(fetcher.fetch("https://a.example.com/a").reason, "too many redirects")

    def test_things_that_are_not_pages_we_can_read(self):
        fetcher, _, _ = make({
            "https://a.example.com/pdf": page(headers={"content-type": "application/pdf"}),
            "https://a.example.com/missing": Response(404),
            "https://a.example.com/boom": OSError("reset"),
        })

        self.assertEqual(fetcher.fetch("https://a.example.com/pdf").reason, "not an HTML page")
        self.assertEqual(fetcher.fetch("https://a.example.com/missing").reason, "HTTP 404")
        self.assertEqual(fetcher.fetch("https://a.example.com/boom").reason, "network error (OSError)")
        self.assertEqual(fetcher.fetch("ftp://a.example.com/x").reason, "not an http(s) address")
        self.assertEqual(fetcher.fetch("not a url").reason, "not an http(s) address")

    def test_the_declared_charset_is_used(self):
        fetcher, _, _ = make({
            "https://a.example.com/r": Response(200, {"content-type": "text/html; charset=iso-8859-1"}, "café".encode("latin-1")),
        })

        self.assertEqual(fetcher.fetch("https://a.example.com/r").html, "café")


if __name__ == "__main__":
    unittest.main()
