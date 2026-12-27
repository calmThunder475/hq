"""The toolbots: one per role, each shaped like its role's tool, all on the same wheels with the same face.
They face +y like people; wheels at z = 0. `face` and `arms` belong to the whole family, so every state reads the same."""
import math

import bmesh
from mathutils import Vector

import paint
import things as T
from base import at, ball, bar, box, cached, cyl, mesh, prop, slab, tube
from letters import write
from paint import glass, glow, plain

RISE = 0.27  # a docked toolbot rises on its column, so that its face clears the desk
_up = [0.0]
CREAM, DARK, BRASS = "#E6DAC1", "#26282A", "#B98F4A"
# The face screen: colour, power, height, size, and slant. Focused is two level dots, thinking two raised ones, happy two arcs, sleepy two
# dim dashes, an error two red crosses, and "needs the owner" a dark ! on a lit amber screen. The same for everyone
EYES = {"work": ("#F6F1DC", 5.0, 0.0, (1, 1), 0), "think": ("#F6F1DC", 5.0, 0.022, (1, 1), 0), "ask": ("#FFAE2E", 7.0, 0.004, (1.15, 1.15), 0),
        "stuck": ("#F0523E", 7.0, 0.0, (1, 1), 0), "asleep": ("#8FB6E8", 1.6, -0.012, (1.4, 0.3), 0), "happy": ("#F6F1DC", 5.0, -0.008, (1, 1), 0)}


def enamel(color=CREAM):
    return plain(color, 0.3)


def metal():
    return plain("#B9B7B0", 0.28, 0.85)


def dark():
    return plain(DARK, 0.42)


def oak(along="x"):
    return T.timber(along)


def disc(r, wide, centre, material, rot=(90, 0, 0), **more):
    """A cylinder by its centre; as given its axis runs along y."""
    return cyl(r, wide, (centre[0], centre[1], centre[2] - wide / 2), material, rot=rot, **more)


def ring(r, thick, centre, material, start=0, end=360, flat=False):
    """A round bar facing +y, or lying flat."""
    n = 40
    points = [math.radians(start + (end - start) * i / n) for i in range(n + (end - start < 360))]
    line = [(r * math.cos(a), r * math.sin(a), 0) if flat else (r * math.cos(a), 0, r * math.sin(a)) for a in points]
    return tube(line, thick, material, centre, closed=end - start >= 360)


def screen(w, h, kind, seed, centre, tilt=0):
    """A lit panel facing +y, `tilt` degrees back."""
    from mathutils import Matrix
    import base
    with at(*centre, 180):
        base._stack.append(base._stack[-1] @ Matrix.Rotation(math.radians(-tilt), 4, "X"))
        box((w + 0.05, 0.035, h + 0.05), (0, 0.02, -h / 2 - 0.025), dark(), bevel=0.012, segments=3)
        with at(0, -0.001, -h / 2):
            T.panel(w, h, kind, seed, 0.9)
        base._stack.pop()


def face(z, y, state, x=0):
    color, power, up, (wide, high), slant = EYES[state]
    box((0.25, 0.03, 0.125), (x, y, z - 0.0625), plain("#17191B", 0.2), bevel=0.014, segments=3)
    if state == "ask":
        box((0.226, 0.004, 0.103), (x, y + 0.016, z - 0.0515), glow(color, 2.2), bevel=0)
        box((0.021, 0.006, 0.05), (x, y + 0.019, z - 0.013), dark(), bevel=0), box((0.021, 0.006, 0.018), (x, y + 0.019, z - 0.04), dark(), bevel=0)
        return
    for s in (-1, 1):
        spot = (x + s * 0.055, y + 0.017, z + up)
        if state == "stuck":
            for turn in (-45, 45):
                k = 0.024 * (1 if turn > 0 else -1)
                bar((spot[0] - 0.024, spot[1], spot[2] - k), (spot[0] + 0.024, spot[1], spot[2] + k), 0.0065, glow(color, power), 6)
        elif state == "happy":
            ring(0.024, 0.0065, spot, glow(color, power), 0, 180)
        else:
            ball(0.023, spot, glow(color, power), (wide, 0.35, high), (0, s * slant, 0))


def hand(p):
    ball(0.036, p, dark(), (1, 1.1, 0.8))


def arms(w, z, pose, y=0.0):
    """Two slim arms from (±w, y, z)."""
    for s in (-1, 1):
        a = Vector((s * w, y, z))
        if pose == "type":
            b, c = Vector((s * (w + 0.07), y + 0.14, z - 0.14)), Vector((s * 0.15, 0.47, 0.80 - _up[0]))
        elif pose == "hold" or (pose == "up" and s < 0):  # both hands in front
            b, c = Vector((s * (w + 0.07), y + 0.08, z - 0.16)), Vector((s * 0.12, 0.34, z - 0.1))
        elif pose == "up":
            b, c = Vector((w + 0.16, y + 0.06, z - 0.05)), Vector((w + 0.2, y + 0.18, z + 0.27))
        elif pose == "stuck":
            b, c = Vector((s * (w + 0.13), y + 0.06, z + 0.1)), Vector((s * w * 0.75, y + 0.15, z + 0.24))
        else:
            b, c = Vector((s * (w + 0.07), y - 0.02, z - 0.15)), Vector((s * (w + 0.035), y + 0.07, z - 0.29))
        ball(0.042, tuple(a), enamel())
        bar(tuple(a), tuple(b), 0.015, metal(), 10)
        ball(0.021, tuple(b), metal())
        bar(tuple(b), tuple(c), 0.015, metal(), 10)
        hand(tuple(c))


def wheels(accent):
    """The base everyone shares: two wheels, a round skirt and the department's band."""
    for s in (-1, 1):
        disc(0.1, 0.055, (s * 0.235, 0, 0.1), plain("#1D1E20", 0.7), (0, 90, 0), bevel=0.012)
        disc(0.045, 0.06, (s * 0.24, 0, 0.1), metal(), (0, 90, 0))
    for y in (-0.17, 0.17):
        ball(0.04, (0, y, 0.04), plain("#1D1E20", 0.6))
    cyl(0.255, 0.035, (0, 0, 0.055), dark(), bevel=0.01, sides=48)
    cyl(0.25, 0.15, (0, 0, 0.09), enamel(), top=0.215, bevel=0.018, sides=48)
    cyl(0.2485, 0.06, (0, 0, 0.125), plain(accent, 0.45), top=0.2365, sides=48)


def body(w, d, z0, z1, material=None, round_=0.045):
    box((w, d, z1 - z0), (0, 0, z0), material or enamel(), bevel=round_, segments=4)


def neck(z0, z1, r=0.05):
    cyl(r, z1 - z0, (0, 0, z0), metal())


# ---- One tool per role. Each gets the accent, the state of its face and the pose of its arms

