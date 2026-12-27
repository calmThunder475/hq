"""People and the company dog: natural proportions, simple faces, everyday clothes. They face +y; feet at z = 0."""
import math

from mathutils import Euler, Matrix, Vector

import base
from base import at, ball, bar, box, cyl, fused, put, tube
from paint import cloth, plain, screen

SKIN = ["#E7B998", "#C98F6B", "#8E5B3F", "#5C3A29", "#DDA883"]
HAIR = ["#2B211C", "#4A3022", "#7A5232", "#17161A", "#B08A5B", "#8B8884"]
TOP = ["#E6E1D6", "#3C4450", "#8E9A8B", "#5B6B7F", "#C9BBA3", "#2C2F34", "#6B3B3C", "#70808C", "#D9D8D3", "#5E6248"]
LEG = ["#2F3A4C", "#33343A", "#8C7B62", "#4B5E78", "#55534F"]

# Joints in metres. hip/chest/head are centres on the middle line; arms and legs are (left, right).
#   legs: hip joint is worked out; then knee, ankle, and the way the foot points
STAND = dict(hip=(0, 0, 0.95), chest=(0, 0.0, 1.30), head=(0, 0.03, 1.62), look=0,
             legs=[((-0.1, 0.02, 0.5), (-0.11, -0.01, 0.09)), ((0.1, 0.02, 0.5), (0.11, -0.01, 0.09))],
             arms=[((-0.25, -0.02, 1.15), (-0.24, 0.07, 0.9)), ((0.25, -0.02, 1.15), (0.24, 0.07, 0.9))])
SIT = dict(hip=(0, 0, 0.56), chest=(0, 0.02, 0.92), head=(0, 0.07, 1.24), look=-6,
           legs=[((-0.1, 0.42, 0.55), (-0.11, 0.40, 0.09)), ((0.1, 0.42, 0.55), (0.11, 0.46, 0.09))],
           arms=[((-0.24, 0.08, 0.75), (-0.13, 0.36, 0.78)), ((0.24, 0.08, 0.75), (0.13, 0.36, 0.78))])
POSE = {
    "stand": STAND,
    "walk": {**STAND, "legs": [((-0.09, 0.2, 0.53), (-0.09, 0.27, 0.12)), ((0.09, -0.05, 0.5), (0.09, -0.33, 0.16))],
             "arms": [((-0.24, -0.1, 1.17), (-0.23, -0.06, 0.92)), ((0.24, 0.07, 1.16), (0.21, 0.24, 1.0))]},
    "talk": {**STAND, "arms": [((-0.25, 0.02, 1.16), (-0.17, 0.27, 1.12)), ((0.25, 0.0, 1.15), (0.23, 0.12, 0.92))]},
    "mug": {**STAND, "arms": [((-0.24, 0.02, 1.15), (-0.08, 0.2, 1.05)), ((0.24, 0.05, 1.15), (0.1, 0.25, 1.2))]},
    "tablet": {**STAND, "look": -18, "arms": [((-0.24, 0.02, 1.15), (-0.1, 0.27, 1.08)), ((0.24, 0.02, 1.15), (0.1, 0.27, 1.08))]},
    "type": SIT,
    "stand_type": {**STAND, "look": -12, "arms": [((-0.25, 0.08, 1.11), (-0.13, 0.36, 1.12)), ((0.25, 0.08, 1.11), (0.13, 0.36, 1.12))]},
    "lean": {**SIT, "chest": (0, -0.05, 0.92), "head": (0, -0.05, 1.25), "look": 0,
             "arms": [((-0.24, 0.0, 0.74), (-0.14, 0.28, 0.77)), ((0.25, 0.05, 0.76), (0.09, 0.12, 1.08))]},
    "listen": {**SIT, "look": 0, "arms": [((-0.24, 0.06, 0.74), (-0.08, 0.30, 0.77)), ((0.24, 0.06, 0.74), (0.07, 0.32, 0.77))]},
    "stuck": {**SIT, "chest": (0, 0.07, 0.9), "head": (0, 0.17, 1.17), "look": -24,
              "arms": [((-0.24, 0.3, 0.79), (-0.1, 0.2, 1.17)), ((0.24, 0.3, 0.79), (0.1, 0.2, 1.17))]},
    "sofa": {**SIT, "hip": (0, 0, 0.5), "chest": (0, -0.12, 0.85), "head": (0, -0.12, 1.18), "look": -14,
             "legs": [((-0.1, 0.44, 0.55), (-0.12, 0.5, 0.09)), ((0.1, 0.44, 0.58), (0.0, 0.8, 0.42))],
             "arms": [((-0.24, 0.0, 0.7), (-0.1, 0.27, 0.72)), ((0.24, 0.0, 0.7), (0.1, 0.27, 0.72))]},
    "teach": {**STAND, "arms": [((-0.25, -0.02, 1.15), (-0.22, 0.12, 0.93)), ((0.3, 0.1, 1.33), (0.33, 0.3, 1.5))]},
}


