"""kici at other ages: the same cat as a kitten and as a senior, as sprite variants "kitten" and "senior".

blender -b -P art/age_render.py -- OUT [kitten|senior|sickkit|sickold|all|allsick] [anim,anim...] [--frames N]
  Writes OUT/<anim>_kitten/NNN.png and OUT/<anim>_senior/NNN.png (and _sickkit / _sickold: the sick green
  fur at kitten / senior proportions, for the anims a sick cat uses): same 256 px frames, camera, ground line
  and frame counts as art/kici_render.py, so art/pack_sheets.py packs them like any other "<anim>_<variant>".
  With no anim list it renders CORE (below) plus any of EXTRA that exist in kici_render.ANIMS.

This file only wraps kici_render (imported as K): it adds two entries to K.VARIANTS and a few colours to
K.PAL in memory, and subclasses K.Cat. Nothing in kici_render.py, pack_sheets.py or palette.json is changed.

Kitten (about 70% of the adult's height, same anchor):
  * the whole rig is scaled by KITTEN_S about the pose's contact point (the ground under her; the window
    corner for "scramble"; the post for "scratchpost"; the bowl for "eat"), so every anchor the app uses holds;
  * the head is scaled back up by KITTEN_HEAD (a baby's big head) and the eyes a little more;
  * in the pose itself: body points are lowered (shorter legs), torso and legs are thicker (rounder,
    fluffier), and the tail is shorter and thicker.
Senior (adult size):
  * a little leaner (girth, leg radius), a whitened muzzle that has spread, frosted brows, heavier eyelids
    (a lid line over open eyes), and a slightly lower head carriage.
"""
import bpy, math, os, sys
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kici_render as K

# ---- in-memory additions (report these to fold into kici_render.py / palette.json later)
K.VARIANTS["kitten"] = (1.06, 0.90, 0.078, "fur", False, False)
K.VARIANTS["senior"] = (0.87, 1.00, 0.066, "fur", False, False)
K.VARIANTS["sickkit"] = K.VARIANTS["kitten"][:3] + ("sickFur",) + K.VARIANTS["kitten"][4:]
K.VARIANTS["sickold"] = K.VARIANTS["senior"][:3] + ("sickFur",) + K.VARIANTS["senior"][4:]
STAGE = {"kitten": "kitten", "senior": "senior", "sickkit": "kitten", "sickold": "senior"}
SICK = ["sick", "mope", "vomit", "climb", "climbdown", "fall", "leap", "dangle", "sit", "rest", "nap", "run", "eat", "beg"]
K.PAL["seniorMuzzle"] = ["#FBFAF7", "#DEDAD4"]      # whitened, slightly grey in shadow
K.PAL["seniorFrost"] = "#EFEAE3"                    # frosted brows and chin

KITTEN_S = 0.63          # whole-body scale
KITTEN_HEAD = 1.36       # head scale relative to the (already scaled) body
KITTEN_EYE = 1.10        # eyes relative to the head
KITTEN_LEG_Z = 0.90      # body height factor in the pose (shorter legs)
KITTEN_TAIL = 0.72       # tail length factor

CORE = ["sit", "rest", "nap", "run", "climb", "leap", "fall", "groom", "eat", "happy", "greet", "crouch",
        "wiggle", "stalk", "sad", "hiss", "glare", "lookaround", "slowblink", "knead", "stretch", "yawn",
        "roll", "scramble", "dangle", "bat", "beg", "stare", "headbump", "spin", "dream", "sunbathe", "swat",
        "carry", "zoom", "pushpaw", "scratchpost"]
EXTRA = ["climbup", "tailup", "bury", "lookaway", "pawlift", "lookback", "sprawl", "sitback", "climbdown", "wrapsit",
         "flehmen", "oneeye", "dragtail", "scrollwatch", "highfive",
         "tailchase", "tailcaught", "nodoff", "blep", "humansit", "paweyes", "arch", "liplick", "pawshake",
         "earswivel", "headtilt", "taillash", "dustmotes", "wantout", "basket",
         "toebeans", "wallrun", "backflip", "bridge", "tuckloaf", "mrrp", "lickcursor", "peekedge", "yowl", "dizzy", "lookup", "headbob", "flatears", "hangpeek", "clapjump", "drink", "qtailrun", "airplane", "hiccup", "sleeprun", "draped", "earclean", "toenibble", "flop", "airknead", "squint", "sniff", "freeze", "wetsulk", "shakeoff", "chinlift", "crosseyed", "tug", "sniffground", "snagged", "rummage", "wrestle"]


def _pivot(anim, P):
    """World point the kitten is scaled about, so the pose's contact point stays where the app expects it."""
    if anim == "scramble":
        return Vector((K.SCRAMBLE_LEDGE[0], 0, K.SCRAMBLE_LEDGE[1]))       # the window corner under her paws
    if anim == "scratchpost":
        return Vector((getattr(K, "SCRATCH_POST_X", 0.36), 0, 0))           # the post she's raking
    r, root = P.get("roll", 0), P.get("root", (0, 0, 0))
    if 150 <= abs(r) % 360 <= 210 and root[2] > 0.3:
        return Vector((root[0], 0, 0))                                      # on her back: the floor under her
    if P.get("bowl"):
        b = P.get("bowl_at", (0.52, -0.05, 0))
        return Vector((b[0] - 0.10, 0, 0))                                  # the near rim of her bowl
    return None                                                             # the root itself (ground / wall)