def ceo(accent, state, pose):
    """A conductor: tailcoat, bow tie and a small baton."""
    cyl(0.2, 0.5, (0, 0, 0.24), plain("#2B3140", 0.4), top=0.14, bevel=0.02, sides=40)
    box((0.13, 0.02, 0.36), (0, 0.155, 0.3), enamel("#F4EFE3"), rot=(7, 0, 0), bevel=0.008)
    for s in (-1, 1):
        cyl(0.042, 0.075, (s * 0.042, 0.158, 0.655), plain("#8C3A2C", 0.5), rot=(0, s * -90, 0), top=0.012)
        mesh(("tail", s), [(s * 0.02, -0.15, 0.5), (s * 0.19, -0.1, 0.5), (s * 0.15, -0.33, 0.13), (s * 0.05, -0.33, 0.13)], [(0, 1, 2, 3)], plain("#2B3140", 0.4), 0)
    neck(0.72, 0.8, 0.045)
    ball(0.17, (0, 0, 0.94), enamel(), (1, 0.92, 0.95))
    face(0.94, 0.15, state)
    ring(0.172, 0.012, (0, 0, 1.0), plain(accent, 0.4), flat=True)
    for s, raised in ((-1, False), (1, True)):  # one arm always conducts
        a, b = (s * 0.15, 0, 0.66), (s * 0.33, 0.08, 0.68 if raised else 0.52)
        c = (0.4, 0.2, 0.98) if raised else (-0.24, 0.32, 0.72)
        ball(0.042, a, enamel()), bar(a, b, 0.015, metal(), 10), ball(0.021, b, metal()), bar(b, c, 0.015, metal(), 10), hand(c)
    bar((0.4, 0.2, 0.98), (0.3, 0.33, 1.36), 0.009, enamel("#FBF7EC"))
    ball(0.024, (0.405, 0.195, 0.965), oak())


def chief_of_staff(accent, state, pose):
    """A station clock over an open planner."""
    body(0.34, 0.26, 0.24, 0.7)
    face(0.6, 0.13, state)
    neck(0.7, 0.8)
    disc(0.26, 0.12, (0, 0, 1.03), enamel(), bevel=0.02, sides=56)
    disc(0.225, 0.125, (0, 0, 1.03), plain("#FBF8EF", 0.5), sides=56)
    for i in range(12):
        a = i * math.pi / 6
        ball(0.011, (0.19 * math.sin(a), 0.063, 1.03 + 0.19 * math.cos(a)), dark(), (1, 0.3, 1))
    bar((0, 0.068, 1.03), (-0.075, 0.068, 1.12), 0.011, dark()), bar((0, 0.068, 1.03), (0.12, 0.068, 1.1), 0.008, plain(accent, 0.4))
    for s in (-1, 1):
        cyl(0.055, 0.05, (s * 0.12, 0, 1.27), metal(), rot=(0, s * 24, 0), top=0.02)
        box((0.15, 0.012, 0.2), (s * 0.077, 0.142, 0.29), plain("#FBF8EF", 0.7), rot=(0, 0, s * 6), bevel=0.002)
        for k in range(4):
            box((0.1, 0.004, 0.008), (s * 0.077, 0.151, 0.33 + k * 0.04), plain("#8D8E90", 0.7), rot=(0, 0, s * 6), bevel=0)
    arms(0.18, 0.64, pose)


def product_manager(accent, state, pose):
    """A signpost: which way we go."""
    body(0.32, 0.26, 0.24, 0.68)
    face(0.57, 0.13, state)
    bar((0, 0, 0.66), (0, 0, 1.42), 0.03, oak("z"))
    ball(0.045, (0, 0, 1.44), metal())
    for z, s, tone, turn in ((1.28, 1, accent, 8), (1.08, -1, "#F4EFE3", -8), (0.88, 1, "#C8962E", -14)):
        with at(0, 0, z, turn):
            line = [(-0.13 * s, -0.075), (0.25 * s, -0.075), (0.37 * s, 0), (0.25 * s, 0.075), (-0.13 * s, 0.075)]
            slab(line, [], 0.03, plain(tone, 0.5), (0, 0.045, 0), (90, 0, 0))
            box((0.2, 0.004, 0.018), (0.06 * s, 0.063, -0.009), plain("#F4EFE3" if tone == accent else DARK, 0.6), bevel=0)
    arms(0.17, 0.6, pose)


def business_analyst(accent, state, pose):
    """A rotary card index: every requirement on its card."""
    body(0.4, 0.28, 0.24, 0.66)
    face(0.56, 0.14, state)
    for s in (-1, 1):
        bar((s * 0.21, 0, 0.62), (s * 0.21, 0, 0.98), 0.018, metal())
        disc(0.065, 0.04, (s * 0.225, 0, 0.98), oak(), (0, 90, 0), bevel=0.008)
    bar((-0.22, 0, 0.98), (0.22, 0, 0.98), 0.02, metal())
    tones = ("#FBF8EF", "#F1E9D6", "#FBF8EF", "#E3D6B8")
    for i in range(26):
        a = i * 2 * math.pi / 26
        spot = (0, 0.155 * math.cos(a), 0.98 + 0.155 * math.sin(a))
        box((0.32, 0.17, 0.005), (spot[0], spot[1], spot[2] - 0.0025), plain(tones[i % 4], 0.7), rot=(math.degrees(a), 0, 0), bevel=0)
        if i % 3 == 0:
            tab = (-0.1 + (i % 9) * 0.033, 0.25 * math.cos(a), 0.98 + 0.25 * math.sin(a))
            box((0.075, 0.035, 0.007), (tab[0], tab[1], tab[2] - 0.0035), plain(accent, 0.5), rot=(math.degrees(a), 0, 0), bevel=0)
    arms(0.21, 0.58, pose)


def ux_researcher(accent, state, pose):
    """A reel-to-reel recorder with a microphone: it listens."""
    body(0.54, 0.22, 0.24, 0.72)
    face(0.62, 0.11, state)
    for x in (-0.1, 0, 0.1):
        disc(0.022, 0.03, (x, 0.12, 0.45), metal())
    box((0.34, 0.012, 0.05), (0, 0.112, 0.33), plain(accent, 0.45))
    for s in (-1, 1):
        x, z = s * 0.165, 0.9
        disc(0.155, 0.012, (x, 0.06, z), metal(), sides=48), disc(0.155, 0.012, (x, 0.0, z), metal(), sides=48)
        disc(0.115, 0.045, (x, 0.03, z), plain("#5A3E2C", 0.4), sides=48)
        for k in range(3):
            a = k * 2.094 + 0.5
            disc(0.034, 0.014, (x + 0.09 * math.cos(a), 0.0605, z + 0.09 * math.sin(a)), dark())
        disc(0.024, 0.09, (x, 0.04, z), dark())
    box((0.5, 0.06, 0.1), (0, 0, 0.69), enamel(), bevel=0.02)
    tube([(0.25, -0.05, 0.7), (0.33, -0.03, 0.98), (0.34, 0.03, 1.15), (0.29, 0.1, 1.24)], 0.01, metal())
    ball(0.05, (0.275, 0.125, 1.25), dark(), (1, 1.25, 1)), ring(0.045, 0.008, (0.285, 0.105, 1.245), metal())
    arms(0.28, 0.6, pose)


