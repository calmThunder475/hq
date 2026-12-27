"""The garage: every room and bay. x runs right, y runs back; the camera looks in from the front right."""
import math
import random

import kit
from kit import C, DEPT, area, at, ball, box, cyl, limb, mat, ring, spot, tube
from people import VIEW, person, status
from strokes import icon, width, write

BAY_W, BAY_D = 6.6, 5.8

TEAM = {
    "Product": [("type", "clipboard", "short"), ("read", "glasses", "bob"), ("type", None, "quiff"), None],
    "Design": [("type", "beret", "bob"), ("think", "stylus", "bun"), ("type", "glasses", "curly"), ("type", None, "long")],
    "Engineering": [("type", "headset", "short"), ("type", "headset", "curly"), ("stuck", None, "quiff"), ("type", "glasses", "bun")],
    "Data": [("type", "glasses", "long"), ("read", None, "short"), ("type", None, "bob"), None],
    "Business": [("type", "tie", "short"), ("read", "glasses", "bun"), None, ("type", "tie", "quiff")],
    "Marketing & sales": [("talk", "headset", "long"), ("type", None, "curly"), ("type", "cap", "short"), ("type", None, "bob")],
    "People & admin": [("type", "headset", "bun"), ("sleep", None, "short"), ("type", None, "long"), None],
}
SIGNS = {("Engineering", 2): "stuck", ("Engineering", 0): "waiting", ("People & admin", 1): "asleep"}


def screen(w, h, color, kind=0):
    """A lit screen facing -y, standing on the current spot, with small marks for the work on it."""
    box((w, 0.05, h), (0, 0, 0), mat("ink", rough=0.3), bevel=0.012)
    box((w - 0.05, 0.01, h - 0.05), (0, -0.028, 0.025), mat("#16243A", glow=0.8), bevel=0)
    pick, line = random.Random(kind), mat(color, glow=2.2)
    pale = mat("#C9D8EE", glow=1.2)
    rows = 6
    for i in range(rows):
        z = h - 0.09 - i * (h - 0.12) / rows
        if kind % 3 == 2:
            tall = (h - 0.14) * pick.uniform(0.2, 1)
            box((w * 0.08, 0.008, tall), (-w * 0.36 + i * w * 0.145, -0.036, 0.06), line if i % 2 else pale, bevel=0)
        else:
            long = w * pick.uniform(0.2, 0.62)
            box((long, 0.008, h * 0.045), (-w * 0.4 + long / 2 + (i % 3) * w * 0.06, -0.036, z), line if i % 3 else pale, bevel=0)


def chair(color="ink"):
    box((0.46, 0.44, 0.07), (0, -0.02, 0.36), mat(color), bevel=0.04)
    box((0.42, 0.06, 0.42), (0, -0.27, 0.48), mat(color), rot=(8, 0, 0), bevel=0.04)
    cyl(0.03, 0.3, (0, 0, 0.07), mat("steel_light", metal=0.6))
    for i in range(5):
        a = i * 1.2566
        limb((0, 0, 0.08), (0.24 * math.cos(a), 0.24 * math.sin(a), 0.045), 0.022, mat("steel"))


def desk(color, kind, who=None, dept=None, sign=None, skin=0):
    """A workbench desk; the person sits at the origin facing +y."""
    s = kit.style()
    box((1.55, 0.78, 0.075), (0, 0.74, 0.68), mat("orange" if s.key == "a" else "wood" if s.key == "b" else "cream"), bevel=0.025)
    for x in (-0.68, 0.68):
        for y in (0.42, 1.06):
            box((0.07, 0.07, 0.68), (x, y, 0), mat("steel"), bevel=0.01)
    box((0.42, 0.5, 0.42), (0.42, 0.78, 0.2), mat("container"), bevel=0.02)
    for i in range(3):
        box((0.34, 0.02, 0.02), (0.42, 0.52, 0.28 + i * 0.12), mat("steel_light", metal=0.5), bevel=0)
    with at(-0.08, 0.92, 0.755):
        cyl(0.1, 0.02, (0, 0, 0), mat("steel"))
        box((0.04, 0.03, 0.14), (0, 0.02, 0), mat("steel"))
        with at(0, 0, 0.12):
            if who:
                screen(0.72, 0.42, color, kind)
            else:
                box((0.72, 0.05, 0.42), (0, 0, 0), mat("ink", rough=0.25), bevel=0.012)
    box((0.42, 0.15, 0.02), (-0.08, 0.5, 0.755), mat("cream"), bevel=0.008)
    cyl(0.045, 0.1, (0.5, 0.6, 0.755), mat("white"))
    if s.detail:
        for i in range(3):
            box((0.2, 0.27, 0.025), (0.58, 0.88, 0.755 + i * 0.026), mat(["cream", color, "orange"][i]), rot=(0, 0, i * 7), bevel=0.004)
        tube([(-0.6, 0.98, 0.76), (-0.6, 0.98, 1.1), (-0.42, 0.86, 1.24)], 0.014, mat("steel_light", metal=0.6))
        cyl(0.075, 0.08, (-0.4, 0.84, 1.17), mat("orange"), top=0.03)
    chair()
    if who:
        pose, prop, cut = who
        person(dept, pose, skin=skin, hair=skin * 2 + kind, cut=cut, prop=prop, state=sign,
               wear="apron" if kind % 4 == 1 else "hoodie")


