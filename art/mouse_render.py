"""The mice: small, round, overly expressive. Same cel + ink look as kici.

blender -b -P art/mouse_render.py -- OUT_DIR [anim,anim...] [--frames N]
Writes OUT_DIR/mouse_<anim>/NNN.png at 128 px (@2x of 64 pt). Mouse faces +X; ground is z = 0.
"""
import bpy, math, os, sys
from mathutils import Vector, Quaternion
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kici_render as K

RES, ORTHO, CAM_Z = 128, 0.8, 0.30
LINE_PX = 3
HR = 0.105                                  # head radius
HS = Vector((1.18, 1.0, 0.95))              # head scale (pointy muzzle along +x)


class Mouse:
    def __init__(self, cel, ink):
        M = self.M = {
            "fur": K.cel_mat("mfur", K.PAL["mouse"]),
            "pink": K.cel_mat("mpink", K.PAL["innerEar"]),
            "tail": K.cel_mat("mtail", K.PAL["mouseTail"]),
            "nose": K.cel_mat("mnose", K.PAL["nose"]),
            "mouth": K.cel_mat("mmouth", K.PAL["mouth"]),
            "tongue": K.cel_mat("mtongue", K.PAL["tongue"]),
            "eye": K.flat_mat("meye", K.PAL["eye"]),
            "hi": K.flat_mat("mhi", K.PAL["eyeHighlight"]),
            "line": K.flat_mat("mline", K.PAL["line"]),
            "blush": K.flat_mat("mblush", K.PAL["blush"]),
        }
        self.root = K.empty("MRoot", cel)
        self.body = K.sphere("MBody", 0.12, M["fur"], cel, self.root)
        self.neck = K.empty("MNeck", cel, self.root)
        self.neck.rotation_mode = "YXZ"
        self.head = K.sphere("MHead", HR, M["fur"], cel, self.neck)
        self.head.scale = HS
        self.ears = []
        for s in (-1, 1):
            e = K.sphere(f"MEar{s}", 0.082, M["fur"], cel, self.neck)
            inner = K.sphere(f"MEarIn{s}", 0.058, M["pink"], cel, e)
            inner.location = (0.12, 0, -0.012)         # just in front of the ear dish (parent x is squashed)
            self.ears.append((s, e))
        self.nose = K.sphere("MNose", 0.02, M["nose"], cel, self.neck, 12, 6)
        self.eyes = {}
        for s in (-1, 1):
            e = K.sphere(f"MEye{s}", 0.034, M["eye"], cel, self.neck, 16, 8)
            h = K.sphere(f"MHi{s}", 0.012, M["hi"], ink, self.neck, 8, 4)
            closed = K.curve(f"MClosed{s}", [(-0.03, -0.01, 0), (0, 0.012, 0), (0.03, -0.01, 0)], K.INK_W * 0.7,
                             M["line"], ink, self.neck)
            happy = K.curve(f"MHappy{s}", [(-0.028, -0.014, 0), (0, 0.016, 0), (0.028, -0.014, 0)], K.INK_W * 0.7,
                            M["line"], ink, self.neck, order=2)
            blush = K.disc(f"MBlush{s}", 0.022, M["blush"], ink, self.neck)
            blush.scale = (1.4, 0.7, 1)
            whisk = [K.curve(f"MWh{s}{k}", [(0, 0, 0), (0.05, 0.004, 0), (0.09, -0.004, 0)], K.INK_W * 0.45,
                             M["line"], ink, self.neck) for k in range(2)]
            self.eyes[s] = dict(eye=e, hi=h, closed=closed, happy=happy, blush=blush, whisk=whisk)
        self.mouth = K.curve("MMouth", [(-0.02, 0.006, 0), (-0.01, -0.006, 0), (0, 0.003, 0), (0.01, -0.006, 0),
                                        (0.02, 0.006, 0)], K.INK_W * 0.6, M["line"], ink, self.neck, order=2)
        self.mouth_open = K.disc("MMouthO", 0.022, M["mouth"], cel, self.neck)
        self.tongue = K.sphere("MTongue", 0.02, M["tongue"], cel, self.neck, 12, 6)
        self.hands = [K.sphere(f"MHand{i}", 0.032, M["pink"], cel, self.root, 12, 6) for i in range(2)]
        self.feet = [K.sphere(f"MFoot{i}", 0.032, M["pink"], cel, self.root, 12, 6) for i in range(2)]
        for f in self.feet:
            f.scale = (1.5, 0.9, 0.6)
        self.tail = K.curve("MTail", [(0, 0, 0)] * 6, 0.03, M["tail"], cel, self.root, order=4)

    def place(self, obj, d, lift=1.0, roll=0.0):
        d = Vector(d).normalized()
        p = Vector((d.x * HR * HS.x, d.y * HR * HS.y, d.z * HR * HS.z)) * lift
        n = Vector((d.x / HS.x, d.y / HS.y, d.z / HS.z)).normalized()
        obj.rotation_mode = "QUATERNION"
        q = n.to_track_quat("Z", "Y")
        if roll:
            q = q @ Quaternion((0, 0, 1), roll)
        obj.rotation_quaternion = q
        obj.location = p

    def pose(self, P):
        self.root.location = P.get("root", (0, 0, 0))
        self.root.rotation_euler = (math.radians(P.get("roll", 0)), math.radians(P.get("pitch", 0)),
                                    math.radians(P.get("yaw", -30)))
        sq = P.get("squash", 1.0)
        self.root.scale = (1 / math.sqrt(sq), 1 / math.sqrt(sq), sq)
        self.body.location = P.get("body", (0, 0, 0.13))
        self.body.scale = P.get("body_s", (1.05, 0.92, 1.0))
        self.neck.location = P.get("neck", (0.08, 0, 0.24))
        hp, hy, hr = P.get("head", (0, 0, 0))
        self.neck.rotation_euler = (math.radians(hr), math.radians(hp), math.radians(hy + P.get("face", 0)))
        ear = P.get("ears", 0.0)   # 0 up, 1 flat back
        for s, e in self.ears:
            # big round dish ears, thin along the face direction so they read as discs from the front
            e.rotation_mode = "XYZ"
            e.location = (lerp_v(-0.01, -0.07, ear), s * lerp_v(0.10, 0.09, ear), lerp_v(0.10, 0.05, ear))
            e.rotation_euler = (math.radians(s * -18), math.radians(lerp_v(0, 55, ear)), 0)
            e.scale = (0.30, 1, 1)
        self.place(self.nose, (1, 0, -0.05), 1.02)
        em = P.get("eyes", "open")
        look = P.get("look", (0, 0))
        for s, f in self.eyes.items():
            ed = Vector((1, s * 0.5, 0.18))
            big = {"wide": 1.35, "open": 1.12}.get(em, 1.0)
            f["eye"].scale = (0.75 * big, 1.05 * big, 0.45)
            self.place(f["eye"], ed, 0.96)
            self.place(f["hi"], ed + Vector((0, s * -0.06 + look[0] * 0.1, 0.12 + look[1] * 0.1)), 1.04)
            for k in ("closed", "happy"):
                self.place(f[k], ed, 1.03)
                f[k].hide_render = em != k
            f["eye"].hide_render = f["hi"].hide_render = em in ("closed", "happy")
            self.place(f["blush"], (1, s * 0.85, -0.3), 1.0)
            for k, w in enumerate(f["whisk"]):
                self.place(w, (1, s * 0.3, -0.18 - 0.1 * k), 1.0,
                           roll=math.radians(180 if s > 0 else 0) + math.radians(s * (6 - 14 * k)))
        mo = P.get("mouth", "smile")
        self.mouth.hide_render = mo != "smile"
        self.mouth_open.hide_render = mo not in ("open", "tongue")
        self.tongue.hide_render = mo != "tongue"
        self.place(self.mouth, (1, 0, -0.42), 1.04)
        self.place(self.mouth_open, (1, 0, -0.45), 1.05)
        self.mouth_open.scale = (0.9, 0.8 if mo == "open" else 0.6, 1)
        self.place(self.tongue, (1, 0, -0.62), 1.03)
        self.tongue.scale = (0.9, 1.3, 0.5)
        for h, p in zip(self.hands, P.get("hands", [(0.13, -0.06, 0.12), (0.13, 0.06, 0.12)])):
            h.location = p
        for f, p in zip(self.feet, P.get("feet", [(0.04, -0.06, 0.018), (0.04, 0.06, 0.018)])):
            f.location = p
        K.set_curve(self.tail, P.get("tail", tail(0.0)), [1, 0.9, 0.8, 0.7, 0.6, 0.45])


