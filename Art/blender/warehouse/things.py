"""Furniture and plants. Each is built once and placed as an instance."""
import math
import random

from mathutils import Matrix, Vector

import base
import paint
from base import at, ball, bar, box, cached, cyl, mesh, prop, put, slab, tube
from paint import cloth, glow, leaf, plain, wood

BLACK, OAK = "#232527", ("#B98754", "#8E6137")


def steel():
    return plain(BLACK, 0.42, 0.3)


def timber(along="x"):
    tone = {"a": OAK, "b": ("#CDB48C", "#B1946A"), "c": ("#A9703F", "#774824")}[paint.LOOK[0]]
    return wood(*tone, along)


def panel(w, h, kind, seed, power):
    """A flat picture facing -y, its base centre on the spot, with proper UVs."""
    import bpy
    key = ("panel", round(w, 3), round(h, 3))
    if key not in base._mesh:
        data = bpy.data.meshes.new("panel")
        data.from_pydata([(-w / 2, 0, 0), (w / 2, 0, 0), (w / 2, 0, h), (-w / 2, 0, h)], [], [(0, 1, 2, 3)])
        uv = data.uv_layers.new()
        for i, c in enumerate(((0, 0), (1, 0), (1, 1), (0, 1))):
            uv.data[i].uv = c
        base._mesh[key] = data
    return put(base._mesh[key], paint.screen(kind, seed, power))


def monitor(kind, seed, power):
    def build():
        cyl(0.1, 0.012, (0, 0.05, 0), steel(), bevel=0.003)
        box((0.045, 0.02, 0.34), (0, 0.06, 0), steel())
        box((0.62, 0.022, 0.365), (0, 0.03, 0.14), plain("#1B1C1E", 0.35), bevel=0.006)
        with at(0, 0.0182, 0.15):
            panel(0.6, 0.345, kind, seed, power)
    prop(("monitor", kind, seed, power), build)


def chair(color="#3A3C40"):
    def build():
        soft, frame = cloth(color, 180.0), plain("#2A2B2E", 0.45)
        box((0.48, 0.46, 0.07), (0, 0, 0.43), soft, bevel=0.03, segments=4)
        # A curved back
        n, rows, verts, faces = 8, 6, [], []
        for r in range(rows + 1):
            z = 0.58 + r * 0.075
            half = 0.215 - 0.05 * (r / rows) ** 3
            for i in range(n + 1):
                u = i / n * 2 - 1
                verts.append((u * half, -0.235 - 0.012 * r + 0.055 * u * u + 0.02 * math.sin(r / rows * 3.14), z))
        for r in range(rows):
            for i in range(n):
                a = r * (n + 1) + i
                faces.append((a, a + 1, a + n + 2, a + n + 1))
        thing = mesh(("chair back",), verts, faces, soft)
        thick = thing.modifiers.new("thick", "SOLIDIFY")
        thick.thickness = 0.022
        bar((0, -0.26, 0.6), (0, -0.2, 0.42), 0.022, frame)
        for s in (-1, 1):
            tube([(s * 0.22, -0.06, 0.46), (s * 0.29, -0.06, 0.5), (s * 0.29, -0.06, 0.66)], 0.013, frame)
            box((0.06, 0.24, 0.025), (s * 0.29, -0.02, 0.66), frame, bevel=0.01)
        cyl(0.026, 0.3, (0, 0, 0.13), plain("#8A8C8F", 0.3, 0.8))
        for i in range(5):
            a = i * 1.2566 + 0.3
            x, y = 0.29 * math.cos(a), 0.29 * math.sin(a)
            bar((0, 0, 0.12), (x, y, 0.075), 0.017, frame)
            cyl(0.03, 0.035, (x, y - 0.017, 0.032), frame, rot=(90, 0, a * 57.3), sides=14)
    prop(("chair", color), build)


