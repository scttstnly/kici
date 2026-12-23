"""The guest cats: kici's rig in neutral KEY colours, in four coat patterns and three ages, for the app to
recolour per cat at run time.

blender -b -P art/guest_render.py -- OUT [variant,variant...|all] [anim,anim...|all] [--frames N] [--threads N]
  Writes OUT/<anim>_<variant>/NNN.png (256 px frames, kici's camera / ground line / frame counts), packed by
  art/pack_sheets.py like any other "<anim>_<variant>".

Variants (12) = look x age:
  looks:  visitor (solid coat), points (Siamese), tux (tuxedo / bicolour), tabby
  ages:   "" adult, "kit" kitten, "old" senior     e.g. "points", "pointskit", "pointsold"
Key colours (never seen; the app swaps each two-tone cel pair for the cat's own colours):
  visitorFur  base coat               (the existing pair, unchanged)
  guestMark   points / stripes / the dark of a tuxedo
  guestWhite  tuxedo bib, paws and blaze
Each region is a flat two-tone cel pair far (in RGB) from every other colour in the frame, so the app's
segment projection can't confuse them.

Patterns are shader masks, so they follow every pose: the body (one metaball) is masked by distance to
empties that the pose moves (paws, lower legs, chest) and by position along the spine (the torso pivot);
the head by its own object coordinates; the tail by distance from its base (rings); ears per object.
Kitten and senior proportions and greying are art/age_render.py's (AgedCat), reused as is.
"""
import bpy, math, os, sys, time
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kici_render as K
import age_render as A

K.PAL.setdefault("guestMark", ["#8E5CC9", "#6A3FA0"])
K.PAL.setdefault("guestWhite", ["#6FE3C8", "#3FB59A"])

LOOKS = ["visitor", "points", "tux", "tabby"]
AGES = {"": None, "kit": "kitten", "old": "senior"}
VARIANTS = [l + a for l in LOOKS for a in AGES]

# the same girth / legs as kici at each age, in the visitor coat
for look in LOOKS:
    for suf, age in AGES.items():
        base = K.VARIANTS["normal"] if age is None else K.VARIANTS[age]
        K.VARIANTS.setdefault(look + suf, base[:3] + ("visitorFur",) + base[4:])

ANIMS = ["sit", "rest", "nap", "run", "climb", "leap", "fall", "groom", "eat", "happy", "greet", "crouch", "wiggle",
         "stalk", "sad", "hiss", "glare", "lookaround", "slowblink", "knead", "stretch", "yawn", "roll", "scramble",
         "dangle", "bat", "beg", "stare", "headbump", "spin", "dream", "sunbathe", "swat", "carry", "zoom", "pushpaw",
         "scratchpost", "tailup", "bury", "lookaway", "pawlift", "lookback", "sprawl", "sitback", "climbdown",
         "wrapsit", "flehmen", "oneeye", "dragtail", "sneeze", "sploot", "chatter", "scratch", "shake", "cling",
         "bunnykick", "mope", "sick", "vomit", "wrestle", "toebeans"]