def ui_ux_designer(accent, state, pose):
    """A drawing tablet with a stylus as tall as itself."""
    body(0.34, 0.24, 0.24, 0.66)
    face(0.55, 0.12, state)
    bar((0, -0.03, 0.62), (0, -0.04, 0.95), 0.03, metal())
    screen(0.66, 0.43, "canvas", 5, (0, 0.05, 0.96), 16)
    a, b = Vector((0.37, 0.12, 0.62)), Vector((0.47, -0.02, 1.38))
    way = (b - a).normalized()
    bar(tuple(a), tuple(b), 0.026, plain(accent, 0.4), 16)
    bar(tuple(b), tuple(b + way * 0.05), 0.026, metal(), 16)
    ball(0.018, tuple(a - way * 0.045), dark(), (0.7, 0.7, 2.6), (8, -8, 0))
    arms(0.18, 0.57, pose)


def brand_designer(accent, state, pose):
    """A painter's palette with brushes."""
    body(0.32, 0.26, 0.24, 0.66)
    face(0.55, 0.13, state)
    outline = []
    for i in range(48):
        a = i * 2 * math.pi / 48
        dent = 0.34 * math.exp(-((a - 5.3) / 0.33) ** 2)
        outline.append((0.35 * math.cos(a) * (1 - dent), 0.26 * math.sin(a) * (1 - dent)))
    hole = [(0.13 + 0.045 * math.cos(-i * 0.35), -0.085 + 0.045 * math.sin(-i * 0.35)) for i in range(18)]
    slab(outline, [hole], 0.03, oak(), (0, 0.04, 0.95), (102, 0, 0))
    bar((0, 0, 0.62), (0, 0.01, 0.95), 0.024, metal())
    for i, tone in enumerate(("#B5443A", "#D99A2B", "#5F8A5B", "#3F6C94", accent, "#F4EFE3")):
        a = math.radians(196 - i * 40)
        u, v = 0.24 * math.cos(a), 0.05 + 0.13 * math.sin(a)
        ball(0.046, (u, 0.058 - v * 0.208, 0.95 + v * 0.978), plain(tone, 0.25), (1, 0.45, 0.9))
    for x, lean, tone in ((-0.13, -0.09, "#5A3E2C"), (-0.02, 0.02, accent), (0.09, 0.12, "#8C3A2C")):
        bar((x, -0.03, 0.85), (x + lean, -0.06, 1.34), 0.011, oak("z"))
        bar((x + lean, -0.06, 1.32), (x + lean * 1.12, -0.062, 1.38), 0.016, metal())
        ball(0.022, (x + lean * 1.2, -0.063, 1.42), plain(tone, 0.6), (0.85, 0.85, 2.0))
    arms(0.17, 0.57, pose)


def tech_lead(accent, state, pose):
    """A drafting board with a T-square."""
    body(0.34, 0.26, 0.24, 0.62)
    face(0.52, 0.13, state)
    for s in (-1, 1):
        bar((s * 0.13, -0.05, 0.55), (s * 0.3, -0.16, 1.2), 0.018, oak("z"), 4)
    with at(0, 0.01, 0.98):
        def tilt(x, y, z):  # a point on the board, which leans back 24 degrees
            a = math.radians(24)
            return (x, y * math.cos(a) - z * math.sin(a), y * math.sin(a) + z * math.cos(a))
        slab([(-0.43, -0.29), (0.43, -0.29), (0.43, 0.29), (-0.43, 0.29)], [], 0.03, oak(), tilt(0, 0, 0), (114, 0, 0))
        slab([(-0.38, -0.25), (0.38, -0.25), (0.38, 0.25), (-0.38, 0.25)], [], 0.006, plain("#31598A", 0.6), tilt(0, 0.018, 0), (114, 0, 0))
        white = plain("#E9F0F6", 0.6)
        for a, b in (((-0.3, 0.16), (0.1, 0.16)), ((0.1, 0.16), (0.1, -0.13)), ((0.1, -0.13), (-0.3, -0.13)), ((-0.3, -0.13), (-0.3, 0.16)), ((-0.1, 0.16), (-0.1, 0.0)),
                     ((-0.3, 0.0), (-0.1, 0.0)), ((0.18, -0.18), (0.33, -0.18)), ((0.18, -0.14), (0.33, -0.14))):
            bar(tilt(a[0], 0.022, a[1]), tilt(b[0], 0.022, b[1]), 0.005, white, 6)
        bar(tilt(-0.44, 0.035, -0.205), tilt(0.47, 0.035, -0.205), 0.014, metal(), 4)
        bar(tilt(0.44, 0.035, -0.29), tilt(0.44, 0.035, -0.12), 0.02, plain(accent, 0.4), 4)
    arms(0.18, 0.54, pose)


def frontend_developer(accent, state, pose):
    """A monitor on a jointed arm."""
    body(0.32, 0.26, 0.24, 0.66)
    face(0.55, 0.13, state)
    joints = [(0.0, -0.04, 0.66), (-0.27, -0.09, 0.88), (0.03, -0.12, 1.1)]
    for a, b in zip(joints, joints[1:]):
        bar(a, b, 0.024, plain(accent, 0.4), 12)
    for p in joints:
        disc(0.042, 0.07, p, metal())
    bar(joints[-1], (0.03, 0.02, 1.12), 0.024, metal())
    screen(0.62, 0.37, "code", 12, (0.03, 0.05, 1.12), 6)
    arms(0.17, 0.57, pose)


def backend_developer(accent, state, pose):
    """A server rack."""
    body(0.44, 0.34, 0.24, 1.26, round_=0.03)
    face(1.13, 0.17, state)
    for k in range(6):
        z = 0.32 + k * 0.118
        box((0.36, 0.02, 0.095), (0, 0.166, z), dark(), bevel=0.006)
        for i in range(7):
            box((0.018, 0.008, 0.05), (-0.13 + i * 0.03, 0.176, z + 0.022), plain("#4A4D50", 0.4, 0.5), bevel=0)
        ball(0.009, (0.125, 0.178, z + 0.047), glow("#CFE6C8", 3.0)), ball(0.009, (0.155, 0.178, z + 0.047), glow("#CFE0F0", 3.0))
    for s in (-1, 1):
        box((0.02, 0.03, 0.78), (s * 0.2, 0.168, 0.3), metal())
    box((0.445, 0.345, 0.035), (0, 0, 1.2), plain(accent, 0.45))
    arms(0.23, 0.86, pose)


