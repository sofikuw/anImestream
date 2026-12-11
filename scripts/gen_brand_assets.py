#!/usr/bin/env python3
"""Regenerate the Divergent splash and store artwork from the branch icon.

`flutter_launcher_icons` owns the launcher mipmaps. This script owns the pieces
that it does not: the Android splash canvas (which is what the user sees while
the app opens) and the Fastlane store graphics. Both were the last place the
upstream green swirl survived after the mint rebrand.

The source of truth is `branches/divergent/icon/logo_foreground_splash.png`. It
may be either a full-bleed 512px disc or the padded 1152px canvas this script
writes; a source at or above 1024px is treated as already padded. Output is
byte-for-byte reproducible, so running this twice is a no-op.

    python3 scripts/gen_brand_assets.py
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
BRANCH = ROOT / "branches/divergent/icon"
ASSETS = ROOT / "lib/assets/icons"
RES = ROOT / "android/app/src/main/res"
FASTLANE = ROOT / "fastlane/metadata/android/en-US/images"

# Android buckets: 1x, 1.5x, 2x, 3x, 4x.
DENSITIES = {
    "mdpi": 1,
    "hdpi": 1.5,
    "xhdpi": 2,
    "xxhdpi": 3,
    "xxxhdpi": 4,
}

# flutter_native_splash sizes the splash canvas from the source at xxxhdpi.
# 1152px / 4 = 288dp, the size the old green splash used.
SPLASH_CANVAS = 1152
# The mark occupied 512 of 1152 px in the old splash (~128dp visible). Keep the
# same optical size so only the artwork changes, not the layout.
MARK_FRACTION = 512 / 1152
DARK = (24, 24, 24, 255)
MINT = (94, 234, 212, 255)


def load(path: Path) -> Image.Image:
    return Image.open(path).convert("RGBA")


def compose_splash(source: Image.Image) -> Image.Image:
    """Place a full-bleed mark on the padded 1152px splash canvas."""
    canvas = Image.new("RGBA", (SPLASH_CANVAS, SPLASH_CANVAS), (0, 0, 0, 0))
    side = round(SPLASH_CANVAS * MARK_FRACTION)
    mark = source.resize((side, side), Image.LANCZOS)
    offset = (SPLASH_CANVAS - side) // 2
    canvas.alpha_composite(mark, (offset, offset))
    return canvas


def write_splash(splash: Image.Image) -> None:
    for bucket, scale in DENSITIES.items():
        size = round(288 * scale)
        image = splash.resize((size, size), Image.LANCZOS)
        for folder in (f"drawable-{bucket}", f"drawable-night-{bucket}"):
            target = RES / folder
            target.mkdir(parents=True, exist_ok=True)
            image.save(target / "splash.png")
            image.save(target / "android12splash.png")


def write_feature_graphic() -> None:
    width, height = 1024, 500
    background = Image.new("RGBA", (width, height), DARK)
    draw = ImageDraw.Draw(background)
    for y in range(height):
        # A near-black field that warms very slightly toward the bottom.
        t = y / height
        draw.line(
            [(0, y), (width, y)],
            fill=(24 + int(6 * t), 24 + int(10 * t), 24 + int(8 * t), 255),
        )

    mark_side = 280
    mark = load(ASSETS / "app_icon_mint.png").resize((mark_side, mark_side), Image.LANCZOS)
    background.alpha_composite(mark, (72, (height - mark_side) // 2))

    title_font = ImageFont.truetype(str(ROOT / "lib/assets/fonts/Inter-Bold.ttf"), 96)
    tagline_font = ImageFont.truetype(str(ROOT / "lib/assets/fonts/Inter-Regular.ttf"), 34)
    draw = ImageDraw.Draw(background)
    draw.text((404, 142), "Divergent", font=title_font, fill=(255, 255, 255, 255))
    draw.text(
        (410, 272),
        "Anime and manga, in one place.",
        font=tagline_font,
        fill=MINT,
    )
    background.convert("RGB").save(FASTLANE / "featureGraphic.png", quality=95)


def main() -> None:
    source = load(BRANCH / "logo_foreground_splash.png")
    if source.width >= 1024:
        splash = source.resize((SPLASH_CANVAS, SPLASH_CANVAS), Image.LANCZOS)
    else:
        splash = compose_splash(source)

    # The padded canvas is written back to the branch directory too, so
    # branches/apply-identity.sh copies the same image the build actually ships.
    splash.save(BRANCH / "logo_foreground_splash.png")
    splash.save(ASSETS / "logo_foreground_splash.png")
    write_splash(splash)

    for name in (
        "logo.png",
        "logo_background.png",
        "logo_foreground.png",
        "logo_monochrome.png",
    ):
        (ASSETS / name).write_bytes((BRANCH / name).read_bytes())

    FASTLANE.mkdir(parents=True, exist_ok=True)
    # The store icon is the square brand mark: a disc on transparency reads as a
    # round icon on a white store listing with an invisible halo.
    load(ASSETS / "logo.png").resize((512, 512), Image.LANCZOS).save(
        FASTLANE / "icon.png"
    )
    write_feature_graphic()

    print("wrote splash, launcher sources, store icon and feature graphic")


if __name__ == "__main__":
    main()
