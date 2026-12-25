"""Procedural chibi cat ("kici") rendered as manga cel-shaded sprite frames.

Run headless:  blender -b -P art/kici_render.py -- OUT_DIR [anim[,anim...]] [variant[,variant...]] [--frames N]
  anim names come from ANIMS; "props" renders every prop, or name single props (poop, toy, pen, mug, box, ball,
  post, bowl, bowlfull, litter, litterused, bag, catnip, puddle).
  Variants: normal, frail, overweight, sick, and "visitor" (the stray cat: same rig, blue-grey fur).

Look: flat two-tone emission fills (N.L through a constant ColorRamp, so no lighting noise) and
Freestyle ink lines in palette "line" colour. Objects in the "Ink" collection (whiskers, mouth line,
highlights, blush, ribs) are drawn without outlines; everything in "Cel" gets one.

Coordinates: cat faces +X, Z is up, camera looks along +Y. Ground (or window top) is z = 0.
Frames are 256x256 px (@2x of a 128 pt sprite); ink is 4 px (= 2 pt on screen).
"""
import bpy, bmesh, json, math, os, sys
from mathutils import Vector, Quaternion, Euler

HERE = os.path.dirname(os.path.abspath(__file__))
PAL = json.load(open(os.path.join(HERE, "palette.json")))

RES = 256
ORTHO = 1.6
CAM_Z = 0.62                      # frame centre height; ground lands ~29 px above the bottom
LINE_PX = 4
LIGHT = Vector((-0.45, -0.55, 0.70)).normalized()   # upper-left-front, fixed in screen space
YAW = -32.0                       # 3/4 view: nose turned toward the camera


# ---------------------------------------------------------------- colour + materials
def lin(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple((x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c) + (1.0,)


def cel_mat(name, pair, thr=0.32):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    dot = nt.nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    dot.inputs[1].default_value = LIGHT
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = 0.0, lin(pair[1])
    e[1].position, e[1].color = thr, lin(pair[0])
    em = nt.nodes.new("ShaderNodeEmission")
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(geo.outputs["Normal"], dot.inputs[0])
    nt.links.new(dot.outputs["Value"], ramp.inputs[0])
    nt.links.new(ramp.outputs["Color"], em.inputs["Color"])
    nt.links.new(em.outputs[0], out.inputs[0])
    return m


def flat_mat(name, hexcol):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = lin(hexcol)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(em.outputs[0], out.inputs[0])
    return m


# ---------------------------------------------------------------- scene
def setup_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 16
    sc.cycles.use_denoising = False
    sc.cycles.max_bounces = 0
    sc.cycles.filter_width = 1.0
    sc.render.resolution_x = sc.render.resolution_y = RES
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"

    cel = bpy.data.collections.new("Cel")
    ink = bpy.data.collections.new("Ink")
    sc.collection.children.link(cel)
    sc.collection.children.link(ink)

    sc.render.use_freestyle = True
    sc.render.line_thickness_mode = "ABSOLUTE"
    sc.render.line_thickness = 1.0
    vl = sc.view_layers[0]
    vl.use_freestyle = True
    fs = vl.freestyle_settings
    fs.crease_angle = math.radians(120)
    ls = fs.linesets[0] if len(fs.linesets) else fs.linesets.new("Ink")
    ls.select_by_visibility = True
    ls.visibility = "VISIBLE"
    ls.select_by_edge_types = True
    ls.select_silhouette = ls.select_border = ls.select_crease = True
    ls.select_external_contour = True
    ls.select_by_collection = True
    ls.collection = cel
    ls.collection_negation = "INCLUSIVE"
    sty = ls.linestyle or bpy.data.linestyles.new("Ink")
    ls.linestyle = sty
    sty.color = lin(PAL["line"])[:3]
    sty.thickness = LINE_PX
    sty.caps = "ROUND"
    sty.chaining = "PLAIN"

    cam_d = bpy.data.cameras.new("Cam")
    cam_d.type = "ORTHO"
    cam_d.ortho_scale = ORTHO
    cam = bpy.data.objects.new("Cam", cam_d)
    sc.collection.objects.link(cam)
    cam.location = (0, -6, CAM_Z)
    cam.rotation_euler = (math.radians(90), 0, 0)
    sc.camera = cam
    return sc, cel, ink


# ---------------------------------------------------------------- mesh helpers
def link(obj, coll, parent=None):
    coll.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def mesh_obj(name, build, mat, coll, parent=None, smooth=True):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    build(bm)
    if smooth:
        for f in bm.faces:
            f.smooth = True
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    return link(bpy.data.objects.new(name, me), coll, parent)


def sphere(name, r, mat, coll, parent=None, segs=40, rings=20):
    return mesh_obj(name, lambda bm: bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=r),
                    mat, coll, parent)


def cone(name, r, h, mat, coll, parent=None):
    def b(bm):
        bmesh.ops.create_cone(bm, cap_ends=True, segments=24, radius1=r, radius2=0.0, depth=h)
        bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0, h / 2))
    return mesh_obj(name, b, mat, coll, parent, smooth=False)


def disc(name, r, mat, coll, parent=None):
    return mesh_obj(name, lambda bm: bmesh.ops.create_circle(bm, cap_ends=True, segments=32, radius=r),
                    mat, coll, parent, smooth=False)


def empty(name, coll, parent=None):
    return link(bpy.data.objects.new(name, None), coll, parent)


def curve(name, pts, width, mat, coll, parent=None, order=3, caps=True):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = width / 2
    cu.bevel_resolution = 3
    cu.use_fill_caps = caps
    cu.resolution_u = 8
    sp = cu.splines.new("NURBS")
    sp.points.add(len(pts) - 1)
    for p, c in zip(sp.points, pts):
        p.co = (c[0], c[1], c[2], 1.0)
    sp.order_u = min(order, len(pts))
    sp.use_endpoint_u = True
    cu.materials.append(mat)
    return link(bpy.data.objects.new(name, cu), coll, parent)


def set_curve(obj, pts, radii=None):
    sp = obj.data.splines[0]
    for i, (p, c) in enumerate(zip(sp.points, pts)):
        p.co = (c[0], c[1], c[2], 1.0)
        p.radius = radii[i] if radii else 1.0


INK_W = LINE_PX * ORTHO / RES       # world width of a 4 px ink stroke


# ---------------------------------------------------------------- the cat
VARIANTS = {
    #           girth  length  leg_r   fur        ribs   sunken
    "normal":    (1.00, 1.00, 0.074, "fur",     False, False),
    "frail":     (0.80, 0.97, 0.060, "fur",     True,  True),
    "overweight": (1.30, 1.22, 0.084, "fur",    False, False),
    "sick":      (1.00, 1.00, 0.074, "sickFur", False, False),
    "visitor":   (1.00, 1.00, 0.074, "visitorFur", False, False),   # the stray who visits
}

HEAD_R = 0.275
HEAD_S = Vector((0.98, 1.10, 0.90))


class Cat:
    def __init__(self, variant, cel, ink):
        self.v = variant
        girth, length, leg_r, fur, ribs, sunken = VARIANTS[variant]
        self.girth, self.length, self.leg_r, self.sunken = girth, length, leg_r, sunken
        self.cel, self.ink = cel, ink
        M = self.M = {
            "fur": cel_mat("fur", PAL[fur]),
            "muzzle": cel_mat("muzzle", PAL["sickFur"] if fur == "sickFur" else PAL["muzzle"], 0.1),
            "inner": cel_mat("inner", PAL["innerEar"]),
            "nose": cel_mat("nose", PAL["nose"]),
            "mouth": cel_mat("mouth", PAL["mouth"]),
            "tongue": cel_mat("tongue", PAL["tongue"]),
            "fang": cel_mat("fang", PAL["fang"]),
            "vomit": cel_mat("vomit", PAL["vomit"]),
            "bowl": cel_mat("bowl", PAL["bowl"]),
            "kibble": cel_mat("kibble", PAL["kibble"]),
            "line": flat_mat("line", PAL["line"]),
            "eye": flat_mat("eye", PAL["eye"]),
            "hi": flat_mat("hi", PAL["eyeHighlight"]),
            "blush": flat_mat("blush", PAL["sickFur"][1] if fur == "sickFur" else PAL["blush"]),
            "sunken": flat_mat("sunken", PAL["sunken"]),
        }
        self.root = empty("Root", cel)

        mb = bpy.data.metaballs.new("BodyMB")
        mb.resolution = 0.03
        mb.render_resolution = 0.012
        mb.threshold = 0.6
        mb.materials.append(M["fur"])
        self.body = link(bpy.data.objects.new("BodyMB", mb), cel, self.root)

        self.torso = empty("TorsoPivot", cel, self.root)
        self.ribs = []
        if ribs:
            for i, (dx, s) in enumerate(((0.07, 1.0), (0.0, 1.0), (-0.07, 0.9))):
                pts = [(dx + 0.025 * math.sin(a) * s, 0, -0.06 * s + 0.11 * s * a / 1.3) for a in
                       (0.0, 0.45, 0.9, 1.3)]
                self.ribs.append(curve(f"rib{i}", pts, INK_W * 0.8, M["line"], ink, self.torso))

        # tail
        self.tail = curve("Tail", [(0, 0, 0)] * 6, 0.088, M["fur"], cel, self.root, order=4)
        self.tail.data.bevel_resolution = 4

        # head
        self.neck = empty("Neck", cel, self.root)
        self.neck.rotation_mode = "YXZ"   # pitch first, then turn about the body axis
        self.headc = empty("HeadC", cel, self.neck)
        self.headc.location = (0.07, 0, 0.12)
        self.head = sphere("Head", HEAD_R, M["fur"], cel, self.headc, 48, 24)
        self.head.scale = HEAD_S
        mz = sphere("Muzzle", 0.10, M["muzzle"], ink, self.headc)
        mz.scale = (1.15, 0.62, 0.30)
        self.place(mz, (1, 0, -0.42), 0.97)
        self.ears = []
        for side in (-1, 1):
            piv = empty(f"EarPiv{side}", cel, self.headc)
            outer = cone(f"Ear{side}", 0.115, 0.19, M["fur"], cel, piv)
            inner = cone(f"EarIn{side}", 0.07, 0.13, M["inner"], cel, piv)
            inner.location = (0.0, 0, 0.012)
            inner.rotation_euler = (0, 0, 0)
            self.ears.append((side, piv, outer, inner))
        nose = sphere("Nose", 0.028, M["nose"], cel, self.headc, 16, 8)
        nose.scale = (1.3, 0.8, 0.7)
        self.place(nose, (1, 0, -0.25), 1.04)

        # face features, per side
        self.feat = {}
        for side in (-1, 1):
            f = self.feat[side] = {}
            eye = sphere(f"Eye{side}", 0.06, M["eye"], cel, self.headc, 24, 12)
            hi = sphere(f"Hi{side}", 0.019, M["hi"], ink, self.headc, 12, 6)
            hi2 = sphere(f"Hi2{side}", 0.009, M["hi"], ink, self.headc, 8, 4)
            f.update(eye=eye, hi=hi, hi2=hi2)
            f["closed"] = curve(f"Closed{side}", [(-0.05, -0.012, 0), (0, 0.016, 0), (0.05, -0.012, 0)],
                                INK_W, M["line"], ink, self.headc)
            f["happy"] = curve(f"Happy{side}", [(-0.045, -0.02, 0), (0, 0.025, 0), (0.045, -0.02, 0)],
                               INK_W, M["line"], ink, self.headc, order=2)
            sw = [(0.06 * (1 - k / 22) * math.cos(k * 0.62), 0.06 * (1 - k / 22) * math.sin(k * 0.62), 0)
                  for k in range(22)]
            f["swirl"] = curve(f"Swirl{side}", sw, INK_W * 0.9, M["line"], ink, self.headc, order=3)
            f["lid"] = curve(f"Lid{side}", [(-0.06, 0.0, 0), (0, 0.006, 0), (0.06, 0.0, 0)],
                             INK_W, M["line"], ink, self.headc)
            f["brow_angry"] = curve(f"BrowA{side}", [(-0.05, 0.0, 0), (0.05, -0.03, 0)], INK_W, M["line"], ink,
                                    self.headc, order=2)
            f["brow_sad"] = curve(f"BrowS{side}", [(-0.05, -0.02, 0), (0.05, 0.02, 0)], INK_W, M["line"], ink,
                                  self.headc, order=2)
            f["circle"] = disc(f"Sunk{side}", 0.05, M["sunken"], ink, self.headc)
            f["blush"] = disc(f"Blush{side}", 0.038, M["blush"], ink, self.headc)
            f["blush"].scale = (1.4, 0.75, 1)
        # mouths (one shown at a time)
        self.mouth = {
            "smile": curve("MSmile", [(-0.04, 0.012, 0), (-0.02, -0.012, 0), (0, 0.006, 0), (0.02, -0.012, 0),
                                      (0.04, 0.012, 0)], INK_W * 0.85, M["line"], ink, self.headc, order=2),
            "open": disc("MOpen", 0.045, M["mouth"], cel, self.headc),
            "hiss": disc("MHiss", 0.06, M["mouth"], cel, self.headc),
        }
        self.tongue = sphere("Tongue", 0.03, M["tongue"], cel, self.headc, 16, 8)
        self.tongue.scale = (1.0, 1.0, 0.45)
        self.fangs = [cone(f"Fang{s}", 0.012, 0.03, M["fang"], cel, self.headc) for s in (-1, 1)]
        self.place_static()

        # props
        self.bowl = mesh_obj("Bowl", self._bowl_geo, M["bowl"], cel, None)
        self.kibble = [sphere(f"Kib{i}", 0.032, M["kibble"], cel, self.bowl, 12, 6) for i in range(6)]
        for i, k in enumerate(self.kibble):
            k.location = (-0.09 + 0.036 * i, 0.03 * ((i * 7) % 3 - 1), 0.075 + 0.012 * (i % 2))
        self.blob = sphere("Vomit", 0.085, M["vomit"], cel, None, 24, 12)
        # the toy mouse, carried crosswise in her mouth (same look as render_toy)
        self.toy = empty("ToyM", cel, self.headc)
        self.toy.location = (0.30, 0, -0.15)
        self.toy.rotation_euler = (0, 0, math.radians(90))
        self.toy.scale = (0.8, 0.8, 0.8)
        tb = sphere("ToyMB", 0.10, cel_mat("toyc", PAL["toy"]), cel, self.toy)
        tb.scale = (1.35, 0.9, 0.8)
        tn = sphere("ToyMN", 0.022, cel_mat("tnosec", PAL["nose"]), cel, self.toy, 12, 6)
        tn.location = (0.135, -0.01, 0.0)
        for i, y in enumerate((-0.05, 0.05)):
            e = sphere(f"ToyME{i}", 0.04, cel_mat(f"tearc{i}", PAL["innerEar"]), cel, self.toy, 16, 8)
            e.location = (0.06, y - 0.03, 0.075); e.scale = (0.5, 1, 1)
        curve("ToyMT", [(-0.13, 0, -0.01), (-0.20, -0.02, 0.03), (-0.26, -0.01, -0.01), (-0.31, 0, 0.02)],
              INK_W * 0.9, M["line"], ink, self.toy)
        self._toy_parts = [o for o in bpy.data.objects if o.name.startswith("ToyM") and o.name != "ToyM"]

    @staticmethod
    def _bowl_geo(bm):
        # lathe a bowl profile
        prof = [(0.11, 0.0), (0.155, 0.015), (0.175, 0.07), (0.16, 0.075), (0.13, 0.04), (0.0, 0.04)]
        verts = [bm.verts.new((r, 0, z)) for r, z in prof]
        for a, b in zip(verts, verts[1:]):
            bm.edges.new((a, b))
        bmesh.ops.spin(bm, geom=bm.verts[:] + bm.edges[:], cent=(0, 0, 0), axis=(0, 0, 1),
                       angle=math.tau, steps=40, use_duplicate=False)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bot = bm.verts.new((0, 0, 0.0))

    # point on the head surface along a face-local direction, object oriented with +Z out of the face
    def place(self, obj, d, lift=1.0, roll=0.0):
        d = Vector(d).normalized()
        p = Vector((d.x * HEAD_R * HEAD_S.x, d.y * HEAD_R * HEAD_S.y, d.z * HEAD_R * HEAD_S.z)) * lift
        n = Vector((d.x / HEAD_S.x, d.y / HEAD_S.y, d.z / HEAD_S.z)).normalized()
        obj.rotation_mode = "QUATERNION"
        q = n.to_track_quat("Z", "Y")
        if roll:
            q = q @ Quaternion((0, 0, 1), roll)
        obj.rotation_quaternion = q
        obj.location = p
        return obj

    def place_static(self):
        for side, f in self.feat.items():
            f["blush"].location = (0, 0, 0)
            self.place(f["blush"], (1, side * 0.95, -0.38), 1.0)
            self.place(f["circle"], (1, side * 0.52, -0.08), 1.0)
            f["circle"].scale = (1.15, 0.62, 1)
        self.place(self.mouth["smile"], (1, 0, -0.40), 1.06)
        self.place(self.mouth["open"], (1, 0, -0.46), 1.13)
        self.mouth["open"].scale = (0.9, 0.7, 1)
        self.place(self.mouth["hiss"], (1, 0, -0.50), 1.13)
        self.mouth["hiss"].scale = (1.15, 0.95, 1)
        self.place(self.tongue, (1, 0, -0.56), 1.13)
        for s, fg in zip((-1, 1), self.fangs):
            self.place(fg, (1, s * 0.12, -0.38), 1.14)
            fg.rotation_quaternion = fg.rotation_quaternion @ Quaternion((1, 0, 0), math.radians(-150))

    # ---------------------------------------------------------------- per-frame pose
    def pose(self, P):
        g, L = self.girth, self.length
        r = self.root
        r.location = P.get("root", (0, 0, 0))
        r.rotation_euler = (math.radians(P.get("roll", 0)), math.radians(P.get("pitch", 0)),
                            math.radians(P.get("yaw", YAW)))
        sq = P.get("squash", 1.0)
        r.scale = (1 / math.sqrt(sq), 1 / math.sqrt(sq), sq)

        # torso: chest, mid, hip balls (+ belly sag for heavy cats)
        mb = self.body.data
        mb.elements.clear()
        chest, hip = Vector(P["chest"]), Vector(P["hip"])
        cx = (chest + hip) / 2
        chest = cx + (chest - cx) * L
        hip = cx + (hip - cx) * L
        mid = (chest + hip) / 2 + Vector((0, 0, P.get("arch", 0.0)))
        tr = P.get("torso_r", 0.25) * P.get("breath", 1.0)

        def ball(co, rad, stiff=2.0):
            e = mb.elements.new(type="ELLIPSOID")
            e.co = co
            e.radius = rad
            e.size_x, e.size_y, e.size_z = (1.12 if g > 1.1 else 1.0), g ** 0.5, g
            e.stiffness = stiff
            return e

        ball(chest, tr * P.get("chest_k", 1.0))
        ball(mid, tr * 0.95)
        ball(hip, tr * P.get("hip_k", 1.0))
        if g > 1.1:
            belly = mid + Vector((0, 0, -tr * 0.30))
            e = ball(belly, tr * 0.80)
            e.size_x = 1.3
        # legs: chains of balls from top to paw
        lr = self.leg_r * P.get("leg_k", 1.0)
        for name, (top, paw) in P["legs"].items():
            top, paw = Vector(top), Vector(paw)
            n = 5
            for i in range(n):
                t = i / (n - 1)
                co = top.lerp(paw, t)
                rad = lr * (1.15 - 0.15 * t) + (0.012 if i == n - 1 else 0)
                e = mb.elements.new(type="BALL")
                e.co = co
                e.radius = rad * 1.9
                e.stiffness = 2.0
            for k in range(P.get("haunch", {}).get(name, 0)):
                pass
        for co, rad in P.get("extra_balls", []):
            e = mb.elements.new(type="BALL")
            e.co = co
            e.radius = rad
            e.stiffness = 2.0

        # torso pivot (ribs) along hip->chest axis, on the near side
        ax = chest - hip
        self.torso.location = mid + Vector((0, -tr * 0.62 * g ** 0.5, 0))
        self.torso.rotation_euler = (math.radians(90), -math.atan2(ax.z, ax.x), 0)
        self.torso.rotation_euler = (0, -math.atan2(ax.z, ax.x), 0)
        for rb in self.ribs:
            rb.hide_render = not P.get("show_ribs", True)

        # tail
        tp = P["tail"]
        rad = [1.0, 0.95, 0.9, 0.85, 0.8, 0.55]
        tk = P.get("tail_puff", 1.0)
        set_curve(self.tail, tp, [x * tk for x in rad])
        self.tail.data.bevel_depth = 0.046 * (g ** 0.3 if g < 1 else 1.0)

        # head
        self.neck.location = P["neck"]
        hp, hy, hr = P.get("head", (0, 0, 0))
        hy += P.get("face", -30.0)
        self.neck.rotation_euler = (math.radians(hr), math.radians(hp), math.radians(hy))

        # ears: blend of up / back / droop directions
        mode = P.get("ears", "up")
        for side, piv, outer, inner in self.ears:
            d = {"up": (0.18, side * 0.50, 0.85), "back": (-0.55, side * 0.62, 0.55),
                 "droop": (-0.05, side * 0.88, 0.48), "alert": (0.30, side * 0.42, 0.90),
                 "side": (-0.22, side * 0.74, 0.62)}[mode]
            turn = P.get("ear_turn", {}).get(side, 0.0)          # optional swivel about the head's up axis
            if turn:
                a = math.radians(turn)
                d = (d[0] * math.cos(a) - d[1] * math.sin(a), d[0] * math.sin(a) + d[1] * math.cos(a), d[2])
            self.place(piv, d, 0.82)
            # tilt inner cone toward the face so its colour reads
            inner.location = (0.0, 0.0, 0.01)
            outer.scale = inner.scale = (1, 1, 1)
            if mode == "back":
                outer.scale = inner.scale = (1, 1, 0.75)

        # eyes
        em0 = P.get("eyes", "open")
        eye_sides = P.get("eye_sides", {})        # optional per-eye override: {-1 (near) / 1 (far): mode}
        look = P.get("look", (0.0, 0.0))
        for side, f in self.feat.items():
            em = eye_sides.get(side, em0)
            look = P.get("look_sides", {}).get(side, P.get("look", (0.0, 0.0)))   # optional per-eye gaze
            if self.sunken and em in ("open", "sad"):
                em = "sunken"
            for k in ("closed", "happy", "swirl", "lid", "brow_angry", "brow_sad", "circle"):
                f[k].hide_render = True
            show_eye = em in ("open", "sad", "sunken", "angry", "wide", "half", "annoyed")
            for k in ("eye", "hi", "hi2"):
                f[k].hide_render = not show_eye
            ein = P.get("eye_in", 0.0)                      # optional: eyes drawn in toward the nose (cross-eyed)
            ed = Vector((1, side * 0.46 * (1 - 0.45 * ein), 0.06 - 0.06 * ein))
            sz = 1.0
            esc = 1.0
            if em == "wide":
                esc = 1.25
            if em in ("half", "sunken", "annoyed"):
                sz = 0.55
            if em == "angry":
                sz = 0.6
            f["eye"].scale = (0.78 * esc, 1.12 * sz * esc, 0.35)
            self.place(f["eye"], ed, 0.97)
            # highlight sits up-left of pupil centre, shifts with look
            hd = ed + Vector((0.0, side * -0.05 + look[0] * 0.1, 0.10 * sz + look[1] * 0.1))
            self.place(f["hi"], hd, 1.03)
            self.place(f["hi2"], ed + Vector((0, side * 0.08, -0.08 * sz)), 1.03)
            if em == "sad":
                f["hi"].location += Vector((0, 0, -0.03))
            for k in ("closed", "happy", "swirl", "lid", "brow_angry", "brow_sad"):
                self.place(f[k], ed, 1.02)
            if em == "closed":
                f["closed"].hide_render = False
            elif em == "happy":
                f["happy"].hide_render = False
            elif em == "swirl":
                f["swirl"].hide_render = False
            elif em in ("half", "sunken"):
                f["lid"].hide_render = False
                self.place(f["lid"], ed + Vector((0, 0, 0.03)), 1.03)
                if em == "sunken":
                    f["circle"].hide_render = False
            elif em == "annoyed":
                f["lid"].hide_render = False
                self.place(f["lid"], ed + Vector((0, 0, 0.03)), 1.03)
                f["brow_angry"].hide_render = False
                self.place(f["brow_angry"], ed + Vector((0, 0, 0.14)), 1.02,
                           roll=math.radians(14 * side))
            elif em == "angry":
                f["brow_angry"].hide_render = False
                self.place(f["brow_angry"], ed + Vector((0, 0, 0.17)), 1.02,
                           roll=math.radians(25 * side))
            elif em == "sad":
                f["brow_sad"].hide_render = False
                self.place(f["brow_sad"], ed + Vector((0, 0, 0.18)), 1.02,
                           roll=math.radians(-20 * side))
            f["blush"].hide_render = not P.get("blush", True)

        mm = P.get("mouth", "smile")
        for k, o in self.mouth.items():
            o.hide_render = k != mm
        self.tongue.hide_render = not P.get("tongue", False)
        ta = P.get("tongue_at", ((1, 0, -0.56), 1.13))           # optional: where on the face, how far out
        self.place(self.tongue, ta[0], ta[1])
        self.tongue.scale = P.get("tongue_scale", (1.0, 1.0, 0.45))
        for fg in self.fangs:
            fg.hide_render = mm != "hiss"

        # props
        self.bowl.hide_render = not P.get("bowl", False)
        for k in self.kibble:
            k.hide_render = not P.get("bowl", False)
        if P.get("bowl"):
            self.bowl.location = P.get("bowl_at", (0.52, -0.05, 0))
            self.bowl.rotation_euler = (math.radians(14), 0, 0)
            self.bowl.scale = (1.35, 1.35, 1.35)
            n_k = P.get("kibble", 6)
            for i, k in enumerate(self.kibble):
                k.hide_render = i >= n_k
        for o in self._toy_parts:
            o.hide_render = not P.get("toy_mouth", False)
        b = P.get("blob")
        self.blob.hide_render = b is None
        if b is not None:
            self.blob.location = b[0]
            self.blob.scale = b[1]