def mobile_developer(accent, state, pose):
    """A phone."""
    body(0.46, 0.09, 0.26, 1.24, plain(accent, 0.35), 0.042)
    box((0.41, 0.012, 0.9), (0, 0.044, 0.3), plain("#17191B", 0.18), bevel=0.005)
    face(1.08, 0.045, state)
    for i in range(4):
        for k in range(4):
            tone = ("#F4EFE3", "#C8962E", "#5F8A5B", "#3F6C94", "#B2587A", "#82639E")[(i * 2 + k * 3) % 6]
            box((0.066, 0.012, 0.066), (-0.135 + i * 0.09, 0.05, 0.47 + k * 0.115), plain(tone, 0.4), bevel=0.005, segments=3)
    box((0.12, 0.01, 0.014), (0, 0.052, 0.36), plain("#F4EFE3", 0.4))
    neck(0.22, 0.3, 0.07)
    arms(0.24, 0.88, pose)


def devops_engineer(accent, state, pose):
    """A conveyor carrying crates."""
    body(0.36, 0.28, 0.24, 0.66)
    face(0.54, 0.14, state)
    for s in (-1, 1):
        box((0.86, 0.025, 0.09), (0, s * 0.16, 0.71), metal(), bevel=0.006)
        disc(0.05, 0.29, (s * 0.42, 0, 0.755), dark())
    box((0.84, 0.28, 0.1), (0, 0, 0.705), plain("#33363A", 0.8), bevel=0.04)
    for x, size, tone in ((-0.24, 0.25, None), (0.13, 0.3, None)):
        box((size, size * 0.9, size * 0.8), (x, 0, 0.806), oak(), bevel=0.006)
        for k in (0.12, 0.55):
            box((size + 0.012, size * 0.9 + 0.012, 0.022), (x, 0, 0.806 + size * k), plain(accent, 0.5), bevel=0.002)
    box((0.17, 0.16, 0.13), (0.13, 0, 1.047), plain("#C8A877", 0.8), bevel=0.004)
    arms(0.19, 0.56, pose)


def security_engineer(accent, state, pose):
    """A padlock."""
    body(0.54, 0.25, 0.25, 0.8, plain("#C49A4E", 0.3, 0.55), 0.07)
    face(0.68, 0.125, state)
    disc(0.045, 0.02, (0, 0.125, 0.48), dark()), box((0.034, 0.02, 0.11), (0, 0.125, 0.36), dark(), bevel=0.002)
    box((0.545, 0.255, 0.035), (0, 0, 0.29), plain(accent, 0.45))
    line = [(-0.165, 0, 0.76), (-0.165, 0, 1.0)] + [(0.165 * math.cos(a), 0, 1.0 + 0.165 * math.sin(a)) for a in [math.radians(180 - i * 12) for i in range(1, 15)]] + [(0.165, 0, 1.0), (0.165, 0, 0.76)]
    tube(line, 0.042, metal())
    arms(0.28, 0.66, pose)


def qa_engineer(accent, state, pose):
    """A magnifier."""
    body(0.32, 0.26, 0.24, 0.66)
    face(0.55, 0.13, state)
    bar((0, 0, 0.64), (0, 0, 0.84), 0.036, oak("z"), 16)
    cyl(0.045, 0.04, (0, 0, 0.8), metal())
    ring(0.25, 0.03, (0, 0, 1.11), plain(accent, 0.35))
    ring(0.228, 0.013, (0, 0, 1.11), metal())
    ball(0.225, (0, 0, 1.11), glass("#DCEBEE", 2.2), (1, 0.16, 1))
    arms(0.17, 0.57, pose)


def technical_writer(accent, state, pose):
    """An open manual on a lectern."""
    body(0.3, 0.24, 0.24, 0.68, oak("z"), 0.02)
    face(0.57, 0.12, state)
    for s in (-1, 1):
        with at(0, 0.0, 0.98, s * 14):
            box((0.36, 0.03, 0.5), (s * 0.18, -0.035, -0.28), plain(accent, 0.5), rot=(12, 0, 0), bevel=0.006)
            box((0.33, 0.045, 0.45), (s * 0.172, 0.0, -0.255), plain("#FBF8EF", 0.75), rot=(12, 0, 0), bevel=0.01)
            for k in range(7):
                z = 0.15 - k * 0.05
                if s > 0 or k > 2:
                    box((0.24 - (k % 3) * 0.04, 0.004, 0.012), (s * 0.175, 0.027 - z * 0.21 - 0.008, z), plain("#6E6F72", 0.7), rot=(12, 0, 0), bevel=0)
            if s < 0:
                box((0.22, 0.004, 0.11), (-0.175, -0.002, 0.065), plain("#C7D3DE", 0.7), rot=(12, 0, 0), bevel=0)
    tube([(0, -0.03, 1.22), (0.0, 0.05, 1.2), (0.03, 0.07, 0.95), (0.02, 0.09, 0.72)], 0.009, plain("#8C3A2C", 0.6))
    arms(0.16, 0.6, pose)


def data_analyst(accent, state, pose):
    """A chart on an easel."""
    body(0.3, 0.24, 0.24, 0.6)
    face(0.51, 0.12, state)
    for a, b in (((-0.14, 0.02, 0.56), (-0.03, -0.05, 1.42)), ((0.14, 0.02, 0.56), (0.03, -0.05, 1.42)), ((0, -0.2, 0.4), (0, -0.07, 1.38))):
        bar(a, b, 0.016, oak("z"), 4)
    box((0.72, 0.035, 0.03), (0, 0.05, 0.69), oak(), bevel=0.004)
    box((0.7, 0.022, 0.54), (0, 0.035, 0.72), plain("#FBF8EF", 0.6), rot=(5, 0, 0), bevel=0.004)
    for i, high in enumerate((0.12, 0.2, 0.16, 0.29, 0.37)):
        box((0.08, 0.025, high), (-0.24 + i * 0.12, 0.052, 0.77), plain(accent if i % 2 == 0 else "#C8962E", 0.5), bevel=0.003)
    bar((-0.31, 0.055, 0.765), (0.31, 0.055, 0.765), 0.006, dark())
    arms(0.16, 0.53, pose)