def desklamp(on):
    def build():
        s = steel()
        cyl(0.075, 0.015, (0, 0, 0), s, bevel=0.004)
        bar((0, 0, 0.01), (0, -0.06, 0.3), 0.007, s)
        bar((0, -0.06, 0.3), (0, 0.16, 0.42), 0.007, s)
        cyl(0.062, 0.07, (0, 0.18, 0.37), s, top=0.025, rot=(14, 0, 0))
        if on:
            ball(0.028, (0, 0.18, 0.372), glow("#FFD3A0", 25.0))
            base.lamp("SPOT", (0, 0.18, 0.355), 9.0, "#FFC588", 0.04, 125)
    prop(("desklamp", on), build)


def table(seats=3, deep=1.5, night=False, long=None):
    """A long wooden desk along x; its centre is the spot."""
    long = long or seats * 1.55 + 0.15

    def build():
        raw = paint.LOOK[0] == "b"
        box((long, deep, 0.045), (0, 0, 0.695), timber(), bevel=0.006, segments=3)
        for x in ([-long / 2 + 0.35, 0, long / 2 - 0.35] if long > 4 else [-long / 2 + 0.25, long / 2 - 0.25]):
            if raw:  # trestles
                for y in (-deep / 2 + 0.15, deep / 2 - 0.15):
                    for s in (-1, 1):
                        bar((x + s * 0.18, y, 0), (x + s * 0.04, y, 0.68), 0.02, wood("#CDB48C", "#B1946A", "z"), 4)
                box((0.12, deep - 0.1, 0.05), (x, 0, 0.645), wood("#CDB48C", "#B1946A", "y"))
            else:
                for y in (-deep / 2 + 0.08, deep / 2 - 0.08):
                    box((0.05, 0.05, 0.69), (x, y, 0), steel())
                box((0.05, deep - 0.16, 0.05), (x, 0, 0.64), steel())
        if not raw:
            box((long - 0.7, 0.03, 0.05), (0, 0, 0.645), steel())
        box((long - 0.9, 0.18, 0.05), (0, 0, 0.56), plain("#2A2B2E", 0.6))
    prop(("table", seats, deep, long), build)


def clutter(seed, accent):
    """What a person keeps on their part of the desk; the spot is the desk edge in front of them."""
    pick = random.Random(seed)
    box((0.42, 0.13, 0.014), (0, 0.2, 0), plain("#D9D9D6" if seed % 2 else "#2D2E31", 0.5), bevel=0.005)
    with at(0.3, 0.2):
        ball(0.03, (0, 0, 0.012), plain("#D9D9D6" if seed % 2 else "#2D2E31", 0.4), (1, 1.7, 0.6))
    side = pick.choice((-1, 1))
    if pick.random() < 0.75:
        cyl(0.04, 0.095, (side * 0.42, 0.3, 0), plain(pick.choice(("#F0EEE9", accent, "#5B5E62")), 0.35), bevel=0.004)
    if pick.random() < 0.7:
        box((0.17, 0.24, 0.018), (-side * 0.46, 0.2, 0), plain(pick.choice(("#26282A", "#C9BBA3", "#7E8B94", "#F0EEE9")), 0.7), rot=(0, 0, pick.uniform(-18, 18)))
    if pick.random() < 0.35:
        for i in range(pick.randint(2, 4)):
            box((0.2, 0.27, 0.025), (-side * 0.52, 0.5, i * 0.026), plain(pick.choice(("#8C3A2C", "#33415C", "#D9D2C3", "#5E6248", "#C8962E")), 0.7), rot=(0, 0, pick.uniform(-8, 8)))
    if pick.random() < 0.3:
        with at(side * 0.55, 0.52):
            bush(seed % 3, 0.32)


def stool():
    def build():
        cyl(0.18, 0.04, (0, 0, 0.68), timber(), bevel=0.008)
        for i in range(4):
            a = i * 1.5708 + 0.785
            bar((0.1 * math.cos(a), 0.1 * math.sin(a), 0.68), (0.2 * math.cos(a), 0.2 * math.sin(a), 0), 0.012, steel())
        tube([(0.165 * math.cos(i * 0.4488), 0.165 * math.sin(i * 0.4488), 0.25) for i in range(14)], 0.008, steel(), closed=True)
    prop(("stool",), build)


