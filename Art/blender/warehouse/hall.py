"""The warehouse and everything in it. x runs across (0 is the middle), y runs down the hall, in metres."""
import math
import random

import base
import paint
import things as T
from base import at, ball, bar, beam, box, cyl, hidden, lamp, mesh, put, slab, tube
from letters import width, write
from paint import cloth, glass, glow, old, plain, planks, tin, wood
from people import dog, person

BAY, BAYS = 6.0, 8
LONG = BAY * BAYS          # 48 m
HALF, NAVE = 13.0, 7.6     # outer wall and column line
EAVE, RIDGE = 9.6, 14.8
DECK = 4.4                 # mezzanine floor
SKY = 2.1                  # half the skylight's width

ACCENT = {"Leadership": "#33415C", "Product": "#5F8A5B", "Design": "#82639E", "Engineering": "#3F6C94", "Data": "#3C8983",
          "Business": "#85873F", "Marketing & sales": "#B2587A", "People & admin": "#86A2BA"}
# Where the badges and marks of the overlay go: name -> (spot, working, waiting)
BADGES, MARKS = {}, []


def look():
    return paint.LOOK[0]


def slope(x):
    return RIDGE - (RIDGE - EAVE) * abs(x) / HALF


def column_paint():
    return {"a": old("#C9C4A2", "#7F4A33", 0.60), "b": old("#8F9A94", "#6E4030", 0.54), "c": old("#C9B98C", "#83482E", 0.60)}[look()]


def girder_paint():
    return {"a": old("#7A4434", "#B7A898", 0.60, 1.6), "b": old("#5B5552", "#7F4A33", 0.56, 1.6), "c": old("#7A4030", "#B49A80", 0.61, 1.6)}[look()]


def truss_paint():
    return {"a": old("#A79C8C", "#6E4231", 0.60), "b": old("#6E6C69", "#6B3F2F", 0.55), "c": old("#A08C74", "#6E4231", 0.60)}[look()]


# ---- The building

def arch(cx, z0, w, h, n=14):
    r = w / 2
    return [(cx - r, z0), (cx + r, z0)] + [(cx + r * math.cos(math.pi * i / n), z0 + h - r + r * math.sin(math.pi * i / n)) for i in range(n + 1)]


def square(cx, z0, w, h):
    return [(cx - w / 2, z0), (cx + w / 2, z0), (cx + w / 2, z0 + h), (cx - w / 2, z0 + h)]


def glazing(cx, z0, w, h, cols, rows, arched=False):
    """Steel bars and glass in a window of the wall standing on the current spot (wall along x)."""
    s = plain("#2B2D2F", 0.45, 0.3)
    r = w / 2

    def top(x):
        return h - r + math.sqrt(max(r * r - x * x, 0)) if arched else h
    for i in range(cols + 1):
        x = -w / 2 + w * i / cols
        bar((cx + x, 0, z0), (cx + x, 0, z0 + max(top(x), 0.05)), 0.018 if 0 < i < cols else 0.032, s, 4)
    for k in range(rows + 1):
        z = h * k / rows
        reach = r if not arched or z < h - r else math.sqrt(max(r * r - (z - h + r) ** 2, 0))
        if reach > 0.1:
            bar((cx - reach, 0, z0 + z), (cx + reach, 0, z0 + z), 0.018 if 0 < k < rows else 0.032, s, 4)
    if arched:
        tube([(cx + x, 0, z0 + z - z0) for x, z in [(p[0] - cx, p[1]) for p in arch(cx, z0, w, h)[1:]]], 0.035, s)
    slab(square(cx, z0, w, h) if not arched else arch(cx, z0, w, h), [], 0.008, glass(mirror=0.8), rot=(90, 0, 0))


def shell(cut):
    """Floor, walls, roof. With `cut`, the camera doesn't see the roof or the near end; light and reflections still do."""
    kind = {"a": "whitewash", "b": "block", "c": "brick"}[look()]
    box((HALF * 2 + 0.6, LONG + 0.6, 0.2), (0, LONG / 2, -0.2), paint.floor(), bevel=0)
    box((400, 400, 0.1), (0, 100, -0.32), paint.yard(NIGHT[0]), bevel=0)
    # Long walls: tall steel windows above the mezzanine, smaller ones below. Drawn along x, then stood along y.
    for side in (-1, 1):
        holes, panes = [], []
        for i in range(BAYS):
            c = BAY * (i + 0.5)
            if side < 0 and i == 0:
                holes.append(square(c, 0.02, 4.6, 5.0))  # the sliding door
                holes.append(square(c, 5.9, 4.4, 3.1))
                panes.append((c, 5.9, 4.4, 3.1, 6, 4))
                continue
            holes.append(square(c, 5.3, 4.4, 3.7))
            panes.append((c, 5.3, 4.4, 3.7, 6, 5))
            holes.append(square(c, 0.95, 3.9, 2.75))
            panes.append((c, 0.95, 3.9, 2.75, 5, 3))
        with at(side * (HALF + 0.17), 0, 0, 90):
            slab([(0, 0), (LONG, 0), (LONG, EAVE), (0, EAVE)], holes, 0.34, paint.wall(kind, "y"), rot=(90, 0, 0))
            for p in panes:
                glazing(*p)
    # End walls, with the gable. The far one has the arched windows.
    face = [(-HALF, 0), (HALF, 0), (HALF, EAVE), (0, RIDGE), (-HALF, EAVE)]
    with at(0, LONG + 0.17):
        spots = [(-4.3, 5.35, 2.9, 4.4), (0, 5.35, 2.9, 5.4), (4.3, 5.35, 2.9, 4.4), (-4.3, 0.3, 2.9, 3.5), (0, 0.3, 2.9, 3.5),
                 (4.3, 0.3, 2.9, 3.5), (-10.3, 5.35, 2.6, 3.6), (10.3, 5.35, 2.6, 3.6), (-10.3, 0.3, 2.6, 3.3), (10.3, 0.3, 2.6, 3.3)]
        slab(face, [arch(*s) for s in spots], 0.34, paint.wall({"a": "whitewash", "b": "block", "c": "brick"}[look()], "x"), rot=(90, 0, 0))
        for s in spots:
            glazing(*s, 4, 6, True)
    with hidden(cut):
        with at(0, -1.1 if cut else -0.17):  # stood back when hidden, so it doesn't draw a black line on the floor
            slab(face, [square(0, 5.3, 9, 3.4)], 0.34, paint.wall(kind, "x"), rot=(90, 0, 0))
            glazing(0, 5.3, 9, 3.4, 12, 4)
    roof(cut)
    for i in range(BAYS + 1):
        with hidden(cut and i < 4):  # the trusses over the near half would cover the floor
            truss(i * BAY)