def data_engineer(accent, state, pose):
    """Pipes and a valve."""
    body(0.32, 0.26, 0.24, 0.66)
    face(0.55, 0.13, state)
    for s in (-1, 1):
        n = [(s * 0.1, 0, 0.62), (s * 0.1, 0, 0.78)] + [(s * (0.2 - 0.1 * math.cos(a)), 0, 0.78 + 0.1 * math.sin(a)) for a in [math.radians(i * 18) for i in range(1, 6)]]
        n += [(s * 0.24, 0, 0.88)] + [(s * (0.24 + 0.1 * math.sin(a)), 0, 0.98 - 0.1 * math.cos(a)) for a in [math.radians(i * 18) for i in range(1, 6)]] + [(s * 0.34, 0, 1.2)]
        tube(n, 0.055, plain(accent if s < 0 else "#8FA3A0", 0.35))
        cyl(0.08, 0.035, (s * 0.34, 0, 1.18), metal()), cyl(0.075, 0.03, (s * 0.1, 0, 0.67), metal())
    bar((-0.2, 0, 0.88), (0.2, 0, 0.88), 0.055, metal(), 20)
    bar((0, 0, 0.88), (0, 0.13, 0.98), 0.02, metal())
    with at(0, 0.13, 1.03):
        ring(0.17, 0.02, (0, 0, 0), plain("#A8492F", 0.4))
        for k in range(3):
            a = k * math.pi / 3 + 0.3
            bar((0.17 * math.cos(a), 0, 0.17 * math.sin(a)), (-0.17 * math.cos(a), 0, -0.17 * math.sin(a)), 0.012, plain("#A8492F", 0.4))
        disc(0.035, 0.05, (0, 0, 0), metal())
    arms(0.17, 0.57, pose)


def ml_engineer(accent, state, pose):
    """A light bulb with a drawn-out filament."""
    body(0.32, 0.26, 0.24, 0.66)
    face(0.55, 0.13, state)
    for k in range(4):
        cyl(0.098 - k * 0.002, 0.03, (0, 0, 0.66 + k * 0.036), plain(BRASS, 0.3, 0.8), bevel=0.01)

    def build(shape):  # the outline of a bulb, turned
        n, line = 40, [(0.085, 0.80), (0.09, 0.84), (0.12, 0.90), (0.17, 0.97), (0.215, 1.06), (0.23, 1.15), (0.215, 1.24), (0.17, 1.31), (0.1, 1.36), (0.03, 1.375)]
        rows = [[shape.verts.new((r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n), z)) for i in range(n)] for r, z in line]
        for a, b in zip(rows, rows[1:]):
            for i in range(n):
                shape.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
        shape.faces.new(rows[-1])
        bmesh.ops.recalc_face_normals(shape, faces=shape.faces)
    from base import put
    put(cached(("bulb",), build, 180), glass("#EFE9D2", 2.6))
    for s in (-1, 1):
        bar((s * 0.03, 0, 0.8), (s * 0.085, 0, 1.12), 0.006, metal())
    tube([(-0.085 + i * 0.0085, 0.022 * math.sin(i * 1.6), 1.12 + 0.045 * abs(math.sin(i * 0.8))) for i in range(21)], 0.007, glow("#FFD69A", 5.0))
    arms(0.17, 0.57, pose)


def market_researcher(accent, state, pose):
    """A telescope."""
    body(0.3, 0.26, 0.24, 0.62)
    face(0.52, 0.13, state)
    for k in range(3):
        a = k * 2.094 + 0.5
        bar((0.12 * math.cos(a), 0.12 * math.sin(a), 0.6), (0, 0, 0.92), 0.017, oak("z"))
    ball(0.05, (0, 0, 0.93), metal())
    a, way = Vector((-0.3, -0.18, 0.78)), Vector((0.66, 0.42, 0.40)).normalized()
    for t0, t1, r, tone in ((0.0, 0.2, 0.05, plain(BRASS, 0.3, 0.8)), (0.18, 0.46, 0.068, plain(accent, 0.4)), (0.44, 0.84, 0.09, enamel())):
        bar(tuple(a + way * t0), tuple(a + way * t1), r, tone, 28)
        bar(tuple(a + way * (t1 - 0.025)), tuple(a + way * (t1 + 0.004)), r + 0.01, plain(BRASS, 0.3, 0.8), 28)
    bar(tuple(a + way * 0.842), tuple(a + way * 0.848), 0.078, plain("#27394A", 0.1), 28)
    bar(tuple(a - way * 0.05), tuple(a), 0.036, dark(), 20)
    arms(0.16, 0.54, pose)


def financial_analyst(accent, state, pose):
    """An adding machine with its paper roll and crank."""
    body(0.42, 0.3, 0.24, 0.66)
    face(0.56, 0.15, state)
    verts = [(x, y, z) for x in (-0.24, 0.24) for y, z in ((0.22, 0.68), (0.22, 0.75), (-0.1, 0.98), (-0.18, 0.98), (-0.18, 0.68))]
    mesh(("adder",), verts, [(0, 1, 2, 3, 4), (5, 6, 7, 8, 9)] + [(i, (i + 1) % 5, 5 + (i + 1) % 5, 5 + i) for i in range(5)], enamel(), 0)
    for i in range(5):
        for k in range(4):
            t = 0.12 + k * 0.24
            cyl(0.024, 0.032, (-0.16 + i * 0.08, 0.22 - 0.32 * t, 0.745 + 0.23 * t), plain((accent, "#FBF8EF", "#FBF8EF", "#2D3033")[k], 0.4), rot=(-35, 0, 0), bevel=0.005)
    disc(0.06, 0.3, (0, -0.14, 1.06), plain("#FBF8EF", 0.7), (0, 90, 0))
    for s in (-1, 1):
        box((0.02, 0.05, 0.14), (s * 0.175, -0.14, 0.96), metal())
    tube([(0, -0.08, 1.08), (0, -0.05, 1.16)], 0.001, dark())
    mesh(("strip",), [(x, y, z) for x in (-0.13, 0.13) for y, z in ((-0.085, 1.05), (-0.06, 1.17), (-0.01, 1.27), (0.07, 1.31), (0.13, 1.27))],
         [(i, i + 1, i + 6, i + 5) for i in range(4)], plain("#FBF8EF", 0.7))
    bar((0.24, -0.02, 0.84), (0.31, -0.02, 0.84), 0.016, metal()), bar((0.31, -0.02, 0.84), (0.31, 0.05, 1.08), 0.015, metal())
    ball(0.036, (0.33, 0.055, 1.1), plain("#8C3A2C", 0.4))
    arms(0.22, 0.58, pose)


def cog(r, teeth, thick, centre, material, hole=0.3):
    line = []
    for i in range(teeth):
        for t, q in ((0.0, 0.8), (0.22, 0.8), (0.32, 1.0), (0.68, 1.0), (0.78, 0.8)):
            a = 2 * math.pi * (i + t) / teeth
            line.append((r * q * math.cos(a), r * q * math.sin(a)))
    gap = [(r * hole * math.cos(-i * 0.262), r * hole * math.sin(-i * 0.262)) for i in range(24)]
    slab(line, [gap], thick, material, centre, (90, 0, 0))