# ---------------------------------------------------------------- pose library
def lerp(a, b, t):
    return a + (b - a) * t


def v3(a, b, t):
    return tuple(lerp(x, y, t) for x, y in zip(a, b))


def smooth(t):
    return t * t * (3 - 2 * t)


def stand_legs(gait=None, spread=0.0, paw_z=0.065, top_z=0.27, fx=0.14, bx=-0.14, lift=0.07, stride=0.10):
    """Four legs; gait phase in turns (None = planted). Near side is -Y."""
    legs = {}
    for name, x, y, ph in (("FN", fx, -0.085, 0.0), ("FF", fx, 0.085, 0.5),
                           ("BN", bx, -0.085, 0.5), ("BF", bx, 0.085, 0.0)):
        px, pz = x + spread * (1 if x > 0 else -1), paw_z
        if gait is not None:
            a = math.tau * (gait + ph)
            px += stride * math.sin(a)
            pz += max(0.0, lift * math.cos(a))
        legs[name] = ((x, y, top_z), (px, y * 1.15, pz))
    return legs


def tail_pts(base, d0, bend, wave=0.0, length=0.42, ground=False, rise=0.0):
    """6 points from base, heading d0 degrees, curling by `bend` deg along the way.
    Upright tails live in the XZ plane; ground tails lie in XY (curling toward the camera, -Y)."""
    pts = [base]
    x, y, z = base
    ang = math.radians(d0)
    step = length / 5
    for i in range(5):
        ang += math.radians(bend / 5) + math.radians(wave) * math.sin(i * 0.9)
        if ground:
            x += step * math.cos(ang)
            y += step * math.sin(ang)
            z += rise * step
        else:
            x += step * math.cos(ang)
            z += step * math.sin(ang)
        pts.append((x, y, z))
    return pts


def base_stand(**kw):
    P = dict(chest=(0.12, 0, 0.30), hip=(-0.12, 0, 0.29), torso_r=0.235, neck=(0.22, 0, 0.42),
             head=(0, 0, 0), legs=stand_legs(), tail=tail_pts((-0.27, 0.03, 0.34), 150, -95))
    P.update(kw)
    return P


def sit_legs(paw_fx=0.13, back_tuck=0.0):
    return {
        "FN": ((0.10, -0.08, 0.34), (paw_fx, -0.095, 0.06)),
        "FF": ((0.10, 0.08, 0.34), (paw_fx, 0.095, 0.06)),
        "BN": ((-0.10, -0.12, 0.16), (0.02 + back_tuck, -0.13, 0.055)),
        "BF": ((-0.10, 0.12, 0.16), (0.02 + back_tuck, 0.13, 0.055)),
    }


def base_sit(**kw):
    P = dict(chest=(0.05, 0, 0.36), hip=(-0.11, 0, 0.19), torso_r=0.23, hip_k=1.12, neck=(0.07, 0, 0.53),
             head=(0, 0, 0), legs=sit_legs(),
             tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))
    P.update(kw)
    return P


def loaf_legs():
    return {
        "FN": ((0.14, -0.08, 0.12), (0.24, -0.09, 0.05)),
        "FF": ((0.14, 0.08, 0.12), (0.24, 0.09, 0.05)),
        "BN": ((-0.14, -0.10, 0.12), (-0.04, -0.11, 0.05)),
        "BF": ((-0.14, 0.10, 0.12), (-0.04, 0.11, 0.05)),
    }


def base_loaf(**kw):
    P = dict(chest=(0.10, 0, 0.17), hip=(-0.14, 0, 0.17), torso_r=0.225, neck=(0.20, 0, 0.27),
             head=(0, 0, 0), legs=loaf_legs(), leg_k=0.95,
             tail=tail_pts((-0.24, -0.12, 0.05), 330, 40, length=0.60, ground=True))
    P.update(kw)
    return P


def blink(t, at=0.85, width=0.05):
    return abs(t - at) < width


# Each anim: (frames, fn(t, frame) -> pose dict, loop)
def a_run(t, f):
    b = abs(math.sin(math.tau * t)) * 0.03
    return base_stand(root=(0, 0, b), legs=stand_legs(gait=t, stride=0.11, lift=0.09),
                      chest=(0.13, 0, 0.30 + b * 0.5), head=(4 * math.sin(math.tau * t), 0, 0),
                      ears="alert",
                      tail=tail_pts((-0.27, 0.03, 0.34), 165, -40, wave=8 * math.sin(math.tau * t), length=0.42))


def a_climb(t, f):
    ph = t
    legs = stand_legs(gait=ph, stride=0.12, lift=0.10, paw_z=0.05)
    b = abs(math.sin(math.tau * t)) * 0.03
    return base_stand(root=(0.30, 0, 0.42 + b), pitch=-90, yaw=-25, legs=legs, neck=(0.20, 0, 0.36),
                      head=(85, 0, -60), face=0, ears="alert",
                      tail=tail_pts((-0.27, 0.03, 0.30), 150, -60 + 25 * math.sin(math.tau * t), length=0.36))


# climbing, looking up the wall where she's going (the app shows plain "climb" now and then: a glance at you)
CLIMBUP_HEAD = (45, 0, -60)         # (pitch, yaw, roll): the climb's head (85, 0, -60) tipped back to face up the wall


def a_climbup(t, f):
    """The climb exactly (same cycle, same wall line), but looking up the wall: head up, ears forward, eyes up."""
    P = a_climb(t, f)
    P["head"] = CLIMBUP_HEAD
    P["ears"] = "alert"
    P["look"] = (0.0, 0.6)
    return P


def a_sit(t, f):
    br = 1 + 0.025 * math.sin(math.tau * t)
    return base_sit(breath=br, eyes="closed" if blink(t) else "open",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 10 * math.sin(math.tau * t), length=0.58, ground=True))


def a_rest(t, f):
    br = 1 + 0.03 * math.sin(math.tau * t)
    return base_loaf(breath=br, eyes="closed" if blink(t, 0.5, 0.08) else "half",
                     tail=tail_pts((-0.24, -0.12, 0.05), 330, 40 + 10 * math.sin(math.tau * t), length=0.60, ground=True))


def a_nap(t, f):
    br = 1 + 0.045 * math.sin(math.tau * t)
    return base_loaf(breath=br, eyes="closed", neck=(0.22, 0, 0.21), head=(14, 0, 12),
                     ears="back", mouth="smile",
                     tail=tail_pts((-0.24, -0.14, 0.05), 320, 60, length=0.62, ground=True))


def a_groom(t, f):
    lick = math.sin(math.tau * t * 2)
    pawz = 0.42 + 0.05 * lick
    legs = sit_legs()
    legs["FN"] = ((0.10, -0.08, 0.34), (0.24, -0.11, pawz))
    return base_sit(legs=legs, head=(18 + 6 * lick, 12, -8), eyes="closed", mouth="open",
                    tongue=lick > -0.2, ears="up")


def a_eat(t, f):
    chew = math.sin(math.tau * t * 2)
    return base_stand(chest=(0.12, 0, 0.27), legs=stand_legs(top_z=0.25), neck=(0.24, 0, 0.30),
                      head=(36 + 6 * chew, 0, 0), eyes="closed", mouth="open" if chew > 0 else "smile",
                      bowl=True, bowl_at=(0.47, -0.06, 0.0), ears="up",
                      tail=tail_pts((-0.27, 0.03, 0.34), 140, -60 + 10 * chew, length=0.42))


def a_hiss(t, f):
    tr = 0.006 * math.sin(math.tau * t * 3)
    legs = stand_legs(spread=0.03, top_z=0.31, paw_z=0.065)
    return base_stand(root=(tr, 0, 0.0), chest=(0.13, 0, 0.33), hip=(-0.13, 0, 0.33), arch=0.10,
                      legs=legs, neck=(0.22, 0, 0.40), head=(-8, -6, 0), eyes="angry", mouth="hiss",
                      ears="back", tail_puff=1.6,
                      tail=tail_pts((-0.27, 0.03, 0.40), 95, -30, wave=5 * math.sin(math.tau * t * 2),
                                    length=0.42))


def a_sad(t, f):
    br = 1 + 0.015 * math.sin(math.tau * t)
    return base_sit(breath=br, head=(18, 0, 6), eyes="sad", ears="droop", mouth="smile", blush=False,
                    tail=tail_pts((-0.24, 0.0, 0.05), 180, 25, length=0.44, ground=True))


def a_sick_idle(t, f):
    sway = math.sin(math.tau * t)
    return base_loaf(root=(0.01 * sway, 0, 0), head=(10, 0, 6 * sway), eyes="swirl", ears="droop",
                     mouth="open", blush=False,
                     tail=tail_pts((-0.30, -0.02, 0.05), 180, 120, length=0.46, ground=True))


def a_vomit(t, f):
    # 0-.45 heave (squash), .45-.8 blob comes out and falls, .8-1 recover
    heave = math.sin(min(t / 0.45, 1) * math.pi * 3) * (1 if t < 0.45 else 0)
    k = smooth(min(max((t - 0.45) / 0.35, 0), 1))
    rec = smooth(min(max((t - 0.8) / 0.2, 0), 1))
    neck = v3((0.24, 0, 0.36), (0.28, 0, 0.30), 1 - rec if t > 0.4 else min(t / 0.4, 1))
    blob = None
    if 0.45 <= t < 0.98:
        mouth = Vector((0.55, -0.08, 0.30))
        ground = Vector((0.58, -0.08, 0.035))
        pos = mouth.lerp(ground, k * k)
        s = 0.5 + 0.5 * k
        blob = (pos, (s * (1 + 0.6 * k), s, s * (1 - 0.45 * k)))
    return base_stand(squash=1 - 0.05 * heave, chest=(0.12, 0, 0.27), arch=0.05 + 0.03 * heave,
                      legs=stand_legs(top_z=0.25), neck=neck, head=(30, 0, 0), eyes="swirl",
                      mouth="hiss" if 0.4 < t < 0.8 else "open", ears="droop", blush=False, blob=blob,
                      tail=tail_pts((-0.27, 0.03, 0.30), 200, 30, length=0.42))


def a_fall(t, f):
    w = math.sin(math.tau * t) * 0.02
    legs = {
        "FN": ((0.12, -0.085, 0.27), (0.26 + w, -0.12, 0.14)),
        "FF": ((0.12, 0.085, 0.27), (0.24 - w, 0.12, 0.12)),
        "BN": ((-0.12, -0.085, 0.27), (-0.26 - w, -0.12, 0.14)),
        "BF": ((-0.12, 0.085, 0.27), (-0.24 + w, 0.12, 0.12)),
    }
    return base_stand(root=(0, 0, 0.05), legs=legs, eyes="wide", ears="alert", mouth="open",
                      tail=tail_pts((-0.27, 0.03, 0.34), 80, -20, wave=10 * math.sin(math.tau * t)))


def a_happy(t, f):
    s = math.sin(math.tau * t)
    return base_sit(head=(-10, 6, -10 + 4 * s), eyes="happy", mouth="smile", ears="up",
                    tail=tail_pts((-0.25, 0.02, 0.10), 110, -70 + 15 * s, length=0.45))


def a_leap(t, f):
    """Mid-air stretch: front legs reaching, hind legs trailing, tail streaming."""
    w = math.sin(math.tau * t) * 0.015
    legs = {
        "FN": ((0.13, -0.085, 0.28), (0.36 + w, -0.10, 0.20)),
        "FF": ((0.13, 0.085, 0.28), (0.33 + w, 0.10, 0.17)),
        "BN": ((-0.13, -0.085, 0.27), (-0.36 - w, -0.10, 0.17)),
        "BF": ((-0.13, 0.085, 0.27), (-0.33 - w, 0.10, 0.14)),
    }
    return base_stand(root=(0, 0, 0.04), chest=(0.15, 0, 0.30), hip=(-0.15, 0, 0.28), legs=legs,
                      head=(-6, 0, 0), ears="side", eyes="open", mouth="smile",
                      tail=tail_pts((-0.28, 0.03, 0.30), 172, 12 + 10 * math.sin(math.tau * t), length=0.44))


SCRAMBLE_ROOT = (0.30, 0.0, 0.30)
SCRAMBLE_LEDGE = (0.30, 0.62)          # window top corner (x, z) the front paws hook over


def a_scramble(t, f):
    """Hanging from a window corner: front paws hooked over the top, hind legs kicking the side."""
    k = math.sin(math.tau * t)
    k2 = math.sin(math.tau * t + math.pi)
    # cat-local coords; root pitched nose-up, so local +x is world up and local -z is toward the wall
    legs = {
        "FN": ((0.16, -0.085, 0.24), (0.36, -0.10, -0.10)),
        "FF": ((0.16, 0.085, 0.24), (0.36, 0.10, -0.08)),
        "BN": ((-0.12, -0.10, 0.22), (-0.12 + 0.08 * k, -0.11, 0.03 + 0.03 * max(0, k))),
        "BF": ((-0.12, 0.10, 0.22), (-0.12 + 0.08 * k2, 0.11, 0.03 + 0.03 * max(0, k2))),
    }
    return base_stand(root=(SCRAMBLE_ROOT[0], 0, SCRAMBLE_ROOT[2] + 0.012 * k), pitch=-90, yaw=-25,
                      legs=legs, neck=(0.24, 0, 0.34), head=(80, 0, -55), face=0, ears="side",
                      eyes="wide", mouth="open",
                      tail=tail_pts((-0.27, 0.03, 0.30), 160 + 25 * k, -40, length=0.40))


def a_glare(t, f):
    """Settled after a bumpy ride: sits and gives the viewer an unimpressed look."""
    s = math.sin(math.tau * t)
    return base_sit(head=(4, 0, -6), face=-62, eyes="annoyed", mouth="smile", ears="side", blush=False,
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 18 * s, length=0.58, ground=True))


def a_wiggle(t, f):
    """Hunting crouch before a pounce: chest low, rump up and wiggling, tail tip twitching."""
    w = math.sin(math.tau * t * 2)
    legs = {
        "FN": ((0.12, -0.085, 0.19), (0.24, -0.10, 0.06)),
        "FF": ((0.12, 0.085, 0.19), (0.22, 0.10, 0.06)),
        "BN": ((-0.14 + 0.03 * w, -0.09, 0.32 + 0.02 * w), (-0.13, -0.10, 0.06)),
        "BF": ((-0.14 - 0.03 * w, 0.09, 0.32 - 0.02 * w), (-0.13, 0.10, 0.06)),
    }
    return base_stand(chest=(0.13, 0, 0.16), hip=(-0.13 + 0.03 * w, 0.02 * w, 0.37 + 0.02 * abs(w)), legs=legs,
                      neck=(0.23, 0, 0.21), head=(-8, 0, 0), ears="alert", eyes="wide", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.30), 175, -15, wave=14 * math.sin(math.tau * t * 3),
                                    length=0.44))



# ---------------------------------------------------------------- hunting stances
def a_crouch(t, f):
    """Hunting freeze: belly low, eyes locked, only the tail tip twitches."""
    tw = math.sin(math.tau * t * 2)
    legs = {
        "FN": ((0.12, -0.085, 0.16), (0.25, -0.10, 0.06)),
        "FF": ((0.12, 0.085, 0.16), (0.23, 0.10, 0.06)),
        "BN": ((-0.14, -0.09, 0.24), (-0.10, -0.10, 0.06)),
        "BF": ((-0.14, 0.09, 0.24), (-0.10, 0.10, 0.06)),
    }
    return base_stand(chest=(0.13, 0, 0.15), hip=(-0.13, 0, 0.27), legs=legs, neck=(0.23, 0, 0.19),
                      head=(-6, 0, 0), ears="alert", eyes="wide", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.20), 185, 10 + 12 * tw, length=0.44))