# ---------------------------------------------------------------- pattern materials
def pattern_mat(name, base, patch, mask_fn, thr=0.32):
    """A cel material in two coats: `patch` where mask_fn(nt) > 0.5, else `base`. Hard edges, no blending."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    dot = nt.nodes.new("ShaderNodeVectorMath"); dot.operation = "DOT_PRODUCT"
    dot.inputs[1].default_value = K.LIGHT
    nt.links.new(geo.outputs["Normal"], dot.inputs[0])

    def ramp(pair):
        r = nt.nodes.new("ShaderNodeValToRGB")
        r.color_ramp.interpolation = "CONSTANT"
        e = r.color_ramp.elements
        e[0].position, e[0].color = 0.0, K.lin(pair[1])
        e[1].position, e[1].color = thr, K.lin(pair[0])
        nt.links.new(dot.outputs["Value"], r.inputs[0])
        return r

    ra, rb = ramp(base), ramp(patch)
    mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"
    step = math_node(nt, "GREATER_THAN", mask_fn(nt), 0.5)
    nt.links.new(step, mix.inputs["Factor"])
    nt.links.new(ra.outputs["Color"], mix.inputs[6])
    nt.links.new(rb.outputs["Color"], mix.inputs[7])
    em = nt.nodes.new("ShaderNodeEmission")
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(mix.outputs[2], em.inputs["Color"])
    nt.links.new(em.outputs[0], out.inputs[0])
    return m


def math_node(nt, op, a, b=None):
    n = nt.nodes.new("ShaderNodeMath"); n.operation = op
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            n.inputs[i].default_value = v
        else:
            nt.links.new(v, n.inputs[i])
    return n.outputs[0]


def coords(nt, obj, kind="Object"):
    """Shading point in `obj`'s space (or this object's own space if obj is None), split into x, y, z."""
    tc = nt.nodes.new("ShaderNodeTexCoord")
    if obj is not None:
        tc.object = obj
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs[kind], sep.inputs[0])
    return tc.outputs[kind], sep.outputs[0], sep.outputs[1], sep.outputs[2]


def near(nt, obj, r):
    """1 within distance r of empty `obj`."""
    vec, _, _, _ = coords(nt, obj)
    ln = nt.nodes.new("ShaderNodeVectorMath"); ln.operation = "LENGTH"
    nt.links.new(vec, ln.inputs[0])
    return math_node(nt, "LESS_THAN", ln.outputs["Value"], r)


def oval(nt, obj, centre, scale, r):
    """1 inside an ellipsoid round `centre` (in obj's space, or the shaded object's own), axes scaled by `scale`."""
    vec, _, _, _ = coords(nt, obj)
    sub = nt.nodes.new("ShaderNodeVectorMath"); sub.operation = "SUBTRACT"
    nt.links.new(vec, sub.inputs[0]); sub.inputs[1].default_value = centre
    mul = nt.nodes.new("ShaderNodeVectorMath"); mul.operation = "MULTIPLY"
    nt.links.new(sub.outputs[0], mul.inputs[0]); mul.inputs[1].default_value = scale
    ln = nt.nodes.new("ShaderNodeVectorMath"); ln.operation = "LENGTH"
    nt.links.new(mul.outputs[0], ln.inputs[0])
    return math_node(nt, "LESS_THAN", ln.outputs["Value"], r)


def any_of(nt, xs):
    out = xs[0]
    for x in xs[1:]:
        out = math_node(nt, "MAXIMUM", out, x)
    return out


def all_of(nt, xs):
    out = xs[0]
    for x in xs[1:]:
        out = math_node(nt, "MINIMUM", out, x)
    return out


def between(nt, v, lo, hi):
    return all_of(nt, [math_node(nt, "GREATER_THAN", v, lo), math_node(nt, "LESS_THAN", v, hi)])


def band(nt, v, centre, half):
    """1 where |v - centre| < half."""
    d = math_node(nt, "ABSOLUTE", math_node(nt, "SUBTRACT", v, centre))
    return math_node(nt, "LESS_THAN", d, half)


def stripes(nt, v, freq, duty, phase=0.0):
    """1 on a regular set of bands along v (duty = fraction of each period that is striped)."""
    s = math_node(nt, "SINE", math_node(nt, "ADD", math_node(nt, "MULTIPLY", v, freq), phase))
    return math_node(nt, "GREATER_THAN", s, math.cos(math.pi * duty))


# ---------------------------------------------------------------- the guest cat
class GuestCat(A.AgedCat):
    def __init__(self, variant, cel, ink):
        look = next(l for l in LOOKS if variant.startswith(l))
        age = AGES[variant[len(look):]]
        K.Cat.__init__(self, variant, cel, ink)            # (AgedCat.__init__ assumes variant == age)
        self.age = age or "adult"
        self.look = look
        self.anim = ""
        if age == "senior":
            mz = bpy.data.objects.get("Muzzle")
            mz.data.materials.clear()
            mz.data.materials.append(K.cel_mat("seniorMuzzle", K.PAL["seniorMuzzle"], 0.1))
            mz.scale = (1.42, 0.80, 0.30)
            self.place(mz, (1, 0, -0.40), 0.97)
            frost = K.flat_mat("seniorFrost", K.PAL["seniorFrost"])
            for side in (-1, 1):
                d = K.disc(f"Frost{side}", 0.042, frost, ink, self.headc)
                d.scale = (1.15, 0.42, 1)
                self.place(d, (1, side * 0.47, 0.37), 1.0, roll=math.radians(-14 * side))
            chin = K.disc("FrostChin", 0.045, frost, ink, self.headc)
            chin.scale = (1.5, 0.6, 1)
            self.place(chin, (1, 0, -0.66), 1.0)
        if look != "visitor":
            self._patterns(cel)

    def _patterns(self, cel):
        fur, mark, white = K.PAL["visitorFur"], K.PAL["guestMark"], K.PAL["guestWhite"]
        # empties the pose moves: each paw, a point a third of the way up each leg, the chest, the tail base
        self.e = {}
        for leg in ("FN", "FF", "BN", "BF"):
            self.e[leg] = K.empty(f"Paw{leg}", cel, self.root)
            self.e[leg + "u"] = K.empty(f"Low{leg}", cel, self.root)
        self.e["chest"] = K.empty("ChestE", cel, self.root)
        self.e["tail"] = K.empty("TailBaseE", cel, self.root)
        E = self.e
        look = self.look

        if look == "points":
            body_base, body_patch = fur, mark
            def body_mask(nt):     # stockings on all four legs
                return any_of(nt, [near(nt, E[k], 0.15) for k in ("FN", "FF", "BN", "BF")]
                              + [near(nt, E[k + "u"], 0.12) for k in ("FN", "FF", "BN", "BF")])
            head_base, head_patch = fur, mark
            def head_mask(nt):     # the mask: an oval over the muzzle, eyes and cheeks
                return oval(nt, None, (0.27, 0.0, -0.04), (1.0, 0.82, 1.05), 0.165)
            ear, tail = mark, ("solid", mark)
        elif look == "tux":
            body_base, body_patch = mark, white
            def body_mask(nt):     # the bib and the front paws
                return any_of(nt, [near(nt, E["chest"], 0.17), near(nt, E["FN"], 0.11), near(nt, E["FF"], 0.11)])
            head_base, head_patch = mark, white
            def head_mask(nt):     # the blaze up the middle, and the chin
                _, x, y, z = coords(nt, None)
                blaze = all_of(nt, [math_node(nt, "GREATER_THAN", x, 0.10), band(nt, y, 0.0, 0.032),
                                    math_node(nt, "LESS_THAN", z, 0.22)])
                chin = all_of(nt, [math_node(nt, "GREATER_THAN", x, 0.02), math_node(nt, "LESS_THAN", z, -0.10)])
                return any_of(nt, [blaze, chin])
            ear, tail = mark, ("solid", mark)
        else:  # tabby
            body_base, body_patch = fur, mark
            torso = self.torso
            def body_mask(nt):     # bands over the back, rings round the legs
                _, x, y, z = coords(nt, torso)
                back = all_of(nt, [stripes(nt, x, 26.0, 0.30), math_node(nt, "GREATER_THAN", z, -0.06)])
                legs = []
                for k in ("FN", "FF", "BN", "BF"):
                    _, lx, ly, lz = coords(nt, E[k])
                    legs.append(all_of(nt, [near(nt, E[k], 0.24), math_node(nt, "GREATER_THAN", lz, 0.03),
                                            stripes(nt, lz, 34.0, 0.32)]))
                return any_of(nt, [back] + legs)
            head_base, head_patch = fur, mark
            def head_mask(nt):     # the "M": three short bars on the forehead, and a cheek stripe each side
                _, x, y, z = coords(nt, None)
                fore = all_of(nt, [math_node(nt, "GREATER_THAN", x, 0.10), between(nt, z, 0.07, 0.24),
                                   any_of(nt, [band(nt, y, 0.0, 0.020), band(nt, y, 0.085, 0.020),
                                               band(nt, y, -0.085, 0.020)])])
                cheeks = all_of(nt, [between(nt, x, 0.05, 0.17), band(nt, z, -0.02, 0.016),
                                     math_node(nt, "GREATER_THAN", math_node(nt, "ABSOLUTE", y), 0.18)])
                return any_of(nt, [fore, cheeks])
            ear, tail = fur, ("rings", mark)

        bm = pattern_mat(f"body_{look}", body_base, body_patch, body_mask)
        self.body.data.materials.clear(); self.body.data.materials.append(bm)
        hm = pattern_mat(f"head_{look}", head_base, head_patch, head_mask)
        self.head.data.materials.clear(); self.head.data.materials.append(hm)
        em = K.cel_mat(f"ear_{look}", ear)
        for side, piv, outer, inner in self.ears:
            outer.data.materials.clear(); outer.data.materials.append(em)
        kind, col = tail
        if kind == "solid":
            tm = K.cel_mat(f"tail_{look}", col)
        else:
            te = E["tail"]
            def rings(nt):
                vec, _, _, _ = coords(nt, te)
                ln = nt.nodes.new("ShaderNodeVectorMath"); ln.operation = "LENGTH"
                nt.links.new(vec, ln.inputs[0])
                d = ln.outputs["Value"]
                return all_of(nt, [math_node(nt, "GREATER_THAN", d, 0.10), stripes(nt, d, 30.0, 0.38)])
            tm = pattern_mat(f"tail_{look}", fur, col, rings)
        self.tail.data.materials.clear(); self.tail.data.materials.append(tm)

    def pose(self, P):
        if self.age == "adult":
            K.Cat.pose(self, P)                           # (AgedCat.pose treats anything but a kitten as a senior)
        else:
            super().pose(P)
        if self.look == "visitor":
            return
        # move the pattern empties to this pose (in the root's space, like the metaball elements; the kitten's
        # P has already been reshaped by AgedCat.pose, so recompute from the pose actually used)
        mb = self.body.data
        g, L = self.girth, self.length
        Pk = dict(P)
        if self.age == "kitten":
            low = lambda p: (p[0], p[1], p[2] * A.KITTEN_LEG_Z)
            Pk["legs"] = {k: (low(top), paw) for k, (top, paw) in P["legs"].items()}
            Pk["chest"] = low(P["chest"])
            Pk["hip"] = low(P["hip"])
        for leg, (top, paw) in Pk["legs"].items():
            top, paw = Vector(top), Vector(paw)
            if leg in self.e:
                self.e[leg].location = paw
                self.e[leg + "u"].location = paw.lerp(top, 0.38)
        chest, hip = Vector(Pk["chest"]), Vector(Pk["hip"])
        cx = (chest + hip) / 2
        chest = cx + (chest - cx) * L
        tr = Pk.get("torso_r", 0.25)
        ax = (chest - hip).normalized()
        # the bib: in front of and below the chest ball, toward the viewer
        self.e["chest"].location = chest + ax * tr * 0.55 + Vector((0, -tr * 0.35, -tr * 0.45))
        self.e["tail"].location = Vector(P["tail"][0] if self.age != "kitten" else P["tail"][0])


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    max_frames = None
    threads = None
    if "--frames" in argv:
        i = argv.index("--frames"); max_frames = int(argv[i + 1]); del argv[i:i + 2]
    if "--threads" in argv:
        i = argv.index("--threads"); threads = int(argv[i + 1]); del argv[i:i + 2]
    out = argv[0] if argv else os.environ.get("KICI_RENDERS", "build/renders")
    variants = VARIANTS if len(argv) < 2 or argv[1] == "all" else argv[1].split(",")
    names = ANIMS if len(argv) < 3 or argv[2] == "all" else argv[2].split(",")
    t0 = time.time()
    for v in variants:
        sc, cel, ink = K.setup_scene()
        if threads:
            sc.render.threads_mode = "FIXED"; sc.render.threads = threads
        cat = GuestCat(v, cel, ink)
        for name in names:
            n, fn = K.ANIMS[name][0], K.ANIMS[name][1]
            cat.anim = name
            frames = range(n) if max_frames is None else range(0, n, max(1, n // max_frames))
            for f in frames:
                cat.pose(fn(f / n, f))
                sc.render.filepath = os.path.join(out, f"{name}_{v}", f"{f:03d}.png")
                bpy.ops.render.render(write_still=True)
            print(f"[guest] {name}_{v}: {len(list(frames))} frames ({time.time() - t0:.0f}s)", flush=True)


if __name__ == "__main__":
    main()
