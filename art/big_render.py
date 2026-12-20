"""Big close-up of kici peeking up over the bottom of the screen (the pomodoro break call).

blender -b -P art/big_render.py -- OUT_DIR [meow|idle|all] [--frames N] [--test]
Writes OUT_DIR/bigmeow_normal/NNN.png (8 frames) and OUT_DIR/bigidle_normal/NNN.png (12 frames),
1024 px square, transparent. Same rig and look as kici_render.py, facing the viewer, front paws resting
on the bottom edge of the frame (the body is cut off below it). The ink is scaled with the close-up so
it reads the same, relative to her head, as on her normal sprites.

The app draws an analog timer she "holds" between/on her paws: centre TIMER_CENTRE (fractions of the
frame from bottom-left), diameter TIMER_D (fraction of the frame width). Keep in sync with the app.
"""
import bpy, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kici_render as K

RES = 1024
ORTHO = 0.85                     # frame width/height in world units (head ~73% of the width)
LEDGE_Z = 0.24                   # the bottom edge of the frame, where her paws rest
TIMER_CENTRE = (0.5, 0.135)
TIMER_D = 0.22
# ink: the same world width as on the 256 px sprites (4 px at 1.6 units), in this frame's pixels
INK_PX = K.LINE_PX * (K.ORTHO / K.RES) / (ORTHO / RES)
FRONT = -90.0                    # facing the camera (cat faces +X; camera looks along +Y)


def peek_legs(paw_y=0.215, paw_x=0.22, lift=0.0, lift_side=1):
    """Front paws side by side on the ledge, apart enough for the timer between them."""
    legs = {}
    for name, s in (("FN", -1), ("FF", 1)):
        top = (0.04, s * 0.11, 0.30)
        dz = lift if s == lift_side else 0.0
        legs[name] = (top, (paw_x, s * paw_y, LEDGE_Z + 0.045 + dz))
    # hind legs tucked away below the frame
    legs["BN"] = ((-0.10, -0.12, 0.10), (0.0, -0.13, 0.04))
    legs["BF"] = ((-0.10, 0.12, 0.10), (0.0, 0.13, 0.04))
    return legs


def base_peek(**kw):
    P = dict(yaw=FRONT, face=0.0, chest=(0.03, 0, 0.30), hip=(-0.10, 0, 0.12), torso_r=0.23, hip_k=1.05,
             neck=(0.05, 0, 0.50), head=(0, 0, 0), legs=peek_legs(), ears="up", eyes="open", mouth="smile",
             tail=K.tail_pts((-0.20, -0.12, 0.05), 330, 40, length=0.58, ground=True))
    P.update(kw)
    return P


def b_meow(t, f):
    """Mouth closed -> wide open meow (fangs, tongue) -> closed. Eyes squeeze, ears perk forward."""
    phases = ["smile", "smile", "open", "hiss", "hiss", "open", "smile", "smile"]
    m = phases[f % 8]
    wide = m == "hiss"
    return base_peek(mouth=m, tongue=wide, eyes="happy" if wide else ("half" if m == "open" else "open"),
                     ears="alert" if m != "smile" else "up",
                     head=(-6 if wide else -2, 0, 3 * math.sin(math.tau * t)))


def b_idle(t, f):
    """Content: her small smile, one slow blink, a tiny head tilt."""
    blink = 5 <= f <= 7
    return base_peek(mouth="smile", eyes="closed" if f == 6 else ("half" if blink else "open"),
                     head=(0, 0, 4 * math.sin(math.tau * t)), ears="up")


ANIMS = {"meow": ("bigmeow_normal", 8, b_meow), "idle": ("bigidle_normal", 12, b_idle)}


PAW_X = 0.215                    # paws' centres either side of the middle (world x, = screen x)


def add_paws(cel, ink):
    """Two front paws resting on the bottom edge, in front of her chest: separate ovals so they read
    as paws from the front (the rig's metaball legs merge into the chest at this angle), with toe lines."""
    fur = K.cel_mat("bigpaw", K.PAL["fur"])
    line = K.flat_mat("bigtoe", K.PAL["line"])
    for s in (-1, 1):
        paw = K.sphere(f"BigPaw{s}", 0.085, fur, cel)
        paw.location = (s * PAW_X, -0.42, LEDGE_Z + 0.052)
        paw.scale = (1.15, 0.9, 0.62)
        for k in (-1, 1):
            x = s * PAW_X + k * 0.032
            K.curve(f"BigToe{s}{k}", [(x, -0.5, LEDGE_Z + 0.022), (x, -0.5, LEDGE_Z + 0.062)],
                    K.INK_W * 0.75, line, ink)


def setup():
    sc, cel, ink = K.setup_scene()
    sc.render.resolution_x = sc.render.resolution_y = RES
    sc.camera.data.ortho_scale = ORTHO
    sc.camera.location = (0, -6, LEDGE_Z + ORTHO / 2)
    sc.cycles.samples = 12
    ls = sc.view_layers[0].freestyle_settings.linesets[0]
    ls.linestyle.thickness = INK_PX
    return sc, cel, ink


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[0] if argv else os.environ.get("KICI_RENDERS", "build/renders")
    which = argv[1] if len(argv) > 1 and not argv[1].startswith("--") else "all"
    maxf = int(argv[argv.index("--frames") + 1]) if "--frames" in argv else None
    sc, cel, ink = setup()
    cat = K.Cat("normal", cel, ink)
    add_paws(cel, ink)
    for key, (name, n, fn) in ANIMS.items():
        if which not in ("all", key):
            continue
        frames = range(n) if maxf is None else range(0, n, max(1, n // maxf))
        for f in frames:
            cat.pose(fn(f / n, f))
            sc.render.filepath = os.path.join(out, name, f"{f:03d}.png")
            bpy.ops.render.render(write_still=True)
        print(f"[big] rendered {name}: {n} frames, ink {INK_PX:.1f} px", flush=True)


if __name__ == "__main__":
    main()