# ---- Soft things

def cushion(color, size=0.48):
    def build(shape):
        n, both = 14, {}
        for side in (1, -1):
            for i in range(n + 1):
                for k in range(n + 1):
                    u, v = i / n * 2 - 1, k / n * 2 - 1
                    rim = max(abs(u), abs(v)) > 0.999
                    if rim and side < 0:
                        both[side, i, k] = both[1, i, k]
                        continue
                    puff = 0.17 * ((1 - u ** 4) * (1 - v ** 4)) ** 0.55
                    pinch = 1 - 0.07 * (1 - (abs(u) * abs(v)) ** 1.5)
                    both[side, i, k] = shape.verts.new((u * 0.5 * pinch, side * puff, v * 0.5 * pinch))
            for i in range(n):
                for k in range(n):
                    shape.faces.new([both[side, a, b] for a, b in ((i, k), (i + 1, k), (i + 1, k + 1), (i, k + 1))])
        import bmesh
        bmesh.ops.recalc_face_normals(shape, faces=shape.faces)
    put(cached(("cushion",), build, 180), cloth(color), (0, 0, size * 0.48), scale=(size,) * 3)


def sofa(units=3, corner=None, color="#4B4C4F"):
    """A modular sofa along x facing +y; `corner` ('left' or 'right') adds a chaise."""
    def build():
        soft, leg = cloth(color, 220.0, 0.22), steel()
        w = 0.92
        start = -units * w / 2
        for i in range(units):
            x = start + w * (i + 0.5)
            long = 1.65 if (corner == "left" and i == 0) or (corner == "right" and i == units - 1) else 0.95
            box((w - 0.004, long, 0.2), (x, long / 2 - 0.475, 0.1), soft, bevel=0.025, segments=3)
            box((w - 0.012, long - 0.24, 0.17), (x, long / 2 - 0.475 + 0.12, 0.29), soft, bevel=0.055, segments=5)
            box((w - 0.004, 0.22, 0.42), (x, -0.365, 0.29), soft, bevel=0.05, segments=4)
            box((w - 0.03, 0.17, 0.4), (x, -0.2, 0.43), soft, rot=(9, 0, 0), bevel=0.07, segments=5)
        for s in (-1, 1):
            if not (corner == "left" and s < 0) and not (corner == "right" and s > 0):
                box((0.2, 0.95, 0.5), (s * (units * w / 2 + 0.1), 0, 0.1), soft, bevel=0.05, segments=4)
        for x in (start + 0.06, -start - 0.06):
            for y in (-0.4, 0.38):
                box((0.04, 0.04, 0.1), (x, y, 0), leg)
    prop(("sofa", units, corner, color), build)


def armchair(color="#7C8288"):
    def build():
        soft, n, rows, verts, faces = cloth(color, 200.0), 16, 8, [], []
        for r in range(rows + 1):
            t = r / rows
            for i in range(n + 1):
                a = math.radians(200 + 140 * i / n)
                back = math.sin(math.radians(180 * i / n))
                high = 0.3 + (0.12 + 0.55 * back ** 1.5) * t
                out = 0.34 + 0.06 * t
                verts.append((out * math.cos(a) * 1.05, out * math.sin(a) * 1.0 - 0.02 - 0.14 * t * back, high))
        for r in range(rows):
            for i in range(n):
                a = r * (n + 1) + i
                faces.append((a, a + 1, a + n + 2, a + n + 1))
        shell = mesh(("armchair",), verts, faces, soft)
        thick = shell.modifiers.new("thick", "SOLIDIFY")
        thick.thickness = 0.05
        round_ = shell.modifiers.new("round", "BEVEL")
        round_.width, round_.segments = 0.018, 3
        box((0.62, 0.6, 0.15), (0, 0.02, 0.29), soft, bevel=0.07, segments=5)
        for i in range(4):
            a = i * 1.5708 + 0.785
            bar((0.05 * math.cos(a), 0.05 * math.sin(a), 0.3), (0.33 * math.cos(a), 0.33 * math.sin(a), 0), 0.013, steel())
    prop(("armchair", color), build)


