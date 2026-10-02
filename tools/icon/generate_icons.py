"""Regenerate every Food Manager icon/graphic from the single source artwork.

Source: src/FoodManager.Flutter/assets/icon/icon_source.jpg (2048x2048, the
bag-with-carrot mark on a cream card). Run from the repo root:

    uv run --with pillow python tools/icon/generate_icons.py
    cd src/FoodManager.Flutter && dart run flutter_launcher_icons

The second step turns assets/icon/icon.png + icon_foreground.png into the
Android mipmaps/drawables (config in pubspec.yaml).
"""
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "src/FoodManager.Flutter"
SOURCE = APP / "assets/icon/icon_source.jpg"

# Flat colour of the source's inner card; also the adaptive-icon background
# (android/app/src/main/res/values/colors.xml, pubspec adaptive_icon_background).
CARD = (253, 248, 242)
INK = (44, 118, 88)  # the bag's dark green, for the feature-graphic wordmark


def bag_artwork(src: Image.Image) -> Image.Image:
    """Crop the bag+carrot artwork tightly out of the cream card."""
    # Only look inside the card so the outer frame/shadow isn't picked up.
    inner = src.crop((420, 300, 1640, 1640))
    diff = ImageChops.difference(inner, Image.new("RGB", inner.size, CARD))
    mask = diff.convert("L").point(lambda v: 255 if v > 24 else 0)
    l, t, r, b = mask.getbbox()
    pad = 6
    box = (l - pad, t - pad, r + pad, b + pad)
    # Soft alpha from distance to the card colour: the card has a faint gradient,
    # so near-card pixels fade out instead of leaving a visible crop rectangle.
    d = ImageChops.difference(inner.crop(box), Image.new("RGB", (box[2] - box[0], box[3] - box[1]), CARD))
    r_, g_, b_ = d.split()
    alpha = ImageChops.lighter(ImageChops.lighter(r_, g_), b_).point(lambda v: max(0, min(255, (v - 8) * 16)))
    art = inner.crop(box).convert("RGBA")
    art.putalpha(alpha)
    return art


def on_card(art: Image.Image, size, art_height: float, offset=(0, 0)) -> Image.Image:
    """Centre the artwork on a flat card-coloured canvas; art_height is a fraction of the canvas height."""
    w, h = size
    scale = art_height * h / art.height
    a = art.resize((round(art.width * scale), round(art.height * scale)), Image.LANCZOS)
    canvas = Image.new("RGB", size, CARD)
    canvas.paste(a, ((w - a.width) // 2 + offset[0], (h - a.height) // 2 + offset[1]), a)
    return canvas


def rounded(img: Image.Image, radius_frac: float) -> Image.Image:
    """Square image with transparent rounded corners (supersampled for smooth edges)."""
    s = img.width
    big = Image.new("L", (s * 4, s * 4), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, s * 4 - 1, s * 4 - 1), radius=radius_frac * s * 4, fill=255)
    out = img.convert("RGBA")
    out.putalpha(big.resize((s, s), Image.LANCZOS))
    return out


def save(img: Image.Image, *paths: Path, size=None):
    if size:
        img = img.resize((size, size), Image.LANCZOS)
    for p in paths:
        p.parent.mkdir(parents=True, exist_ok=True)
        img.save(p, optimize=True)
        print(f"  {p.relative_to(ROOT)} {img.size[0]}x{img.size[1]}")


def feature_graphic(art: Image.Image) -> Image.Image:
    w, h = 1024, 500
    g = Image.new("RGB", (w, h), CARD)
    tile = rounded(on_card(art, (300, 300), 0.78), 0.22)
    # soft outline so the tile reads against the same-coloured background
    border = Image.new("RGBA", (300, 300))
    ImageDraw.Draw(border).rounded_rectangle((0, 0, 299, 299), radius=66, outline=(232, 224, 210), width=3)
    tile.alpha_composite(border)
    g.paste(tile, (90, 100), tile)
    font = ImageFont.truetype(str(APP / "fonts/PlusJakartaSans-Variable.ttf"), 76)
    font.set_variation_by_axes([700])
    d = ImageDraw.Draw(g)
    text = "Food Manager"
    _, top, _, bottom = d.textbbox((0, 0), text, font=font)
    d.text((440, h // 2 - (top + bottom) // 2), text, font=font, fill=INK)
    return g


def main():
    src = Image.open(SOURCE).convert("RGB")
    art = bag_artwork(src)
    print(f"artwork crop {art.size}")

    # Android adaptive foreground: launcher XML insets it 16%, and the art must sit
    # inside the 66dp safe circle, so keep it well inside the canvas.
    save(on_card(art, (1024, 1024), 0.64), APP / "assets/icon/icon_foreground.png")
    # Legacy (pre-API-26) launcher icon: rounded card like the source.
    save(rounded(on_card(art, (1024, 1024), 0.74), 0.22), APP / "assets/icon/icon.png")

    # Square store/skill icons (Play and Alexa apply their own masks).
    store = on_card(art, (1024, 1024), 0.74)
    save(store, APP / "assets/icon/store_icon_512.png",
         APP / "android/fastlane/metadata/android/en-GB/images/icon.png",
         ROOT / "deploy/store-listing/icon-512.png",
         ROOT / "src/FoodManager.Alexa/skill-package/assets/images/en-GB_largeIconUri.png", size=512)
    save(store, APP / "assets/icon/icon-108px.png",
         ROOT / "src/FoodManager.Alexa/skill-package/assets/images/en-GB_smallIconUri.png", size=108)

    # In-app brand mark (FmAppMark in lib/design/core/app_mark.dart clips the corners).
    # Art fills more of the tile than the store icon so it reads at 32dp.
    save(on_card(art, (1024, 1024), 0.88), APP / "assets/icon/app_mark.png", size=192)

    # Web (manifest + favicon); maskable icons keep the art inside the 80% safe zone.
    rounded_web = rounded(on_card(art, (1024, 1024), 0.74), 0.22)
    save(rounded_web, APP / "web/icons/Icon-192.png", size=192)
    save(rounded_web, APP / "web/icons/Icon-512.png", size=512)
    maskable = on_card(art, (1024, 1024), 0.62)
    save(maskable, APP / "web/icons/Icon-maskable-192.png", size=192)
    save(maskable, APP / "web/icons/Icon-maskable-512.png", size=512)
    save(rounded(on_card(art, (1024, 1024), 0.86), 0.22), APP / "web/favicon.png", size=32)

    fg = feature_graphic(art)
    save(fg, APP / "assets/icon/feature_graphic_1024x500.png",
         APP / "android/fastlane/metadata/android/en-GB/images/featureGraphic.png",
         ROOT / "deploy/store-listing/feature-graphic-1024x500.png")


if __name__ == "__main__":
    main()
