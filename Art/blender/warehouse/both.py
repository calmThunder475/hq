"""The honeycomb hall for humans and toolbots together (owner change 10): the same building as `hive`, a little longer and
wider, with level floors, painted walkways, ramps, a lift, a chair and a dock at every desk, and a charging bay.
Every permanent employee is here exactly once, in their default look; one temporary hire rolls in at the door."""
import math
import random

import base
import hall
import hive
import paint
import team
import things as T
from base import at, ball, bar, box, cyl, hidden, lamp, mesh, slab
from hall import ACCENT, BADGES, MARKS, NIGHT, WORK
from hive import CELL, DECK, EDGE, WEST, black, green, hexagon, moved, oak, painted
from letters import width, write
from paint import cloth, glass, glow, old, plain, wood
from people import dog
from toolbots import pad

GAP, BAY, EAST = 2.2, 6.8, 15.2
LONG, BACK = BAY * hive.BAYS, 35.4
STEP = CELL * math.sqrt(3) + GAP
FLAT = 0.008                         # everything on the floor is an inlay
DAY = {  # who sits or docks where: (column, row) -> six places, chair and dock in turn on each of the three desks
    (1, 0): [None, None, ("product_manager", "type"), None, None, ("business_analyst", "work")],
    (2, 0): [("brand_designer", "lean"), None, ("ui_ux_designer", "type"), ("content_writer", "work"), None, None],
    (0, 1): [None, ("devops_engineer", "stuck"), ("tech_lead", "type"), ("frontend_developer", "work"), None, ("backend_developer", "ask")],
    (0, 2): [None, ("technical_writer", "think"), None, None, None, ("security_engineer", "work")],
    (2, 1): [None, ("data_engineer", "work"), None, ("ml_engineer", "think"), None, ("data_analyst", "work")],
    (2, 2): [None, None, None, None, None, ("operations_manager", "work")],
    (1, 2): [None, None, ("hr_recruiter", "type"), None, None, None],
    (2, 3): [("customer_support", "listen"), None, ("marketing_manager", "type"), None, None, None],
}
DARK = {  # the night shift: three at work, four humans resting at their desks
    (0, 1): [None, ("qa_engineer", "work"), ("tech_lead", "type"), None, None, ("backend_developer", "work")],
    (2, 3): [None, None, ("marketing_manager", "rest"), None, None, None],
    (2, 2): [None, None, ("strategy", "rest"), None, None, None],
    (1, 2): [None, None, ("executive_assistant", "rest"), None, None, None],
}
NAMES = {(1, 0): "Product", (2, 0): "Design", (0, 1): "Engineering", (0, 2): "Engineering", (2, 1): "Data", (2, 2): "Business",
         (1, 2): "People & admin", (2, 3): "Marketing & sales"}
BOARDS = {(1, 0): "notes", (2, 0): "cork", (0, 2): "terminal", (2, 1): "chart", (2, 2): "doc", (1, 2): "notes", (2, 3): "cork"}
LIT = {(0, 1), (0, 0), (1, 1)}       # the lamps that stay on at night
WORKING, ASKING, _here = {}, {}, []
CLOSE = None                         # set below: the camera at the mixed desk


def setup():
    """The same building with other measures: `hive` reads these when it builds."""
    hive.GAP, hive.BAY, hive.EAST, hive.LONG, hive.BACK, hive.STEP = GAP, BAY, EAST, LONG, BACK, STEP
    hive.COLS = (-5.0, -5.0 + STEP * math.sqrt(3) / 2, -5.0 + STEP * math.sqrt(3))
    hive.MID, hive.WIDE = (WEST + EAST) / 2, EAST - WEST
    x, y = hive.cell(0, 3)
    hive.STAIR = (x - 0.35, y - 0.2)


setup()
LIFT = (EDGE + 1.12, 9.0)


def here(role, state="work"):
    """Everyone is somewhere exactly once; the badges count from this."""
    assert role not in _here, role
    _here.append(role)
    dept = team.TEAM[role][1]
    if state in ("work", "type", "lean", "listen", "think", "ask", "stuck"):
        WORKING[dept] = WORKING.get(dept, 0) + (state not in ("ask", "stuck"))
        ASKING[dept] = ASKING.get(dept, 0) + (state == "ask")


def human(role, pose=None, thing=None, state="idle"):
    here(role, state)
    team.human(role, pose, thing)


def bot(role, state="asleep", pose="rest", counts="idle", docked=False):
    here(role, counts)
    team.bot(role, state, pose, docked=docked)