def roof(cut):
    wave, n = 0.19, int(LONG / 0.19 * 6)
    for side in (-1, 1):
        a, b = (side * SKY, slope(SKY) + 0.2), (side * (HALF + 0.5), slope(HALF + 0.5) + 0.2)
        verts, faces = [], []
        for i in range(n + 1):
            y = LONG * i / n
            up = 0.028 * math.sin(2 * math.pi * y / wave)
            verts += [(a[0], y, a[1] + up), (b[0], y, b[1] + up)]
        for i in range(n):
            faces.append((2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2))
        with hidden(cut):
            mesh(("roof", side), verts, faces, tin("light" if side < 0 or look() == "c" else "dark"), 180)
    # Purlins, and the skylight's bars and glass
    s = truss_paint()
    with hidden(cut):
        for side in (-1, 1):
            for k in range(1, 8):
                x = side * (SKY + (HALF - SKY) * k / 7.5)
                box((0.07, LONG, 0.13), (x, LONG / 2, slope(x) + 0.03), s, bevel=0)
            box((0.12, LONG, 0.26), (side * SKY, LONG / 2, slope(SKY) + 0.05), plain("#2B2D2F", 0.5), bevel=0)
            for i in range(int(LONG / 1.0) + 1):
                before = base.HIDE[0]
                base.HIDE[0] = cut and i < 21
                bar((side * SKY, i * 1.0, slope(SKY) + 0.3), (0, i * 1.0, RIDGE + 0.32), 0.02 if i % 6 else 0.04, plain("#2B2D2F", 0.5), 4)
                base.HIDE[0] = before
        box((0.12, LONG, 0.16), (0, LONG / 2, RIDGE + 0.22), plain("#2B2D2F", 0.5), bevel=0)
    with hidden(cut):
        for side in (-1, 1):
            mesh(("sky", side), [(0, 0, RIDGE + 0.34), (side * SKY, 0, slope(SKY) + 0.32), (side * SKY, LONG, slope(SKY) + 0.32), (0, LONG, RIDGE + 0.34)],
                 [(0, 1, 2, 3)], glass("#F2F6F6", 0.6))


def truss(y):
    s, low = truss_paint(), EAVE + 0.35
    knots = [0, 3.2, 6.4, 9.6, HALF]
    for side in (-1, 1):
        beam((side * HALF, y, slope(HALF) - 0.12), (side * 0.05, y, RIDGE - 0.12), 0.16, 0.24, s)
        for a, b in zip(knots, knots[1:]):
            up, down = slope(a) - 0.2, low
            if a:
                bar((side * a, y, up), (side * a, y, down), 0.035, s, 4)
            if b < HALF:
                bar((side * a, y, down), (side * b, y, slope(b) - 0.2), 0.03, s, 4)
    bar((-HALF, y, low), (HALF, y, low), 0.05, s, 4)
    bar((0, y, RIDGE - 0.2), (0, y, low), 0.035, s, 4)


def rivets(points, face, material, r=0.017):
    """Many rivet heads in one mesh; `face` is the way they point."""
    from mathutils import Vector
    verts, faces = [], []
    f = Vector(face)
    u = f.orthogonal().normalized()
    v = f.cross(u)
    for p in points:
        p, at_ = Vector(p), len(verts)
        for ring, (rad, up) in enumerate(((1, 0), (0.72, 0.6))):
            for i in range(6):
                a = i * math.pi / 3
                verts.append(tuple(p + (u * math.cos(a) + v * math.sin(a)) * r * rad + f * r * up))
        for i in range(6):
            faces.append((at_ + i, at_ + (i + 1) % 6, at_ + 6 + (i + 1) % 6, at_ + 6 + i))
        faces.append(tuple(at_ + 6 + i for i in range(6)))
    import bpy
    data = bpy.data.meshes.new("rivets")
    data.from_pydata(verts, [], faces)
    put(data, material)


def columns(cut):
    c, g = column_paint(), girder_paint()
    for side in (-1, 1):
        x = side * NAVE
        for i in range(BAYS + 1):
            y = min(max(i * BAY, 0.25), LONG - 0.25)
            with at(x, y):
                for dy in (-0.17, 0.17):
                    box((0.36, 0.028, 8.0), (0, dy, 0), c, bevel=0.003)
                box((0.026, 0.32, 8.0), (0, 0, 0), c, bevel=0)
                box((0.52, 0.5, 0.05), (0, 0, 0), c)
                for k in range(3):  # cover plates
                    box((0.4, 0.4, 0.34), (0, 0, 1.0 + k * 3.1) if k else (0, 0, 0.05), c, bevel=0.004)
                rivets([(sx * 0.14, -0.186, 0.2 + k * 0.17) for sx in (-1, 1) for k in range(46)], (0, -1, 0), c)
                # The stencilled bay number
                if i:
                    box((0.34, 0.006, 0.42), (0, -0.187, 2.02), plain("#E9E4D4", 0.7), bevel=0)
                    write(str(i), 0.26, plain("#26282A", 0.7), (0, -0.192, 2.10), bold=0.5)
        # The crane's girder, on the column tops
        beam((x, 0, 8.32), (x, LONG, 8.32), 0.34, 0.72, g)
        rivets([(x - side * 0.03, 0.15 + k * 0.2, z) for k in range(int(LONG / 0.2)) for z in (8.1, 8.54)], (-side, 0, 0), g, 0.019)
        for k in range(int(LONG / 1.5)):
            box((0.12, 0.03, 0.58), (x - side * 0.09, 0.75 + k * 1.5, 8.03), g, bevel=0)
        box((0.07, LONG, 0.07), (x, LONG / 2, 8.68), plain("#4A4746", 0.4, 0.8), bevel=0)
        for i in range(BAYS + 1):
            with hidden(cut and i < 5):
                bar((x, i * BAY, 8.7), (side * HALF, i * BAY, 8.7), 0.06, truss_paint(), 4)


