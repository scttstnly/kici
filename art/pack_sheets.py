#!/usr/bin/env python3
"""Pack Blender frames (one folder per anim_variant) into single-row sprite strips + sprites.json.

usage: art/pack_sheets.py [RENDERS_DIR] [OUT_DIR]
defaults: $KICI_RENDERS (or build/renders)  ->  Resources/Sprites
Anchors are derived from the render camera in kici_render.py (ground line) and measured for climb and
climbdown (wall line = right-most opaque column across the strip). Strip names are <anim>_<variant>
(variants include "visitor", the stray cat); mouse_/bird_/vacuum_ strips use the small-critter camera.
keeper_ strips (the shopkeeper, shop_render.py) rest on the frame's bottom edge: anchor [0.5, 0].
Props: every PNG in RENDERS/props is packed. A prop with props/<name>.json gets those fields merged into
its manifest entry (box: frameSize, anchor, rimPt; bag: frameSize, anchor, mouthPt, heightPt, lengthPt;
bowl/bowlfull: widthPt, eatOffsetPt; litter/litterused: widthPt, heightPt; kiosk pieces: frameSize,
anchor; ...). A props/<name>.json with no PNG of its own (kiosk.json: the kiosk set's layer order and
measurements) is copied into the manifest as a top-level key of that name.
"""
import json, os, re, shutil, sys
# Strips also get "head", "angle" and "neck" (per frame: hat point and head tilt, collar point, in frame
# pixels from the bottom-left) when RENDERS/points.json (art/points_export.py) has them.
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SRC = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("KICI_RENDERS", os.path.join(ROOT, "build", "renders"))
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "Resources", "Sprites")

# keep in sync with kici_render.py
RES, ORTHO, CAM_Z = 256, 1.6, 0.62
GROUND_V = (0 - (CAM_Z - ORTHO / 2)) / ORTHO          # ground line as a fraction from the bottom
CLIMB_ROOT_Z = 0.42
CLIMB_V = (CLIMB_ROOT_Z - (CAM_Z - ORTHO / 2)) / ORTHO
PROP_GROUND_V = (0 - (0.32 - 0.8 / 2)) / 0.8
SCRAMBLE_LEDGE = (0.30, 0.62)                         # keep in sync with kici_render.py
SCRAMBLE_ANCHOR = [round((SCRAMBLE_LEDGE[0] + ORTHO / 2) / ORTHO, 4),
                   round((SCRAMBLE_LEDGE[1] - (CAM_Z - ORTHO / 2)) / ORTHO, 4)]
# rev 19 edge poses (keep in sync with kici_render.py): the edge she lies on / leans round is the anchor
def _world_anchor(x, z):
    return [round((x + ORTHO / 2) / ORTHO, 4), round((z - (CAM_Z - ORTHO / 2)) / ORTHO, 4)]
EDGE_ANCHORS = {"hangpeek": _world_anchor(0.10, 0.55), "draped": _world_anchor(0.10, 0.30),
                "peekedge": _world_anchor(0.06, 0.0)}
# per-frame head-top / head angle / neck points (art/points_export.py), merged into each strip's entry
POINTS = {}
_pp = os.path.join(SRC, "points.json")
if os.path.exists(_pp):
    POINTS = json.load(open(_pp))

os.makedirs(OUT, exist_ok=True)
for f in os.listdir(OUT):
    if f.endswith(".png") or f == "sprites.json":
        os.remove(os.path.join(OUT, f))