# ---- Floors, paths and signs

def lowsign(name, accent, turn=0, wide=None):
    """About a metre up: level with a toolbot's face and a seated person's eyes."""
    k = 0.15
    w = wide or width(name.upper(), k) + 0.3
    with at(0, 0, 0, turn):
        box((0.3, 0.07, 0.82), (0, 0, 0), oak(), bevel=0.008), box((0.44, 0.3, 0.014), (0, 0, 0), black())
        box((w, 0.04, 0.3), (0, 0, 0.8), plain(accent, 0.55), bevel=0.008)
        for face in (0, 180):
            with at(0, 0, 0, face):
                write(name.upper(), k, plain("#1E1A1D" if name == "People & admin" else "#F6F3EC", 0.6), (0, -0.023, 0.875), bold=0.55)


def hanging(name, accent):
    """Hangs from the roof over a floor's back left corner, where from above it covers only the path behind."""
    k = 0.34
    w = min(2.7, width(name.upper(), k) + 0.5)
    k = min(k, k * (w - 0.4) / width(name.upper(), k))
    for s in (-1, 1):
        bar((s * (w / 2 - 0.2), 0, 3.1), (s * (w / 2 - 0.2), 0, hive.VALLEY), 0.007, black(), 6)
    box((w, 0.05, 0.56), (0, 0, 2.56), plain(accent, 0.55), bevel=0.01)
    box((w, 0.056, 0.05), (0, 0, 2.56), oak(), bevel=0.004)
    for face in (0, 180):
        with at(0, 0, 0, face):
            write(name.upper(), k, plain("#1E1A1D" if name == "People & admin" else "#F6F3EC", 0.6), (0, -0.032, 2.86 - k / 2), bold=0.55)


def walkways():
    """A painted walkway down the middle of every path, between thin lines."""
    line, lane, half = plain("#EDE9DD", 0.6), plain("#8F9C95", 0.5), STEP / 2
    cells = [(c, r) for c in range(3) for r in range(4 if c != 1 else 3)]
    k = 2 / math.sqrt(3)
    for layer, (inset, high, tone) in enumerate(((0.0, 0.0010, lane), (0.55, 0.0022, line), (0.61, 0.0034, paint.floor()))):
        for c, r in cells:
            with at(*hive.cell(c, r)):
                hexagon((half - inset) * k, high, tone)
    with at(0, 0, 0.0036):
        x0, x1, y = WEST + 0.1, hive.cell(0, 0)[0] - 3.9, 3.5  # from the door
        box((x1 - x0, 1.22, 0.001), ((x0 + x1) / 2, y, 0), line, bevel=0), box((x1 - x0, 1.1, 0.002), ((x0 + x1) / 2, y, 0), lane, bevel=0)
        x = -10.35  # along the coffee bar and the library to the lift
        box((1.22, 24.0, 0.001), (x, 16.0, 0), line, bevel=0), box((1.1, 24.0, 0.002), (x, 16.0, 0), lane, bevel=0)


def floor(name, x, y, accent):
    with at(x, y):
        hexagon(CELL, 0.004, black())
        hexagon(CELL - 0.03, 0.0055, cloth(accent, 160.0, 0.12))
        hexagon(CELL - 0.24, FLAT - 0.001, cloth("#B9B1A2", 160.0, 0.22))
    painted(name, x, y - CELL * math.sqrt(3) / 2 + 0.58, 3.7, 0.44, FLAT + 0.002)


# ---- A desk for either

def screen(kind, seed, power):
    """A monitor on a jointed arm from the middle of the desk, for a chair or a dock."""
    s = plain("#8A8C8F", 0.3, 0.8)
    cyl(0.045, 0.03, (0.3, 0.17, 0), black())
    bar((0.3, 0.17, 0.02), (0.3, 0.17, 0.3), 0.016, s), bar((0.3, 0.17, 0.29), (0.12, 0.2, 0.3), 0.015, s), bar((0.12, 0.2, 0.3), (0, 0.06, 0.32), 0.015, s)
    ball(0.024, (0.3, 0.17, 0.3), black()), ball(0.022, (0.12, 0.2, 0.3), black())
    box((0.62, 0.022, 0.365), (0, 0.03, 0.14), plain("#1B1C1E", 0.35), bevel=0.006)
    with at(0, 0.0182, 0.15):
        T.panel(0.6, 0.345, kind, seed, power)