def a_stalk(t, f):
    """Low, slow creep toward prey."""
    legs = stand_legs(gait=t, stride=0.07, lift=0.04, top_z=0.20, paw_z=0.062)
    b = abs(math.sin(math.tau * t)) * 0.008
    return base_stand(root=(0, 0, b), chest=(0.13, 0, 0.19), hip=(-0.13, 0, 0.23), legs=legs,
                      neck=(0.23, 0, 0.22), head=(-4, 0, 0), ears="alert", eyes="wide", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.22), 182, 6 + 6 * math.sin(math.tau * t), length=0.44))


# ---------------------------------------------------------------- idle repertoire
def phase(t, a, b):
    """0 before a, ramps to 1 at b (smoothstep)."""
    return smooth(min(max((t - a) / max(b - a, 1e-6), 0), 1))


def a_stretch(t, f):
    """Play-bow stretch with a yawn: front legs reach out, rump goes up, then back to standing."""
    k = phase(t, 0.0, 0.3) * (1 - phase(t, 0.75, 1.0))
    legs = {
        "FN": ((0.12, -0.085, lerp(0.27, 0.13, k)), (lerp(0.15, 0.42, k), -0.10, 0.06)),
        "FF": ((0.12, 0.085, lerp(0.27, 0.13, k)), (lerp(0.15, 0.40, k), 0.10, 0.06)),
        "BN": ((-0.14, -0.09, lerp(0.27, 0.33, k)), (-0.14, -0.10, 0.065)),
        "BF": ((-0.14, 0.09, lerp(0.27, 0.33, k)), (-0.14, 0.10, 0.065)),
    }
    yawn = phase(t, 0.3, 0.45) * (1 - phase(t, 0.65, 0.75))
    return base_stand(chest=(0.13, 0, lerp(0.30, 0.15, k)), hip=(-0.13, 0, lerp(0.29, 0.36, k)), legs=legs,
                      neck=(0.24, 0, lerp(0.42, 0.22, k)), head=(lerp(0, -22, yawn), 0, 0),
                      eyes="closed" if yawn > 0.2 else "open", mouth="hiss" if yawn > 0.3 else "smile",
                      ears="side" if k > 0.5 else "up",
                      tail=tail_pts((-0.27, 0.03, lerp(0.34, 0.40, k)), lerp(150, 100, k), -60, length=0.44))


def a_yawn(t, f):
    """Sitting yawn: head tips back, mouth opens wide, eyes squeeze shut."""
    y = phase(t, 0.15, 0.4) * (1 - phase(t, 0.7, 0.9))
    return base_sit(head=(lerp(0, -24, y), 0, lerp(0, 6, y)), eyes="closed" if y > 0.15 else "open",
                    mouth="hiss" if y > 0.35 else ("open" if y > 0.1 else "smile"), tongue=y > 0.5,
                    ears="side" if y > 0.5 else "up",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_scratch(t, f):
    """Scratching behind the ear with the near hind foot (fast kicks), head tilted into it."""
    kick = math.sin(math.tau * t * 4)
    legs = sit_legs()
    legs["BN"] = ((-0.06, -0.20, 0.18), (0.14 + 0.02 * kick, -0.38, 0.50 + 0.035 * kick))
    return base_sit(legs=legs, head=(8, 0, 22), eyes="closed", ears="side", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_roll(t, f):
    """Rolled onto the back, paws up and batting lazily."""
    w = math.sin(math.tau * t)
    w2 = math.sin(math.tau * t + 1.7)
    legs = {
        "FN": ((0.12, -0.085, 0.27), (0.22 + 0.03 * w, -0.10, -0.06 + 0.03 * w)),
        "FF": ((0.12, 0.085, 0.27), (0.20 + 0.03 * w2, 0.10, -0.08 + 0.03 * w2)),
        "BN": ((-0.13, -0.09, 0.27), (-0.22, -0.11, -0.06 + 0.03 * w2)),
        "BF": ((-0.13, 0.09, 0.27), (-0.20, 0.11, -0.07 + 0.03 * w)),
    }
    return base_stand(root=(0, 0, 0.52), roll=180, legs=legs, neck=(0.22, 0, 0.36),
                      head=(20, 0, 180 + 8 * w), face=30, eyes="happy", ears="side", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.30), 200, 20 * w, length=0.42))


def a_knead(t, f):
    """Making biscuits: front paws press alternately, eyes blissfully shut, gentle sway."""
    a = math.sin(math.tau * t * 2)
    legs = sit_legs(paw_fx=0.20)
    legs["FN"] = ((0.10, -0.08, 0.32), (0.21, -0.095, 0.06 + 0.06 * max(0, a)))
    legs["FF"] = ((0.10, 0.08, 0.32), (0.19, 0.095, 0.06 + 0.06 * max(0, -a)))
    return base_sit(legs=legs, chest=(0.07, 0, 0.33), head=(10 + 3 * a, 0, 3 * a), eyes="happy",
                    ears="side", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 6 * a, length=0.58, ground=True))


def a_lookaround(t, f):
    """Sitting, glancing left and right with pauses; one ear swivels."""
    keys = [(0.0, 0), (0.15, 0), (0.25, 30), (0.45, 30), (0.55, -35), (0.8, -35), (0.9, 0), (1.0, 0)]
    yaw = 0.0
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t0 <= t <= t1:
            yaw = lerp(v0, v1, smooth((t - t0) / (t1 - t0)))
    return base_sit(head=(0, yaw, 0), eyes="closed" if blink(t, 0.5, 0.025) else "open",
                    ears="alert" if abs(yaw) > 15 else "up",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 10 * math.sin(math.tau * t), length=0.58,
                                  ground=True))


def a_sneeze(t, f):
    """Build-up (head back, squint) then a sharp forward sneeze and a little head shake."""
    up = phase(t, 0.05, 0.45)
    snap = phase(t, 0.45, 0.52) * (1 - phase(t, 0.6, 0.85))
    shake = math.sin(math.tau * t * 6) * phase(t, 0.6, 0.65) * (1 - phase(t, 0.8, 0.9))
    pitch = lerp(0, -18, up) * (1 - phase(t, 0.45, 0.5)) + 24 * snap
    return base_sit(head=(pitch, 0, 10 * shake), eyes="closed" if 0.2 < t < 0.85 else "open",
                    mouth="open" if 0.25 < t < 0.55 else "smile", ears="side" if snap > 0.3 else "up",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_slowblink(t, f):
    """The cat 'I love you': faces the viewer and blinks very slowly."""
    k = phase(t, 0.2, 0.45) * (1 - phase(t, 0.65, 0.9))
    eyes = "open" if k < 0.25 else ("half" if k < 0.75 else "closed")
    return base_sit(head=(4, 0, -4), face=-64, eyes=eyes, ears="up", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_sploot(t, f):
    """Flat on the belly, hind legs stretched straight back, chin down."""
    br = 1 + 0.03 * math.sin(math.tau * t)
    legs = {
        "FN": ((0.14, -0.08, 0.11), (0.28, -0.09, 0.045)),
        "FF": ((0.14, 0.08, 0.11), (0.27, 0.09, 0.045)),
        "BN": ((-0.12, -0.09, 0.10), (-0.40, -0.10, 0.045)),
        "BF": ((-0.12, 0.09, 0.10), (-0.39, 0.10, 0.045)),
    }
    return base_loaf(breath=br, legs=legs, chest=(0.10, 0, 0.14), hip=(-0.12, 0, 0.13), neck=(0.22, 0, 0.18),
                     head=(10, 0, 0), eyes="half", ears="side",
                     tail=tail_pts((-0.28, 0.0, 0.06), 180, 8 * math.sin(math.tau * t), length=0.46, ground=True))


def a_chatter(t, f):
    """Watching something up high (a bird?): eyes wide, jaw chattering, tail lashing."""
    c = int(t * 24 * 2) % 2
    return base_sit(head=(-24, 0, 0), eyes="wide", ears="alert", mouth="open" if c else "smile",
                    look=(0, 0.4),
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 22 * math.sin(math.tau * t * 3), length=0.58,
                                  ground=True))



# ---------------------------------------------------------------- interactions
def a_mope(t, f):
    """Sick shuffle: slow steps, head hung low, tail dragging."""
    legs = stand_legs(gait=t, stride=0.06, lift=0.03, top_z=0.25)
    b = abs(math.sin(math.tau * t)) * 0.01
    return base_stand(root=(0, 0, b), chest=(0.12, 0, 0.27), legs=legs, neck=(0.24, 0, 0.32),
                      head=(28, 0, 6 * math.sin(math.tau * t)), ears="droop", eyes="swirl", mouth="open",
                      blush=False, tail=tail_pts((-0.27, 0.03, 0.26), 195, 10, length=0.44))


def a_dangle(t, f):
    """Held up by the scruff: limp legs, swaying a little, resigned look at the viewer."""
    sw = math.sin(math.tau * t)
    legs = {
        "FN": ((0.14, -0.085, 0.26), (-0.06, -0.10, 0.27 + 0.02 * sw)),
        "FF": ((0.14, 0.085, 0.26), (-0.05, 0.10, 0.25 + 0.02 * sw)),
        "BN": ((-0.13, -0.09, 0.26), (-0.36, -0.10, 0.27 - 0.02 * sw)),
        "BF": ((-0.13, 0.09, 0.26), (-0.35, 0.10, 0.25 - 0.02 * sw)),
    }
    return base_stand(root=(0.15, 0, 0.62), pitch=-90, yaw=-25, roll=5 * sw, legs=legs,
                      neck=(0.22, 0, 0.36), head=(85, 0, -60), face=0, ears="side", eyes="annoyed",
                      mouth="smile", tail=tail_pts((-0.27, 0.03, 0.30), 182, 15 * sw, length=0.42))


def a_shake(t, f):
    """Indignant full-body shake after a rough ride, fading out."""
    fade = 1 - phase(t, 0.55, 0.95)
    w = math.sin(math.tau * t * 6) * fade
    return base_sit(roll=6 * w, head=(0, 22 * w, 25 * w), eyes="closed", ears="side" if w > 0 else "up",
                    mouth="smile", tail=tail_pts((-0.24, 0.0, 0.10), 120, -60 + 40 * w, length=0.45))


def a_headbump(t, f):
    """Cheek rub / head bump: pushes the head up and forward into a hand, eyes shut, twice."""
    k = max(0.0, math.sin(math.tau * t * 2))
    return base_sit(head=(-14 * k, 10, -16 * k), neck=(0.07 + 0.04 * k, 0, 0.53 + 0.02 * k), eyes="happy",
                    ears="side", mouth="smile",
                    tail=tail_pts((-0.25, 0.02, 0.10), 100, -60 + 12 * k, length=0.45))


def a_greet(t, f):
    """Happy greeting / proud: standing tall, tail straight up with a hooked tip, little bounce."""
    b = abs(math.sin(math.tau * t)) * 0.015
    return base_stand(root=(0, 0, b), head=(-10, 0, 4 * math.sin(math.tau * t)), eyes="happy", ears="up",
                      mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.34), 92, -10, wave=4 * math.sin(math.tau * t), length=0.46)
                      [:4] + [(-0.25, 0.03, 0.80), (-0.19, 0.03, 0.84)])


def a_bat(t, f):
    """Paw swipe: near front paw lifts and bats forward fast, then returns."""
    k = phase(t, 0.1, 0.35) * (1 - phase(t, 0.45, 0.8))
    legs = stand_legs()
    legs["FN"] = ((0.14, -0.085, 0.27), (lerp(0.15, 0.40, k), -0.12, lerp(0.065, 0.20, math.sin(math.pi * k))))
    return base_stand(legs=legs, head=(lerp(0, 12, k), 0, 0), eyes="wide" if k > 0.2 else "open",
                      ears="alert", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.34), 150, -95 + 20 * k, length=0.42))



# ---------------------------------------------------------------- call-and-response extras
def a_beg(t, f):
    """Sitting up on her hind legs for a treat, paws together, little bob."""
    b = 0.012 * math.sin(math.tau * t * 2)
    legs = {
        "FN": ((0.06, -0.08, 0.50 + b), (0.15, -0.04, 0.47 + b)),
        "FF": ((0.06, 0.08, 0.50 + b), (0.15, 0.04, 0.47 + b)),
        "BN": ((-0.08, -0.12, 0.14), (0.04, -0.13, 0.055)),
        "BF": ((-0.08, 0.12, 0.14), (0.04, 0.13, 0.055)),
    }
    return base_sit(chest=(0.02, 0, 0.50 + b), hip=(-0.08, 0, 0.20), legs=legs, neck=(0.04, 0, 0.70 + b),
                    head=(-12, 0, 6), eyes="wide", ears="up", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 10 * math.sin(math.tau * t), length=0.58, ground=True))


def a_bunnykick(t, f):
    """Belly trap: on her back, front paws clutch, hind legs bunny-kick fast."""
    k = math.sin(math.tau * t * 4)
    k2 = math.sin(math.tau * t * 4 + math.pi)
    legs = {
        "FN": ((0.12, -0.085, 0.27), (0.20, -0.04, -0.12)),
        "FF": ((0.12, 0.085, 0.27), (0.20, 0.04, -0.12)),
        "BN": ((-0.13, -0.09, 0.27), (-0.08 + 0.10 * k, -0.10, -0.10 - 0.04 * k)),
        "BF": ((-0.13, 0.09, 0.27), (-0.08 + 0.10 * k2, 0.10, -0.10 - 0.04 * k2)),
    }
    return base_stand(root=(0, 0, 0.52), roll=180, legs=legs, neck=(0.22, 0, 0.36),
                      head=(20, 0, 180 + 6 * k), face=30, eyes="wide", ears="side", mouth="open",
                      tail=tail_pts((-0.27, 0.03, 0.30), 200, 30 * k, length=0.42))


def a_cling(t, f):
    """Earthquake: flattened on the window top, claws dug in, tail puffed, eyes huge."""
    tr = 0.008 * math.sin(math.tau * t * 4)
    legs = {
        "FN": ((0.12, -0.09, 0.14), (0.30 + tr, -0.13, 0.05)),
        "FF": ((0.12, 0.09, 0.14), (0.28 + tr, 0.13, 0.05)),
        "BN": ((-0.12, -0.09, 0.14), (-0.30 + tr, -0.13, 0.05)),
        "BF": ((-0.12, 0.09, 0.14), (-0.28 + tr, 0.13, 0.05)),
    }
    return base_stand(root=(tr, 0, 0), chest=(0.12, 0, 0.15), hip=(-0.12, 0, 0.15), legs=legs, neck=(0.22, 0, 0.20),
                      head=(-4, 0, 0), eyes="wide", ears="back", mouth="open", tail_puff=1.7,
                      tail=tail_pts((-0.26, 0.03, 0.20), 110, -20, wave=6 * math.sin(math.tau * t * 4), length=0.42))


def a_stare(t, f):
    """Break buddy: sits facing you and just... looks. Tail tip flicks."""
    return base_sit(head=(2, 0, -6 + 3 * math.sin(math.tau * t)), face=-64, eyes="open", ears="up", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 14 * math.sin(math.tau * t), length=0.58,
                                  ground=True))


def a_spin(t, f):
    """Riding the vacuum when it turns round: a full 360 on the spot, sitting, ears out for balance."""
    k = smooth(t)
    return base_sit(yaw=YAW + 360 * k, eyes="open", ears="alert" if 0.2 < t < 0.8 else "up", mouth="open",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 30 * math.sin(math.tau * t), length=0.58,
                                  ground=True))


# ---------------------------------------------------------------- rev 7: character extras
def a_zoom(t, f):
    """Zoomies: frantic flat-out run, body low and long, tail puffed and held high, ears back, eyes huge."""
    b = abs(math.sin(math.tau * t)) * 0.035
    return base_stand(root=(0, 0, b), legs=stand_legs(gait=t, stride=0.15, lift=0.11, top_z=0.25),
                      chest=(0.15, 0, 0.27 + b * 0.5), hip=(-0.14, 0, 0.29), head=(6 * math.sin(math.tau * t), 0, 0),
                      neck=(0.24, 0, 0.37), ears="side", eyes="wide", mouth="smile", tail_puff=1.5,
                      tail=tail_pts((-0.27, 0.03, 0.34), 115, -110, wave=12 * math.sin(math.tau * t), length=0.46))


def a_pushpaw(t, f):
    """Knocking it off: crouched at the edge, one front paw slides forward along the top, pushing,
    while she stares at you, deadpan. 0-.7 reach, .7-1 draw back (loops)."""
    k = phase(t, 0.05, 0.7) * (1 - phase(t, 0.72, 1.0))
    legs = stand_legs(top_z=0.25)
    legs["FN"] = ((0.14, -0.085, 0.25), (lerp(0.15, 0.31, k), -0.12, 0.065 + 0.02 * math.sin(math.pi * k)))
    return base_stand(chest=(0.12, 0, 0.27), legs=legs, neck=(0.22, 0, 0.38), head=(4, 0, 0), face=-64,
                      eyes="half", ears="up", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.32), 160, -80 + 15 * math.sin(math.tau * t), length=0.42))


def a_dream(t, f):
    """Napping and dreaming: paw twitches, an ear flick, the tail tip flicks."""
    br = 1 + 0.045 * math.sin(math.tau * t)
    tw = max(0.0, math.sin(math.pi * phase(t, 0.18, 0.24) * 2)) + max(0.0, math.sin(math.pi * phase(t, 0.62, 0.66) * 2))
    legs = loaf_legs()
    legs["FN"] = ((0.14, -0.08, 0.12), (0.24 + 0.04 * tw, -0.09, 0.05 + 0.025 * tw))
    flick = 0.40 < t < 0.46
    tip = 60 + 45 * max(0.0, math.sin(math.pi * phase(t, 0.78, 0.9) * 2))
    return base_loaf(breath=br, legs=legs, eyes="closed", neck=(0.22, 0, 0.21), head=(14, 0, 12),
                     ears="side" if flick else "back", mouth="smile",
                     tail=tail_pts((-0.24, -0.14, 0.05), 320, tip, length=0.62, ground=True))


def a_sunbathe(t, f):
    """In the sunbeam: on her back, belly up, front paws curled on her chest, hind legs flopped open."""
    br = 1 + 0.04 * math.sin(math.tau * t)
    legs = {
        "FN": ((0.12, -0.085, 0.27), (0.20, -0.06, 0.08)),
        "FF": ((0.12, 0.085, 0.27), (0.21, 0.06, 0.07)),
        "BN": ((-0.13, -0.09, 0.27), (-0.24, -0.20, 0.02)),
        "BF": ((-0.13, 0.09, 0.27), (-0.22, 0.20, 0.03)),
    }
    return base_stand(root=(0, 0, 0.52), roll=180, legs=legs, breath=br, neck=(0.22, 0, 0.36),
                      head=(20, 0, 180), face=30, eyes="closed", ears="side", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.30), 200, 10 * math.sin(math.tau * t), length=0.42))


def a_swat(t, f):
    """Feather wand: up on her hind legs, batting overhead, near and far paw in turn."""
    def paw(ph):
        k = math.sin(math.pi * min(max((t - ph) / 0.5, 0), 1))
        return k
    kn, kf = paw(0.0), paw(0.5)
    b = 0.01 * math.sin(math.tau * t * 2)
    legs = {
        "FN": ((0.10, -0.09, 0.58 + b), (lerp(0.27, 0.33, kn), -0.13, lerp(0.95, 1.17, kn))),
        "FF": ((0.10, 0.09, 0.58 + b), (lerp(0.27, 0.31, kf), 0.13, lerp(0.93, 1.14, kf))),
        "BN": ((-0.07, -0.12, 0.16), (0.04, -0.13, 0.055)),
        "BF": ((-0.07, 0.12, 0.16), (0.04, 0.13, 0.055)),
    }
    return base_sit(chest=(0.04, 0, 0.48 + b), hip=(-0.08, 0, 0.22), torso_r=0.25, legs=legs,
                    neck=(0.02, 0, 0.66 + b), head=(-30, 0, 4), eyes="wide", ears="alert", mouth="open",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 50 + 25 * math.sin(math.tau * t), length=0.58,
                                  ground=True))


def a_carry(t, f):
    """Fetch: trotting back proudly with the toy mouse crosswise in her mouth."""
    p = a_run(t, f)
    p.update(toy_mouth=True, mouth="open", ears="up", eyes="happy",
             head=(8 + 3 * math.sin(math.tau * t), 0, 0))
    return p