def person(pose="type", skin=0, hair=0, cut="short", top=0, leg=0, build=1.0, tall=1.0, accent=None, thing=None, wear=None):
    j = POSE[pose]
    hip, chest, head = (Vector(j[k]) for k in ("hip", "chest", "head"))
    seated = hip.z < 0.7
    lean = (chest - hip).normalized()
    neck = chest + lean * 0.17
    w = build
    # Shirt: hem, belly, ribs, shoulders, sleeves
    shoulders = [chest + Vector((s * 0.172 * w, 0, 0.11)) for s in (-1, 1)]
    tilt = -math.degrees(math.atan2(lean.y, lean.z))
    shirt = [(tuple(hip + lean * 0.01), (0.162 * w, 0.122 * w, 0.1), (tilt, 0, 0)),
             (tuple(hip + lean * 0.14), (0.15 * w, 0.112 * w, 0.14), (tilt, 0, 0)),
             (tuple(chest + lean * 0.0), (0.155 * w, 0.108 * w, 0.16), (tilt, 0, 0)),
             (tuple(shoulders[0]), tuple(shoulders[1]), 0.066, 0.066),
             (tuple(neck - lean * 0.05), tuple(neck - lean * 0.01), 0.075, 0.056)]
    def trunk(wide=1.0, out=0.0, first=0.0, last=1.48):  # one smooth line from hem to collar
        line = ((0.0, 0.146, 0.112), (0.25, 0.138, 0.108), (0.5, 0.137, 0.105), (0.75, 0.147, 0.108), (1.0, 0.152, 0.108), (1.2, 0.138, 0.098), (1.36, 0.1, 0.082), (1.48, 0.062, 0.064))
        rows = []
        for (t0, x0, y0), (t1, x1, y1) in zip(line, line[1:]):
            for k in range(6):
                f = k / 6
                t = t0 + (t1 - t0) * f
                if first <= t <= last:
                    rows.append((tuple(hip + (chest - hip) * t + Vector((0, out, 0))), ((x0 + (x1 - x0) * f) * w * wide, (y0 + (y1 - y0) * f) * w, 0.05), (tilt, 0, 0)))
        return rows
    if wear:
        shoulders = [chest + lean * 0.095 + Vector((s * 0.155 * w, 0, 0)) for s in (-1, 1)]
        shirt = trunk() + [(tuple(shoulders[0]), tuple(shoulders[1]), 0.058, 0.058)]
    bare = []
    for s, (elbow, hand) in zip(shoulders, j["arms"]):
        e, h = Vector(elbow), Vector(hand)
        wrist = e.lerp(h, 0.86)
        shirt += [(tuple(s), tuple(e), 0.058, 0.047), (tuple(e), tuple(wrist), 0.046, 0.036)]
        way = (h - e).normalized()
        thumb = Vector((-0.03 if h.x > 0 else 0.03, 0.01, 0.018))
        bare += [(tuple(wrist), tuple(h), 0.026, 0.03), (tuple(h), tuple(h + way * 0.062), 0.027, 0.017),
                 (tuple(h), tuple(h + way * 0.03 + thumb), 0.014, 0.011)]
    trousers = [(tuple(hip + Vector((0, 0, -0.02))), (0.148 * w, 0.112 * w, 0.1), (0, 0, 0))]
    for side, (knee, ankle) in zip((-1, 1), j["legs"]):
        root, k, a = hip + Vector((side * 0.082 * w, 0, -0.04)), Vector(knee), Vector(ankle)
        trousers += [(tuple(root), tuple(k), 0.084 * w, 0.06), (tuple(k), tuple(a + Vector((0, 0, 0.02))), 0.059, 0.05)]
        lift = 16 if a.z > 0.1 and not seated else 0
        shoe = fused(("shoe",), [((0, -0.05, 0.045), (0, 0.13, 0.036), 0.042, 0.036), ((0, 0.02, 0.05), (0.042, 0.1, 0.035), (0, 0, 0))], 0.01, 4)
        with at(a.x, a.y, a.z - 0.09):
            put(shoe, plain(("#E9E6DF", "#26262A", "#6B4A34")[(leg if isinstance(top, str) else top + leg) % 3], 0.5), rot=(-lift, 0, 0))
            box((0.075, 0.25, 0.014), (0, 0.04, 0), plain("#E9E6DF", 0.7), rot=(-lift, 0, 0), bevel=0.006)
    with at(scale=tall):
        put(fused(("shirt", pose, w, bool(wear)), shirt, 0.012, 7), cloth(top if isinstance(top, str) else TOP[top % len(TOP)]))
        put(fused(("legs", pose, w), trousers, 0.012, 6), cloth(LEG[leg % len(LEG)]))
        flesh = plain(SKIN[skin % len(SKIN)], 0.55)
        if wear == "jacket":  # open over a pale T-shirt
            put(fused(("tee", pose, w), trunk(0.72, 0.012, 0.08, 1.3), 0.012, 5), cloth("#E9E4D8"))
        elif wear == "shirt":  # a collar and buttons
            for s in (-1, 1):
                box((0.075, 0.012, 0.045), tuple(neck + Vector((s * 0.036, 0.052, -0.045))), cloth("#EFEBE1"), rot=(-28, s * 24, s * -18), bevel=0.004)
        elif wear == "knit":  # a rolled neck
            tube([tuple(neck + lean * -0.018 + Vector((0.06 * math.cos(a), 0.058 * math.sin(a) + 0.004, 0.006 * -math.sin(a)))) for a in [i * 0.4488 for i in range(14)]], 0.013, cloth(top if isinstance(top, str) else TOP[top % len(TOP)]), closed=True)
        put(fused(("hands", pose), bare, 0.006, 3), flesh)
        put(fused(("neck", pose), [(tuple(neck - lean * 0.06), tuple(head + Vector((0, -0.02, -0.07))), 0.05, 0.047)], 0.012, 3), flesh)
        with at(head.x, head.y, head.z):
            base._stack.append(base._stack[-1] @ Euler((math.radians(j["look"]), 0, 0)).to_matrix().to_4x4())
            _head(flesh, plain(HAIR[hair % len(HAIR)], 0.62), cut)
            base._stack.pop()
        if accent:  # a lanyard: the one place a department's colour is worn
            c, r = chest, 0.112 * w
            tube([tuple(neck + Vector((-0.05, 0.035, 0.0))), (c.x - 0.045, c.y + r * 0.98, c.z + 0.04), (c.x, c.y + r + 0.012, c.z - 0.09),
                  (c.x + 0.045, c.y + r * 0.98, c.z + 0.04), tuple(neck + Vector((0.05, 0.035, 0.0)))], 0.006, plain(accent, 0.6))
        l, r = (Vector(a[1]) for a in j["arms"])
        if thing == "mug":
            cyl(0.04, 0.09, (r.x - 0.02, r.y + 0.04, r.z), plain(accent or "#F0EEE9", 0.35), bevel=0.004)
        elif thing == "laptop":
            with at(0, l.y - 0.02, l.z - 0.075):
                box((0.32, 0.22, 0.014), (0, 0.02, 0), plain("#B9BABC", 0.35, 0.7))
                box((0.32, 0.2, 0.008), (0, 0.17, 0.0), plain("#B9BABC", 0.35, 0.7), rot=(72, 0, 0))
        elif thing == "tablet":
            box((0.2, 0.27, 0.01), (0, l.y + 0.03, l.z), plain("#26282A", 0.3), rot=(28, 0, 0))
        elif thing == "headphones":
            with at(head.x, head.y, head.z):
                tube([(0.092 * math.cos(a), -0.005, 0.03 + 0.098 * math.sin(a)) for a in [i * math.pi / 14 for i in range(15)]], 0.008, plain("#232527", 0.4))
                for side in (-1, 1):
                    ball(0.04, (side * 0.088, -0.002, 0.005), plain("#232527", 0.5), (0.45, 0.85, 1))


