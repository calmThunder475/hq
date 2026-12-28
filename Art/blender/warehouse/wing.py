"""Owner change 15: the hall of round 5 with its east wing, at an office level from 1 to 5. Positions come from `wingplan`."""
import math

import base
import both
import cars
import floorplan as F
import hall
import hive
import paint
import people
import team
import things as T
import together
import wingplan as W
from base import at, ball, bar, box, cyl, hidden, lamp, slab, tube
from hall import NIGHT
from hive import DECK, black, green, oak
from letters import write
from paint import cloth, glass, glow, old, once, plain, planks
from together import CUT, strip, swapped

LEVEL = [1]
MID, DEEP = (W.WEST + W.EAST) / 2, W.EAST - W.WEST
OVERVIEW = ((17.4, -47.5, 63.5), (5.6, 27.0, 1.0))
SHOTS = {  # where the camera stands, what it looks at, the lens, the shape
    "walk": ((2.3, 3.4, 1.7), (7.2, 27.0, 2.7), 19, 0.62),
    "garage": ((33.5, 0.75, 2.3), (23.4, 7.6, 0.85), 25, 0.62),
    "noses": ((20.6, 0.5, 2.5), (25.6, 8.0, 0.35), 18, 0.62),
    "play": ((20.7, 14.3, 1.72), (28.9, 28.5, 1.55), 18, 0.62),
    "arcade": ((21.4, 25.0, 1.72), (31.6, 14.6, 1.2), 20, 0.62),
    "gym": ((20.7, 34.7, 1.75), (29.0, 51.0, 2.3), 18, 0.62),
}

people.POSE.update({
    "shoot": {**people.STAND, "look": 16, "arms": [((-0.24, 0.16, 1.5), (-0.08, 0.26, 1.78)), ((0.24, 0.12, 1.5), (0.1, 0.24, 1.84))]},
    "run": {**people.STAND, "legs": [((-0.09, 0.3, 0.62), (-0.09, 0.12, 0.24)), ((0.09, 0.0, 0.5), (0.09, -0.4, 0.34))],
            "arms": [((-0.25, -0.2, 1.17), (-0.2, 0.02, 1.08)), ((0.25, 0.14, 1.16), (0.18, 0.3, 1.32))]},
    "cue": {**people.STAND, "chest": (0, 0.16, 1.24), "head": (0, 0.3, 1.5), "look": -20,
            "arms": [((-0.26, 0.32, 1.06), (-0.1, 0.62, 0.93)), ((0.28, 0.0, 1.2), (0.2, -0.16, 1.0))]},
    "climb": {**people.STAND, "look": 30, "legs": [((-0.2, 0.24, 0.78), (-0.24, 0.16, 0.36)), ((0.14, 0.2, 0.5), (0.2, 0.12, 0.1))],
              "arms": [((-0.3, 0.16, 1.5), (-0.24, 0.28, 1.86)), ((0.32, 0.14, 1.3), (0.4, 0.28, 1.6))]},
})


def has(what):
    return W.THINGS[what][-1] <= LEVEL[0]


BREAK = ("ux_researcher", "sales_representative", "brand_designer")  # the only people without a task; a robot rests on its dock
OUT = []


def someone(role, pose, thing=None, state="work", docked=False):
    """The hall's own count of everyone, but whoever is on a break in the wing is drawn there."""
    if role in OUT:
        assert role not in together.HERE and F.where(role, "human", False)[1] == "idle", role
        together.HERE[role] = "wing"
        return
    PLAIN_SOMEONE(role, pose, thing, state, docked)


PLAIN_SOMEONE = together.someone


def resting(role, pose, thing=None):
    if role in OUT:
        with at(0, 0, 0, 0, 1.15 if CUT[0] else 1):
            team.human(role, pose, thing)


def more(k, pose, thing=None):
    """A colleague hired since: a campus has up to 60 people, and nobody is drawn in two places."""
    skin, hair, cut, dept = ((3, 0, "short", "Engineering"), (1, 4, "bun", "Data"), (4, 0, "bob", "Marketing & sales"), (0, 2, "short", "Product"),
                             (2, 1, "long", "Engineering"), (3, 5, "quiff", "Data"), (1, 3, "short", "Business"))[k]
    with at(0, 0, 0, 0, 1.15 if CUT[0] else 1):
        people.person(pose, skin, hair, cut, team.CLOTH[dept], k % 5, 1.0, 1.0, thing=thing, wear=("shirt", "knit", "jacket")[k % 3])


# ---- The building: the same roof, floor and brick wall, 14 m wider

def shell(cut):
    """The hall's own shell over hall and wing together; only the inner side is glass."""
    grown = dict(EAST=W.EAST, WIDE=W.EAST - F.WEST, MID=(F.WEST + W.EAST) / 2, LOW=(*hive.LOW, 40.6), HIGH=(*hive.HIGH, 40.6), NEAR=(*hive.NEAR, 32.4))
    with swapped(hive, **grown):
        PLAIN_SHELL(cut)
    x, tall, s = W.WEST, 10.6, black()
    gaps = sorted(y for _, y in W.DOORS)
    edges = [0.0, *W.GARAGE[1:], *W.PLAY[1:], F.LONG]
    for a, b in zip(edges, edges[1:]):
        door = next(y for y in gaps if a < y < b)
        hive.panes((x, a + 0.05), (x, b - 0.05), 0, tall, (door - a - 0.6, door - a + 0.6), (0.03, 2.15, 5.0, 7.8))
        with at(x - 0.05, door + 1.1, 1.0, 90):
            box((0.95, 0.02, 2.1), (0, 0, -0.98), paint.glass(mirror=0.9), bevel=0)
    box((0.22, F.LONG, 0.4), (x, F.LONG / 2, tall), green(), bevel=0)
    for y, wide in ((W.GARAGE[1], DEEP), (W.PLAY[1], DEEP)):  # between the garage, the play zone and the gym
        if y == W.GARAGE[1]:
            box((wide, 0.16, 2.6), (MID, y, 0), plain("#E9E5DC", 0.7), bevel=0)
        else:
            for a, b in ((W.WEST, 29.6), (37.7, W.EAST)) if LEVEL[0] >= 4 else ((W.WEST, 35.9), (37.7, W.EAST)):
                hive.panes((a, y), (b, y), 0, 2.9)
    roller(cut)


PLAIN_SHELL = hive.shell


def roller(cut):
    """The car-sized door and the drive outside. Shut, except in the cut-away overview."""
    a, b, high = W.ROLLER
    s, mid, wide = green(), (a + b) / 2, b - a
    box((wide + 1.0, 9.0, 0.02), (mid, -4.6, -0.03), plain("#4A4C4C", 0.85), bevel=0)
    for x in (a - 0.15, b + 0.15):
        box((0.3, 0.42, high + 0.5), (x, -0.1, 0), s, bevel=0.01)
        for k in range(5):
            box((0.31, 0.43, 0.14), (x, -0.1, 0.1 + k * 0.42), plain("#C9952A" if k % 2 == 0 else "#2A2B2D", 0.6), bevel=0)
    cyl(0.32, wide + 0.4, (mid, 0.1, high + 0.35 - (wide + 0.4) / 2), plain("#8F928F", 0.4, 0.6), rot=(0, 90, 0), sides=40)
    for k in range(5):
        box((wide, 0.04, 0.1), (mid, 0.05, high - 0.42 + k * 0.105), plain("#A5A8A5", 0.45, 0.5), bevel=0.01)
    if not cut:
        for k in range(25):
            box((wide, 0.05, 0.155), (mid, 0.06 + 0.012 * (k % 2), k * 0.16), plain("#A5A8A5", 0.45, 0.5), bevel=0.012)


