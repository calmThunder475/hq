"""The honeycomb hall laid out for people and robots together (owner changes 11 and 12, round 5). The building, roof, light and materials
are `hive`'s, most furniture is `both`'s, and every position comes from `floorplan`, which has its own tests.
One name per zone: woven into the floor in the overview, on a low sign at eye level."""
import math
import random
from contextlib import contextmanager

import base
import both
import floorplan as F
import hall
import hive
import paint
import team
import things as T
from base import at, bar, box, cyl, hidden, lamp
from both import FLAT, lowsign, screen
from floorplan import BACK, EDGE, LONG, PLACES, SEATS, WEST, ZONES, cell, desk
from hall import ACCENT, BADGES, MARKS, NIGHT, WORK
from hive import DECK, black, green, hexagon, moved, oak, painted
from letters import width, write
from paint import cloth, glass, glow, old, plain
from people import dog
from toolbots import pad

hive.BAY, hive.BAYS, hive.WEST, hive.EAST, hive.LONG, hive.EDGE, hive.BACK, hive.START = F.BAY, F.BAYS, F.WEST, F.EAST, F.LONG, F.EDGE, F.BACK, F.START
hive.CELL, hive.GAP, hive.STEP, hive.COLS, hive.FIRST = F.RADIUS, F.GAP, F.STEP, F.COLS, F.FIRST
hive.MID, hive.WIDE, hive.CLOCK, hive.OPENING = (F.WEST + F.EAST) / 2, F.EAST - F.WEST, F.CLOCK[0], (3.7, 5.0)
hive.LOW, hive.HIGH, hive.NEAR = (-16.6, -10.2, -3.8, 2.6, 9.0, 15.4, 21.8), (-16.8, -11.4, -6.0, -0.6, 14.8, 20.2, 25.6), (-14.9, -7.3, 0.3, 7.9, 15.5, 23.1)
hive.STAIR, hive.FROM, hive.UPTO, hive.IN, hive.OUT, hive.UNDER = F.STAIR, F.STAIR_FOOT, F.STAIR_HEAD, F.STAIR_IN, F.STAIR_OUT, (-3.4, 11.6, 22.4)

NIGHT_LAMPS = ("build", "hub")            # the pendants that stay on: over people who still work
CUT = [False]                             # True in the overview
HERE, WORKING, ASKING, TITLES = {}, {}, {}, []


@contextmanager
def swapped(module, **new):
    before = {k: getattr(module, k) for k in new}
    for k, v in new.items():
        setattr(module, k, v)
    try:
        yield
    finally:
        for k, v in before.items():
            setattr(module, k, v)


# ---- The team

def look(role):
    return team.TEAM[role][2]


def someone(role, pose, thing=None, state="work", docked=False):
    """Puts an employee on the current spot, once. In the overview everyone is drawn 15% larger."""
    place, doing = F.where(role, look(role), NIGHT[0])
    assert role not in HERE and place != "home", role
    HERE[role] = place
    zone = next(z for z, roles in SEATS.items() if role in roles)
    if doing != "idle":
        ASKING[zone] = ASKING.get(zone, 0) + (doing == "ask")
        WORKING[zone] = WORKING.get(zone, 0) + (doing not in ("ask", "stuck"))
    figure(role, pose, thing, state, docked)


def figure(role, pose, thing=None, state="work", docked=False, new=False):
    with at(0, 0, 0, 0, 1.15 if CUT[0] else 1):
        if look(role) == "toolbot":
            team.bot(role, state, pose, new, docked)
        else:
            team.human(role, pose, thing)


# ---- Names, lanes and floors

BADGED = {*ZONES, "charging", "garage", "play", "gym"}


def title(zone, x, y, wide=3.7, high=0.44, z=FLAT + 0.002, sign=None):
    """The zone's one name: on the floor for the overview, on a low sign for eyes at 1.6 m."""
    TITLES.append(zone)
    if zone in BADGED:  # its badge carries the name, on the picture; nothing is painted and no sign stands there
        return
    lines = ZONES[zone][2] if zone in ZONES else (zone,)
    if not CUT[0]:
        if sign:
            with at(*sign[:2], z):
                lowsign(" ".join(lines), sign[3], sign[2])
        return
    painted(lines[0], x, y + (0.42 if len(lines) > 1 else 0), wide, high, z)
    if len(lines) > 1:
        painted(lines[1], x, y - 0.12, 3.6, 0.23, z)


def strip(lines, wide, tone, z):
    """Painted bands, each in one piece with mitred corners."""
    for n, line in enumerate(lines):
        loop = line[0] == line[-1]
        points = [p for i, p in enumerate(line) if not i or math.dist(p, line[i - 1]) > 1e-4]
        verts = []
        for i, p in enumerate(points):
            a = points[i - 1] if i else points[-2] if loop else None
            b = points[i + 1] if i + 1 < len(points) else points[1] if loop else None
            ways = [((q[0] - o[0]) / math.dist(o, q), (q[1] - o[1]) / math.dist(o, q)) for o, q in ((a, p), (p, b)) if o and q]
            x, y = sum(w[0] for w in ways), sum(w[1] for w in ways)
            long = math.hypot(x, y)
            x, y = x / long, y / long
            far = wide / 2 / max(0.3, x * ways[0][0] + y * ways[0][1])
            verts += [(p[0] - y * far, p[1] + x * far, 0), (p[0] + y * far, p[1] - x * far, 0)]
        faces = [(k * 2, k * 2 + 1, k * 2 + 3, k * 2 + 2) for k in range(len(points) - 1)]
        base.mesh(("band", wide, n, line[0], line[-1]), verts, faces, tone, 0, loc=(0, 0, z + n * 0.00005))


