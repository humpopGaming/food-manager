"""Reads schema.org `Recipe` JSON-LD from a page and turns it into the facts the recipe index keeps.

Facts plus a link only: title, ingredients, times, servings, source, URL, tags and an image link.
The method (`recipeInstructions`) and the description are never read, let alone stored, and no HTML
is kept. Diet tags come only from what the page itself declares; they are never guessed from what
an ingredient list happens to lack (a wrong "vegan" is a safety problem for someone with an allergy).
"""

import hashlib
import html
import json
import re
from html.parser import HTMLParser
from urllib.parse import urldefrag, urljoin, urlparse

from .ingredients import parse_ingredient_line

MAX_INGREDIENTS = 200
MAX_TAGS = 30

# Words in an ingredient name that make a recipe "about" that main ingredient. Conservative on purpose.
_MAIN_WORDS = {
    "chicken": {"chicken"},
    "beef": {"beef", "steak", "brisket"},
    "pork": {"pork", "bacon", "gammon", "chorizo", "sausage", "sausages"},
    "fish": {"fish", "salmon", "cod", "haddock", "tuna", "trout", "mackerel", "sardines", "prawns", "prawn"},
    "pasta": {"pasta", "spaghetti", "penne", "macaroni", "linguine", "tagliatelle", "fusilli", "lasagne", "rigatoni"},
    "beans": {"beans", "chickpeas", "lentils"},
}

_DIET_SCHEMA = {
    "glutenfreediet": "gluten-free",
    "vegetariandiet": "vegetarian",
    "vegandiet": "vegan",
}
_DIET_WORDS = {
    "gluten-free": "gluten-free", "gluten free": "gluten-free", "glutenfree": "gluten-free",
    "dairy-free": "dairy-free", "dairy free": "dairy-free", "dairyfree": "dairy-free",
    "vegetarian": "vegetarian", "vegan": "vegan",
}