# ---- The garage: painted bays, four cars, nothing else

def garage():
    y0, y1 = W.GARAGE
    box((DEEP - 0.3, y1 - 0.3, 0.004), (MID, (y0 + y1) / 2, 0), plain("#8B8983", 0.35), bevel=0)
    white = plain("#EDE9DD", 0.6)
    x, _ = W.BAYS[0]
    for k in range(5):
        box((5.4, 0.1, 0.003), (x, 0.15 + 3.1 * k, 0.004), white, bevel=0)
    for (x, y), name in zip(W.BAYS, W.CARS):
        if DRAWN[0]:
            with at(x, y, 0.004, -90):
                cars.CARS[name]()
        box((0.14, 1.7, 0.1), (x - 2.62, y, 0.004), plain("#2A2B2D", 0.8), bevel=0.02)
    with at(41.7, 11.6, 0, -90):  # a bench and a tyre rack against the outer wall
        box((2.4, 0.6, 0.06), (0, 0, 0.86), T.timber(), bevel=0.01), box((2.2, 0.5, 0.8), (0, 0.02, 0.05), plain("#41574C", 0.5), bevel=0.01)
    for k in range(4):
        cyl(0.34, 0.24, (41.7, 8.6, 0.004 + 0.25 * k), plain(cars.RUBBER, 0.85), sides=36, bevel=0.03)


# ---- The play zone

def dashes(what):
    """What a later level brings has its place kept, in floor tape."""
    a, b, c, d = W.box_of(what)
    z, white = 0.012 + (DECK if W.THINGS[what][0] == "deck" else 0), plain("#EDE9DD", 0.6)
    for (px, py), (qx, qy) in (((a, b), (c, b)), ((c, b), (c, d)), ((c, d), (a, d)), ((a, d), (a, b))):
        way = math.dist((px, py), (qx, qy))
        n = max(1, round(way / 0.6))
        for k in range(n):
            t = (k + 0.5) / n
            with at(px + (qx - px) * t, py + (qy - py) * t, z, 0 if abs(py - qy) < 0.01 else 90):
                box((way / n * 0.55, 0.05, 0.002), (0, 0, 0), white, bevel=0)


@once
def game(seed):
    """A made-up game: blocks, a runner or a maze, in HQ's own colours."""
    import bpy
    import numpy as np
    import random
    pick, h, w = random.Random(seed), 120, 96
    img = np.ones((h, w, 4), dtype=np.float32)
    rgb = lambda c: [int(c[i: i + 2], 16) / 255 for i in (1, 3, 5)]
    img[..., :3] = rgb("#1A2230")
    tones = ("#C8962E", "#3C8983", "#B2587A", "#5F8A5B", "#E6E1D6")
    for _ in range(26):
        x, y, s = pick.randrange(0, 88, 8), pick.randrange(16, 112, 8), pick.choice((8, 8, 16))
        img[y:y + 7, x:x + s - 1, :3] = rgb(pick.choice(tones))
    img[4:9, 6:40, :3] = rgb("#E6E1D6")
    made = bpy.data.images.new(f"game{seed}", w, h)
    made.pixels.foreach_set(img[::-1].ravel())
    made.pack()
    p = paint.Paint("game")
    show = p.node("TexImage", interpolation="Closest", extension="EXTEND")
    show.image = made
    p.feed(show.inputs["Vector"], p.node("TexCoord").outputs["UV"])
    return p.set(Base_Color="#050505", Emission_Color=show.outputs[0], Emission_Strength=1.6, Roughness=0.25).mat


