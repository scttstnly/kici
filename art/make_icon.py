#!/usr/bin/env python3
"""Composite the Blender icon art (art/icon_render.py) into a macOS app icon.

usage: art/make_icon.py ICON_ART.png
writes Support/AppIcon.png (1024) and Support/AppIcon.icns.
Layout follows the macOS icon grid: 824 px rounded-square body centred on a 1024 canvas, soft shadow.
"""
import os, sys
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "build", "icon_art.png")
CANVAS, BODY, SS = 1024, 824, 4
TOP, BOTTOM = (196, 230, 244), (160, 209, 230)      # pastel sky, from the palette's bowl blue


def squircle_mask(size, n=5.0, ss=SS):
    """Superellipse |x|^n + |y|^n = 1, close to Apple's continuous-corner rounded square."""
    big = size * ss
    m = Image.new("L", (big, big), 0)
    px = m.load()
    r = big / 2
    for y in range(big):
        dy = abs((y + 0.5 - r) / r) ** n
        if dy >= 1:
            continue
        half = (1 - dy) ** (1 / n) * r
        x0, x1 = int(r - half), int(r + half)
        for x in range(max(x0, 0), min(x1, big)):
            px[x, y] = 255
    return m.resize((size, size), Image.LANCZOS)


mask = squircle_mask(BODY)
body = Image.new("RGBA", (BODY, BODY))
grad = ImageDraw.Draw(body)
for y in range(BODY):
    t = y / (BODY - 1)
    grad.line([(0, y), (BODY, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)) + (255,))
art = Image.open(ART).convert("RGBA").resize((int(BODY * 1.04), int(BODY * 1.04)), Image.LANCZOS)
body.alpha_composite(art, (int(-BODY * 0.02), int(BODY * 0.06)))
body.putalpha(mask)

icon = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
shadow = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
sh = Image.new("RGBA", (BODY, BODY), (30, 20, 10, 80))
sh.putalpha(mask.point(lambda a: a * 80 // 255))
off = (CANVAS - BODY) // 2
shadow.alpha_composite(sh, (off, off + 14))
icon.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(18)))
icon.alpha_composite(body, (off, off))

out_png = os.path.join(ROOT, "Support", "AppIcon.png")
icon.save(out_png, optimize=True)
icon.save(os.path.join(ROOT, "Support", "AppIcon.icns"),
          sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])
print("wrote", out_png, "and AppIcon.icns")