def operations_manager(accent, state, pose):
    """Two cogs that mesh."""
    body(0.34, 0.26, 0.24, 0.66)
    face(0.55, 0.13, state)
    for x, z in ((-0.09, 0.98), (0.225, 1.17)):
        bar((x * 0.6, 0, 0.62), (x, 0, z), 0.022, metal())
    cog(0.27, 11, 0.075, (-0.09, 0.02, 0.98), plain(accent, 0.4)), disc(0.055, 0.12, (-0.09, 0.02, 0.98), metal())
    cog(0.155, 7, 0.075, (0.25, 0.02, 1.18), plain(BRASS, 0.3, 0.7)), disc(0.034, 0.12, (0.25, 0.02, 1.18), metal())
    arms(0.18, 0.57, pose)


def strategy(accent, state, pose):
    """A globe in its ring."""
    body(0.32, 0.26, 0.24, 0.64)
    face(0.54, 0.13, state)
    cyl(0.13, 0.03, (0, 0, 0.64), oak(), bevel=0.008), neck(0.66, 0.8, 0.022)
    with at(0, 0, 1.04):
        ball(0.215, (0, 0, 0), plain("#8FB0BE", 0.35))
        for lat, lon, w, h in ((30, 60, 0.6, 0.42), (-5, 100, 0.34, 0.5), (42, 130, 0.5, 0.3), (12, 20, 0.36, 0.3), (-30, 50, 0.26, 0.24), (20, 220, 0.6, 0.5), (-20, 300, 0.4, 0.36), (45, 290, 0.5, 0.3)):
            pts, n = [], 22
            c = Vector((math.cos(math.radians(lat)) * math.cos(math.radians(lon)), math.cos(math.radians(lat)) * math.sin(math.radians(lon)), math.sin(math.radians(lat))))
            u = Vector((-c.y, c.x, 0)).normalized()
            v = c.cross(u)
            for i in range(n):
                a, wob = 2 * math.pi * i / n, 1 + 0.2 * math.sin(3 * i + lat) + 0.12 * math.sin(5 * i * 0.57 + lon)
                pts.append(tuple((c + u * math.cos(a) * w * 0.6 * wob + v * math.sin(a) * h * 0.6 * wob).normalized() * 0.2175))
            pts.append(tuple(c * 0.2195))
            mesh(("land", lat, lon), pts, [(i, (i + 1) % n, n) for i in range(n)], plain(accent, 0.5), 180)
        ring(0.245, 0.013, (0, 0, 0), plain(BRASS, 0.3, 0.8))
        bar((-0.07, 0, -0.235), (0.07, 0, 0.235), 0.007, metal())
        ball(0.022, (0.075, 0, 0.262), plain(BRASS, 0.3, 0.8))
    arms(0.17, 0.56, pose)


def marketing_manager(accent, state, pose):
    """A stage spotlight on its yoke."""
    body(0.32, 0.26, 0.24, 0.64)
    face(0.54, 0.13, state)
    neck(0.64, 0.74, 0.03)
    line = [(-0.24, 0, 1.03), (-0.24, 0, 0.84), (-0.16, 0, 0.75), (0.16, 0, 0.75), (0.24, 0, 0.84), (0.24, 0, 1.03)]
    tube(line, 0.018, metal())
    a, way = Vector((0, -0.2, 0.99)), Vector((0, 0.97, 0.24)).normalized()
    bar(tuple(a), tuple(a + way * 0.36), 0.185, plain(accent, 0.38), 36)
    ball(0.185, tuple(a), plain(accent, 0.38), (1, 0.45, 1))
    bar(tuple(a + way * 0.35), tuple(a + way * 0.385), 0.2, dark(), 36)
    bar(tuple(a + way * 0.386), tuple(a + way * 0.392), 0.17, glow("#FFF3D8", 2.2), 36)
    tip = a + way * 0.385
    for s, h in ((1, 1), (-1, 1), (1, 0), (-1, 0)):  # barn doors
        if h:
            verts = [(-0.14, tip.y, tip.z + s * 0.19), (0.14, tip.y, tip.z + s * 0.19), (0.19, tip.y + 0.13, tip.z + s * 0.31), (-0.19, tip.y + 0.13, tip.z + s * 0.31)]
        else:
            verts = [(s * 0.195, tip.y, tip.z - 0.14), (s * 0.195, tip.y, tip.z + 0.14), (s * 0.32, tip.y + 0.13, tip.z + 0.19), (s * 0.32, tip.y + 0.13, tip.z - 0.19)]
        mesh(("door", s, h), verts, [(0, 1, 2, 3)], dark(), 0)
    arms(0.17, 0.56, pose)


def content_writer(accent, state, pose):
    """A typewriter with a page in it."""
    body(0.38, 0.28, 0.24, 0.66)
    face(0.56, 0.14, state)
    verts = [(x, y, z) for x in (-0.28, 0.28) for y, z in ((0.27, 0.68), (0.27, 0.72), (0.05, 0.84), (0.0, 0.93), (-0.2, 0.93), (-0.2, 0.68))]
    mesh(("typewriter",), verts, [tuple(range(6)), tuple(range(6, 12))] + [(i, (i + 1) % 6, 6 + (i + 1) % 6, 6 + i) for i in range(6)], plain(accent, 0.35), 0)
    for k in range(4):
        for i in range(9 - k % 2):
            t = 0.1 + k * 0.25
            cyl(0.017, 0.03, (-0.2 + i * 0.05 + (k % 2) * 0.025, 0.27 - 0.22 * t, 0.715 + 0.12 * t), enamel("#F4EFE3"), bevel=0.004, sides=16)
    disc(0.045, 0.6, (0, -0.1, 0.98), dark(), (0, 90, 0))
    for s in (-1, 1):
        disc(0.052, 0.035, (s * 0.32, -0.1, 0.98), metal(), (0, 90, 0))
    bar((0.27, -0.06, 1.0), (0.37, 0.05, 1.06), 0.009, metal())
    box((0.38, 0.008, 0.42), (0, -0.1, 0.99), plain("#FBF8EF", 0.75), rot=(9, 0, 0), bevel=0)
    for k in range(6):
        z = 1.34 - k * 0.05
        box((0.28 - (0.1 if k == 5 else 0.03 * (k % 2)), 0.004, 0.011), (0, -0.092 - (z - 1.2) * 0.158, z), plain("#55565A", 0.7), rot=(9, 0, 0), bevel=0)
    arms(0.2, 0.58, pose)