def frost():
    """Milky panes on the meeting room's three glass sides."""
    x0, y0, x1, y1 = F.PLACES["meeting"]
    for a, b in (((x0, y0 - 0.03), (x1, y0 - 0.03)), ((x1 + 0.03, y0), (x1 + 0.03, y1)), ((x0 - 0.03, y0), (x0 - 0.03, y1))):
        with at((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, DECK, 0 if a[1] == b[1] else 90):
            box((math.dist(a, b), 0.008, 2.66), (0, 0, 0), frosted(), bevel=0)


def picture(w, h, material):
    """A flat picture facing -y with its own material."""
    T.panel(w, h, "doc", 0, 1.0).material_slots[0].material = material


def arcade(k):
    tone = plain(("#33415C", "#7A3F2A", "#41574C", "#6B4E7A")[k % 4], 0.5)
    side = [(-0.36, 0), (0.36, 0), (0.36, 1.86), (-0.12, 1.86), (-0.2, 1.62), (0.02, 1.55), (0.12, 1.08), (-0.34, 0.94), (-0.36, 0.8)]
    for s in (-1, 1):
        slab(side, [], 0.03, tone, (s * 0.36, 0, 0), (90, 0, 90))
    box((0.7, 0.62, 0.86), (0, 0.04, 0), plain("#1E2023", 0.6)), box((0.7, 0.16, 1.8), (0, 0.28, 0), plain("#1E2023", 0.6))
    with at(0, 0.04, 1.08):
        thing = T.panel(0.6, 0.48, "doc", 0, 1.0)
        thing.material_slots[0].material = game(k)
        thing.rotation_euler.x -= math.radians(12)
    box((0.7, 0.42, 0.04), (0, -0.15, 0.92), plain("#2A2B2D", 0.5), rot=(12, 0, 0))
    bar((-0.18, -0.18, 0.94), (-0.18, -0.2, 1.06), 0.012, T.steel()), ball(0.03, (-0.18, -0.2, 1.08), plain("#A24F36", 0.4))
    for j in range(3):
        cyl(0.02, 0.02, (0.05 + j * 0.09, -0.2, 0.945), plain(("#C8962E", "#3C8983", "#E6E1D6")[j], 0.4), sides=16)
    box((0.68, 0.04, 0.2), (0, -0.14, 1.64), glow("#F3DDB0", 1.6), rot=(-18, 0, 0))


def pool():
    felt, wood = cloth("#2F5E52", 220.0, 0.12), T.timber()
    box((2.54, 1.42, 0.12), (0, 0, 0.7), plain("#2A2B2D", 0.5)), box((2.34, 1.22, 0.02), (0, 0, 0.8), felt, bevel=0)
    for s in (-1, 1):
        box((2.7, 0.14, 0.12), (0, s * 0.68, 0.76), wood, bevel=0.02), box((0.14, 1.5, 0.12), (s * 1.28, 0, 0.76), wood, bevel=0.02)
        for t in (-1, 1):
            box((0.16, 0.16, 0.7), (s * 1.0, t * 0.5, 0), wood, bevel=0.02)
        for x in (-1.15, 0, 1.15):
            cyl(0.06, 0.004, (x, s * 0.6, 0.82), plain("#111213", 0.9), sides=20)
    for k in range(15):
        row = next(r for r in range(5) if k < (r + 1) * (r + 2) // 2)
        i = k - row * (row + 1) // 2
        ball(0.03, (0.4 + row * 0.054, (i - row / 2) * 0.062, 0.85), plain(("#C8962E", "#33415C", "#A24F36", "#6B4E7A", "#B5694C", "#41574C")[k % 6], 0.15))
    ball(0.03, (-0.6, 0.03, 0.85), plain("#F2EFE6", 0.15))


def tabletennis():
    top = plain("#33535E", 0.5)
    for s in (-1, 1):
        box((1.52, 1.36, 0.03), (0, s * 0.685, 0.74), top, bevel=0.003)
        for x in (-0.6, 0.6):
            bar((x, s * 1.0, 0), (x, s * 0.9, 0.74), 0.02, T.steel(), 4)
    white = plain("#EDE9DD", 0.6)
    box((0.02, 2.72, 0.002), (0, 0, 0.771), white, bevel=0)
    for s in (-1, 1):
        box((0.02, 2.74, 0.002), (s * 0.75, 0, 0.771), white, bevel=0), box((1.52, 0.02, 0.002), (0, s * 1.36, 0.771), white, bevel=0)
    box((1.7, 0.012, 0.15), (0, 0, 0.77), cloth("#DAD6CB", 300.0, 0.3), bevel=0)
    for x, y, t in ((0.3, -0.9, 20), (-0.3, 1.0, 200)):
        cyl(0.08, 0.012, (x, y, 0.772), plain("#A24F36", 0.7), sides=28), box((0.03, 0.1, 0.014), (x, y - 0.12, 0.772), T.timber("y"), rot=(0, 0, t))


def foosball():
    wood = T.timber()
    box((1.42, 0.76, 0.26), (0, 0, 0.62), wood, bevel=0.015), box((1.26, 0.62, 0.01), (0, 0, 0.876), plain("#3F6B4C", 0.6), bevel=0)
    for x in (-0.6, 0.6):
        for y in (-0.3, 0.3):
            box((0.08, 0.08, 0.62), (x, y, 0), wood)
    for k in range(8):
        x = -0.56 + k * 0.16
        bar((x, -0.62, 0.95), (x, 0.62, 0.95), 0.008, plain("#C9CBCD", 0.2, 0.9))
        for j in (-0.18, 0.0, 0.18):
            box((0.03, 0.04, 0.11), (x, j, 0.89), plain("#A24F36" if k % 2 else "#33415C", 0.5), bevel=0.008)


def putting():
    box((1.6, 7.2, 0.05), (0, 0, 0), plain("#EDE9DD", 0.7), bevel=0.02), box((1.44, 7.04, 0.012), (0, 0, 0.046), cloth("#5C8055", 90.0, 0.3), bevel=0)
    for x, y in ((0.0, 3.0), (-0.35, 1.8)):
        cyl(0.055, 0.004, (x, y, 0.058), plain("#141516", 0.9), sides=20)
    bar((0, 3.0, 0.05), (0, 3.0, 0.8), 0.008, plain("#EDE9DD", 0.5))
    box((0.24, 0.008, 0.15), (0.12, 3.0, 0.62), plain("#A24F36", 0.7), bevel=0)
    for x, y in ((0.2, -2.6), (0.35, -2.4), (0.1, 1.9)):
        ball(0.022, (x, y, 0.08), plain("#F6F4EE", 0.4))


def slide():
    """From the deck's edge, once and a quarter round, to the ground."""
    steel, s = plain("#A7ACAD", 0.22, 0.85), black()
    turns, n, r = 1.25, 60, 1.35
    line = [(r * math.cos(math.tau * turns * k / n), r * math.sin(math.tau * turns * k / n), (DECK + 0.05) * (1 - k / n) + 0.35 * (k / n)) for k in range(n + 1)]
    verts, faces, ring = [], [], 9
    for k, (x, y, z) in enumerate(line):
        a = math.tau * turns * k / n
        for j in range(ring):
            b = math.pi * (1 + j / (ring - 1))
            out, up = 0.42 * math.cos(b), 0.42 + 0.42 * math.sin(b)
            verts.append((x + out * math.cos(a), y + out * math.sin(a), z + up))
        if k:
            for j in range(ring - 1):
                o = (k - 1) * ring + j
                faces.append((o, o + 1, o + ring + 1, o + ring))
    thing = base.mesh(("slide",), verts, faces, steel, 180)
    thick = thing.modifiers.new("thick", "SOLIDIFY")
    thick.thickness = 0.03
    cyl(0.09, DECK + 1.3, (0, 0, 0), s)
    for k in range(4, n - 4, 8):
        x, y, z = line[k]
        bar((0, 0, z - 0.05), (x * 0.86, y * 0.86, z + 0.06), 0.03, s)
    cyl(1.3, 0.05, (1.0, 1.9, 0), cloth("#33415C", 160.0, 0.2), sides=48)
    with at(1.6, 0, DECK):  # the way on, from the deck
        box((0.9, 0.9, 0.04), (0, 0, -0.04), oak(), bevel=0)


def aquarium():
    s, high = black(), 1.5
    box((6.0, 0.66, 0.62), (0, 0, 0), T.timber("z"), bevel=0.01), box((6.0, 0.7, 0.14), (0, 0, 0.62 + high), plain("#232527", 0.5))
    box((5.9, 0.56, high), (0, 0, 0.62), water(), bevel=0)
    for x in (-2.98, -1.0, 1.0, 2.98):
        for y in (-0.31, 0.31):
            box((0.035, 0.035, high), (x, y, 0.62), s, bevel=0)
    box((5.86, 0.5, 0.1), (0, 0, 0.63), plain("#CDBE9C", 0.9), bevel=0.02)
    import random
    pick = random.Random(4)
    for k in range(16):
        x, tall = -2.7 + k * 0.36 + pick.uniform(-0.1, 0.1), pick.uniform(0.35, 1.0)
        for j in range(3):
            bar((x + j * 0.05, pick.uniform(-0.15, 0.15), 0.7), (x + j * 0.05 + pick.uniform(-0.12, 0.12), pick.uniform(-0.15, 0.15), 0.7 + tall), 0.012, plain(("#5C8055", "#41694C", "#7D8B4F")[j], 0.6))
    for k in range(5):
        ball(pick.uniform(0.1, 0.2), (-2.4 + k * 1.2, pick.uniform(-0.1, 0.1), 0.74), plain(("#8D8A83", "#6F6C66")[k % 2], 0.9), scale=(1.2, 0.9, 0.8))
    for k in range(18):
        x, y, z = pick.uniform(-2.7, 2.7), pick.uniform(-0.18, 0.18), pick.uniform(1.0, 1.95)
        tone = plain(("#C77B32", "#D6B24A", "#4E7F9A", "#E6E1D6")[k % 4], 0.35)
        way = 1 if k % 3 else -1
        ball(0.055, (x, y, z), tone, scale=(1.7, 0.45, 0.8))
        base.mesh(("tail",), [(0, 0, 0), (0.09, 0, 0.05), (0.09, 0, -0.05)], [(0, 1, 2)], tone, 0, loc=(x + 0.07 * way, y, z), rot=(0, 0, 0 if way > 0 else 180))
    box((5.8, 0.4, 0.02), (0, 0, 0.62 + high - 0.03), glow("#DFF1F2", 3.0), bevel=0)


@once
def water():
    p = paint.Paint("water")
    clear, tone, both_ = p.node("BsdfTransparent"), p.node("Emission"), p.node("MixShader")
    p.feed(clear.inputs["Color"], "#CFE6E6")
    p.feed(tone.inputs["Color"], "#6FB4BC")
    tone.inputs["Strength"].default_value = 0.5
    both_.inputs[0].default_value = 0.16
    p.tree.links.new(clear.outputs[0], both_.inputs[1])
    p.tree.links.new(tone.outputs[0], both_.inputs[2])
    p.tree.links.new(both_.outputs[0], p.tree.nodes["Material Output"].inputs["Surface"])
    return p.mat


@once
def frosted():
    """Glass that has turned milky because a meeting is running."""
    p = paint.Paint("frosted")
    clear, milk, both_ = p.node("BsdfTransparent"), p.node("BsdfTranslucent"), p.node("MixShader")
    p.feed(milk.inputs["Color"], "#EEF3F3")
    both_.inputs[0].default_value = 0.78
    p.tree.links.new(clear.outputs[0], both_.inputs[1])
    p.tree.links.new(milk.outputs[0], both_.inputs[2])
    p.tree.links.new(both_.outputs[0], p.tree.nodes["Material Output"].inputs["Surface"])
    return p.mat


# ---- The gym

def court():
    wide, long = 8.0, 8.4
    box((wide, long, 0.02), (0, 0, 0), planks("#C39A69", "#A57A4B"), bevel=0)
    white, z = plain("#F1EDE2", 0.5), 0.021
    for s in (-1, 1):
        box((0.06, long, 0.002), (s * (wide / 2 - 0.03), 0, z), white, bevel=0), box((wide, 0.06, 0.002), (0, s * (long / 2 - 0.03), z), white, bevel=0)
    box((3.0, 3.6, 0.0015), (0, long / 2 - 1.8, z), plain("#8F4B33", 0.55), bevel=0)
    arc = lambda r, x, y, a, b: [(x + r * math.cos(math.radians(d)), y + r * math.sin(math.radians(d))) for d in range(a, b + 1, 6)]
    strip([arc(1.5, 0, long / 2 - 3.6, 180, 360)], 0.06, white, z + 0.001), strip([arc(3.8, 0, long / 2 - 0.9, 180, 360)], 0.06, white, z + 0.001)
    s = black()
    with at(0, long / 2 - 0.2):
        box((0.16, 0.16, 3.3), (0, 0, 0), s), bar((0, 0, 3.2), (0, -0.55, 3.35), 0.05, s, 4)
        box((1.5, 0.05, 0.95), (0, -0.6, 2.85), plain("#F1EFE8", 0.4), bevel=0.01), box((0.5, 0.006, 0.36), (0, -0.63, 2.98), plain("#8F4B33", 0.5), bevel=0)
        ring = [(0.225 * math.cos(math.tau * k / 24), -0.86 + 0.225 * math.sin(math.tau * k / 24), 3.0) for k in range(24)]
        tube([ring], 0.012, plain("#A24F36", 0.4), closed=True)
        for k in range(12):
            a = math.tau * k / 12
            bar((0.22 * math.cos(a), -0.86 + 0.22 * math.sin(a), 3.0), (0.13 * math.cos(a + 0.5), -0.86 + 0.13 * math.sin(a + 0.5), 2.62), 0.005, white)
    leather = plain("#A8562D", 0.7)
    ball(0.12, (-2.6, 2.9, 0.14), leather), ball(0.12, (-2.3, 3.3, 0.14), leather)
    with at(0.9, -0.6, 0.02, 15):
        more(0, "shoot")
        DRAWN[0] and ball(0.12, (0.02, 0.3, 2.08 if CUT[0] else 1.96), leather)
    with at(-1.8, 1.0, 0.02, -60):
        more(1, "stand")


def treadmill(k):
    """Along x: the runner looks through the glass into the hall."""
    dark, s = plain("#2A2C2F", 0.5), plain("#8A8C8F", 0.3, 0.8)
    box((1.8, 0.78, 0.16), (0, 0, 0.02), dark, bevel=0.03), box((1.5, 0.5, 0.01), (0.08, 0, 0.18), plain("#141516", 0.9), bevel=0)
    for y in (-0.36, 0.36):
        bar((-0.72, y, 0.16), (-0.86, y, 1.25), 0.028, s), bar((-0.84, y, 1.05), (-0.3, y, 0.98), 0.022, dark)
    box((0.06, 0.78, 0.36), (-0.86, 0, 1.18), dark, rot=(0, -18, 0), bevel=0.02)
    with at(-0.82, 0, 1.22, 90):
        T.panel(0.5, 0.24, "chart", k, 0.8)


def rower():
    dark, s = plain("#2A2C2F", 0.5), plain("#8A8C8F", 0.3, 0.8)
    box((0.09, 2.2, 0.09), (0, 0, 0.28), s, bevel=0.01), box((0.5, 0.08, 0.28), (0, -1.1, 0), dark), box((0.4, 0.08, 0.28), (0, 0.9, 0), dark)
    cyl(0.3, 0.22, (0, 0.95, 0.55 - 0.11), dark, rot=(0, 90, 0), sides=40, bevel=0.02), box((0.3, 0.26, 0.06), (0, -0.3, 0.38), dark, bevel=0.025)
    bar((-0.25, 0.3, 0.62), (0.25, 0.3, 0.62), 0.014, T.timber()), bar((0, 0.3, 0.62), (0, 0.72, 0.6), 0.004, black())
    for x in (-0.14, 0.14):
        box((0.1, 0.3, 0.03), (x, 0.5, 0.34), dark, rot=(40, 0, 0))


def weights():
    """Dumbbells on a three-row rack; it stands along y and looks to -x."""
    s, iron = black(), plain("#34373A", 0.45, 0.6)
    for y in (-1.25, 1.25):
        bar((0.25, y, 0), (0.05, y, 1.2), 0.035, s, 4), bar((-0.3, y, 0), (0.25, y, 0.02), 0.035, s, 4)
    for row in range(3):
        z, x = 0.3 + row * 0.38, -0.08 + row * 0.08
        box((0.34, 2.5, 0.04), (x, 0, z), s, rot=(0, -12, 0))
        for k in range(8):
            y, r = -1.08 + k * 0.31, 0.06 + 0.006 * k + 0.012 * (2 - row)
            bar((x - 0.13, y, z + 0.1), (x + 0.13, y, z + 0.1), 0.014, plain("#B9BBBD", 0.3, 0.8))
            for sx in (-1, 1):
                cyl(r, 0.09, (x + sx * 0.11, y, z + 0.1 - 0.045), iron, rot=(0, 90, 0), sides=6)


def bench():
    dark = cloth("#2E3134", 200.0, 0.1)
    box((1.25, 0.3, 0.08), (0, 0, 0.4), dark, bevel=0.03, segments=3)
    for x in (-0.45, 0.45):
        bar((x, 0, 0), (x, 0, 0.42), 0.03, black(), 4), box((0.06, 0.5, 0.04), (x, 0, 0), black())
    bar((-0.62, -0.7, 0.98), (-0.62, 0.7, 0.98), 0.014, plain("#B9BBBD", 0.3, 0.8))
    for y in (-0.42, 0.42):
        bar((-0.62, y, 0), (-0.62, y, 1.02), 0.03, black(), 4)
    for y in (-0.6, 0.6):
        cyl(0.2, 0.05, (-0.62, y, 0.98 - 0.025), plain("#34373A", 0.45, 0.6), rot=(90, 0, 0), sides=32)


def bag():
    s = black()
    for x in (-0.55, 0.55):
        bar((x, 0.5, 0), (x, 0.5, 2.5), 0.04, s, 4), box((0.08, 1.15, 0.06), (x, 0.0, 0), s)
    bar((-0.55, 0.5, 2.5), (0.55, 0.5, 2.5), 0.04, s, 4), bar((0, 0.5, 2.5), (0, -0.1, 2.5), 0.04, s, 4)
    bar((0, -0.1, 2.5), (0, -0.1, 2.0), 0.01, plain("#B9BBBD", 0.3, 0.8))
    cyl(0.18, 1.15, (0, -0.1, 0.85), plain("#6B3F2A", 0.6), sides=36, bevel=0.04)
    for z in (1.0, 1.75):
        cyl(0.183, 0.04, (0, -0.1, z), plain("#2A2B2D", 0.6), sides=36)


NAP = dict(hip=(0, 0, 0.62), chest=(0, -0.35, 0.66), head=(0, -0.68, 0.72), look=78, legs=[((-0.09, 0.42, 0.62), (-0.1, 0.84, 0.6)), ((0.09, 0.42, 0.62), (0.1, 0.84, 0.6))],
           arms=[((-0.27, -0.22, 0.62), (-0.08, 0.0, 0.76)), ((0.27, -0.22, 0.62), (0.08, 0.02, 0.76))])
ROW = dict(hip=(0, -0.3, 0.5), chest=(0, -0.36, 0.86), head=(0, -0.36, 1.18), look=0, legs=[((-0.13, 0.12, 0.66), (-0.14, 0.44, 0.38)), ((0.13, 0.12, 0.66), (0.14, 0.44, 0.38))],
           arms=[((-0.24, -0.16, 0.74), (-0.18, 0.2, 0.66)), ((0.24, -0.16, 0.74), (0.18, 0.2, 0.66))])
people.POSE.update({"nap": NAP, "row": ROW, "punch": {**people.STAND, "arms": [((-0.27, 0.12, 1.2), (-0.12, 0.4, 1.36)), ((0.27, 0.06, 1.18), (0.14, 0.26, 1.42))]},
                    "putt": {**people.STAND, "chest": (0, 0.1, 1.27), "head": (0, 0.2, 1.56), "look": -32, "arms": [((-0.2, 0.2, 1.06), (-0.03, 0.3, 0.84)), ((0.2, 0.2, 1.06), (0.03, 0.3, 0.8))]}})


def yoga():
    box((3.2, 5.2, 0.012), (0, 0, 0), planks("#CDA877", "#B28B5C"), bevel=0)
    for k, tone in enumerate(("#5E7F78", "#8A6A7E", "#B08A5B")):
        box((1.75, 0.62, 0.012), (0.1, -1.7 + k * 1.7, 0.012), cloth(tone, 120.0, 0.12), bevel=0.004)
    ball(0.32, (-1.2, 2.2, 0.33), plain("#6F8791", 0.45)), ball(0.27, (1.2, 2.2, 0.28), plain("#B9694A", 0.45))
    T_plant(1.3, -2.3)


def T_plant(x, y):
    with at(x, y):
        T.paddle(1)


def climbing():
    """On the brick wall, over a thick mat."""
    import random
    pick, high = random.Random(8), 7.6
    with at(0, 1.18):
        for k, (x, lean) in enumerate(((-2.8, 0), (0, 7), (2.8, 0))):
            box((2.76, 0.12, high), (x, 0, 0), plain(("#D8CDB8", "#C9B894", "#D8CDB8")[k], 0.8), rot=(lean, 0, 0), bevel=0.01)
        for k in range(110):
            x, z = pick.uniform(-4.0, 4.0), pick.uniform(0.4, high - 0.3)
            y = -0.09 - (z * math.tan(math.radians(7)) if abs(x) < 1.38 else 0)
            ball(pick.uniform(0.045, 0.1), (x, y, z), plain(("#A24F36", "#3C8983", "#C8962E", "#33415C", "#6B4E7A")[int((x + 4) / 1.6) % 5], 0.7), scale=(1.2, 0.6, 0.8), rot=(0, pick.uniform(0, 90), 0))
        for x in (-2.8, 2.8):
            bar((x, -0.35, high - 0.1), (x + 0.1, -0.4, 0.9), 0.009, plain("#B5694C", 0.8))
    box((8.4, 2.2, 0.3), (0, -0.15, 0), cloth("#3D4B57", 160.0, 0.15), bevel=0.05, segments=3)
    with at(2.7, 0.78, 2.3):
        more(2, "climb")


# ---- The mezzanine

def deck():
    x0, y0, x1, y1 = W.DECK
    s, edge = black(), green()
    box((x1 - x0, y1 - y0, 0.05), ((x0 + x1) / 2, (y0 + y1) / 2, DECK - 0.05), oak(), bevel=0), box((x1 - x0, y1 - y0, 0.04), ((x0 + x1) / 2, (y0 + y1) / 2, DECK - 0.36), plain("#EDEBE6", 0.6), bevel=0)
    for (a, b), (w, d) in ((((x0, (y0 + y1) / 2), 0), (0.16, y1 - y0)), ((((x0 + x1) / 2, y0), 0), (x1 - x0, 0.16)), ((((x0 + x1) / 2, y1), 0), (x1 - x0, 0.16))):
        box((w, d, 0.4), (*a, DECK - 0.4), edge, bevel=0.004)
    for k in range(5):
        y = y0 + 0.3 + (y1 - y0 - 0.6) * k / 4
        box((0.18, 0.18, DECK - 0.4), (x0 + 0.15, y, 0), edge, bevel=0.004), cyl(0.2, 0.3, (x0 + 0.15, y, 0), plain("#A9A59C", 0.8), sides=8)
    way = W.THINGS["slide"][2]
    gaps = [(x0, y0), (x0, way - 0.5), (x0, way + 0.5), (x0, y1)] if has("slide") else [(x0, y0), (x0, y1)]
    for a, b in zip(gaps[::2], gaps[1::2]):
        hive.rail((*a, DECK), (*b, DECK))
    hive.rail((x0, y0, DECK), (x1, y0, DECK)), hive.rail((x0, y1, DECK), (W.STEPS[0], y1, DECK))
    steps(W.STEPS[0], W.STEPS[2], W.STEPS[1], W.STEPS[3])
    with at(40.1, 38.0, DECK):  # a place to sit, at every level
        box((3.2, 2.4, 0.004), (0, 0, 0), cloth("#C9C3B6", 160.0, 0.2), bevel=0)
        for a, t in ((-0.85, -60), (0.85, 60)):
            with at(a, 0.2, 0, t):
                T.armchair("#7C8288")
        T.lowtable(0.32, 0.42)
    for x, y in ((41.6, 35.8), (38.4, 40.8), (38.4, 51.0)):
        with at(x, y, DECK):
            T.paddle(1)


def steps(x0, x1, top, foot, n=24):
    """A straight stair along y, from DECK at `top` to the ground at `foot`."""
    way, s = (foot - top) / n, black()
    for k in range(n):
        box((x1 - x0, abs(way) + 0.03, 0.045), ((x0 + x1) / 2, top + way * (k + 0.5), DECK * (1 - (k + 1) / n) - 0.0225 + 0.045), T.timber(), bevel=0.004)
    for x in (x0, x1):
        bar((x, top, DECK - 0.12), (x, foot, 0.0), 0.06, s, 4), bar((x, top, DECK + 1.05), (x, foot, 1.05), 0.024, T.timber("y"), 8)
        for k in range(0, n + 1, 4):
            z = DECK * (1 - k / n)
            bar((x, top + way * k, z), (x, top + way * k, z + 1.05), 0.014, s, 4)


def karaoke():
    s = black()
    hive.panes((-1.6, -1.4), (1.6, -1.4), 0, 2.4), hive.panes((1.6, -1.4), (1.6, 1.4), 0, 2.4)
    hive.panes((-1.6, -1.4), (-1.6, 1.4), 0, 2.4, (1.4, 2.4))  # its door is on the side
    box((3.2, 0.12, 2.4), (0, 1.4, 0), cloth("#5A3040", 90.0, 0.25), bevel=0.01), box((3.0, 2.6, 0.012), (0, 0, 0), cloth("#6B4E5A", 160.0, 0.2), bevel=0)
    with at(0, 1.3, 1.05):
        T.panel(1.6, 0.9, "canvas", 5, 1.1)
    with at(-0.3, -0.9, 0.012, 180):
        T.sofa(2)
    bar((0.8, 0.5, 0), (0.8, 0.5, 1.4), 0.012, s), ball(0.05, (0.8, 0.46, 1.44), plain("#8A8C8F", 0.3, 0.8)), cyl(0.16, 0.02, (0.8, 0.5, 0.012), s)
    with at(0, -1.45, 2.05):
        box((1.5, 0.04, 0.34), (0, 0, 0), plain("#33415C", 0.6), bevel=0.004), write("KARAOKE", 0.2, plain("#F6F3EC", 0.6), (0, -0.025, 0.07), bold=0.5)


def pod(asleep=False):
    """A nap pod along x: a bed in a half-open shell."""
    cream, inside = plain("#E9E3D6", 0.45), cloth("#7F8F96", 160.0, 0.15)
    box((2.15, 1.1, 0.34), (0, 0, 0), T.timber("x"), bevel=0.05, segments=3), box((1.95, 0.86, 0.14), (0, 0, 0.34), inside, bevel=0.05, segments=3)
    verts, faces, n, m = [], [], 14, 8
    for i in range(n + 1):
        x = -1.06 + 1.45 * i / n
        k = 1 - 0.16 * (i / n) ** 2
        for j in range(m + 1):
            a = math.pi * j / m
            verts.append((x, 0.54 * math.cos(a) * k, 0.36 + 0.86 * math.sin(a) * k))
    for i in range(n):
        for j in range(m):
            o = i * (m + 1) + j
            faces.append((o, o + 1, o + m + 2, o + m + 1))
    thing = base.mesh(("pod",), verts, faces, cream, 180)
    thick = thing.modifiers.new("thick", "SOLIDIFY")
    thick.thickness = 0.05
    with at(-0.72, 0, 0.47):
        T.cushion("#EFECE5", 0.4)
    box((1.1, 0.88, 0.1), (0.42, 0, 0.46), cloth("#5D6B70" if not asleep else "#9A6A4C", 160.0, 0.2), bevel=0.04, segments=3)


# ---- What a level brings to the hall itself

def curved(kind, seed, power):
    """An ultrawide screen with a gentle curve, on one foot."""
    s, wide, high, n = plain("#8A8C8F", 0.3, 0.8), 0.94, 0.39, 10
    cyl(0.12, 0.014, (0, 0.13, 0), s, sides=32), box((0.05, 0.03, 0.4), (0, 0.13, 0), s)
    bend = lambda t: (wide / 2 * t, 0.055 - 0.085 * t * t)
    key = ("curved",)
    if key not in base._mesh:
        import bpy
        data = bpy.data.meshes.new("curved")
        pts = [bend(-1 + 2 * i / n) for i in range(n + 1)]
        data.from_pydata([(x, y, z) for x, y in pts for z in (0.0, high)], [], [(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1) for i in range(n)])
        uv = data.uv_layers.new()
        for f in data.polygons:
            for loop, vert in zip(f.loop_indices, f.vertices):
                uv.data[loop].uv = ((vert // 2) / n, vert % 2)
        base._mesh[key] = data
    base.put(base._mesh[key], paint.screen(kind, seed, power), loc=(0, 0, 0.15))
    for i in range(n):
        (ax, ay), (bx, by) = bend(-1 + 2 * i / n), bend(-1 + 2 * (i + 1) / n)
        with at((ax + bx) / 2, (ay + by) / 2 + 0.016, 0.135, math.degrees(math.atan2(by - ay, bx - ax))):
            box((math.dist((ax, ay), (bx, by)) + 0.004, 0.024, high + 0.03), (0, 0, 0), plain("#1B1C1E", 0.35), bevel=0)


def desk_table(seats=3, deep=1.5, night=False, long=None):
    """A desk for one that goes up and down on two motor legs; bigger tables stay as they are."""
    if seats != 1:
        return PLAIN_TABLE(seats, deep, night, long)
    long = long or 1.75
    box((long, deep, 0.045), (0, 0, 0.695), T.timber(), bevel=0.012, segments=3)
    s = plain("#ECEAE4", 0.4, 0.2)
    for x in (-long / 2 + 0.3, long / 2 - 0.3):
        box((0.1, 0.12, 0.4), (x, 0, 0.03), s, bevel=0.01), box((0.07, 0.09, 0.3), (x, 0, 0.4), T.steel()), box((0.09, deep - 0.3, 0.035), (x, 0, 0), s, bevel=0.012)
        box((0.07, deep - 0.4, 0.04), (x, 0, 0.655), T.steel())
    box((long - 0.6, 0.08, 0.05), (0, 0, 0.64), T.steel()), box((0.14, 0.03, 0.02), (long / 2 - 0.3, -deep / 2 + 0.03, 0.67), plain("#2A2B2D", 0.4))


PLAIN_TABLE, PLAIN_BOARDS = T.table, together.boards


def ledwall():
    """One wide, gently bent wall for the live Task board, in place of the three boards."""
    for k in range(5):
        a = (k - 2) * 11.0
        x, y = 8.2 * math.sin(math.radians(a)), 3.55 - 8.2 * (1 - math.cos(math.radians(a)))
        with at(x, y, 0.12, -a):
            box((1.6, 0.12, 2.5), (0, 0.05, 0.25), plain("#17181A", 0.4), bevel=0.01)
            with at(0, -0.015, 0.3):
                T.panel(1.56, 2.38, ("board", "board", "activity", "board", "usage")[k], k, 0.8 if NIGHT[0] else 1.25)
    box((7.0, 0.5, 0.25), (0, 3.45, 0.12), plain("#26282B", 0.5), bevel=0.02)


def barista():
    """Behind the coffee bar: a cream column with two arms and a cup."""
    x, y = 18.3, 56.75
    cream, s = plain("#EFE9DB", 0.35), plain("#8A8C8F", 0.3, 0.8)
    with at(x, y, 0, 0, 1.15 if CUT[0] else 1):
        cyl(0.24, 1.05, (0, 0, 0), plain("#2A2B2D", 0.5), sides=40), cyl(0.2, 0.42, (0, 0, 1.05), cream, sides=40, bevel=0.03)
        box((0.3, 0.24, 0.16), (0, -0.095, 1.465), plain("#17181A", 0.3), bevel=0.02)
        for sx in (-1, 1):
            ball(0.022, (sx * 0.06, -0.222, 1.545), glow("#F6F1DC", 4.0))
            a, b, c = (sx * 0.22, 0, 1.36), (sx * 0.44, -0.18, 1.55), (sx * 0.26, -0.5, 1.26)
            bar(a, b, 0.045, cream), bar(b, c, 0.038, cream), ball(0.06, a, s), ball(0.055, b, s), ball(0.045, c, s)
        cyl(0.04, 0.1, (-0.26, -0.54, 1.18), plain("#F0EEE9", 0.4))


def drone(x, y, z, turn):
    """Waits beside a desk with a cup; it never comes between someone and their work."""
    dark, cream = plain("#2A2C2F", 0.4), plain("#EFE9DB", 0.35)
    with at(x, y, z, turn, 1.4 if CUT[0] else 1):
        box((0.22, 0.22, 0.08), (0, 0, 0), cream, bevel=0.035, segments=4)
        for a in (45, 135, 225, 315):
            px, py = 0.27 * math.cos(math.radians(a)), 0.27 * math.sin(math.radians(a))
            bar((0, 0, 0.05), (px, py, 0.06), 0.012, dark), cyl(0.13, 0.006, (px, py, 0.085), plain("#9AA0A3", 0.3, 0.3), sides=32)
            tube([[(px + 0.14 * math.cos(math.tau * k / 24), py + 0.14 * math.sin(math.tau * k / 24), 0.07) for k in range(24)]], 0.008, dark, closed=True)
        for sx in (-0.05, 0.05):
            bar((sx, 0, 0), (sx, 0, -0.12), 0.005, dark)
        cyl(0.045, 0.12, (0, 0, -0.24), plain("#F6F3EC", 0.4), top=0.055), cyl(0.056, 0.015, (0, 0, -0.12), plain("#6B3F2A", 0.6))


def vr_training():
    """The training room with three VR pods in place of one table."""
    with at(0, 2.75):
        box((2.5, 0.04, 1.25), (0, 0, 0.95), plain("#F7F6F3", 0.25)), box((2.6, 0.03, 1.35), (0, 0.03, 0.9), plain("#232527", 0.5))
        for i, w in enumerate((1.4, 1.9, 1.1, 1.6)):
            bar((-1.0, -0.025, 1.95 - i * 0.2), (-1.0 + w, -0.025, 1.95 - i * 0.2), 0.008, plain(("#33415C", "#3C8983", "#5B5E62", "#5B5E62")[i], 0.6))
    with at(0, 0.6):
        T.table(2, 0.7, long=2.8)
        with at(-0.7, -0.62):
            T.chair("#5B5E62")
    for k in range(2):
        with at(-0.85 + 1.7 * k, -1.9):
            cyl(0.72, 0.1, (0, 0, 0.004), plain("#2A2C2F", 0.5), sides=48, bevel=0.02), cyl(0.66, 0.012, (0, 0, 0.1), plain("#4A4F53", 0.7), sides=48)
            ring = [(0.62 * math.cos(math.tau * j / 32), 0.62 * math.sin(math.tau * j / 32), 0.98) for j in range(32)]
            tube([ring], 0.035, plain("#EFE9DB", 0.35), closed=True)
            for a in (60, 180, 300):
                px, py = 0.62 * math.cos(math.radians(a)), 0.62 * math.sin(math.radians(a))
                bar((px, py, 0.1), (px, py, 1.0), 0.022, T.steel())
            box((0.19, 0.1, 0.1), (0, -0.62, 1.02), plain("#26282B", 0.4), bevel=0.03)


def pantry():
    x, y = W.PANTRY
    with at(x, y, 0, 90):
        for k in range(2):
            with at(-0.8 + k * 0.95, 0.75):
                box((0.9, 0.66, 2.0), (0, 0, 0), plain("#E9E5DC", 0.4) if k else plain("#41574C", 0.45), bevel=0.02), bar((0.36, -0.36, 0.9), (0.36, -0.36, 1.4), 0.014, T.steel())
        with at(0.95, 0.85):
            T.cubbies(3, 5, 9)


def podcast():
    x0, y0, x1, y1 = W.PODCAST
    hive.panes((x0, y0), (x1, y0), 0, 2.6, (0.1, 1.1)), hive.panes((x0, y0), (x0, y1), 0, 2.6), hive.panes((x1, y0), (x1, y1), 0, 2.6)
    with at((x0 + x1) / 2, (y0 + y1) / 2):
        box((3.0, 2.5, 0.01), (0, 0, 0), cloth("#4B5560", 160.0, 0.2), bevel=0)
        for k in range(8):
            box((0.36, 0.08, 1.9), (-1.4 + k * 0.4, 1.2, 0.3), cloth("#6B5A66" if k % 2 else "#54606A", 90.0, 0.2), bevel=0.02)
        cyl(0.62, 0.05, (0, -0.1, 0.7), T.timber(), sides=48, bevel=0.01), cyl(0.06, 0.7, (0, -0.1, 0), black())
        for s in (-1, 1):
            with at(s * 1.0, -0.1, 0, s * 90):
                T.chair("#6B4E5A")
            bar((s * 0.5, 0.2, 0.75), (s * 0.4, 0.1, 1.12), 0.01, black()), bar((s * 0.4, 0.1, 1.12), (s * 0.3, -0.1, 1.06), 0.01, black())
            cyl(0.03, 0.12, (s * 0.28, -0.12, 1.0), plain("#2A2C2F", 0.5), sides=20)
    with at((x0 + x1) / 2, y0 - 0.05, 2.15):
        box((1.5, 0.04, 0.34), (0, 0, 0), plain("#33415C", 0.6), bevel=0.004), write("PODCAST", 0.2, plain("#F6F3EC", 0.6), (0, -0.025, 0.07), bold=0.5)


def terrace():
    """On the flat last bay of the roof, over the far gallery: a wood deck with a rail all round, and the lift's tower up through it."""
    x0, y0, x1, y1, z = W.TERRACE
    x, y, high = W.TOWER
    half, s = 1.17, green()
    hole = [(x - half, y - half), (x + half, y - half), (x + half, y + half), (x - half, y + half)]
    # The roof under it, from the west wall to beside the clock: it is drawn from above too, where the rest of the roof isn't
    slab([(F.WEST - 0.3, y0 - 0.12), (x1 + 0.2, y0 - 0.12), (x1 + 0.2, F.LONG), (F.WEST - 0.3, F.LONG)], [hole], 0.36, plain("#8E8F8B", 0.9), loc=(0, 0, z - 0.42))
    box((x1 - F.WEST + 0.5, 0.1, 0.62), ((F.WEST + x1 - 0.1) / 2, y0 - 0.14, z - 0.84), s, bevel=0)
    box((0.1, F.LONG - y0 + 0.1, 0.62), (x1 + 0.2, (F.LONG + y0) / 2, z - 0.84), s, bevel=0)
    slab([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], [hole], 0.24, planks("#A98A63", "#86683F"), loc=(0, 0, z - 0.12))
    for a, b in (((x0, y0), (x - half, y0)), ((x + half, y0), (x1, y0)), ((x0, y0), (x0, y1)), ((x1, y0), (x1, y1)), ((x0, y1), (x1, y1))):
        hive.rail((*a, z), (*b, z))
    tower(x, y, z, high)
    for k, x in enumerate(W.TERRACE_SEATS):
        with at(x, y0 + 4.6, z):
            box((3.8, 3.4, 0.01), (0, 0, 0), cloth("#C9BBA3", 160.0, 0.2), bevel=0)
            with at(0, 1.1, 0, 180):
                T.sofa(3)
            for a, u in ((-1.3, -70), (1.3, 70)):
                with at(a, -0.5, 0, u):
                    T.armchair("#C99A5B")
            T.lowtable(0.5)
            bar((0, 0.1, 0), (0, 0.1, 2.5), 0.03, T.timber("z")), cyl(1.7, 0.5, (0, 0.1, 2.25), cloth("#E6DCC4", 160.0, 0.1), top=0.05, sides=8)
    for k, (x, up) in enumerate(W.TERRACE_PLANTS):
        with at(x, y0 + up, z):
            T.palm(k % 3, 1.9) if k % 2 else T.bush(k % 3, 0.9, "#2A2B2D")


def tower(x, y, z, high):
    """The lift's lattice shaft goes on from the far gallery through the roof, and ends in a roof of its own with the hoist on it."""
    s, w, low, top = green(), 1.1, DECK + 2.7, z + high
    with at(x, y):
        for sx in (-1, 1):
            for sy in (-1, 1):
                box((0.12, 0.12, top - low), (sx * w, sy * w, low), s, bevel=0.004)
        for up in (low + 2.3, low + 4.6, low + 6.9, z - 0.3, top - 0.16):
            for k in (-1, 1):
                box((2 * w, 0.1, 0.14), (0, k * w, up), s, bevel=0), box((0.1, 2 * w, 0.14), (k * w, 0, up), s, bevel=0)
        n = round((top - low) / 0.84)
        rise = (top - low - 0.1) / n
        for sx in (-1, 1):  # lattice on the closed sides
            for k in range(n):
                a = low + k * rise
                bar((sx * w, -w, a), (sx * w, w, a + rise), 0.012, s, 4), bar((sx * w, w, a), (sx * w, -w, a + rise), 0.012, s, 4)
            bar((sx * 0.88, 0, low), (sx * 0.88, 0, top), 0.012, black(), 6)
        for sx in (-1, 1):  # glass against the wind; out is on the far side
            box((0.02, 2 * w - 0.14, high - 0.3), (sx * (w - 0.02), 0, z + 0.05), glass(mirror=0.8), bevel=0)
        hive.rail((-w, -w, z), (w, -w, z))
        box((2 * w + 0.5, 2 * w + 0.5, 0.12), (0, 0, top), s, bevel=0.01)
        yellow = old("#C9952A", "#6E4A2A", 0.66, 1.8)
        box((0.7, 1.0, 0.3), (-0.2, 0, top + 0.12), yellow, bevel=0.03), cyl(0.2, 0.12, (0.5, 0, top + 0.32), yellow, rot=(90, 0, 0))
        with at(0, w + 0.08, z + 2.45):
            box((1.5, 0.05, 0.34), (0, 0, 0), plain("#33415C", 0.6), bevel=0.004)
            with at(0, 0, 0, 180):
                write("LIFT", 0.2, plain("#F6F3EC", 0.6), (0, -0.03, 0.07), bold=0.5)


def upper():
    """The second floor of desks, on columns over the spare bay, which stays free underneath."""
    x, y = W.UPPER
    edge = green()
    with at(x, y):
        w, d, c = *W.UPPER_HALF, W.UPPER_CUT
        ring = [(w, c - d), (w, d - c), (w - c, d), (c - w, d), (-w, d - c), (-w, c - d), (c - w, -d), (w - c, -d)]
        slab(ring, [], 0.3, edge, loc=(0, 0, DECK - 0.36)), slab(ring, [], 0.06, oak(), loc=(0, 0, DECK - 0.06))
        for sx in (-3.6, 3.6):
            for sy in (-2.9, 2.9):
                cyl(0.13, DECK - 0.3, (sx, sy, 0), edge, sides=16)
        for a, b in list(zip(ring, ring[1:] + ring[:1])):
            if a[1] == b[1] == -d:  # the front, open where the stair arrives
                hive.rail((a[0], a[1], DECK), (W.UPPER_LANDING[0] - x, a[1], DECK)), hive.rail((W.UPPER_LANDING[1] - x, a[1], DECK), (b[0], b[1], DECK))
            else:
                hive.rail((*a, DECK), (*b, DECK))
    x0, y0, x1, y1 = W.UPPER_STEPS
    with at(0, 0, 0, -90):  # along x: the stair's own y is the hall's x
        steps(-y1, -y0, x0, x1)
    left, right = W.UPPER_LANDING
    box((right - left, y1 - y0, 0.06), ((left + right) / 2, (y0 + y1) / 2, DECK - 0.06), oak(), bevel=0)
    hive.rail((left, y0, DECK), (right, y0, DECK)), hive.rail((left, y0, DECK), (left, y1, DECK))
    with at(x, y, DECK):
        together.pods("spare", 7)
    if DRAWN[0]:
        upper_people(x, y)


DRAWN = [True]  # the app draws the people and their screens itself


def upper_people(x, y):
    with at(x, y, DECK):
        for seat in range(8):
            a, b, turn = F.desk("spare", seat)
            with at(a - x, b - y, 0, turn):
                with at(0, 0.36, 0.74):
                    curved("doc" if seat % 2 else "code", 30 + seat, 0.9 if seat in (0, 3, 5) else 0.0)
                with at(0, -0.3, 0, seat * 7 - 20):
                    T.chair()
                    if seat in (0, 3, 5):
                        more(4 + seat // 2, "type")


# ---- All of it

MAKE = {
    "pool table": pool, "table tennis": tabletennis, "foosball": foosball, "putting green": putting, "slide": slide, "aquarium": aquarium,
    "court": court, "boxing bag": bag, "weights": weights, "bench": bench, "yoga": yoga, "climbing wall": climbing, "karaoke": karaoke,
}


def rooms():
    """The play zone, the gym and the deck."""
    y0, y1 = W.PLAY
    box((DEEP - 0.3, y1 - y0 - 0.3, 0.006), (MID, (y0 + y1) / 2, 0), cloth("#A59C8C", 160.0, 0.2), bevel=0)
    y0, y1 = W.GYM
    box((DEEP - 0.3, y1 - y0 - 0.3, 0.006), (MID, (y0 + y1) / 2, 0), plain("#54585A", 0.8), bevel=0)
    deck()
    for what, (zone, x, y, *_) in W.THINGS.items():
        if not has(what):
            dashes(what)
            continue
        kind, _, k = what.rpartition(" ")
        with at(x, y, DECK if zone == "deck" else 0.006):
            if kind == "arcade":
                with at(0, 0, 0, -90):
                    arcade(int(k))
            elif kind == "treadmill":
                treadmill(int(k))
            elif kind == "rower":
                rower()
            elif kind == "nap pod":
                pod(k == "1")
            else:
                MAKE[what]()
    # Real breaks only: whoever has no task, or has just finished a long one
    with at(32.55, 15.95, 0.006, -90):
        resting("sales_representative", "stand_type")
    with at(21.95, 45.6, 0.19, 90):
        resting("ux_researcher", "run")
    if has("pool table"):
        with at(23.4 - 1.9, 17.2, 0.006, -90):
            more(3, "cue")
            bar((0.18, -0.5, 0.98), (-0.08, 1.1, 0.9), 0.012, T.timber("y"))
        with at(24.4, 18.75, 0.006, 160):
            resting("brand_designer", "mug", "mug")
    for y in (17.3, 27.5, 39.4, 48.5):
        with hidden(CUT[0]):
            hive.pendant(25.0, y)


def extras():
    """What the level brings to the hall."""
    level = LEVEL[0]
    if level >= 2:
        pantry()
        for x, y in W.MORE_BOOTHS:
            with at(x, y, 0, -90):
                together.booth("#5D6B66")
    if level >= 3:
        barista(), terrace()
    if level >= 4:
        podcast()
        frost()
        x, y, turn = F.desk("build", 5)
        dx, dy = F.turned(-0.95, -0.55, turn)
        drone(x + dx, y + dy, 1.5, turn)
    if level >= 5:
        upper()


def build(cut, night, level):
    LEVEL[0] = level
    better = level >= 3
    OUT[:] = [] if night else BREAK[:3 if level >= 2 else 2]
    with swapped(hive, shell=shell), swapped(together, someone=someone), swapped(T, table=desk_table if better else PLAIN_TABLE), \
            swapped(together, screen=curved if better else both.screen, boards=ledwall if level >= 4 else PLAIN_BOARDS), \
            swapped(both, training=vr_training if level >= 5 else both.training), \
            swapped(F, PLANTS=tuple(p for p in F.PLANTS if not (level >= 5 and p == (7.6, 6.4)))):
        together.build(cut, night)
        garage(), rooms(), extras()
    lamp("AREA", (MID, 24.0, 8.0), 260 if night else 900, "#FFCB95" if night else "#F4F3EE", spread=(DEEP - 2, 44))
    print("WING level", level)
