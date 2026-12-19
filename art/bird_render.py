"""The birds: round pastel songbirds that perch on window tops, preen, and laugh at kici.

blender -b -P art/bird_render.py -- OUT_DIR [anim,anim...] [--frames N]
Writes OUT_DIR/bird_<anim>/NNN.png at 128 px (@2x of 64 pt). Bird faces +X; perch line is z = 0.
"""
import bpy, math, os, sys
from mathutils import Vector, Quaternion
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kici_render as K

RES, ORTHO, CAM_Z = 128, 0.8, 0.30
LINE_PX = 3
HR = 0.085


def lerp(a, b, t):
    return a + (b - a) * t


class Bird:
    def __init__(self, cel, ink):
        P = K.PAL
        M = self.M = {
            "body": K.cel_mat("bbody", P["bird"]), "wing": K.cel_mat("bwing", P["birdWing"]),
            "belly": K.cel_mat("bbelly", P["birdBelly"]), "beak": K.cel_mat("bbeak", P["beak"]),
            "eye": K.flat_mat("beye", P["eye"]), "hi": K.flat_mat("bhi", P["eyeHighlight"]),
            "line": K.flat_mat("bline", P["line"]), "blush": K.flat_mat("bblush", P["blush"]),
            "mouth": K.cel_mat("bmouth", P["mouth"]),
        }
        self.root = K.empty("BRoot", cel)
        self.body = K.sphere("BBody", 0.12, M["body"], cel, self.root)
        self.belly = K.sphere("BBelly", 0.095, M["belly"], ink, self.body)      # colour patch, no outline
        self.belly.location = (0.035, -0.02, -0.025); self.belly.scale = (0.8, 0.88, 0.85)
        self.tail = K.cone("BTail", 0.05, 0.14, M["wing"], cel, self.root)
        self.tail.scale = (1, 0.35, 1)
        self.wings = []
        for s in (-1, 1):
            piv = K.empty(f"BWingPiv{s}", cel, self.root)
            w = K.sphere(f"BWing{s}", 0.09, M["wing"], cel, piv)
            w.scale = (1.0, 0.25, 0.6)
            w.location = (-0.05, 0, -0.01)
            self.wings.append((s, piv, w))
        self.neck = K.empty("BNeck", cel, self.root)
        self.neck.rotation_mode = "YXZ"
        self.head = K.sphere("BHead", HR, M["body"], cel, self.neck)
        self.beak_up = K.cone("BBeakU", 0.03, 0.07, M["beak"], cel, self.neck)
        self.beak_lo = K.cone("BBeakL", 0.024, 0.055, M["beak"], cel, self.neck)
        self.eyes = {}
        for s in (-1, 1):
            e = K.sphere(f"BEye{s}", 0.024, M["eye"], cel, self.neck, 16, 8)
            e.scale = (0.5, 0.8, 1.15)
            h = K.sphere(f"BHi{s}", 0.009, M["hi"], ink, self.neck, 8, 4)
            happy = K.curve(f"BHappy{s}", [(-0.022, -0.01, 0), (0, 0.014, 0), (0.022, -0.01, 0)], K.INK_W * 0.6,
                            M["line"], ink, self.neck, order=2)
            closed = K.curve(f"BClosed{s}", [(-0.022, 0.004, 0), (0, -0.01, 0), (0.022, 0.004, 0)], K.INK_W * 0.6,
                             M["line"], ink, self.neck)
            blush = K.disc(f"BBlush{s}", 0.016, M["blush"], ink, self.neck)
            blush.scale = (1.4, 0.7, 1)
            self.eyes[s] = dict(eye=e, hi=h, happy=happy, closed=closed, blush=blush)
        self.legs = [K.curve(f"BLeg{i}", [(0, 0, 0), (0, 0, -0.05), (0.03, 0, -0.06)], K.INK_W * 0.6,
                             M["line"], ink, self.root, order=2) for i in range(2)]

    def place(self, obj, d, lift=1.0, roll=0.0):
        d = Vector(d).normalized()
        obj.rotation_mode = "QUATERNION"
        q = d.to_track_quat("Z", "Y")
        if roll:
            q = q @ Quaternion((0, 0, 1), roll)
        obj.rotation_quaternion = q
        obj.location = d * HR * lift

    def pose(self, P):
        self.root.location = P.get("root", (0, 0, 0))
        self.root.rotation_euler = (math.radians(P.get("roll", 0)), math.radians(P.get("pitch", 0)),
                                    math.radians(P.get("yaw", -30)))
        self.body.location = (0, 0, 0.13)
        self.body.rotation_euler = (0, math.radians(P.get("body_pitch", 0)), 0)
        self.tail.location = (-0.11, 0, 0.12)
        self.tail.rotation_euler = (0, math.radians(-115 + P.get("tail_up", 0)), 0)
        flap = math.radians(P.get("flap", 0))
        for s, piv, w in self.wings:
            piv.location = (0.0, s * 0.10, 0.15)
            piv.rotation_euler = (s * flap + math.radians(s * P.get("wing_out", 0)), math.radians(P.get("wing_pitch", 10)), 0)
        self.neck.location = P.get("neck", (0.07, 0, 0.25))
        hp, hy, hr = P.get("head", (0, 0, 0))
        self.neck.rotation_euler = (math.radians(hr), math.radians(hp), math.radians(hy + P.get("face", 0)))
        gape = P.get("gape", 0.0)
        for cone, d, ang in ((self.beak_up, (1, 0, -0.05), -90 + 14 * gape), (self.beak_lo, (1, 0, -0.32), -90 - 30 * gape)):
            cone.rotation_mode = "XYZ"
            cone.location = Vector(d).normalized() * HR * 0.86
            cone.rotation_euler = (0, math.radians(-ang), 0)
            cone.rotation_euler = (0, math.radians(90 + (-ang - 90)), 0)
        em = P.get("eyes", "open")
        look = P.get("look", (0, 0))
        for s, f in self.eyes.items():
            ed = Vector((0.75, s * 0.62, 0.2))
            self.place(f["eye"], ed, 0.97)
            self.place(f["hi"], ed + Vector((0, s * -0.05 + look[0] * 0.1, 0.12 + look[1] * 0.1)), 1.05)
            self.place(f["happy"], ed, 1.03)
            self.place(f["closed"], ed, 1.03)
            self.place(f["blush"], (0.55, s * 0.8, -0.2), 1.0)
            f["happy"].hide_render = em != "happy"
            f["closed"].hide_render = em != "closed"
            f["eye"].hide_render = f["hi"].hide_render = em in ("happy", "closed")
        tuck = P.get("legs_tucked", False)
        for i, leg in enumerate(self.legs):
            leg.location = (0.01, -0.035 + 0.07 * i, 0.06)
            leg.hide_render = tuck


