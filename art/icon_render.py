"""App icon art: kici peeking over the top edge of a window, facing the viewer.

blender -b -P art/icon_render.py -- OUT.png        (1024 px, transparent; art/make_icon.py composites it)
Reuses the cat, materials and ink setup from kici_render.py.
"""
import bpy, bmesh, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kici_render as K

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "build/icon_art.png"
RES = 1024
LEDGE = 0.40          # window top edge height
WIN_Y = -0.70         # window plane, in front of the whole cat
RZ = 0.12             # how far her head rises above the ledge line

sc, cel, ink = K.setup_scene()
sc.render.resolution_x = sc.render.resolution_y = RES
sc.render.line_thickness_mode = "ABSOLUTE"
sty = sc.view_layers[0].freestyle_settings.linesets[0].linestyle
sty.thickness = 14
sc.cycles.samples = 32
cam = sc.camera
cam.data.ortho_scale = 1.55
cam.location = (0, -6, 0.58)

cat = K.Cat("normal", cel, ink)
P = K.base_stand(
    root=(0, 0, 0.0), yaw=-90, face=0, head=(-4, 0, 7), eyes="open", ears="up", mouth="smile", look=(0, 0.15),
    chest=(0.14, 0, 0.30), hip=(-0.12, 0, 0.29), neck=(0.20, 0, 0.36),
    legs={   # front paws hooked over the window's top edge; hind legs out of sight
        "FN": ((0.16, -0.12, 0.24), (0.70, -0.25, LEDGE + 0.03 - RZ)),
        "FF": ((0.16, 0.12, 0.24), (0.70, 0.25, LEDGE + 0.03 - RZ)),
        "BN": ((-0.12, -0.09, 0.27), (-0.12, -0.10, 0.06)),
        "BF": ((-0.12, 0.09, 0.27), (-0.12, 0.10, 0.06)),
    },
    tail=K.tail_pts((-0.27, 0.03, 0.34), 120, -40, length=0.40))
cat.pose(P)
cat.root.location = (0, 0.02, RZ)


def box(name, x0, x1, z0, z1, y0, y1, mat, coll):
    def b(bm):
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(x1 - x0, y1 - y0, z1 - z0), verts=bm.verts)
        bmesh.ops.translate(bm, vec=((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), verts=bm.verts)
    return K.mesh_obj(name, b, mat, coll, smooth=False)


win = K.cel_mat("win", ["#FFFDF8", "#F1E9DD"])
bar = K.cel_mat("bar", K.PAL["bowl"])
box("Window", -0.62, 0.62, -0.5, LEDGE - 0.11, WIN_Y, WIN_Y + 0.04, win, cel)
box("TitleBar", -0.62, 0.62, LEDGE - 0.11, LEDGE, WIN_Y, WIN_Y + 0.04, bar, cel)
for i, hexc in enumerate(("#FFB8A6", "#FFE08A", "#B8E2C8")):   # three pastel title-bar dots
    d = K.sphere(f"Dot{i}", 0.022, K.flat_mat(f"dot{i}", hexc), cel, None, 16, 8)
    d.location = (-0.54 + i * 0.07, WIN_Y - 0.02, LEDGE - 0.055)
    d.scale = (1, 0.3, 1)

sc.render.filepath = OUT
bpy.ops.render.render(write_still=True)
print("[icon] wrote", OUT)