def dock(accent):
    """A charging pad and a low post under the edge of the desk."""
    with at(0, -0.4):
        pad(accent)
    box((0.16, 0.07, 0.34), (0, 0.13, 0), black(), bevel=0.012)
    box((0.1, 0.02, 0.1), (0, 0.09, 0.16), plain("#B98F4A", 0.3, 0.8), bevel=0.004)


def place(dept, who, docked, seed, pick):
    accent, kind = ACCENT[dept], WORK[dept]
    role, doing = who or (None, None)
    awake = role and doing not in ("rest",)
    with at(0, 0, 0.74):
        with at(0, 0.36):
            screen(kind if pick.random() < 0.7 else "doc", seed, (0.75 if NIGHT[0] else 1.0) if awake else 0.0)
        if not docked:
            T.clutter(seed * 7 + 3, accent)
        else:
            box((0.36, 0.12, 0.012), (0, 0.14, 0), plain("#D9D9D6", 0.5), bevel=0.005)
    if NIGHT[0] and awake:
        with at(-0.42, 0.42, 0.74, -20):
            T.desklamp(True)
    if docked:
        dock(accent)
        if role:
            with at(0, -0.4, 0.006):
                bot(role, doing, "stuck" if doing == "stuck" else "rest" if doing == "ask" else "type", counts=doing, docked=True)
                if doing in ("stuck", "ask"):
                    MARKS.append(({"ask": "waiting"}.get(doing, doing), tuple(base.here(0, 0, 1.9))))
        return
    with at(0, -0.36 if role else -0.12, 0, pick.uniform(-5, 5) if role else pick.uniform(-22, 22)):
        T.chair()
        if role:
            with at(0, 0.02):
                human(role, "listen" if doing == "rest" else doing, "mug" if doing == "lean" else "headphones" if role == "customer_support" else None, "idle" if doing == "rest" else doing)


def star(dept, taken, turn, seed):
    pick = random.Random(seed)
    hexagon(0.62, 0.05, T.timber(), 0.69)
    cyl(0.05, 0.69, (0, 0, 0), T.steel())
    with at(0, 0, 0.74):
        T.bush(seed % 3, 0.55, "#2A2B2D" if seed % 2 else "#B5694C")
    for arm in range(3):
        with at(0, 0, 0, turn + arm * 120), at(1.42, 0):
            T.table(1, 1.45, long=1.75)
            for k, side in enumerate((0, 180)):
                with at(0.1, 0), at(0, 0, 0, side), at(0, -0.7):
                    place(dept, taken[arm * 2 + k], k == 1, seed * 10 + arm * 2 + k, pick)


def board(kind, wide=2.6):
    """The team's own board, with no name on it: the signs carry that. Low enough to see over."""
    for s in (-1, 1):
        box((0.06, 0.06, 1.62), (s * wide / 2, 0, 0), T.timber("z"), bevel=0.006), box((0.09, 0.56, 0.04), (s * wide / 2, 0, 0), black())
    box((wide - 0.06, 0.04, 1.14), (0, 0, 0.44), plain("#B08A5B", 0.9) if kind == "cork" else plain("#F0EEE9", 0.7), bevel=0.004)
    pick = random.Random(len(kind) * 7)
    if kind == "notes":
        for c in range(7):
            for r in range(4):
                if pick.random() < 0.7 and abs(-1.0 + c * 0.33) < wide / 2 - 0.1:
                    box((0.2, 0.012, 0.2), (-1.0 + c * 0.33, -0.028, 0.5 + r * 0.26), plain(pick.choice(("#E8D9A8", "#C7D3DE", "#C9DBC6", "#E4C4B2")), 0.8), rot=(0, pick.uniform(-4, 4), 0), bevel=0)
    elif kind == "cork":
        for c in range(5):
            for r in range(2):
                w, h = pick.uniform(0.28, 0.42), pick.uniform(0.33, 0.47)
                if abs(-0.98 + c * 0.49) + w / 2 > wide / 2:
                    continue
                box((w, 0.01, h), (-0.98 + c * 0.49, -0.026, 0.5 + r * 0.55), plain(pick.choice(("#F4F1EA", "#D9C3A5", "#8FA3B0", "#33415C", "#EDE2CF")), 0.8), rot=(0, pick.uniform(-3, 3), 0), bevel=0)
    else:
        box((wide - 0.4, 0.03, 1.02), (0, -0.03, 0.5), plain("#1B1C1E", 0.35))
        with at(0, -0.05, 0.53):
            T.panel(wide - 0.46, 0.96, kind, len(kind), 0.0 if NIGHT[0] else 1.1)


