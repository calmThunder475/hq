"""The honeycomb hall: HQ's own warehouse. x runs across, y runs from the entrance to the far wall, in metres.
A sawtooth roof with one tooth for each bay; departments on six-sided floors around the hub; a gallery along the two
far walls only, so that nothing stands between the overview and the floor; a curved steel stair around a tree."""
import math
import random

import bpy
from mathutils import Vector

import base
import hall
import paint
import things as T
from base import at, ball, bar, box, cached, cyl, hidden, lamp, mesh, put, slab, tube
from hall import ACCENT, BADGES, MARKS, NIGHT, WORK, arch, glazing, look, rivets, someone, square
from letters import width, write
from paint import cloth, glass, glow, old, plain, planks, tin, wood
from people import dog, person

BAY, BAYS = 6.5, 6
LONG = BAY * BAYS                 # 39 m
WEST, EAST = -15.0, 14.2
EDGE, BACK = -9.45, 33.6          # the gallery's inner edges
DECK = 5.0
VALLEY, PEAK, LEAN = 13.0, 17.0, 1.3    # three storeys and more (owner change 22)
TOP = 17.4                        # the far wall
DIAL, ROUND = 13.6, 2.6           # the middle of the clock window, and its radius
RAIL = 11.35                      # the crane's rails
CELL, GAP = 3.72, 1.6             # a floor's radius, and the way between two floors
STEP = CELL * math.sqrt(3) + GAP  # 8.04 m from floor to floor
COLS = (-5.0, -5.0 + STEP * math.sqrt(3) / 2, -5.0 + STEP * math.sqrt(3))
FIRST = 4.6
MID, WIDE = (WEST + EAST) / 2, EAST - WEST
START = BAY + 0.6                 # where the left gallery begins
CLOCK, OPENING = 2.6, (3.5, 4.6)  # the middle of the clock; the entrance: its middle and width
EASTWALL = True                      # the app's hall ends in the wing's glass instead
LOW, HIGH, NEAR = (-12.2, -6.6, -1.0, 4.6, 10.2), (-12.2, -7.6, 11.6), (-11.0, -4.6, 1.8, 8.2)  # windows in the far wall, below and above the gallery, and in the near one


def cell(col, row):
    return COLS[col], FIRST + STEP * (row + (0.5 if col == 1 else 0))


def crest(i):
    """Where a tooth is highest: just before the next bay."""
    return (i + 1) * BAY - LEAN


def outline():
    """A side wall from the entrance to the far wall and back: a tooth for each bay, and the last one flat, with a parapet."""
    edge = [(0, 0), (LONG, 0), (LONG, TOP), (crest(BAYS - 2), TOP), (crest(BAYS - 2), PEAK), ((BAYS - 2) * BAY, VALLEY)]
    for i in reversed(range(BAYS - 2)):
        edge += [(crest(i), PEAK), (i * BAY, VALLEY)]
    return edge


def green():
    """The building's own colour: old bottle-green paint on riveted steel."""
    return {"a": old("#41574C", "#87583F", 0.63), "b": old("#6F7672", "#6E4030", 0.55), "c": old("#4B5A48", "#8A5232", 0.62)}[look()]


def black():
    return plain("#232527", 0.42, 0.3)


def oak():
    return {"a": planks("#C39A69", "#A57A4B"), "b": planks("#B9AA90", "#9A8B72"), "c": planks("#A8713F", "#7E4F2A")}[look()]


# ---- The building

def shell(cut):
    kind = {"a": "whitewash", "b": "block", "c": "brick"}[look()]
    box((WIDE + 0.6, LONG + 0.6, 0.2), (MID, LONG / 2, -0.2), paint.floor(), bevel=0)
    box((400, 400, 0.1), (0, 60, -0.32), paint.yard(NIGHT[0]) if NIGHT[0] else plain("#2E2D2A", 0.95), bevel=0)
    # West wall: the entrance, then a window for each bay below and above the gallery, and a tooth on top
    holes, panes = [square(OPENING[0], 0.02, OPENING[1], 4.9)], []
    for i in range(BAYS):
        c = BAY * (i + 0.5)
        if i:
            panes += [(c, 0.95, 4.2, 3.0, 5, 3, False), (c, 5.9, 4.2, 6.2, 6, 7, True)]
        else:
            panes.append((OPENING[0], 5.9, 4.6, 5.6, 6, 6, False))
    for x, tone, away in ((WEST - 0.17, False, False), (EAST + (1.1 if cut else 0.17), True, cut)):
        if tone and not EASTWALL:
            continue
        edge = outline()
        these = panes if not tone else [(BAY * (i + 0.5), 0.95, 4.2, 9.8, 6, 11, True) for i in range(BAYS)]
        cuts = [(arch if p[6] and p[3] > p[2] / 2 else square)(*p[:4]) for p in these]
        with hidden(away), at(x, 0, 0, 90):
            slab(edge, cuts + ([] if tone else holes), 0.34, paint.wall(kind, "y"), rot=(90, 0, 0))
            for p in these:
                glazing(*p)
    # The far wall and its clock window; the near one
    with at(0, LONG + 0.17):
        ring = [(CLOCK + ROUND * math.cos(math.pi * i / 24), DIAL + ROUND * math.sin(math.pi * i / 24)) for i in range(48)]
        low = [(x, 0.95, 3.0, 3.0, 4, 3) for x in LOW]
        high = [(x, 6.0, 2.8, 4.6, 4, 5) for x in HIGH]
        slab([(WEST - 0.3, 0), (EAST + 0.3, 0), (EAST + 0.3, TOP), (WEST - 0.3, TOP)], [ring] + [square(*s[:4]) for s in low + high],
             0.34, paint.wall("block" if look() == "b" else "brick", "x"), rot=(90, 0, 0))
        for s in low + high:
            glazing(*s)
        clock(CLOCK, DIAL, ROUND)
    with hidden(cut), at(0, -0.9 if cut else -0.17):
        spots = [(x, 1.0, 4.4, 9.6) for x in NEAR]
        slab([(WEST, 0), (EAST, 0), (EAST, VALLEY), (WEST, VALLEY)], [square(*s) for s in spots], 0.34, paint.wall(kind, "x"), rot=(90, 0, 0))
        for s in spots:
            glazing(*s, 6, 11)
    if cut:  # the cut walls' feet, so that the hall doesn't end in nothing
        foot = plain("#8D8A83", 0.85)
        box((WIDE + 0.68, 0.34, 0.34), (MID, -0.17, 0), foot)
        if EASTWALL:
            box((0.34, LONG + 0.3, 0.34), (EAST + 0.17, LONG / 2, 0), foot)
    with hidden(cut):
        roof()