def crane(y):
    yellow = old("#D09A22", "#6E4A2A", 0.66, 1.8)
    with at(0, y, 0):
        for dy in (-0.75, 0.75):
            beam((-NAVE, dy, 9.12), (NAVE, dy, 9.12), 0.3, 0.62, yellow)
            rivets([(-7.4 + k * 0.2, dy - 0.03 , z) for k in range(75) for z in (8.93, 9.31)], (0, -1, 0), yellow)
            for k in range(11):
                box((0.03, 0.12, 0.5), (-7 + k * 1.4, dy - 0.08, 8.87), yellow, bevel=0)
        for side in (-1, 1):
            box((0.34, 2.5, 0.34), (side * NAVE, 0, 8.74), yellow, bevel=0.02)
            for dy in (-0.95, 0.95):
                cyl(0.2, 0.12, (side * NAVE, dy, 8.72), plain("#3A3A3B", 0.4, 0.7), rot=(0, 90, 0))
        with at(1.6, 0, 9.43):  # the trolley and its winch
            box((1.7, 1.9, 0.16), (0, 0, 0), yellow, bevel=0.01)
            cyl(0.27, 1.0, (-0.15, 0, -0.1 + 0.05), plain("#4A3D30", 0.6, 0.4), rot=(90, 0, 0))
            box((0.5, 0.5, 0.55), (0.52, 0.3, 0.16), yellow, bevel=0.03)
            cyl(0.2, 0.55, (0.5, -0.45, 0.12), plain("#3C4A44", 0.5), rot=(90, 0, 0))
        for dx in (-0.12, 0.12):
            bar((1.6 + dx, 0, 9.4), (1.6 + dx * 0.7, 0, 7.55), 0.012, plain("#2A2A2B", 0.5, 0.6))
        box((0.42, 0.24, 0.5), (1.6, 0, 7.1), yellow, bevel=0.05, segments=3)
        tube([(1.6 + 0.02 + 0.17 * math.sin(a), 0, 6.84 - 0.17 * math.cos(a) + 0.0) for a in [math.radians(v) for v in range(-60, 200, 20)]] + [(1.6, 0, 7.12)],
             0.04, plain("#2F2D2B", 0.5, 0.6))
        box((0.95, 0.03, 0.42), (-4.6, -0.93, 8.90), plain("#E9E4D4", 0.7), bevel=0)
        write("12", 0.28, plain("#26282A", 0.7), (-4.6, -0.95, 8.97), bold=0.5)
        with at(-5.9, -0.1, 7.35):  # the driver's cab
            box((1.15, 1.2, 0.08), (0, 0, 0), yellow)
            box((1.15, 1.2, 0.7), (0, 0, 0.05), yellow, bevel=0.01)
            for sx in (-1, 1):
                for sy in (-1, 1):
                    bar((sx * 0.54, sy * 0.56, 0.7), (sx * 0.54, sy * 0.56, 1.45), 0.025, yellow, 4)
            box((1.2, 1.25, 0.05), (0, 0, 1.4), yellow)


def railing(a, b):
    """Thin black posts and bars along the current spot's x, from a to b."""
    s, n = plain("#232527", 0.42, 0.3), max(1, round((b - a) / 1.5))
    for i in range(n + 1):
        x = a + (b - a) * i / n
        box((0.012, 0.05, 1.08), (x, 0, 0), s, bevel=0)
    for k in range(7):
        bar((a, 0, 0.14 + k * 0.125), (b, 0, 0.14 + k * 0.125), 0.005, s, 5)
    box((b - a, 0.055, 0.035), ((a + b) / 2, 0, 1.06), T.timber() if look() != "b" else s, bevel=0.008)


def mezzanine(cut):
    s, deck = plain("#232527", 0.45, 0.3), {"a": planks("#C4A680", "#AD8B63"), "b": plain("#8E8C87", 0.7), "c": planks("#A8713F", "#7E4F2A")}[look()]
    under = {"a": plain("#EDEBE6", 0.6), "b": tin("light"), "c": planks("#A8713F", "#7E4F2A")}[look()]
    for side, first in ((-1, BAY), (1, 0.0)):
        mid, wide = side * (NAVE + HALF) / 2, HALF - NAVE
        run = LONG - first
        box((wide, run, 0.05), (mid, first + run / 2, DECK - 0.05), deck, bevel=0)
        box((wide, run, 0.04), (mid, first + run / 2, DECK - 0.36), under, bevel=0)
        beam((side * (NAVE + 0.02), first, DECK - 0.2), (side * (NAVE + 0.02), LONG, DECK - 0.2), 0.16, 0.42, s)
        gaps = [(first, LONG)] if side > 0 else [(first, 24.6), (26.2, LONG)]
        for a, b in gaps:
            with at(side * (NAVE - 0.06), 0, DECK, 90):
                railing(a + 0.05, b - 0.05)
        if side < 0:
            with at(0, first + 0.05, DECK):
                railing(-HALF, -NAVE)
            beam((-HALF, first, DECK - 0.2), (-NAVE, first, DECK - 0.2), 0.16, 0.42, s)
        for i in range(int(first / BAY), BAYS):  # knee braces
            y = i * BAY
            bar((side * NAVE, y + 0.1, 2.9), (side * NAVE, y + 1.45, DECK - 0.4), 0.05, s, 4)
        for i in range(int(first / BAY), BAYS):
            for k in (1.5, 4.5):  # flush lights under the deck
                box((1.2, 0.07, 0.03), (mid, i * BAY + k, DECK - 0.39), glow("#FFE2BF", 9.0 if NIGHT[0] else 3.0), bevel=0)
                if NIGHT[0]:
                    lamp("AREA", (mid, i * BAY + k, DECK - 0.42), 26, "#FFCB95", spread=(1.2, 0.2))
    # The bridge across the far end
    box((NAVE * 2, 3.4, 0.05), (0, LONG - 1.7, DECK - 0.05), deck, bevel=0)
    box((NAVE * 2, 3.4, 0.04), (0, LONG - 1.7, DECK - 0.36), under, bevel=0)
    beam((-NAVE, LONG - 3.4, DECK - 0.2), (NAVE, LONG - 3.4, DECK - 0.2), 0.16, 0.42, s)
    with at(0, LONG - 3.4, DECK):
        railing(-NAVE + 0.1, NAVE - 0.1)