def a_scratchpost(t, f):
    """Scratching post: up on her hind legs, stretched tall, front paws on a post in front of her,
    raking down in turn (near paw 0-.5, far paw .5-1). Ears back a touch, eyes half closed, tail up.
    The post's centre line is SCRATCH_POST_X in front of her anchor (world x, after the 3/4 yaw)."""
    def rake(ph):
        u = (t - ph) % 1.0
        return smooth(u / 0.5) if u < 0.5 else 1 - smooth((u - 0.5) / 0.5)   # 0 = high, 1 = pulled down
    kn, kf = rake(0.0), rake(0.5)
    b = 0.008 * math.sin(math.tau * t * 2)
    legs = {
        "FN": ((0.13, -0.07, 0.62 + b), (SCRATCH_PAW_X[0], -0.06, lerp(0.95, 0.55, kn))),
        "FF": ((0.13, 0.07, 0.62 + b), (SCRATCH_PAW_X[1], 0.06, lerp(0.95, 0.55, kf))),
        "BN": ((-0.05, -0.12, 0.20), (0.02, -0.13, 0.055)),
        "BF": ((-0.05, 0.12, 0.20), (0.02, 0.13, 0.055)),
    }
    return base_sit(chest=(0.09, 0, 0.52 + b), hip=(-0.06, 0, 0.24), torso_r=0.24, legs=legs,
                    neck=(0.10, 0, 0.72 + b), head=(-18, 0, 4), eyes="half", ears="back", mouth="smile",
                    tail=tail_pts((-0.22, 0.03, 0.30), 100, -40, wave=8 * math.sin(math.tau * t), length=0.5))


SCRATCH_POST_X = 0.36                 # world units in front of her anchor (29 pt on screen)
SCRATCH_PAW_X = (0.38, 0.30)          # local x of the near / far paw so both land on the post's near face


# ---------------------------------------------------------------- rev 10: mannerisms
def a_tailup(t, f):
    """The greeting: standing, tail straight up with the tip fluttering like a waved hand, eyes bright."""
    w = math.sin(math.tau * t * 3)
    b = 0.006 * math.sin(math.tau * t * 2)
    tail = [(-0.27, 0.03, 0.34), (-0.29, 0.03, 0.47), (-0.30, 0.03, 0.60), (-0.30 + 0.015 * w, 0.03, 0.71),
            (-0.30 + 0.055 * w, 0.03, 0.80), (-0.30 + 0.11 * w, 0.03, 0.87)]
    return base_stand(root=(0, 0, b), head=(-6, 0, 3 * math.sin(math.tau * t)),
                      eyes="closed" if blink(t, 0.5, 0.03) else "open", ears="up", mouth="smile", tail=tail)


def a_bury(t, f):
    """A dish she disapproves of: tail at half mast, near front paw scratching at the floor beside her
    (two rakes per loop) as if covering something up; face unimpressed."""
    u = (t * 2) % 1.0
    if u < 0.6:
        k = smooth(u / 0.6)
        px, pz = lerp(0.37, 0.13, k), 0.065
    else:
        k = smooth((u - 0.6) / 0.4)
        px, pz = lerp(0.13, 0.37, k), 0.065 + 0.08 * math.sin(math.pi * k)
    legs = stand_legs(top_z=0.25)
    legs["FN"] = ((0.14, -0.085, 0.25), (px, -0.15, pz))
    return base_stand(chest=(0.12, 0, 0.27), legs=legs, neck=(0.23, 0, 0.35), head=(20, 0, 0), face=-42,
                      eyes="annoyed", ears="side", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.32), 178, -14, wave=4 * math.sin(math.tau * t), length=0.42))


def a_lookaway(t, f):
    """Pointedly not looking: nose in the air, gazing up and away; then licks a shoulder; then a yawn
    with her eyes almost shut. Deadpan. (0-.3 away, .38-.58 lick, .68-.9 yawn; loops on 'away'.)"""
    L = phase(t, 0.30, 0.38) * (1 - phase(t, 0.58, 0.66))
    Y = phase(t, 0.68, 0.76) * (1 - phase(t, 0.84, 0.92))
    lick = math.sin(math.tau * (t - 0.38) / 0.10) if 0.38 <= t <= 0.58 else 0.0
    head = v3((-20 - 6 * Y, 40 - 20 * Y, 0), (34 + 5 * lick, -34, 10), L)     # the yawn turns a little our way
    eyes = "closed" if (L > 0.5 or Y > 0.15) else "half"
    mouth = "hiss" if Y > 0.35 else ("open" if (L > 0.6 or Y > 0.1) else "smile")
    return base_sit(head=head, eyes=eyes, mouth=mouth, tongue=(L > 0.6 and lick > -0.2) or Y > 0.5,
                    ears="side" if Y > 0.5 else "up",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 8 * math.sin(math.tau * t), length=0.58,
                                  ground=True))


def a_pawlift(t, f):
    """Asking politely: sitting, near front paw lifted and curled, looking at you; one small silent mew."""
    b = 0.012 * math.sin(math.tau * t)
    mew = 0.36 < t < 0.62
    legs = sit_legs()
    legs["FN"] = ((0.11, -0.09, 0.35), (0.29, -0.13, 0.31 + b))
    return base_sit(legs=legs, extra_balls=[((0.315, -0.13, 0.245 + b), 0.12)],         # the curled-under paw
                    head=(mew and -4 or 2, 0, -8), face=-64, eyes="open", ears="up",
                    mouth="open" if mew else "smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 10 * math.sin(math.tau * t), length=0.58,
                                  ground=True))


def a_lookback(t, f):
    """Follow me: standing side-on, turned to walk away, head back over her shoulder at you, tail up."""
    nod = math.sin(math.tau * t)
    w = math.sin(math.tau * t * 2)
    legs = stand_legs()
    legs["FN"] = ((0.14, -0.085, 0.27), (0.23, -0.10, 0.065 + 0.05 + 0.01 * nod))     # a paw lifted mid-step
    tail = [(-0.27, 0.03, 0.34), (-0.29, 0.03, 0.47), (-0.30, 0.03, 0.60), (-0.30 + 0.01 * w, 0.03, 0.71),
            (-0.30 + 0.035 * w, 0.03, 0.80), (-0.30 + 0.07 * w, 0.03, 0.87)]
    return base_stand(yaw=LOOKBACK_YAW, legs=legs, head=(4 + 3 * nod, 0, -6), face=-118,
                      eyes="closed" if blink(t, 0.7, 0.03) else "open", ears="up", mouth="smile", tail=tail)


LOOKBACK_YAW = 38.0                   # body angled away from the camera; the head turns back toward it

SPRAWL_ROLL = -58.0                   # lying on her side, belly toward the camera


def _on_side(wy, wz):
    """Root-local (y, z) of a world (y, z) when the root is rolled by SPRAWL_ROLL about the ground line."""
    a = math.radians(SPRAWL_ROLL)
    return (wy * math.cos(a) + wz * math.sin(a), -wy * math.sin(a) + wz * math.cos(a))


def a_sprawl(t, f):
    """Too hot: asleep stretched out long on her side, legs out in front and behind, slow breathing."""
    br = 1 + 0.04 * math.sin(math.tau * t)
    tw = 0.012 * math.sin(math.tau * t)

    def L(x, wy, wz):
        return (x,) + _on_side(wy, wz)
    legs = {     # near legs lie a little higher (limp, on top); far legs flat on the floor
        "FN": (L(0.17, -0.10, 0.18), L(0.66, -0.22, 0.13 + tw)),
        "FF": (L(0.17, -0.06, 0.09), L(0.62, -0.16, 0.055)),
        "BN": (L(-0.15, -0.10, 0.20), L(-0.44, -0.20, 0.16)),
        "BF": (L(-0.15, -0.06, 0.10), L(-0.42, -0.16, 0.055)),
    }
    tail = [L(-0.30, -0.02, 0.10), L(-0.40, -0.03, 0.06), L(-0.50, -0.04, 0.05), L(-0.59, -0.05, 0.05),
            L(-0.67, -0.07, 0.05), L(-0.73, -0.10, 0.05)]
    return base_stand(roll=SPRAWL_ROLL, chest=L(0.16, 0.0, 0.20), hip=L(-0.16, 0.0, 0.20), torso_r=0.225,
                      breath=br, legs=legs, leg_k=0.95, neck=L(0.30, -0.03, 0.20), head=(8, 0, 0), face=-58,
                      eyes="closed", ears="side", mouth="smile", tail=tail)


def a_sitback(t, f):
    """The sulk: sitting with her back to you, ears turned back a little, the tail giving a slow lash
    now and then (two per loop, one each way)."""
    br = 1 + 0.02 * math.sin(math.tau * t)
    lash = math.sin(math.pi * phase(t, 0.24, 0.46)) - math.sin(math.pi * phase(t, 0.68, 0.90))
    return base_sit(yaw=YAW + 180, breath=br, head=(4, 0, 0), face=6, eyes="half", ears="side", mouth="smile",
                    tail=tail_pts((-0.20, 0.0, 0.05), 208 + 26 * lash, 18 * lash, length=0.52, ground=True,
                                  rise=0.55 * abs(lash)))


def a_climbdown(t, f):
    """Backing down a wall tail-first, looking back over her shoulder. Same root as "climb" (the packer
    measures the wall line the same way)."""
    legs = stand_legs(gait=1.0 - t, stride=0.10, lift=0.08, paw_z=0.05)
    b = abs(math.sin(math.tau * t)) * 0.02
    return base_stand(root=(0.30, 0, 0.42 + b), pitch=-90, yaw=-25, legs=legs, neck=(0.20, 0, 0.36),
                      head=CLIMBDOWN_HEAD, face=0, ears="side", eyes="open", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.30), 165, -85 + 20 * math.sin(math.tau * t), length=0.38))


CLIMBDOWN_HEAD = (116, 0, -105)       # (pitch, yaw, roll): nose down past her shoulder and toward the viewer


def a_wrapsit(t, f):
    """Neat and upright, tail wrapped round her front feet, staring blankly ahead; her eyes drift slowly
    left and right (also her "watching television" look)."""
    br = 1 + 0.02 * math.sin(math.tau * t)
    d = math.sin(math.tau * t)
    return base_sit(breath=br, neck=(0.07, 0, 0.545), head=(0, 4 * d, 0), look=(0.9 * d, 0.0),
                    eyes="closed" if blink(t, 0.92, 0.025) else "open", ears="up", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 335, 118, length=0.70, ground=True))


def a_flehmen(t, f):
    """Sniffs something on the ground, then lifts her head with her mouth half open in a grimace,
    holds it, and relaxes. (0-.4 sniff, .4-.9 grimace.)"""
    sniff = phase(t, 0.0, 0.10) * (1 - phase(t, 0.30, 0.42))
    grim = phase(t, 0.38, 0.50) * (1 - phase(t, 0.82, 0.96))
    tw = math.sin(math.tau * t * 10) * sniff
    neck = v3((0.22, 0, 0.42), (0.25, 0, 0.31), sniff)
    return base_stand(chest=(0.12, 0, lerp(0.30, 0.28, sniff)), neck=neck,
                      head=(32 * sniff + 3 * tw - 20 * grim, 0, 5 * grim),
                      eyes="half" if grim > 0.3 else "open", mouth="open" if grim > 0.35 else "smile",
                      ears="side" if grim > 0.3 else "up",
                      tail=tail_pts((-0.27, 0.03, 0.34), 150, -95 + 15 * grim, length=0.42))


def a_oneeye(t, f):
    """Woken for nothing: the nap pose, one eye opens, has a look, and closes again."""
    br = 1 + 0.045 * math.sin(math.tau * t)
    k = phase(t, 0.20, 0.32) * (1 - phase(t, 0.64, 0.76))
    eye = "closed" if k < 0.25 else ("half" if k < 0.8 else "open")
    look = (0.8 * math.sin(math.pi * phase(t, 0.36, 0.62)), 0.0)
    return base_loaf(breath=br, eyes="closed", eye_sides={ONEEYE_SIDE: eye}, look=look, neck=(0.22, 0, 0.21),
                     head=(14, 0, 12), ears="side" if k > 0.4 else "back", mouth="smile",
                     tail=tail_pts((-0.24, -0.14, 0.05), 320, 60, length=0.62, ground=True))


ONEEYE_SIDE = -1                      # the near eye


def a_dragtail(t, f):
    """Deflated: a slow dejected walk, head low, tail dragging along the ground."""
    legs = stand_legs(gait=t, stride=0.06, lift=0.035, top_z=0.25)
    b = abs(math.sin(math.tau * t)) * 0.008
    sw = math.sin(math.tau * t)
    tail = [(-0.27, 0.03, 0.27), (-0.33, 0.03, 0.17), (-0.40, 0.03, 0.085), (-0.49, 0.03, 0.05 + 0.006 * sw),
            (-0.58, 0.03, 0.05 - 0.006 * sw), (-0.66, 0.03, 0.05)]
    return base_stand(root=(0, 0, b), chest=(0.12, 0, 0.27), legs=legs, neck=(0.24, 0, 0.31),
                      head=(30, 0, 4 * sw), ears="droop", eyes="sad", mouth="smile", tail=tail)


def a_scrollwatch(t, f):
    """Watching you scroll: sitting on the window's top edge, head tipped down at the page below, bobbing
    down-up-down as it moves; eyes wide, ears forward, the tail tip twitching."""
    s = math.sin(math.tau * t)
    bob = 0.5 + 0.5 * math.sin(math.tau * t * 2)                      # two dips per loop
    return base_sit(neck=(0.09, 0, 0.52 - 0.012 * bob), head=(18 + 12 * bob, 0, -10 + 4 * s), face=-46,
                    eyes="closed" if blink(t, 0.62, 0.03) else "wide", ears="alert", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 18 * math.sin(math.tau * t * 3), length=0.58,
                                  ground=True))


def a_highfive(t, f):
    """A trick: from a sit, the near front paw comes up and out toward you, held there (the high five),
    then down again. Looking at you, pleased."""
    up = min(max(t / 0.25, 0), 1)
    down = min(max((t - 0.75) / 0.25, 0), 1)
    k = up * (1 - down)
    k = k * k * (3 - 2 * k)                                            # smoothstep
    legs = sit_legs()
    shoulder = (0.10, -0.09, 0.36)
    rest = (0.13, -0.095, 0.06)
    raised = (0.58, -0.12, 0.68 + 0.01 * math.sin(math.tau * t * 3) * (1 if 0.3 < t < 0.7 else 0))
    legs["FN"] = (shoulder, tuple(lerp(a, b, k) for a, b in zip(rest, raised)))
    return base_sit(legs=legs, chest=(0.05 - 0.01 * k, 0, 0.36 + 0.02 * k), head=(-2 * k, 0, -8 + 4 * k),
                    face=-64, eyes="happy" if 0.35 < t < 0.7 else "open", ears="up", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 20 * k, length=0.58, ground=True))


# ---------------------------------------------------------------- rev 15: thirteen behavioural animations
def a_tailchase(t, f):
    """Chasing her own tail: a full turn on the spot each loop, body bent into a C, head round toward the
    tail, the tail whipping just out of reach; a lunge that nearly gets it halfway round."""
    lunge = math.sin(math.pi * phase(t, 0.42, 0.62))
    b = abs(math.sin(math.tau * t * 4)) * 0.02
    legs = stand_legs(gait=t * 4, stride=0.05, lift=0.06)
    w = math.sin(math.tau * t * 2)
    tail = [(-0.26, -0.03, 0.30), (-0.34, -0.12, 0.26), (-0.36, -0.24, 0.22 + 0.03 * w),
            (-0.30, -0.33, 0.20), (-0.20, -0.38 + 0.03 * lunge, 0.22), (-0.10, -0.40 + 0.06 * lunge, 0.25)]
    return base_stand(yaw=YAW - 360 * t, root=(0, 0, b), legs=legs, chest=(0.10, -0.05, 0.30), hip=(-0.11, -0.04, 0.29),
                      neck=(0.18, -0.08, 0.40), head=(14 + 14 * lunge, 0, 10), face=-30 - 95 - 20 * lunge,
                      eyes="wide", ears="alert", mouth="open" if lunge > 0.4 else "smile", tail=tail)


def a_tailcaught(t, f):
    """Caught it: sitting, the tail curled round in front, its tip held in both front paws at her mouth;
    she freezes, eyes wide, ears out sideways (a little embarrassed)."""
    tr = 0.004 * math.sin(math.tau * t * 6) * phase(t, 0.25, 0.35)
    legs = sit_legs()
    legs["FN"] = ((0.10, -0.08, 0.36), (0.22, -0.15, 0.36 + tr))
    legs["FF"] = ((0.10, 0.08, 0.36), (0.22, -0.02, 0.36 + tr))
    tail = [(-0.20, -0.12, 0.06), (-0.12, -0.26, 0.05), (0.02, -0.31, 0.08), (0.15, -0.27, 0.17),
            (0.22, -0.19, 0.29), (0.25, -0.12, 0.40 + tr)]
    chew = 0.0 if t > 0.25 else math.sin(math.tau * t * 8)
    return base_sit(legs=legs, head=(16, 0, -6), face=-58, eyes="wide", ears="side",
                    mouth="open" if chew > 0 else "smile", tail=tail)


def a_nodoff(t, f):
    """Nodding off sitting up: the head sinks, eyes closing, ears drooping; a jolt awake, eyes wide; and
    slowly down again."""
    if t < 0.55:
        k = smooth(t / 0.55)
        pitch, eyes, ears = lerp(4, 38, k), ("half" if k < 0.55 else "closed"), ("up" if k < 0.5 else "droop")
    elif t < 0.60:
        pitch, eyes, ears = lerp(38, -8, smooth((t - 0.55) / 0.05)), "wide", "alert"
    else:
        k = smooth((t - 0.60) / 0.40)
        pitch, eyes, ears = lerp(-8, 4, k), ("wide" if k < 0.3 else "open" if k < 0.7 else "half"), "up"
    sink = max(0.0, pitch) / 38 * 0.03
    return base_sit(neck=(0.07 + sink * 0.5, 0, 0.53 - sink), head=(pitch, 0, -4 + 6 * max(0.0, pitch) / 38),
                    eyes=eyes, ears=ears, mouth="smile", breath=1 + 0.02 * math.sin(math.tau * t),
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_blep(t, f):
    """Blep: calm, facing you, the tip of her tongue left poking out; a slow blink."""
    k = phase(t, 0.35, 0.5) * (1 - phase(t, 0.62, 0.78))
    eyes = "open" if k < 0.25 else ("half" if k < 0.75 else "closed")
    return base_sit(head=(4, 0, -4), face=-62, eyes=eyes, ears="up", mouth="smile", tongue=True,
                    tongue_at=((1, 0.0, -0.64), 1.13), tongue_scale=(1.3, 1.2, 1.0),
                    breath=1 + 0.02 * math.sin(math.tau * t),
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 6 * math.sin(math.tau * t), length=0.58, ground=True))

def a_humansit(t, f):
    """Sitting like a person on a sofa: back on her bum, hind legs stuck straight out in front, belly
    showing, front paws resting on it. Turned toward you."""
    br = 1 + 0.025 * math.sin(math.tau * t)
    legs = {
        "FN": ((-0.04, -0.11, 0.38), (0.10, -0.08, 0.25)),
        "FF": ((-0.04, 0.11, 0.38), (0.10, 0.08, 0.24)),
        "BN": ((0.00, -0.13, 0.13), (0.38, -0.24, 0.07)),
        "BF": ((0.00, 0.13, 0.13), (0.37, 0.24, 0.07)),
    }
    return base_sit(yaw=YAW - 40, chest=(-0.11, 0, 0.38), hip=(-0.05, 0, 0.16), torso_r=0.23, breath=br,
                    legs=legs, neck=(-0.09, 0, 0.58), head=(-4, 0, -6 + 2 * math.sin(math.tau * t)), face=-14,
                    eyes="closed" if blink(t, 0.6, 0.04) else "half", ears="up", mouth="smile",
                    tail=tail_pts((-0.18, 0.12, 0.05), 160, 30, length=0.50, ground=True))

def a_paweyes(t, f):
    """Asleep with a paw over her eyes: the nap loaf, head tucked a little, the near front paw draped
    across her face."""
    br = 1 + 0.045 * math.sin(math.tau * t)
    legs = loaf_legs()
    legs["FN"] = ((0.15, -0.09, 0.13), PAWEYES_PAW)
    return base_loaf(breath=br, legs=legs, eyes="closed", neck=(0.22, 0, 0.20), head=(22, 0, 10),
                     ears="back", mouth="smile",
                     extra_balls=[(PAWEYES_PAW, 0.11)],
                     tail=tail_pts((-0.24, -0.14, 0.05), 320, 60, length=0.62, ground=True))


PAWEYES_PAW = (0.52, -0.33, 0.31)      # in front of her face, over the near eye (seen from the camera)