def clock(x, z, r):
    """A round window that is also the hall's clock: it shows the owner's own time."""
    s = black()
    for q, wide in ((r, 0.06), (r * 0.8, 0.022)):
        tube([(x + q * math.cos(a * math.pi / 32), 0, z + q * math.sin(a * math.pi / 32)) for a in range(64)], wide, s, closed=True)
    for i in range(12):
        a = i * math.pi / 6
        bar((x + r * 0.8 * math.cos(a), 0, z + r * 0.8 * math.sin(a)), (x + r * math.cos(a), 0, z + r * math.sin(a)), 0.05 if i % 3 == 0 else 0.03, s, 4)
        bar((x, 0, z), (x + r * 0.8 * math.cos(a), 0, z + r * 0.8 * math.sin(a)), 0.012, s, 4)
    hour, minute = (21, 40) if NIGHT[0] else (17, 25) if look() == "c" else (10, 10)
    for turn, far, w in ((hour % 12 / 12 + minute / 720, 0.5, 0.07), (minute / 60, 0.75, 0.045)):
        a = math.pi / 2 - turn * math.tau
        bar((x - 0.2 * math.cos(a), -0.12, z - 0.2 * math.sin(a)), (x + r * far * math.cos(a), -0.12, z + r * far * math.sin(a)), w, plain("#C8962E", 0.4, 0.5), 4)
    ball(0.13, (x, -0.12, z), plain("#C8962E", 0.4, 0.5))
    disc = [(x + r * math.cos(math.pi * i / 24), z + r * math.sin(math.pi * i / 24)) for i in range(48)]
    if NIGHT[0]:
        slab(disc, [], 0.008, glow("#FFE3BC", 1.1), rot=(90, 0, 0), loc=(0, 0.1, 0))
    else:
        slab(disc, [], 0.008, glass(mirror=0.8), rot=(90, 0, 0))


SHAFT = None                      # the lift's hole in the flat part: x0, y0, x1, y1


def roof():
    """A tooth for each bay but the last, which is flat: the terrace is there, over the far gallery."""
    for i in range(BAYS - 1):
        tooth(i)
    for i in range(1, BAYS - 1):
        girder(i * BAY)
    flat()


def flat():
    """From the last crest to the far wall, on a girder and joists."""
    a, s = crest(BAYS - 2), green()
    hole = [square((SHAFT[0] + SHAFT[2]) / 2, SHAFT[1], SHAFT[2] - SHAFT[0], SHAFT[3] - SHAFT[1])] if SHAFT and WEST < SHAFT[0] < EAST else []
    slab([(WEST - 0.3, a - 0.15), (EAST + 0.3, a - 0.15), (EAST + 0.3, LONG), (WEST - 0.3, LONG)], hole, 0.16, plain("#8E8F8B", 0.9), loc=(0, 0, PEAK - 0.05))
    girder(a - 0.3, PEAK - 0.45)
    n = max(2, round(WIDE / 3.7))
    for k in range(n + 1):
        x = WEST + WIDE * k / n
        if not (hole and SHAFT[0] - 0.1 < x < SHAFT[2] + 0.1):
            box((0.14, LONG - a, 0.34), (x, (a + LONG) / 2, PEAK - 0.44), s, bevel=0)


def tooth(i):
    """One bay of roof: a long slope of tin that rises away from the entrance, and steep glass where it ends."""
    y, a, b, s = (i + 1) * BAY, crest(i), i * BAY, green()
    n, wave = 240, 0.24
    verts, faces, last = [], [], i == BAYS - 2  # the flat roof begins at its crest
    for i in range(n + 1):
        x, up = WEST - 0.4 + (WIDE + 0.8) * i / n, 0.03 * math.sin(math.tau * (WIDE + 0.8) * i / n / wave)
        verts += [(x, a, PEAK + 0.12 + up), (x, b, VALLEY + 0.12 + up)]
        if i:
            k = 2 * i
            faces.append((k - 2, k - 1, k + 1, k))
    mesh(("tooth", round(y, 2)), verts, faces, tin("light"), 180)
    for k in range(1, 6):
        t = k / 6
        box((WIDE, 0.08, 0.14), (MID, a + (b - a) * t, PEAK + (VALLEY - PEAK) * t - 0.08), s, bevel=0)
    for k in range(14):
        x = WEST + WIDE * k / 13
        bar((x, a, PEAK), (x, b, VALLEY), 0.05, s, 4)
        if not last:
            bar((x, y, VALLEY), (x, a, PEAK), 0.045, black(), 4)
    if last:
        return
    for k in range(1, 4):
        t = k / 4
        bar((WEST, y - LEAN * t, VALLEY + (PEAK - VALLEY) * t), (EAST, y - LEAN * t, VALLEY + (PEAK - VALLEY) * t), 0.025, black(), 4)
    mesh(("light", round(y, 2)), [(WEST, y, VALLEY), (EAST, y, VALLEY), (EAST, a, PEAK), (WEST, a, PEAK)], [(0, 1, 2, 3)], glass("#F2F6F6", 0.6))


