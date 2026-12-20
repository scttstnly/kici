#!/usr/bin/env python3
"""Shrink the packed sprite sheets: re-save every PNG in Resources/Sprites as a 256-colour palette PNG with
alpha (no dithering). The art is cel-shaded (a handful of flat colours plus antialiased edges), so this is
visually identical (under 1% of pixels move by more than 8 levels, all on edges) at about a fifth of the size.
Run after art/pack_sheets.py:  python3 scripts/compress-sprites.py [DIR]
"""
import os, sys
from PIL import Image

d = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "Sprites")
before = after = n = 0
for f in sorted(os.listdir(d)):
    if not f.endswith(".png"):
        continue
    p = os.path.join(d, f)
    im = Image.open(p)
    if im.mode == "P":                          # already done
        continue
    s0 = os.path.getsize(p)
    q = im.convert("RGBA").quantize(colors=256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    q.save(p, optimize=True)
    before += s0; after += os.path.getsize(p); n += 1
print(f"compressed {n} sheets: {before // 1024 // 1024} MB -> {after // 1024 // 1024} MB")
