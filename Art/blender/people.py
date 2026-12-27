"""HQ's people: one set of joints, posed. Faces +y; the feet are on z = 0."""
import math

import kit
from kit import C, SHIRT, at, ball, box, cyl, limb, mat, tube

VIEW = 30  # degrees the office camera stands to the right of straight on
SKIN = ["skin1", "skin2", "skin3", "skin4"]
HAIR = ["#2A1D19", "#5A3420", "#B9793B", "#1C1C24", "#8A3B22", "#D9C09A"]


def person(dept, pose="idle", skin=0, hair=0, cut="short", wear="hoodie", prop=None, state=None):
    s = kit.style()
    top, bare, crown = mat(SHIRT[dept]), mat(SKIN[skin % 4], rough=0.55), mat(HAIR[hair % 6], rough=0.7)
    legs, shoe, dark = mat("trouser"), mat("cream"), mat("ink", rough=0.35)
    t, w, hd = s.tall, s.wide, 0.3 * s.head
    sitting = pose in ("type", "read", "sleep", "stuck", "talk")
    hip = 0.5 if sitting else 0.42 * t
    chest = hip + 0.44 * t
    lean = {"type": 0.06, "sleep": 0.26, "stuck": 0.1, "read": 0.03}.get(pose, 0)
    neck = (0, lean, chest + 0.06)
    # Legs
    for side in (-1, 1):
        x = 0.11 * w * side
        if sitting:
            limb((x, 0, hip), (x * 1.15, 0.36, hip + 0.01), 0.085 * w, legs)
            limb((x * 1.15, 0.36, hip), (x * 1.15, 0.36, 0.1), 0.075 * w, legs)
            foot = (x * 1.15, 0.42, 0)
        else:
            stride = {"walk": 0.24 * side, "celebrate": 0.03 * side}.get(pose, 0)
            limb((x, 0, hip), (x, stride, 0.1), 0.085 * w, legs, 0.07 * w)
            foot = (x, stride + 0.05, 0)
        box((0.14 * w, 0.27, 0.1), foot, shoe, bevel=0.05)
    # Body
    if s.faceted:
        cyl(0.24 * w, 0.52 * t, (0, lean / 2, hip - 0.05), top, rot=(-math.degrees(lean), 0, 0), top=0.17 * w)
    else:
        limb((0, 0, hip + 0.1), (0, lean, chest - 0.08), 0.236 * w, top, 0.19 * w)
    ball((0.2 if s.faceted else 0.232) * w, (0, 0, hip + 0.01), legs, (1, 0.98, 0.8))
    if wear == "apron":
        out = 0.034
        limb((0, out, hip + 0.03), (0, lean + out, chest - 0.13), 0.242 * w, mat("deck"), 0.2 * w)
        box((0.19 * w, 0.04, 0.1), (0, 0.242 * w + out - 0.008, hip + 0.06), mat("wood_dark"), bevel=0.02)
    elif wear == "hoodie":
        ball(0.17 * w, (0, lean - 0.11, chest), top, (1.05, 0.72, 0.72))
    # Arms: shoulder, elbow, hand
    sh = 0.215 * w
    arms = {
        "idle": [((0.27, 0.0, -0.22), (0.25, 0.08, -0.42))] * 2,
        "walk": [((0.27, 0.08, -0.2), (0.25, 0.22, -0.34)), ((0.27, -0.08, -0.2), (0.25, -0.16, -0.38))],
        "type": [((0.28, 0.12, -0.2), (0.14, 0.42, -0.16))] * 2,
        "read": [((0.27, 0.12, -0.2), (0.12, 0.36, -0.02))] * 2,
        "think": [((0.27, 0.06, -0.22), (0.02, 0.2, -0.16)), ((0.24, 0.16, -0.14), (0.04, 0.26 * s.head + 0.06, 0.06))],
        "talk": [((0.28, 0.1, -0.2), (0.3, 0.36, -0.06)), ((0.27, 0.1, -0.2), (0.16, 0.36, -0.18))],
        "celebrate": [((0.36, 0.02, 0.16), (0.36, 0.02, 0.44))] * 2,
        "stuck": [((0.36, 0.14, 0.06), (0.2 * s.head + 0.1, 0.06, 0.3))] * 2,
        "sleep": [((0.3, 0.2, -0.16), (0.02, 0.36, -0.14))] * 2,
        "hold": [((0.27, 0.08, -0.22), (0.1, 0.3, -0.14))] * 2,
    }.get(pose)
    hands = []
    for side, (elbow, hand) in zip((-1, 1), arms):
        a = (sh * side, lean, chest - 0.05)
        b = (elbow[0] * w * side, elbow[1] + lean, chest + elbow[2] * t)
        c = (hand[0] * w * side, hand[1] + lean, chest + hand[2] * t)
        limb(a, b, 0.078 * w, top)
        limb(b, c, 0.072 * w, top)
        ball(0.085 * w, c, bare)
        hands.append(c)
    # Head
    tilt = {"type": -8, "read": -16, "sleep": -62, "stuck": -14, "think": 12, "celebrate": 14}.get(pose, 0)
    limb((0, lean, chest - 0.02), neck, 0.075 * w, bare)
    with at(neck[0], neck[1], neck[2]):
        head(bare, crown, dark, hd, tilt, cut, prop, pose)
    held(prop, hands, chest, lean)
    if state:
        status(state, chest + 0.06 + 2 * hd + 0.35)


