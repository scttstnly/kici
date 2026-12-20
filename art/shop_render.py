"""The shop: a market-stall kiosk in separate pieces, its shopkeeper, and the coin.

blender -b -P art/shop_render.py -- OUT_DIR [kiosk|keeper|fish|all] [--frames N] [--assembled]

Kiosk: seven props that all share ONE 512 px frame (160 px per unit, kici's scale; 256 pt on screen) and
one registration, so stacking them at the same origin gives the assembled kiosk. The app flies the
pieces up from below the screen and settles them in place. Written to OUT_DIR/props/:
  kioskback, kioskpostl, kioskpostr, kioskcounter, kioskawning, kiosksign, kiosklantern  (+ <name>.json)
  kiosk.json: frameSize, anchor, layers (back to front, with "keeper" where the shopkeeper goes),
              counterTopPt, widthPt, heightPt, keeperXPt
  --assembled also writes OUT_DIR/_ref/kiosk_assembled.png (a check image, not packed).

Shopkeeper: a big ginger cat in a lilac cap, facing the viewer, head, shoulders and both front paws
resting on the BOTTOM edge of a 256 px frame (the app puts that edge on the counter top; the body is cut
off below). Same rig as kici (variant "keeper"). Strips: keeper_idle (24), keeper_wave (12),
keeper_sell (12); anchor [0.5, 0.0].

Coin: prop "fish" (a gold fish token ~0.18 units long, standard small-prop camera) and "fishbig"
(the same token filling a 256 px frame, for the shop interface).
"""
import bpy, bmesh, json, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kici_render as K

PAL = K.PAL

# ---------------------------------------------------------------- kiosk frame
KIOSK_RES = 512
KIOSK_ORTHO = 3.2                                   # 160 px per unit, like kici
KIOSK_GROUND_V = 0.09                               # ground line, as a fraction of the frame from the bottom
KIOSK_CAM_Z = KIOSK_ORTHO / 2 - KIOSK_GROUND_V * KIOSK_ORTHO
COUNTER_TOP = 0.92                                  # top edge of the counter (the keeper's ledge)
LAYERS = ["kioskback", "kioskpostl", "kioskpostr", "keeper", "kioskcounter", "kioskawning", "kiosksign",
          "kiosklantern"]


def face_camera(o):
    """A flat K.disc / flat mesh built in the XY plane, turned to face the camera (-Y)."""
    o.rotation_euler = (math.radians(90), 0, 0)
    return o


def flat(name, pts, mat, coll, parent=None):
    """A flat polygon in the XZ plane (facing the camera) from (x, z) points, at y = 0 of its parent."""
    def b(bm):
        vs = [bm.verts.new((x, 0, z)) for x, z in pts]
        bm.faces.new(vs if _ccw(pts) else list(reversed(vs)))
    return K.mesh_obj(name, b, mat, coll, parent, smooth=False)


def _ccw(pts):
    # seen from the camera (-Y looking +Y, x right, z up) the face normal must point to -Y
    a = sum((x2 - x1) * (z2 + z1) for (x1, z1), (x2, z2) in zip(pts, pts[1:] + pts[:1]))
    return a > 0


def ink_line(name, pts, coll, parent, width=1.0):
    return K.curve(name, pts, K.INK_W * width, K.flat_mat(name + "m", PAL["line"]), coll, parent, order=2)