def staircase():
    """One black steel stair with solid sides, up along the left mezzanine: y 17 to 24.7."""
    s = plain("#1F2123", 0.36, 0.35)
    up, go, n = DECK / 26, 0.275, 13
    line, y, z = [], 17.0, 0.0
    marks = [(y, z)]
    with at(-NAVE + 1.0, 0, 0):
        for flight in range(2):
            for i in range(n):
                z += up
                box((1.5, go + 0.03, 0.05), (0, y + go / 2, z - 0.05), T.timber("x") if look() != "b" else s, bevel=0.004)
                box((1.5, 0.012, up), (0, y, z - up), s, bevel=0)
                y += go
            marks.append((y, z))
            if flight == 0:
                box((1.5, 1.05, 0.06), (0, y + 0.5, z - 0.06), T.timber("x") if look() != "b" else s, bevel=0)
                y += 1.0
                marks.append((y, z))
        for x in (-0.78, 0.78):
            top = [(a, b + 1.12) for a, b in marks]
            low = [(a + 0.12, max(b - 0.34, 0)) for a, b in marks]
            low[0] = (marks[0][0], 0.0)
            with at(x, 0, 0, 90):
                slab([*low, *top[::-1]], [], 0.03, s, rot=(90, 0, 0))
                tube([(a, 0, b + 1.12) for a, b in marks], 0.024, T.timber("x"))
    # A short landing from the stair's head to the deck
    box((1.9, 1.5, 0.06), (-NAVE + 0.85, 25.35, DECK - 0.06), s, bevel=0)
    with at(-NAVE + 1.8, 0, DECK, 90):
        railing(24.7, 26.1)
    with at(0, 26.1, DECK):
        railing(-NAVE, -NAVE + 1.8)


def glassroom(y0, y1, name, inside):
    """A room behind black-framed glass on the left mezzanine; no ceiling, so it reads from above."""
    s, x0, x1, high = plain("#232527", 0.42, 0.3), -HALF + 0.05, -9.25, 2.75
    g = glass(mirror=0.9)
    n = max(3, round((y1 - y0) / 1.25))
    for k in (0, 2.15, high):
        bar((x1, y0, DECK + k), (x1, y1, DECK + k), 0.028, s, 4)
        for y in (y0, y1):
            bar((x0, y, DECK + k), (x1, y, DECK + k), 0.028, s, 4)
    for i in range(n + 1):
        y = y0 + (y1 - y0) * i / n
        bar((x1, y, DECK), (x1, y, DECK + high), 0.026, s, 4)
    for x in (x0 + 1.2, x0 + 2.4):
        for y in (y0, y1):
            bar((x, y, DECK), (x, y, DECK + high), 0.022, s, 4)
    box((0.01, y1 - y0, high), (x1, (y0 + y1) / 2, DECK), g, bevel=0)
    for y in (y0, y1):
        box((x1 - x0, 0.01, high), ((x0 + x1) / 2, y, DECK), g, bevel=0)
    with at(x1 + 0.03, (y0 + y1) / 2, DECK + 2.24, 90):
        w = width(name, 0.3)
        box((w + 0.5, 0.03, 0.42), (0, 0, 0), plain("#F0EEE9", 0.6), bevel=0.004)
        write(name, 0.24, plain("#26282A", 0.6), (0, -0.02, 0.09))
    with at((x0 + x1) / 2, (y0 + y1) / 2, DECK):
        inside()
        lamp("AREA", (0, 0, 2.7), 95 if NIGHT[0] else 12, "#FFD9AE", spread=(1.8, y1 - y0 - 1))


# ---- The places

NIGHT = [False]
WORK = {"Engineering": "code", "Product": "doc", "Design": "canvas", "Data": "chart", "Business": "chart", "Marketing & sales": "canvas",
        "People & admin": "doc", "Leadership": "doc"}
_who = [0]