def department(spot):
    name, (x, y) = NAMES[spot], hive.cell(*spot)
    accent = ACCENT[name]
    floor(name, x, y, accent)
    with at(x, y, FLAT):
        with at(0, 0.12):
            star(name, (DARK if NIGHT[0] else DAY).get(spot, [None] * 6), 90, int(x * 3 + y * 2) % 50 + 3)
        if spot in BOARDS:
            with at(0, CELL * 0.82):
                board(BOARDS[spot])
        with at(CELL * 0.70, CELL * 0.40):
            T.paddle(sum(spot) % 3, accent) if sum(spot) % 2 else T.palm(sum(spot), 2.1)
        if spot != (0, 1):  # Engineering's two floors share one hanging sign
            with at(-2.75, 1.0):
                hanging(name, accent)
        with at(-3.0, 1.5):
            lowsign(name, accent, 24)
    if spot != (0, 1):
        BADGES[name] = ((x - 1.65, y + 1.0, 4.75), 0, 0)


# ---- The hub, with two ramps

def ramp(turn, reach, run, wide, high):
    """Cut into the platform's edge: 1:12, between two low kerbs."""
    with at(0, 0, 0, turn):
        verts = [(reach, -wide / 2, 0.004), (reach, wide / 2, 0.004), (reach - run, wide / 2, high), (reach - run, -wide / 2, high)]
        mesh(("ramp", turn), verts, [(0, 1, 2, 3)], wood("#A98257", "#86633F", "y"), 0)
        for s in (-1, 1):
            bar((reach, s * (wide / 2 + 0.03), 0.025), (reach - run, s * (wide / 2 + 0.03), high + 0.025), 0.022, plain("#F0EBDD", 0.5), 4)
        for k in range(9):  # grip strips
            t = (k + 0.5) / 9
            bar((reach - run * t, -wide / 2 + 0.08, high * t + 0.004), (reach - run * t, wide / 2 - 0.08, high * t + 0.004), 0.005, black(), 4)


SCREENS = 0.85  # how high the hub's three screens start


def hub():
    x, y = hive.cell(1, 1)
    high, r = 0.12, CELL + 0.42
    reach, run, wide = r * math.sqrt(3) / 2, 1.46, 1.5
    with at(x, y):
        def outline(grow):
            points = []
            for i in range(6):
                a, b = math.radians(i * 60), math.radians(i * 60 + 60)
                p, q = ((r + grow) * math.cos(a), (r + grow) * math.sin(a)), ((r + grow) * math.cos(b), (r + grow) * math.sin(b))
                points.append(p)
                if i in (3, 5):  # the two front sides
                    m = math.radians(i * 60 + 30)
                    n, t, far = (math.cos(m), math.sin(m)), (-math.sin(m), math.cos(m)), reach + grow * 0.87
                    for along, deep in ((-wide / 2, far), (-wide / 2, reach - run), (wide / 2, reach - run), (wide / 2, far)):
                        points.append((n[0] * deep + t[0] * along, n[1] * deep + t[1] * along))
            return points
        slab(outline(0.02), [], high - 0.02, black(), (0, 0, (high - 0.02) / 2))
        slab(outline(0), [], 0.024, oak(), (0, 0, high - 0.012))
        ramp(210, reach, run, wide, high), ramp(330, reach, run, wide, high)
        with at(0, 0.12, high):
            T.table(2, 1.05, long=3.9)
            for i, sx in enumerate((-0.95, 0.95)):
                with at(sx, 0.47, 0.74, 180):
                    with at(0, 0.3):
                        screen("doc", 90 + i, 0.8)
                    T.clutter(50 + i, ACCENT["Leadership"])
                with at(sx, 0.9, 0, 180):
                    T.chair("#5A4636")
                    if i == 0 or not NIGHT[0]:
                        human(("chief_of_staff", "ceo")[i], ("type", "listen")[i], None, ("type", "listen")[i])
            with at(0, -0.52, 0, 0):
                dock(ACCENT["Leadership"])
        for i, (kind, title) in enumerate((("board", "TASK BOARD"), ("activity", "ACTIVITY"), ("usage", "USAGE"))):
            with at((-2.05, 0, 2.05)[i], (2.02, 2.86, 2.02)[i], high, (38, 0, -38)[i]):
                for sx in (-0.55, 0.55):
                    bar((sx, 0.05, 0.03), (sx, 0.05, SCREENS + 0.05), 0.025, black(), 4), box((0.06, 0.6, 0.035), (sx, 0.05, 0), black())
                box((2.2, 0.06, 1.34), (0, 0, SCREENS), plain("#1B1C1E", 0.35), bevel=0.012)
                with at(0, -0.032, SCREENS + 0.04):
                    T.panel(2.12, 1.25, kind, 0, 0.8 if NIGHT[0] else 1.15)
                write(title, 0.115, plain("#1E1A1D", 0.6), (-0.94, -0.036, SCREENS + 1.08), centre=False)
        for s in (-1, 1):
            with at(s * 3.1, 0.55, high):
                T.paddle(1, ACCENT["Leadership"] if s < 0 else "#B5694C")
    painted("Leadership", x, y - reach + 0.45, 3.4, 0.42, high + 0.003)
    BADGES["Leadership"] = ((x - 2.3, y + 3.3, 1.4), 0, 0)