def a_arch(t, f):
    """The Halloween cat: back arched high, fur and tail puffed, stiff-legged sideways hops, hissing."""
    hop = abs(math.sin(math.tau * t * 2))
    legs = stand_legs(spread=0.03, top_z=0.30, paw_z=0.065 + 0.03 * hop, fx=0.16, bx=-0.16)
    for k in ("FN", "BF") if math.sin(math.tau * t * 2) > 0 else ("FF", "BN"):
        top, paw = legs[k]
        legs[k] = (top, (paw[0], paw[1], paw[2] + 0.03))
    return base_stand(yaw=-14, root=(0, 0, 0.04 * hop), chest=(0.15, 0, 0.30), hip=(-0.15, 0, 0.30), arch=0.38,
                      torso_r=0.235, legs=legs, neck=(0.25, 0, 0.34), head=(6, 0, 0), face=-58,
                      eyes="wide", mouth="hiss", ears="back", tail_puff=1.7,
                      tail=tail_pts((-0.29, 0.03, 0.40), 110, -70, wave=10 * math.sin(math.tau * t * 2), length=0.48))

def a_liplick(t, f):
    """A quick double lick of her chops: the tongue swipes out round one side of her mouth, twice."""
    lick = max(math.sin(math.pi * phase(t, 0.08, 0.38)), math.sin(math.pi * phase(t, 0.52, 0.82)))
    return base_sit(head=(2, 0, -4), face=-52, eyes="happy" if lick > 0.3 else "open", ears="up",
                    mouth="smile", tongue=lick > 0.12,
                    tongue_at=((1, -0.10 - 0.32 * lick, -0.50 + 0.08 * lick), 1.08 + 0.04 * lick),
                    tongue_scale=(1.6, 1.4, 0.9),
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))

def a_pawshake(t, f):
    """Ew: standing, one front paw lifted and flicked (fast little shakes), set down, then the other."""
    legs = stand_legs()
    k1 = phase(t, 0.04, 0.12) * (1 - phase(t, 0.40, 0.48))
    k2 = phase(t, 0.52, 0.60) * (1 - phase(t, 0.88, 0.96))
    sh = math.sin(math.tau * t * 10)
    for name, k in (("FN", k1), ("FF", k2)):
        top, paw = legs[name]
        legs[name] = (top, (paw[0] + 0.08 * k + 0.025 * k * sh, paw[1] * (1 + 0.3 * k), paw[2] + 0.16 * k + 0.02 * k * sh))
    return base_stand(legs=legs, head=(18 * max(k1, k2), 0, 6 * sh * max(k1, k2)), eyes="annoyed",
                      ears="side", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.34), 150, -95 + 25 * max(k1, k2), length=0.42))


def a_earswivel(t, f):
    """Asleep, but listening: the nap pose, eyes shut, while both ears prick and turn toward a sound and
    back down."""
    br = 1 + 0.045 * math.sin(math.tau * t)
    k = phase(t, 0.15, 0.30) * (1 - phase(t, 0.70, 0.85))
    return base_loaf(breath=br, eyes="closed", neck=(0.22, 0, 0.21), head=(14, 0, 12),
                     ears="up" if k > 0.3 else "back", ear_turn={-1: 38 * k, 1: 38 * k}, mouth="smile",
                     tail=tail_pts((-0.24, -0.14, 0.05), 320, 60 + 10 * k, length=0.62, ground=True))

def a_headtilt(t, f):
    """Huh? A big curious head tilt to one side, held, then over to the other, ears pricked, eyes wide."""
    tilt = 28.0
    if t < 0.40:
        r = tilt
    elif t < 0.55:
        r = lerp(tilt, -tilt, smooth((t - 0.40) / 0.15))
    elif t < 0.90:
        r = -tilt
    else:
        r = lerp(-tilt, tilt, smooth((t - 0.90) / 0.10))
    return base_sit(head=(-2, 0, -6 + r), face=-60, eyes="wide", ears="alert", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_taillash(t, f):
    """Annoyed: sitting with her back to you, ears turned out flat, the tail thrashing hard side to side."""
    lash = math.sin(math.tau * t * 2)
    return base_sit(yaw=YAW + 180, head=(6, 0, 0), face=10, eyes="annoyed", ears="back", mouth="smile",
                    tail=tail_pts((-0.20, 0.0, 0.06), 205 + 55 * lash, 40 * lash, length=0.56, ground=True,
                                  rise=0.9 * abs(lash)))


def a_dustmotes(t, f):
    """Batting at dust in the sunbeam: up on her hind legs, both front paws swiping at the air over her
    head in turn, delighted."""
    a = math.sin(math.tau * t * 2)
    hop = max(0.0, a) * 0.02
    legs = {
        "FN": ((0.05, -0.08, 0.46 + hop), (0.30 + 0.06 * a, -0.14, 1.00 + 0.10 * a + hop)),
        "FF": ((0.05, 0.08, 0.46 + hop), (0.26 - 0.06 * a, 0.06, 1.00 - 0.10 * a + hop)),
        "BN": ((-0.08, -0.12, 0.14), (0.04, -0.13, 0.055)),
        "BF": ((-0.08, 0.12, 0.14), (0.04, 0.13, 0.055)),
    }
    return base_sit(root=(0, 0, hop), chest=(0.03, 0, 0.44), hip=(-0.08, 0, 0.20), legs=legs,
                    neck=(0.05, 0, 0.62), head=(-30, 0, 6 * a), face=-44, eyes="happy" if a > 0.3 else "wide",
                    ears="alert", mouth="open",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 15 * a, length=0.58, ground=True))

WANTOUT_WALL = 0.44                    # the wall (the screen edge) in front of her nose


def a_wantout(t, f):
    """Let me out: standing side-on to the wall, the near front paw scratching at it, then a look back
    over her shoulder at you."""
    scr = t < 0.56
    s = math.sin(math.tau * t * 5) if scr else 0.0
    lb = phase(t, 0.58, 0.68) * (1 - phase(t, 0.88, 0.98))
    legs = stand_legs()
    if scr:
        legs["FN"] = ((0.14, -0.085, 0.29), (WANTOUT_WALL - 0.02, -0.10, 0.34 + 0.07 * s))
    return base_stand(yaw=lerp(-8, 18, lb), legs=legs, chest=(0.13, 0, 0.31 + 0.02 * (1 if scr else 0)),
                      neck=(0.22, 0, 0.44), head=(lerp(-8, 4, lb), 0, lerp(0, -6, lb)), face=lerp(-6, -118, lb),
                      eyes="open", ears="up" if lb < 0.5 else "side", mouth="open" if 0.70 < t < 0.80 else "smile",
                      tail=tail_pts((-0.27, 0.03, 0.34), 140, -70 + 15 * math.sin(math.tau * t), length=0.42))


# name: (frames, fn, variants)  -- sick-only anims render just the "sick" variant
# ---------------------------------------------------------------- rev 16: the basket menu
def a_basket(t, f):
    """Sitting in the basket, head and shoulders over its front (the basket covers the rest). Not an
    animation: 15 head directions the app picks from by where your pointer is. Frame = row * 5 + col;
    rows: 0 looking up, 1 level, 2 looking down; cols: 0 far left ... 2 at you ... 4 far right."""
    row, col = divmod(int(f), 5)
    body = -80.0                                                        # turned almost square to you
    target = (-150.0, -120.0, -90.0, -60.0, -30.0)[col]                 # where her nose points (screen)
    pitch = (-22.0, 0.0, 24.0)[row]
    return base_sit(yaw=body, head=(pitch, target - body, 0), face=0.0, eyes="open", ears="alert",
                    mouth="smile", look=((col - 2) * 0.3, (1 - row) * 0.3),
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


# ---------------------------------------------------------------- rev 19: the 80-item batch (poses)
HANG_EDGE = (0.10, 0.55)               # hangpeek: the edge (x, z) she lies on and peeks down over
DRAPE_EDGE = (0.10, 0.30)              # draped: the front edge (x, z) of what she lies on
PEEK_EDGE_X = 0.06                     # peekedge: the vertical edge she leans out round (world x)


def _blend(A, B, k):
    """Lerp two pose dicts (numbers, tuples, lists of tuples, leg dicts); anything else switches at k=0.5."""
    out = {}
    for key in set(A) | set(B):
        a, b = A.get(key, B.get(key)), B.get(key, A.get(key))
        if isinstance(a, (int, float)) and isinstance(b, (int, float)) and not isinstance(a, bool):
            out[key] = lerp(a, b, k)
        elif isinstance(a, tuple) and isinstance(b, tuple) and len(a) == len(b) and all(isinstance(x, (int, float)) for x in a + b):
            out[key] = v3(a, b, k) if len(a) == 3 else tuple(lerp(x, y, k) for x, y in zip(a, b))
        elif key == "legs":
            out[key] = {n: (v3(a[n][0], b[n][0], k), v3(a[n][1], b[n][1], k)) for n in a}
        elif key == "tail" and len(a) == len(b):
            out[key] = [v3(p, q, k) for p, q in zip(a, b)]
        else:
            out[key] = b if k >= 0.5 else a
    return out


def a_toebeans(t, f):
    """On her back, all four paws up, pads to the sky, a slow happy wiggle."""
    w = math.sin(math.tau * t)
    w2 = math.sin(math.tau * t + 1.3)
    legs = {
        "FN": ((0.12, -0.085, 0.27), (0.15 + 0.02 * w, -0.12, -0.17 + 0.02 * w)),
        "FF": ((0.12, 0.085, 0.27), (0.14 + 0.02 * w2, 0.10, -0.18 + 0.02 * w2)),
        "BN": ((-0.13, -0.09, 0.27), (-0.13, -0.13, -0.19 + 0.02 * w2)),
        "BF": ((-0.13, 0.09, 0.27), (-0.12, 0.11, -0.20 + 0.02 * w)),
    }
    return base_stand(root=(0, 0, 0.52), roll=180 + 6 * w, legs=legs, neck=(0.22, 0, 0.36),
                      head=(20, 0, 180 + 6 * w), face=40, eyes="happy", ears="side", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.30), 205, 25 * w, length=0.42))


def a_wallrun(t, f):
    """Parkour: running flat out straight up a window's side (the climb's root, so the same wall line)."""
    legs = stand_legs(gait=t, stride=0.16, lift=0.12, paw_z=0.05)
    b = abs(math.sin(math.tau * t)) * 0.04
    return base_stand(root=(0.30, 0, 0.42 + b), pitch=-90, yaw=-25, legs=legs, chest=(0.15, 0, 0.30),
                      hip=(-0.15, 0, 0.29), neck=(0.22, 0, 0.36), head=(80, 0, -60), face=0, ears="back",
                      eyes="wide", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.30), 150, -70 + 20 * math.sin(math.tau * t), length=0.38))


def a_backflip(t, f):
    """Kicks off the wall and flips over backwards, landing on her feet."""
    k = smooth(t)
    tuck = math.sin(math.pi * phase(t, 0.15, 0.85))
    pitch = lerp(-90, -360, k)
    x = lerp(0.30, -0.05, k)
    z = lerp(0.42, 0.0, phase(t, 0.55, 1.0)) + 0.40 * math.sin(math.pi * min(1, t / 0.8)) * (1 - phase(t, 0.8, 1.0))
    legs = stand_legs()
    legs = {n: (top, v3(paw, (top[0] * 0.5, top[1], top[2] - 0.08), tuck)) for n, (top, paw) in legs.items()}
    return base_stand(root=(x, 0, z), pitch=pitch, legs=legs, head=(10 * tuck, 0, 0), eyes="wide" if t < 0.85 else "happy",
                      ears="back" if tuck > 0.3 else "up", mouth="open" if 0.2 < t < 0.7 else "smile",
                      tail=tail_pts((-0.27, 0.03, 0.34), 170 - 60 * tuck, -40, length=0.42))


def a_bridge(t, f):
    """Stretched right out across a gap: front paws far forward, hind legs far back, breathing slowly."""
    br = 1 + 0.035 * math.sin(math.tau * t)
    legs = {
        "FN": ((0.26, -0.08, 0.11), (0.56, -0.09, 0.045)),
        "FF": ((0.26, 0.08, 0.11), (0.53, 0.09, 0.045)),
        "BN": ((-0.26, -0.09, 0.10), (-0.56, -0.10, 0.045)),
        "BF": ((-0.26, 0.09, 0.10), (-0.53, 0.10, 0.045)),
    }
    return base_loaf(breath=br, legs=legs, chest=(0.24, 0, 0.14), hip=(-0.24, 0, 0.13), torso_r=0.21,
                     extra_balls=[((0.0, 0, 0.13), 0.30)], neck=(0.36, 0, 0.18), head=(12, 0, 4),
                     eyes="closed", ears="side", mouth="smile",
                     tail=tail_pts((-0.40, 0.0, 0.06), 180, 6 * math.sin(math.tau * t), length=0.44, ground=True))


def a_tuckloaf(t, f):
    """Cold: a tight loaf, every paw tucked out of sight, fur fluffed up round."""
    br = 1 + 0.03 * math.sin(math.tau * t)
    legs = {
        "FN": ((0.10, -0.08, 0.12), (0.12, -0.07, 0.07)),
        "FF": ((0.10, 0.08, 0.12), (0.12, 0.07, 0.07)),
        "BN": ((-0.12, -0.09, 0.12), (-0.08, -0.08, 0.07)),
        "BF": ((-0.12, 0.09, 0.12), (-0.08, 0.08, 0.07)),
    }
    return base_loaf(breath=br, legs=legs, torso_r=0.25, chest=(0.08, 0, 0.18), hip=(-0.12, 0, 0.18),
                     neck=(0.17, 0, 0.27), head=(8, 0, 0), eyes="closed" if blink(t, 0.5, 0.08) else "half",
                     ears="side", tail_puff=1.25,
                     tail=tail_pts((-0.22, -0.14, 0.05), 320, 75, length=0.56, ground=True))


def a_mrrp(t, f):
    """A little chirp: head up a touch, a small open mouth, pleased."""
    k = math.sin(math.pi * phase(t, 0.2, 0.6))
    return base_sit(head=(-8 * k, 0, -4), face=-54, eyes="happy" if k > 0.3 else "open", ears="up",
                    mouth="open" if k > 0.25 else "smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 10 * k, length=0.58, ground=True))


def a_lickcursor(t, f):
    """Grooming you: sitting tall, reaching up and forward to lick something just above her nose."""
    lick = math.sin(math.tau * t * 3)
    return base_sit(chest=(0.07, 0, 0.40), neck=(0.13, 0, 0.60), head=(-22 + 6 * lick, 0, -6),
                    eyes="closed", ears="up", mouth="open", tongue=lick > -0.2,
                    tongue_at=((1, 0, -0.50 + 0.08 * max(0, lick)), 1.18), tongue_scale=(1.3, 1.2, 0.8),
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_peekedge(t, f):
    """Peekaboo: leaning out round a vertical edge (the app hides what's behind it), head tipped, a paw on it."""
    k = 0.5 + 0.5 * math.sin(math.tau * t)
    legs = stand_legs(fx=0.10, bx=-0.20)
    legs["FN"] = ((0.06, -0.085, 0.29), (PEEK_EDGE_X + 0.06, -0.14, 0.34 + 0.02 * k))
    return base_stand(root=(-0.10, 0, 0), chest=(0.09, 0, 0.30), hip=(-0.18, 0, 0.28), neck=(0.20, 0, 0.42),
                      head=(-4, 0, -28 - 6 * k), face=-52, eyes="wide", ears="alert", mouth="smile", legs=legs,
                      tail=tail_pts((-0.30, 0.03, 0.30), 150, -80, length=0.40))


def a_yowl(t, f):
    """The 3 am yowl: sitting, head thrown back, a big open-mouthed yowl, ears back."""
    k = math.sin(math.pi * phase(t, 0.1, 0.9))
    sway = math.sin(math.tau * t * 2) * k
    return base_sit(head=(-28 * k, 0, 4 * sway), neck=(0.08, 0, 0.55), eyes="closed" if k > 0.3 else "open",
                    ears="back" if k > 0.3 else "up", mouth="hiss" if k > 0.35 else "open",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 20 * sway, length=0.58, ground=True))


def a_dizzy(t, f):
    """Dizzy: sitting, wobbling round in a little circle, eyes spiralling."""
    a = math.tau * t
    return base_sit(roll=7 * math.sin(a), pitch=4 * math.cos(a), head=(6 * math.cos(a), 10 * math.sin(a), 12 * math.sin(a)),
                    eyes="swirl", ears="side", mouth="open",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 15 * math.sin(a), length=0.58, ground=True))


def a_lookup(t, f):
    """Looking straight up (at the clock in the menu bar), very still, the tail tip twitching."""
    return base_sit(neck=(0.06, 0, 0.53), head=(-52, 0, -4), face=-40, eyes="closed" if blink(t, 0.7, 0.03) else "wide",
                    ears="alert", look=(0, 0.5), mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 14 * math.sin(math.tau * t * 2), length=0.58, ground=True))


def a_headbob(t, f):
    """Music: bobbing her head to the beat, eyes shut, swaying a little."""
    beat = math.sin(math.tau * t * 4)
    return base_sit(roll=3 * math.sin(math.tau * t * 2), head=(10 * beat, 0, 4 * math.sin(math.tau * t * 2)),
                    eyes="happy", ears="up", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 15 * math.sin(math.tau * t * 2), length=0.58, ground=True))


def a_flatears(t, f):
    """Too loud: hunched, ears pinned flat, eyes narrowed, tail wrapped tight."""
    return base_sit(chest=(0.04, 0, 0.32), neck=(0.07, 0, 0.47), head=(10, 0, 0), eyes="annoyed", ears="back",
                    mouth="smile", breath=1 + 0.015 * math.sin(math.tau * t),
                    tail=tail_pts((-0.18, -0.14, 0.05), 330, 70, length=0.52, ground=True))


def a_hangpeek(t, f):
    """Peeking down over a top edge (the notch): lying on top (the app hides everything above the edge),
    head and front paws over the front edge, looking down at you. HANG_EDGE is the edge (x, z)."""
    s_ = math.sin(math.tau * t)
    ex, ez = HANG_EDGE
    legs = {
        "FN": ((ex + 0.02, -0.10, 0.10), (ex + 0.12, -0.24, -0.10 + 0.01 * s_)),
        "FF": ((ex + 0.02, 0.10, 0.10), (ex + 0.12, -0.02, -0.10)),
        "BN": ((-0.30, -0.09, 0.10), (-0.46, -0.10, 0.045)),
        "BF": ((-0.30, 0.09, 0.10), (-0.44, 0.10, 0.045)),
    }
    return base_loaf(root=(0, 0, ez), legs=legs, chest=(ex - 0.08, 0, 0.13), hip=(-0.30, 0, 0.13), torso_r=0.215,
                     extra_balls=[((-0.14, 0, 0.13), 0.30)], neck=(ex + 0.10, -0.06, -0.12), head=(46, 0, 4 * s_), face=-74,
                     eyes="closed" if blink(t, 0.6, 0.03) else "wide", ears="alert", mouth="smile", look=(0, -0.4),
                     tail=tail_pts((-0.44, 0.0, 0.06), 185, 10 * s_, length=0.42, ground=True))


def a_clapjump(t, f):
    """A leap straight up, clapping both front paws together overhead (got it!)."""
    up = math.sin(math.pi * min(1, t / 0.85))
    clap = phase(t, 0.30, 0.50)
    gap = lerp(0.12, 0.0, clap)
    legs = {
        "FN": ((0.05, -0.08, 0.48), (lerp(0.22, 0.30, clap), -gap - 0.06, lerp(0.74, 1.10, clap))),
        "FF": ((0.05, 0.08, 0.48), (lerp(0.22, 0.30, clap), gap - 0.06, lerp(0.74, 1.10, clap))),
        "BN": ((-0.08, -0.12, 0.16), (lerp(0.04, -0.04, up), -0.13, lerp(0.055, -0.02, up))),
        "BF": ((-0.08, 0.12, 0.16), (lerp(0.04, -0.04, up), 0.13, lerp(0.055, -0.02, up))),
    }
    return base_sit(root=(0, 0, 0.16 * up), chest=(0.03, 0, 0.46), hip=(-0.08, 0, 0.20), legs=legs,
                    neck=(0.02, 0, 0.62), head=(-20 * (1 - clap * 0.4), 0, 4), face=-40,
                    eyes="wide" if clap < 0.9 else "happy", ears="alert", mouth="open",
                    tail=tail_pts((-0.20, -0.12, 0.05), 300, 20 + 40 * up, length=0.58, ground=True))


def a_drink(t, f):
    """Lapping water: crouched, head low over the water, the tongue flicking in and out."""
    lap = int(t * 24 / 3) % 2
    return base_stand(chest=(0.12, 0, 0.23), hip=(-0.12, 0, 0.27), legs=stand_legs(top_z=0.22, fx=0.15),
                      neck=(0.26, 0, 0.24), head=(38, 0, 0), eyes="half", ears="up", mouth="open" if lap else "smile",
                      tongue=bool(lap), tongue_at=((1, 0, -0.62), 1.16), tongue_scale=(1.2, 1.0, 0.7),
                      tail=tail_pts((-0.27, 0.03, 0.30), 165, -40, length=0.42))


