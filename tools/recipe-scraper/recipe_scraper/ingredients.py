"""One ingredient line -> {quantity, unit, name}. A Python port of the app's
`lib/models/ingredient_parser.dart`, so a scraped line reads the same as a pasted one. Forgiving: a
line it cannot read as an amount is kept whole as the name, so nothing is lost."""

import html
import re

_UNICODE_FRACTIONS = {
    "¼": 0.25, "½": 0.5, "¾": 0.75, "⅓": 1 / 3, "⅔": 2 / 3,
    "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875,
}

_UNITS = {
    "g", "kg", "mg", "ml", "l", "cl", "dl", "litre", "litres", "liter", "liters", "oz", "lb", "lbs",
    "tsp", "tbsp", "cup", "cups", "pinch", "pinches", "dash", "clove", "cloves", "tin", "tins", "can",
    "cans", "bunch", "bunches", "slice", "slices", "pack", "packs", "packet", "packets", "handful",
    "handfuls", "sprig", "sprigs", "stick", "sticks", "piece", "pieces", "head", "heads", "thumb",
}

_GLYPH = re.compile(r"^(\d+)?\s*([" + "".join(_UNICODE_FRACTIONS) + r"])")
_BULLET = re.compile(r"^\s*(?:[-*•·–]+|\d+[.)])\s+")
_NUMBER = re.compile(r"^(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?|\.\d+)")
_WORD = re.compile(r"^([A-Za-z]+)\.?(?=\s|$)")


def _to_number(text):
    text = text.strip()
    if " " in text:
        whole, frac = text.split(None, 1)
        return float(whole) + _to_number(frac)
    if "/" in text:
        top, bottom = text.split("/")
        return float(top) / float(bottom) if float(bottom) else None
    return float(text)


def parse_ingredient_line(line):
    """Returns {"quantity": float|None, "unit": str|None, "name": str}, or None for an empty line."""
    original = re.sub(r"\s+", " ", html.unescape(line or "")).strip()
    text = _BULLET.sub("", original).strip()
    if not text or re.fullmatch(r"[-*•·–]+", text):
        return None

    glyph = _GLYPH.match(text)
    if glyph:
        whole = float(glyph.group(1) or 0)
        text = f"{whole + _UNICODE_FRACTIONS[glyph.group(2)]} " + text[glyph.end():]
    text = text.strip()

    quantity = None
    number = _NUMBER.match(text)
    if number:
        try:
            quantity = _to_number(number.group(0))
        except (ValueError, ZeroDivisionError):
            quantity = None
        text = text[number.end():]
        # "2-3 cloves" is a range: keep the first number, drop the rest.
        text = re.sub(r"^\s*[-–]\s*\d+(?:\.\d+)?", "", text)
    text = text.strip()

    unit = None
    word = _WORD.match(text)
    if word and word.group(1).lower() in _UNITS:
        unit = word.group(1)
        text = text[word.end():].strip()
        text = re.sub(r"^of\s+", "", text, flags=re.IGNORECASE)

    if not text:
        # "2" or "3 cups" alone: nothing to name, so keep what was written.
        return {"quantity": None, "unit": None, "name": _BULLET.sub("", original).strip()}
    if quantity is not None:
        quantity = round(quantity, 4)
    return {"quantity": quantity, "unit": unit, "name": text[:200]}
