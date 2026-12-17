#!/usr/bin/env python3
"""Generates DaddyPower's bundled 64x64 RGBA art (Media/gorilla*.tga, Media/icons/*.tga).

Pass a directory as the first argument to also write PNG previews there.
"""
import math
import os
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageMath

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(ROOT, "Media")
ASSETS = os.path.join(ROOT, "assets")
ICONS = os.path.join(MEDIA, "icons")
PREVIEW = sys.argv[1] if len(sys.argv) > 1 else None
os.makedirs(ICONS, exist_ok=True)

S = 256
W = 24
WHITE = (255, 255, 255, 255)
CLEAR = (0, 0, 0, 0)


def save(path, img, name):
    small = img.resize((64, 64), Image.Resampling.LANCZOS)
    small.save(path, compression=None)
    if PREVIEW:
        small.resize((256, 256), Image.Resampling.NEAREST).save(os.path.join(PREVIEW, name + ".png"))


def save_glyph(name, draw_fn):
    img = Image.new("RGBA", (S, S), CLEAR)
    draw_fn(ImageDraw.Draw(img), img)
    save(os.path.join(ICONS, name + ".tga"), img, name)


def round_cap(d, pts, width=W):
    r = width // 2
    for i in range(len(pts) - 1):
        d.line([pts[i], pts[i + 1]], fill=WHITE, width=width)
    for x, y in pts:
        d.ellipse([x - r, y - r, x + r, y + r], fill=WHITE)


def gear(d, _):
    c = S / 2
    for i in range(8):
        a = math.radians(i * 45)
        x, y = c + math.cos(a) * 84, c + math.sin(a) * 84
        d.ellipse([x - 22, y - 22, x + 22, y + 22], fill=WHITE)
    d.ellipse([c - 80, c - 80, c + 80, c + 80], fill=WHITE)
    d.ellipse([c - 34, c - 34, c + 34, c + 34], fill=CLEAR)


def auto_assign(d, _):
    for x, y, radius in [(100, 146, 98), (194, 54, 46), (212, 188, 34)]:
        inset = radius // 3
        d.polygon([(x, y - radius), (x + inset, y - inset), (x + radius, y),
                   (x + inset, y + inset), (x, y + radius), (x - inset, y + inset),
                   (x - radius, y), (x - inset, y - inset)], fill=WHITE)


def sync(d, _):
    box = [52, 52, 204, 204]
    d.arc(box, start=200, end=340, fill=WHITE, width=W)
    d.arc(box, start=20, end=160, fill=WHITE, width=W)
    d.polygon([(214, 60), (222, 132), (156, 112)], fill=WHITE)
    d.polygon([(42, 196), (34, 124), (100, 144)], fill=WHITE)


def clean(img):
    """Keep the head only: solid core, minus keying specks and the colored fringe."""
    alpha = img.getchannel("A").point(lambda v: 255 if v > 127 else 0)
    core = alpha.filter(ImageFilter.MinFilter(7))  # drops specks and the 3px rim
    body = core.filter(ImageFilter.MaxFilter(5))  # grows back to a 1px trim
    # Refill the rim with color from just inside, so no keyed color survives.
    blur = ImageFilter.GaussianBlur(4)
    weight = core.filter(blur)
    solid = Image.composite(img.convert("RGB"), Image.new("RGB", img.size), core).filter(blur)
    rim = Image.merge("RGB", [ImageMath.lambda_eval(lambda e: e["convert"](e["min"](e["c"] * 255 / e["max"](e["w"], 1), 255), "L"),
                                                    c=c, w=weight) for c in solid.split()])
    out = Image.composite(img.convert("RGB"), rim, core).convert("RGBA")
    out.putalpha(body.filter(ImageFilter.GaussianBlur(1)))
    return out


def logo():
    """The silverback: addon icon, large in-game art and the CurseForge icon."""
    art = clean(Image.open(os.path.join(ASSETS, "alternates", "gorilla-uncleaned.png")).convert("RGBA"))
    art.save(os.path.join(ASSETS, "daddypower-gorilla.png"))
    left, top, right, bottom = art.getchannel("A").point(lambda v: 255 if v > 127 else 0).getbbox()
    side = int(max(right - left, bottom - top) * 1.04)
    x, y = (left + right - side) // 2, (top + bottom - side) // 2
    square = Image.new("RGBA", (side, side), CLEAR)
    square.paste(art, (-x, -y))
    for name, size in (("gorilla", 64), ("gorilla-large", 128)):
        small = square.resize((size, size), Image.Resampling.LANCZOS)
        small.save(os.path.join(MEDIA, name + ".tga"), compression=None)
        if PREVIEW:
            small.save(os.path.join(PREVIEW, name + ".png"))
    square.resize((400, 400), Image.Resampling.LANCZOS).save(os.path.join(ASSETS, "daddypower-gorilla-curseforge.png"))


if __name__ == "__main__":
    save_glyph("close", lambda d, _: (round_cap(d, [(64, 64), (192, 192)]), round_cap(d, [(192, 64), (64, 192)])))
    save_glyph("down", lambda d, _: round_cap(d, [(56, 94), (128, 166), (200, 94)]))
    save_glyph("settings", gear)
    save_glyph("sync", sync)
    save_glyph("auto-assign", auto_assign)
    logo()