# ---- The charging bay and the lounge

def charging():
    """A low rail with a dock on both sides for every toolbot, by the lounge."""
    x, y, pitch, n = 2.55, 2.45, 0.78, 9
    with at(x, y):
        long = pitch * n
        box((long + 0.3, 2.7, 0.003), (0, 0, 0.0036), plain("#EDE9DD", 0.6), bevel=0), box((long + 0.18, 2.58, 0.004), (0, 0, 0.0036), plain("#5D6B66", 0.5), bevel=0)
        box((long + 0.1, 0.12, 0.1), (0, 0, 0), black()), box((long + 0.1, 0.1, 0.34), (0, 0, 0.36), green(), bevel=0.012), box((long + 0.16, 0.16, 0.035), (0, 0, 0.7), oak(), bevel=0.006)
        for i in range(n + 1):
            box((0.05, 0.08, 0.7), ((i - n / 2) * pitch, 0, 0), black())
        order = [r for r in team.TEAM if team.TEAM[r][2] == "toolbot"]
        parked = [r for r in order if r not in _here] if NIGHT[0] else [None] * 12 + ["mobile_developer", None, "social_media_manager"]
        for i in range(2 * n):
            side = i % 2
            with at((i // 2 - (n - 1) / 2) * pitch, 0, 0.007, 0 if side else 180), at(0, 0.62):
                pad("#C9B27A", 0.3)
                box((0.1, 0.03, 0.12), (0, -0.56, 0.42), plain("#B98F4A", 0.3, 0.8), bevel=0.004)
                if i < len(parked) and parked[i]:
                    with at(0, 0, 0.006, 0, 0.96):
                        bot(parked[i])
        with at(-long / 2 - 0.55, -1.0):
            lowsign("Charging", "#41574C", -16)
        if NIGHT[0]:
            for s in (-1, 1):
                lamp("AREA", (s * 1.8, -0.2, 3.4), 46, "#FFD0A0", spread=(3, 1.2))


def lounge():
    x, y = hive.cell(0, 0)
    with at(x, y):
        hexagon(CELL, 0.004, black()), hexagon(CELL - 0.03, 0.0055, cloth("#B9694A", 160.0, 0.2)), hexagon(CELL - 0.55, FLAT - 0.001, cloth("#DCD3C3", 160.0, 0.2))
        resting = ["product_manager", "ui_ux_designer", None, None, "brand_designer", "hr_recruiter", None] if NIGHT[0] else [None] * 7
        spot = 0
        for turn, units in ((180, 3), (60, 2), (-60, 2)):
            with at(0, 0, FLAT, turn - 180), at(0, 2.15, 0, 180):
                T.sofa(units)
                for sx, c in ((-units * 0.46 + 0.16, "#C8962E"), (units * 0.46 - 0.16, "#EFECE5")):
                    with at(sx, 0.02, 0.44, 40 * (1 if sx > 0 else -1)):
                        T.cushion(c, 0.42)
                for k in range(units):
                    if resting[spot]:
                        with at((k - (units - 1) / 2) * 0.86, 0.04):
                            human(resting[spot], "sofa", "tablet" if spot == 1 else None)
                    spot += 1
        with at(0, 0.1, FLAT):
            T.lowtable(0.58), box((0.26, 0.19, 0.025), (-0.15, -0.1, 0.34), plain("#C8962E", 0.7), rot=(0, 0, 30)), cyl(0.04, 0.09, (0.2, 0.1, 0.34), plain("#F0EEE9", 0.4))
        with at(1.05, 0.75, FLAT):
            T.pouf()
        for k, px in enumerate((-0.75, 0.75)):  # two docks, so toolbots can join
            with at(px, -1.75, FLAT):
                pad("#C9B27A", 0.32)
        for px in (-2.6, 2.6):
            with at(px, 1.3, FLAT):
                T.paddle(0 if px < 0 else 2)
        with at(-2.75, -1.85, FLAT):
            lowsign("Lounge", "#A85A3D", -30)
    painted("Lounge", x, y - CELL * math.sqrt(3) / 2 + 0.72, 3.0, 0.4, FLAT + 0.002)


# ---- Under the gallery and on it

def coffee():
    """The counter from the first hall, with nobody made up behind it."""
    before, hall.someone = hall.someone, lambda *a, **k: None
    moved(hall.coffee, 3.9, 40.6, 90, -11.9, 15.6)
    hall.someone = before
    if not NIGHT[0]:
        for (x, y), turn, role, pose in (((-10.95, 14.1), 160, "ux_researcher", "mug"), ((-11.0, 15.2), 20, "sales_representative", "talk")):
            with at(x, y, 0, turn):
                human(role, pose, "mug" if pose == "mug" else None)
    else:
        for (x, y), turn, role, pose in (((-10.95, 14.6), 150, "sales_representative", "mug"), ((-11.0, 15.6), 25, "customer_support", "talk")):
            with at(x, y, 0, turn):
                human(role, pose, "mug" if pose == "mug" else None)
    with at(-10.75, 17.5, 0.006):
        pad("#C9B27A", 0.32)
    with at(-10.0, 12.4):
        lowsign("Coffee", "#6B4A34", 90)
    with at(-10.0, 22.4):
        lowsign("Library", "#6B4A34", 90)
    with at(-10.75, 27.2, 0.006):
        pad("#C9B27A", 0.32)


def under():
    coffee()
    with at(EDGE + 0.09, 15.6, DECK - 0.36, 90):
        write("COFFEE", 0.27, plain("#F1EDE2", 0.6), (0, -0.09, 0.05), bold=0.55), write("LIBRARY", 0.27, plain("#F1EDE2", 0.6), (9.0, -0.09, 0.05), bold=0.55)
    for i, y in enumerate((23.0, 26.4)):
        with at(-14.5, y, 0, 90):
            T.cubbies(9, 6, 3 + i)
    box((3.0, 5.0, 0.004), (-12.2, 24.6, 0), cloth("#C9BBA3", 160.0, 0.2), bevel=0)  # flush, like the floors
    for k, (y, t) in enumerate(((23.4, 150), (25.9, 30))):
        with at(-11.9, y, 0.004, t - 90):
            T.armchair("#7C8288" if k == 0 else "#8E7A5E")
            if NIGHT[0]:
                with at(0, 0.05, -0.05):
                    human(("legal_assistant", "ux_researcher")[k], "sofa", ("tablet", "laptop")[k])
    with at(-11.9, 24.65, 0.004):
        T.lowtable(0.36, 0.42)
    with at(-12.1, 28.8, 0, 90):
        T.sofa(2)
    white = plain("#F0EEE9", 0.6)
    for x0 in (-6.0, 0.6, 7.2):
        for x in (x0, x0 + 6.6):
            box((0.12, 3.4, DECK - 0.4), (x, LONG - 1.7, 0), white)
        box((6.6, 0.12, 0.7), (x0 + 3.3, LONG - 3.4, DECK - 1.1), white), box((6.5, 0.01, DECK - 1.1), (x0 + 3.3, LONG - 3.4, 0), glass(mirror=0.9), bevel=0)
        for i in range(6):
            bar((x0 + 0.1 + i * 1.28, LONG - 3.4, 0), (x0 + 0.1 + i * 1.28, LONG - 3.4, DECK - 1.1), 0.025, black(), 4)
        with at(x0 + 3.3, LONG - 1.6):
            T.table(2, 0.8, long=2.2)
            with at(0, 0.75, 0, 180):
                T.chair("#5B5E62")


def meeting():
    """One long table: chairs on one side, docks on the other, and the decision on the screen."""
    T.table(3, 1.2, long=4.8)
    seats = {} if NIGHT[0] else {(0, 0): ("strategy", "talk"), (1, 0): ("legal_assistant", "listen"), (0, 1): ("financial_analyst", "work"), (1, 1): ("seo_specialist", "think")}
    for i in range(4):
        for side in (0, 1):
            with at((i - 1.5) * 1.12, 0, 0, side * 180):
                role, doing = seats.get((i, side), (None, None))
                if side:
                    with at(0, -1.0, 0.002):
                        pad("#33415C", 0.32)
                        if role:
                            bot(role, doing, "type", counts=doing, docked=True)
                else:
                    with at(0, -0.95):
                        T.chair("#5B5E62")
                        if role:
                            human(role, "listen", None, "listen")
    with at(-3.15, 0, 0, 90):
        box((1.9, 0.05, 1.1), (0, 0, 0.95), plain("#1B1C1E", 0.35))
        for s in (-1, 1):
            box((0.05, 0.05, 0.95), (s * 0.6, 0, 0), black())
        with at(0, -0.03, 0.99):
            T.panel(1.84, 1.02, "doc", 7, 0.0 if NIGHT[0] else 0.9)


def training():
    with at(0, 2.75):
        box((2.5, 0.04, 1.25), (0, 0, 0.95), plain("#F7F6F3", 0.25)), box((2.6, 0.03, 1.35), (0, 0.03, 0.9), plain("#232527", 0.5))
        for i, w in enumerate((1.4, 1.9, 1.1, 1.6)):
            bar((-1.0, -0.025, 1.95 - i * 0.2), (-1.0 + w, -0.025, 1.95 - i * 0.2), 0.008, plain(("#33415C", "#3C8983", "#5B5E62", "#5B5E62")[i], 0.6))
    for y in (-1.6, 0.4):
        with at(0, y):
            T.table(2, 0.7, long=2.8)
            with at(-0.7, -0.62):
                T.chair("#5B5E62")
            with at(0.7, -0.72, 0.002):
                pad("#33415C", 0.32)


def upstairs():
    hive.room("MEETING", 0.8, 9.0, 36.3, LONG - 0.4, "s", meeting, 0)
    hive.room("TRAINING", WEST + 0.5, EDGE - 1.2, 12.2, 19.0, "e", training, 0)
    for x, y in ((-12.4, 24.6), (12.0, 38.0)):
        with at(x, y, DECK):
            box((3.2, 2.2, 0.004), (0, 0, 0), cloth("#C9C3B6", 160.0, 0.2), bevel=0)
            for a, t in ((-0.75, -60), (0.75, 60)):
                with at(a, 0.2, 0, t):
                    T.armchair("#7C8288" if y < 30 else "#8E7A5E")
            T.lowtable(0.32, 0.42)
    for i, (x, y) in enumerate(((-10.3, 21.2), (-14.2, 27.6), (-10.2, 34.2), (-2.2, 39.8), (14.3, 36.3), (10.1, 36.3), (-14.2, 36.0))):
        with at(x, y, DECK):
            T.palm(i % 3, 2.0) if i % 2 else T.paddle(i % 3)
    with at(-5.0, 38.4, DECK):  # a counter at two heights: stools on one half, docks at the other
        for sx, z in ((-0.95, 1.0), (0.95, 0.72)):
            box((1.8, 0.8, 0.05), (sx, 0, z), T.timber(), bevel=0.006)
            for k in (-0.75, 0.75):
                box((0.06, 0.6, z), (sx + k, 0, 0), T.steel())
        for sx in (-1.35, -0.55):
            for s in (-1, 1):
                with at(sx, s * 0.65):
                    T.stool()
        with at(0.95, -0.75, 0.002):
            pad("#33415C", 0.32)


CAGE = 0.95  # half the lift's width


def lift():
    """The freight lift: an open lattice cage, how toolbots reach the gallery."""
    s, w = green(), CAGE
    x, y = LIFT
    with at(x, y):
        for sx in (-1, 1):
            for sy in (-1, 1):
                box((0.12, 0.12, DECK + 2.7), (sx * w, sy * w, 0), s, bevel=0.004)
        for z in (2.35, DECK - 0.3, DECK + 2.55):
            for k in (-1, 1):
                box((2 * w, 0.1, 0.14), (0, k * w, z), s), box((0.1, 2 * w, 0.14), (k * w, 0, z), s)
        for sy in (-1, 1):  # lattice on the closed sides
            for k in range(8):
                z = k * 0.84
                bar((-w, sy * w, z), (w, sy * w, z + 0.84), 0.01, s, 4), bar((w, sy * w, z), (-w, sy * w, z + 0.84), 0.01, s, 4)
        cyl(0.2, 0.12, (0, -0.5, DECK + 2.72), old("#C9952A", "#6E4A2A", 0.66, 1.8), rot=(0, 90, 0))
        box((1.0, 0.7, 0.3), (0, 0.2, DECK + 2.66), old("#C9952A", "#6E4A2A", 0.66, 1.8), bevel=0.03)
        up = 1.35 if not NIGHT[0] else 0.0
        box((2 * w - 0.14, 2 * w - 0.14, 0.1), (0, 0, up), old("#C9952A", "#6E4A2A", 0.66, 1.8)), box((2 * w - 0.3, 2 * w - 0.3, 0.012), (0, 0, up + 0.1), plain("#5A5D5F", 0.5, 0.5), bevel=0)
        for sx in (-0.4, 0.4):
            bar((sx * 2.2, 0, up), (sx * 2.2, 0, DECK + 2.6), 0.012, black(), 6)
        if not NIGHT[0]:
            with at(0, 0, up + 0.112, -60):
                bot("market_researcher", "work", "rest")
    with at(x + 1.35, y - 1.1):
        lowsign("Lift", "#41574C", -40, 0.8)


def gallery():
    """The same gallery, with a gate in the rail where the lift stops."""
    rail, (_, y) = hive.rail, LIFT

    def gated(a, b):
        if a[0] == b[0] == EDGE and a[1] < y < b[1]:
            rail(a, (EDGE, y - 0.95, DECK)), rail((EDGE, y + 0.95, DECK), b)
        else:
            rail(a, b)
    hive.rail = gated
    hive.gallery()
    hive.rail = rail


def door():
    hive.door()
    with at(-13.4, 3.5, 0.0075):  # a welcome mat, flush, on a wide threshold
        box((1.7, 2.6, 0.004), (0, 0, 0), plain("#5A4636", 0.95), bevel=0), box((1.5, 2.4, 0.005), (0, 0, 0), cloth("#A08A68", 90.0, 0.35), bevel=0)
        write("WELCOME", 0.3, plain("#2D3130", 0.8), (0.0, 0, 0.007), rot=(0, 0, 90), bold=0.6)
    if not NIGHT[0]:
        with at(-13.2, 3.2, 0.013, -80):
            team.bot("backend_developer", "work", "rest", new=True)


def build(cut, night):
    NIGHT[0] = night
    BADGES.clear(), MARKS.clear(), WORKING.clear(), ASKING.clear(), _here.clear()
    hive.shell(cut)
    hive.frame(cut)
    hive.crane.__globals__["LONG"] = LONG
    hive.crane(cut)
    walkways()
    gallery()
    hive.staircase()
    lift()
    under()
    upstairs()
    door()
    lounge()
    hub()
    for spot in NAMES:
        department(spot)
    if not night:
        with at(*QA):
            bot("qa_engineer", "think", "hold", counts="work")
        with at(-1.0, 8.9, 0.004, 172):
            human("executive_assistant", "walk")
        with at(0.45, 5.5, 0.004, 150):
            bot("intern", "work", "rest", counts="work")
    charging()
    if night:
        with at(hive.cell(0, 0)[0] + 0.6, 2.9, FLAT, 20, 0.88):
            dog(nap=True)
    else:
        with at(-1.15, 4.75, 0.004, 150, 0.9):
            dog()
    for name, (spot, _, _) in list(BADGES.items()):
        BADGES[name] = (spot, WORKING.get(name, 0), ASKING.get(name, 0))
    assert sorted(_here) == sorted(team.TEAM) or night, set(team.TEAM) - set(_here)
    print("HERE", len(_here), "MISSING", sorted(set(team.TEAM) - set(_here)))
    with hidden(cut):
        for col in range(3):
            for row in range(4 if col != 1 else 3):
                if (col, row) != (0, 3):
                    NIGHT[0] = night and (col, row) in LIT
                    hive.pendant(*hive.cell(col, row))
    NIGHT[0] = night


# The mixed desk: the UI/UX designer in a chair, the content writer docked across from them, and QA rolled up beside
_x, _y = hive.cell(2, 0)
QA = (_x - 2.2, _y + 1.25, FLAT, 170)
CLOSE = ((_x - 4.35, _y - 2.3, 1.55), (_x - 0.75, _y - 0.3, 1.0), 25, 0.66)
BEDTIME = ((7.1, 0.3, 1.6), (0.2, 3.3, 0.85), 23, 0.66)  # the charging bay at night, with the hall behind it