def lerp_v(a, b, t):
    return a + (b - a) * t


def tail(wag, up=0.0, base=(-0.11, 0, 0.07)):
    pts = [base]
    x, z = base[0], base[2]
    for i in range(5):
        x -= 0.055
        z += 0.025 * math.sin(i * 1.3 + wag * math.tau) + up * 0.03
        pts.append((x, 0.02 * math.sin(i + wag * 4), z))
    return pts


# ---------------------------------------------------------------- the beats
FRONT = dict(yaw=-90, face=0)


def m_scurry(t, f):
    a = math.tau * t
    b = abs(math.sin(a)) * 0.025
    return dict(root=(0, 0, b), body=(0, 0, 0.12), body_s=(1.2, 0.9, 0.85), neck=(0.12, 0, 0.19),
                head=(8, 0, 0), ears=0.8, eyes="wide", mouth="smile", look=(0.3, 0),
                feet=[(0.06 + 0.07 * math.sin(a), -0.06, 0.02 + 0.03 * max(0, math.cos(a))),
                      (0.06 - 0.07 * math.sin(a), 0.06, 0.02 + 0.03 * max(0, -math.cos(a)))],
                hands=[(0.16 + 0.04 * math.sin(a + 1), -0.06, 0.06), (0.16 - 0.04 * math.sin(a + 1), 0.06, 0.06)],
                tail=tail(t * 2, up=0.3))


