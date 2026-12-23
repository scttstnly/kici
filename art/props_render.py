"""kici's props, batch 2 (v0.13+): toys, furniture, cosmetics and little critters for the 80-item list.

  ~/bin/blender -b -P art/props_render.py -- OUT [name,name,...|all]

Writes OUT/props/<name>.png (+ <name>.json: frameSize, anchor, sizePt and any extra geometry) in the format
art/pack_sheets.py reads, in the same cel style as the props in kici_render.py (whose helpers this imports:
set KICI_RENDER_LIB to load a frozen copy of kici_render.py + palette.json instead of art/'s own).

Every prop is on a square canvas (the app's prop panel is square): `anchor` is [x, y] as fractions from the
bottom-left. Units: 1 world unit = 80 pt; sizes below are in pt. A few soft, see-through things (bubble,
firefly, raindrop) are drawn without Blender: run with plain python3 -- python3 art/props_render.py OUT soft.
"""
import json, math, os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))
U = 1 / 80                                     # world units per pt
M = 5                                          # canvas margin, pt (room for the ink line)


def _out(argv):
    return argv[0] if argv else os.environ.get("KICI_RENDERS", "build/renders")


# ---------------------------------------------------------------- the soft ones (no Blender)
def soft_props(out):
    from PIL import Image, ImageDraw, ImageFilter
    SS = 8                                     # supersampling
    d = os.path.join(out, "props")
    os.makedirs(d, exist_ok=True)

    def save(name, img, size_pt, extra=None):
        px = size_pt * 2
        img = img.resize((px, px), Image.LANCZOS)
        img.save(os.path.join(d, f"{name}.png"))
        meta = {"frameSize": px, "anchor": [0.5, 0.5], "sizePt": [size_pt, size_pt]}
        meta.update(extra or {})
        json.dump(meta, open(os.path.join(d, f"{name}.json"), "w"), indent=1)

    # bubble: see-through, a lilac rim, a rainbow sheen on the upper left, two highlights
    S = 24 * 2 * SS
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    g = ImageDraw.Draw(im)
    c, r = S / 2, 10 * 2 * SS
    g.ellipse((c - r, c - r, c + r, c + r), fill=(235, 240, 255, 38))
    for i, col in enumerate(((255, 154, 181), (207, 198, 238), (168, 216, 234), (191, 232, 214))):
        rr = r - (1.0 + i * 1.3) * 2 * SS
        g.arc((c - rr, c - rr, c + rr, c + rr), 150 + i * 6, 250 - i * 4, fill=col + (190,), width=int(1.2 * 2 * SS))
    g.ellipse((c - r, c - r, c + r, c + r), outline=(169, 158, 214, 215), width=int(1.0 * 2 * SS))
    hx, hy = c - r * 0.42, c - r * 0.45
    g.ellipse((hx - r * 0.2, hy - r * 0.13, hx + r * 0.2, hy + r * 0.13), fill=(255, 255, 255, 235))
    g.ellipse((c + r * 0.38, c + r * 0.38, c + r * 0.52, c + r * 0.5), fill=(255, 255, 255, 170))
    save("bubble", im, 24, {"radiusPt": 10})

    # firefly: a warm core and a soft glow
    S = 16 * 2 * SS
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    c = S / 2
    for i in range(24):
        rr = (7.5 - i * 0.28) * 2 * SS
        a = int(8 + i * 6)
        gd.ellipse((c - rr, c - rr, c + rr, c + rr), fill=(255, 226, 130, min(a, 150)))
    glow = glow.filter(ImageFilter.GaussianBlur(2.5 * SS))
    gd = ImageDraw.Draw(glow)
    core = 1.6 * 2 * SS
    gd.ellipse((c - core, c - core, c + core, c + core), fill=(255, 250, 214, 255))
    save("firefly", glow, 16)

    # raindrop on glass: pale blue, a blue rim, a white glint
    S = 12 * 2 * SS
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    g = ImageDraw.Draw(im)
    cx, w = S / 2, 3.0 * 2 * SS
    top, bot = 1.0 * 2 * SS, 11.0 * 2 * SS
    body_c, body_r = bot - w, w
    pts = [(cx, top)]
    for k in range(0, 181, 6):                                  # round bottom
        a = math.radians(k)
        pts.append((cx + body_r * math.cos(a), body_c + body_r * math.sin(a)))
    pts.append((cx, top))
    g.polygon(pts[::-1], fill=(207, 232, 246, 205), outline=(125, 185, 212, 255))
    g.line(pts, fill=(125, 185, 212, 255), width=int(0.9 * 2 * SS))
    g.ellipse((cx - w * 0.55, body_c - w * 0.35, cx - w * 0.15, body_c + w * 0.15), fill=(255, 255, 255, 230))
    save("raindrop", im, 12)
    print("[props] soft: bubble firefly raindrop", flush=True)


if "bpy" not in sys.modules:
    try:
        import bpy  # noqa: F401
    except ImportError:
        if __name__ == "__main__":                  # plain python3: the soft ones only
            a = sys.argv[1:]
            soft_props(_out(a))
        sys.exit(0)