class Kiosk:
    def __init__(self, cel, ink):
        self.cel, self.ink = cel, ink
        M = self.M = {
            "wood": K.cel_mat("kwood", PAL["kioskWood"]),
            "trim": K.cel_mat("ktrim", PAL["kioskTrim"]),
            "wall": K.cel_mat("kwall", PAL["kioskWall"]),
            "post": K.cel_mat("kpost", PAL["kioskPost"]),
            "pink": K.cel_mat("kpink", PAL["kioskPink"]),
            "cream": K.cel_mat("kcream", PAL["kioskCream"]),
            "gold": K.cel_mat("kgold", PAL["fishCoin"]),
            "glow": K.cel_mat("kglow", PAL["kioskGlow"]),
            "blue": K.cel_mat("kblue", PAL["bowl"]),
            "yellow": K.cel_mat("kyellow", PAL["ball"]),
            "lilac": K.cel_mat("klilac", PAL["toy"]),
            "pinkflat": K.flat_mat("kpinkf", PAL["kioskPink"][0]),
            "blueflat": K.flat_mat("kbluef", PAL["bowl"][1]),
            "eye": K.flat_mat("keye", PAL["eye"]),
        }
        self.pieces = {}
        self.back(); self.posts(); self.counter(); self.awning(); self.sign(); self.lantern()

    def root(self, name):
        r = K.empty(name, self.cel)
        self.pieces[name] = r
        return r

    # ---- back wall with shelves of goods (the keeper sits in front of its middle)
    def back(self):
        M, cel, ink = self.M, self.cel, self.ink
        r = self.root("kioskback")
        K._cuboid("KBwall", (2.36, 0.06, 2.34), (0, 0.30, 1.17), M["wall"], cel, r)
        for i, x in enumerate((-0.79, -0.39, 0.0, 0.39, 0.79)):
            ink_line(f"KBboard{i}", [(x, 0.262, 0.98), (x, 0.262, 2.30)], ink, r, 0.55)
        for sx in (-1, 1):
            for j, z in enumerate((1.30, 1.74)):
                K._cuboid(f"KBshelf{sx}{j}", (0.66, 0.20, 0.05), (sx * 0.80, 0.16, z), M["wood"], cel, r)
        # left, lower shelf: two jars
        self.jar("KBjarA", (-0.93, 0.14, 1.325), 0.085, 0.20, M["blue"], M["pink"], r)
        self.jar("KBjarB", (-0.68, 0.14, 1.325), 0.07, 0.15, M["pink"], M["lilac"], r)
        # left, upper shelf: a ball of yarn and a little ball
        yarn = K.sphere("KByarn", 0.105, M["pink"], cel, r, 32, 16)
        yarn.location = (-0.90, 0.12, 1.765 + 0.105)
        for k, a in enumerate((-0.5, 0.0, 0.5)):
            pts = [(-0.90 + 0.10 * math.sin(t) * math.cos(a) - 0.0, 0.0, 1.87 + 0.10 * math.cos(t) * 1.0 + 0.03 * a
                    * math.sin(t)) for t in (-1.2, -0.6, 0.0, 0.6, 1.2)]
            ink_line(f"KByl{k}", [(x + 0.035 * a, 0.01, z) for x, _, z in pts], ink, r, 0.5)
        ball = K.sphere("KBball", 0.07, M["yellow"], cel, r, 24, 12)
        ball.location = (-0.66, 0.12, 1.765 + 0.07)
        # right, lower shelf: a fish and a toy mouse
        self.fish("KBfish", (0.96, 0.12, 1.325 + 0.075), 0.08, r)
        toy = K.sphere("KBtoy", 0.075, M["lilac"], cel, r, 24, 12)
        toy.location = (0.60, 0.12, 1.325 + 0.06); toy.scale = (1.35, 0.9, 0.8)
        for k, dx in enumerate((-0.03, 0.035)):
            e = K.sphere(f"KBtoyE{k}", 0.03, M["pink"], cel, r, 12, 6)
            e.location = (0.64 + dx, 0.08, 1.325 + 0.125)
        ink_line("KBtoyT", [(0.51, 0.1, 1.38), (0.46, 0.1, 1.42), (0.42, 0.1, 1.37)], ink, r, 0.6)
        # right, upper shelf: a tin and a bottle
        self.jar("KBtin", (0.66, 0.14, 1.765), 0.09, 0.12, M["cream"], M["trim"], r, band=M["pink"])
        K._cyl("KBbottle", 0.055, 0.18, M["blue"], cel, r).location = (0.93, 0.14, 1.765 + 0.09)
        K._cyl("KBbottleN", 0.025, 0.07, M["blue"], cel, r).location = (0.93, 0.14, 1.765 + 0.215)
        K._cyl("KBbottleC", 0.03, 0.03, M["pink"], cel, r, 16).location = (0.93, 0.14, 1.765 + 0.265)

    def jar(self, name, base, rad, h, body, lid, parent, band=None):
        x, y, z = base
        K._cyl(name, rad, h, body, self.cel, parent).location = (x, y, z + h / 2)
        K._cyl(name + "L", rad * 1.08, 0.04, lid, self.cel, parent).location = (x, y, z + h + 0.02)
        if band is not None:
            K._cyl(name + "B", rad * 1.02, h * 0.4, band, self.ink, parent).location = (x, y, z + h * 0.5)

    def fish(self, name, c, size, parent, coll=None):
        """A simple fish token: an oval body, a tail fin and an eye. Faces +X (to the right)."""
        cel = coll or self.cel
        x, y, z = c
        b = K.sphere(name, size, self.M["gold"], cel, parent, 32, 16)
        b.location = (x, y, z); b.scale = (1.25, 0.45, 0.78)
        t = K.cone(name + "T", size * 0.62, size * 0.75, self.M["gold"], cel, parent)
        t.location = (x - size * 1.75, y, z)
        t.rotation_euler = (0, math.radians(90), 0)
        t.scale = (1.0, 0.4, 1.0)
        e = K.sphere(name + "E", size * 0.13, self.M["eye"], self.ink, parent, 10, 5)
        e.location = (x + size * 0.62, y - size * 0.42, z + size * 0.16)

    # ---- the two corner posts
    def posts(self):
        M, cel = self.M, self.cel
        for sx, name in ((-1, "kioskpostl"), (1, "kioskpostr")):
            r = self.root(name)
            x = sx * 1.22
            K._cyl(name + "P", 0.06, 2.24, M["post"], cel, r).location = (x, -0.05, 1.20)
            K._cuboid(name + "B", (0.20, 0.20, 0.14), (x, -0.05, 0.07), M["trim"], cel, r)
            K._cuboid(name + "R", (0.15, 0.15, 0.05), (x, -0.05, 2.30), M["trim"], cel, r)
            K.sphere(name + "K", 0.075, M["pink"], cel, r, 24, 12).location = (x, -0.05, 2.39)

    # ---- the front counter
    def counter(self):
        M, cel, ink = self.M, self.cel, self.ink
        r = self.root("kioskcounter")
        K._cuboid("KCbody", (2.20, 0.50, 0.80), (0, -0.20, 0.44), M["wood"], cel, r)
        K._cuboid("KCskirt", (2.28, 0.56, 0.12), (0, -0.20, 0.06), M["trim"], cel, r)
        K._cuboid("KCtop", (2.56, 0.66, 0.08), (0, -0.20, COUNTER_TOP - 0.04), M["trim"], cel, r)
        for i, x in enumerate((-0.74, -0.37, 0.37, 0.74)):
            ink_line(f"KCplank{i}", [(x, -0.452, 0.16), (x, -0.452, 0.80)], ink, r, 0.55)
        # a pink paw print on the front
        y = -0.455
        pad = face_camera(K.disc("KCpad", 0.085, M["pinkflat"], ink, r))
        pad.location = (0, y, 0.42); pad.scale = (1.15, 0.9, 1)
        for k, (dx, dz) in enumerate(((-0.105, 0.085), (-0.037, 0.135), (0.037, 0.135), (0.105, 0.085))):
            face_camera(K.disc(f"KCtoe{k}", 0.034, M["pinkflat"], ink, r)).location = (dx, y, 0.42 + dz)

    # ---- the striped, scalloped awning (one welded mesh, so the ink runs only round its outline)
    def awning(self):
        M, cel = self.M, self.cel
        r = self.root("kioskawning")
        n, w = 9, 0.30
        x0 = -n * w / 2
        z_top, z_fold, z_val = 2.78, 2.48, 2.38          # back/top edge, front fold, bottom of the valance
        y_top, y_fold, y_val = 0.20, -0.40, -0.36        # the valance leans back at the bottom (in shadow)
        me = bpy.data.meshes.new("KAwning")
        bm = bmesh.new()
        seg = 10
        for i in range(n):
            a, b = x0 + i * w, x0 + (i + 1) * w
            mi = i % 2
            f = bm.faces.new([bm.verts.new(p) for p in ((a, y_top, z_top), (b, y_top, z_top), (b, y_fold, z_fold),
                                                        (a, y_fold, z_fold))])
            f.material_index = mi
            f = bm.faces.new([bm.verts.new(p) for p in ((a, y_fold, z_fold), (b, y_fold, z_fold), (b, y_val, z_val),
                                                        (a, y_val, z_val))])
            f.material_index = mi
            # scallop: a half disc under the valance, in the valance's plane
            cx, rad = (a + b) / 2, w / 2
            slope = (y_val - y_fold) / (z_val - z_fold)
            ring = []
            for k in range(seg + 1):
                t = math.pi * k / seg
                px, dz = cx - rad * math.cos(t), -rad * math.sin(t)
                ring.append(bm.verts.new((px, y_val + slope * dz, z_val + dz)))
            f = bm.faces.new(list(reversed(ring)))
            f.material_index = mi
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        # normals must face the camera / the sky
        for f in bm.faces:
            if f.normal.y > 0 and abs(f.normal.y) > abs(f.normal.z) or f.normal.z < -0.5:
                f.normal_flip()
        bm.to_mesh(me); bm.free()
        me.materials.append(M["pink"]); me.materials.append(M["cream"])
        K.link(bpy.data.objects.new("KAwning", me), cel, r)
        K._cuboid("KAbar", (2.78, 0.10, 0.08), (0, 0.22, 2.81), M["trim"], cel, r)

    # ---- the hanging sign: a board with a fish on it (no lettering)
    def sign(self):
        M, cel, ink = self.M, self.cel, self.ink
        r = self.root("kiosksign")
        y = -0.46
        K._cuboid("KSframe", (0.84, 0.05, 0.36), (0, y, 2.10), M["trim"], cel, r)
        K._cuboid("KSboard", (0.74, 0.05, 0.26), (0, y - 0.02, 2.10), M["cream"], ink, r)
        for sx in (-1, 1):
            ink_line(f"KSchain{sx}", [(sx * 0.28, y, 2.28), (sx * 0.28, y, 2.44)], ink, r, 0.7)
        # the fish mark: flat shapes on the board, no outline
        fy = y - 0.05
        body = face_camera(K.disc("KSfish", 0.075, M["blueflat"], ink, r))
        body.location = (0.035, fy, 2.10); body.scale = (1.7, 1.0, 1)
        tail = flat("KSfishT", [(-0.075, 0.0), (-0.20, 0.075), (-0.20, -0.075)], M["blueflat"], ink, r)
        tail.location = (0, fy, 2.10)
        eye = face_camera(K.disc("KSfishE", 0.014, M["eye"], ink, r))
        eye.location = (0.105, fy - 0.004, 2.118)

    # ---- a small lantern hanging from the right end of the awning
    def lantern(self):
        M, cel, ink = self.M, self.cel, self.ink
        r = self.root("kiosklantern")
        x, y = 1.36, -0.42
        ink_line("KLhook", [(x, y, 2.42), (x, y, 2.27)], ink, r, 0.7)
        K._cyl("KLcap", 0.075, 0.07, M["trim"], cel, r, 24, r2=0.03).location = (x, y, 2.235)
        K._cyl("KLglass", 0.062, 0.15, M["glow"], cel, r, 24).location = (x, y, 2.125)
        K._cyl("KLbase", 0.07, 0.035, M["trim"], cel, r, 24).location = (x, y, 2.035)
        face_camera(K.disc("KLflame", 0.022, K.flat_mat("klflame", PAL["kioskPink"][1]), ink, r)).location = (
            x, y - 0.07, 2.115)

    def objects(self, piece):
        root = self.pieces[piece]
        out, stack = [], [root]
        while stack:
            o = stack.pop()
            out.append(o)
            stack.extend(o.children)
        return out

    def show_only(self, names):
        for p in self.pieces:
            vis = p in names
            for o in self.objects(p):
                o.hide_render = not vis


