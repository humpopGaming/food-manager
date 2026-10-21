"""Puts scraped records into a LOCAL API through its Development-only import endpoint. Loading a
deployed environment is deliberately not possible from here (dev and prod are always separate); how
the real index gets populated is a maintainer decision recorded in RELEASE-CHECKLIST.md."""

import json
import ssl
import urllib.request
from urllib.parse import urlparse

LOCAL_HOSTS = {"localhost", "127.0.0.1", "10.0.2.2", "::1"}
BATCH = 50


class LoadRefused(Exception):
    pass


def check_local(base_url):
    host = urlparse(base_url).hostname
    if host not in LOCAL_HOSTS:
        raise LoadRefused(f"{base_url} is not a local address; this loader only talks to a local Development API")


def read_records(path):
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def load_records(path, base_url, post=None):
    """Sends the records in batches. `post(url, payload)` is a test seam. Returns how many the API accepted."""
    check_local(base_url)
    records = read_records(path)
    post = post or _post_local
    accepted = 0
    for i in range(0, len(records), BATCH):
        accepted += post(base_url.rstrip("/") + "/dev/recipes/import", records[i:i + BATCH])
    return accepted


def _post_local(url, payload):
    # The local API presents the ASP.NET dev certificate; verification is skipped only because
    # check_local has already limited this to a loopback / emulator address.
    context = ssl.create_default_context()
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    request = urllib.request.Request(
        url, data=json.dumps(payload).encode("utf-8"), method="POST", headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=30, context=context) as response:
        return int(json.load(response)["imported"])