def _head(flesh, hair, cut):
    skull = [((0, -0.012, 0.03), (0.074, 0.092, 0.088), (0, 0, 0)), ((0, 0.022, -0.045), (0.054, 0.064, 0.062), (-12, 0, 0)),
             ((0, 0.045, 0.0), (0.056, 0.042, 0.055), (0, 0, 0)), ((0, 0.083, 0.008), (0, 0.098, -0.02), 0.009, 0.0125),
             ((-0.075, -0.012, -0.012), (0.012, 0.02, 0.028), (0, 0, 0)), ((0.075, -0.012, -0.012), (0.012, 0.02, 0.028), (0, 0, 0))]
    put(fused(("head",), skull, 0.0065, 4), flesh)
    ink = plain("#2A2422", 0.4)
    for s in (-1, 1):
        ball(0.0085, (s * 0.03, 0.082, 0.012), ink, (0.95, 0.6, 1.15))
        tube([(s * 0.018, 0.089, 0.036), (s * 0.032, 0.087, 0.040), (s * 0.045, 0.078, 0.036)], 0.0032, hair)
    tube([(-0.018, 0.082, -0.052), (0, 0.087, -0.055), (0.018, 0.082, -0.052)], 0.0028, plain("#9A5A4C", 0.6))
    cap = [((0, -0.022, 0.05), (0.082, 0.094, 0.083), (0, 0, 0)), ((0, 0.045, 0.098), (0.062, 0.04, 0.024), (-28, 0, 0))]
    extra = {
        "short": [((0, -0.055, 0.0), (0.074, 0.058, 0.07), (0, 0, 0))],
        "quiff": [((0, -0.055, 0.0), (0.074, 0.058, 0.07), (0, 0, 0)), ((0.01, 0.05, 0.118), (0.055, 0.04, 0.026), (15, 0, 0))],
        "bob": [((0, -0.045, -0.02), (0.088, 0.066, 0.1), (0, 0, 0)), ((-0.075, 0.012, -0.02), (0.017, 0.04, 0.07), (0, 0, 0)), ((0.075, 0.012, -0.02), (0.017, 0.04, 0.07), (0, 0, 0))],
        "long": [((0, -0.055, -0.03), (0.084, 0.06, 0.12), (0, 0, 0)), ((0, -0.08, -0.16), (0.07, 0.034, 0.12), (8, 0, 0)), ((-0.075, 0.008, -0.02), (0.016, 0.035, 0.08), (0, 0, 0)), ((0.075, 0.008, -0.02), (0.016, 0.035, 0.08), (0, 0, 0))],
        "bun": [((0, -0.055, 0.0), (0.074, 0.058, 0.07), (0, 0, 0)), ((0, -0.1, 0.1), (0.038, 0.038, 0.036), (0, 0, 0))],
        "curly": [((0.075 * math.sin(i * 2.4) * (1 - i / 34), -0.025 + 0.085 * math.cos(i * 2.4) * (1 - i / 34), 0.045 + i * 0.0042), (0.032, 0.032, 0.03), (0, 0, 0)) for i in range(22)],
    }[cut]
    put(fused(("hair", cut), cap + extra, 0.0075, 3), hair)