def pouf(color="#B08A5B"):
    def build():
        ball(0.3, (0, 0, 0.19), cloth(color, 90.0, 0.35), (1, 1, 0.64))
        for i in range(12):
            a = i * 0.5236
            tube([(0.302 * math.cos(a) * math.sin(t), 0.302 * math.sin(a) * math.sin(t), 0.19 + 0.194 * math.cos(t)) for t in [0.15 + k * 0.28 for k in range(11)]], 0.004, plain("#7A5D3B", 0.9))
    prop(("pouf", color), build)


def lowtable(r=0.45, high=0.34):
    def build():
        cyl(r, 0.035, (0, 0, high - 0.035), timber(), bevel=0.008, sides=48)
        for i in range(3):
            a = i * 2.094 + 0.4
            bar((r * 0.5 * math.cos(a), r * 0.5 * math.sin(a), high - 0.03), (r * 0.78 * math.cos(a), r * 0.78 * math.sin(a), 0), 0.018, timber("z"))
    prop(("lowtable", r, high), build)


def rug(w, d, color="#D9D1C2", band="#8B8478", style="plain", turn=0):
    box((w, d, 0.016), (0, 0, 0.0), paint.rug(color, band, style), rot=(0, 0, turn), bevel=0.006)


# ---- Shelves

def cubbies(cols, rows, seed=0, cell=0.36, back=True):
    def build():
        pick, t, deep = random.Random(seed), 0.022, 0.36
        w, h = cols * cell + t, rows * cell + t
        tone = timber()
        for i in range(cols + 1):
            box((t, deep, h), (i * cell - w / 2 + t / 2, 0, 0.08), tone, bevel=0.002)
        for k in range(rows + 1):
            box((w, deep, t), (0, 0, 0.08 + k * cell), tone, bevel=0.002)
        box((w, 0.012, h), (0, deep / 2 - 0.006, 0.08), tone, bevel=0)
        box((w - 0.1, deep - 0.08, 0.08), (0, 0, 0), steel())
        for i in range(cols):
            for k in range(rows):
                x0, z = i * cell - w / 2 + t, 0.08 + k * cell + t
                what = pick.random()
                if what < 0.55:
                    x = x0 + 0.012
                    end = x0 + cell - t - pick.choice((0.02, 0.1, 0.16))
                    while x < end - 0.05:
                        wide, tall = pick.uniform(0.016, 0.042), pick.uniform(0.2, 0.29)
                        box((wide, 0.2, tall), (x + wide / 2, -0.03, z), plain(pick.choice((
                            "#E3DDD0", "#C9BBA3", "#33415C", "#7F4530", "#5E6248", "#26282A", "#8A9AA6", "#B08A5B", "#D9D8D3", "#C8962E")), 0.7), bevel=0.002)
                        x += wide + 0.002
                elif what < 0.68:
                    box((0.24, 0.26, 0.19), (x0 + 0.16, -0.01, z), cloth(pick.choice(("#8E8778", "#4B4C4F", "#B9AD96"))), bevel=0.02, segments=3)
                elif what < 0.8:
                    with at(x0 + 0.16, 0, z):
                        ball(0.115, (0, 0, 0.1), cloth(pick.choice(("#5E6248", "#3C4450", "#A56B52"))), (1.1, 0.8, 0.95))
                        tube([(-0.05, -0.05, 0.17), (-0.03, -0.06, 0.26), (0.03, -0.06, 0.26), (0.05, -0.05, 0.17)], 0.006, plain("#3B2A1C", 0.7))
                elif what < 0.86:
                    with at(x0 + 0.16, -0.03, z):
                        bush(pick.randint(0, 2), 0.24)
    prop(("cubbies", cols, rows, seed), build)