def head(bare, crown, dark, r, tilt, cut, prop, pose):
    from mathutils import Matrix

    kit._stack.append(kit._stack[-1] @ Matrix.Rotation(math.radians(tilt), 4, "X"))
    c = r * 0.92
    ball(r, (0, 0, c), bare, (0.98, 0.94, 0.96))
    for side in (-1, 1):
        ball(r * 0.17, (side * r * 0.95, 0, c - r * 0.08), bare)
        if pose == "sleep":
            tube([(side * r * 0.24, r * 0.92, c), (side * r * 0.36, r * 0.9, c - r * 0.05), (side * r * 0.5, r * 0.84, c)], r * 0.035, dark)
        else:
            ball(r * 0.1, (side * r * 0.36, r * 0.86, c + r * 0.02), dark, (0.85, 0.5, 1.25))
        ball(r * 0.13, (side * r * 0.58, r * 0.72, c - r * 0.24), mat("#E79A7C"), (1, 0.4, 0.7))
    smile = 0.1 if pose in ("celebrate", "talk") else 0.05
    if pose != "sleep":
        tube([(-r * 0.15, r * 0.9, c - r * 0.3), (0, r * 0.93, c - r * (0.3 + smile)), (r * 0.15, r * 0.9, c - r * 0.3)], r * 0.032, dark)
    # Hair: one cap, then what makes the cut
    ball(r * 1.05, (0, -r * 0.13, c + r * 0.17), crown, (1.0, 0.95, 0.92))
    if cut != "curly":
        for dx, wide in ((0.32, 1.25), (-0.38, 0.95)):
            ball(r * 0.4, (r * dx, r * 0.6, c + r * 0.62), crown, (wide, 0.62, 0.62), (0, 14 if dx > 0 else -18, 0))
    if cut == "bun":
        ball(r * 0.4, (0, -r * 0.5, c + r * 1.05), crown)
    elif cut == "bob":
        ball(r * 0.95, (0, -r * 0.3, c - r * 0.25), crown, (1.1, 0.8, 0.85))
    elif cut == "curly":
        for i in range(9):
            a = i * 0.7
            ball(r * 0.36, (r * 0.75 * math.sin(a), -r * 0.2 + r * 0.55 * math.cos(a), c + r * 0.72), crown)
    elif cut == "quiff":
        ball(r * 0.5, (0, r * 0.45, c + r * 0.82), crown, (1.3, 0.8, 0.6))
    elif cut == "long":
        ball(r * 0.95, (0, -r * 0.42, c - r * 0.6), crown, (1.0, 0.6, 1.25))
    if prop == "headset":
        kit.ring(r * 1.09, r * 0.07, (0, -r * 0.05, c + r * 0.12), mat("ink"), 0, 180, rot=(90, 0, 0))
        for side in (-1, 1):
            ball(r * 0.26, (side * r * 1.04, 0, c), mat("orange"), (0.5, 1, 1))
        tube([(r * 1.0, 0.02, c - r * 0.1), (r * 0.8, r * 0.8, c - r * 0.42), (r * 0.3, r * 1.02, c - r * 0.42)], r * 0.05, dark)
    elif prop == "glasses":
        for side in (-1, 1):
            kit.ring(r * 0.25, r * 0.04, (side * r * 0.36, r * 0.96, c + r * 0.02), dark, rot=(90, 0, 0))
        tube([(-r * 0.12, r * 0.98, c), (r * 0.12, r * 0.98, c)], r * 0.035, dark)
    elif prop == "beret":
        ball(r * 0.95, (r * 0.15, -r * 0.1, c + r * 0.82), mat("orange"), (1.1, 1.05, 0.36))
    elif prop == "cap":
        ball(r * 1.13, (0, -r * 0.12, c + r * 0.5), mat("orange"), (1, 1, 0.68))
        box((r * 1.2, r * 0.8, r * 0.1), (0, r * 1.15, c + r * 0.6), mat("orange"))
    kit._stack.pop()