def girder(y, top=None):
    """A riveted lattice girder in each valley, from the gallery's column to the east wall."""
    top = top or VALLEY - 0.05
    s, low, n = green(), top - 1.2, 18
    for z in (low, top):
        for dy in (-0.11, 0.11):
            box((WIDE, 0.09, 0.16), (MID, y + dy, z - 0.08), s, bevel=0)
    for k in range(n):
        a, b = WEST + WIDE * k / n, WEST + WIDE * (k + 1) / n
        up, down = (low, top) if k % 2 else (top, low)
        bar((a, y, up), (b, y, down), 0.045, s, 4)
        box((0.4, 0.26, 0.3), (a, y, down - 0.15), s, bevel=0)
    rivets([(WEST + 0.1 + k * 0.2, y - 0.157, z) for k in range(int(WIDE / 0.2)) for z in (low, top)], (0, -1, 0), s, 0.018)


def column(x, y, tall, number=None):
    s = green()
    with at(x, y):
        cyl(0.36, 1.15, (0, 0, 0), plain("#A9A59C", 0.8), top=0.27, sides=8, bevel=0.01)  # a cast concrete foot
        for dx in (-0.13, 0.13):
            box((0.03, 0.34, tall - 1.15), (dx, 0, 1.15), s, bevel=0)
        for k in range(int((tall - 1.3) / 0.84)):  # laced plates
            z, w = 1.25 + k * 0.84, 0.13
            bar((-w, -0.16, z), (w, -0.16, z + 0.84), 0.017, s, 4)
            bar((w, 0.16, z), (-w, 0.16, z + 0.84), 0.017, s, 4)
        for z in (1.15, 2.7, tall - 0.4):
            box((0.36, 0.38, 0.34), (0, 0, z), s, bevel=0.004)
            rivets([(dx, -0.195, z + dz) for dx in (-0.12, 0, 0.12) for dz in (0.07, 0.27)], (0, -1, 0), s)
        if number:
            write(f"{number:02d}", 0.3, plain("#ECE7DA", 0.7), (0, -0.2, 2.76), bold=0.55)


UNDER = (-1.8, 6.0)


def frame(cut):
    for i in range(1, BAYS + 1):
        y = min(i * BAY, LONG - 0.4)
        column(EDGE, y, VALLEY - 1.2, i)
        if not cut:
            column(EAST - 0.3, y, VALLEY - 1.2, i)
    for x in UNDER:  # under the far gallery's edge
        column(x, BACK + 0.1, DECK - 0.3)


def crane(cut):
    """The old hoist: one slim lattice girder, parked over the far gallery until a bay is built."""
    yellow, y = old("#C9952A", "#6E4A2A", 0.66, 1.8), LONG - 3.1
    for x in (EDGE, EAST - 0.3):
        with hidden(cut and x > 0):
            box((0.16, LONG - BAY, 0.3), (x, (LONG + BAY) / 2, RAIL), green(), bevel=0)
    a, b, z = EDGE, EAST - 0.3, RAIL + 0.42
    for dy in (-0.32, 0.32):
        for dz in (0, 0.62):
            bar((a, y + dy, z + dz), (b, y + dy, z + dz), 0.05, yellow, 4)
        for k in range(22):
            p, q = a + (b - a) * k / 22, a + (b - a) * (k + 1) / 22
            bar((p, y + dy, z + 0.62 * (k % 2)), (q, y + dy, z + 0.62 * (1 - k % 2)), 0.025, yellow, 4)
    for x in (a, b):
        box((0.4, 1.7, 0.34), (x, y, RAIL + 0.25), yellow, bevel=0.02)
    with at(15.0, y, RAIL - 0.2):
        box((0.7, 0.8, 0.5), (0, 0, 0.1), yellow, bevel=0.05, segments=3)
        bar((0, 0, 0.1), (0, 0, -0.7), 0.012, black())
        tube([(0.1 * math.sin(v), 0, -0.8 - 0.1 * math.cos(v)) for v in [math.radians(d) for d in range(-90, 170, 20)]], 0.025, black())


def rail(a, b):
    """Thin cables between slim posts, with an oak handrail."""
    a, b = Vector(a), Vector(b)
    n = max(1, round((b - a).length / 1.4))
    for i in range(n + 1):
        p = a.lerp(b, i / n)
        bar(p, p + Vector((0, 0, 1.05)), 0.018, black(), 4)
    for k in range(7):
        up = Vector((0, 0, 0.13 + k * 0.125))
        bar(a + up, b + up, 0.005, black(), 5)
    up = Vector((0, 0, 1.07))
    bar(a + up, b + up, 0.028, T.timber("z"), 8)


def gallery():
    start, under = START, {"a": plain("#EDEBE6", 0.6), "b": tin("light"), "c": plain("#E4D8C4", 0.6)}[look()]
    edge = green()
    for (x0, x1, y0, y1) in ((WEST, EDGE, start, LONG), (EDGE, EAST, BACK, LONG)):
        x, y, w, d = (x0 + x1) / 2, (y0 + y1) / 2, x1 - x0, y1 - y0
        box((w, d, 0.05), (x, y, DECK - 0.05), oak(), bevel=0)
        box((w, d, 0.04), (x, y, DECK - 0.38), under, bevel=0)
        for i in range(int(max(w, d) / 3.2)):
            k = (i + 0.5) * 3.2
            spot = (x, y0 + k, DECK - 0.41) if d > w else (x0 + k, y, DECK - 0.41)
            size = (1.3, 0.07) if d > w else (0.07, 1.3)
            box((*size, 0.03), spot, glow("#FFE2BF", 9.0 if NIGHT[0] else 3.0), bevel=0)
            if NIGHT[0]:
                lamp("AREA", (spot[0], spot[1], DECK - 0.46), 24, "#FFCB95", spread=(1.2, 0.4))
    for a, b in (((EDGE, start), (EDGE, LONG)), ((EDGE, BACK), (EAST, BACK)), ((WEST, start), (EDGE, start))):
        a, b = Vector((*a, DECK - 0.4)), Vector((*b, DECK - 0.4))
        way = (b - a).length
        turn = 0 if abs(b.y - a.y) < 0.1 else 90
        with at(*((a + b) / 2), turn):
            box((way, 0.14, 0.42), (0, 0, 0), edge, bevel=0.004)
            rivets([(-way / 2 + 0.1 + k * 0.24, -0.072, z) for k in range(int(way / 0.24)) for z in (0.06, 0.36)], (0, -1, 0), edge)
    gap = STAIR[1] + 0.2
    for a, b in (((EDGE, start), (EDGE, gap - 0.95)), ((EDGE, gap + 0.95), (EDGE, BACK)), ((EDGE, BACK), (EAST, BACK)), ((WEST, start), (EDGE, start))):
        rail((*a, DECK), (*b, DECK))