# ---------------------------------------------------------------- Blender from here on
import bpy, bmesh                                    # noqa: E402
from mathutils import Vector                         # noqa: E402

sys.path.insert(0, os.environ.get("KICI_RENDER_LIB", HERE))
import kici_render as K                              # noqa: E402

PAL = K.PAL
WOOD = PAL["kioskWood"]
LILAC = PAL["kioskTrim"]
PINK = PAL["kioskPink"]
CREAM = PAL["kioskCream"]
BLUE = PAL["kioskPost"]
MINT = PAL["mug"]
GOLD = PAL["fishCoin"]
LEAF = PAL["catnipLeaf"]
LEAF2 = ["#A6D98F", "#7DBE69"]
POT = ["#F8C2AB", "#E39C82"]
SOIL = ["#B48C69", "#8E6A4B"]
WATER = "#C4E6F4"
ORANGE = ["#FFB27A", "#F08A4B"]
DARK = PAL["vacuumTrim"]


class Canvas:
    """A square prop canvas framing the box (left, right, bottom, top) in pt round the anchor (0, 0)."""
    def __init__(self, name, left, right, bottom, top, tilt=0.0, line=4.0, margin=M):
        self.name = name
        w, h = right - left, top - bottom
        self.S = int(math.ceil(max(w, h) + 2 * margin))
        self.cx, self.cz = (left + right) / 2, (bottom + top) / 2
        self.sc, self.cel, self.ink, _ = K._scene_wh(self.S, self.S, (self.cx * U, self.cz * U), tilt)
        ls = self.sc.view_layers[0].freestyle_settings.linesets[0]
        ls.linestyle.thickness = line
        self.size = (round(w, 1), round(h, 1))

    def render(self, out, **extra):
        self.sc.render.filepath = os.path.join(out, "props", f"{self.name}.png")
        bpy.ops.render.render(write_still=True)
        meta = {"frameSize": self.S * 2,
                "anchor": [round(0.5 - self.cx / self.S, 4), round(0.5 - self.cz / self.S, 4)],
                "sizePt": list(self.size)}
        meta.update(extra)
        K._write_meta(out, self.name, meta)
        print(f"[props] {self.name}: {self.S} pt, anchor {meta['anchor']}", flush=True)


# --- shapes, in pt (x right, y away from the camera, z up); z is the bottom unless noted
def box(c, name, w, d, h, x, y, z, mat, ink=False):
    return K._cuboid(name, (w * U, d * U, h * U), (x * U, y * U, (z + h / 2) * U), mat, c.ink if ink else c.cel)


def cyl(c, name, r, h, x, y, z, mat, r2=None, segs=40, rot=None, ink=False):
    o = K._cyl(name, r * U, h * U, mat, c.ink if ink else c.cel, segs=segs, r2=None if r2 is None else r2 * U)
    o.location = (x * U, y * U, (z + h / 2) * U)
    if rot:
        o.rotation_euler = rot
    return o