def a_qtailrun(t, f):
    """The ordinary run, tail held up in a happy question-mark hook."""
    p = a_run(t, f)
    w = 3 * math.sin(math.tau * t)
    p["tail"] = tail_pts((-0.27, 0.03, 0.34), 96, -12, wave=w, length=0.40)[:4] + [(-0.25, 0.03, 0.74), (-0.18, 0.03, 0.78)]
    p["ears"] = "up"
    p["eyes"] = "happy"
    return p


def a_airplane(t, f):
    """Airplane ears: sitting, ears turned out flat sideways, eyes narrowed; a warning."""
    flick = math.sin(math.tau * t * 2)
    return base_sit(head=(4, 0, -2), face=-40, eyes="annoyed", ears="side", ear_turn={-1: -35, 1: -35},
                    mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 22 * flick, length=0.58, ground=True))


def a_hiccup(t, f):
    """Hiccup: a little startled hop, eyes wide, then settling, puzzled."""
    h = math.sin(math.pi * phase(t, 0.25, 0.45))
    return base_sit(root=(0, 0, 0.05 * h), head=(-6 * h, 0, 6 * h), eyes="wide" if t > 0.25 else "open",
                    ears="alert" if h > 0.2 else "up", mouth="open" if 0.25 < t < 0.4 else "smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 25 * h, length=0.58, ground=True))


def a_sleeprun(t, f):
    """Dreaming of running: asleep on her side, legs paddling."""
    p = a_sprawl(t, f)
    a = math.tau * t * 2
    legs = {}
    for i, (n, (top, paw)) in enumerate(p["legs"].items()):
        k = math.sin(a + i * math.pi / 2)
        legs[n] = (top, (paw[0] + 0.07 * k, paw[1], paw[2] + 0.02 * max(0, k)))
    p["legs"] = legs
    return p


def a_draped(t, f):
    """Draped over an edge: lying on top, front legs and head dangling down over the front (DRAPE_EDGE: x, z)."""
    br = 1 + 0.04 * math.sin(math.tau * t)
    sw = 0.01 * math.sin(math.tau * t)
    e, z = DRAPE_EDGE
    legs = {
        "FN": ((e + 0.02, -0.08, 0.10), (e + 0.07 + sw, -0.09, -0.26)),
        "FF": ((e + 0.02, 0.08, 0.10), (e + 0.05 + sw, 0.09, -0.24)),
        "BN": ((-0.30, -0.09, 0.10), (-0.48, -0.10, 0.045)),
        "BF": ((-0.30, 0.09, 0.10), (-0.46, 0.10, 0.045)),
    }
    return base_loaf(root=(0, 0, z), breath=br, legs=legs, chest=(e - 0.06, 0, 0.13), hip=(-0.32, 0, 0.13), torso_r=0.215,
                     extra_balls=[((-0.14, 0, 0.13), 0.30)], neck=(e + 0.10, -0.04, -0.02), head=(44, 0, 6), face=-72,
                     eyes="closed", ears="side", mouth="smile",
                     tail=tail_pts((-0.44, 0.0, 0.06), 185, 10 * math.sin(math.tau * t), length=0.42, ground=True))


def a_earclean(t, f):
    """Cleaning an ear: licks a front paw, then wipes it over and over her ear."""
    if t < 0.4:
        lick = math.sin(math.tau * t * 5)
        legs = sit_legs()
        legs["FN"] = ((0.10, -0.08, 0.34), (0.22, -0.11, 0.44 + 0.03 * lick))
        return base_sit(legs=legs, head=(18, 10, -6), eyes="closed", mouth="open", tongue=lick > -0.2, ears="up",
                        tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))
    w = math.sin(math.tau * (t - 0.4) * 4)
    legs = sit_legs()
    legs["FN"] = ((0.10, -0.08, 0.36), (0.14 + 0.03 * w, -0.16, 0.70 + 0.05 * w))
    return base_sit(legs=legs, head=(22, 0, -26), eyes="closed", mouth="smile", ears="side",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_toenibble(t, f):
    """Nibbling between her toes: a hind paw drawn up to her mouth, chewing."""
    chew = math.sin(math.tau * t * 4)
    legs = sit_legs()
    legs["BN"] = ((-0.08, -0.13, 0.18), (0.20, -0.20, 0.40 + 0.01 * chew))
    return base_sit(legs=legs, chest=(0.03, 0, 0.34), neck=(0.10, 0, 0.48), head=(30, 14, 8 * chew), eyes="closed",
                    mouth="open" if chew > 0 else "smile", ears="side",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_flop(t, f):
    """A dramatic flop: from standing, over onto her side with a thump (ends lying, like sprawl)."""
    k = smooth(min(1.0, t / 0.6))
    A = base_stand(eyes="open", ears="up", mouth="smile")
    B = a_sprawl(0.0, 0)
    B["eyes"] = "half"
    P = _blend(A, B, k)
    P["roll"] = lerp(0, SPRAWL_ROLL, k)
    bounce = 0.03 * math.sin(math.pi * phase(t, 0.6, 0.8))
    r = P.get("root", (0, 0, 0))
    P["root"] = (r[0], r[1], r[2] + bounce)
    P["eyes"] = "closed" if 0.55 < t < 0.75 else ("half" if t >= 0.75 else "open")
    return P


def a_airknead(t, f):
    """Blissful: sitting, kneading the air with both front paws, eyes shut."""
    a = math.sin(math.tau * t * 2)
    legs = sit_legs()
    legs["FN"] = ((0.10, -0.08, 0.36), (0.26, -0.10, 0.26 + 0.06 * max(0, a)))
    legs["FF"] = ((0.10, 0.08, 0.36), (0.24, 0.10, 0.26 + 0.06 * max(0, -a)))
    return base_sit(legs=legs, head=(6 + 3 * a, 0, 3 * a), eyes="happy", ears="side", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 6 * a, length=0.58, ground=True))


def a_squint(t, f):
    """The happy squint: eyes squeezed shut, leaning into it."""
    lean = math.sin(math.tau * t)
    return base_sit(roll=3 * lean, head=(-6, 0, 10 + 4 * lean), face=-58, eyes="happy", ears="side", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 8 * lean, length=0.58, ground=True))


def a_sniff(t, f):
    """Sniffing something new: neck stretched forward, nose twitching."""
    tw = math.sin(math.tau * t * 8) * 0.5
    k = 0.6 + 0.4 * math.sin(math.tau * t)
    return base_stand(chest=(0.14, 0, 0.29), neck=(0.27 + 0.03 * k, 0, 0.38), head=(6 + tw, 0, tw), eyes="half",
                      ears="alert", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.34), 150, -80, length=0.42))


def a_freeze(t, f):
    """Caught shadowing you: frozen mid-step, one paw up, staring back, very still."""
    legs = stand_legs()
    legs["FN"] = ((0.14, -0.085, 0.27), (0.22, -0.10, 0.18))
    return base_stand(legs=legs, head=(0, 0, 0), face=-112, eyes="closed" if blink(t, 0.8, 0.03) else "wide",
                      ears="alert", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.30), 165, -30, length=0.42))


def a_wetsulk(t, f):
    """After the bath: sodden (fur flattened, smaller), ears drooping, grumpy, tail limp."""
    return base_sit(torso_r=0.19, chest=(0.05, 0, 0.33), neck=(0.07, 0, 0.47), head=(8, 0, -4), eyes="annoyed",
                    ears="droop", mouth="smile", tail_puff=0.6, breath=1 + 0.015 * math.sin(math.tau * t),
                    leg_k=0.85, tail=tail_pts((-0.20, -0.12, 0.05), 300, 10, length=0.55, ground=True))


def a_shakeoff(t, f):
    """A vigorous full-body shake, wet dog style, fading out."""
    fade = 1 - phase(t, 0.6, 0.95)
    w = math.sin(math.tau * t * 7) * fade
    return base_stand(roll=12 * w, head=(0, 30 * w, 35 * w), eyes="closed", ears="side", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.34), 150 + 40 * w, -40, length=0.42))


def a_chinlift(t, f):
    """Chin scratches: chin raised, eyes shut, leaning in."""
    k = 0.5 + 0.5 * math.sin(math.tau * t)
    return base_sit(head=(-26 - 6 * k, 0, -6), face=-50, eyes="happy", ears="side", mouth="smile",
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40 + 10 * k, length=0.58, ground=True))


def a_crosseyed(t, f):
    """Nose boop: eyes cross, looking at her own nose."""
    k = phase(t, 0.1, 0.3) * (1 - phase(t, 0.8, 0.95))
    return base_sit(head=(6 * k, 0, -4), face=-62, eyes="wide", ears="side" if k > 0.5 else "up", mouth="smile",
                    eye_in=k, look_sides={-1: (0.8 * k, -0.5 * k), 1: (-0.8 * k, -0.5 * k)},
                    tail=tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))


def a_tug(t, f):
    """Tug of war: crouched backwards, front legs braced, pulling the toy in her mouth."""
    p = math.sin(math.tau * t * 2)
    legs = stand_legs(top_z=0.24, fx=0.18, bx=-0.10)
    legs["FN"] = ((0.12, -0.085, 0.24), (0.30, -0.10, 0.065))
    legs["FF"] = ((0.12, 0.085, 0.24), (0.28, 0.10, 0.065))
    return base_stand(root=(-0.02 * p, 0, 0), chest=(0.10, 0, 0.25), hip=(-0.14, 0, 0.22), legs=legs,
                      neck=(0.22, 0, 0.30), head=(14, 0, 6 * p), toy_mouth=True, mouth="open", eyes="annoyed",
                      ears="back", tail=tail_pts((-0.27, 0.03, 0.26), 170, 20 * p, length=0.42))


def a_sniffground(t, f):
    """Tracking: walking slowly, nose to the floor."""
    legs = stand_legs(gait=t, stride=0.07, lift=0.04)
    return base_stand(legs=legs, chest=(0.12, 0, 0.27), neck=(0.25, 0, 0.26), head=(46, 0, 4 * math.sin(math.tau * t * 2)),
                      eyes="half", ears="alert", mouth="smile",
                      tail=tail_pts((-0.27, 0.03, 0.34), 150, -60 + 10 * math.sin(math.tau * t), length=0.42))


def a_snagged(t, f):
    """A claw snagged: one front paw stuck out in front, tugging back, ears back."""
    p = math.sin(math.tau * t * 3)
    legs = stand_legs(fx=0.10)
    legs["FN"] = ((0.10, -0.085, 0.27), (0.40, -0.10, 0.20))
    return base_stand(root=(-0.03 * (1 + p) / 2, 0, 0), legs=legs, chest=(0.10, 0, 0.29), head=(10, 0, 8 * p),
                      eyes="annoyed", ears="back", mouth="open" if p > 0.5 else "smile",
                      tail=tail_pts((-0.27, 0.03, 0.34), 150 + 20 * p, -60, length=0.42))


def a_rummage(t, f):
    """Rummaging: head and front half down inside something, back end up, tail waving."""
    w = math.sin(math.tau * t * 2)
    legs = stand_legs(fx=0.12, bx=-0.12)
    legs["FN"] = ((0.10, -0.085, 0.18), (0.24 + 0.03 * w, -0.10, 0.03))
    legs["FF"] = ((0.10, 0.085, 0.18), (0.24 - 0.03 * w, 0.10, 0.03))
    return base_stand(chest=(0.14, 0, 0.17), hip=(-0.12, 0, 0.34), legs=legs, neck=(0.26, 0, 0.12),
                      head=(60, 0, 8 * w), eyes="closed", ears="up", mouth="smile",
                      tail=tail_pts((-0.24, 0.03, 0.42), 100, -40 + 40 * w, length=0.44))


def a_wrestle(t, f):
    """Play-fighting: on her back, front paws batting upward, hind legs bunny-kicking."""
    k = math.sin(math.tau * t * 3)
    k2 = math.sin(math.tau * t * 3 + math.pi)
    legs = {
        "FN": ((0.12, -0.085, 0.27), (0.20 + 0.06 * k, -0.06, -0.20 - 0.06 * max(0, k))),
        "FF": ((0.12, 0.085, 0.27), (0.20 + 0.06 * k2, 0.06, -0.20 - 0.06 * max(0, k2))),
        "BN": ((-0.13, -0.09, 0.27), (-0.08 + 0.10 * k2, -0.10, -0.12 - 0.05 * k2)),
        "BF": ((-0.13, 0.09, 0.27), (-0.08 + 0.10 * k, 0.10, -0.12 - 0.05 * k)),
    }
    return base_stand(root=(0, 0, 0.52), roll=180 + 8 * k, legs=legs, neck=(0.22, 0, 0.36),
                      head=(16, 0, 180 + 10 * k), face=30, eyes="wide" if k > 0 else "happy", ears="side",
                      mouth="open", tail=tail_pts((-0.27, 0.03, 0.30), 200, 35 * k, length=0.42))


WEIGHTS = ("normal", "frail", "overweight")
ANIMS = {
    "run": (12, a_run, WEIGHTS + ("visitor",)),
    "climb": (12, a_climb, WEIGHTS + ("sick",)),
    "climbup": (12, a_climbup, WEIGHTS),
    "sit": (48, a_sit, WEIGHTS + ("visitor",)),
    "rest": (48, a_rest, WEIGHTS + ("visitor",)),
    "nap": (48, a_nap, WEIGHTS + ("visitor",)),
    "groom": (24, a_groom, WEIGHTS + ("visitor",)),
    "eat": (16, a_eat, WEIGHTS + ("visitor",)),
    "hiss": (12, a_hiss, WEIGHTS + ("visitor",)),
    "sad": (24, a_sad, WEIGHTS + ("visitor",)),
    "fall": (8, a_fall, WEIGHTS + ("sick", "visitor")),
    "happy": (12, a_happy, WEIGHTS + ("visitor",)),
    "leap": (8, a_leap, WEIGHTS + ("sick", "visitor")),
    "scramble": (12, a_scramble, WEIGHTS),
    "glare": (24, a_glare, WEIGHTS + ("visitor",)),
    "wiggle": (12, a_wiggle, WEIGHTS + ("visitor",)),
    "crouch": (24, a_crouch, WEIGHTS + ("visitor",)),
    "stalk": (16, a_stalk, WEIGHTS),
    "stretch": (48, a_stretch, WEIGHTS + ("visitor",)),
    "yawn": (36, a_yawn, WEIGHTS + ("visitor",)),
    "scratch": (24, a_scratch, WEIGHTS),
    "roll": (36, a_roll, WEIGHTS + ("visitor",)),
    "knead": (24, a_knead, WEIGHTS),
    "lookaround": (72, a_lookaround, WEIGHTS + ("visitor",)),
    "sneeze": (30, a_sneeze, WEIGHTS),
    "slowblink": (48, a_slowblink, WEIGHTS + ("visitor",)),
    "sploot": (48, a_sploot, WEIGHTS),
    "chatter": (24, a_chatter, WEIGHTS),
    "mope": (24, a_mope, ("sick",)),
    "dangle": (24, a_dangle, WEIGHTS + ("sick",)),
    "shake": (24, a_shake, WEIGHTS),
    "headbump": (24, a_headbump, WEIGHTS + ("visitor",)),
    "greet": (24, a_greet, WEIGHTS + ("visitor",)),
    "bat": (12, a_bat, WEIGHTS + ("visitor",)),
    "beg": (24, a_beg, WEIGHTS),
    "bunnykick": (12, a_bunnykick, WEIGHTS),
    "cling": (12, a_cling, WEIGHTS),
    "stare": (48, a_stare, WEIGHTS + ("visitor",)),
    "spin": (12, a_spin, WEIGHTS),
    "zoom": (12, a_zoom, WEIGHTS + ("visitor",)),
    "pushpaw": (24, a_pushpaw, WEIGHTS),
    "dream": (48, a_dream, WEIGHTS),
    "sunbathe": (48, a_sunbathe, WEIGHTS),
    "swat": (12, a_swat, WEIGHTS),
    "carry": (12, a_carry, WEIGHTS),
    "scratchpost": (24, a_scratchpost, WEIGHTS),
    "tailup": (24, a_tailup, WEIGHTS + ("visitor",)),
    "bury": (24, a_bury, WEIGHTS + ("visitor",)),
    "lookaway": (48, a_lookaway, WEIGHTS + ("visitor",)),
    "pawlift": (24, a_pawlift, WEIGHTS + ("visitor",)),
    "lookback": (24, a_lookback, WEIGHTS + ("visitor",)),
    "sprawl": (48, a_sprawl, WEIGHTS + ("visitor",)),
    "sitback": (48, a_sitback, WEIGHTS + ("visitor",)),
    "climbdown": (12, a_climbdown, WEIGHTS),
    "wrapsit": (48, a_wrapsit, WEIGHTS + ("visitor",)),
    "flehmen": (24, a_flehmen, WEIGHTS),
    "oneeye": (48, a_oneeye, WEIGHTS),
    "dragtail": (12, a_dragtail, WEIGHTS + ("visitor",)),
    "scrollwatch": (32, a_scrollwatch, WEIGHTS),
    "highfive": (30, a_highfive, WEIGHTS),
    "tailchase": (32, a_tailchase, WEIGHTS),
    "tailcaught": (24, a_tailcaught, WEIGHTS),
    "nodoff": (48, a_nodoff, WEIGHTS),
    "blep": (24, a_blep, WEIGHTS),
    "humansit": (24, a_humansit, WEIGHTS),
    "paweyes": (32, a_paweyes, WEIGHTS),
    "arch": (24, a_arch, WEIGHTS),
    "liplick": (16, a_liplick, WEIGHTS),
    "pawshake": (24, a_pawshake, WEIGHTS),
    "earswivel": (32, a_earswivel, WEIGHTS),
    "headtilt": (24, a_headtilt, WEIGHTS),
    "taillash": (24, a_taillash, WEIGHTS),
    "dustmotes": (32, a_dustmotes, WEIGHTS),
    "wantout": (32, a_wantout, WEIGHTS),
    "basket": (15, a_basket, WEIGHTS),
    "toebeans": (24, a_toebeans, WEIGHTS),
    "wallrun": (12, a_wallrun, WEIGHTS),
    "backflip": (20, a_backflip, WEIGHTS),
    "bridge": (32, a_bridge, WEIGHTS),
    "tuckloaf": (32, a_tuckloaf, WEIGHTS),
    "mrrp": (16, a_mrrp, WEIGHTS),
    "lickcursor": (24, a_lickcursor, WEIGHTS),
    "peekedge": (32, a_peekedge, WEIGHTS),
    "yowl": (32, a_yowl, WEIGHTS),
    "dizzy": (32, a_dizzy, WEIGHTS),
    "lookup": (32, a_lookup, WEIGHTS),
    "headbob": (32, a_headbob, WEIGHTS),
    "flatears": (24, a_flatears, WEIGHTS),
    "hangpeek": (32, a_hangpeek, WEIGHTS),
    "clapjump": (20, a_clapjump, WEIGHTS),
    "drink": (24, a_drink, WEIGHTS),
    "qtailrun": (12, a_qtailrun, WEIGHTS),
    "airplane": (24, a_airplane, WEIGHTS),
    "hiccup": (16, a_hiccup, WEIGHTS),
    "sleeprun": (24, a_sleeprun, WEIGHTS),
    "draped": (32, a_draped, WEIGHTS),
    "earclean": (32, a_earclean, WEIGHTS),
    "toenibble": (24, a_toenibble, WEIGHTS),
    "flop": (20, a_flop, WEIGHTS),
    "airknead": (24, a_airknead, WEIGHTS),
    "squint": (24, a_squint, WEIGHTS),
    "sniff": (24, a_sniff, WEIGHTS),
    "freeze": (24, a_freeze, WEIGHTS),
    "wetsulk": (24, a_wetsulk, WEIGHTS),
    "shakeoff": (20, a_shakeoff, WEIGHTS),
    "chinlift": (24, a_chinlift, WEIGHTS),
    "crosseyed": (16, a_crosseyed, WEIGHTS),
    "tug": (24, a_tug, WEIGHTS),
    "sniffground": (24, a_sniffground, WEIGHTS),
    "snagged": (24, a_snagged, WEIGHTS),
    "rummage": (24, a_rummage, WEIGHTS),
    "wrestle": (24, a_wrestle, WEIGHTS),
    "sick": (24, a_sick_idle, ("sick",)),
    "vomit": (36, a_vomit, ("sick",)),
}


def render_props(out):
    """Poop prop (single frame)."""
    sc, cel, ink = setup_scene()
    m = cel_mat("poop", PAL["poop"])
    for i, (r, z, sx) in enumerate(((0.11, 0.06, 1.25), (0.085, 0.14, 1.15), (0.06, 0.205, 1.0))):
        o = sphere(f"P{i}", r, m, cel)
        o.location = (0, 0, z)
        o.scale = (sx, sx, 0.8)
    tip = cone("Ptip", 0.035, 0.07, m, cel)
    tip.location = (0.01, 0, 0.235)
    tip.rotation_euler = (0, math.radians(15), 0)
    sc.camera.data.ortho_scale = 0.8
    sc.camera.location = (0, -6, 0.32)
    sc.render.resolution_x = sc.render.resolution_y = 128
    sc.render.filepath = os.path.join(out, "props", "poop.png")
    bpy.ops.render.render(write_still=True)