def kiosk_scene():
    sc, cel, ink = K.setup_scene()
    sc.render.resolution_x = sc.render.resolution_y = KIOSK_RES
    sc.camera.data.ortho_scale = KIOSK_ORTHO
    sc.camera.location = (0, -8, KIOSK_CAM_Z)
    return sc, cel, ink


def render_kiosk(out, assembled=False):
    sc, cel, ink = kiosk_scene()
    k = Kiosk(cel, ink)
    os.makedirs(os.path.join(out, "props"), exist_ok=True)
    anchor = [0.5, round(KIOSK_GROUND_V, 4)]
    for name in k.pieces:
        k.show_only([name])
        sc.render.filepath = os.path.join(out, "props", f"{name}.png")
        bpy.ops.render.render(write_still=True)
        json.dump({"frameSize": KIOSK_RES, "anchor": anchor},
                  open(os.path.join(out, "props", f"{name}.json"), "w"), indent=1)
    meta = {"frameSize": KIOSK_RES, "anchor": anchor, "layers": LAYERS,
            "counterTopPt": round(COUNTER_TOP * 80, 1), "widthPt": round(2.78 * 80, 1),
            "heightPt": round(2.85 * 80, 1), "keeperXPt": 0.0}
    json.dump(meta, open(os.path.join(out, "props", "kiosk.json"), "w"), indent=1)
    if assembled:
        k.show_only(list(k.pieces))
        os.makedirs(os.path.join(out, "_ref"), exist_ok=True)
        sc.render.filepath = os.path.join(out, "_ref", "kiosk_assembled.png")
        bpy.ops.render.render(write_still=True)
    print(f"[shop] kiosk: {len(k.pieces)} pieces, counter top {COUNTER_TOP * 80:.1f} pt", flush=True)