def ways():
    """The robots' lane in crane yellow, the walkways between thin white lines, and a crossing wherever they meet."""
    white = plain("#EDE9DD", 0.6)
    deep = paint.floor(True)
    box((EDGE - WEST, LONG - F.START, 0.0008), ((EDGE + WEST) / 2, (LONG + F.START) / 2, 0), deep, bevel=0)
    box((F.EAST - EDGE, LONG - BACK, 0.0008), ((F.EAST + EDGE) / 2, (LONG + BACK) / 2, 0), deep, bevel=0)
    strip(F.WALKS, F.WALK, white, 0.0010), strip(F.PATHS, F.PATH, white, 0.0010)
    strip(F.WALKS, F.WALK - 0.12, plain("#B9B6AE", 0.45), 0.0020), strip(F.PATHS, F.PATH - 0.12, plain("#B9B6AE", 0.45), 0.0020)
    strip(F.LANES, F.LANE, plain("#D08A0C", 0.7), 0.0030), strip(F.LANES, F.LANE - 0.22, plain("#47524F", 0.7), 0.0040)
    for x, y, way in F.crossings():
        wide = F.wide(x, y)
        with at(x, y, 0.0050, way):
            box((F.LANE + 0.7, wide, 0.0006), (0, 0, 0), plain("#5F6663", 0.5), bevel=0)
            for k in range(6):
                box((0.17, wide - 0.06, 0.0012), ((k - 2.5) * 0.31, 0, 0), white, bevel=0)


def soft(shape, high, material, z=0.0, less=0.0):
    """A flat piece with round corners: a rug, or the hub's wood platform."""
    w, d, r = (v - less for v in shape)
    ring = F.soft((w, d, r))
    n = len(ring)
    verts = [(*p, 0) for p in ring] + [(*p, high) for p in ring]
    faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    return base.mesh(("soft", round(w, 3), round(d, 3), round(high, 4)), verts, faces, material, 0, loc=(0, 0, z))


def tint(color, onto, share):
    a, b = ([int(c[i: i + 2], 16) for i in (1, 3, 5)] for c in (color, onto))
    return "#%02X%02X%02X" % tuple(round(q + (p - q) * share) for p, q in zip(a, b))


def rug(color, share=0.42):
    """A woven rug in the department's own colour, calmed by wool; no outline (the owner's words, 24 December)."""
    soft(F.RUG, FLAT - 0.001, cloth(tint(color, "#C3BBAC", share), 160.0, 0.22))


def floor(zone):
    x, y = cell(*ZONES[zone][0])
    accent = ACCENT[ZONES[zone][1]]
    with at(x, y):
        rug(accent)
    title(zone, x, y - F.RADIUS * math.sqrt(3) / 2 + 0.58, sign=(x - 4.0, y - 1.7, 58 if zone == "people" else -38, accent))


def spare():
    """Empty on purpose: a dashed outline where the crane lowers the next desks."""
    x, y = cell(*ZONES["spare"][0])
    ring = F.soft(F.RUG, x, y, 3)
    line = plain("#EDE9DD", 0.6)
    for a, b in zip(ring, ring[1:] + ring[:1]):
        many = max(1, round(math.dist(a, b) / 1.05))
        for k in range(many):
            t = (k + 0.5) / many
            with at(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, 0, math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))):
                box((min(0.6, math.dist(a, b) * 0.55), 0.07, 0.003), (0, 0, 0), line, bevel=0)
    title("spare", x, y - F.RADIUS * math.sqrt(3) / 2 + 0.58, z=0.004, sign=(x - 3.6, y - 1.6, -38, "#5B5E62"))


# ---- Desks

def dock(accent, lit=False):
    both.dock(accent)
    if lit:
        with at(0, -0.4):
            ring_light()


def ring_light():
    """A pad that is charging glows softly."""
    cyl(0.375, 0.0095, (0, 0, 0), glow("#FFC98A", 1.5), sides=48), cyl(0.315, 0.0105, (0, 0, 0), plain("#3A3D40", 0.55), sides=48)
    for s in (-1, 1):
        box((0.05, 0.2, 0.003), (s * 0.09, 0, 0.0105), glow("#FFC98A", 2.0), bevel=0)


def place(zone, role, seed, pick, stands=False):
    """A desk for whoever has it: a chair for a person, a dock for a robot, and nothing at a free one."""
    if not role:
        return
    dept = ZONES[zone][1]
    accent, kind = ACCENT[dept], WORK[dept]
    spot, doing = F.where(role, look(role), NIGHT[0])
    here = spot == "desk"
    docked = F.fixture(look(role)) == "dock"
    power = (0.75 if NIGHT[0] else 1.0) if here else 0.0
    lift = RAISE if stands else 0.0
    with at(0, 0, 0.74 + lift):
        with at(0.62, 0.32):  # everyone's own plant
            T.bush(seed % 3, 0.24, ("#B5694C", "#2A2B2D", "#E9E0CC")[seed % 3])
        if dept == "Engineering":  # two screens each
            for k, s in enumerate((-1, 1)):
                with at(s * 0.32, 0.36, 0, -s * 9):
                    screen(("code", "terminal")[k], seed + k, power)
        else:
            with at(0, 0.36):
                screen(kind if pick.random() < 0.7 else "doc", seed, power)
        if docked:
            box((0.36, 0.12, 0.012), (0, 0.14, 0), plain("#D9D9D6", 0.5), bevel=0.005)
        else:
            T.clutter(seed * 7 + 3, accent)
    if NIGHT[0] and here:
        with at(-0.62, 0.3, 0.74 + lift, -30):
            T.desklamp(True)
        lamp("SPOT", (0, 0.1, 2.3), 46, "#FFC588", 0.25, 80)
    if docked:
        dock(accent)
        if here:
            with at(0, -0.4, 0.006):
                someone(role, "stuck" if doing == "stuck" else "rest" if doing == "ask" else "type", state=doing, docked=True)
        return
    if stands:  # a stool to lean on, beside whoever stands there
        with at(0.72, -0.3):
            T.stool()
        if here:
            with at(0, -0.36):
                someone(role, "stand_type")
        return
    with at(0, -0.36 if here else -0.12, 0, pick.uniform(-5, 5) if here else pick.uniform(-22, 22)):
        T.chair()
        if here:
            with at(0, 0.02):
                someone(role, "type" if doing == "ask" else doing, "mug" if doing == "lean" else "headphones" if role == "customer_support" else None)
                if doing in ("ask", "stuck"):  # a robot shows this on its face
                    MARKS.append(({"ask": "waiting"}.get(doing, doing), tuple(base.here(0, 0.1, 1.72))))


