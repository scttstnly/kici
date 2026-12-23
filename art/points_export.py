"""Per-frame head and neck points for every kici strip: where a hat sits, how the head is tilted, and
where a collar goes. Poses the rig without rendering (fast), so cosmetics can be drawn over any animation.

blender -b -P art/points_export.py -- RENDERS_DIR
  Reads the strip folders in RENDERS_DIR (<anim>_<variant>) and writes RENDERS_DIR/points.json:
    {"run_normal": {"head": [[x, y], ...], "angle": [deg, ...], "neck": [[x, y], ...]}, ...}
  x, y: frame pixels from the bottom-left of the 256 px frame (same camera as kici_render.py).
  head: the top of the head, between the ears (a hat's base). angle: the head's tilt, degrees
  counter-clockwise from upright as seen in the frame (the hat turns with it). neck: the collar's centre
  (under the chin: 80% of the way from the head's pivot to the chest).
  art/pack_sheets.py merges these into each strip's manifest entry.

Only the rig's skeleton matters here, so the weight variants (frail, overweight), the visitor and the
guest coats share the adult's points, and the age variants share the kitten's / the senior's (a guest
kitten is a kici kitten in a different coat). Strips that aren't kici_render anims (mouse, bird, vacuum,
the big head, the shopkeeper) are skipped.
"""
import bpy, json, math, os, re, sys
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kici_render as K
import age_render as A


def rig_of(variant):
    if variant in ("kitten", "sickkit") or variant.endswith("kit"):
        return "kitten"
    if variant in ("senior", "sickold") or variant.endswith("old"):
        return "senior"
    return "normal"


def to_px(w):
    return [round((w.x + K.ORTHO / 2) / K.ORTHO * K.RES, 1),
            round((w.z - (K.CAM_Z - K.ORTHO / 2)) / K.ORTHO * K.RES, 1)]


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    src = argv[0] if argv else os.environ.get("KICI_RENDERS", "build/renders")
    strips = {}
    for name in sorted(os.listdir(src)):
        if not re.match(r"^[a-z]+_[a-z]+$", name) or not os.path.isdir(os.path.join(src, name)):
            continue
        anim, variant = name.split("_")
        if anim in K.ANIMS:
            strips.setdefault((anim, rig_of(variant)), []).append(name)
    out = {}
    for rig in ("normal", "kitten", "senior"):
        sc, cel, ink = K.setup_scene()
        cat = A.AgedCat(rig, cel, ink) if rig != "normal" else K.Cat("normal", cel, ink)
        top = Vector((0, 0, K.HEAD_R * K.HEAD_S.z * 0.92))
        for (anim, r), names in sorted(strips.items()):
            if r != rig:
                continue
            n, fn = K.ANIMS[anim][0], K.ANIMS[anim][1]
            if hasattr(cat, "anim"):
                cat.anim = anim
            head, angle, neck = [], [], []
            for f in range(n):
                P = fn(f / n, f)
                cat.pose(P)
                bpy.context.view_layer.update()
                mh = cat.headc.matrix_world
                h = mh @ top
                up = (mh.to_3x3() @ Vector((0, 0, 1)))
                head.append(to_px(h))
                angle.append(round(math.degrees(math.atan2(-up.x, up.z)), 1))
                # the collar: under the chin, most of the way from the head's pivot to the chest
                nk = cat.neck.matrix_world.translation
                ch = cat.root.matrix_world @ Vector(P["chest"])
                neck.append(to_px(nk + (ch - nk) * 0.8))
            for nm in names:
                out[nm] = {"head": head, "angle": angle, "neck": neck}
            print(f"[points] {anim} ({rig}): {n} frames -> {len(names)} strips", flush=True)
    path = os.path.join(src, "points.json")
    json.dump(out, open(path, "w"), separators=(",", ":"))
    print(f"[points] wrote {len(out)} strips to {path}", flush=True)


if __name__ == "__main__":
    main()
