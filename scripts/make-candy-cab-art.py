"""Original artwork for the candy arcade cabinet (artwork/candy-cab/).

The downloaded cabinet model (docs/license-evidence/candy-cab.json) carries
third-party logos and game art that can't ship. This draws CRT XR's own
replacements at the same sizes, so they drop onto the model's existing UVs:
the marquee badge and strip, the side stripes, the control panel overlay, the
topper card, the instruction strip and the mains caution seal.

Only the control panel's plate outline is taken from the source texture (its
black button panels line up with the buttons), filled solid with the lettering
removed; everything visible is drawn here. Every image is saved the right way
up, so it can be edited in any image editor (scripts/prepare-candy-cab.gd
turns the model's UVs to match). Guides showing where each face lands are in
artwork/candy-cab/guides/; see artwork/candy-cab/README.md.
Deterministic; CC0-1.0, like the other generated assets.

The marquee badge and strip, the control panel overlay and the instruction
strip are now drawn by hand (HAND_DRAWN): this leaves those files alone.

    python scripts/make-candy-cab-art.py
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "build/candy-cab-source/textures"
OUT = ROOT / "artwork/candy-cab"
FONT = str(ROOT / "assets/fonts/DotGothic16.ttf")

CREAM = (242, 236, 222)
CORAL = (232, 84, 92)
TEAL = (38, 170, 168)
SUN = (246, 192, 64)
INK = (24, 26, 32)
SILVER = (172, 176, 184)
## Drawn by hand since; never overwritten here.
HAND_DRAWN = {"marquee_badge.png", "marquee_upper.png", "control_panel.png", "instruction.png"}


def font(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(FONT, size)


def save(image: Image.Image, name: str) -> None:
    if name in HAND_DRAWN:
        return
    OUT.mkdir(parents=True, exist_ok=True)
    image.save(OUT / name, optimize=True)


def centred(draw: ImageDraw.ImageDraw, box, text: str, size: int, fill, stroke=0, stroke_fill=None) -> None:
    f = font(size)
    l, t, r, b = draw.textbbox((0, 0), text, font=f, stroke_width=stroke)
    x = box[0] + (box[2] - box[0] - (r - l)) / 2 - l
    y = box[1] + (box[3] - box[1] - (b - t)) / 2 - t
    draw.text((x, y), text, font=f, fill=fill, stroke_width=stroke, stroke_fill=stroke_fill)


def stripes(draw: ImageDraw.ImageDraw, width: int, top: int, bands, slant: int) -> None:
    """Horizontal bands with slanted ends, like a cabinet's side stripe."""
    y = top
    for height, colour in bands:
        draw.polygon([(slant, y), (width - 1, y), (width - 1 - slant, y + height), (0, y + height)], fill=colour)
        y += height + 6


def marquee_badge() -> None:
    image = Image.new("RGBA", (1024, 512), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((8, 8, 1015, 503), radius=48, fill=INK)
    draw.rounded_rectangle((28, 28, 995, 483), radius=36, fill=CREAM)
    for i, colour in enumerate([CORAL, SUN, TEAL]):
        draw.rectangle((28, 330 + i * 34, 995, 352 + i * 34), fill=colour)
    centred(draw, (28, 50, 995, 300), "CRT XR", 230, INK)
    centred(draw, (28, 430, 995, 480), "SIT-DOWN VIDEO GAME", 40, INK)
    save(image, "marquee_badge.png")


def marquee_upper() -> None:
    image = Image.new("RGB", (1024, 128), INK)
    draw = ImageDraw.Draw(image)
    for i in range(-4, 40):
        x = i * 34
        draw.polygon([(x, 0), (x + 16, 0), (x + 16 + 40, 127), (x + 40, 127)], fill=[CORAL, SUN, TEAL][i % 3])
    draw.rectangle((0, 0, 1023, 10), fill=CREAM)
    draw.rectangle((0, 117, 1023, 127), fill=CREAM)
    save(image, "marquee_upper.png")


def side(name: str) -> None:
    image = Image.new("RGBA", (2048, 256), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    stripes(draw, 2048, 40, [(70, TEAL + (255,)), (26, CORAL + (255,)), (18, SUN + (255,))], 120)
    save(image, name)


def control_panel() -> None:
    # Plate outline from the source texture: its light frame and dark button
    # panels, with lettering closed up so only the shapes remain.
    source = Image.open(SOURCE / "astro_cpo_2l6b_3.png").convert("RGB")
    grey = source.convert("L")
    dark = grey.point(lambda v: 255 if v < 60 else 0)
    dark = dark.filter(ImageFilter.MaxFilter(15)).filter(ImageFilter.MinFilter(15))
    image = Image.new("RGB", source.size, SILVER)
    image.paste(INK, mask=dark)
    draw = ImageDraw.Draw(image)
    w, h = image.size
    # Our own markings: thin candy rules over each player's buttons, and 1P/2P.
    for x0, x1 in [(80, 800), (1248, 1968)]:
        for i, colour in enumerate([CORAL, SUN, TEAL]):
            draw.rectangle((x0, 140 + i * 18, x1, 148 + i * 18), fill=colour)
    centred(draw, (840, 300, 1020, 380), "1P", 56, CREAM)
    centred(draw, (1028, 300, 1208, 380), "2P", 56, CREAM)
    save(image, "control_panel.png")


def topper() -> None:
    image = Image.new("RGB", (1024, 512), CREAM)
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, 1023, 511), outline=INK, width=16)
    for i, colour in enumerate([CORAL, SUN, TEAL]):
        draw.rectangle((16, 380 + i * 30, 1007, 398 + i * 30), fill=colour)
    centred(draw, (16, 40, 1007, 200), "NOW PLAYING", 110, INK)
    centred(draw, (16, 210, 1007, 330), "1 CREDIT  ·  2 PLAYERS", 64, CORAL)
    save(image, "topper.png")


def instruction() -> None:
    image = Image.new("RGB", (1024, 256), INK)
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, 1023, 30), fill=CREAM)
    for i, colour in enumerate([CORAL, SUN, TEAL]):
        draw.rectangle((40, 60 + i * 14, 984, 66 + i * 14), fill=colour)
    centred(draw, (0, 120, 1024, 240), "INSERT COIN  ·  PRESS START", 60, CREAM)
    save(image, "instruction.png")


def caution() -> None:
    image = Image.new("RGB", (128, 128), CORAL)
    draw = ImageDraw.Draw(image)
    draw.rectangle((6, 6, 121, 121), outline=SUN, width=6)
    centred(draw, (0, 18, 128, 64), "100V", 34, SUN)
    centred(draw, (0, 66, 128, 112), "AC", 34, CREAM)
    save(image, "caution.png")


def main() -> None:
    marquee_badge()
    marquee_upper()
    side("side_left.png")
    side("side_right.png")
    control_panel()
    topper()
    instruction()
    caution()
    print("Wrote candy cabinet artwork to", OUT)


if __name__ == "__main__":
    main()