# ---- Plants

def _leaf(key, long, wide, droop, tip=1.6):
    def build(shape):
        n, m, grid = 9, 4, {}
        for i in range(n + 1):
            t = i / n
            half = wide / 2 * math.sin(math.pi * min(1, t ** 0.72)) ** (1 / tip) if 0 < t < 1 else 0.001
            for k in range(m + 1):
                u = k / m * 2 - 1
                grid[i, k] = shape.verts.new((u * half, long * t * (1 - 0.18 * droop * t), -droop * long * t * t * 0.55 + abs(u) * half * 0.32))
        for i in range(n):
            for k in range(m):
                shape.faces.new([grid[a, b] for a, b in ((i, k), (i, k + 1), (i + 1, k + 1), (i + 1, k))])
    return cached(key, build, 180)


def _place(data, material, spot, turn, pitch, scale=1.0):
    thing = put(data, material)
    thing.matrix_world = (base._stack[-1] @ Matrix.Translation(spot) @ Matrix.Rotation(turn, 4, "Z")
                          @ Matrix.Rotation(pitch, 4, "X") @ Matrix.Scale(scale, 4))


def bush(seed=0, high=0.5, pot="#B5694C"):
    """A small potted plant."""
    def build():
        pick = random.Random(seed)
        cyl(0.13, 0.24, (0, 0, 0), plain(pot, 0.75), top=0.17, bevel=0.012)
        cyl(0.155, 0.01, (0, 0, 0.225), plain("#3A2B20", 0.95))
        for i in range(26):
            a, up = i * 2.4, pick.uniform(0.2, 1.25)
            _place(_leaf(("small leaf",), 0.3, 0.13, 0.7), leaf(("#4E7040", "#5F8250", "#43643B")[seed % 3]),
                   (0.05 * math.sin(-a), 0.05 * math.cos(a), 0.25 + 0.2 * up), a, up, pick.uniform(0.8, 1.45))
            bar((0, 0, 0.2), (0.05 * math.sin(-a), 0.05 * math.cos(a), 0.25 + 0.2 * up), 0.004, plain("#5C7A45", 0.6), 5)
    with at(scale=high / 0.8):
        prop(("bush", seed, pot), build)


def paddle(seed=0, pot="#B5694C", square=False):
    """A big broad-leaved plant about 1.5 m high."""
    def build():
        pick = random.Random(seed + 40)
        planter(pot, square)
        for i in range(24):
            a = i * 2.4 + pick.uniform(-0.3, 0.3)
            up = 0.4 + 0.85 * (i / 24) + pick.uniform(-0.08, 0.08)
            out = 0.16 + 0.42 * (1 - i / 24) + pick.uniform(0, 0.08)
            tip = Vector((-math.sin(a) * out, math.cos(a) * out, 0.42 + up * 0.85))
            mid = Vector((tip.x * 0.35, tip.y * 0.35, 0.42 + up * 0.55))
            tube([(tip.x * 0.08, tip.y * 0.08, 0.4), tuple(mid), tuple(tip)], 0.008, plain("#5C7A45", 0.55))
            _place(_leaf(("big leaf",), 0.46, 0.27, 0.85, 1.9), leaf(("#4B6E3D", "#557A46")[i % 2]), tip, a, pick.uniform(0.1, 0.7), pick.uniform(0.75, 1.2))
    prop(("paddle", seed, pot, square), build)


def planter(pot, square=False):
    if square:
        box((0.55, 0.55, 0.44), (0, 0, 0), plain(pot, 0.55), bevel=0.012, segments=3)
        box((0.5, 0.5, 0.01), (0, 0, 0.435), plain("#33261C", 0.95))
    else:
        cyl(0.22, 0.42, (0, 0, 0), plain(pot, 0.78), top=0.29, bevel=0.015, sides=40)
        cyl(0.27, 0.01, (0, 0, 0.405), plain("#33261C", 0.95))