def ball(c, name, r, x, y, z, mat, scale=(1, 1, 1), rot=None, ink=False, segs=32):
    o = K.sphere(name, r * U, mat, c.ink if ink else c.cel, segs=segs, rings=segs // 2)
    o.location = (x * U, y * U, z * U)
    o.scale = scale
    if rot:
        o.rotation_euler = rot
    return o


def line(c, name, pts, width, mat, ink=False, order=3):
    return K.curve(name, [(p[0] * U, p[1] * U, p[2] * U) for p in pts], width * U, mat, c.ink if ink else c.cel,
                   order=order)


def rrect(c, name, w, h, r, depth, x, y, z, mat, ink=False):
    return K._rrect(name, w * U, h * U, r * U, depth * U, mat, c.ink if ink else c.cel, loc=(x * U, y * U, z * U))


def torus(c, name, R, r, x, y, z, mat, zscale=1.0, segs=48, rsegs=16):
    def b(bm):
        rows = []
        for i in range(segs):
            a = 2 * math.pi * i / segs
            row = []
            for j in range(rsegs):
                t = 2 * math.pi * j / rsegs
                rr = R + r * math.cos(t)
                row.append(bm.verts.new((rr * math.cos(a) * U, rr * math.sin(a) * U, r * math.sin(t) * zscale * U)))
            rows.append(row)
        for i in range(segs):
            for j in range(rsegs):
                bm.faces.new((rows[i][j], rows[(i + 1) % segs][j], rows[(i + 1) % segs][(j + 1) % rsegs],
                              rows[i][(j + 1) % rsegs]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = K.mesh_obj(name, b, mat, c.cel)
    o.location = (x * U, y * U, z * U)
    return o


def cel(name, pair, thr=0.32):
    return K.cel_mat(name, pair, thr)


def flat(name, hexcol):
    return K.flat_mat(name, hexcol)


# ---------------------------------------------------------------- the props
def r_fountain(out):
    c = Canvas("fountain", -30, 30, 0, 50, tilt=16)
    lil, cream = cel("fLilac", LILAC), cel("fCream", CREAM)
    cyl(c, "Base", 27, 15, 0, 0, 0, lil, r2=24)
    cyl(c, "Rim", 25, 4, 0, 0, 15, cream)
    cyl(c, "Water", 22.5, 1, 0, 0, 18.4, flat("fWater", WATER))
    ball(c, "Dome", 11, 0, 4, 19, cream, scale=(1, 1, 0.8))
    cyl(c, "Spout", 2.6, 9, 0, 0, 25, lil)
    water = cel("fArc", ["#DDF2FB", "#A8D8EA"])
    line(c, "Arc", [(0, -1, 34), (6, -1, 40), (13, -1, 36), (17, -1, 27), (18, -1, 20)], 3.2, water, order=4)
    for i, (x, z) in enumerate(((19, 23), (15, 21))):
        ball(c, f"Drop{i}", 1.3, x, -2, z, water)
    c.render(out, waterTopPt=19)


def r_yarn(out):
    c = Canvas("yarn", -12, 26, 0, 22)
    pink = cel("yPink", PINK)
    ball(c, "Ball", 10, 0, 0, 10, pink)
    wrap = flat("yWrap", "#E9789A")
    rnd = random.Random(4)
    for i in range(6):
        tilt = math.radians(rnd.uniform(-70, 70))
        rot = math.radians(i * 30 + rnd.uniform(-8, 8))
        pts = []
        for k in range(0, 181, 15):                       # the front half of a great circle
            a = math.radians(k)
            p = Vector((10.25 * math.cos(a), -10.25 * math.sin(a), 0))
            p.rotate(__import__("mathutils").Euler((tilt, 0, rot)))
            if p.y <= 0.5:
                pts.append((p.x, p.y, p.z + 10))
        if len(pts) > 3:
            line(c, f"Wrap{i}", pts, 0.9, wrap, ink=True)
    line(c, "End", [(7, -3, 4), (12, -3, 1.2), (18, -3, 1.5), (24, -3, 1.0)], 1.6, pink, order=4)
    c.render(out, radiusPt=10)


def r_stool(out):
    c = Canvas("stool", -36, 36, 0, 46, tilt=14)
    wood, lil = cel("sWood", WOOD), cel("sLilac", LILAC)
    root = K.empty("Stool", c.cel)
    root.rotation_euler = (0, 0, math.radians(-22))            # turned a little: the steps climb to the right
    for o in (box(c, "Low", 30, 30, 18, -15, 0, 0, wood), box(c, "High", 30, 30, 38, 15, 0, 0, wood),
              box(c, "LowPad", 26, 26, 2.5, -15, 0, 18, lil), box(c, "HighPad", 26, 26, 2.5, 15, 0, 38, lil)):
        o.parent = root
    c.render(out, stepsPt=[{"top": 20.5, "x0": -27, "x1": -1}, {"top": 40.5, "x0": 1, "x1": 27}],
             note="the low step on the left, the high one on the right (x from the anchor, approximate)")


def r_blanket(out):
    c = Canvas("blanket", -76, 76, 0, 30, tilt=24)
    lil = cel("bLilac", LILAC)
    rnd = random.Random(7)
    k = 0
    for row, y in enumerate((10, -6)):
        for x in range(-60 + row * 9, 61, 20):
            ball(c, f"Fold{k}", 12, x + rnd.uniform(-3, 3), y + rnd.uniform(-3, 3), 2 + rnd.uniform(0, 3), lil,
                 scale=(1.35, 1.3, 0.5 + rnd.uniform(0, 0.22)), segs=28)
            k += 1
    stripe = flat("bStripe", PINK[0])
    for i, x in enumerate((-50, 0, 50)):
        line(c, f"Stripe{i}", [(x - 5, -21, 3.5), (x, -21.5, 5.0), (x + 5, -21, 3.5)], 1.6, stripe, ink=True)
    c.render(out, topPt=14, note="the cursor's bump goes on top, about topPt up")


def r_feeder(out):
    c = Canvas("feeder", -27, 27, 0, 24, tilt=32)
    cream = cel("pfCream", CREAM)
    cyl(c, "Base", 25, 8, 0, 0, 0, cream)
    ball(c, "Dome", 25, 0, 0, 8, cream, scale=(1, 1, 0.34))
    hole, kib = flat("pfHole", "#9B7B62"), cel("pfKib", PAL["kibble"])
    for i, (x, y) in enumerate(((-12, -10), (0, -14), (12, -10), (-15, 2), (0, 0), (15, 2), (-7, 12), (7, 12))):
        d = math.hypot(x, y) / 25
        z = 8 + 8.5 * math.sqrt(max(0, 1 - d * d)) + 0.2
        o = K.disc(f"Hole{i}", 2.8 * U, hole, c.ink)
        o.location = (x * U, y * U, z * U)
        if i in (1, 5):
            ball(c, f"Kib{i}", 1.6, x, y, z + 0.6, kib)
    c.render(out)


def r_tank(out):
    c = Canvas("tank", -46, 46, 0, 84)
    wood = cel("tWood", WOOD)
    box(c, "Stand", 90, 34, 16, 0, 0, 0, wood)
    box(c, "Back", 84, 2, 58, 0, 14, 16, flat("tBack", "#D9EEF6"))
    box(c, "Water", 82, 3, 46, 0, 11, 18, flat("tWater", WATER))
    box(c, "Air", 82, 3, 9, 0, 11, 64, flat("tAir", "#E9F6FB"))
    rnd = random.Random(3)
    gravel = [cel("g0", PINK), cel("g1", CREAM), cel("g2", LILAC)]
    for i in range(34):
        ball(c, f"Grav{i}", rnd.uniform(1.8, 2.6), rnd.uniform(-38, 38), rnd.uniform(-9, -3), 19 + rnd.uniform(0, 2.4),
             gravel[i % 3], segs=12)
    leaf = cel("tLeaf", LEAF)
    for i, (x, h, bend) in enumerate(((-28, 36, 5), (-23, 28, -4), (24, 32, -5), (29, 22, 4))):
        line(c, f"Weed{i}", [(x, -5, 20), (x + bend, -5, 20 + h * 0.5), (x - bend * 0.5, -5, 20 + h)], 2.6, leaf)
    glass = cel("tGlass", LILAC)
    box(c, "Lip", 88, 26, 3, 0, 2, 74, glass)
    box(c, "Sill", 88, 26, 2.5, 0, 2, 16, glass)
    for sx in (-1, 1):
        box(c, f"Post{sx}", 3, 26, 58, sx * 42.5, 2, 16, glass)
    c.render(out, waterPt={"x0": -38, "x1": 38, "z0": 25, "z1": 62},
             note="fish swim inside waterPt (pt from the anchor, ground centre)")


def r_fishsprite(out):
    c = Canvas("fishsprite", -8, 8, -5, 5, line=3)
    o = cel("fishOrange", ORANGE)
    ball(c, "Body", 4.2, 0.5, 0, 0, o, scale=(1.35, 0.6, 0.85))
    tail = K.cone("Tail", 3.4 * U, 4.2 * U, o, c.cel)
    tail.rotation_euler = (0, math.radians(90), 0)
    tail.location = (-8 * U, 0, 0)
    tail.scale = (1, 0.5, 1)
    ball(c, "Eye", 0.8, 3.6, -2.4, 0.8, flat("fishEye", PAL["eye"]), ink=True)
    c.render(out)


def _plant(out, name, leaves, height):
    c = Canvas(name, -21, 21, 0, height + 2)
    pot = cel(f"{name}Pot", POT)
    cyl(c, "Pot", 11, 15, 0, 0, 0, pot, r2=13)
    cyl(c, "Rim", 14, 3.5, 0, 0, 14, pot)
    cyl(c, "Soil", 12.5, 1, 0, 0, 16.8, flat(f"{name}Soil", SOIL[1]))
    stem = cel(f"{name}Stem", LEAF)
    l1, l2 = cel(f"{name}L1", LEAF2), cel(f"{name}L2", LEAF)
    rnd = random.Random(len(leaves))
    for i, (x, z, ang, sz) in enumerate(leaves):
        line(c, f"Stem{i}", [(0, 0, 17), (x * 0.4, 0, (17 + z) / 2), (x, 0, z)], 1.4, stem)
        ball(c, f"Leaf{i}", sz, x + math.cos(math.radians(ang)) * sz * 0.8, rnd.uniform(-3, 2),
             z + math.sin(math.radians(ang)) * sz * 0.6, l1 if i % 2 else l2,
             scale=(1.0, 0.45, 0.55), rot=(0, math.radians(-ang), 0), segs=20)
    c.render(out, heightPt=height)


def r_plants(out):
    _plant(out, "plant1", [(-4, 30, 120, 6), (3, 33, 60, 6.5), (0, 36, 90, 5)], 40)
    _plant(out, "plant2", [(-8, 34, 150, 7), (8, 36, 30, 7), (-4, 46, 120, 7), (5, 49, 60, 7), (0, 54, 95, 6),
                           (-10, 42, 170, 6)], 60)
    _plant(out, "plant3", [(-11, 36, 160, 8), (11, 38, 20, 8), (-9, 50, 140, 8), (9, 53, 40, 8), (-5, 63, 120, 8),
                           (6, 66, 60, 8), (0, 72, 95, 7), (-13, 58, 170, 7), (13, 60, 10, 7), (2, 44, 80, 7)], 80)


def r_plantsoil(out):
    c = Canvas("plantsoil", -16, 16, 0, 8, line=2.5)
    s1, s2 = cel("so1", ["#C9A27E", "#A88462"]), cel("so2", ["#D8B794", "#B8946F"])
    rnd = random.Random(9)
    for i in range(14):
        ball(c, f"S{i}", rnd.uniform(1.4, 3.0), rnd.uniform(-13, 13), rnd.uniform(-3, 3), 1.2, s1 if i % 3 else s2,
             scale=(1, 1, 0.6), segs=12)
    c.render(out)


def r_grass(out):
    c = Canvas("grass", -26, 26, 0, 32, tilt=10)
    tray = cel("grTray", MINT)
    box(c, "Tray", 50, 22, 8, 0, 0, 0, tray)
    g1, g2 = cel("gr1", LEAF2), cel("gr2", LEAF)
    rnd = random.Random(11)
    for i in range(26):
        x = -22 + i * 1.75 + rnd.uniform(-0.6, 0.6)
        h = rnd.uniform(14, 22)
        bend = rnd.uniform(-5, 5)
        line(c, f"Blade{i}", [(x, rnd.uniform(-5, 4), 8), (x + bend * 0.4, -1, 8 + h * 0.6), (x + bend, -1, 8 + h)],
             2.0, g1 if i % 2 else g2, ink=True)
    c.render(out)


def r_birdfeeder(out):
    c = Canvas("feeder2", -16, 16, -42, 2)
    lil, cream, pink, wood = cel("bfL", LILAC), cel("bfC", CREAM), cel("bfP", PINK), cel("bfW", WOOD)
    line(c, "Hook", [(0, 0, 0), (0, 0, -3), (2.2, 0, -5), (0, 0, -6.5), (-1.6, 0, -5)], 1.2, lil, order=3)
    line(c, "Cord", [(0, 0, -6), (0, 0, -11)], 0.8, lil)
    for sx in (-1, 1):
        r = box(c, f"Roof{sx}", 16, 22, 2.4, sx * 6.2, 0, -15.5, pink)
        r.rotation_euler = (0, math.radians(sx * 32), 0)
    box(c, "Body", 18, 16, 15, 0, 0, -31, cream)
    o = K.disc("Door", 3.2 * U, flat("bfDoor", "#9B7B62"), c.ink)
    o.location = (0, -8.1 * U, -22 * U)
    o.rotation_euler = (math.radians(90), 0, 0)
    box(c, "Tray", 26, 18, 3, 0, 0, -36, wood)
    seed = cel("bfSeed", PAL["kibble"])
    for i, x in enumerate((-9, -5, 6, 10)):
        ball(c, f"Seed{i}", 1.1, x, -6, -32.6, seed, segs=10)
    c.render(out, perchPt={"x0": -13, "x1": 13, "z": -33}, note="anchor = the hook (top); hang it from the sky window")


def r_cattree(out):
    c = Canvas("cattree", -62, 62, 0, 222, tilt=6)
    wood, lil, sis = cel("ctWood", WOOD), cel("ctLilac", LILAC), cel("ctSisal", PAL["sisal"])
    box(c, "Base", 120, 50, 12, 0, 0, 0, wood)
    plats = [(-30, 70, -60, 0), (25, 135, -5, 55), (-25, 205, -55, 5)]       # post x, top, x0, x1
    posts = [(-30, 12, 64), (25, 12, 129), (-25, 70, 199)]                  # x, from, to
    for i, (x, z0, z1) in enumerate(posts):
        cyl(c, f"Post{i}", 7, z1 - z0, x, 4, z0, sis, segs=24)
        sl = flat(f"ctLine{i}", PAL["sisalLine"])
        for k in range(int((z1 - z0) / 6)):
            line(c, f"Wrap{i}_{k}", [(x - 6.6, -3, z0 + 3 + k * 6), (x, -7.2, z0 + 4.2 + k * 6), (x + 6.6, -3, z0 + 5 + k * 6)],
                 0.7, sl, ink=True)
    for i, (px, top, x0, x1) in enumerate(plats):
        rrect(c, f"Plat{i}", x1 - x0, 7, 3, 38, (x0 + x1) / 2, -14, top - 3.5, lil)
    line(c, "String", [(48, -10, 129), (49, -10, 112), (48, -10, 100)], 0.8, cel("ctStr", CREAM))
    ball(c, "Pom", 4, 48, -10, 96, cel("ctPom", PINK))
    c.render(out, platformsPt=[{"top": t, "x0": a, "x1": b} for _, t, a, b in plats],
             note="platform tops in pt above the anchor (ground centre); x from the centre")


def r_bed(out):
    c = Canvas("bed", -46, 46, 0, 30, tilt=26)
    lil, cream = cel("bdLilac", LILAC), cel("bdCream", CREAM)
    ball(c, "Cushion", 30, 0, 0, 7, cream, scale=(1, 1, 0.22))
    torus(c, "Rim", 30, 9.5, 0, 0, 10, lil, zscale=0.9)
    cyl(c, "Foot", 36, 3, 0, 0, 0, lil)
    line(c, "Cable", [(36, 6, 2), (42, 2, 1.2), (44, -6, 1.2), (40, -12, 1.2)], 1.6, cel("bdCable", K.PAL["penTip"]))
    box(c, "Plug", 4, 3, 3, 39, -13, 0, cel("bdPlug", K.PAL["penTip"]))
    c.render(out, seatPt=8, note="she lies in it at seatPt above the anchor")


def r_tuft(out):
    c = Canvas("tuft", -8, 8, 0, 9, line=3)
    fur = cel("tuFur", PAL["fur"])
    for i, (x, z, r) in enumerate(((-3, 3, 3.2), (2, 3.4, 3.4), (0, 5.6, 2.8), (4.6, 2.4, 2.2), (-5.4, 2.2, 2))):
        ball(c, f"T{i}", r, x, 0, z, fur, segs=14)
    line(c, "Wisp", [(4, -1, 6), (6.5, -1, 8), (7.5, -1, 7.4)], 0.6, fur)
    c.render(out)


def r_trash(out):
    c = Canvas("trash", -24, 24, 0, 58, tilt=8)
    mint, trim = cel("trMint", MINT), cel("trTrim", LILAC)
    cyl(c, "Bin", 17, 45, 0, 0, 0, mint, r2=20)
    cyl(c, "Lid", 21.5, 4.5, 0, 0, 45, trim)
    ball(c, "Knob", 3, 0, 0, 51, trim, scale=(1.6, 1, 0.8))
    box(c, "Pedal", 10, 6, 2.6, 0, -19, 0.5, trim)
    c.render(out)


def r_trashdown(out):
    c = Canvas("trashdown", -44, 40, 0, 40, tilt=18)
    mint, trim = cel("tdMint", MINT), cel("tdTrim", LILAC)
    cyl(c, "Bin", 17, 45, -8, 0, 0, mint, r2=20, rot=(0, math.radians(90), math.radians(-8)))
    b = bpy.data.objects["Bin"]
    b.location = (-8 * U, 0, 18 * U)
    lid = cyl(c, "Lid", 21.5, 4.5, 0, 0, 0, trim)
    lid.location = (-31 * U, -14 * U, 2.25 * U); lid.scale = (0.8, 0.8, 1)
    paper = cel("tdPaper", ["#FFFDF7", "#E2DCCF"])
    for i, (x, r) in enumerate(((20, 5), (29, 3.6))):
        ball(c, f"Wad{i}", r, x, -4, r * 0.8, paper, segs=10)
    line(c, "Peel", [(10, -8, 1), (14, -8, 4), (18, -8, 1.4)], 2.4, cel("tdPeel", PAL["ball"]))
    crumb = cel("tdCrumb", SOIL)
    for i, x in enumerate((24, 32, 36, 16)):
        ball(c, f"Crumb{i}", 1.2, x, -9, 1, crumb, segs=10)
    c.render(out)


def r_windup(out):
    c = Canvas("windup", -16, 16, 0, 18, line=3)
    body = cel("wuBody", PAL["mouse"])
    ball(c, "Body", 7, 0, 0, 6.5, body, scale=(1.45, 0.9, 0.85))
    ball(c, "Head", 4.6, 8, -1, 6.4, body)
    for sx, y in ((-1, 1.5), (1, -3)):
        e = ball(c, f"Ear{sx}", 2.4, 7, y, 10.6, cel(f"wuEar{sx}", PAL["innerEar"]), scale=(1, 0.4, 1))
    ball(c, "Nose", 1.0, 12.4, -1.4, 6.2, cel("wuNose", PAL["nose"]), segs=10)
    ball(c, "Eye", 0.7, 10.2, -4.2, 7.6, flat("wuEye", PAL["eye"]), ink=True, segs=10)
    line(c, "Tail", [(-9.5, 0, 5), (-13, 0, 6.5), (-15, 0, 4)], 0.9, cel("wuTail", PAL["mouseTail"]))
    key = cel("wuKey", GOLD)
    cyl(c, "KeyStem", 0.9, 5, -1, 0, 12, key, segs=12)
    for sx in (-1, 1):
        k = ball(c, f"KeyLoop{sx}", 2.4, -1 + sx * 2.8, 0, 18, key, scale=(1, 0.35, 0.8), segs=14)
    for sx in (-4, 4):
        o = K.disc(f"Wheel{sx}", 1.8 * U, flat(f"wuWheel{sx}", DARK[1]), c.ink)
        o.location = (sx * U, -6.4 * U, 1.8 * U); o.rotation_euler = (math.radians(90), 0, 0)
    c.render(out)


def r_paper(out):
    c = Canvas("paper", -10, 10, 0, 19)
    m = cel("ppPaper", ["#FFFDF7", "#E2DCCF"], 0.45)
    rnd = random.Random(21)

    def b(bm):
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=8 * U)
        for v in bm.verts:
            v.co *= rnd.uniform(0.78, 1.12)
    o = K.mesh_obj("Paper", b, m, c.cel, smooth=False)
    o.location = (0, 0, 8.6 * U)
    c.render(out, radiusPt=8.6)


def r_hammock(out):
    c = Canvas("hammock", -47, 47, -34, 3, tilt=26)
    cord = cel("hmCord", CREAM)
    for sx in (-1, 1):
        line(c, f"Cord{sx}", [(sx * 45, 0, 0), (sx * 41, 0, -4), (sx * 37, 0, -8)], 1.1, cord)
    mats = [cel("hmL", LILAC), cel("hmP", PINK)]
    def b(bm):
        nx, ny = 30, 3
        vs = []
        for i in range(nx + 1):
            x = -37 + 74 * i / nx
            z = -8 - 19 * (1 - (x / 37) ** 2)
            vs.append([bm.verts.new((x * U, (-11 + 22 * j / ny) * U, (z - 2.0 * math.sin(math.pi * j / ny)) * U))
                       for j in range(ny + 1)])
        for i in range(nx):
            for j in range(ny):
                f = bm.faces.new((vs[i][j], vs[i + 1][j], vs[i + 1][j + 1], vs[i][j + 1]))
                f.material_index = 1 if (i // 5) % 2 else 0
        for f in list(bm.faces):
            f.normal_update()
        bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=1.6 * U)
    o = K.mesh_obj("Hammock", b, mats[0], c.cel, smooth=False)
    o.data.materials.append(mats[1])
    c.render(out, seatPt={"x": 0, "y": -26}, note="anchor = top centre (under the window's bottom edge); "
                                                  "a cat's paws go at seatPt (pt from the anchor)")


def r_ice(out):
    c = Canvas("ice", -10, 10, 0, 18, tilt=22, line=3)
    m = cel("iceC", ["#E8F7FD", "#B9E1F1"], 0.4)
    def b(bm):
        bmesh.ops.create_cube(bm, size=14 * U)
        bmesh.ops.bevel(bm, geom=bm.verts[:] + bm.edges[:], offset=2.2 * U, segments=2, affect="EDGES")
    o = K.mesh_obj("Ice", b, m, c.cel, smooth=False)
    o.location = (0, 0, 7 * U); o.rotation_euler = (0, 0, math.radians(18))
    hi = flat("iceHi", "#FFFFFF")
    line(c, "Glint", [(-4, -8, 11), (-1.5, -8, 12.5)], 1.2, hi, ink=True)
    c.render(out)


def r_cake(out):
    c = Canvas("cake", -22, 22, 0, 44, tilt=14)
    pink, cream, lil = cel("ckPink", PINK), cel("ckCream", CREAM), cel("ckLilac", LILAC)
    cyl(c, "Plate", 20, 2, 0, 0, 0, cel("ckPlate", BLUE))
    cyl(c, "Low", 16, 10, 0, 0, 2, pink)
    cyl(c, "Fill", 16.3, 2, 0, 0, 12, cream)
    cyl(c, "High", 16, 8, 0, 0, 14, pink)
    cyl(c, "Icing", 16.6, 3, 0, 0, 22, cream)
    for i, a in enumerate(range(200, 341, 28)):
        x, y = 16.4 * math.cos(math.radians(a)), 16.4 * math.sin(math.radians(a))
        ball(c, f"Drip{i}", 2.0, x, y, 21.5, cream, scale=(1, 1, 1.6), segs=12)
    for i, (x, y) in enumerate(((-9, -6), (8, -8), (-2, 6), (10, 4))):
        ball(c, f"Berry{i}", 1.6, x, y, 25.6, cel(f"ckBerry{i}", PAL["ballStripe"]), segs=12)
    cyl(c, "Candle", 1.7, 10, 0, 0, 25, lil, segs=16)
    ball(c, "Flame", 2.0, 0, 0, 37.5, cel("ckFlame", PAL["kioskGlow"], 0.5), scale=(1, 1, 1.7), segs=16)
    c.render(out)


def r_partyhat(out):
    c = Canvas("partyhat", -13, 13, 0, 28)
    lil = cel("phLilac", LILAC)
    cone = K.cone("Cone", 10 * U, 21 * U, lil, c.cel)
    stripe = flat("phStripe", PINK[0])
    for i in range(3):
        z0 = 3 + i * 6
        r0, r1 = 10 * (1 - z0 / 21), 10 * (1 - (z0 + 4) / 21)
        line(c, f"Stripe{i}", [(-r0 * 0.95, -r0 - 0.4, z0), (0, -r0 - 0.6, z0 + 2), (r1 * 0.95, -r1 - 0.4, z0 + 4)], 1.3,
             stripe, ink=True)
    ball(c, "Pom", 3.4, 0, 0, 22.5, cel("phPom", CREAM), segs=16)
    c.render(out, note="anchor = the bottom centre (sits on her head)")


def r_hat(out):
    c = Canvas("hat", -14, 14, 0, 22)
    knit, band = cel("htKnit", PINK), cel("htBand", ["#F7A0B6", "#E07D98"])
    ball(c, "Dome", 12, 0, 0, 4, knit, scale=(1, 1, 0.9))
    cyl(c, "Band", 12.8, 5.5, 0, 0, 0, band)
    rib = flat("htRib", "#C9677F")
    for i, x in enumerate(range(-10, 11, 4)):
        line(c, f"Rib{i}", [(x, -12.6, 0.8), (x, -12.9, 4.8)], 0.6, rib, ink=True)
    ball(c, "Pom", 4, 0, 0, 17, cel("htPom", CREAM), segs=16)
    c.render(out, note="anchor = the bottom centre (sits on her head)")


def r_bow(out):
    c = Canvas("bow", -11, 11, -7, 7)
    pink = cel("bwPink", PINK)
    for sx in (-1, 1):
        ball(c, f"Loop{sx}", 5, sx * 5.4, 0, 0.6, pink, scale=(1.2, 0.5, 0.95), rot=(0, math.radians(sx * 18), 0))
        line(c, f"Tail{sx}", [(sx * 1, -1, -1.5), (sx * 3, -1, -4.5), (sx * 4.2, -1, -6.2)], 1.6, pink)
    ball(c, "Knot", 2.4, 0, -1.6, 0.4, cel("bwKnot", ["#F7A0B6", "#E07D98"]), segs=14)
    c.render(out, note="anchor = the knot")


def r_bandana(out):
    c = Canvas("bandana", -16, 16, -17, 2)
    red = cel("bdRed", ["#FFA3BC", "#E9809C"])
    line(c, "Band", [(-15, 2, -1), (-7, -3, -2.6), (0, -4, -3), (7, -3, -2.6), (15, 2, -1)], 2.6, red)
    def b(bm):
        pts = [(-12, -3.4, -2.2), (12, -3.4, -2.2), (5, -4.4, -9), (0, -4.8, -15.5), (-5, -4.4, -9)]
        bm.faces.new([bm.verts.new((x * U, y * U, z * U)) for x, y, z in pts])
        bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=1.0 * U)
    K.mesh_obj("Cloth", b, red, c.cel, smooth=False)
    dot = flat("bdDot", "#FFF3F6")
    for i, (x, z) in enumerate(((-6, -5), (0, -6.5), (6, -5), (-2.5, -10), (2.5, -10), (0, -13.4))):
        o = K.disc(f"Dot{i}", 0.9 * U, dot, c.ink)
        o.location = (x * U, -6 * U, z * U); o.rotation_euler = (math.radians(90), 0, 0)
    c.render(out, note="anchor = the top centre (ties at her neck)")


def r_collar(out):
    c = Canvas("collar", -14, 14, -11, 4, line=3)
    band = cel("clBand", LILAC)
    line(c, "Band", [(-13, 2, 2.4), (-7, -2, 0.2), (0, -3, -0.6), (7, -2, 0.2), (13, 2, 2.4)], 3.2, band)
    gold = cel("clBell", GOLD, 0.4)
    line(c, "Ring", [(0, -4, -0.8), (0.9, -4, -2.4), (0, -4, -3.4), (-0.9, -4, -2.4), (0, -4, -0.8)], 0.6, gold)
    ball(c, "Bell", 3.1, 0, -4, -6.2, gold, segs=16)
    o = K._cuboid("Slit", (2.6 * U, 0.3 * U, 0.6 * U), (0, -7.2 * U, -7.2 * U), flat("clSlit", "#9B6A2E"), c.ink)
    c.render(out, note="anchor = the middle of the band (at her neck)")


def _fly(out, name, up):
    c = Canvas(name, -7, 7, -6, 6, line=2.6)
    body = cel(f"{name}Body", DARK)
    ball(c, "Body", 2.4, -0.6, 0, 0, body, scale=(1.5, 1, 1), segs=14)
    ball(c, "Head", 1.6, 3, -0.4, 0.4, body, segs=12)
    ball(c, "Eye", 0.7, 3.6, -1.6, 1.0, cel(f"{name}Eye", ["#F2877A", "#D9685C"]), segs=8)
    wing = cel(f"{name}Wing", ["#F2F8FD", "#D6E6F4"], 0.5)
    for sx, y in ((-1, 1.2), (1, -1.2)):
        ang = math.radians(55 if up else -10) * (1 if sx > 0 else 0.85)
        w = ball(c, f"Wing{sx}", 2.6, -1.2, y, 2.6 if up else 1.4, wing, scale=(1.3, 0.25, 0.6),
                 rot=(0, -ang, math.radians(sx * 8)), segs=14)
    c.render(out, note="anchor = the centre; alternate fly1/fly2 for the buzz")


def r_flies(out):
    _fly(out, "fly1", True)
    _fly(out, "fly2", False)


PROPS = {"fountain": r_fountain, "yarn": r_yarn, "stool": r_stool, "blanket": r_blanket, "feeder": r_feeder,
         "tank": r_tank, "fishsprite": r_fishsprite, "plants": r_plants, "plantsoil": r_plantsoil, "grass": r_grass,
         "feeder2": r_birdfeeder, "cattree": r_cattree, "bed": r_bed, "tuft": r_tuft, "trash": r_trash,
         "trashdown": r_trashdown, "windup": r_windup, "paper": r_paper, "hammock": r_hammock, "ice": r_ice,
         "cake": r_cake, "partyhat": r_partyhat, "hat": r_hat, "bow": r_bow, "bandana": r_bandana,
         "collar": r_collar, "flies": r_flies}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = _out(argv)
    only = argv[1].split(",") if len(argv) > 1 and argv[1] != "all" else list(PROPS)
    for name in only:
        if name in PROPS:
            PROPS[name](out)


if __name__ == "__main__":
    main()