# ---------------------------------------------------------------- the shopkeeper
KEEPER_LEDGE = 0.24                # the bottom edge of the frame, where his paws rest
FRONT = -90.0
K.VARIANTS["keeper"] = (1.28, 1.10, 0.084, "keeperFur", False, False)     # a big fellow


def keeper_legs(lift=0.0, lift_side=1, reach=0.0):
    legs = {}
    for name, s in (("FN", -1), ("FF", 1)):
        top = (0.04, s * 0.13, 0.30)
        up = lift if s == lift_side else 0.0
        legs[name] = (top, (0.22 + (reach if s == lift_side else 0.0), s * 0.23, KEEPER_LEDGE + 0.045 + up))
    legs["BN"] = ((-0.10, -0.12, 0.10), (0.0, -0.13, 0.04))
    legs["BF"] = ((-0.10, 0.12, 0.10), (0.0, 0.13, 0.04))
    return legs


def keeper_pose(**kw):
    P = dict(yaw=FRONT, face=0.0, chest=(0.03, 0, 0.30), hip=(-0.10, 0, 0.12), torso_r=0.25, hip_k=1.05,
             neck=(0.05, 0, 0.51), head=(0, 0, 0), legs=keeper_legs(), ears="up", eyes="open", mouth="smile",
             tail=K.tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))
    P.update(kw)
    return P