def render_toy(out):
    """Toy mouse prop (single frame): lilac body, pink ears, string tail."""
    sc, cel, ink = setup_scene()
    body = sphere("TB", 0.10, cel_mat("toy", PAL["toy"]), cel)
    body.location = (0, 0, 0.075); body.scale = (1.35, 0.9, 0.8)
    nose = sphere("TN", 0.022, cel_mat("tnose", PAL["nose"]), cel, None, 12, 6)
    nose.location = (0.135, -0.01, 0.075)
    for i, y in enumerate((-0.05, 0.05)):
        e = sphere(f"TE{i}", 0.04, cel_mat(f"tear{i}", PAL["innerEar"]), cel, None, 16, 8)
        e.location = (0.06, y - 0.03, 0.15); e.scale = (0.5, 1, 1)
    eye = sphere("TEye", 0.012, flat_mat("teye", PAL["eye"]), ink, None, 8, 4)
    eye.location = (0.10, -0.075, 0.10)
    curve("TT", [(-0.13, 0, 0.06), (-0.20, -0.02, 0.10), (-0.26, -0.01, 0.06), (-0.31, 0, 0.09)],
          INK_W * 0.9, flat_mat("tt", PAL["line"]), ink)
    sc.camera.data.ortho_scale = 0.8
    sc.camera.location = (-0.06, -6, 0.32)
    sc.render.resolution_x = sc.render.resolution_y = 128
    sc.render.filepath = os.path.join(out, "props", "toy.png")
    bpy.ops.render.render(write_still=True)


def _prop_scene(res=128, ortho=0.8, cam_z=0.32):
    sc, cel, ink = setup_scene()
    sc.camera.data.ortho_scale = ortho
    sc.camera.location = (0, -6, cam_z)
    sc.render.resolution_x = sc.render.resolution_y = res
    return sc, cel, ink


def _cyl(name, r, depth, mat, coll, parent=None, segs=40, r2=None):
    def b(bm):
        bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=r, radius2=r if r2 is None else r2,
                              depth=depth)
    return mesh_obj(name, b, mat, coll, parent, smooth=False)     # smooth caps speckle in the cel ramp


def _cuboid(name, size, loc, mat, coll, parent=None):
    def b(bm):
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    o = mesh_obj(name, b, mat, coll, parent, smooth=False)
    o.location = loc
    return o


def _write_meta(out, name, meta):
    os.makedirs(os.path.join(out, "props"), exist_ok=True)
    json.dump(meta, open(os.path.join(out, "props", f"{name}.json"), "w"), indent=1)


def render_pen(out):
    """A pastel ballpoint pen lying on its side (knock-it-off prop), ~0.45 units long."""
    sc, cel, ink = _prop_scene()
    root = empty("Pen", cel)
    root.rotation_euler = (0, 0, math.radians(-12))               # a touch of 3/4
    body = _cyl("PenBody", 0.03, 0.34, cel_mat("pen", PAL["pen"]), cel, root)
    body.rotation_euler = (0, math.radians(90), 0); body.location = (-0.02, 0, 0.03)
    tip = _cyl("PenTip", 0.03, 0.08, cel_mat("penTip", PAL["penTip"]), cel, root, 24, r2=0.006)
    tip.rotation_euler = (0, math.radians(90), 0); tip.location = (0.19, 0, 0.03)
    cap = _cyl("PenCap", 0.033, 0.03, cel_mat("penTip2", PAL["penTip"]), cel, root, 24)
    cap.rotation_euler = (0, math.radians(90), 0); cap.location = (-0.205, 0, 0.03)
    clip = _cuboid("PenClip", (0.12, 0.012, 0.012), (-0.12, -0.01, 0.065), cel_mat("penTip3", PAL["penTip"]), cel, root)
    sc.render.filepath = os.path.join(out, "props", "pen.png")
    bpy.ops.render.render(write_still=True)


def render_mug(out):
    """A small pastel mug with a handle and coffee in it (knock-it-off prop), ~0.3 units tall."""
    sc, cel, ink = _prop_scene()
    root = empty("Mug", cel)
    root.rotation_euler = (math.radians(14), 0, 0)                # tipped to show the coffee
    root.location = (0, 0, 0.11 * math.sin(math.radians(14)))
    m = cel_mat("mug", PAL["mug"])
    body = _cyl("MugBody", 0.11, 0.26, m, cel, root)
    body.location = (0, 0, 0.13)
    coffee = _cyl("MugCoffee", 0.095, 0.01, cel_mat("coffee", PAL["mugCoffee"]), cel, root)
    coffee.location = (0, 0, 0.262)            # just above the rim cap, so it reads as coffee in the cup
    hd = bpy.data.curves.new("MugHandle", "CURVE"); hd.dimensions = "3D"
    sp = hd.splines.new("NURBS"); pts = [(0.10, 0, 0.20), (0.19, 0, 0.21), (0.20, 0, 0.10), (0.10, 0, 0.07)]
    sp.points.add(len(pts) - 1)
    for i, q in enumerate(pts): sp.points[i].co = (*q, 1)
    sp.order_u = 3; sp.use_endpoint_u = True
    hd.bevel_depth = 0.022; hd.bevel_resolution = 3
    h = link(bpy.data.objects.new("MugHandle", hd), cel, root); h.data.materials.append(m)
    sc.render.filepath = os.path.join(out, "props", "mug.png")
    bpy.ops.render.render(write_still=True)


BOX_W, BOX_D, BOX_H, BOX_TILT, BOX_WALL = 1.5, 0.9, 0.85, 14.0, 0.03
BOX_RES, BOX_ORTHO, BOX_CAM_Z = 384, 2.4, 0.98                    # 160 px per unit, like kici


def render_box(out):
    """An open cardboard box, front-on and tipped toward the camera so you can see in; flaps open.
    Writes props/box.json with its anchor and the front rim height (rimPt) for clipping her inside."""
    sc, cel, ink = _prop_scene(BOX_RES, BOX_ORTHO, BOX_CAM_Z)
    th = math.radians(BOX_TILT)
    raise_z = BOX_D / 2 * math.sin(th)
    root = empty("Box", cel)
    root.rotation_euler = (th, 0, 0)
    root.location = (0, 0, raise_z)
    out_m, in_m = cel_mat("box", PAL["box"]), cel_mat("boxIn", PAL["boxInside"])
    w, d, h, t = BOX_W, BOX_D, BOX_H, BOX_WALL
    _cuboid("BoxFloor", (w, d, t), (0, 0, t / 2), in_m, cel, root)
    _cuboid("BoxFront", (w, t, h), (0, -d / 2 + t / 2, h / 2), out_m, cel, root)
    _cuboid("BoxBack", (w, t, h), (0, d / 2 - t / 2, h / 2), in_m, cel, root)
    for sx in (-1, 1):
        _cuboid(f"BoxSide{sx}", (t, d, h), (sx * (w / 2 - t / 2), 0, h / 2), in_m, cel, root)
    # flaps: hinged on the top edges, folded open outward
    def flap(name, size, hinge, rot, offset, mat):
        piv = empty(name + "P", cel, root)
        piv.location = hinge
        piv.rotation_euler = rot
        _cuboid(name, size, offset, mat, cel, piv)
    fl = d * 0.48
    flap("FlapFront", (w * 0.98, t, fl), (0, -d / 2, h), (math.radians(150), 0, 0), (0, 0, fl / 2), out_m)
    flap("FlapBack", (w * 0.98, t, fl), (0, d / 2, h), (math.radians(20), 0, 0), (0, 0, fl / 2), out_m)
    for sx in (-1, 1):
        flap(f"FlapSide{sx}", (t, d * 0.95, w * 0.22), (sx * w / 2, 0, h), (0, math.radians(sx * 125), 0),
             (0, 0, w * 0.11), out_m)
    # a drawn crease/tape line on the front
    curve("BoxTape", [(-0.2, -d / 2 - 0.004, h * 0.99), (0.2, -d / 2 - 0.004, h * 0.99)], INK_W * 0.7,
          flat_mat("tape", PAL["line"]), ink, root, order=2)
    sc.render.filepath = os.path.join(out, "props", "box.png")
    bpy.ops.render.render(write_still=True)
    rim_z = raise_z + (-d / 2) * math.sin(th) + h * math.cos(th)          # front top edge after the tilt
    ground_v = (0 - (BOX_CAM_Z - BOX_ORTHO / 2)) / BOX_ORTHO
    _write_meta(out, "box", {"frameSize": BOX_RES, "anchor": [0.5, round(ground_v, 4)],
                             "rimPt": round(rim_z * 80, 1), "widthPt": round(w * 80, 1)})
    print(f"[kici] box: rim {rim_z * 80:.1f} pt above the ground", flush=True)


BALL_R = 0.1125                                        # 18 pt across
BALL_RES, BALL_ORTHO = 64, 0.4                         # 160 px per unit; camera centred on the ball


def _torus(name, major, minor, mat, coll, parent=None):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, major_segments=48, minor_segments=12)
    o = bpy.context.active_object
    o.name = name
    for c in list(o.users_collection):
        c.objects.unlink(o)
    coll.objects.link(o)
    if parent is not None:
        o.parent = parent
    o.data.materials.append(mat)
    return o


def render_ball(out):
    """A small pastel ball with one pink stripe band (so the app's spin reads). Straight-on, and the
    image is centred on the ball, so rotating the sprite about its centre rolls it. Writes props/ball.json."""
    sc, cel, ink = _prop_scene(BALL_RES, BALL_ORTHO, BALL_R)
    ball = sphere("Ball", BALL_R, cel_mat("ball", PAL["ball"]), cel)
    ball.location = (0, 0, BALL_R)
    band = _torus("BallBand", BALL_R * 0.9, BALL_R * 0.17, cel_mat("ballStripe", PAL["ballStripe"]), cel)
    band.location = (0, 0, BALL_R)
    band.rotation_euler = (0, math.radians(62), math.radians(-18))     # a tilted band: asymmetric as it turns
    sc.render.filepath = os.path.join(out, "props", "ball.png")
    bpy.ops.render.render(write_still=True)
    ground_v = (0 - (BALL_R - BALL_ORTHO / 2)) / BALL_ORTHO
    _write_meta(out, "ball", {"frameSize": BALL_RES, "anchor": [0.5, round(ground_v, 4)],
                              "radiusPt": round(BALL_R * 80, 1)})


POST_RES, POST_ORTHO, POST_CAM_Z = 384, 2.4, 0.98      # same camera as the box (160 px per unit)
POST_COL_R, POST_COL_H, POST_BASE = 0.08, 1.25, (0.6, 0.6, 0.08)


def render_post(out):
    """A scratching post: lilac base, sisal-wrapped column with darker wrap lines, cream cap, and a pink
    pom-pom on a string. The column's centre is the anchor. Writes props/post.json."""
    sc, cel, ink = _prop_scene(POST_RES, POST_ORTHO, POST_CAM_Z)
    root = empty("Post", cel)
    root.rotation_euler = (0, 0, math.radians(28))                     # a touch of 3/4; the column stays upright
    bw, bd, bh = POST_BASE
    tilt = empty("PostBaseTilt", cel, root)                            # only the base tips, to show its top
    tilt.rotation_euler = (math.radians(12), 0, 0)
    _cuboid("PostBase", (bw, bd, bh), (0, 0, bh / 2), cel_mat("post", PAL["post"]), cel, tilt)
    col = _cyl("PostCol", POST_COL_R, POST_COL_H, cel_mat("sisal", PAL["sisal"]), cel, root, 40)
    col.location = (0, 0, bh + POST_COL_H / 2)
    line = flat_mat("sisalLine", PAL["sisalLine"])
    for i in range(9):                                                 # slanted wrap lines
        z0 = bh + 0.09 + i * (POST_COL_H - 0.18) / 8
        pts = [((POST_COL_R + 0.002) * math.cos(a), (POST_COL_R + 0.002) * math.sin(a), z0 + 0.025 * math.sin(a))
               for a in [math.radians(d) for d in range(-200, 21, 20)]]
        curve(f"Wrap{i}", pts, INK_W * 0.45, line, ink, root)
    top = bh + POST_COL_H
    cap = _cyl("PostCap", POST_COL_R * 1.35, 0.05, cel_mat("postCap", PAL["postCap"]), cel, root, 40)
    cap.location = (0, 0, top + 0.025)
    sx, sz = POST_COL_R * 1.1, top + 0.02
    curve("PomString", [(sx, -0.03, sz), (sx + 0.05, -0.05, sz - 0.07), (sx + 0.06, -0.06, sz - 0.17)],
          INK_W * 0.45, flat_mat("pomString", PAL["line"]), ink, root)
    pom = sphere("Pom", 0.045, cel_mat("pom", PAL["ballStripe"]), cel, root, 24, 12)
    pom.location = (sx + 0.06, -0.06, sz - 0.21)
    sc.render.filepath = os.path.join(out, "props", "post.png")
    bpy.ops.render.render(write_still=True)
    ground_v = (0 - (POST_CAM_Z - POST_ORTHO / 2)) / POST_ORTHO
    _write_meta(out, "post", {"frameSize": POST_RES, "anchor": [0.5, round(ground_v, 4)],
                              "heightPt": round((top + 0.05) * 80, 1), "columnRadiusPt": round(POST_COL_R * 80, 1)})


# ---------------------------------------------------------------- rev 10: bowl, litter tray, bag, catnip, puddle
BOWL_SCALE, BOWL_TILT = 1.35, 14.0     # exactly the bowl drawn inside the "eat" animation, so they swap in place
BOWL_EAT_X = 0.47                      # where that bowl sits in "eat": this far in front of her anchor


def _render_bowl(out, name, full):
    sc, cel, ink = _prop_scene()
    bowl = mesh_obj("Bowl", Cat._bowl_geo, cel_mat("bowl", PAL["bowl"]), cel, None)
    bowl.rotation_euler = (math.radians(BOWL_TILT), 0, 0)
    bowl.scale = (BOWL_SCALE,) * 3
    if full:
        km = cel_mat("kibble", PAL["kibble"])
        spots = [(-0.09 + 0.036 * i, 0.03 * ((i * 7) % 3 - 1), 0.075 + 0.012 * (i % 2)) for i in range(6)]
        spots += [(-0.045, 0.0, 0.105), (0.0, -0.01, 0.112), (0.045, 0.01, 0.105)]         # heaped
        for i, co in enumerate(spots):
            k = sphere(f"Kib{i}", 0.032, km, cel, bowl, 12, 6)
            k.location = co
    sc.render.filepath = os.path.join(out, "props", f"{name}.png")
    bpy.ops.render.render(write_still=True)
    _write_meta(out, name, {"widthPt": round(0.175 * 2 * BOWL_SCALE * 80, 1),
                            "eatOffsetPt": round(BOWL_EAT_X * 80, 1)})


def render_bowl(out):
    """Her food bowl, empty: the same bowl, size and tip as in the "eat" animation. props/bowl.json gives
    widthPt and eatOffsetPt (stand her that far behind the bowl and the animation's bowl lands on it)."""
    _render_bowl(out, "bowl", False)


def render_bowlfull(out):
    """The same bowl heaped with kibble (same framing as "bowl")."""
    _render_bowl(out, "bowlfull", True)


LITTER_W, LITTER_D, LITTER_H, LITTER_TILT = 0.55, 0.36, 0.12, 24.0


def _render_litter(out, name, used):
    sc, cel, ink = _prop_scene()
    th = math.radians(LITTER_TILT)
    w, d, h, t = LITTER_W, LITTER_D, LITTER_H, 0.03
    sand_z = h * 0.72
    root = empty("Litter", cel)
    root.rotation_euler = (th, 0, 0)                      # tipped toward the camera to show the litter
    root.location = (0, 0, d / 2 * math.sin(th))

    def geo(bm):                                          # one mesh (a box with a sunken top), so the ink
        bmesh.ops.create_cube(bm, size=1.0)               # only draws its outline and the rim
        bmesh.ops.scale(bm, vec=(w, d, h), verts=bm.verts)
        bmesh.ops.translate(bm, vec=(0, 0, h / 2), verts=bm.verts)
        bm.faces.ensure_lookup_table()
        top = max(bm.faces, key=lambda fc: fc.calc_center_median().z)
        res = bmesh.ops.inset_region(bm, faces=[top], thickness=t, depth=0.0)
        bmesh.ops.translate(bm, vec=(0, 0, sand_z - h), verts=top.verts)
        top.material_index = 1
    tray = mesh_obj("LitTray", geo, cel_mat("litterTray", PAL["litterTray"]), cel, root, smooth=False)
    tray.data.materials.append(cel_mat("litterSand", PAL["litterSand"]))
    if used:
        pm = cel_mat("lump", PAL["poop"])
        for i, (x, y, r) in enumerate(((0.10, -0.03, 0.042), (-0.11, 0.04, 0.034))):
            lump = sphere(f"Lump{i}", r, pm, cel, root, 16, 8)
            lump.location = (x, y, sand_z + r * 0.5)
            lump.scale = (1.25, 1.0, 0.8)
    sc.render.filepath = os.path.join(out, "props", f"{name}.png")
    bpy.ops.render.render(write_still=True)
    _write_meta(out, name, {"widthPt": round(w * 80, 1),
                            "heightPt": round((d * math.sin(th) + h * math.cos(th)) * 80, 1)})


def render_litter(out):
    """A small low litter tray with clean litter (unobtrusive: about 44 pt wide, 17 pt tall)."""
    _render_litter(out, "litter", False)


def render_litterused(out):
    """The same tray with a couple of lumps in it (same framing as "litter")."""
    _render_litter(out, "litterused", True)


BAG_L, BAG_H, BAG_D, BAG_YAW = 1.00, 0.72, 0.50, -40.0       # lying on its side, mouth toward +X


def _open_box(name, size, loc, mat, coll, parent, sag=0.0, flare=0.0):
    """A box with its +X face missing (one mesh, so the ink draws outline and lip only). `sag` drops
    the top edge of the mouth, `flare` widens the mouth a little: crumpled paper."""
    def geo(bm):
        bmesh.ops.create_cube(bm, size=1.0)
        bm.faces.ensure_lookup_table()
        face = max(bm.faces, key=lambda fc: fc.calc_center_median().x)
        bmesh.ops.delete(bm, geom=[face], context="FACES_ONLY")
        bmesh.ops.scale(bm, vec=size, verts=bm.verts)
        for v in bm.verts:
            if v.co.x > 0:
                v.co.y *= 1 + flare
                if v.co.z > 0:
                    v.co.z -= sag
    o = mesh_obj(name, geo, mat, coll, parent, smooth=False)
    o.location = loc
    return o


def render_bag(out):
    """A brown paper grocery bag lying on its side, mouth open toward +X (turned toward the camera so
    you see into it). Big enough for her to hide in. Writes props/bag.json: mouthPt (x from the anchor
    to the middle of the mouth), heightPt, lengthPt."""
    sc, cel, ink = _prop_scene(BOX_RES, BOX_ORTHO, BOX_CAM_Z)
    yaw = math.radians(BAG_YAW)
    root = empty("Bag", cel)
    root.rotation_euler = (0, 0, yaw)
    L, H, D = BAG_L, BAG_H, BAG_D
    _open_box("BagOut", (L, D, H), (0, 0, H / 2), cel_mat("bag", PAL["bag"]), cel, root, sag=0.05, flare=0.06)
    _open_box("BagIn", (L - 0.03, D - 0.03, H - 0.03), (0.012, 0, H / 2), cel_mat("bagIn", PAL["bagInside"]),
              cel, root, sag=0.05, flare=0.06)
    line = flat_mat("bagLine", PAL["line"])
    y = -D / 2 - 0.006
    # creases on the near side: the folded bottom of the bag, and one long wrinkle
    curve("BagFold", [(-L / 2 + 0.12, y, 0.03), (-L / 2 + 0.12, y, H - 0.03)], INK_W * 0.6, line, ink, root, order=2)
    curve("BagCrease", [(-L / 2 + 0.12, y, H * 0.48), (-0.02, y, H * 0.60), (L / 2 - 0.12, y - 0.01, H * 0.50)],
          INK_W * 0.5, line, ink, root, order=3)
    # a twine handle flopped out of the mouth, and a second wrinkle: it should read as a shopping bag
    curve("BagHandle", [(L / 2 - 0.01, y, H * 0.64), (L / 2 + 0.13, y - 0.01, H * 0.70),
                        (L / 2 + 0.15, y - 0.01, H * 0.34), (L / 2 - 0.01, y, H * 0.36)], INK_W * 0.7, line, ink, root,
          order=3)
    curve("BagCrease2", [(-0.10, y, H * 0.22), (0.12, y, H * 0.28), (L / 2 - 0.06, y - 0.01, H * 0.20)],
          INK_W * 0.45, line, ink, root, order=3)
    sc.render.filepath = os.path.join(out, "props", "bag.png")
    bpy.ops.render.render(write_still=True)
    ground_v = (0 - (BOX_CAM_Z - BOX_ORTHO / 2)) / BOX_ORTHO
    _write_meta(out, "bag", {"frameSize": BOX_RES, "anchor": [0.5, round(ground_v, 4)],
                             "mouthPt": round(L / 2 * math.cos(yaw) * 80, 1), "heightPt": round(H * 80, 1),
                             "lengthPt": round((L * math.cos(yaw) + D * abs(math.sin(yaw))) * 80, 1)})


