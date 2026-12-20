"""The robot vacuum: a low cream disc with a lilac lid, a dark skirt and bumper, a sensor dome, a
blinking mint LED and a spinning side brush. Same cel + ink look as kici. Generic: no brand, no logo.

blender -b -P art/vacuum_render.py -- OUT_DIR [--frames N]
Writes OUT_DIR/vacuum_drive/NNN.png at 128 px (@2x of 64 pt), same camera as the mice (ortho 0.8 centred
at z 0.30, so 80 pt per unit like kici). The vacuum faces +X; the floor is z = 0; its lid top is TOP_Z.
"""
import bpy, bmesh, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kici_render as K

RES, ORTHO, CAM_Z = 128, 0.8, 0.30
R = 0.27                 # body radius (~43 pt across: a robot vacuum is a bit shorter than a cat is long)
H = 0.085                # body height above the skirt
LIFT = 0.018             # wheels: the body floats this far off the floor
TILT = 16                # tipped toward the camera so the lid reads as an ellipse
RAISE = R * math.sin(math.radians(TILT))     # tipping drops the near rim: lift it back onto the floor
# lid centre after the tilt: where kici sits. Keep in sync with VacuumDirector.Tuning.seatHeight (pt = z * 80)
TOP_Z = RAISE + (LIFT + H + 0.007) * math.cos(math.radians(TILT))
FRAMES = 8


def cylinder(name, r, depth, mat, coll, parent, segs=48):
    def b(bm):
        bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=r, radius2=r, depth=depth)
    return K.mesh_obj(name, b, mat, coll, parent, smooth=False)   # smooth caps speckle in the cel ramp


def build(cel, ink):
    M = {k: K.cel_mat(k, K.PAL[k]) for k in ("vacuum", "vacuumTop", "vacuumTrim")}
    led_on = K.flat_mat("ledOn", K.PAL["vacuumLed"])
    led_off = K.flat_mat("ledOff", K.PAL["vacuumTrim"][1])
    line = K.flat_mat("vline", K.PAL["line"])
    root = K.empty("VRoot", cel)
    root.rotation_euler = (math.radians(TILT), 0, 0)
    root.location = (0, 0, RAISE)
    body = cylinder("VBody", R, H, M["vacuum"], cel, root)
    body.location = (0, 0, LIFT + H / 2)
    skirt = cylinder("VSkirt", R * 1.01, 0.022, M["vacuumTrim"], cel, root)
    skirt.location = (0, 0, LIFT + 0.011)
    # front bumper: a dark band wrapping the front half
    bump = cylinder("VBump", R * 1.025, H * 0.55, M["vacuumTrim"], cel, root)
    bump.location = (0, 0, LIFT + H * 0.42)
    cut = cylinder("VBumpCut", R * 1.2, H, M["vacuumTrim"], cel, root)
    cut.location = (-R * 1.2 + 0.02, 0, LIFT + H * 0.42)
    mod = bump.modifiers.new("cut", "BOOLEAN"); mod.object = cut; mod.operation = "DIFFERENCE"
    cut.hide_render = True
    lid = cylinder("VLid", R * 0.78, 0.014, M["vacuumTop"], cel, root)
    lid.location = (-0.02, 0, LIFT + H + 0.004)
    dome = K.sphere("VDome", 0.055, M["vacuumTrim"], cel, root, 24, 12)
    dome.location = (0.13, 0, LIFT + H + 0.004); dome.scale = (1, 1, 0.55)
    leds = []
    for i, m in enumerate((led_on, led_off)):
        l = K.sphere(f"VLed{i}", 0.016, m, ink, root, 12, 6)
        l.location = (0.05, -0.05, LIFT + H + 0.012)
        leds.append(l)
    # side brush (near side, front): three bristles that spin
    hub = K.empty("VBrush", cel, root)
    hub.location = (R * 0.72, -R * 0.62, 0.012)
    for k in range(3):
        a = math.tau * k / 3
        K.curve(f"VBr{k}", [(0, 0, 0), (0.05 * math.cos(a), 0.05 * math.sin(a), -0.004),
                            (0.085 * math.cos(a + 0.35), 0.085 * math.sin(a + 0.35), -0.006)],
                K.INK_W * 0.55, line, ink, hub)
    # wheel peeking under the skirt
    wheel = cylinder("VWheel", 0.03, 0.02, M["vacuumTrim"], cel, root, 24)
    wheel.rotation_euler = (math.radians(90), 0, 0)
    wheel.location = (-0.02, -R * 0.8, 0.03)
    return hub, leds


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[0] if argv else os.environ.get("KICI_RENDERS", "build/renders")
    n = FRAMES
    if "--frames" in argv:
        n = int(argv[argv.index("--frames") + 1])
    sc, cel, ink = K.setup_scene()
    sc.render.resolution_x = sc.render.resolution_y = RES
    sc.camera.data.ortho_scale = ORTHO
    sc.camera.location = (0, -6, CAM_Z)
    hub, leds = build(cel, ink)
    for f in range(n):
        t = f / n
        hub.rotation_euler = (0, 0, -math.tau * t * 2)          # two turns per loop
        on = t < 0.5
        leds[0].hide_render = not on
        leds[1].hide_render = on
        sc.render.filepath = os.path.join(out, "vacuum_drive", f"{f:03d}.png")
        bpy.ops.render.render(write_still=True)
    print(f"[vacuum] rendered vacuum_drive: {n} frames (lid top z={TOP_Z:.3f} = {TOP_Z * 80:.1f} pt)", flush=True)


if __name__ == "__main__":
    main()