def k_idle(t, f):
    blink = f in (9, 10, 11)
    twitch = 16 <= f <= 19
    return keeper_pose(eyes="closed" if f == 10 else ("half" if blink else "open"),
                       ears="alert" if twitch else "up", head=(0, 0, 3 * math.sin(math.tau * t)))


def k_wave(t, f):
    """Lifts a paw and beckons: come and have a look."""
    up = 0.5 - 0.5 * math.cos(math.tau * min(1.0, t * 1.0))
    beckon = 0.05 * math.sin(math.tau * 3 * t)
    return keeper_pose(legs=None, eyes="open", mouth="open" if 0.25 < t < 0.75 else "smile",
                       head=(-3, 0, -5 * up), _wave=(0.34 * up, beckon * up))


def k_sell(t, f):
    """A pleased nod with his eyes shut."""
    nod = math.sin(math.tau * t)
    return keeper_pose(eyes="happy", mouth="smile", ears="up", head=(8 * max(0.0, nod), 0, 0))


KEEPER_ANIMS = {"keeper_idle": (24, k_idle), "keeper_wave": (12, k_wave), "keeper_sell": (12, k_sell)}
PAW_X = 0.225


class Keeper:
    """The cat plus the pieces that make him the shopkeeper: front paws drawn as ovals on the ledge
    (the rig's legs merge into the chest from the front), and a lilac cap."""
    def __init__(self, cel, ink):
        self.cat = K.Cat("keeper", cel, ink)
        fur = K.cel_mat("keeperpaw", PAL["keeperFur"])
        line = K.flat_mat("keepertoe", PAL["line"])
        self.paws = {}
        for s in (-1, 1):
            grp = K.empty(f"KeepPaw{s}", cel)
            paw = K.sphere(f"KeepPawS{s}", 0.09, fur, cel, grp)
            paw.scale = (1.15, 0.9, 0.62)
            for k in (-1, 1):
                K.curve(f"KeepToe{s}{k}", [(k * 0.033, -0.085, -0.03), (k * 0.033, -0.085, 0.012)],
                        K.INK_W * 0.75, line, ink, grp)
            self.paws[s] = grp
        self.rest_paws()
        # the cap: a low dome between the ears with a little brim over the brow
        capm = K.cel_mat("keepercap", PAL["keeperCap"])
        hc = self.cat.headc
        dome = K.sphere("KeepCap", 0.165, capm, cel, hc, 32, 16)
        dome.location = (0.02, 0, 0.185); dome.scale = (1.0, 1.05, 0.50)
        brim = K.sphere("KeepBrim", 0.13, capm, cel, hc, 32, 12)
        brim.location = (0.185, 0, 0.165); brim.scale = (0.85, 1.05, 0.14)
        brim.rotation_euler = (0, math.radians(14), 0)
        btn = K.sphere("KeepBtn", 0.028, K.cel_mat("keeperbtn", PAL["kioskPink"]), cel, hc, 12, 6)
        btn.location = (0.02, 0, 0.272)

    def rest_paws(self, wave=(0.0, 0.0)):
        for s, grp in self.paws.items():
            grp.location = (s * PAW_X, -0.42, KEEPER_LEDGE + 0.052)
            grp.rotation_euler = (0, 0, 0)
        if wave[0] > 0:                      # his left paw (screen right) comes up and beckons
            g = self.paws[1]
            g.location = (PAW_X + 0.05 + wave[1], -0.44, KEEPER_LEDGE + 0.052 + wave[0])
            g.rotation_euler = (0, math.radians(-25 * min(1.0, wave[0] / 0.3) + 220 * wave[1]), 0)

    def pose(self, P):
        wave = P.pop("_wave", (0.0, 0.0))
        if P.get("legs") is None:
            P["legs"] = keeper_legs()
        self.cat.pose(P)
        self.rest_paws(wave)