# ---- The landmark: a curved stair around a tree

STAIR = cell(0, 3)
STAIR = (STAIR[0] - 0.35, STAIR[1] - 0.2)
IN, OUT, TURNS, FROM, UPTO = 1.55, 2.95, 28, -128.0, 172.0


def staircase():
    s = plain("#1F2123", 0.36, 0.35)
    each = (UPTO - FROM) / TURNS

    def point(r, t, z):
        a = math.radians(FROM + (UPTO - FROM) * t)
        return (r * math.cos(a), r * math.sin(a), z)
    with at(*STAIR):
        for i in range(TURNS):
            t0, t1, z = i / TURNS, (i + 1.12) / TURNS, DECK * (i + 1) / TURNS
            ring = [point(IN, t0, z), point(OUT, t0, z), point(OUT, t1, z), point(IN, t1, z)]
            verts = [(p[0], p[1], p[2] - d) for d in (0, 0.05) for p in ring]
            mesh(("tread", i), verts, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], T.timber(), 0)
            down = DECK / TURNS
            a, b = point(IN, t0, z), point(OUT, t0, z)
            mesh(("riser", i), [a, b, (b[0], b[1], z - down), (a[0], a[1], z - down)], [(0, 1, 2, 3)], s, 0)
        n = 90
        for r, name in ((IN, "in"), (OUT, "out")):  # solid steel ribbons on both sides
            verts, faces = [], []
            for i in range(n + 1):
                t = i / n
                for q in (r - 0.018, r + 0.018):
                    verts += [point(q, t, max(DECK * t - 0.34, 0)), point(q, t, DECK * t + 1.1)]
                if i:
                    k = 4 * i
                    faces += [(k - 4, k - 3, k + 1, k), (k - 2, k - 1, k + 3, k + 2), (k - 3, k - 1, k + 3, k + 1), (k - 4, k - 2, k + 2, k)]
            mesh(("ribbon", name), verts, faces, s, 60)
            tube([point(r, i / 60, DECK * i / 60 + 1.12) for i in range(61)], 0.028, T.timber("z"))
        cyl(1.35, 0.46, (0, 0, 0), plain("#A9A59C", 0.75), bevel=0.05, sides=64)
        cyl(1.2, 0.02, (0, 0, 0.45), plain("#33261C", 0.95), sides=48)
        tree(9.2)
    landing()


def landing():
    """The way from the stair's head to the gallery."""
    s, x = plain("#1F2123", 0.36, 0.35), STAIR[0] - OUT
    box((x - EDGE + 0.6, 1.9, 0.07), ((x + EDGE) / 2 + 0.25, STAIR[1] + 0.2, DECK - 0.07), s, bevel=0)
    for dy in (-0.95, 0.95):
        rail((EDGE, STAIR[1] + 0.2 + dy, DECK), (x + 0.1, STAIR[1] + 0.2 + dy, DECK))


def tree(high):
    """A real tree: a trunk that forks four times, and about 5,000 small leaves in one mesh."""
    pick, tips, bark = random.Random(11), [], plain("#6B5B49", 0.95)

    def grow(a, way, long, r, left):
        b = a + way * long
        bar(a, b, r, bark, 10)
        ball(r * 1.02, tuple(b), bark)
        if left < 3:
            tips.extend((a.lerp(b, 0.5), b))
        if not left:
            return
        for k in range(3 if left > 2 else 2 + (pick.random() < 0.6)):
            turn = pick.uniform(0, math.tau)
            side = Vector((math.cos(turn), math.sin(turn), 0))
            grow(b, (way + side * pick.uniform(0.45, 0.85) + Vector((0, 0, 0.12))).normalized(), long * pick.uniform(0.62, 0.8), r * 0.62, left - 1)
    grow(Vector((0, 0, 0.4)), Vector((0.03, 0.02, 1)).normalized(), high * 0.36, 0.12, 4)
    for tone in ("#5C7F48", "#6F9355", "#4C6E3D"):
        verts, faces = [], []
        for _ in range(3000):
            c = pick.choice(tips) + Vector([pick.gauss(0, 0.2) for _ in range(3)])
            u = Vector([pick.gauss(0, 1) for _ in range(3)]).normalized()
            v = u.orthogonal().normalized()
            long, k = pick.uniform(0.08, 0.14), len(verts)
            if c.z < 7.3 and math.hypot(c.x, c.y) > 1.75:
                continue  # nothing hangs in the face of whoever takes the stair
            verts += [tuple(c), tuple(c + u * long * 0.5 + v * long * 0.3), tuple(c + u * long), tuple(c + u * long * 0.5 - v * long * 0.3)]
            faces.append((k, k + 1, k + 2, k + 3))
        data = bpy.data.meshes.new("leaves")
        data.from_pydata(verts, [], faces)
        put(data, paint.leaf(tone))


# ---- The floors

def hexagon(r, high, material, z=0.0):
    ring = [(r * math.cos(math.pi * i / 3), r * math.sin(math.pi * i / 3)) for i in range(6)]
    verts = [(*p, 0) for p in ring] + [(*p, high) for p in ring]
    faces = [tuple(range(6)), tuple(range(6, 12))] + [(i, (i + 1) % 6, 6 + (i + 1) % 6, 6 + i) for i in range(6)]
    return mesh(("hexagon", round(r, 3), round(high, 3)), verts, faces, material, 0, loc=(0, 0, z))


def painted(name, x, y, wide=4.6, high=0.5, z=0.004):
    """A name you can read from above: woven into the front edge of a floor, or stencilled on the concrete."""
    text = name.upper()
    k = min(high, high * wide / width(text, high))
    ink = plain({"a": "#2D3130", "b": "#EDE9DF", "c": "#2B2521"}[look()], 0.75)
    write(text, k, ink, (x, y - k / 2, z), rot=(0, 0, 0), bold=0.55)