class AgedCat(K.Cat):
    def __init__(self, variant, cel, ink):
        super().__init__(variant, cel, ink)
        age = STAGE.get(variant, variant)                # "sickkit" is a kitten, "sickold" a senior
        self.age = age
        self.anim = ""
        if age == "senior":
            mz = bpy.data.objects.get("Muzzle")
            if mz is not None:
                mz.data.materials.clear()
                mz.data.materials.append(K.cel_mat("seniorMuzzle", K.PAL["seniorMuzzle"], 0.1))
                mz.scale = (1.42, 0.80, 0.30)                    # the white has spread over the cheeks
                self.place(mz, (1, 0, -0.40), 0.97)
            frost = K.flat_mat("seniorFrost", K.PAL["seniorFrost"])
            self.frost = []
            for side in (-1, 1):
                d = K.disc(f"Frost{side}", 0.042, frost, ink, self.headc)
                d.scale = (1.15, 0.42, 1)
                self.place(d, (1, side * 0.47, 0.37), 1.0, roll=math.radians(-14 * side))
                self.frost.append(d)
            chin = K.disc("FrostChin", 0.045, frost, ink, self.headc)
            chin.scale = (1.5, 0.6, 1)
            self.place(chin, (1, 0, -0.66), 1.0)

    def pose(self, P):
        P = dict(P)
        if self.age == "kitten":
            kz = KITTEN_LEG_Z
            low = lambda p: (p[0], p[1], p[2] * kz)
            P["chest"], P["hip"] = low(P["chest"]), low(P["hip"])
            n = P["neck"]
            P["neck"] = (n[0] + 0.025, n[1], n[2] * kz + 0.06)    # room for the bigger head
            P["legs"] = {k: (low(top), paw) for k, (top, paw) in P["legs"].items()}
            if "extra_balls" in P:
                P["extra_balls"] = [(low(co), rad) for co, rad in P["extra_balls"]]
            P["torso_r"] = P.get("torso_r", 0.25) * 1.10
            P["leg_k"] = P.get("leg_k", 1.0) * 1.16
            base = Vector(P["tail"][0])
            P["tail"] = [tuple(base + (Vector(p) - base) * KITTEN_TAIL) for p in P["tail"]]
            P["tail_puff"] = P.get("tail_puff", 1.0) * 1.15
        else:
            hp, hy, hr = P.get("head", (0, 0, 0))
            P["head"] = (hp + 4, hy, hr)                         # carries her head a touch lower
        super().pose(P)

        if self.age == "kitten":
            r = self.root
            r.scale = tuple(c * KITTEN_S for c in r.scale)
            piv = _pivot(self.anim, P)
            if piv is not None:
                loc = Vector(r.location)
                r.location = piv + (loc - piv) * KITTEN_S
            self.headc.scale = (KITTEN_HEAD,) * 3
            for f in self.feat.values():            # (K.Cat.pose resets the eye's scale every frame)
                f["eye"].scale = tuple(c * KITTEN_EYE for c in f["eye"].scale)
            # her props shrink with her: the toy in her mouth hangs off the (bigger) head, so undo the head's
            # extra scale; the bowl isn't parented to her, so scale it about the same pivot as her body
            self.toy.scale = (0.8 / KITTEN_HEAD,) * 3
            if P.get("bowl"):
                bpiv = piv if piv is not None else Vector(r.location)
                bl = Vector(self.bowl.location)
                self.bowl.location = bpiv + (bl - bpiv) * KITTEN_S
                self.bowl.scale = (1.35 * KITTEN_S,) * 3
        else:
            em = P.get("eyes", "open")
            if em in ("open", "wide", "sad"):
                for side, f in self.feat.items():
                    ed = Vector((1, side * 0.46, 0.06))
                    f["lid"].hide_render = False
                    self.place(f["lid"], ed + Vector((0, 0, 0.055)), 1.03)
                    s = f["eye"].scale
                    f["eye"].scale = (s[0], s[1] * 0.84, s[2])


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    max_frames = None
    if "--frames" in argv:
        i = argv.index("--frames")
        max_frames = int(argv[i + 1])
        del argv[i:i + 2]
    out = argv[0] if argv else os.environ.get("KICI_RENDERS", "build/renders")
    sel = argv[1] if len(argv) > 1 else "all"
    ages = (["kitten", "senior"] if sel == "all" else ["sickkit", "sickold"] if sel == "allsick" else sel.split(","))
    if len(argv) > 2 and argv[2] != "all":
        names = argv[2].split(",")
    elif all(a.startswith("sick") for a in ages):
        names = SICK
    else:
        names = CORE + [a for a in EXTRA if a in K.ANIMS]
    missing = [a for a in names if a not in K.ANIMS]
    names = [a for a in names if a in K.ANIMS]
    if missing:
        print(f"[age] not in kici_render.ANIMS, skipped: {','.join(missing)}", flush=True)
    for age in ages:
        sc, cel, ink = K.setup_scene()
        cat = AgedCat(age, cel, ink)
        for name in names:
            n, fn = K.ANIMS[name][0], K.ANIMS[name][1]
            cat.anim = name
            frames = range(n) if max_frames is None else range(0, n, max(1, n // max_frames))
            for f in frames:
                cat.pose(fn(f / n, f))
                sc.render.filepath = os.path.join(out, f"{name}_{age}", f"{f:03d}.png")
                bpy.ops.render.render(write_still=True)
            print(f"[age] rendered {name}_{age}: {len(list(frames))} frames", flush=True)


if __name__ == "__main__":
    main()