def held(prop, hands, chest, lean):
    x, y, z = hands[1]
    if prop == "clipboard":
        with at(0, y + 0.06, z - 0.1):
            box((0.3, 0.03, 0.38), (0, 0, 0), mat("wood"), rot=(-25, 0, 0))
            box((0.24, 0.02, 0.3), (0, 0.02, 0.02), mat("white"), rot=(-25, 0, 0))
    elif prop == "tablet":
        with at(0, y + 0.05, z - 0.06):
            box((0.36, 0.03, 0.27), (0, 0, 0), mat("ink"), rot=(-30, 0, 0))
            box((0.31, 0.012, 0.22), (0, -0.018, 0.03), mat("#6BD66E", glow=1.2), rot=(-30, 0, 0))
    elif prop == "stylus":
        tube([(x, y, z - 0.03), (x + 0.03, y + 0.16, z + 0.12)], 0.018, mat("orange"))
    elif prop == "mug":
        cyl(0.055, 0.12, (x, y + 0.05, z), mat("orange"))
    elif prop == "tie":
        limb((0, 0.2 * kit.style().wide + lean, chest - 0.1), (0, 0.232 * kit.style().wide + lean * 0.6, chest - 0.32), 0.026, mat("container"), 0.042)
    elif prop == "box":
        box((0.42, 0.3, 0.28), (0, y + 0.12, z - 0.08), mat("rug"))
        box((0.42, 0.06, 0.005), (0, y + 0.12, z + 0.2), mat("cream"))


def status(state, z):
    """The four status signs, as billboards over the head; turned toward the camera."""
    with at(0, 0, z):
        with at(turn=kit.facing(kit.TOWARD[0]), scale=1.35):
            if state != "waiting":
                # A dark plate, so no sign gets lost against brick or wood
                cyl(0.33, 0.05, (0, 0.2, 0.12), mat("#141A28", rough=0.5), rot=(90, 0, 0), sides=32)
            if state == "waiting":
                cyl(0.2, 0.07, (0, 0.035, 0.1), mat("amber", glow=1.6), rot=(90, 0, 0), sides=32)
                limb((0, -0.045, 0.22), (0, -0.045, 0.12), 0.03, mat("ink"), 0.022)
                ball(0.03, (0, -0.045, 0.03), mat("ink"))
            elif state == "stuck":
                for dx, dz, r in ((-0.15, 0, 0.13), (0.02, 0.07, 0.17), (0.18, 0, 0.12)):
                    ball(r, (dx, 0, 0.12 + dz), mat("red", glow=0.7))
            elif state == "asleep":
                for i, h in enumerate((0.09, 0.13, 0.17)):
                    d = i * 0.15 - 0.17
                    k = h / 2
                    tube([(d - k, -0.02, d + k), (d + k, -0.02, d + k), (d - k, -0.02, d - k), (d + k, -0.02, d - k)], 0.02,
                         mat("#8FB6E8", glow=1.5), loc=(0, 0, 0.16))
            elif state == "wave":
                hand = mat("ok", glow=0.8)
                with at(0, 0, 0.02):
                    ball(0.12, (0, 0, 0.1), hand, (1, 0.45, 1))
                    for i in range(4):
                        a = math.radians(118 - i * 20)
                        limb((0.09 * math.cos(a), 0, 0.12 + 0.05 * math.sin(a)), (0.25 * math.cos(a), 0, 0.12 + 0.23 * math.sin(a)), 0.034, hand)
                    limb((0.07, 0, 0.07), (0.2, 0, 0.15), 0.034, hand)