# ---------------------------------------------------------------- beats
def b_fly(t, f):
    a = math.tau * t
    return dict(root=(0, 0, 0.06 + 0.02 * math.sin(a)), body_pitch=-12, flap=55 * math.sin(a), wing_pitch=0,
                wing_out=20, head=(-6, 0, 0), legs_tucked=True, tail_up=10, eyes="open")


def b_perch(t, f):
    bob = math.sin(math.tau * t * 2)
    blink = abs(t - 0.7) < 0.04
    return dict(head=(6 * max(0, bob), 12 * math.sin(math.tau * t), 0), eyes="closed" if blink else "open",
                tail_up=8 * math.sin(math.tau * t * 3))


def b_hop(t, f):
    j = math.sin(math.pi * t)
    return dict(root=(0, 0, 0.07 * j), flap=25 * j, wing_out=10 * j, head=(-4, 0, 0), eyes="open",
                legs_tucked=j > 0.3, tail_up=15 * j)


def b_preen(t, f):
    k = math.sin(math.tau * t * 2)
    return dict(head=(40 + 10 * k, 135, 0), neck=(0.02, 0, 0.23), wing_out=25 + 10 * k, eyes="closed",
                tail_up=10 * math.sin(math.tau * t * 3))


def b_look(t, f):
    tilt = 20 * math.sin(math.pi * min(t / 0.4, 1))
    blink = abs(t - 0.75) < 0.04
    return dict(yaw=-80, face=0, head=(0, 0, tilt), eyes="closed" if blink else "open", look=(0, 0.2))


def b_mock(t, f):
    a = math.tau * t * 4
    return dict(yaw=-65, face=0, root=(0, 0, 0.015 * abs(math.sin(a))), head=(-14, 0, 10 * math.sin(a / 2)),
                gape=0.5 + 0.5 * math.sin(a), eyes="happy", flap=20 * math.sin(a), wing_out=35, tail_up=20)


ANIMS = {"fly": (8, b_fly), "perch": (24, b_perch), "hop": (12, b_hop), "preen": (24, b_preen),
         "look": (24, b_look), "mock": (24, b_mock)}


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
    b = Bird(cel, ink)
    for name in only:
        n, fn = ANIMS[name]
        frames = range(n) if maxf is None else range(0, n, max(1, n // maxf))
        for i in frames:
            b.pose(fn(i / n, i))
            sc.render.filepath = os.path.join(out, f"bird_{name}", f"{i:03d}.png")
            bpy.ops.render.render(write_still=True)
        print(f"[bird] {name}: {n}", flush=True)


if __name__ == "__main__":
    main()