def floor(name, x, y, accent):
    with at(x, y):
        if look() == "b":  # only a painted outline on the bare concrete
            hexagon(CELL, 0.004, plain(accent, 0.7))
            hexagon(CELL - 0.09, 0.006, paint.floor())
        else:
            hexagon(CELL, 0.03, black())
            hexagon(CELL - 0.05, 0.036, cloth(accent, 160.0, 0.12))
            hexagon(CELL - 0.24, 0.042, cloth({"a": "#B9B1A2", "c": "#B39A79"}[look()], 160.0, 0.22))
    painted(name, x, y - CELL * math.sqrt(3) / 2 + 0.58, 3.7, 0.44, 0.05 if look() != "b" else 0.008)


def seat(dept, seed, pose, pick):
    """One place at a desk; the spot is the middle of the desk's edge, with the person on the -y side."""
    accent, kind = ACCENT[dept], WORK[dept]
    with at(0, 0, 0.74):
        shown = kind if pick.random() < 0.65 else pick.choice(("doc", "code", "terminal") if kind == "code" else ("doc", "chart", "canvas"))
        with at(0, 0.44):
            T.monitor(shown if pose else "terminal", seed, (0.75 if NIGHT[0] else 1.0) if pose else 0.0)
        T.clutter(seed * 7 + 3, accent)
    with at(pick.uniform(-0.05, 0.05), -0.35 if pose else -0.1, 0, pick.uniform(-7, 7) if pose else pick.uniform(-25, 25)):
        T.chair()
        if pose:
            with at(0, 0.02, 0):
                someone(pose, accent, {"lean": "mug"}.get(pose, "headphones" if pick.random() < 0.28 else None), seed % 2 == 0)
                if pose == "stuck":
                    MARKS.append(("stuck", tuple(base.here(0, 0.1, 1.62))))
                if pose == "ask":
                    MARKS.append(("waiting", tuple(base.here(0, 0.1, 1.62))))


def star(dept, taken, turn, seed):
    """Three desks that meet in the middle, two places on each: everyone can turn to everyone."""
    pick = random.Random(seed)
    hexagon(0.62, 0.05, T.timber(), 0.69)
    cyl(0.05, 0.69, (0, 0, 0), T.steel())
    with at(0, 0, 0.74):
        T.bush(seed % 3, 0.55, "#2A2B2D" if seed % 2 else "#B5694C")
    for arm in range(3):
        with at(0, 0, 0, turn + arm * 120), at(1.42, 0):
            T.table(1, 1.45, long=1.75)
            for k, side in enumerate((0, 180)):
                pose = taken[arm * 2 + k]
                with at(0.08, 0, 0), at(0, 0, 0, side), at(0, -0.7):
                    seat(dept, seed * 10 + arm * 2 + k, {"ask": "type"}.get(pose, pose), pick)
                    if pose == "ask":
                        MARKS.append(("waiting", tuple(base.here(0, -0.3, 1.62))))


def screenwall(name, kind, x, y, turn=0, wide=2.6):
    """A freestanding oak-framed board at the back of a floor: the name for people at eye level, and the work itself."""
    accent = ACCENT.get(name, "#33415C")
    with at(x, y, 0, turn):
        for sx in (-1, 1):
            box((0.07, 0.07, 1.98), (sx * wide / 2, 0, 0), T.timber("z"), bevel=0.006)
            box((0.09, 0.6, 0.05), (sx * wide / 2, 0, 0), black())
        box((wide - 0.07, 0.04, 1.14), (0, 0, 0.36), plain("#F0EEE9", 0.7) if kind != "cork" else plain("#B08A5B", 0.9), bevel=0)
        for face in (0, 180):
            with at(0, 0, 0, face):
                box((wide + 0.07, 0.035, 0.4), (0, -0.032, 1.54), plain(accent, 0.6), bevel=0.004)
                k = min(0.23, 0.23 * (wide - 0.3) / width(name.upper(), 0.23))
                write(name.upper(), k, plain("#1E1A1D" if name == "People & admin" else "#F6F3EC", 0.6), (0, -0.053, 1.74 - k / 2), bold=0.55)
        pick = random.Random(len(name) * 7)
        if kind == "notes":
            for c in range(7):
                for r in range(4):
                    if pick.random() < 0.7:
                        box((0.2, 0.012, 0.2), (-1.0 + c * 0.33, -0.028, 0.42 + r * 0.26), plain(pick.choice(("#E8D9A8", "#C7D3DE", "#C9DBC6", "#E4C4B2")), 0.8), bevel=0,
                            rot=(0, pick.uniform(-4, 4), 0))
        elif kind == "cork":
            for c in range(5):
                for r in range(2):
                    w, h = pick.uniform(0.28, 0.42), pick.uniform(0.33, 0.47)
                    box((w, 0.01, h), (-0.98 + c * 0.49, -0.026, 0.42 + r * 0.55), plain(pick.choice(("#F4F1EA", "#D9C3A5", accent, "#33415C", "#EDE2CF")), 0.8), bevel=0,
                        rot=(0, pick.uniform(-3, 3), 0))
        else:
            box((wide - 0.4, 0.03, 1.02), (0, -0.03, 0.44), plain("#1B1C1E", 0.35))
            with at(0, -0.05, 0.47):
                T.panel(wide - 0.46, 0.96, kind, len(name), 0.8 if NIGHT[0] else 1.1)