def render_keeper(out, maxf=None):
    sc, cel, ink = K.setup_scene()
    sc.camera.location = (0, -6, KEEPER_LEDGE + K.ORTHO / 2)
    kp = Keeper(cel, ink)
    for name, (n, fn) in KEEPER_ANIMS.items():
        frames = range(n) if maxf is None else range(0, n, max(1, n // maxf))
        for f in frames:
            kp.pose(fn(f / n, f))
            sc.render.filepath = os.path.join(out, name, f"{f:03d}.png")
            bpy.ops.render.render(write_still=True)
        print(f"[shop] rendered {name}: {n} frames", flush=True)


# ---------------------------------------------------------------- the coin
def _fish_token(cel, ink, size):
    gold = K.cel_mat("coin", PAL["fishCoin"])
    eye = K.flat_mat("coineye", PAL["eye"])
    b = K.sphere("Coin", size, gold, cel, None, 40, 20)
    b.scale = (1.25, 0.45, 0.80)
    t = K.cone("CoinT", size * 0.62, size * 0.78, gold, cel)
    t.location = (-size * 1.78, 0, 0)
    t.rotation_euler = (0, math.radians(90), 0)
    t.scale = (1.0, 0.4, 1.0)
    e = K.sphere("CoinE", size * 0.13, eye, ink, None, 12, 6)
    e.location = (size * 0.62, -size * 0.44, size * 0.17)
    root = K.empty("CoinRoot", cel)
    for o in (b, t, e):
        o.parent = root
    return root


def render_fish(out):
    os.makedirs(os.path.join(out, "props"), exist_ok=True)
    size = 0.066                                          # ~0.18 units nose to tail
    sc, cel, ink = K._prop_scene()
    root = _fish_token(cel, ink, size)
    root.location = (0.02, 0, size * 0.80 + 0.012)
    sc.render.filepath = os.path.join(out, "props", "fish.png")
    bpy.ops.render.render(write_still=True)
    # the same token, large, for the shop interface: 256 px frame, fish across ~70% of it
    res, ortho = 256, 0.27
    sc, cel, ink = K._prop_scene(res, ortho, ortho / 2 - 0.1 * ortho)
    sc.view_layers[0].freestyle_settings.linesets[0].linestyle.thickness = 6
    root = _fish_token(cel, ink, size)
    root.location = (0.02, 0, size * 0.80 + 0.03)
    sc.render.filepath = os.path.join(out, "props", "fishbig.png")
    bpy.ops.render.render(write_still=True)
    json.dump({"frameSize": res, "anchor": [0.5, 0.1]}, open(os.path.join(out, "props", "fishbig.json"), "w"),
              indent=1)
    print("[shop] rendered fish, fishbig", flush=True)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[0] if argv else os.environ.get("KICI_RENDERS", "build/renders")
    which = argv[1] if len(argv) > 1 and not argv[1].startswith("--") else "all"
    maxf = int(argv[argv.index("--frames") + 1]) if "--frames" in argv else None
    if which in ("all", "kiosk"):
        render_kiosk(out, assembled="--assembled" in argv)
    if which in ("all", "keeper"):
        render_keeper(out, maxf)
    if which in ("all", "fish"):
        render_fish(out)


if __name__ == "__main__":
    main()