manifest = {"frameSize": RES, "scale": 2.0, "fps": 24.0, "anims": {}, "props": {}}
for name in sorted(os.listdir(SRC)):
    d = os.path.join(SRC, name)
    if not os.path.isdir(d) or name == "props" or not re.match(r"^[a-z]+_[a-z]+$", name):
        continue
    frames = sorted(f for f in os.listdir(d) if f.endswith(".png"))
    ims = [Image.open(os.path.join(d, f)).convert("RGBA") for f in frames]
    fs = ims[0].width
    strip = Image.new("RGBA", (fs * len(ims), fs), (0, 0, 0, 0))
    for i, im in enumerate(ims):
        strip.paste(im, (i * fs, 0))
    anim = name.split("_")[0]
    extra = {} if fs == RES else {"frameSize": fs}
    if anim in ("bigmeow", "bigidle", "keeper"):
        anchor = [0.5, 0.0]                      # big_render.py / shop_render.py: paws on the frame's bottom edge
    elif anim in ("mouse", "bird", "vacuum"):
        anchor = [0.5, round((0 - (0.30 - 0.8 / 2)) / 0.8, 4)]   # mouse camera: ortho 0.8 centred at z 0.30
    elif anim in EDGE_ANCHORS:
        anchor = EDGE_ANCHORS[anim]
    elif anim in ("climb", "climbdown", "wallrun", "climbup"):
        right = 0
        # climbup is the climb with her head turned up: it takes the climb's own wall line (same variant),
        # so switching between them never shifts her on the wall
        bb = ims
        if anim == "climbup":
            cd = os.path.join(SRC, "climb_" + name.split("_")[1])
            if os.path.isdir(cd):
                bb = [Image.open(os.path.join(cd, f)).convert("RGBA") for f in sorted(os.listdir(cd)) if f.endswith(".png")]
        for im in bb:
            bbox = im.getchannel("A").point(lambda a: 255 if a > 40 else 0).getbbox()
            if bbox:
                right = max(right, bbox[2])
        anchor = [round(right / RES - 0.02, 4), round(CLIMB_V, 4)]
    elif anim == "dangle":
        # anchor at the scruff: top of the silhouette, horizontally at the neck
        top = RES
        for im in ims:
            bb = im.getchannel("A").point(lambda a: 255 if a > 40 else 0).getbbox()
            if bb: top = min(top, bb[1])
        band = ims[0].getchannel("A").crop((0, top, RES, top + 24)).point(lambda a: 255 if a > 40 else 0).getbbox()
        cx = (band[0] + band[2]) / 2 if band else RES / 2
        sv = 1 - (top + 14) / RES
        anchor = [round(cx / RES, 4), round(sv, 4)]
        extra["dropPt"] = round((sv - (0.26 - (CAM_Z - ORTHO / 2)) / ORTHO) * RES / 2, 1)
    elif anim == "scramble":
        anchor = SCRAMBLE_ANCHOR                      # the window corner the paws hook over
    else:
        anchor = [0.5, round(GROUND_V, 4)]
    pts = POINTS.get(name)
    if pts and len(pts.get("head", [])) == len(ims):
        extra.update(head=pts["head"], angle=pts["angle"], neck=pts["neck"])
    strip.save(os.path.join(OUT, f"{name}.png"), optimize=True)
    manifest["anims"][name] = {"file": f"{name}.png", "frames": len(ims), "cols": len(ims), "loop": True,
                               "anchor": anchor, **extra}
    print(f"{name}: {len(ims)} frames anchor={anchor}")

# Props: single frames in RENDERS/props. Small props share the mouse camera (128 px, ortho 0.8, z 0.32);
# a prop with its own camera (box, ball, post) writes props/<name>.json with frameSize/anchor and extras
# (rimPt; radiusPt; heightPt, columnRadiusPt).
PROP_ANCHOR_X = {"toy": 0.5 + 0.06 / 0.8}                # toy camera is offset 0.06 left
PROP_DIR = os.path.join(SRC, "props")
names = sorted(os.listdir(PROP_DIR)) if os.path.isdir(PROP_DIR) else []
pngs = {f[:-4] for f in names if f.endswith(".png")}
for prop in sorted(pngs):
    Image.open(os.path.join(PROP_DIR, f"{prop}.png")).save(os.path.join(OUT, f"{prop}.png"), optimize=True)
    entry = {"file": f"{prop}.png", "frames": 1, "cols": 1, "loop": False,
             "anchor": [round(PROP_ANCHOR_X.get(prop, 0.5), 4), round(PROP_GROUND_V, 4)]}
    meta = os.path.join(PROP_DIR, f"{prop}.json")
    if os.path.exists(meta):
        entry.update(json.load(open(meta)))
    manifest["props"][prop] = entry
    print(f"prop {prop}: {entry}")
# a json with no picture of its own describes a set of props (kiosk.json)
for f in names:
    if f.endswith(".json") and f[:-5] not in pngs:
        manifest[f[:-5]] = json.load(open(os.path.join(PROP_DIR, f)))
        print(f"set {f[:-5]}: {manifest[f[:-5]]}")

json.dump(manifest, open(os.path.join(OUT, "sprites.json"), "w"), indent=1, sort_keys=True)
shutil.copy(os.path.join(HERE, "palette.json"), os.path.join(OUT, "palette.json"))
print(f"wrote {len(manifest['anims'])} strips to {OUT}")