def someone(pose, accent=None, thing=None, lanyard=False):
    i = _who[0]
    _who[0] += 1
    cuts = ("short", "bob", "curly", "quiff", "bun", "short", "long")
    person(pose, skin=(i * 3 + i // 5) % 5, hair=(i * 5 + i // 3) % 6, cut=cuts[(i * 4 + i // 7) % 7], top=(i * 7 + i // 4) % 10, leg=(i * 3 + 1) % 5,
           build=(1.0, 0.93, 1.07)[i % 3], tall=(1.0, 0.96, 1.04, 0.98)[i % 4], accent=accent if lanyard else None, thing=thing)


def deskrow(dept, seats, taken, seed=0):
    """A long desk with people on both sides. `taken` has a pose or None for each seat: near side first."""
    accent, kind = ACCENT[dept], WORK[dept]
    T.table(seats)
    pick = random.Random(seed + len(dept))
    for i in range(seats * 2):
        near = i < seats
        x = ((i % seats) - (seats - 1) / 2) * 1.55
        pose = taken[i] if i < len(taken) else None
        with at(x if near else -x, 0, 0, 0 if near else 180):
            with at(0, -0.72, 0.74):
                shown = kind if pick.random() < 0.65 else pick.choice(("doc", "code", "terminal") if kind == "code" else ("doc", "chart", "canvas"))
                with at(0, 0.44):
                    T.monitor(shown if pose else "terminal", seed * 10 + i, (0.75 if NIGHT[0] else 1.0) if pose else 0.0)
                T.clutter(seed * 31 + i * 7, accent)
                if i % 3 == 0:
                    with at(-0.62, 0.5, 0, 200):
                        T.desklamp(NIGHT[0] and pose is not None)
            with at(pick.uniform(-0.05, 0.05), -1.07 if pose else -0.82, 0, pick.uniform(-7, 7) if pose else pick.uniform(-25, 25)):
                T.chair()
                if pose:
                    with at(0, 0.02, 0):
                        someone(pose, accent, {"lean": "mug"}.get(pose, "headphones" if pick.random() < 0.28 else None), i % 2 == 0)
                        if dept == "Engineering" and near and i == 0 and seats * 2 == len(taken) and "stuck" in taken:
                            MARKS.append(("waiting", tuple(base.here(0, 0.1, 1.62))))
                        if pose == "stuck":
                            MARKS.append(("stuck", tuple(base.here(0, 0.1, 1.62))))


def board(name, x, y, z=2.6):
    """The painted sign: dark letters on white, a band of the department's colour, hung on two thin cables."""
    high = 0.27
    text = name.upper()
    w = width(text, high) + 0.8
    if name in ACCENT:
        BADGES[name] = ((x - w / 2, y, z + 0.28), *BADGES.get(name, (None, 0, 0))[1:])
    with at(x, y, z):
        box((w, 0.05, 0.56), (0, 0, 0), plain("#F3F1EC", 0.6), bevel=0.006)
        for face in (-1, 1):
            with at(0, 0, 0, 0 if face < 0 else 180):
                box((0.16, 0.006, 0.56), (-w / 2 + 0.08, -0.027, 0), plain(ACCENT.get(name, "#33415C"), 0.6), bevel=0)
                write(text, high, plain("#26282A", 0.6), (0.08, -0.03, 0.145), bold=0.58)
        if NIGHT[0]:  # a small lamp over the board
            lamp("AREA", (0, -0.9, 1.0), 9, "#FFD9AE", aim=(0, 0.9, -0.75), spread=(w, 0.1))
        for sx in (-1, 1):
            bar((sx * w * 0.4, 0, 0.56), (sx * w * 0.4, 0, slope(x + sx) - z - 0.3), 0.006, plain("#2A2B2D", 0.6), 5)


def department(name, x, y, rows, plant=None, waiting=0):
    """An area about 6 by 5 m: rug, desks, a sign, one accent."""
    accent = ACCENT[name]
    working = sum(1 for _, taken in rows for p in taken if p)
    if look() != "b":
        with at(x, y):
            T.rug(5.7, 4.0, {"a": "#D8D2C6", "c": "#CDB99C"}[look()], accent)
    else:  # bare floor, with only a thin painted corner at each end
        for sx in (-1, 1):
            for sy in (-1, 1):
                box((0.7, 0.07, 0.003), (x + sx * 2.6, y + sy * 2.05, 0), plain(accent, 0.7), bevel=0)
                box((0.07, 0.7, 0.003), (x + sx * 2.92, y + sy * 1.74, 0), plain(accent, 0.7), bevel=0)
    for i, (seats, taken) in enumerate(rows):
        with at(x, y, 0.016 if look() != "b" else 0):
            deskrow(name, seats, taken, i + int(x * 3 + y))
    # Hung towards the near edge, so that from the overview it reads against its own area and not the next one
    BADGES[name] = (None, working, waiting)
    board(name, x, y - (0.6 if y < 20 else 2.0))
    if plant and not (look() == "b" and plant == "paddle"):
        with at(x + math.copysign(2.75, x), y + 2.35):
            {"palm": lambda: T.palm(int(y) % 3), "paddle": lambda: T.paddle(int(y) % 3, accent if look() == "a" else "#B5694C")}[plant]()


def band(name, x, bay):
    """The department's colour on its column."""
    with at(x, bay * BAY):
        box((0.375, 0.385, 0.2), (0, 0, 1.62), plain(ACCENT[name], 0.55), bevel=0.003)


def hub():
    wide, deep, high = 7.2, 5.0, 0.3
    with at(2.3, 21.9):
        box((wide, deep, high - 0.03), (0, 0, 0), plain("#232527", 0.5), bevel=0)
        box((wide + 0.04, deep + 0.04, 0.03), (0, 0, high - 0.03), planks({"a": "#BE915E", "b": "#CDB48C", "c": "#A8713F"}[look()], {"a": "#9F7345", "b": "#B1946A", "c": "#7E4F2A"}[look()], "x"), bevel=0.004)
        box((2.4, 0.36, 0.15), (0, -deep / 2 - 0.18, 0), T.timber(), bevel=0.006)
        with at(0, -0.75, high):
            T.table(2, 0.95, long=4.2)
            for i, (x, pose) in enumerate(((-0.95, "type"), (0.95, "talkseat"))):
                with at(x, 0.42, 0.74, 180):
                    with at(0.42, 0.42, 0, -14):
                        T.monitor("doc", 90 + i, 0.8)
                    T.clutter(50 + i, ACCENT["Leadership"])
                with at(x, 0.85, 0, 180):
                    T.chair("#5A4636")
                    person("type" if i == 0 else "listen", skin=(2, 0)[i], hair=(3, 1)[i], cut=("short", "bun")[i], top=(5, 0)[i], leg=(1, 0)[i], accent=ACCENT["Leadership"] if i else None)
        for i, (kind, title) in enumerate((("board", "TASK BOARD"), ("activity", "ACTIVITY"), ("usage", "USAGE"))):
            with at((i - 1) * 2.28, 1.85 - (0.0 if i == 1 else 0.28), high, (i - 1) * -16):
                s = plain("#232527", 0.42, 0.3)
                for sx in (-0.55, 0.55):
                    bar((sx, 0.05, 0.03), (sx, 0.05, 1.0), 0.025, s, 4)
                    box((0.06, 0.8, 0.035), (sx, 0.05, 0), s)
                box((2.12, 0.06, 1.3), (0, 0, 0.95), plain("#1B1C1E", 0.35), bevel=0.012)
                with at(0, -0.032, 0.99):
                    T.panel(2.04, 1.21, kind, 0, 0.8 if NIGHT[0] else 1.15)
                write(title, 0.115, plain("#1E1A1D", 0.6), (-0.9, -0.036, 1.99), centre=False)
        for sx in (-1, 1):
            with at(sx * 3.2, -2.05, high):
                T.paddle(1, ACCENT["Leadership"] if look() == "a" and sx < 0 else "#B5694C") if look() != "b" or sx > 0 else None
    BADGES["Leadership"] = (None, 2, 0)
    board("Leadership", 2.3, 23.95, 2.85)


def library():
    """The cubby wall and reading sofas by the staircase."""
    with at(-4.0, 25.4):
        T.cubbies(9, 4, 3)
        for i, x in enumerate((-1.2, 0.2, 1.3)):
            with at(x, 0, 1.54):
                T.bush(i, 0.45, ("#B5694C", "#2A2B2D", "#F0EEE9")[i])
    with at(-NAVE + 0.35, 28.0 - 6.2, 0, 90):
        T.cubbies(8, 3, 5)
    if look() != "b":
        with at(-3.9, 22.7):
            T.rug(3.7, 2.9, "#C9BBA3" if look() == "a" else "#B98A63", "#8C3A2C", "patch" if look() == "c" else "plain", 0)
    with at(-3.7, 23.95, 0, 180):
        T.sofa(2)
        with at(0.55, 0.02, 0.44, 20):
            T.cushion("#C8962E")
        with at(-0.35, 0.05):
            person("sofa", 1, 2, "curly", 3, 3, thing="laptop")
    with at(-3.9, 22.5):
        T.lowtable()
        box((0.24, 0.17, 0.03), (0.1, 0.05, 0.34), plain("#33415C", 0.7), rot=(0, 0, 20))
    with at(-4.9, 21.4, 0, -25):
        T.armchair()
    board("LIBRARY", -4.0, 25.4, 2.3)


def lounge():
    """Sofas on wool rugs, near the entrance end."""
    bare = look() == "b"
    with at(3.9, 2.9):
        if not bare:
            T.rug(5.6, 3.9, "#DCD3C3", "#8C3A2C", "patch")
        else:
            T.rug(3.0, 2.2, "#B9B2A4", "#8B8478")
        with at(0.1, 1.55, 0.016, 180):
            T.sofa(4, None if bare else "right")
            for x, c, turn in ((1.35, "#C8962E", 12), (0.95, "#EFECE5", -8), (-1.3, "#C8962E", -14)):
                with at(x, 0.02, 0.44, turn):
                    T.cushion(c, 0.46)
            if not bare:
                with at(0.3, 0.06):
                    person("sofa", 0, 1, "bob", 6, 0, thing="laptop")
        with at(-2.35, -0.35, 0.016, -90):
            T.sofa(2)
            with at(0.45, 0.02, 0.44, 8):
                T.cushion("#EFECE5", 0.46)
            with at(-0.35, 0.05):
                person("sofa", 3, 3, "short", 2, 1, thing=None if bare else "tablet")
        with at(-0.1, -0.2, 0.016):
            if bare:
                T.crate()
            else:
                T.lowtable(0.52)
                cyl(0.04, 0.09, (0.2, 0.1, 0.34), plain("#F0EEE9", 0.4))
                box((0.26, 0.19, 0.025), (-0.15, -0.1, 0.34), plain("#C8962E", 0.7), rot=(0, 0, 30))
        if not bare:
            with at(0.95, -0.75, 0.016):
                T.lowtable(0.3, 0.42)
            with at(1.7, -0.9, 0.016, 60):
                T.armchair()
            with at(0.3, -1.45, 0.016):
                T.pouf()
    with at(7.0, 4.9):
        T.paddle(0)
    if not bare:
        with at(1.35, 5.2):
            T.paddle(2)
        with at(6.95, 0.9):
            T.palm(1, 2.2, "#B5694C", False)


def coffee():
    """A long wooden counter by the far bridge."""
    with at(3.9, 40.6):
        box((6.0, 0.75, 0.05), (0, 0, 1.02), T.timber(), bevel=0.008)
        box((5.9, 0.62, 1.02), (0, 0.03, 0), T.timber("z") if look() != "b" else paint.wall("block", "x"), bevel=0.004)
        box((6.0, 0.6, 0.92), (0, 2.1, 0), plain("#F0EEE9" if look() != "b" else "#8E8C87", 0.5))
        box((6.0, 0.62, 0.04), (0, 2.1, 0.92), T.timber())
        for k in (1.6, 2.05):
            box((5.0, 0.26, 0.035), (0, 2.3, k), T.timber())
        box((5.4, 0.04, 1.5), (0, 2.42, 0.95), plain("#EDEBE6", 0.5) if look() != "c" else paint.wall("brick", "x"), bevel=0)
        pick = random.Random(4)
        for k in (1.635, 2.085):
            for i in range(17):
                cyl(pick.uniform(0.035, 0.06), pick.uniform(0.09, 0.2), (-2.3 + i * 0.28, 2.3, k), plain(pick.choice(("#F0EEE9", "#C9BBA3", "#5B5E62", "#8A9AA6", "#B5694C")), 0.4))
        with at(-1.5, 0.02, 1.07):  # espresso machine
            box((0.75, 0.5, 0.42), (0, 0, 0.03), plain("#B9BABC", 0.25, 0.9), bevel=0.03, segments=3)
            box((0.79, 0.52, 0.05), (0, 0, 0.45), plain("#232527", 0.4), bevel=0.01)
        for i in range(5):
            with at(-2.2 + i * 1.1, -0.7, 0, i * 17):
                T.stool()
        with at(-0.1, 1.05, 0, 180):
            someone("mug", thing="mug")
    with at(1.0, 39.7, 0, 30):
        someone("talk")
    with at(1.55, 40.15 - 0.0, 0, 215 - 60):
        someone("mug", thing="mug")
    board("COFFEE", 3.9, 41.6, 2.6)


def meeting():
    with at(0, 0, 0, 90):
        T.table(3, 1.2, long=4.6)
        for i in range(3):
            for side in (0, 180):
                with at((i - 1) * 1.4, 0, 0, side):
                    with at(0, -0.95):
                        T.chair("#5B5E62")
                        if (i, side) in ((0, 0), (1, 0), (2, 180), (0, 180)):
                            someone("listen")
        with at(3.05, 0, 0, -90):
            box((1.9, 0.05, 1.1), (0, 0, 0.95), plain("#1B1C1E", 0.35))
            with at(0, -0.03, 0.99):
                T.panel(1.84, 1.02, "doc", 7, 0.9)


def training():
    with at(0, 2.55):
        box((2.5, 0.04, 1.25), (0, 0, 0.95), plain("#F7F6F3", 0.25))
        box((2.6, 0.03, 1.35), (0, 0.03, 0.9), plain("#232527", 0.5))
        for i, w in enumerate((1.4, 1.9, 1.1, 1.6)):
            bar((-1.0, -0.025, 1.95 - i * 0.2), (-1.0 + w, -0.025, 1.95 - i * 0.2), 0.008, plain(("#33415C", "#3C8983", "#5B5E62", "#5B5E62")[i], 0.6))
        with at(1.35, -0.65, 0, 160):
            someone("teach")
    for y in (-1.7, 0.1):
        with at(0, y):
            T.table(2, 0.7, long=2.8)
            for sx in (-1, 1):
                with at(sx * 0.7, -0.62):
                    T.chair("#5B5E62")
                    if y < 0 or sx < 0:
                        someone("listen")


def upstairs():
    """The open deck on the right: easy chairs, a high table, plants."""
    x = 10.0
    for y in (3.2, 15.5, 33.5):
        with at(x + 0.4, y, DECK):
            if look() != "b":
                T.rug(3.4, 2.4, {"a": "#C9C3B6", "c": "#B98A63"}[look()], "#8B8478")
            for a, t in ((-0.75, -60), (0.75, 60)):
                with at(a, 0.2, 0, t):
                    T.armchair("#7C8288" if y < 20 else "#8E7A5E")
            T.lowtable(0.32, 0.42)
        with at(x + 2.0, y + 1.6, DECK):
            T.paddle(int(y) % 3)
    for y in (9.0, 27.0):
        with at(x, y, DECK, 90):
            box((2.6, 0.8, 0.05), (0, 0, 1.0), T.timber(), bevel=0.006)
            for sx in (-1.15, 1.15):
                box((0.06, 0.6, 1.0), (sx, 0, 0), T.steel())
            for i in range(3):
                for s in (-1, 1):
                    with at((i - 1) * 0.8, s * 0.65):
                        T.stool()
    for y in (12.2, 24.4, 37.4):
        with at(12.2, y, DECK):
            T.palm(int(y) % 3, 2.1)
    with at(10.3, 12.0, DECK, 90):
        T.sofa(2, color="#6A6F70")
        with at(-0.4, 0.02, 0.44, 10):
            T.cushion("#C8962E", 0.44)
    with at(11.0, 9.7, DECK, 90):
        someone("talk")
    with at(8.7, 8.2, DECK, 100):
        someone("tablet", thing="tablet")
    with at(8.8, 20.5, DECK, 175):
        someone("walk")
    with at(8.75, 30.1, DECK, 80):
        someone("mug", thing="mug")
    for i in range(3):  # quiet booths against the wall
        with at(12.1, 20.0 + i * 1.5, DECK, 90):
            white = plain("#F0EEE9" if look() != "b" else "#A8A59E", 0.6)
            box((1.4, 0.06, 2.25), (0, -0.7, 0), white)
            for sx in (-0.68, 0.68):
                box((0.06, 1.4, 2.25), (sx, 0, 0), white)
            box((1.4, 1.4, 0.06), (0, 0, 2.25), white)
            box((1.28, 0.012, 2.2), (0, 0.66, 0), glass(mirror=0.9), bevel=0)


def aisles():
    """Under the mezzanines: white offices, the freight lift, the entrance door."""
    white = {"a": plain("#F0EEE9", 0.6), "b": paint.wall("block", "y"), "c": plain("#EAE2D4", 0.65)}[look()]
    for y0 in (7.0, 31.0):  # small glass-fronted offices, left aisle
        x = -10.6
        box((0.12, 0.5, 3.0), (x, y0, 0), white)
        box((0.12, 0.5, 3.0), (x, y0 + 9.5, 0), white)
        box((0.12, 10, 0.7), (x, y0 + 4.75, 3.0), white)
        for i in range(9):
            bar((x, y0 + 0.25 + i * 1.125, 0), (x, y0 + 0.25 + i * 1.125, 3.0), 0.025, T.steel(), 4)
        box((0.01, 9, 3.0), (x, y0 + 4.75, 0), glass(mirror=0.9), bevel=0)
        for y in (y0 - 0.25, y0 + 9.75):
            box((2.4, 0.12, 3.7), (-11.8, y, 0), white)
        for k in (2.4, 6.9):
            with at(-11.8, y0 + k):
                T.table(2, 0.8, long=1.8)
                with at(0, -0.75):
                    T.chair("#5B5E62")
    with at(-8.6, 9.6):
        T.palm(2, 2.2)
    with at(-8.7, 14.5, 0, 90):
        T.bike()
    if look() == "b":
        for i, (x, y) in enumerate(((-8.8, 12.2), (-8.9, 13.0), (-6.6, 1.2), (-6.4, 40.8), (-5.4, 41.2))):
            with at(x, y, 0, i * 23):
                T.crate()
                if i in (0, 3):
                    with at(0.05, 0.02, 0.6, 12):
                        T.crate()
        with at(-8.6, 33.0, 0, 86):
            T.bike()
    # Freight lift, far right
    with at(9.6, 42.0):
        s = T.steel()
        for sx in (-1.2, 1.2):
            for sy in (-1.2, 1.2):
                box((0.1, 0.1, 7.6), (sx, sy, 0), s)
        for k in range(12):
            for sy in (-1.2, 1.2):
                bar((-1.2, sy, 0.3 + k * 0.62), (1.2, sy, 0.3 + k * 0.62), 0.012, s, 4)
            bar((-1.2, -1.2, 0.3 + k * 0.62), (-1.2, 1.2, 0.3 + k * 0.62), 0.012, s, 4)
        box((2.2, 2.2, 0.1), (0, 0, 0.05), plain("#C8962E", 0.6))
    # The sliding door, half open, on its rail
    with at(-HALF + 0.12, 0, 0, 90):
        rail = plain("#232527", 0.45, 0.4)
        box((9.4, 0.08, 0.12), (4.9, 0, 5.12), rail)
        with at(5.6, -0.08):
            wide = 4.7
            door = old("#4F6660", "#7F4A33", 0.62)
            box((wide, 0.07, 5.0), (0, 0, 0.05), door, bevel=0.004)
            for k in (0.06, 2.45, 4.85):
                box((wide, 0.05, 0.18), (0, -0.05, k), door)
            for sx in (-1, 0, 1):
                box((0.18, 0.05, 4.9), (sx * (wide / 2 - 0.09), -0.05, 0.06), door)
            for a, b in ((0.2, 2.45), (2.6, 4.85)):
                bar((-wide / 2 + 0.1, -0.05, a), (-0.05, -0.05, b), 0.045, door, 4)
                bar((wide / 2 - 0.1, -0.05, a), (0.05, -0.05, b), 0.045, door, 4)


def build(cut, night):
    NIGHT[0] = night
    BADGES.clear()
    MARKS.clear()
    _who[0] = 0
    bare = look() == "b"
    shell(cut)
    columns(cut)
    mezzanine(cut)
    crane(37.0)
    staircase()
    glassroom(8.2, 14.6, "TRAINING", training)
    glassroom(28.4, 35.6, "MEETING", meeting)
    hub()
    library()
    lounge()
    coffee()
    upstairs()
    aisles()
    department("Engineering", -3.9, 9.0, [(3, ["type", "type", None, "type", "stuck", "type"])], "palm", 1)
    department("Product", 3.9, 9.0, [(3, ["type", None, "lean", "type", None, None])], "paddle")
    department("Design", 3.9, 15.2, [(3, ["type", "lean", None, None, "type", None])], "palm")
    with at(-3.9, 14.7, 0.0):  # Engineering's second desk
        if not bare:
            T.rug(5.7, 3.4, {"a": "#D8D2C6", "c": "#CDB99C"}[look()], ACCENT["Engineering"])
        with at(0, 0, 0.016):
            deskrow("Engineering", 3, ["type", None, "type", None, "type", None], 9)
    BADGES["Engineering"] = (BADGES["Engineering"][0], 8, 1)
    department("Data", -3.9, 29.6, [(3, ["type", None, "type", "type", None, None])], "palm")
    department("Business", 3.9, 29.6, [(3, ["type", "type", None, None, "lean", "type"])], "paddle")
    department("People & admin", -3.9, 35.6, [(3, ["type", None, "type", None, "type", "type"])], "paddle")
    department("Marketing & sales", 3.9, 35.6, [(3, ["lean", "type", "type", None, "type", "type"])], "palm")
    for name, x, bay in (("Engineering", -NAVE, 2), ("Product", NAVE, 2), ("Design", NAVE, 3), ("Data", -NAVE, 5), ("Business", NAVE, 5),
                         ("People & admin", -NAVE, 6), ("Marketing & sales", NAVE, 6)):
        band(name, x, bay)
    # People on the move, and the dog
    for x, y, turn, pose, thing in ((0.35, 11.2, 8, "walk", None), (0.2, 17.6, 170, "walk", None), (-5.6, 1.9, -65, "walk", None),
                                    (-0.45, 27.0, 40, "talk", None), (0.35, 27.6, 215, "mug", "mug"), (0.1, 33.0, 5, "walk", None)):
        with at(x, y, 0, turn):
            someone(pose, thing=thing)
    with at(-1.5, 5.1, 0, -48, 0.86) if not night else at(1.5, 1.7, 0.016, 30, 0.9):
        dog(nap=night)
    for i in range(BAYS):  # two lines of pendants on long cables
        for sx in (-1, 1):
            x = sx * 3.9
            with at(x, i * BAY + 3.0, slope(x) - 0.1):
                T.pendant(slope(x) - 0.1 - 6.1, night)
            x = sx * 10.4
            if sx > 0 or i:
                with at(x, i * BAY + 3.0, slope(x) - 0.1):
                    T.pendant(slope(x) - 0.1 - DECK - 3.0, night, 260.0)