def render_catnip(out):
    """A small catnip toy: a little green stuffed fish with a stitched eye and a sprig of catnip."""
    sc, cel, ink = _prop_scene()
    m = cel_mat("catnipToy", PAL["catnipToy"])
    leaf = cel_mat("catnipLeaf", PAL["catnipLeaf"])
    line = flat_mat("cnLine", PAL["line"])
    body = sphere("CNBody", 0.068, m, cel)
    body.location = (0.015, 0, 0.058); body.scale = (1.35, 0.8, 0.82)
    fin = cone("CNFin", 0.052, 0.075, m, cel)                         # tail fin: apex at the body
    fin.location = (-0.135, 0, 0.058); fin.rotation_euler = (0, math.radians(90), 0); fin.scale = (1, 0.45, 1)
    for i, (dx, dz) in enumerate(((0.010, 0.010), (0.010, -0.010))):  # a stitched "x" eye
        curve(f"CNEye{i}", [(0.066 - dx, -0.06, 0.068 - dz), (0.066 + dx, -0.06, 0.068 + dz)], INK_W * 0.32, line,
              ink, order=2)
    curve("CNStem", [(0.0, -0.01, 0.10), (0.008, -0.01, 0.14), (0.02, -0.01, 0.175)], INK_W * 0.45, line, ink)
    for i, (x, z, rot) in enumerate(((0.062, 0.168, -32), (-0.022, 0.178, 32))):       # two leaves, no outline
        lf = sphere(f"CNLeaf{i}", 0.040, leaf, ink, None, 16, 8)
        lf.location = (x, -0.012, z); lf.scale = (1.35, 0.5, 0.62); lf.rotation_euler = (0, math.radians(rot), 0)
    sc.render.filepath = os.path.join(out, "props", "catnip.png")
    bpy.ops.render.render(write_still=True)


def render_puddle(out):
    """A small unpleasant puddle, flat on the floor (tipped toward the camera so it reads)."""
    sc, cel, ink = _prop_scene()
    m = cel_mat("puddle", PAL["vomit"])
    th = math.radians(24)
    root = empty("Puddle", cel)
    root.rotation_euler = (th, 0, 0)
    root.location = (0, 0, 0.09 * math.sin(th))
    for i, (x, y, r, sx) in enumerate(((0.0, 0.0, 0.10, 1.45), (0.12, -0.045, 0.05, 1.3), (-0.13, 0.03, 0.04, 1.2))):
        b = sphere(f"Pud{i}", r, m, cel, root, 24, 12)
        b.location = (x, y, r * 0.17)
        b.scale = (sx, 0.9, 0.17)
    sc.render.filepath = os.path.join(out, "props", "puddle.png")
    bpy.ops.render.render(write_still=True)


MIRROR_RES, MIRROR_ORTHO, MIRROR_CAM_Z = 384, 2.4, 0.98    # the post's camera: 160 px per unit, same anchor
MIRROR_OUTER = (0.62, 0.98)          # frame width, height
MIRROR_BORDER = 0.06
MIRROR_BOTTOM = 0.12                 # the frame stands this high on its feet


def render_mirror(out):
    """A small standing floor mirror: a lilac frame on a cream stand, square to the camera so the glass is a
    clean rectangle (the app draws her reflection into it). Writes props/mirror.json with the glass rect."""
    sc, cel, ink = _prop_scene(MIRROR_RES, MIRROR_ORTHO, MIRROR_CAM_Z)
    root = empty("Mirror", cel)
    fm = cel_mat("mirrorFrame", PAL["post"])
    cream = cel_mat("mirrorStand", PAL["postCap"])
    W, H = MIRROR_OUTER
    b, z0 = MIRROR_BORDER, MIRROR_BOTTOM
    # stand: a low plinth and two little feet
    _cuboid("MirBase", (W * 0.92, 0.26, 0.05), (0, 0.04, 0.025), cream, cel, root)
    for sx in (-1, 1):
        _cuboid(f"MirFoot{sx}", (0.07, 0.07, z0 - 0.05 + 0.02), (sx * (W / 2 - 0.08), 0.0, 0.05 + (z0 - 0.05) / 2),
                cream, cel, root)
    # the frame: one board (a clean outer outline), the glass a pane just in front of it (a clean inner one)
    _cuboid("MirFrame", (W, 0.07, H), (0, 0, z0 + H / 2), fm, cel, root)
    gw, gh = W - 2 * b, H - 2 * b
    _cuboid("MirGlass", (gw, 0.006, gh), (0, -0.04, z0 + H / 2), flat_mat("mirrorGlass", "#C9D6E3"), cel, root)
    # a soft diagonal sheen: no ink (the Ink collection isn't outlined), kept well inside the pane
    sheen = flat_mat("mirrorSheen", "#E2EBF4")
    for i, (off, wd, ln) in enumerate(((-0.07, 0.075, 0.42), (0.05, 0.03, 0.34))):
        s = _cuboid(f"MirSheen{i}", (wd, 0.002, ln), (off, -0.045, z0 + H / 2 + 0.05), sheen, ink, root)
        s.rotation_euler = (0, math.radians(-30), 0)
    sc.render.filepath = os.path.join(out, "props", "mirror.png")
    bpy.ops.render.render(write_still=True)
    ppu = MIRROR_RES / MIRROR_ORTHO
    view_bottom = MIRROR_CAM_Z - MIRROR_ORTHO / 2
    gx = MIRROR_RES / 2 - gw / 2 * ppu
    gy_bl = (z0 + b - view_bottom) * ppu                                 # from the bottom-left
    gh_px, gw_px = gh * ppu, gw * ppu
    _write_meta(out, "mirror", {"frameSize": MIRROR_RES, "anchor": [0.5, round((0 - view_bottom) / MIRROR_ORTHO, 4)],
                                "heightPt": round((z0 + H) * 80, 1), "widthPt": round(W * 80, 1),
                                "glassPx": {"x": round(gx, 1), "yFromBottom": round(gy_bl, 1),
                                            "yFromTop": round(MIRROR_RES - gy_bl - gh_px, 1),
                                            "w": round(gw_px, 1), "h": round(gh_px, 1)},
                                "glassPt": {"x": round(-gw / 2 * 80, 1), "y": round((z0 + b) * 80, 1),
                                            "w": round(gw * 80, 1), "h": round(gh * 80, 1),
                                            "note": "relative to the anchor (ground under the mirror's centre)"}})


# ---------------------------------------------------------------- rev 16: the basket menu's props
# All at the cat's scale: 80 pt (160 px) per world unit. The app (Sources/kici/BasketMenu.swift) stretches
# each prop over a layer of a fixed size, so each renders at exactly that layer's size @2x.
HOOKARM_PT = (104, 44)          # BasketRig's arm layer: hook at (6, 20) pt from its bottom-left
HOOK_PT = (6.0, 20.0)
BASKET_PT = (120, 96)           # BasketRig's basket layers (back and front share one canvas)
BASKET_TILT = 14.0              # camera looks down this much, so the rim is an ellipse and the inside shows
BOARD_PT = (256, 192)           # 9-slice board: 28 pt caps on every side
PPU = 160.0                     # px per world unit (= 80 pt)


def _scene_wh(w_pt, h_pt, centre, tilt=0.0):
    """A prop camera framing w x h pt (@2x px) with `centre` (x, z in units) in the middle of the frame;
    `tilt` degrees looking down."""
    sc, cel, ink = setup_scene()
    sc.render.resolution_x, sc.render.resolution_y = int(w_pt * 2), int(h_pt * 2)
    cam = sc.camera
    cam.data.ortho_scale = max(w_pt, h_pt) * 2 / PPU
    a = math.radians(90 - tilt)
    up = Vector((0, math.cos(a), math.sin(a)))
    view = Vector((0, math.sin(a), -math.cos(a)))
    c = Vector((centre[0], 0, 0)) + up * centre[1]
    cam.location = c - view * 6
    cam.rotation_euler = (a, 0, 0)
    return sc, cel, ink, up


def _rrect(name, w, h, r, depth, mat, coll, loc=(0, 0, 0), segs=8, parent=None):
    """A rounded rectangle in the XZ plane (facing the camera), `depth` thick toward +Y."""
    def b(bm):
        pts = []
        for cx, cz, a0 in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90),
                           (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
            for i in range(segs + 1):
                a = math.radians(a0 + 90 * i / segs)
                pts.append((cx + r * math.cos(a), 0, cz + r * math.sin(a)))
        f = bm.faces.new([bm.verts.new(p) for p in pts])
        ext = bmesh.ops.extrude_face_region(bm, geom=[f])
        bmesh.ops.translate(bm, verts=[e for e in ext["geom"] if isinstance(e, bmesh.types.BMVert)], vec=(0, depth, 0))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = mesh_obj(name, b, mat, coll, parent, smooth=False)
    o.location = loc
    return o


def _keep_half(obj, front):
    """Cut a mesh at y = 0 and keep the half toward the camera (front) or away from it."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, 0),
                           plane_no=(0, 1, 0), clear_outer=front, clear_inner=not front)
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def render_hookarm(out):
    """The bracket the basket hangs from: a wooden arm out from the right edge of the screen (a lilac wall
    plate and a diagonal brace at that end), a lilac knob at its tip and a small lilac hook under the knob.
    Frame = the app's arm layer (104 x 44 pt); the screen edge is 80 pt in, the last 24 pt are off screen.
    The hook's cradle (where the rope hangs) is at HOOK_PT."""
    W, H = HOOKARM_PT
    sc, cel, ink, _ = _scene_wh(W, H, (W / 160, H / 160))
    wood = cel_mat("armWood", PAL["kioskWood"])
    trim = cel_mat("armTrim", PAL["kioskTrim"])
    u = 1 / 80                                                          # one point, in units
    _cuboid("ArmBeam", (1.26, 0.08, 0.085), (0.125 + 0.63, 0, 0.40), wood, cel)
    _cuboid("ArmPlate", (0.09, 0.10, 0.46), (0.955, 0.02, 0.30), trim, cel)
    br = _cuboid("ArmBrace", (0.45, 0.06, 0.05), (0.735, 0.0, 0.245), wood, cel)
    br.rotation_euler = (0, math.radians(34), 0)
    knob = sphere("ArmKnob", 0.045, trim, cel)
    knob.location = (0.125, -0.01, 0.40)
    hx, hz = HOOK_PT[0] * u, HOOK_PT[1] * u
    curve("ArmHook", [(0.112, -0.02, 0.37), (0.112, -0.02, 0.29), (0.104, -0.02, hz - 0.012), (hx, -0.02, hz - 0.024),
                      (hx - 0.030, -0.02, hz - 0.008), (hx - 0.030, -0.02, hz + 0.022)], 0.028, trim, cel, order=3)
    sc.render.filepath = os.path.join(out, "props", "hookarm.png")
    bpy.ops.render.render(write_still=True)
    _write_meta(out, "hookarm", {"frameSize": W * 2, "anchor": [round(HOOK_PT[0] / W, 4), round(HOOK_PT[1] / H, 4)],
                                 "sizePt": [W, H], "hookPt": list(HOOK_PT), "screenEdgePt": 80,
                                 "note": "anchor = the hook's cradle, where the rope hangs"})


def _basket_parts(cel, ink, front):
    """One basket, cut down the middle: the front half (outer wall, weave, rim) or the back half (the
    inside of the far wall, the far rim, a lilac cushion and the arched handle)."""
    wick = cel_mat("wicker", PAL["sisal"])
    inside = flat_mat("wickerIn", PAL["box"][1])
    weave = flat_mat("weave", PAL["sisalLine"])
    rim = cel_mat("rim", PAL["box"], 0.2)
    # (v = z cos(tilt) + y sin(tilt) on screen) bottom front at 4 pt, front lip at 38 pt (her shoulders show
    # over it: her paws, the app's seat, are at 19.2 pt), the far rim at ~60 pt, the handle's top at 90 pt
    z0, h, r0, r1 = 0.151, 0.478, 0.40, 0.56
    zt = z0 + h

    def wall(name, rb, rt, mat, coll):
        def b(bm):
            bmesh.ops.create_cone(bm, cap_ends=False, segments=64, radius1=rb, radius2=rt, depth=h)
            bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0, z0 + h / 2))
        return mesh_obj(name, b, mat, coll, smooth=True)

    if front:
        _keep_half(wall("BasketWall", r0, r1, wick, cel), True)
        for i, k in enumerate((0.18, 0.40, 0.62, 0.84)):                 # the weave: rows...
            rr = r0 + (r1 - r0) * k + 0.004
            ring = _torus(f"Weave{i}", rr, 0.006, weave, ink)
            ring.location = (0, 0, z0 + h * k)
            _keep_half(ring, True)
        for i in range(19):                                              # ...and stakes
            a = math.radians(-90 + (i - 9) * 9.5)                        # across the front, 9.5 degrees apart
            p0 = (math.cos(a) * (r0 + 0.006), math.sin(a) * (r0 + 0.006), z0 + 0.02)
            p1 = (math.cos(a) * (r1 + 0.006), math.sin(a) * (r1 + 0.006), zt - 0.03)
            if p0[1] < -0.02:
                curve(f"Stake{i}", [p0, p1], 0.011, weave, ink, order=2)
        rm = _torus("RimFront", r1, 0.035, rim, cel)
        rm.location = (0, 0, zt)
        _keep_half(rm, True)
    else:
        # (tucked inside the rim's tube: poking through it breaks the rim's outline into dashes)
        _keep_half(wall("BasketInside", r0 * 0.985, r1 - 0.045, inside, cel), False)
        floor = disc("BasketFloor", r0 * 0.985, inside, cel)
        floor.location = (0, 0, z0 + 0.01)
        rm = _torus("RimBack", r1, 0.035, rim, cel)
        rm.location = (0, 0, zt)
        _keep_half(rm, False)
        cush = sphere("Cushion", 1.0, cel_mat("cushion", PAL["toy"]), cel)
        cush.scale = (0.51, 0.47, 0.08)
        cush.location = (0, 0.02, zt - 0.09)
        rise = 1.125 / math.cos(math.radians(BASKET_TILT)) - zt         # handle top at 90 pt from the bottom
        pts = [(r1 * math.cos(math.pi * i / 8), 0.0, zt + rise * math.sin(math.pi * i / 8)) for i in range(9)]
        curve("Handle", pts, 0.07, wick, cel, order=3)
        for i in range(1, 8):                                            # a wrap of cane round the handle
            a = math.pi * i / 8
            c = Vector((r1 * math.cos(a), -0.036, zt + rise * math.sin(a)))
            tng = Vector((-math.sin(a) * r1, 0, rise * math.cos(a))).normalized()
            nrm = Vector((-tng.z, 0, tng.x))
            curve(f"Wrap{i}", [tuple(c - nrm * 0.03 + tng * 0.012), tuple(c + nrm * 0.03 - tng * 0.012)],
                  0.008, weave, ink, order=2)


def render_basketprops(out):
    """The basket, as two props on one canvas (120 x 96 pt, registered): basketback (the inside, the far
    rim, the cushion and the handle: behind her) and basketfront (the front wall: in front of her)."""
    W, H = BASKET_PT
    for name, front in (("basketback", False), ("basketfront", True)):
        sc, cel, ink, up = _scene_wh(W, H, (0, H / 160), tilt=BASKET_TILT)
        _basket_parts(cel, ink, front)
        sc.render.filepath = os.path.join(out, "props", f"{name}.png")
        bpy.ops.render.render(write_still=True)
        _write_meta(out, name, {"frameSize": W * 2, "anchor": [0.5, 0.5], "sizePt": [W, H],
                                "handleTopPt": [0, H / 2 - 6], "seatPt": [0, round(-H * 0.30, 1)],
                                "frontLipPt": 38, "note": "anchor = the canvas centre; points relative to it. "
                                "The rope ties to handleTopPt; her paws (her sprite's anchor) go at seatPt."})


def render_board(out):
    """A wooden signboard for 9-slice stretching (256 x 192 pt, 28 pt caps): warm pastel wood, rounded
    corners, a pale top edge and a darker bottom edge (both inside the caps, so they only stretch along
    their length), two lilac nails in the top corners and a few grain ticks in two corners. Nothing in
    the middle, so it can stretch any way."""
    W, H = BOARD_PT
    sc, cel, ink, _ = _scene_wh(W, H, (0, 0))
    u = 1 / 80
    m = 6 * u                                                           # room for the ink line
    bw, bh = W * u - 2 * m, H * u - 2 * m
    _rrect("Board", bw, bh, 16 * u, 0.06, flat_mat("boardWood", PAL["kioskWood"][1]), cel)
    _rrect("BoardTop", bw - 8 * u, 9 * u, 4.5 * u, 0.002, flat_mat("boardLight", PAL["kioskWood"][0]), ink,
           loc=(0, -0.004, bh / 2 - 4 * u - 4.5 * u))
    _rrect("BoardBottom", bw - 8 * u, 7 * u, 3.5 * u, 0.002, flat_mat("boardShade", "#DDBB91"), ink,
           loc=(0, -0.004, -bh / 2 + 4 * u + 3.5 * u))
    nail = cel_mat("nail", PAL["kioskTrim"], 0.2)
    for sx in (-1, 1):
        n = sphere(f"Nail{sx}", 4 * u, nail, cel)
        n.scale = (1, 0.4, 1)
        n.location = (sx * (W / 2 - 20) * u, -0.03, (H / 2 - 19) * u)
    grain = flat_mat("grain", "#C9A57A")
    for i, (x0, z0, x1, z1) in enumerate(((-W / 2 + 12, -H / 2 + 15, -W / 2 + 24, -H / 2 + 13),
                                          (-W / 2 + 14, -H / 2 + 20, -W / 2 + 22, -H / 2 + 19),
                                          (W / 2 - 25, H / 2 - 9, W / 2 - 13, H / 2 - 11))):
        curve(f"Grain{i}", [(x0 * u, -0.004, z0 * u), ((x0 + x1) / 2 * u, -0.004, (z0 + z1) / 2 * u + 0.4 * u),
                            (x1 * u, -0.004, z1 * u)], 1.4 * u, grain, ink, order=3)
    sc.render.filepath = os.path.join(out, "props", "board.png")
    bpy.ops.render.render(write_still=True)
    _write_meta(out, "board", {"frameSize": W * 2, "anchor": [0.5, 0.5], "sizePt": [W, H], "capInsetsPt": 28,
                               "note": "9-slice: stretch with 28 pt caps on every side"})


PROPS = {"poop": render_props, "toy": render_toy, "pen": render_pen, "mug": render_mug, "box": render_box,
         "ball": render_ball, "post": render_post, "bowl": render_bowl, "bowlfull": render_bowlfull,
         "litter": render_litter, "litterused": render_litterused, "bag": render_bag, "catnip": render_catnip,
         "puddle": render_puddle, "mirror": render_mirror, "hookarm": render_hookarm,
         "basketprops": render_basketprops, "board": render_board}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[0] if argv else os.environ.get("KICI_RENDERS", "build/renders")
    only = argv[1].split(",") if len(argv) > 1 and argv[1] != "all" else list(ANIMS) + ["props"]
    vonly = argv[2].split(",") if len(argv) > 2 and argv[2] != "all" else None
    max_frames = None
    if "--frames" in argv:
        max_frames = int(argv[argv.index("--frames") + 1])
    for name, fn in PROPS.items():
        if "props" in only or name in only:
            fn(out)
    variants = sorted({v for a in only if a in ANIMS for v in ANIMS[a][2]})
    for v in variants:
        if vonly and v not in vonly:
            continue
        sc, cel, ink = setup_scene()
        cat = Cat(v, cel, ink)
        for name in only:
            if name not in ANIMS or v not in ANIMS[name][2]:
                continue
            n, fn, _ = ANIMS[name]
            frames = range(n) if max_frames is None else range(0, n, max(1, n // max_frames))
            for f in frames:
                cat.pose(fn(f / n, f))
                sc.render.filepath = os.path.join(out, f"{name}_{v}", f"{f:03d}.png")
                bpy.ops.render.render(write_still=True)
            print(f"[kici] rendered {name}_{v}: {n} frames", flush=True)


if __name__ == "__main__":
    main()