def m_peek(t, f):
    k = math.sin(math.tau * t)
    return dict(FRONT, head=(0, 0, 8 * k), ears=0.0, eyes="open", look=(0, 0.2), mouth="smile",
                hands=[(0.16, -0.08, 0.23), (0.16, 0.08, 0.23)], tail=tail(t))


def m_look(t, f):
    blink = abs(t - 0.6) < 0.05
    tilt = 14 * math.sin(math.tau * min(t / 0.5, 1) * 0.5)
    return dict(FRONT, head=(0, 0, tilt), ears=0.0, eyes="closed" if blink else "open", mouth="smile",
                hands=[(0.10, -0.08, 0.12), (0.10, 0.08, 0.12)], tail=tail(t, up=0.5))


def m_tease(t, f):
    w = math.sin(math.tau * t * 3)
    return dict(FRONT, head=(0, 0, 10 * w), ears=0.0, eyes="happy", mouth="tongue",
                hands=[(0.04, -0.13 - 0.02 * w, 0.32 + 0.03 * w), (0.04, 0.13 + 0.02 * w, 0.32 - 0.03 * w)],
                tail=tail(t * 2, up=0.8))


def m_butt(t, f):
    w = math.sin(math.tau * t * 3)
    return dict(yaw=125, face=0, body=(0.01 * w, 0.03 * w, 0.13), body_s=(1.1, 0.95, 1.0), neck=(0.06, 0, 0.22),
                head=(0, -115, 0), ears=0.2, eyes="happy", mouth="tongue",
                hands=[(0.12, -0.06, 0.06), (0.12, 0.06, 0.06)], tail=tail(t * 3, up=1.6))


def m_startle(t, f):
    j = math.sin(math.pi * min(t / 0.6, 1))
    return dict(FRONT, root=(0, 0, 0.12 * j), squash=1 + 0.12 * j, ears=0.0, eyes="wide", mouth="open",
                hands=[(0.05, -0.15, 0.34), (0.05, 0.15, 0.34)],
                feet=[(0.04, -0.08, 0.01), (0.04, 0.08, 0.01)], tail=tail(t, up=2.0))


def m_wave(t, f):
    w = math.sin(math.tau * t * 2)
    return dict(FRONT, head=(0, 0, -8), ears=0.0, eyes="happy", mouth="smile",
                hands=[(0.06, -0.15 - 0.03 * w, 0.36), (0.12, 0.07, 0.12)], tail=tail(t, up=0.5))


def m_dance(t, f):
    a = math.tau * t * 2
    hop = abs(math.sin(a)) * 0.06
    return dict(FRONT, root=(0, 0.03 * math.sin(a), hop), roll=10 * math.sin(a), head=(0, 0, -10 * math.sin(a)),
                ears=0.0, eyes="happy", mouth="open",
                hands=[(0.05, -0.14, 0.32 + 0.03 * math.sin(a)), (0.05, 0.14, 0.32 - 0.03 * math.sin(a))],
                tail=tail(t * 2, up=1.0))


def m_sniff(t, f):
    tw = math.sin(math.tau * t * 6) * (1 if (t * 3) % 1 < 0.6 else 0)
    return dict(head=(-10 + 4 * tw, 0, 0), neck=(0.10, 0, 0.23 + 0.006 * tw), ears=0.1, eyes="open",
                mouth="smile", hands=[(0.15, -0.06, 0.10), (0.15, 0.06, 0.10)], tail=tail(t))


ANIMS = {"scurry": (8, m_scurry), "peek": (12, m_peek), "look": (24, m_look), "tease": (24, m_tease),
         "butt": (24, m_butt), "startle": (12, m_startle), "wave": (24, m_wave), "dance": (24, m_dance),
         "sniff": (24, m_sniff)}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[0] if argv else os.environ.get("KICI_RENDERS", "build/renders")
    only = argv[1].split(",") if len(argv) > 1 and argv[1] != "all" else list(ANIMS)
    maxf = int(argv[argv.index("--frames") + 1]) if "--frames" in argv else None
    sc, cel, ink = K.setup_scene()
    sc.render.resolution_x = sc.render.resolution_y = RES
    sc.view_layers[0].freestyle_settings.linesets[0].linestyle.thickness = LINE_PX
    sc.camera.data.ortho_scale = ORTHO
    sc.camera.location = (0, -6, CAM_Z)
    m = Mouse(cel, ink)
    for name in only:
        n, fn = ANIMS[name]
        frames = range(n) if maxf is None else range(0, n, max(1, n // maxf))
        for i in frames:
            m.pose(fn(i / n, i))
            sc.render.filepath = os.path.join(out, f"mouse_{name}", f"{i:03d}.png")
            bpy.ops.render.render(write_still=True)
        print(f"[mouse] {name}: {n}", flush=True)


if __name__ == "__main__":
    main()