class _PageReader(HTMLParser):
    """Collects the JSON-LD script bodies and the site name from one page."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.scripts = []
        self.site_name = None
        self._in_ld = False
        self._buf = []

    def handle_starttag(self, tag, attrs):
        attrs = {k.lower(): (v or "") for k, v in attrs}
        if tag == "script" and attrs.get("type", "").split(";")[0].strip().lower() == "application/ld+json":
            self._in_ld = True
            self._buf = []
        elif tag == "meta" and attrs.get("property", "").lower() == "og:site_name" and attrs.get("content"):
            self.site_name = attrs["content"].strip()

    def handle_endtag(self, tag):
        if tag == "script" and self._in_ld:
            self.scripts.append("".join(self._buf))
            self._in_ld = False

    def handle_data(self, data):
        if self._in_ld:
            self._buf.append(data)


def read_page(html_text):
    reader = _PageReader()
    try:
        reader.feed(html_text)
        reader.close()
    except Exception:  # a page the HTML parser chokes on simply has no usable data
        pass
    return reader.scripts, reader.site_name


def _is_recipe(node):
    kind = node.get("@type")
    kinds = kind if isinstance(kind, list) else [kind]
    return any(isinstance(k, str) and k.rsplit("/", 1)[-1].lower() == "recipe" for k in kinds)


def _walk(value):
    if isinstance(value, dict):
        yield value
        for v in value.values():
            yield from _walk(v)
    elif isinstance(value, list):
        for v in value:
            yield from _walk(v)


def find_recipe_nodes(scripts):
    """Every Recipe object in the page's JSON-LD (plain, in a list, or inside an `@graph`). A script
    that is not valid JSON is skipped; the rest still count."""
    nodes = []
    for body in scripts:
        try:
            data = json.loads(body.strip())
        except (ValueError, RecursionError):
            continue
        nodes.extend(n for n in _walk(data) if _is_recipe(n))
    return nodes


def parse_duration_minutes(value):
    """ISO 8601 duration ("PT1H30M", "P0DT45M") -> whole minutes, or None when absent, zero or odd."""
    if not isinstance(value, str):
        return None
    m = re.fullmatch(r"P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?)?", value.strip().upper())
    if not m:
        return None
    days, hours, minutes, seconds = (float(g) if g else 0 for g in m.groups())
    total = round(days * 1440 + hours * 60 + minutes + seconds / 60)
    return total if 0 < total <= 10080 else None


def parse_servings(value):
    """recipeYield ("4", 4, "4 servings", ["4", "4 servings"], "4-6") -> the first whole number, 1..1000."""
    items = value if isinstance(value, list) else [value]
    for item in items:
        if isinstance(item, (int, float)) and not isinstance(item, bool):
            n = int(item)
        elif isinstance(item, str):
            m = re.search(r"\d+", item)
            if not m:
                continue
            n = int(m.group(0))
        else:
            continue
        if 1 <= n <= 1000:
            return n
    return None


def _strings(value):
    if isinstance(value, str):
        return [value]
    if isinstance(value, list):
        return [s for v in value for s in _strings(v)]
    if isinstance(value, dict):
        return _strings(value.get("name"))
    return []


def _http_url(value, base):
    if isinstance(value, list):
        value = value[0] if value else None
    if isinstance(value, dict):
        value = value.get("url")
    if not isinstance(value, str) or not value.strip():
        return None
    url = urldefrag(urljoin(base, value.strip()))[0]
    parts = urlparse(url)
    return url if parts.scheme in ("http", "https") and parts.netloc and len(url) <= 2000 else None


def build_tags(node, ingredient_names):
    tags = []

    def add(tag):
        tag = re.sub(r"\s+", " ", tag.strip().lower())
        if tag and len(tag) <= 40 and tag not in tags:
            tags.append(tag)

    for raw in _strings(node.get("suitableForDiet")):
        key = raw.rsplit("/", 1)[-1].lower()
        if key in _DIET_SCHEMA:
            add(_DIET_SCHEMA[key])
    for raw in _strings(node.get("recipeCategory")) + _strings(node.get("recipeCuisine")) + _strings(node.get("keywords")):
        for piece in re.split(r"[,;]", raw):
            piece = html.unescape(piece).strip().lower()
            if piece in _DIET_WORDS:
                add(_DIET_WORDS[piece])
            elif piece:
                add(piece)
    if "vegan" in tags:  # vegan food is, by definition, also vegetarian and dairy-free
        add("vegetarian")
        add("dairy-free")

    words = {w for name in ingredient_names for w in re.findall(r"[a-z]+", name.lower())}
    for main, options in _MAIN_WORDS.items():
        if words & options:
            add(main)
    return tags[:MAX_TAGS]


def recipe_id(source_url):
    """A stable id from the page address, so loading the same page again updates it, not duplicates it."""
    return "ix-" + hashlib.sha256(source_url.encode("utf-8")).hexdigest()[:16]


def normalise(node, page_url, site_name=None):
    """One Recipe node -> (record, None), or (None, reason) when it cannot be used."""
    title = " ".join(html.unescape(str(node.get("name") or "")).split())[:200]
    if not title:
        return None, "no title"
    servings = parse_servings(node.get("recipeYield"))
    if servings is None:
        return None, "no servings"  # a guess would mis-scale every ingredient
    raw_lines = node.get("recipeIngredient", node.get("ingredients"))
    ingredients = []
    for line in _strings(raw_lines)[:MAX_INGREDIENTS]:
        parsed = parse_ingredient_line(line)
        if parsed:
            ingredients.append({k: v for k, v in parsed.items() if v is not None})
    if not ingredients:
        return None, "no ingredients"
    source_url = _http_url(page_url, page_url)
    if not source_url:
        return None, "no usable page address"

    publisher = node.get("publisher")
    name = (_strings(publisher) or [None])[0] if publisher else None
    name = " ".join(html.unescape(name or site_name or (urlparse(source_url).hostname or "").removeprefix("www.")).split())[:200]

    record = {
        "id": recipe_id(source_url),
        "title": title,
        "servings": servings,
        "ingredients": ingredients,
        "tags": build_tags(node, [i["name"] for i in ingredients]),
        "sourceName": name,
        "sourceUrl": source_url,
    }
    image = _http_url(node.get("image"), page_url)
    if image:
        record["imageUrl"] = image
    prep = parse_duration_minutes(node.get("prepTime"))
    cook = parse_duration_minutes(node.get("cookTime"))
    if prep:
        record["prepMinutes"] = prep
    if cook:
        record["cookMinutes"] = cook
    if prep is None and cook is None:
        total = parse_duration_minutes(node.get("totalTime"))
        if total:
            record["cookMinutes"] = total
    return record, None


def parse_page(html_text, page_url):
    """The recipe on a page: ([record] or [], [reasons for anything skipped]). A page with no
    Recipe data gives ([], ["no recipe data"])."""
    scripts, site_name = read_page(html_text)
    nodes = find_recipe_nodes(scripts)
    if not nodes:
        return [], ["no recipe data"]
    records, skipped = [], []
    for node in nodes:
        record, reason = normalise(node, page_url, site_name)
        if not record:
            skipped.append(reason)
        elif records:
            # One page, one recipe: every record is keyed by its page address, so a roundup page
            # listing several recipes would collide. The first usable one is kept.
            skipped.append("more than one recipe on the page (kept the first)")
        else:
            records.append(record)
    return records, skipped