def department(name, col, row, stars, board=None, turn=90, plant=("palm", "paddle"), waiting=0, title=True):
    x, y = cell(col, row)
    accent = ACCENT[name]
    if title:
        floor(name, x, y, accent)
    up = 0.042 if look() != "b" else 0.006
    with at(x, y + 0.12, up):
        star(name, stars, turn, int(x * 3 + y * 2) % 50 + 3)
    if board:
        with at(x, y, up):
            screenwall(name, board, 0, CELL * 0.84)
    for k, kind in enumerate(plant):
        side = 1 if k else -1
        if kind and not (look() == "b" and k):
            with at(x + side * CELL * 0.70, y + CELL * 0.36, up):
                T.palm(k + row, 2.1) if kind == "palm" else T.paddle((k + row) % 3, accent if look() == "a" else "#B5694C")
    BADGES[name] = ((x - 2.3, y + 1.0, 2.2), sum(1 for p in stars if p) + (BADGES[name][1] if name in BADGES else 0), waiting)


def hub():
    x, y = cell(1, 1)
    with at(x, y):
        hexagon(CELL + 0.42, 0.15, black())
        hexagon(CELL + 0.40, 0.17, oak())
        hexagon(CELL - 0.02, 0.32, black())
        hexagon(CELL - 0.04, 0.34, oak())
        with at(0, -0.55, 0.34):
            T.table(2, 1.05, long=3.9)
            for i, sx in enumerate((-0.95, 0.95)):
                with at(sx, 0.47, 0.74, 180):
                    with at(0.42, 0.42, 0, -14):
                        T.monitor("doc", 90 + i, 0.8)
                    T.clutter(50 + i, ACCENT["Leadership"])
                with at(sx, 0.92, 0, 180):
                    T.chair("#5A4636")
                    person("type" if i == 0 else "listen", skin=(2, 0)[i], hair=(3, 1)[i], cut=("short", "bun")[i], top=(5, 0)[i], leg=(1, 0)[i], accent=ACCENT["Leadership"] if i else None)
        for i, (kind, title) in enumerate((("board", "TASK BOARD"), ("activity", "ACTIVITY"), ("usage", "USAGE"))):
            # Three real screens along the platform's far edges, turned towards the desk
            with at((-1.98, 0, 1.98)[i], (1.80, 2.62, 1.80)[i], 0.34, (38, 0, -38)[i]):
                for sx in (-0.55, 0.55):
                    bar((sx, 0.05, 0.03), (sx, 0.05, 1.0), 0.025, black(), 4)
                    box((0.06, 0.7, 0.035), (sx, 0.05, 0), black())
                box((2.2, 0.06, 1.34), (0, 0, 0.95), plain("#1B1C1E", 0.35), bevel=0.012)
                with at(0, -0.032, 0.99):
                    T.panel(2.12, 1.25, kind, 0, 0.8 if NIGHT[0] else 1.15)
                write(title, 0.115, plain("#1E1A1D", 0.6), (-0.94, -0.036, 2.03), centre=False)
        for sx in (-1, 1):
            with at(sx * 2.75, -0.95, 0.34):
                T.paddle(1, ACCENT["Leadership"] if sx < 0 else "#B5694C")
    painted("Leadership", x, y - CELL * math.sqrt(3) / 2 + 0.5, 3.4, 0.42, 0.344)
    BADGES["Leadership"] = ((x - 2.4, y + 1.5, 2.9), 2, 0)


def lounge():
    x, y = cell(0, 0)
    with at(x, y):
        if look() != "b":
            hexagon(CELL, 0.03, black())
            hexagon(CELL - 0.05, 0.038, cloth("#B9694A" if look() == "a" else "#8C3A2C", 160.0, 0.2))
            hexagon(CELL - 0.55, 0.044, cloth("#DCD3C3", 160.0, 0.2))
        else:
            hexagon(2.4, 0.02, cloth("#B9B2A4", 160.0, 0.2))
        for turn, units in ((180, 3), (60, 2), (-60, 2)):  # three sofas around one table, on the floor's own angles
            with at(0, 0, 0.044, turn - 180), at(0, 2.15, 0, 180):
                T.sofa(units)
                for sx, c in ((-0.6, "#C8962E"), (0.55, "#EFECE5")):
                    with at(sx, 0.02, 0.44, 12 * sx):
                        T.cushion(c, 0.44)
        with at(0, 0.1, 0.044):
            T.lowtable(0.58)
            box((0.26, 0.19, 0.025), (-0.15, -0.1, 0.34), plain("#C8962E", 0.7), rot=(0, 0, 30))
            cyl(0.04, 0.09, (0.2, 0.1, 0.34), plain("#F0EEE9", 0.4))
        with at(0.1, 2.1, 0.044):
            person("sofa", 0, 1, "bob", 6, 0, thing="laptop")
        with at(1.05, 0.75, 0.044):
            T.pouf()
        for px, py in ((-2.6, 1.3), (2.6, 1.3)):
            with at(px, py, 0.044):
                T.paddle(0 if px < 0 else 2)
    painted("Lounge", x, y - CELL * math.sqrt(3) / 2 + 0.8, 3.0, 0.42, 0.05 if look() != "b" else 0.008)


def moved(build, dx, dy, turn, tx, ty, tz=0.0):
    """One of the shared places, built where this hall wants it and without its old hanging sign."""
    before, hall.board = hall.board, lambda *a, **k: None
    with at(tx, ty, tz, turn), at(-dx, -dy):
        build()
    hall.board = before