def plant(scale=1.0, kind=0):
    with at(scale=scale):
        cyl(0.17, 0.32, (0, 0, 0), mat("pot"), top=0.22, bevel=0.02)
        for i in range(9):
            a, tilt = i * 2.4, 0.18 + 0.03 * i
            tip = (tilt * math.cos(a) * 1.3, tilt * math.sin(a) * 1.3, 0.95 - 0.05 * i)
            tube([(0, 0, 0.3), (tip[0] * 0.4, tip[1] * 0.4, tip[2] * 0.75), tip], 0.012, mat("leaf_dark"))
            ball(0.17, tip, mat("leaf" if i % 2 else "leaf_dark"), (0.6, 1.1, 0.28), (18, 0, math.degrees(a) + 90))


def floor_lamp():
    cyl(0.16, 0.03, (0, 0, 0), mat("ink"))
    cyl(0.018, 1.6, (0, 0, 0), mat("ink"))
    cyl(0.24, 0.26, (0, 0, 1.55), mat("lamp", glow=2.6), top=0.13)
    spot((0, 0, 1.5), 28, angle=130, size=0.2)


def tool_chest(color="container"):
    box((0.8, 0.5, 0.8), (0, 0, 0.1), mat(color), bevel=0.03)
    for i in range(4):
        box((0.7, 0.02, 0.15), (0, -0.255, 0.16 + i * 0.18), mat(color, rough=0.35), bevel=0.008)
        box((0.4, 0.03, 0.02), (0, -0.28, 0.26 + i * 0.18), mat("steel_light", metal=0.7), bevel=0)
    for x in (-0.32, 0.32):
        cyl(0.05, 0.05, (x, -0.02, 0.05), mat("ink"), rot=(0, 90, 0))