def seo_specialist(accent, state, pose):
    """A radar dish: it finds and gets found."""
    body(0.32, 0.26, 0.24, 0.64)
    face(0.54, 0.13, state)
    neck(0.64, 0.84, 0.035)
    from mathutils import Matrix
    import base
    with at(0.02, 0.02, 0.92, -28):
        base._stack.append(base._stack[-1] @ Matrix.Rotation(math.radians(-52), 4, "X"))
        n, rows, verts, faces = 40, 8, [], []
        for thick in (0, 0.014):
            for k in range(rows + 1):
                r = 0.34 * k / rows + 0.001
                verts += [(r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n), r * r * 1.25 - thick) for i in range(n)]
        for side in (0, 1):
            for k in range(rows):
                for i in range(n):
                    o = side * (rows + 1) * n
                    faces.append((o + k * n + i, o + k * n + (i + 1) % n, o + (k + 1) * n + (i + 1) % n, o + (k + 1) * n + i))
        mesh(("dish",), verts, faces, enamel("#F4EFE3"), 60)
        ring(0.34, 0.013, (0, 0, 0.145), plain(accent, 0.4), flat=True)
        for k in range(3):
            a = k * 2.094
            bar((0.3 * math.cos(a), 0.3 * math.sin(a), 0.11), (0, 0, 0.34), 0.007, metal())
        ball(0.036, (0, 0, 0.345), plain(accent, 0.35))
        cyl(0.07, 0.06, (0, 0, -0.07), metal())
        base._stack.pop()
    arms(0.17, 0.56, pose)


def social_media_manager(accent, state, pose):
    """A megaphone."""
    body(0.32, 0.26, 0.24, 0.64)
    face(0.54, 0.13, state)
    neck(0.64, 0.86, 0.028)
    a, way = Vector((-0.3, -0.12, 0.88)), Vector((0.74, 0.46, 0.3)).normalized()

    def horn(p, q, r1, r2, tone, name):
        n, side = 40, way.cross(Vector((0, 0, 1))).normalized()
        up = side.cross(way)
        verts = [tuple(c + (side * math.cos(2 * math.pi * i / n) + up * math.sin(2 * math.pi * i / n)) * r) for c, r in ((p, r1), (q, r2)) for i in range(n)]
        mesh(("horn", name), verts, [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)], tone, 60)
    horn(a + way * 0.16, a + way * 0.66, 0.06, 0.24, plain(accent, 0.35), 1)
    horn(a + way * 0.66, a + way * 0.7, 0.24, 0.25, enamel("#F4EFE3"), 2)
    bar(tuple(a), tuple(a + way * 0.18), 0.066, enamel("#F4EFE3"), 28), bar(tuple(a - way * 0.05), tuple(a), 0.04, dark(), 24)
    bar(tuple(a + way * 0.2), tuple(a + way * 0.6), 0.03, plain("#33363A", 0.6))
    arms(0.17, 0.56, pose)


def sales_representative(accent, state, pose):
    """A sample case, open to show what's inside."""
    hide = plain("#8A5A38", 0.5)
    body(0.6, 0.24, 0.26, 0.74, hide, 0.03)
    face(0.62, 0.12, state)
    for s in (-1, 1):
        box((0.045, 0.25, 0.49), (s * 0.2, 0, 0.255), plain("#5F3B24", 0.5), bevel=0.004), box((0.07, 0.02, 0.06), (s * 0.2, 0.125, 0.36), plain(BRASS, 0.3, 0.8))
    box((0.6, 0.035, 0.42), (0, -0.12, 0.74), hide, rot=(16, 0, 0), bevel=0.012), box((0.54, 0.012, 0.36), (0, -0.098, 0.77), plain(accent, 0.7), rot=(16, 0, 0), bevel=0)
    for x, high, tone in ((-0.2, 0.17, "#F4EFE3"), (-0.08, 0.24, "#C8962E"), (0.05, 0.14, "#3F6C94"), (0.18, 0.21, "#5F8A5B")):
        cyl(0.045, high, (x, 0.02, 0.74), plain(tone, 0.4), bevel=0.01), cyl(0.024, 0.035, (x, 0.02, 0.74 + high), oak())
    tube([(-0.09, -0.245, 1.13), (-0.08, -0.26, 1.2), (0.08, -0.26, 1.2), (0.09, -0.245, 1.13)], 0.016, plain("#5F3B24", 0.5))
    arms(0.31, 0.6, pose)


def customer_support(accent, state, pose):
    """A telephone switchboard wearing a headset."""
    body(0.44, 0.28, 0.24, 1.06, round_=0.04)
    face(0.94, 0.14, state)
    box((0.36, 0.014, 0.46), (0, 0.138, 0.33), oak(), bevel=0.004)
    jack = [(-0.12 + i * 0.08, 0.38 + k * 0.09) for k in range(4) for i in range(4)]
    for x, z in jack:
        disc(0.018, 0.014, (x, 0.147, z), plain(BRASS, 0.3, 0.8)), disc(0.009, 0.018, (x, 0.147, z), dark())
    for (p, q), tone in (((1, 14), accent), ((4, 11), "#8C3A2C"), ((7, 12), "#33415C")):
        (x0, z0), (x1, z1) = jack[p], jack[q]
        tube([(x0, 0.15, z0), (x0, 0.21, z0 - 0.03), ((x0 + x1) / 2, 0.22, min(z0, z1) - 0.05), (x1, 0.21, z1 - 0.03), (x1, 0.15, z1)], 0.009, plain(tone, 0.5))
    ring(0.265, 0.02, (0, 0, 0.98), dark(), 8, 172)
    for s in (-1, 1):
        disc(0.085, 0.07, (s * 0.262, 0, 0.98), plain(accent, 0.4), (0, 90, 0), bevel=0.02)
    tube([(-0.28, 0.04, 0.94), (-0.27, 0.17, 0.86), (-0.17, 0.23, 0.82)], 0.009, dark()), ball(0.026, (-0.15, 0.235, 0.815), dark(), (1.5, 1, 1))
    arms(0.23, 0.74, pose)


def hr_recruiter(accent, state, pose):
    """A clipboard with a name badge."""
    body(0.3, 0.24, 0.24, 0.6)
    face(0.51, 0.12, state)
    box((0.52, 0.03, 0.72), (0, 0.0, 0.62), oak("z"), rot=(5, 0, 0), bevel=0.014)
    box((0.44, 0.008, 0.6), (0, 0.022, 0.66), plain("#FBF8EF", 0.75), rot=(5, 0, 0), bevel=0)
    box((0.2, 0.05, 0.07), (0, -0.01, 1.29), metal(), bevel=0.012), ring(0.035, 0.01, (0, -0.02, 1.38), metal())
    ball(0.055, (-0.1, 0.0, 1.17), plain(accent, 0.5), (1, 0.14, 1)), ball(0.085, (-0.1, 0.008, 1.05), plain(accent, 0.5), (1, 0.1, 0.62))
    for k in range(6):
        z, wide = (1.18, 1.12, 1.06, 0.92, 0.86, 0.8)[k], 0.14 if k < 3 else 0.32
        box((wide, 0.005, 0.014), (0.1 if k < 3 else 0, 0.056 - (z - 0.62) * 0.0875 - 0.0, z), plain("#77787B", 0.7), rot=(5, 0, 0), bevel=0)
    tube([(0.12, 0.06, 0.8), (0.17, 0.1, 0.72), (0.2, 0.13, 0.64)], 0.008, plain(accent, 0.5))
    box((0.12, 0.012, 0.16), (0.215, 0.14, 0.47), plain("#FBF8EF", 0.5), bevel=0.004), box((0.12, 0.014, 0.04), (0.215, 0.14, 0.59), plain("#33415C", 0.5), bevel=0.004)
    arms(0.16, 0.53, pose)