def under():
    """Below the gallery: the coffee bar, the library, and white offices along the far wall."""
    moved(hall.coffee, 3.9, 40.6, 90, -11.9, 15.6)
    with at(EDGE + 0.09, 15.6, DECK - 0.36, 90):
        write("COFFEE", 0.27, plain("#F1EDE2", 0.6), (0, -0.09, 0.05), bold=0.55)
        write("LIBRARY", 0.27, plain("#F1EDE2", 0.6), (9.0, -0.09, 0.05), bold=0.55)
    for i, y in enumerate((23.0, 26.4)):
        with at(-14.5, y, 0, 90):
            T.cubbies(9, 6, 3 + i)
    if look() != "b":
        with at(-11.9, 24.6):
            T.rug(3.2, 5.0, "#C9BBA3", "#8C3A2C")
    for y, t in ((23.4, 150), (25.9, 30)):
        with at(-11.6, y, 0.016, t - 90):
            T.armchair("#7C8288" if y < 25 else "#8E7A5E")
    with at(-11.6, 24.65, 0.016):
        T.lowtable(0.36, 0.42)
    with at(-11.9, 28.8, 0, 90):
        T.sofa(2)
        with at(0.3, 0.05):
            person("sofa", 1, 2, "curly", 3, 3, thing="laptop")
    white = {"a": plain("#F0EEE9", 0.6), "b": paint.wall("block", "x"), "c": plain("#EAE2D4", 0.65)}[look()]
    for x0 in (-6.0, 0.0, 6.0):
        for x in (x0, x0 + 6.0):
            box((0.12, 3.4, DECK - 0.4), (x, LONG - 1.7, 0), white)
        box((6.0, 0.12, 0.7), (x0 + 3, LONG - 3.4, DECK - 1.1), white)
        for i in range(6):
            bar((x0 + 0.1 + i * 1.16, LONG - 3.4, 0), (x0 + 0.1 + i * 1.16, LONG - 3.4, DECK - 1.1), 0.025, black(), 4)
        box((5.9, 0.01, DECK - 1.1), (x0 + 3, LONG - 3.4, 0), glass(mirror=0.9), bevel=0)
        with at(x0 + 3, LONG - 1.6):
            T.table(2, 0.8, long=2.2)
            with at(0, 0.75, 0, 180):
                T.chair("#5B5E62")


DOOR = 4.2  # the middle of the sliding panel


def door():
    """The big sliding door, half open, at the entrance end of the west wall."""
    lamp("AREA", (MID, BACK - 6.4, 6.8), 420 if NIGHT[0] else 1500, "#FFCB95" if NIGHT[0] else "#FFF3E2", aim=(0, 1, 0.12), spread=(WIDE * 0.86, 3))
    if NIGHT[0]:  # the gallery's own lamps, and one at the foot of the tree
        lamp("AREA", ((WEST + EDGE) / 2, LONG * 0.527, 8.0), 330 * LONG / 40.8, "#FFCB95", spread=(3, LONG * 0.637))
        lamp("AREA", (MID, BACK + 1.2, 7.4), 220 * WIDE / 30.2, "#FFCB95", spread=(WIDE * 0.86, 2))
        lamp("SPOT", (STAIR[0] + 0.7, STAIR[1] - 0.6, 0.6), 420, "#FFD9A8", 0.1, 80, aim=(-0.12, 0.1, 1))
    with at(WEST + 0.12, 0, 0, 90):
        box((8.6, 0.08, 0.12), (4.4, 0, 5.02), black())
        with at(DOOR, -0.08):
            tone = old("#A24F36" if look() != "b" else "#7C8784", "#7F4A33", 0.64)
            box((4.4, 0.07, 4.9), (0, 0, 0.05), tone, bevel=0.004)
            for k in (0.06, 2.4, 4.72):
                box((4.4, 0.05, 0.2), (0, -0.05, k), tone)
            for sx in (-1, 0, 1):
                box((0.18, 0.05, 4.8), (sx * 2.1, -0.05, 0.06), tone)
            write("HQ", 0.95, plain("#F1EDE2", 0.7), (-0.75, -0.085, 3.0), bold=0.7)


GAPS = {}  # the app's rooms have a gap for a sliding door in front: room (left, near) -> (from, to) along that side


def panes(a, b, base_z, high, gap=None, rails=(0.03, 2.15)):
    """One glass side with thin black posts, open between `gap` (metres from a) up to 2.15 m."""
    (ax, ay), (bx, by) = a, b
    s, g = black(), glass(mirror=0.9)
    way = math.hypot(bx - ax, by - ay)
    turn = 0 if abs(by - ay) < 0.1 else 90
    on = lambda t: (ax + (bx - ax) * t / way, ay + (by - ay) * t / way)
    parts = [(0, way)] if not gap else [(0, gap[0]), (gap[1], way)]
    for z in (*rails, high):
        for p, q in parts if z < 2 else [(0, way)]:
            bar((*on(p), base_z + z), (*on(q), base_z + z), 0.03, s, 4)
    for p, q in parts:
        n = max(1, round((q - p) / 1.25))
        for i in range(n + 1):
            bar((*on(p + (q - p) * i / n), base_z), (*on(p + (q - p) * i / n), base_z + high), 0.026, s, 4)
        with at(*on((p + q) / 2), base_z, turn):
            box((q - p, 0.01, high), (0, 0, 0), g, bevel=0)
    if gap:
        with at(*on(sum(gap) / 2), base_z + 2.15, turn):
            box((gap[1] - gap[0], 0.01, high - 2.15), (0, 0, 0), g, bevel=0)


def room(name, x0, x1, y0, y1, front, inside, turn):
    """A glass room on the gallery. `front` is the side that faces the hall: 's' or 'e'. No ceiling, so it reads from above."""
    if (round(x0, 2), round(y0, 2)) in GAPS:
        gap = GAPS[round(x0, 2), round(y0, 2)]
        for side, (a, b) in (("s", ((x0, y0), (x1, y0))), ("e", ((x1, y0), (x1, y1))), ("n", ((x0, y1), (x1, y1))), ("w", ((x0, y0), (x0, y1)))):
            panes(a, b, DECK, 2.7, gap if side == front else None)
        return furnished(name, x0, x1, y0, y1, front, inside, turn)
    s, g, high = black(), glass(mirror=0.9), 2.7
    for (ax, ay), (bx, by) in (((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))):
        way = math.hypot(bx - ax, by - ay)
        n = max(2, round(way / 1.25))
        for z in (0.03, 2.15, high):
            bar((ax, ay, DECK + z), (bx, by, DECK + z), 0.03, s, 4)
        for i in range(n + 1):
            x, y = ax + (bx - ax) * i / n, ay + (by - ay) * i / n
            bar((x, y, DECK), (x, y, DECK + high), 0.026, s, 4)
        with at((ax + bx) / 2, (ay + by) / 2, DECK, 0 if abs(by - ay) < 0.1 else 90):
            box((way, 0.01, high), (0, 0, 0), g, bevel=0)
    furnished(name, x0, x1, y0, y1, front, inside, turn)