def pegboard(dept, color):
    """That job's tools on the wall, facing -y."""
    box((1.7, 0.05, 1.15), (0, 0, 0), mat("wood"), bevel=0.015)
    steel, wood, hot = mat("steel_light", metal=0.6), mat("wood_dark"), mat(color)
    y = -0.06
    if dept == "Design":
        for i in range(6):
            cyl(0.075, 0.05, (-0.66 + i * 0.26, y, 0.8), mat(list(DEPT.values())[i + 1]), rot=(90, 0, 0))
        for i in range(5):
            box((0.05, 0.03, 0.4 + 0.05 * (i % 3)), (-0.6 + i * 0.2, y, 0.15), mat(["orange", "cream", "yellow"][i % 3]), bevel=0.01)
        ring(0.2, 0.02, (0.58, y, 0.38), steel, rot=(90, 0, 0))
    elif dept == "Data":
        for i, h in enumerate((0.25, 0.5, 0.38, 0.75, 0.62)):
            box((0.14, 0.04, h), (-0.6 + i * 0.2, y, 0.15), hot, bevel=0.01)
        ring(0.22, 0.05, (0.56, y, 0.66), mat("cream"), 0, 260, rot=(90, 0, 0))
    elif dept in ("Business", "People & admin", "Product"):
        for i in range(10):
            box((0.24, 0.02, 0.24), (-0.62 + (i % 5) * 0.31, y, 0.2 + (i // 5) * 0.42),
                mat(["cream", color, "yellow", "cream", "orange"][i * 3 % 5]), rot=(0, (i % 3 - 1) * 5, 0), bevel=0.004)
    elif dept == "Marketing & sales":
        for i in range(3):
            box((0.42, 0.02, 0.6), (-0.54 + i * 0.52, y, 0.3), mat([color, "cream", "yellow"][i]), bevel=0.004)
            ball(0.1, (-0.54 + i * 0.52, y - 0.02, 0.65), mat(["cream", "orange", color][i]), (1, 0.2, 1))
    else:
        for i in range(4):
            box((0.05, 0.03, 0.5 - i * 0.07), (-0.68 + i * 0.17, y, 0.45), steel, bevel=0.01)
            ring(0.055, 0.02, (-0.68 + i * 0.17, y, 0.97), steel, 300, 600, rot=(90, 0, 0))
        box((0.06, 0.04, 0.5), (0.12, y, 0.3), wood, bevel=0.01)
        box((0.26, 0.07, 0.11), (0.12, y, 0.8), steel, bevel=0.01)
        box((0.42, 0.06, 0.13), (0.55, y, 0.75), hot, bevel=0.02)
        box((0.12, 0.06, 0.26), (0.68, y, 0.52), mat("ink"), bevel=0.02)
        tube([[(0.36 + 0.13 * math.cos(a / 3), y, 0.32 + 0.13 * math.sin(a / 3)) for a in range(20)]], 0.02, mat("orange"))


def hex_sign(dept, color, count):
    """A floating six-sided sign with HQ's own icon and a badge with the number at work."""
    with at(turn=kit.facing(VIEW)):
        cyl(0.62, 0.1, (0, 0.05, -0.05), mat("#1C2740", rough=0.35), rot=(90, 0, 0), sides=6, bevel=0.03)
        points = [(0.6 * math.cos(math.radians(a)), 0, 0.6 * math.sin(math.radians(a))) for a in range(0, 360, 60)]
        tube(points, 0.035, mat(color, glow=3), closed=True, loc=(0, -0.05, 0))
        icon(dept, 0.62, mat(color, glow=3), 0.032, loc=(0, -0.09, 0))
        if count:
            cyl(0.2, 0.06, (0.52, -0.1, 0.4), mat("cream", glow=0.5), rot=(90, 0, 0), sides=32)
            write(str(count), 0.19, mat("ink"), 0.022, loc=(0.52, -0.17, 0.43))


def platform(w, d, color, boards=True):
    s = kit.style()
    box((w, d, 0.12), (0, 0, 0), mat("steel"), bevel=0.02)
    if boards:
        n = int(d / (0.48 if s.detail else 0.72 if not s.faceted else 0.95))
        step = (d - 0.36) / n
        for i in range(n):
            tone = ("plank1", "plank2", "plank3")[(i * 7) % 3]
            box((w - 0.36, step - 0.02, 0.04), (0, -d / 2 + 0.18 + step * (i + 0.5), 0.1), mat(tone), bevel=0.008)
    x, y = w / 2 - 0.08, d / 2 - 0.08
    tube([(-x, -y, 0.135), (x, -y, 0.135), (x, y, 0.135), (-x, y, 0.135)], 0.045, mat(color, glow=4.5), closed=True)


def bay(dept, seed=0):
    color, team = DEPT[dept], TEAM[dept]
    platform(BAY_W, BAY_D, color)
    with at(0, BAY_D / 2 + 0.02, 0):
        box((BAY_W - 0.1, 0.16, 3.7), (0, 0, 0), mat("brick", rough=0.9, pattern="brick"), bevel=0)
        box((BAY_W, 0.24, 0.12), (0, 0, 3.7), mat("steel"), bevel=0.02)
        size = min(0.52, 5.2 * 6 / width(dept))
        box((width(dept) * size / 6 + 0.5, 0.05, size + 0.36), (0, -0.12, 3.1 - size / 2 - 0.18), mat("#141A28", rough=0.4), bevel=0.03)
        write(dept, size, mat(color, glow=5), 0.035, loc=(0, -0.2, 3.1))
        with at(-1.9, -0.11, 1.35):
            pegboard(dept, color)
        with at(1.75, -0.12, 1.4):
            screen(1.7, 1.0, color, seed + 2)
    with at(z=0.14):
        at_work = 0
        for i, (x, y, turn) in enumerate(((-1.35, 0.95, -90), (1.35, 0.95, 90), (-1.35, -1.15, -90), (1.35, -1.15, 90))):
            with at(x, y, 0, turn):
                desk(color, seed + i, team[i], dept, SIGNS.get((dept, i)), skin=seed + i * 3)
            at_work += bool(team[i]) and team[i][0] not in ("sleep", "stuck")
        with at(-2.85, 2.1):
            plant(1.15, seed)
        with at(2.8, 2.2):
            floor_lamp()
        with at(-2.75, -1.9, 0, 90):
            tool_chest(["container", "orange", "yellow"][seed % 3])
        if seed % 2:
            with at(2.8, -2.2):
                plant(0.8, seed)
    with at(0, BAY_D / 2 - 0.15, 4.95, 0, 1.3):
        hex_sign(dept, color, at_work)
    spot((0, 0, 4.6), 150, angle=105, size=0.8)


def hub():
    glow = DEPT["Leadership"]
    cyl(3.5, 0.1, (0, 0, 0), mat("steel", metal=0.4), sides=64, bevel=0.03)
    cyl(3.2, 0.16, (0, 0, 0.02), mat("#4A5870", metal=0.3), sides=64, bevel=0.03)
    for i in range(24):
        with at(turn=i * 15):
            box((0.05, 0.5, 0.02), (0, 2.85, 0.18), mat("steel_light", metal=0.5), bevel=0)
    cyl(2.45, 0.12, (0, 0, 0.14), mat("wood"), sides=64, bevel=0.02)
    ring(3.34, 0.045, (0, 0, 0.13), mat(glow, glow=4))
    ring(2.5, 0.04, (0, 0, 0.24), mat(glow, glow=4))
    with at(z=0.26):
        # A curved workbench, open at the back
        for i in range(13):
            with at(turn=-120 + i * 20 + 0):
                box((0.62, 0.62, 0.07), (0, -1.55, 0.7), mat("orange"), bevel=0.015)
                box((0.56, 0.06, 0.7), (0, -1.75, 0), mat("wood_dark"), bevel=0.01)
        for x, cut, prop, skin in ((-0.7, "quiff", "tie", 1), (0.75, "bun", "clipboard", 2)):
            with at(x, -0.55, 0, 180):
                chair("cream")
                person("Leadership", "type" if x < 0 else "talk", skin=skin, hair=skin + 1, cut=cut, prop=prop)
        with at(-0.7, -1.5, 0.77, 180):
            screen(0.6, 0.36, glow, 4)
    for (dx, title, kind), turn in zip(((-2.35, "Task board", "board"), (0, "Activity", "feed"), (2.35, "Usage", "bars")), (14, 0, -14)):
        with at(turn=VIEW):
            with at(dx * 1.42, 2.2 - abs(dx) * 0.16, 2.3, turn, 1.4):
                floating(title, kind, glow)
    spot((0, 0, 5), 190, angle=80, size=0.8)


def floating(title, kind, glow):
    w, h = 2.15, 1.45
    box((w, 0.05, h), (0, 0, 0), mat("#13203A", glow=0.7, rough=0.3), bevel=0.03)
    x = w / 2 - 0.02
    tube([(-x, -0.03, 0.02), (x, -0.03, 0.02), (x, -0.03, h - 0.02), (-x, -0.03, h - 0.02)], 0.016, mat(glow, glow=3), closed=True)
    write(title, 0.14, mat("cream", glow=1.8), 0.014, loc=(0, -0.05, h - 0.2))
    tones = [mat(v, glow=1.6) for v in list(DEPT.values())[1:]]
    if kind == "board":
        for col, n in enumerate((3, 4, 2, 3)):
            for row in range(n):
                box((0.42, 0.02, 0.17), (-0.74 + col * 0.49, -0.04, 0.88 - row * 0.23), tones[(col * 2 + row) % 7], bevel=0.008)
    elif kind == "feed":
        for row in range(5):
            ball(0.055, (-0.85, -0.05, 0.98 - row * 0.2), tones[row], (1, 0.3, 1))
            box((1.0 + 0.25 * (row * 2 % 3), 0.02, 0.055), (-0.1 + 0.125 * (row * 2 % 3) - 0.1, -0.04, 0.955 - row * 0.2), mat("#C9D8EE", glow=1.1), bevel=0)
    else:
        for col in range(7):
            box((0.17, 0.02, 0.25 + 0.65 * abs(math.sin(col * 1.3 + 0.6))), (-0.78 + col * 0.26, -0.04, 0.14), tones[col], bevel=0.008)


def rail(points, z):
    steel = mat("yellow")
    for a, b in zip(points, points[1:]):
        for h in (0.5, 0.95):
            limb((*a, z + h), (*b, z + h), 0.024, steel)
        n = max(int(math.dist(a, b) / 1.1), 1)
        for i in range(n + 1):
            p = [a[k] + (b[k] - a[k]) * i / n for k in (0, 1)]
            limb((*p, z), (*p, z + 0.95), 0.024, steel)


def meeting_and_training():
    """A shipping container for meetings with the steel training deck above it."""
    red, w, d, h = mat("container"), 3.3, 6.6, 2.6
    box((w, d, 0.14), (0, 0, 0), mat("steel"))
    box((w - 0.2, d - 0.2, 0.03), (0, 0, 0.14), mat("wood"), bevel=0)
    for i in range(int(d / 0.3)):
        box((0.12 if i % 2 else 0.06, 0.29, h), (-w / 2 + 0.06, -d / 2 + 0.15 + i * 0.3, 0.1), red, bevel=0.01)
    for i in range(int(w / 0.3)):
        box((0.29, 0.12 if i % 2 else 0.06, h), (-w / 2 + 0.15 + i * 0.3, d / 2 - 0.06, 0.1), red, bevel=0.01)
    for x in (-w / 2, w / 2):
        for y in (-d / 2, d / 2):
            box((0.16, 0.16, h + 0.1), (x, y, 0), red, bevel=0.01)
    for x in (-w / 2, w / 2):
        box((0.14, d, 0.2), (x, 0, h), red, bevel=0.01)
    for y in (-d / 2, d / 2):
        box((w, 0.14, 0.2), (0, y, h), red, bevel=0.01)
    glass, frame = mat("glass", glass=0.86, rough=0.05), mat("ink")
    for i in range(4):
        box((0.03, d / 4 - 0.1, h - 0.15), (w / 2, -d / 2 + d / 8 + i * d / 4, 0.15), glass, bevel=0)
        box((0.07, 0.06, h - 0.15), (w / 2, -d / 2 + i * d / 4, 0.15), frame, bevel=0)
    for x in (-0.82, 0.82):
        box((1.5, 0.03, h - 0.15), (x, -d / 2, 0.15), glass, bevel=0)
        box((0.05, 0.08, 0.7), (x * 0.12, -d / 2 - 0.05, 0.9), mat("cream"), bevel=0.01)
    box((1.15, 3.3, 0.08), (-0.1, 0, 0.72), mat("wood"), bevel=0.03)
    box((0.3, 2, 0.72), (-0.1, 0, 0), mat("steel"))
    people = [(-1.05, 0.9, -90, "Product"), (-1.05, -0.7, -90, "Engineering"), (0.95, 0.1, 90, "Design")]
    for i, (x, y, turn, dept) in enumerate(people):
        with at(x, y, 0.17, turn):
            chair("orange")
            person(dept, "talk" if i != 1 else "think", skin=i + 1, hair=i, cut=["bob", "short", "curly"][i])
    with at(-0.1, d / 2 - 0.2, 1.0):
        screen(1.9, 1.1, DEPT["Leadership"], 2)
    area((0, 0, h - 0.05), (2.2, 5), 70, "lamp")
    write("Meeting", 0.42, mat("cream", glow=4), 0.028, loc=(0.3, -3.68, 3.24))
    # The deck
    top, dw, dd = 3.0, 4.3, 7.2
    for x in (-dw / 2 + 0.1, dw / 2 - 0.1):
        for y in (-dd / 2 + 0.1, 0, dd / 2 - 0.1):
            box((0.14, 0.14, top), (x, y, 0), mat("steel", metal=0.4), bevel=0.01)
    box((dw, dd, 0.14), (0, 0, top), mat("steel", metal=0.3), bevel=0.01)
    for i in range(12):
        box((dw - 0.2, 0.56, 0.03), (0, -dd / 2 + 0.42 + i * 0.578, top + 0.13), mat(("deck", "plank3")[i % 2]), bevel=0.004)
    z, x, y = top + 0.16, dw / 2 - 0.05, dd / 2 - 0.05
    rail([(-x + 1.1, -y), (x, -y), (x, y), (-x, y), (-x, -y)], z)
    with at(0.1, y - 0.25, z):
        box((2.2, 0.06, 1.0), (0, 0, 0.55), mat("white", rough=0.3), bevel=0.02)
        write("Training", 0.2, mat("container"), 0.02, loc=(0, -0.06, 1.35))
        for i in range(4):
            box((1.9 - i * 0.3, 0.01, 0.03), (-0.15 * i, -0.04, 1.12 - i * 0.14), mat(["ink", "orange", "ink", "leaf"][i]), bevel=0)
        for sx in (-0.95, 0.95):
            box((0.05, 0.05, 0.6), (sx, 0, 0), mat("steel"))
    for i, (dx, dept) in enumerate(((-0.95, "Data"), (0.95, "Engineering"))):
        with at(dx, 0.4, z):
            desk(DEPT[dept], 5 + i, ("read", None, ["bun", "short"][i]), dept, skin=i + 2)
    with at(-1.6, -2.4, z):
        plant(0.9)
    spot((0, 0.4, 6.6), 130, angle=90, size=0.5)
    # Stairs down to the front
    for i in range(12):
        box((1.0, 0.3, 0.05), (-dw / 2 + 0.6, -dd / 2 - 0.15 - i * 0.28, top - 0.1 - i * 0.25), mat("steel_light", metal=0.4), bevel=0.008)
    for sx in (-dw / 2 + 0.08, -dw / 2 + 1.12):
        limb((sx, -dd / 2, top), (sx, -dd / 2 - 3.45, 0.05), 0.05, mat("yellow"))
        limb((sx, -dd / 2, top + 0.95), (sx, -dd / 2 - 3.45, 1.0), 0.026, mat("yellow"))
        limb((sx, -dd / 2 - 3.45, 0), (sx, -dd / 2 - 3.45, 1.0), 0.026, mat("yellow"))


def sofa(w, color):
    leather = mat(color, rough=0.45)
    box((w, 0.9, 0.3), (0, 0, 0.1), leather, bevel=0.06)
    box((w, 0.24, 0.55), (0, 0.38, 0.3), leather, bevel=0.07)
    for x in (-w / 2 + 0.1, w / 2 - 0.1):
        box((0.22, 0.9, 0.36), (x, 0, 0.25), leather, bevel=0.07)
    n = round(w / 0.8)
    for i in range(n):
        box(((w - 0.45) / n - 0.02, 0.62, 0.17), (-(w - 0.45) / 2 + (w - 0.45) / n * (i + 0.5), -0.1, 0.38), leather, bevel=0.05)


def library():
    platform(6.2, 5.2, DEPT["Leadership"])
    pick = random.Random(4)
    tones = ["container", "cream", "orange", "leaf_dark", "denim", "yellow", "#8468D8", "wood_dark"]
    with at(z=0.14):
        for x, y, turn, w in ((-0.1, 2.2, 0, 5.4), (-2.7, 0.2, 90, 3.2)):
            with at(x, y, 0, turn):
                for px in (-w / 2, 0, w / 2):
                    for py in (-0.18, 0.18):
                        box((0.06, 0.06, 2.3), (px, py, 0), mat("orange"), bevel=0.006)
                for level in range(4):
                    z = 0.25 + level * 0.6
                    box((w, 0.44, 0.05), (0, 0, z), mat("wood"), bevel=0.01)
                    at_x = -w / 2 + 0.1
                    while level < 3 and at_x < w / 2 - 0.2:
                        t, h = pick.uniform(0.06, 0.12), pick.uniform(0.3, 0.46)
                        if pick.random() > 0.1:
                            box((t, 0.28, h), (at_x + t / 2, -0.02, z + 0.05), mat(pick.choice(tones)), bevel=0.006)
                        at_x += t + 0.008
        box((3.2, 2.2, 0.025), (0.7, -0.6, 0), mat("rug"), bevel=0.01)
        with at(1.2, 0.55):
            sofa(2.4, "leather")
        with at(1.2, 0.35, 0.02, 180):
            person("Data", "read", skin=0, hair=4, cut="bob", prop="tablet")
        cyl(0.42, 0.06, (0.9, -0.95, 0.36), mat("wood_dark"), bevel=0.01)
        cyl(0.05, 0.36, (0.9, -0.95, 0), mat("ink"))
        with at(2.7, 0.7):
            floor_lamp()
        with at(2.6, -2.0):
            plant(1.0)
    with at(turn=0):
        write("Library", 0.4, mat("cream", glow=4.5), 0.032, loc=(-0.1, 1.95, 2.95))
        limb((-1.2, 2.2, 2.2), (-1.2, 2.2, 3.2), 0.02, mat("ink"))
        limb((1.0, 2.2, 2.2), (1.0, 2.2, 3.2), 0.02, mat("ink"))


def lounge():
    box((5.6, 4.0, 0.03), (0, 0, 0), mat("rug"), bevel=0.02)
    box((5.1, 3.5, 0.035), (0, 0, 0), mat("container"), bevel=0.02)
    box((4.7, 3.1, 0.04), (0, 0, 0), mat("cream"), bevel=0.02)
    with at(-0.3, 1.2):
        sofa(2.8, "orange")
    with at(-2.0, -0.4, 0, 90):
        sofa(1.7, "denim")
    box((1.3, 0.7, 0.08), (-0.2, -0.35, 0.34), mat("wood"), bevel=0.02)
    for x in (-0.7, 0.3):
        box((0.3, 0.6, 0.32), (x, -0.35, 0.03), mat("wood_dark"))
    cyl(0.05, 0.1, (-0.1, -0.3, 0.42), mat("white"))
    # Pinball: made up for HQ
    with at(2.1, 0.7, 0, -20):
        for x in (-0.28, 0.28):
            for y in (-0.6, 0.55):
                box((0.06, 0.06, 0.75), (x, y, 0), mat("steel_light", metal=0.7))
        box((0.74, 1.5, 0.24), (0, 0, 0.75), mat("#8468D8"), rot=(6, 0, 0))
        box((0.62, 1.3, 0.02), (0, -0.02, 1.0), mat("#2FD6C3", glow=1.2), rot=(6, 0, 0), bevel=0)
        for i in range(6):
            cyl(0.05, 0.06, (-0.18 + (i % 3) * 0.18, 0.05 + (i // 2) * 0.17, 1.03), mat(["orange", "yellow", "#FF62AE"][i % 3], glow=2))
        box((0.74, 0.2, 0.72), (0, 0.75, 1.0), mat("#8468D8"))
        box((0.62, 0.02, 0.5), (0, 0.64, 1.12), mat("yellow", glow=1.8), bevel=0)


def coffee():
    """The coffee bar on an old workbench."""
    box((3.4, 0.85, 0.1), (0, 0, 0.92), mat("wood"), bevel=0.02)
    for x in (-1.55, 1.55):
        for y in (-0.32, 0.32):
            box((0.1, 0.1, 0.92), (x, y, 0), mat("steel"))
    box((3.0, 0.7, 0.05), (0, 0, 0.25), mat("deck"))
    box((0.85, 0.55, 0.62), (-0.85, 0.05, 1.02), mat("container", rough=0.3), bevel=0.04)
    box((0.66, 0.06, 0.26), (-0.85, -0.25, 1.08), mat("ink"), bevel=0.01)
    for x in (-1.02, -0.68):
        cyl(0.035, 0.12, (x, -0.28, 1.28), mat("steel_light", metal=0.8))
        cyl(0.045, 0.08, (x, -0.28, 1.03), mat("white"))
    cyl(0.1, 0.26, (0.0, 0.05, 1.02), mat("glass", glass=0.5), top=0.13)
    for i in range(5):
        cyl(0.055, 0.1, (0.45 + (i % 3) * 0.17, 0.12 - (i // 3) * 0.18, 1.02), mat(["orange", "cream", "leaf"][i % 3]))
    with at(1.35, 0.05, 1.02):
        plant(0.42)
    box((0.9, 0.75, 1.75), (2.35, 0.05, 0), mat("leaf_dark" if kit.style().detail else "leaf", rough=0.3), bevel=0.09)
    box((0.86, 0.02, 0.03), (2.35, -0.34, 1.15), mat("ink"), bevel=0)
    for z in (0.75, 1.3):
        box((0.04, 0.06, 0.28), (2.02, -0.36, z), mat("steel_light", metal=0.8))


def shell(sky):
    """Floor, the two standing walls, the entrance, trusses and string lights. Front and right are cut away."""
    s = kit.style()
    X0, X1, Y0, Y1, H = -18, 18.2, -15.4, 12.6, 5.6
    cx, cy, w, d = (X0 + X1) / 2, (Y0 + Y1) / 2, X1 - X0, Y1 - Y0
    box((w + 0.6, d + 0.6, 0.6), (cx, cy, -0.62), mat("#1D2434"), bevel=0.04)
    box((w, d, 0.04), (cx, cy, -0.04), mat("floor", pattern="concrete"), bevel=0)
    for i in range(1, 6):
        box((0.03, d, 0.004), (X0 + w * i / 6, cy, 0), mat("floor_line"), bevel=0)
    for i in range(1, 5):
        box((w, 0.03, 0.004), (cx, Y0 + d * i / 5, 0), mat("floor_line"), bevel=0)
    # Painted lanes round the hub
    ring(4.6, 0.045, (0.9, -1.6, 0.0), mat("yellow"))
    step = 0.45 if not s.detail else 0.3
    for x, y, turn, length in ((cx, Y1, 0, w), (X0, cy, 90, d)):
        with at(x, y, 0, turn):
            door = turn == 0
            box((length, 0.2, 1.0), (0, 0.15, 0), mat("brick", rough=0.9, pattern="brick"), bevel=0)
            box((length, 0.12, H - 1.0), (0, 0.17, 1.0), mat("corrugated"), bevel=0)
            for i in range(int(length / step)):
                u = -length / 2 + step * (i + 0.5)
                if door and abs(u + 14.2 + cx) < 2.1:
                    continue
                box((step * 0.5, 0.08, H - 1.0), (u, 0.1, 1.0), mat("rib"), bevel=0.02)
            box((length + 0.3, 0.34, 0.2), (0, 0.12, H), mat("steel"), bevel=0.02)
            for i in range(6):
                box((0.24, 0.3, H), (-length / 2 + 0.15 + (length - 0.3) * i / 5, 0.02, 0), mat("steel", metal=0.3), bevel=0.02)
    # Entrance: a roller door, half up, with the sky behind
    with at(-14.2, Y1 - 0.12):
        box((3.9, 0.12, 4.0), (0, 0.14, 0), mat(sky, glow=1.4), bevel=0)
        for i in range(8):
            box((3.8, 0.1, 0.23), (0, 0, 2.2 + i * 0.24), mat("orange"), bevel=0.02)
        for x in (-2.0, 2.0):
            box((0.2, 0.3, 4.2), (x, 0, 0), mat("yellow"), bevel=0.02)
        box((4.2, 0.5, 0.45), (0, -0.05, 4.1), mat("steel"), bevel=0.05)
        write("HQ", 0.6, mat("cream", glow=5), 0.05, loc=(0, -0.38, 5.05))
        box((3.2, 1.3, 0.02), (0, -1.1, 0), mat("steel"), bevel=0)
        with at(1.6, -3.4, 0, 170):
            person("Business", "walk", skin=3, hair=1, cut="short", prop="box")
    # Roof: trusses that stop where the view is cut away
    steel = mat("steel_light", metal=0.4)
    for x in (-10.4, -3.3, 3.7, 10.7, 17.7):
        long, z = 3.4, H + 0.15
        for dz in (0, 0.7):
            limb((x, Y1, z + dz), (x, Y1 - long + dz, z + dz), 0.055, steel)
        for i in range(4):
            a = Y1 - i * 0.8
            limb((x, a, z), (x, a - 0.4, z + 0.7), 0.03, steel)
            limb((x, a - 0.4, z + 0.7), (x, a - 0.8, z), 0.03, steel)
    for x in (0.2, 14.2):
        with at(x, Y1 - 0.6, H + 1.35):
            box((5.2, 1.2, 0.05), (0, 0, 0), mat(sky, glow=0.5, glass=0.65), bevel=0)
            tube([(-2.6, -0.6, 0), (2.6, -0.6, 0), (2.6, 0.6, 0), (-2.6, 0.6, 0)], 0.05, steel, closed=True)
    string_lights([(-17.7, 12.3), (-10.4, 12.2), (-3.3, 12.2), (3.7, 12.2), (10.7, 12.2), (17.7, 12.2)], H)
    string_lights([(-17.7, 12.3), (-17.6, 5.4), (-17.6, -1.6), (-17.6, -8.4), (-17.6, -15.2)], H)


def string_lights(posts, z):
    bulb, wire = mat("lamp", glow=7), mat("ink")
    for a, b in zip(posts, posts[1:]):
        line = []
        for i in range(13):
            t = i / 12
            line.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, z + 0.45 - 0.3 * 4 * t * (1 - t)))
        tube(line, 0.013, wire)
        for p in line[1::2]:
            ball(0.075, (p[0], p[1], p[2] - 0.08), bulb)


def build(sky):
    shell(sky)
    for i, dept in enumerate(("Product", "Design", "Engineering", "Data")):
        with at(-6.8 + i * 7.0, 9.45):
            bay(dept, i)
    for i, dept in enumerate(("Business", "Marketing & sales", "People & admin")):
        with at(-14.85, 2.0 - i * 6.95, 0, 90):
            bay(dept, i + 4)
    with at(0.9, -1.6, 0, 0, 1.0):
        hub()
    with at(-13.9, 8.0, 0, 38):
        van()
    clutter()
    with at(11.6, -1.2):
        meeting_and_training()
    with at(13.4, -10.6):
        library()
    with at(-6.4, -9.6):
        lounge()
    with at(1.6, -10.6):
        coffee()
    walkers()


def van():
    """HQ's own little delivery van, parked by the door."""
    paint, trim = mat("cream", rough=0.3), mat("orange", rough=0.3)
    box((1.8, 3.5, 0.62), (0, 0, 0.32), trim, bevel=0.1)
    box((1.76, 3.0, 1.05), (0, 0.22, 0.88), paint, bevel=0.17)
    box((1.5, 0.05, 0.52), (0, -1.28, 1.2), mat("ink", rough=0.1), rot=(-4, 0, 0), bevel=0.02)
    for x in (-0.88, 0.88):
        box((0.04, 0.72, 0.46), (x, -0.72, 1.24), mat("ink", rough=0.1), bevel=0.01)
        ball(0.13, (x * 0.72, -1.74, 0.66), mat("lamp", glow=2.5), (1, 0.4, 1))
        for y in (-1.08, 1.12):
            cyl(0.34, 0.24, (x * 0.96, y, 0.22), mat("ink"), rot=(0, 90, 0), bevel=0.04)
            cyl(0.17, 0.27, (x * 0.96, y, 0.205), mat("steel_light", metal=0.6), rot=(0, 90, 0))
        write("HQ", 0.5, trim, 0.045, loc=(x * 1.02, 0.75, 1.42), rot=(90, 0, 90 if x > 0 else -90))
    for y in (-0.5, 0.3, 1.1):
        box((1.6, 0.06, 0.06), (0, y, 1.96), mat("ink"))
    box((1.0, 0.8, 0.3), (0, 0.4, 2.02), mat("wood"))


def clutter():
    """What makes it a garage: lanes, tyres, pallets, a bicycle, a hoist, crates."""
    yellow = mat("yellow")
    for a, b in (((-10.6, 5.9), (17.6, 5.9)), ((-11.3, 5.3), (-11.3, -14.9))):
        for off in (0, 0.9):
            sx = off if a[0] == b[0] else 0
            p, q = (a[0] + sx, a[1] - (0 if sx else off), 0.004), (b[0] + sx, b[1] - (0 if sx else off), 0.004)
            tube([p, q], 0.032, yellow)
    for x, y, n in ((6.9, -7.2, 4), (7.8, -7.6, 3), (7.1, -8.1, 2)):
        for i in range(n):
            ring(0.27, 0.13, (x, y, 0.13 + i * 0.25), mat("ink", rough=0.8))
    for x, y, turn, n in ((-9.0, -2.2, 8, 3), (6.3, -13.2, -10, 2)):
        with at(x, y, 0, turn):
            for j in range(4):
                box((1.5, 0.24, 0.05), (0, -0.48 + j * 0.32, 0.12), mat("deck"), bevel=0.008)
            for j in (-0.6, 0, 0.6):
                box((0.1, 1.2, 0.12), (j, 0, 0), mat("wood_dark"), bevel=0.008)
            for j, (cx, cy, z) in enumerate(((-0.35, 0, 0.17), (0.38, 0.1, 0.17), (-0.1, 0.02, 0.77))[:n]):
                box((0.68, 0.66, 0.6), (cx, cy, z), mat(["rug", "cream", "orange"][j]), rot=(0, 0, j * 8), bevel=0.02)
                box((0.12, 0.67, 0.602), (cx, cy, z), mat("wood"), rot=(0, 0, j * 8), bevel=0)
    with at(-9.0, -5.2, 0, 60):
        bicycle()
    with at(5.6, 1.9, 0, -35):
        tool_chest("container")
        box((0.5, 0.3, 0.2), (0, 0, 0.9), mat("yellow"), bevel=0.03)
    for x, y in ((-10.3, 6.9), (17.2, -5.6), (4.9, -14.4), (-10.0, -14.3)):
        with at(x, y):
            plant(1.5)


def bicycle():
    red, dark = mat("container"), mat("ink")
    for y in (-0.55, 0.55):
        ring(0.33, 0.03, (0, y, 0.36), dark, rot=(0, 90, 0))
        ring(0.05, 0.03, (0, y, 0.36), mat("steel_light", metal=0.6), rot=(0, 90, 0))
    a, b, c, d = (0, -0.55, 0.36), (0, -0.05, 0.34), (0, -0.2, 0.82), (0, 0.4, 0.86)
    for p, q in ((a, b), (a, c), (b, c), (c, d), (b, d), (d, (0, 0.55, 0.36))):
        limb(p, q, 0.026, red)
    limb((-0.24, 0.36, 1.0), (0.24, 0.36, 1.0), 0.02, dark)
    limb((0, 0.4, 0.86), (0, 0.36, 1.0), 0.02, dark)
    box((0.14, 0.27, 0.06), (0, -0.22, 0.88), mat("wood_dark"), bevel=0.02)
    box((0.3, 0.24, 0.2), (0, 0.62, 0.8), mat("wood"), bevel=0.02)


def walkers():
    with at(-6.6, -4.4, 0, -130):
        person("Marketing & sales", "walk", skin=2, hair=5, cut="long", prop="tablet")
    with at(6.2, 3.0, 0, 30):
        person("Design", "walk", skin=0, hair=3, cut="short", prop="mug")
    with at(0.6, -11.8, 0, 10):
        person("Engineering", "hold", skin=3, hair=0, cut="bun", prop="mug")
    with at(-4.6, -11.4, 0, 170):
        person("Product", "celebrate", skin=1, hair=2, cut="curly", state="wave")


def sheet():
    """The people, close up: one per department in front, the poses and signs behind."""
    box((40, 40, 0.1), (0, 8, -0.1), mat("floor", pattern="concrete"), bevel=0)
    box((40, 0.2, 9), (0, 4.6, 0), mat("brick", rough=0.9, pattern="brick"), bevel=0)
    front = [("Leadership", "idle", "tie", "quiff"), ("Product", "hold", "clipboard", "bob"), ("Design", "think", "beret", "bun"),
             ("Engineering", "walk", "headset", "short"), ("Data", "hold", "tablet", "long"), ("Business", "idle", "glasses", "short"),
             ("Marketing & sales", "celebrate", "cap", "curly"), ("People & admin", "hold", "box", "bun")]
    for i, (dept, pose, prop, cut) in enumerate(front):
        with at(-4.55 + i * 1.3, 0, 0, 180 + (12 if i < 4 else -12) * (1 if i % 2 else 0.4)):
            person(dept, pose, skin=i * 3 + i // 4, hair=i, cut=cut, prop=prop, wear="apron" if i in (2, 5) else "hoodie")
        ring(0.5, 0.025, (-4.55 + i * 1.3, 0, 0.01), mat(DEPT[dept], glow=4))
    back = [("Engineering", "type", "waiting", "curly"), ("Product", "stuck", "stuck", "short"),
            ("People & admin", "sleep", "asleep", "bob"), ("Data", "celebrate", "wave", "quiff")]
    with at(0, 2.5, 0.55):
        box((11.4, 2.4, 0.55), (0, 0.2, -0.55), mat("wood_dark"), bevel=0.02)
        for i, (dept, pose, state, cut) in enumerate(back):
            with at(-4.0 + i * 2.66, 0.2, 0, 125 if pose != "celebrate" else 180):
                if pose == "celebrate":
                    person(dept, pose, skin=i, hair=i + 2, cut=cut)
                else:
                    desk(DEPT[dept], i, (pose, None, cut), dept, skin=i + 1)
            with at(-4.0 + i * 2.66, 0.2, 1.6 + 0.35 * (kit.style().tall - 1)):
                status(state, 0.3)
    area((-4, -6, 6), (5, 4), 900, "#FFE3C2", aim=(0.5, 1, -0.75))
    area((6, -5, 5), (3, 3), 380, "#BFD4FF", aim=(-0.8, 1, -0.6))