def highdesk():
    """A standing desk: the same oak top, raised, on a slim steel frame."""
    long, deep = F.DESK
    box((long, deep, 0.045), (0, 0, 0.695 + RAISE), T.timber(), bevel=0.006, segments=3)
    for x in (-long / 2 + 0.25, long / 2 - 0.25):
        box((0.09, 0.09, 0.69 + RAISE), (x, 0, 0), T.steel()), box((0.07, deep - 0.3, 0.04), (x, 0, 0), T.steel()), box((0.05, deep - 0.16, 0.05), (x, 0, 0.64 + RAISE), T.steel())


RAISE = 0.34


def pods(zone, seed, name=None):
    """Two pods of four, side by side. Each is two desks that meet at an angle: everyone can turn to everyone."""
    pick = random.Random(seed)
    for k, (px, py, ways) in enumerate(F.PODS):
        with at(px, py):
            hexagon(0.62, 0.05, T.timber(), 0.69)
            cyl(0.05, 0.69, (0, 0, 0), T.steel())
            with at(0, 0, 0.74):
                T.bush((seed + k) % 3, 0.55, "#2A2B2D" if (seed + k) % 2 else "#B5694C")
            for arm, way in enumerate(ways):
                with at(0, 0, 0, way), at(F.REACH, 0):
                    highdesk() if (name or zone, k * 2 + arm) in F.STANDING else T.table(1, F.DESK[1], long=F.DESK[0])
    x, y = cell(*ZONES[zone][0])
    for seat, role in enumerate(SEATS.get(zone, ())):
        a, b, turn = desk(zone, seat)
        with at(a - x, b - y, 0, turn):
            place(zone, role, seed * 10 + seat, pick, (zone, seat // 2) in F.STANDING)


# ---- What makes each zone its own. Three spots a floor: the back edge, and the two corners between the desks

def servers(n, tall=1.55):
    for i in range(n):
        with at((i - (n - 1) / 2) * 0.62, 0):
            box((0.58, 0.62, tall), (0, 0, 0), plain("#26282A", 0.4), bevel=0.012)
            for k in range(int(tall / 0.17) - 1):
                box((0.5, 0.02, 0.12), (0, -0.31, 0.1 + k * 0.17), plain("#3A3D40", 0.35, 0.4), bevel=0.004)
                for q in range(3):
                    box((0.014, 0.006, 0.014), (0.14 + q * 0.03, -0.322, 0.155 + k * 0.17), glow(("#CFE6C8", "#CFE0F0", "#CFE6C8")[(i + k + q) % 3], 3.0), bevel=0)


def booth(accent):
    """A small phone booth: oak and felt, glass in front."""
    box((0.98, 0.9, 0.06), (0, 0, 0), oak()), box((0.98, 0.9, 0.07), (0, 0, 2.08), T.timber(), bevel=0.01)
    for s in (-1, 1):
        box((0.06, 0.9, 2.02), (s * 0.46, 0, 0.06), T.timber("z"), bevel=0.006), box((0.02, 0.8, 1.9), (s * 0.42, 0, 0.1), cloth(accent, 160.0, 0.15), bevel=0)
    box((0.9, 0.06, 2.02), (0, 0.42, 0.06), cloth(accent, 160.0, 0.15), bevel=0)
    box((0.8, 0.3, 0.04), (0, 0.24, 1.02), T.timber()), "doors" in APART or box((0.88, 0.012, 1.98), (0, -0.43, 0.08), glass(mirror=0.9), bevel=0)
    box((0.5, 0.05, 0.02), (0, 0.1, 2.05), glow("#FFE2BF", 5.0 if not NIGHT[0] else 0.4), bevel=0)


def leaderboard(accent):
    both.board("doc", 2.2)
    with at(0, -0.075, 0.53):
        box((1.8, 0.02, 1.0), (0, 0, 0), plain("#F7F6F3", 0.6), bevel=0)
        for i, w in enumerate((1.25, 1.02, 0.8, 0.55, 0.4)):
            box((0.1, 0.012, 0.1), (-0.76, -0.014, 0.82 - i * 0.185), plain(("#C8962E", "#A9ABAD", "#B5694C", "#8D8E90", "#8D8E90")[i], 0.5), bevel=0)
            box((w, 0.012, 0.09), (-0.62 + w / 2, -0.014, 0.825 - i * 0.185), plain(accent, 0.6), bevel=0)


def kit(zone, accent):
    for i, (what, x, y, turn, half, _) in enumerate(F.KIT[zone]):
        with at(x, y, 0, turn):
            if what == "plant":
                T.palm((len(zone) + i) % 3, 2.3)
            elif what.startswith("racks"):
                servers(int(what[-1]), 1.2)
            elif what == "shelf":
                T.cubbies(4, 3, 5 + len(zone))
            elif what == "booth":
                booth(accent)
            elif what == "leaders":
                leaderboard(accent)
            elif what == "welcome":  # the welcome desk, on the side of the door
                with at(0, 0, 0, 180):
                    box((1.7, 0.5, 1.0), (0, 0, 0), T.timber("z"), bevel=0.01), box((1.8, 0.6, 0.04), (0, 0, 1.0), T.timber(), bevel=0.006)
                    box((1.72, 0.012, 0.16), (0, 0.256, 0.7), plain(accent, 0.6), bevel=0)
                    with at(-0.45, 0, 1.04):
                        T.bush(1, 0.3, "#B5694C")
            else:
                both.board(what) if half > 1 else both.board(what, 1.4)


def department(zone):
    x, y = cell(*ZONES[zone][0])
    floor(zone)
    with at(x, y, FLAT):
        pods(zone, int(x * 3 + y * 2) % 50 + 3)
        kit(zone, ACCENT[ZONES[zone][1]])
    BADGES[zone] = ((*F.badge(zone), 0.4), 0, 0)


# ---- The hub, the lounge and the charging dock

def boards():
    """The hub's three screens: the Task board, Activity and Usage."""
    high = 0.12
    for i, (kind, name) in enumerate((("board", "TASK BOARD"), ("activity", "ACTIVITY"), ("usage", "USAGE"))):
        with at(*F.SCREENS[i][:2], high, F.SCREENS[i][2]):
            for sx in (-0.55, 0.55):
                bar((sx, 0.05, 0.03), (sx, 0.05, 0.55), 0.025, black(), 4), box((0.06, 0.6, 0.035), (sx, 0.05, 0), black())
            box((2.2, 0.06, 1.34), (0, 0, 0.5), plain("#1B1C1E", 0.35), bevel=0.012)
            with at(0, -0.032, 0.54):
                T.panel(2.12, 1.25, kind, 0, 0.8 if NIGHT[0] else 1.15)
            write(name, 0.115, plain("#1E1A1D", 0.6), (-0.94, -0.036, 1.58), centre=False)


def hub():
    """A low platform with a ramp on the side of the door and one on the other. Both leaders are people by default; a dock
    only stands at their desk for a robot."""
    x, y = F.HUB
    high, r = 0.12, F.PLATFORM[0]
    accent = ACCENT["Leadership"]
    with at(x, y):
        soft(F.PLATFORM, high - 0.02, black(), 0, -0.02), soft(F.PLATFORM, 0.024, oak(), high - 0.024)
        for turn in (0, 180):
            with at(0, 0, 0, turn):  # it starts on the platform and wraps its corner
                far, wide = r + F.RAMP, 1.6
                verts = [(r - 0.45, -wide / 2, high + 0.001), (r - 0.45, wide / 2, high + 0.001), (r, wide / 2, high + 0.001), (r, -wide / 2, high + 0.001), (far, -wide / 2, 0.004), (far, wide / 2, 0.004),
                         (r - 0.45, -wide / 2, 0), (r, -wide / 2, 0), (far, -wide / 2, 0), (r - 0.45, wide / 2, 0), (r, wide / 2, 0), (far, wide / 2, 0)]
                base.mesh(("corner ramp",), verts, [(0, 3, 2, 1), (3, 4, 5, 2), (0, 6, 7, 3), (3, 7, 8, 4), (1, 2, 10, 9), (2, 5, 11, 10)], paint.wood("#A98257", "#86633F", "y"), 0)
                for k in range(6):
                    t = (k + 0.5) / 6
                    bar((far - F.RAMP * t, -wide / 2 + 0.08, high * t + 0.004), (far - F.RAMP * t, wide / 2 - 0.08, high * t + 0.004), 0.005, black(), 4)
        with at(0, 0.12, high):
            T.table(2, 1.05, long=3.9)
            for i, sx in enumerate((-0.95, 0.95)):
                role = SEATS["hub"][i]
                here = F.where(role, look(role), NIGHT[0])[0] == "desk"
                with at(sx, 0.47, 0.74, 180):
                    with at(0, 0.3):
                        screen("doc", 90 + i, 0.8)
                    T.clutter(50 + i, accent)
                with at(sx, 0.9, 0, 180):
                    T.chair("#5A4636")
                    if here:
                        someone(role, ("type", "listen")[i])
        boards()
        for s in (-1, 1):
            with at(s * 3.4, 1.5, high):
                T.paddle(1, accent if s < 0 else "#B5694C")
    title("hub", x, y - r * math.sqrt(3) / 2 + 0.55, 3.4, 0.42, high + 0.003, sign=(x - 3.2, y - 2.2, -38, accent))
    BADGES["hub"] = ((*F.badge("hub"), 0.4), 0, 0)


def lounge():
    x, y = cell(*ZONES["lounge"][0])
    with at(x, y):
        rug("#B9694A", 0.22)
        for turn, units in F.SOFAS:
            with at(0, 0, FLAT, turn - 90), at(0, F.SOFA_OUT, 0, 180):
                T.sofa(units)
                for sx, c in ((-units * 0.46 + 0.16, "#C8962E"), (units * 0.46 - 0.16, "#EFECE5")):
                    with at(sx, 0.02, 0.44, 40 * (1 if sx > 0 else -1)):
                        T.cushion(c, 0.42)
                if turn == 90 and not NIGHT[0]:
                    with at(0.0, 0.04):
                        someone("ux_researcher", "sofa", "tablet")
        for turn in F.ARMCHAIRS:
            with at(0, 0, FLAT, turn - 90), at(0, F.ARMCHAIR_OUT, 0, 180):
                T.armchair("#C99A5B" if turn < 90 else "#7C8288")
        with at(0, 0.1, FLAT):
            T.lowtable(0.7), box((0.26, 0.19, 0.025), (-0.15, -0.1, 0.34), plain("#C8962E", 0.7), rot=(0, 0, 30)), cyl(0.04, 0.09, (0.2, 0.1, 0.34), plain("#F0EEE9", 0.4))
        for px, py in ((1.15, 0.8), (0.2, -1.5)):
            with at(px, py, FLAT):
                T.pouf()
        for k, (turn, far) in enumerate(F.GREENS):  # plants, a soft divider towards Engineering
            with at(*F.turned(far, 0, turn), FLAT):
                T.paddle(k % 3) if k % 2 else T.palm(k % 3, 1.9)
        with at(-1.15, 0.75, FLAT, 60, 0.95 * (1.15 if CUT[0] else 1)):
            dog(nap=True)
    title("lounge", x, y - F.RADIUS * math.sqrt(3) / 2 + 0.8, 2.4, 0.4, sign=(x - 3.4, y - 2.3, -38, "#A85A3D"))


def charging():
    """A low rail with a place on both sides for every robot. Pads under parked robots glow after dark."""
    x0, y0, x1, y1 = PLACES["charging"]
    pitch, n = F.PITCH, F.PADS
    with at((x0 + x1) / 2, (y0 + y1) / 2):
        long = pitch * n
        box((long, 2.7, 0.003), (0, 0, 0.0036), plain("#C9952A", 0.55), bevel=0), box((long - 0.12, 2.58, 0.004), (0, 0, 0.0036), plain("#5D6B66", 0.5), bevel=0)
        box((long - 0.1, 0.12, 0.1), (0, 0, 0), black()), box((long - 0.1, 0.1, 0.34), (0, 0, 0.36), green(), bevel=0.012), box((long - 0.04, 0.16, 0.035), (0, 0, 0.7), oak(), bevel=0.006)
        for i in range(n + 1):
            box((0.05, 0.08, 0.7), ((i - n / 2) * pitch * 0.985, 0, 0), black())
        robots = [r for r in team.TEAM if look(r) == "toolbot"]
        spots = {}  # the near side first, so the overview sees their faces
        for role in robots:
            if F.where(role, "toolbot", NIGHT[0])[0] == "charging":
                spots[(len(spots) * 2 if len(spots) < n else (len(spots) - n) * 2 + 1) if NIGHT[0] else 10 + len(spots) * 2] = role
        for i in range(2 * n):
            far = i % 2
            with at((i // 2 - (n - 1) / 2) * pitch, 0, 0.007, 0 if far else 180), at(0, 0.62):
                pad("#C9B27A", 0.3)
                box((0.1, 0.03, 0.12), (0, -0.56, 0.42), plain("#B98F4A", 0.3, 0.8), bevel=0.004)
                if i in spots:
                    if NIGHT[0]:
                        with at(0, 0, 0, 0, 0.98):
                            ring_light()
                        lamp("POINT", (0, 0.3, 0.12), 1.3, "#FFC07A", 0.12)
                    with at(0, 0, 0.006, 0, 0.88 if CUT[0] else 0.96):
                        someone(spots[i], "rest", state="asleep")
        if NIGHT[0]:
            for s in (-1, 1):
                lamp("AREA", (s * 1.8, -0.2, 3.4), 22, "#FFD0A0", spread=(3, 1.2))
    TITLES.append("charging")


def care():
    """Where robots are looked after, next to their dock: a workbench with tools, spare wheels and a stand."""
    x0, y0, x1, y1 = PLACES["care"]
    TITLES.append("care")
    with at((x0 + x1) / 2, (y0 + y1) / 2):
        w, d = x1 - x0, y1 - y0
        box((w, d, 0.003), (0, 0, 0.0036), plain("#C9952A", 0.55), bevel=0), box((w - 0.12, d - 0.12, 0.004), (0, 0, 0.0036), plain("#5D6B66", 0.5), bevel=0)
        with at(0, 0.45):
            box((1.7, 0.6, 0.05), (0, 0, 0.86), T.timber(), bevel=0.006), box((1.6, 0.5, 0.04), (0, 0, 0.3), T.timber(), bevel=0)
            for sx in (-0.78, 0.78):
                box((0.06, 0.5, 0.86), (sx, 0, 0), T.steel())
            box((1.7, 0.03, 0.62), (0, 0.29, 0.95), green(), bevel=0.004)
            for k, (long, tone) in enumerate(((0.3, "#C8962E"), (0.22, "#B9BABC"), (0.34, "#B5694C"), (0.18, "#B9BABC"), (0.26, "#C8962E"))):
                box((0.045, 0.02, long), (-0.6 + k * 0.3, 0.265, 1.48 - long), plain(tone, 0.4), bevel=0.004)
            box((0.42, 0.26, 0.18), (-0.5, -0.02, 0.91), plain("#A24F36", 0.6), bevel=0.012), cyl(0.09, 0.05, (0.35, -0.05, 0.91), plain("#26282A", 0.6)), cyl(0.09, 0.05, (0.52, 0.05, 0.91), plain("#26282A", 0.6))
        with at(-0.55, -0.4, 0.007):
            pad("#C9B27A", 0.3)
        with at(0.6, -0.4, 0.007):
            T.stool()


def shelf():
    """The outbox: an oak shelf, two rows of six places, on top, where the overview sees them, and below. It faces +y."""
    x0, y0, x1, y1 = PLACES["outbox"]
    w, d = y1 - y0, x1 - x0
    for z in (0.32, 0.86, 1.4):
        box((w, d, 0.04), (0, 0, z), T.timber(), bevel=0.006)
    for k in range(4):
        box((0.04, d, 1.4), (-w / 2 + 0.02 + k * (w - 0.04) / 3, 0, 0.04), T.timber("z"), bevel=0)
    box((w, 0.02, 1.1), (0, -d / 2 + 0.01, 0.32), T.timber(), bevel=0)
    with at(0, d / 2 + 0.005, 1.17):  # hangs under the top's front edge
        box((1.5, 0.04, 0.24), (0, 0, 0), plain("#41574C", 0.55), bevel=0.006), write("OUTBOX", 0.16, plain("#F6F3EC", 0.6), (0, 0.024, 0.04), rot=(90, 0, 180), bold=0.55)


def parcel():
    box((0.42, 0.32, 0.26), (0, 0, 0), plain("#B98F63", 0.85), bevel=0.01), box((0.426, 0.05, 0.266), (0, 0, -0.002), plain("#E9E0CC", 0.8), bevel=0)
    box((0.16, 0.004, 0.1), (0.08, 0.163, 0.09), plain("#F8F5EC", 0.8), bevel=0)


def outbox():
    x0, y0, x1, y1 = PLACES["outbox"]
    TITLES.append("outbox")
    with at((x0 + x1) / 2, (y0 + y1) / 2, 0, -90):
        shelf()
        for k in range(3):  # what waits for the owner in the pictures
            with at((k - 2.5) * (y1 - y0) / 6, 0, 1.44):
                parcel()


# ---- The door and the unpacking spot

def door():
    with swapped(hive, DOOR=6.5):
        hive.door()
    with at(WEST + 1.6, 2.8, 0.0045):
        box((1.7, 2.3, 0.004), (0, 0, 0), plain("#5A4636", 0.95), bevel=0), box((1.5, 2.1, 0.005), (0, 0, 0), cloth("#A08A68", 90.0, 0.35), bevel=0)
        write("WELCOME", 0.27, plain("#2D3130", 0.8), (0.0, 0, 0.007), rot=(0, 0, 90), bold=0.6)
    TITLES.append("door")
    if not NIGHT[0]:
        role, _ = F.NEW["human"]
        with at(WEST + 3.4, 2.6, 0.013, -72):  # a temporary hire walks in
            figure(role, "walk")


def unpacking():
    """A crate bay with a small ramp. The crate's front folds down and becomes the ramp."""
    x0, y0, x1, y1 = PLACES["unpacking"]
    ply, edge = paint.wood("#CDB48C", "#B1946A"), paint.wood("#B1946A", "#927650", "z")
    with at((x0 + x1) / 2, (y0 + y1) / 2):
        w, d = x1 - x0, y1 - y0
        box((w, d, 0.003), (0, 0, 0.0036), plain(ACCENT["People & admin"], 0.6), bevel=0), box((w - 0.16, d - 0.16, 0.004), (0, 0, 0.0036), plain("#A9A69F", 0.5), bevel=0)
        with at(-0.55, 0.55, 0.008, 38):  # opens towards the door and People and admin
            box((1.25, 1.15, 0.12), (0, 0, 0), edge, bevel=0.004)  # the pallet
            if not NIGHT[0]:
                for s in (-1, 1):
                    box((0.03, 1.1, 1.62), (s * 0.59, 0, 0.12), ply)
                    for y in (-0.5, 0.5):
                        box((0.05, 0.1, 1.62), (s * 0.62, y, 0.12), edge)
                box((1.18, 0.03, 1.62), (0, 0.54, 0.12), ply)
                for z in (0.2, 0.92, 1.6):
                    box((1.24, 0.05, 0.1), (0, 0.57, z), edge)
                verts = [(-0.58, -2.0, 0.004), (0.58, -2.0, 0.004), (0.58, -0.56, 0.12), (-0.58, -0.56, 0.12)]
                base.mesh(("crate ramp",), verts, [(0, 1, 2, 3)], ply, 0)
                for k in range(6):
                    t = (k + 0.5) / 6
                    bar((-0.52, -2.0 + 1.44 * t, 0.008 + 0.116 * t), (0.52, -2.0 + 1.44 * t, 0.008 + 0.116 * t), 0.006, edge, 4)
                pick = random.Random(3)  # paper wool
                for _ in range(26):
                    a = pick.uniform(0, math.tau)
                    base.ball(pick.uniform(0.04, 0.085), (0.42 * math.cos(a), 0.05 + 0.4 * math.sin(a), 0.14), plain("#EDE4CF", 0.9), (1.2, 0.8, 0.5), (0, 0, pick.uniform(0, 180)))
                with at(0, -0.12, 0.125, 180):
                    figure(F.NEW["toolbot"][0], "up", state="happy", new=True)
        for x, y, turn, up in ((0.95, 0.92, 8, 0), (0.95, 0.92, -14, 0.585)):
            with at(x, y, 0.008 + up, turn, 0.8 if up else 0.92):
                T.crate()
    TITLES.append("unpacking")
    if not NIGHT[0]:
        with at(x1 + 0.3, y1 - 1.1, 0.009, 80):
            someone("hr_recruiter", "talk")


# ---- Under the galleries and on them

def fascia(name, x):
    TITLES.append(name.lower())
    with at(x, BACK - 0.03, DECK - 0.36):
        write(name, 0.27, plain("#F1EDE2", 0.6), (0, -0.09, 0.05), bold=0.55)


def bar_counter(x, y, turn=0):
    with swapped(hall, someone=lambda *a, **k: None, board=lambda *a, **k: None):
        moved(hall.coffee, 3.9, 40.6, turn, x, y)


def under():
    bar_counter(17.0, BACK + 0.6)
    fascia("COFFEE", 17.0)
    if not NIGHT[0]:
        with at(14.7, BACK - 0.55, 0, 200):
            someone("sales_representative", "mug", "mug")
    TITLES.append("kitchen")  # a second coffee corner, on the other side of the hall
    bar_counter(-16.9, 18.9, 90)
    with at(EDGE + 0.03, 18.9, DECK - 0.36, 90):
        write("KITCHEN", 0.27, plain("#F1EDE2", 0.6), (0, -0.09, 0.05), bold=0.55)
    fascia("LIBRARY", -8.0)
    for k, x in enumerate((-9.7, -6.3)):
        with at(x, BACK + 2.4):
            T.cubbies(9, 6, 3 + k)
    box((6.0, 2.2, 0.004), (-8.0, BACK + 1.15, 0), cloth("#C9BBA3", 160.0, 0.2), bevel=0)
    for x, t in ((-9.6, -150), (-6.4, 150)):
        with at(x, BACK + 1.1, 0.004, t):
            T.armchair("#7C8288" if x < -8 else "#8E7A5E")
    with at(-8.0, BACK + 1.0, 0.004):
        T.lowtable(0.36, 0.42)
    if not NIGHT[0]:
        with at(-11.4, BACK + 0.5, 0.004, -70):
            someone("brand_designer", "walk")
    box((F.EAST + 1.0, 0.12, DECK - 0.4), ((F.EAST - 1.0) / 2, BACK + 3.35, 0), plain("#F0EEE9", 0.6), bevel=0)
    for x, y in F.BOOTHS:
        with at(x, y, 0, 90):
            booth("#5D6B66")
    for k, (x, y) in enumerate(F.PLANTS):
        with at(x, y):
            T.palm(k % 3, 2.9)  # few, and as tall as a person can reach
    for x, y, turn in F.BENCHES:
        with at(x, y, 0, turn):
            longbench()
    if "server" not in APART:
        x0, y0, x1, y1 = PLACES["server"]
        for y in (y0 + 1.0, y0 + 2.4, y1 - 2.4, y1 - 1.0):
            with at((x0 + x1) / 2, y, 0, 90):
                servers(2, 2.0)


def longbench():
    """A bench of one thick oak plank on two steel legs, with a wool pad."""
    box((1.9, 0.44, 0.07), (0, 0, 0.38), T.timber(), bevel=0.012)
    for sx in (-0.75, 0.75):
        box((0.06, 0.4, 0.38), (sx, 0, 0), black(), bevel=0)
    box((1.1, 0.4, 0.05), (-0.3, 0, 0.45), cloth("#6E8C86", 160.0, 0.2), bevel=0.02)


def reception():
    """By the HQ door, part of People & admin (owner change 22): a large rug, an oak desk that faces whoever comes in, and
    a lit wall behind it."""
    x0, y0, x1, y1 = PLACES["reception"]
    w, d = x1 - x0, y1 - y0
    soft((w / 2, d / 2, 0.9), FLAT - 0.001, cloth(tint(ACCENT["People & admin"], "#C3BBAC", 0.5), 160.0, 0.22))
    with at(-7.0, 0.1):  # and a welcome rug where people come in
        soft((2.9, 1.7, 0.8), FLAT - 0.001, cloth("#6E8C86", 160.0, 0.22)), soft((2.55, 1.35, 0.6), FLAT + 0.002, cloth("#B3AB9B", 160.0, 0.3))
    with at(-0.5, 0, FLAT, -90):  # its front looks at the door
        box((2.6, 0.7, 1.02), (0, 0, 0), T.timber("z"), bevel=0.02), box((2.75, 0.85, 0.05), (0, 0, 1.02), T.timber(), bevel=0.012)
        box((2.3, 0.02, 0.05), (0, -0.36, 0.12), glow("#FFD9A6", 2.6), bevel=0)
        with at(0.75, 0.02, 1.07):
            T.bush(1, 0.42, "#E9E0CC")
    with at(1.5, 0, FLAT, -90):
        box((3.2, 0.16, 2.9), (0, 0.08, 0), T.timber("z"), bevel=0.012)
        for s in (-1, 1):
            box((0.05, 0.04, 2.7), (s * 1.5, -0.02, 0.1), glow("#FFD9A6", 2.6), bevel=0)
        write("HQ", 0.95, glow("#FFF1D8", 3.2), (0, -0.03, 1.45), bold=0.62)


APART = set()  # what the app builds as a piece of its own


def huddle():
    T.lowtable(0.55, 0.7)
    for k in range(4):
        with at(0, 0, 0, 45 + k * 90), at(0, -1.0):
            T.chair("#5B5E62") if k != 1 else pad("#33415C", 0.32)


def meeting():
    """One long table for ten: chairs on one side, docks on the other, elbow room for all, and the decision on the screen."""
    T.table(3, 1.2, long=F.MEETING * F.MEETING_PITCH + 0.2)
    people, robots = iter(("strategy", "legal_assistant")), iter(("financial_analyst", "seo_specialist"))
    for i in range(F.MEETING):
        x = (i - (F.MEETING - 1) / 2) * F.MEETING_PITCH
        with at(x, -0.95):
            T.chair("#5B5E62")
            role = next(people, None) if i in (1, 2) and not NIGHT[0] else None
            if role:
                someone(role, "listen")
        with at(-x, 1.0, 0.002, 180):
            pad("#33415C", 0.32)
            role = next(robots, None) if i in (1, 2) and not NIGHT[0] else None
            if role:
                someone(role, "type", state="work", docked=True)
    with at(-F.MEETING_SCREEN, 0, 0, 90):
        box((1.9, 0.05, 1.1), (0, 0, 0.95), plain("#1B1C1E", 0.35))
        for s in (-1, 1):
            box((0.05, 0.05, 0.95), (s * 0.6, 0, 0), black())
        with at(0, -0.03, 0.99):
            T.panel(1.84, 1.02, "doc", 7, 0.0 if NIGHT[0] else 0.9)


def upstairs():
    x0, y0, x1, y1 = PLACES["meeting"]
    hive.room("MEETING", x0, x1, y0, y1, "s", meeting, 0)
    x0, y0, x1, y1 = PLACES["training"]
    hive.room("TRAINING", x0, x1, y0, y1, "e", both.training, 0)
    x0, y0, x1, y1 = PLACES["huddle"]
    hive.room("HUDDLE", x0, x0 + 2.9, y0, y1, "s", huddle, 0), hive.room("", x1 - 2.9, x1, y0, y1, "s", huddle, 0)
    x0, y0, x1, y1 = PLACES["focus"]
    for k in range(3):
        with at(x0 + 0.5 + k * 1.0, (y0 + y1) / 2, DECK):
            booth("#5D6B66")
    with at((x0 + x1) / 2, y0 + 0.2, DECK + 2.17):
        box((1.7, 0.04, 0.42), (0, 0, 0), plain("#33415C", 0.6), bevel=0.004), write("FOCUS", 0.25, plain("#F6F3EC", 0.6), (0, -0.025, 0.08), bold=0.5)
    TITLES.extend(p for p in F.UPSTAIRS if p not in F.ADDED)
    for x, y in F.NOOKS:
        with at(x, y, DECK):
            box((3.2, 2.2, 0.004), (0, 0, 0), cloth("#C9C3B6", 160.0, 0.2), bevel=0)
            for a, t in ((-0.75, -60), (0.75, 60)):
                with at(a, 0.2, 0, t):
                    T.armchair("#7C8288" if y < 40 else "#8E7A5E")
            T.lowtable(0.32, 0.42)
    for i, (x, y) in enumerate(F.DECK_PLANTS):
        with at(x, y, DECK):
            T.palm(i % 3, 2.0) if i % 2 else T.paddle(i % 3)


def lift():
    """At the far gallery, between the lounge's tree and the meeting room: in from the hall, out at the meeting room's door."""
    x0, y0, x1, y1 = PLACES["lift"]

    def bot(role, *a, **k):
        someone(role, "rest", state="work")
    with at((x0 + x1) / 2, (y0 + y1) / 2, 0, 90), swapped(both, LIFT=(0, 0), CAGE=1.1, lowsign=lambda *a: None, bot=bot):
        both.lift()


def landing():
    """The stair's head meets the far gallery."""
    x, y = F.STAIR
    box((2.2, BACK - y - 1.7, 0.07), (x + 1.05, (y + 1.8 + BACK) / 2, DECK - 0.07), plain("#1F2123", 0.36, 0.35), bevel=0)
    hive.rail((x + 2.15, y + 1.8, DECK), (x + 2.15, BACK, DECK)), hive.rail((x + 0.1, y + 1.8, DECK), (x + 2.15, y + 1.8, DECK))


def gallery():
    rail, start = hive.rail, F.START
    lift_at, head = (PLACES["lift"][0] + PLACES["lift"][2]) / 2, F.STAIR[0] + 1.1
    with swapped(hive, rail=lambda *a: None):
        hive.gallery()
    for a, b in (((WEST, start), (EDGE, start)), ((EDGE, start), (EDGE, BACK)), ((EDGE, BACK), (lift_at - 1.1, BACK)),
                 ((lift_at + 1.1, BACK), (head - 1.05, BACK)), ((head + 1.05, BACK), (F.EAST, BACK))):
        rail((*a, DECK), (*b, DECK))


def build(cut, night):
    CUT[0], NIGHT[0] = cut, night
    for kept in (BADGES, MARKS, HERE, WORKING, ASKING, TITLES):
        kept.clear()
    hive.landing = landing
    hive.shell(cut)
    hive.frame(cut)
    hive.crane(cut)
    for x in (EDGE, F.EAST - 0.3):  # the crane's rails reach the entrance end, over the spare bay
        with hidden(cut):
            box((0.16, hive.BAY, 0.3), (x, hive.BAY / 2, hive.RAIL), green(), bevel=0)
    ways()
    gallery()
    hive.staircase()
    lift()
    under()
    upstairs()
    door()
    unpacking()
    lounge()
    hub()
    for zone in SEATS:
        if zone != "hub":
            department(zone)
    spare()
    charging()
    care()
    outbox()
    for zone, (spot, _, _) in list(BADGES.items()):
        BADGES[zone] = (spot, WORKING.get(zone, 0), ASKING.get(zone, 0))
    here = {r for r in team.TEAM if F.where(r, look(r), night)[0] != "home"}
    assert set(HERE) == here, (here - set(HERE), set(HERE) - here)
    assert all(TITLES.count(name) == 1 for name in [*ZONES, *(p for p in PLACES if p != "lift" and p not in F.ADDED)]), TITLES
    print("HERE", len(HERE), "TITLES", len(TITLES))
    with hidden(cut):
        for zone, (spot, _, _) in ZONES.items():
            NIGHT[0] = night and zone in NIGHT_LAMPS
            hive.pendant(*cell(*spot))
    NIGHT[0] = night


DOOR = ((-4.6, 2.9, 2.9), (-16.6, 8.0, 0.7), 24, 0.66)
OVERVIEW = ((7.6, -36.2, 49.6), (-1.0, 26.3, 1.4))