def furnished(name, x0, x1, y0, y1, front, inside, turn):
    """A room's name and what stands in it."""
    spot = ((x0 + x1) / 2, y0 - 0.06, DECK + 2.2, 0) if front == "s" else (x1 + 0.06, (y0 + y1) / 2, DECK + 2.2, 90)
    if name:
        with at(*spot):
            w = width(name, 0.3) + 0.6
            box((w, 0.04, 0.5), (0, 0, 0), plain("#33415C", 0.6), bevel=0.004)
            write(name, 0.28, plain("#F6F3EC", 0.6), (0, -0.025, 0.11), bold=0.5)
    with at((x0 + x1) / 2, (y0 + y1) / 2, DECK):
        if look() != "b":
            box((x1 - x0 - 0.5, y1 - y0 - 0.5, 0.012), (0, 0, 0), cloth("#B9B4A8", 160.0, 0.2), bevel=0)
        with at(0, 0, 0.012, turn):
            inside()
        lamp("AREA", (0, 0, 2.65), 120 if NIGHT[0] else 14, "#FFD9AE", spread=(max(x1 - x0 - 1.5, 1), max(y1 - y0 - 1.5, 1)))


def upstairs():
    room("MEETING", 0.2, 8.4, 34.7, LONG - 0.4, "s", hall.meeting, 90)
    room("TRAINING", WEST + 0.5, EDGE - 1.2, 11.2, 18.0, "e", hall.training, 0)
    for x, y in ((-12.4, 9.0), (-12.4, 24.0), (11.4, 36.4)):  # easy chairs and plants in between
        with at(x, y, DECK):
            if look() != "b":
                T.rug(3.2, 2.2, "#C9C3B6" if look() == "a" else "#B98A63", "#8B8478")
            for a, t in ((-0.75, -60), (0.75, 60)):
                with at(a, 0.2, 0, t):
                    T.armchair("#7C8288" if y < 20 else "#8E7A5E")
            T.lowtable(0.32, 0.42)
    for i, (x, y) in enumerate(((-10.3, 20.0), (-14.2, 26.4), (-10.2, 32.6), (-2.6, 38.0), (13.3, 34.6), (9.4, 34.5), (-14.2, 34.0))):
        with at(x, y, DECK):
            T.palm(i % 3, 2.0) if i % 2 else T.paddle(i % 3)
    with at(-5.6, 36.6, DECK):  # a long standing table over the hall
        box((3.4, 0.8, 0.05), (0, 0, 1.0), T.timber(), bevel=0.006)
        for sx in (-1.5, 1.5):
            box((0.06, 0.6, 1.0), (sx, 0, 0), T.steel())
        for i in range(4):
            for side in (-1, 1):
                with at((i - 1.5) * 0.8, side * 0.65):
                    T.stool()
    for x, y, t, pose, thing in ((-5.2, 35.3, 10, "talk", None), (-10.4, 22.2, 90, "mug", "mug"), (-10.2, 28.4, 175, "walk", None), (10.0, 34.3, 0, "tablet", "tablet")):
        with at(x, y, DECK, t):
            someone(pose, thing=thing)


HANGS = 4.4                       # how high the lamps hang over the desks


def pendant(x, y):
    """A wide enamel lamp over a floor, on its own thin cable."""
    tone = plain({"a": "#2F4038", "b": "#8E918E", "c": "#7A3F2A"}[look()], 0.4)
    with at(x, y, HANGS):
        bar((0, 0, 0.3), (0, 0, VALLEY - HANGS + 0.6), 0.012, black(), 6)
        cyl(0.85, 0.34, (0, 0, 0), tone, top=0.2, sides=48)
        cyl(0.07, 0.16, (0, 0, 0.25), tone)
        cyl(0.77, 0.012, (0, 0, -0.012), glow("#FFD3A0", 9.0) if NIGHT[0] else glow("#FFF1DD", 1.2))
        if NIGHT[0]:
            lamp("SPOT", (0, 0, -0.05), 620, "#FFCB96", 0.4, 118)


def build(cut, night):
    NIGHT[0] = night
    BADGES.clear()
    MARKS.clear()
    hall._who[0] = 0
    shell(cut)
    frame(cut)
    crane(cut)
    gallery()
    staircase()
    under()
    upstairs()
    door()
    lounge()
    hub()
    department("Product", 1, 0, ["type", None, "lean", "type", None, None], "notes")
    department("Design", 2, 0, ["type", "lean", None, "type", None, None], "cork")
    department("Engineering", 0, 1, ["ask", "type", None, "type", "stuck", "type"], None, waiting=1, plant=("palm", None))
    department("Engineering", 0, 2, ["type", None, "type", "type", None, "type"], "terminal", waiting=1, plant=("paddle", "palm"))
    department("Data", 2, 1, ["type", None, "type", None, "type", None], "chart", plant=("paddle", "palm"))
    department("Business", 2, 2, ["type", "type", None, "lean", None, "type"], "doc")
    department("People & admin", 1, 2, ["type", None, "type", "type", None, "type"], "notes", plant=("paddle", "palm"))
    department("Marketing & sales", 2, 3, ["lean", "type", "type", None, "type", "type"], "cork")
    for (x, y), turn, pose, thing in (((-1.3, 8.8), -30, "walk", None), ((5.6, 20.7), 150, "walk", None), ((-12.6, 5.2), -80, "walk", None), ((-1.4, 21.0), 60, "talk", None),
                                      ((-0.6, 21.5), 235, "mug", "mug"), ((5.9, 13.0), 200, "walk", None), ((5.7, 29.6), 20, "walk", None)):
        with at(x, y, 0, turn):
            someone(pose, thing=thing)
    with at(-8.9, 8.6, 0, 130, 0.88) if not night else at(-4.1, 3.2, 0.044, 30, 0.9):
        dog(nap=night)
    with hidden(cut):
        for col in range(3):
            for row in range(4 if col != 1 else 3):
                if (col, row) != (0, 3):
                    pendant(*cell(col, row))
