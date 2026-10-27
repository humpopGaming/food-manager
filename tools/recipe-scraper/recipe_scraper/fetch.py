"""A polite fetcher: it says who it is, obeys robots.txt (including Crawl-delay), waits between requests
to the same site, follows only a few redirects (re-checking robots.txt for each), and stops hitting a
site that tells it to slow down or go away. It does not disguise itself, solve challenges, rotate
proxies or work around a block: a refusal is a "no", reported as such.

Network access goes through `http_get` and time through `sleep`/`clock`, so the rules are tested
without a network or real waiting."""

import time
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from urllib.parse import urljoin, urlparse
from urllib.robotparser import RobotFileParser

MAX_BYTES = 2_000_000


@dataclass
class Response:
    status: int
    headers: dict = field(default_factory=dict)
    body: bytes = b""


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None  # we follow redirects ourselves so robots.txt is checked for each hop


def http_get(url, user_agent, timeout=20):
    """One GET with no redirect following. Returns a Response (also for 3xx/4xx/5xx); raises OSError
    on a network failure or timeout."""
    request = urllib.request.Request(
        url, headers={"User-Agent": user_agent, "Accept": "text/html,application/xhtml+xml"})
    opener = urllib.request.build_opener(_NoRedirect)
    try:
        with opener.open(request, timeout=timeout) as r:
            return Response(r.status, {k.lower(): v for k, v in r.headers.items()}, r.read(MAX_BYTES))
    except urllib.error.HTTPError as e:
        return Response(e.code, {k.lower(): v for k, v in e.headers.items()}, b"")


@dataclass
class FetchResult:
    html: str | None = None
    final_url: str | None = None
    reason: str | None = None  # set when html is None


class PoliteFetcher:
    def __init__(self, user_agent, delay=5.0, http_get=http_get, sleep=time.sleep, clock=time.monotonic,
                 max_redirects=3):
        self.user_agent = user_agent
        self.delay = delay
        self._get = http_get
        self._sleep = sleep
        self._clock = clock
        self._max_redirects = max_redirects
        self._robots = {}
        self._last_request = {}
        self._stopped = set()

    # -- robots.txt ------------------------------------------------------------------------------

    def _robots_for(self, origin):
        if origin in self._robots:
            return self._robots[origin]
        parser = RobotFileParser()
        try:
            self._wait(origin, 0)
            response = self._get(origin + "/robots.txt", self.user_agent)
            status = response.status
        except OSError:
            status, response = 599, None
        if status == 200:
            parser.parse(response.body.decode("utf-8", errors="replace").splitlines())
        elif status in (401, 403) or status >= 500:
            parser.disallow_all = True  # cannot read the rules, so do not crawl
        else:
            parser.allow_all = True  # no robots.txt (404 and friends) means no restrictions
        self._robots[origin] = parser
        return parser

    # -- politeness ------------------------------------------------------------------------------

    def _wait(self, origin, crawl_delay):
        gap = max(self.delay, crawl_delay or 0)
        last = self._last_request.get(origin)
        if last is not None:
            remaining = gap - (self._clock() - last)
            if remaining > 0:
                self._sleep(remaining)
        self._last_request[origin] = self._clock()

    # -- one page --------------------------------------------------------------------------------

    def fetch(self, url):
        for _ in range(self._max_redirects + 1):
            parts = urlparse(url)
            if parts.scheme not in ("http", "https") or not parts.netloc:
                return FetchResult(reason="not an http(s) address")
            origin = f"{parts.scheme}://{parts.netloc}"
            if origin in self._stopped:
                return FetchResult(reason="stopped for this site (it asked us to slow down or refused us)")

            robots = self._robots_for(origin)
            if not robots.can_fetch(self.user_agent, url):
                return FetchResult(reason="disallowed by robots.txt")
            self._wait(origin, robots.crawl_delay(self.user_agent))
            try:
                response = self._get(url, self.user_agent)
            except OSError as e:
                return FetchResult(reason=f"network error ({type(e).__name__})")

            if response.status in (301, 302, 303, 307, 308):
                location = response.headers.get("location")
                if not location:
                    return FetchResult(reason="redirect with no location")
                url = urljoin(url, location)
                continue
            if response.status in (401, 403, 429, 503):
                self._stopped.add(origin)
                return FetchResult(reason=f"site refused or asked us to slow down (HTTP {response.status})")
            if response.status != 200:
                return FetchResult(reason=f"HTTP {response.status}")
            kind = response.headers.get("content-type", "").lower()
            if "html" not in kind:
                return FetchResult(reason="not an HTML page")
            charset = "utf-8"
            if "charset=" in kind:
                charset = kind.split("charset=", 1)[1].split(";")[0].strip() or "utf-8"
            try:
                text = response.body.decode(charset, errors="replace")
            except LookupError:
                text = response.body.decode("utf-8", errors="replace")
            return FetchResult(html=text, final_url=url)
        return FetchResult(reason="too many redirects")