def legal_assistant(accent, state, pose):
    """A big rubber stamp on a stack of ledgers."""
    for z, w, tone in ((0.24, 0.54, "#33415C"), (0.345, 0.5, "#6B2F2A")):
        box((w, 0.34, 0.1), (0, 0, z), plain(tone, 0.5), bevel=0.012), box((w - 0.04, 0.012, 0.07), (0, 0.166, z + 0.015), plain("#EFE7D3", 0.8), bevel=0)
    body(0.4, 0.27, 0.45, 0.72)
    face(0.6, 0.135, state)
    box((0.5, 0.3, 0.05), (0, 0, 0.72), plain(accent, 0.45), bevel=0.01)
    cyl(0.11, 0.06, (0, 0, 0.77), oak("z"), top=0.055), cyl(0.05, 0.2, (0, 0, 0.82), oak("z"), top=0.062), ball(0.125, (0, 0, 1.1), oak("z"), (1, 1, 0.92))
    ring(0.062, 0.012, (0, 0, 0.99), plain(BRASS, 0.3, 0.8), flat=True)
    arms(0.21, 0.63, pose)


def executive_assistant(accent, state, pose):
    """A desk bell on a calendar."""
    body(0.38, 0.28, 0.24, 0.64)
    face(0.54, 0.14, state)
    verts = [(x, y, z) for x in (-0.26, 0.26) for y, z in ((0.17, 0.66), (-0.17, 0.66), (0.0, 1.02))]
    mesh(("tent",), verts, [(0, 1, 2), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)], plain("#FBF8EF", 0.7), 0)
    def on(z):
        return 0.17 * (1.02 - z) / 0.36 + 0.004
    box((0.5, 0.008, 0.07), (0, on(0.95), 0.915), plain(accent, 0.5), rot=(25, 0, 0), bevel=0)
    for i in range(6):
        for k in range(3):
            z = 0.87 - k * 0.075
            box((0.05, 0.006, 0.048), (-0.195 + i * 0.078, on(z), z - 0.024), plain("#C8962E" if (i, k) == (3, 1) else "#C9CDD0", 0.6), rot=(25, 0, 0), bevel=0)
    cyl(0.17, 0.02, (0, 0, 1.03), dark(), bevel=0.005)
    ball(0.155, (0, 0, 1.055), plain(BRASS, 0.22, 0.85), (1, 1, 0.88)), cyl(0.014, 0.04, (0, 0, 1.18), metal()), cyl(0.03, 0.02, (0, 0, 1.215), metal(), bevel=0.005)
    arms(0.2, 0.56, pose)


def intern(accent, state, pose):
    """A little cart, loaded with parcels."""
    body(0.3, 0.26, 0.24, 0.5)
    face(0.4, 0.13, state)
    box((0.62, 0.46, 0.04), (0, 0, 0.51), oak(), bevel=0.01)
    for s in (-1, 1):
        for z in (0.62, 0.7):
            bar((-0.3, s * 0.22, z), (0.3, s * 0.22, z), 0.01, metal())
            bar((s * 0.3, -0.22, z), (s * 0.3, 0.22, z), 0.01, metal())
        for y in (-0.22, 0.22):
            bar((s * 0.3, y, 0.53), (s * 0.3, y, 0.71), 0.012, metal())
        bar((s * 0.2, -0.24, 0.53), (s * 0.2, -0.36, 0.96), 0.014, plain(accent, 0.4))
    bar((-0.22, -0.36, 0.96), (0.22, -0.36, 0.96), 0.02, oak())
    for x, y, w, h, tone, turn in ((-0.14, 0.02, 0.24, 0.2, "#C8A877", 6), (0.14, 0.0, 0.22, 0.28, "#B08A5B", -8), (-0.13, 0.02, 0.17, 0.13, "#F4EFE3", -14)):
        z = 0.55 if h > 0.15 else 0.75
        box((w, w, h), (x, y, z), plain(tone, 0.8), rot=(0, 0, turn), bevel=0.005), box((0.03, w + 0.006, h + 0.004), (x, y, z), plain(accent, 0.6), rot=(0, 0, turn), bevel=0)
    arms(0.16, 0.46, "rest" if pose == "type" else pose)


BOTS = {f.__name__: f for f in (
    ceo, chief_of_staff, product_manager, business_analyst, ux_researcher, ui_ux_designer, brand_designer, tech_lead, frontend_developer, backend_developer,
    mobile_developer, devops_engineer, security_engineer, qa_engineer, technical_writer, data_analyst, data_engineer, ml_engineer, market_researcher,
    financial_analyst, operations_manager, strategy, marketing_manager, content_writer, seo_specialist, social_media_manager, sales_representative,
    customer_support, hr_recruiter, legal_assistant, executive_assistant, intern)}


def toolbot(role, accent, state="work", pose="rest", new=False, docked=False):
    """`new`: a temporary hire's tag, which comes off when they leave."""
    def build():
        wheels(accent)
        neck(0.2, 0.3, 0.09)
        _up[0] = RISE if docked else 0.0
        if docked:
            neck(0.2, 0.56, 0.055), cyl(0.085, 0.03, (0, 0, 0.36), dark())
        with at(0, 0, _up[0]):
            BOTS[role](accent, state, pose)
        _up[0] = 0.0
        if new:
            tube([(-0.2, 0.17, 0.5), (-0.25, 0.23, 0.44), (-0.26, 0.24, 0.4)], 0.005, dark())
            box((0.17, 0.012, 0.09), (-0.26, 0.245, 0.31), plain("#F4EFE3", 0.6), rot=(0, 8, 0), bevel=0.004)
            write("NEW", 0.045, dark(), (-0.26, 0.253, 0.332), rot=(90, 0, 180), bold=0.6)
    prop(("toolbot", role, accent, state, pose, new, docked), build)


def pad(accent, wide=0.36):
    """A charging pad, flush with the floor."""
    cyl(wide, 0.006, (0, 0, 0), plain(accent, 0.6), sides=48), cyl(wide - 0.03, 0.008, (0, 0, 0), plain("#3A3D40", 0.55), sides=48)
    for s in (-1, 1):
        box((0.05, 0.2, 0.003), (s * 0.09, 0, 0.008), plain(BRASS, 0.3, 0.8), bevel=0)