def palm(seed=0, high=2.4, pot="#2A2B2D", square=True):
    """A dracaena: bare canes with tufts of narrow leaves."""
    def build():
        pick = random.Random(seed + 7)
        planter(pot, square)
        for c in range(4):
            a = c * 1.7 + seed
            top = high * (1 - 0.2 * c) - 0.45
            head = Vector((0.13 * math.cos(a) * (1 + c * 0.55), 0.13 * math.sin(a) * (1 + c * 0.55), top))
            tube([(0.08 * math.cos(a), 0.08 * math.sin(a), 0.4), tuple(head * 0.55 + Vector((0, 0, 0.25))), tuple(head)], 0.021, plain("#8A7A5E", 0.9))
            for i in range(54):
                t = i / 54
                _place(_leaf(("blade",), 0.66, 0.05, 1.15, 1.2), leaf(("#47683B", "#5B7D48")[i % 2]), head + Vector((0, 0, -0.42 + 0.44 * t)),
                       i * 2.4 + pick.uniform(-0.2, 0.2), -0.35 + 1.55 * t + pick.uniform(-0.15, 0.15), pick.uniform(0.75, 1.12))
    prop(("palm", seed, high, pot, square), build)


# ---- Odd things that make a place lived in

def pendant(drop, on, power=1000.0):
    """Hangs from z = 0 down to -drop: a white can on a long cable."""
    def build():
        bar((0, 0, 0), (0, 0, -drop), 0.007, plain("#2A2B2D", 0.6), 6)
        cyl(0.13, 0.34, (0, 0, -drop - 0.34), plain("#EFEDE8", 0.45), top=0.12, bevel=0.012)
        cyl(0.115, 0.012, (0, 0, -drop - 0.345), glow("#FFD3A0", 28.0) if on else glow("#FFF1DD", 1.6))
        if on:
            base.lamp("SPOT", (0, 0, -drop - 0.37), power, "#FFCB96", 0.12, 104)
    prop(("pendant", round(drop, 2), on, power), build)


def crate():
    def build():
        ply, dark = wood("#CDB48C", "#B1946A"), wood("#B1946A", "#927650")
        for i in range(4):
            for y in (-0.3, 0.3):
                box((0.78, 0.018, 0.12), (0, y, 0.03 + i * 0.14), ply)
            for x in (-0.39, 0.39):
                box((0.018, 0.6, 0.12), (x, 0, 0.03 + i * 0.14), dark)
        box((0.8, 0.62, 0.02), (0, 0, 0.57), ply)
    prop(("crate",), build)


def bike():
    def build():
        frame, tyre, rim = plain("#6F8C86", 0.35), plain("#1C1D1F", 0.8), plain("#A9ABAD", 0.3, 0.9)
        for x in (-0.52, 0.52):
            ring = [(x + 0.33 * math.cos(i * 0.1963), 0, 0.34 + 0.33 * math.sin(i * 0.1963)) for i in range(32)]
            tube(ring, 0.016, tyre, closed=True)
            for i in range(14):
                bar((x, 0, 0.34), ring[(i * 2) % 32], 0.0016, rim, 4)
        s, b, h, r, f = (-0.18, 0, 0.8), (-0.08, 0, 0.3), (0.36, 0, 0.82), (-0.52, 0, 0.34), (0.52, 0, 0.34)
        for p, q in ((s, b), (s, h), (b, (0.39, 0, 0.72)), (b, r), (r, s), (h, f), (s, (-0.2, 0, 0.92))):
            bar(p, q, 0.015, frame)
        box((0.09, 0.14, 0.045), (-0.21, 0, 0.92), tyre, bevel=0.02)
        bar((0.36, 0, 0.82), (0.33, 0, 0.98), 0.012, rim)
        tube([(0.2, 0.2, 0.99), (0.33, 0.12, 1.0), (0.33, -0.12, 1.0), (0.2, -0.2, 0.99)], 0.012, tyre)
        cyl(0.08, 0.01, (-0.08, 0.02, 0.3), rim, rot=(90, 0, 0))
    prop(("bike",), build)