def dog(nap=False):
    coat, dark = cloth("#6E675F", 300.0, 0.25), plain("#1F1C1A", 0.35)
    if nap:
        ring = [(0.21 * math.cos(a), 0.17 * math.sin(a), 0.12) for a in [i * 0.42 for i in range(12)]]
        parts = [(a, b, 0.115 - i * 0.004, 0.112 - i * 0.004) for i, (a, b) in enumerate(zip(ring, ring[1:]))]
        parts += [((0.2, -0.1, 0.09), (0.05, -0.24, 0.07), 0.062, 0.05), ((0.0, -0.2, 0.085), (-0.13, -0.17, 0.06), 0.066, 0.036),
                  ((-0.2, 0.1, 0.05), (-0.28, -0.08, 0.035), 0.028, 0.016)]
        put(fused(("dog nap",), parts, 0.013, 14, 0.15), coat)
        ball(0.017, (-0.155, -0.172, 0.066), dark)
        put(fused(("ear",), [((0, 0, 0), (0.02, 0.045, 0.06), (0, 0, 0))], 0.008, 2), cloth("#544E48"), (0.03, -0.25, 0.12), (30, 40, 0))
        return
    parts = [((0, -0.28, 0.5), (0, 0.22, 0.5), 0.105, 0.128), ((0, 0.2, 0.54), (0, 0.38, 0.72), 0.095, 0.062),
             ((0, 0.40, 0.76), (0.068, 0.082, 0.07), (0, 0, 0)), ((0, 0.44, 0.75), (0, 0.57, 0.72), 0.05, 0.034),
             ((0, -0.36, 0.54), (0, -0.62, 0.66), 0.026, 0.011)]
    for x, y, fore, foot in ((-0.075, 0.2, 0.05, 0.16), (0.075, 0.2, 0.0, -0.08), (-0.075, -0.28, -0.05, 0.02), (0.075, -0.28, -0.1, -0.2)):
        parts += [((x, y, 0.46), (x, y + fore, 0.27), 0.068 if y < 0 else 0.055, 0.032),
                  ((x, y + fore, 0.27), (x, y + foot, 0.05), 0.03, 0.021), ((x, y + foot + 0.025, 0.026), (0.028, 0.042, 0.024), (0, 0, 0))]
    put(fused(("dog",), parts, 0.012, 12, 0.15), coat)
    ball(0.019, (0, 0.602, 0.733), dark)
    for s in (-1, 1):
        ball(0.0105, (s * 0.042, 0.462, 0.785), dark)
        put(fused(("ear",), [((0, 0, 0), (0.02, 0.045, 0.06), (0, 0, 0))], 0.008, 2), cloth("#544E48"), (s * 0.07, 0.385, 0.765), (0, s * -14, 0))
    tube([(0.088 * math.cos(a), 0.29 + 0.03 * math.sin(a), 0.62 + 0.075 * math.sin(a)) for a in [i * 0.4488 for i in range(14)]], 0.011, plain("#A56B52", 0.5), closed=True)
