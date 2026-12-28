"""Owner changes 11 and 12: where everything stands, and who is where. Numbers only, no Blender, so `test_floorplan.py` can check it;
`together.py` draws exactly this, and HQBuilding holds the same numbers. In metres: x runs across, y from the entrance to the far wall."""
import math

RADIUS, GAP = 4.6, 4.633                   # a floor, and the way between two floors: wider than a main walkway (owner change 22)
STEP = RADIUS * math.sqrt(3) + GAP
BAY, BAYS = 6.8, 9                         # the window rhythm of round 4, three bays more
WEST, EAST, LONG = -19.6, 28.5, BAY * BAYS
EDGE, BACK = -14.05, 55.4                  # the gallery's inner edges
START = 14.2                               # where the left gallery begins: the entrance is open up to the roof
COLS = (-3.8, -3.8 + STEP * math.sqrt(3) / 2, -3.8 + STEP * math.sqrt(3))
FIRST = 9.5
HUB_RADIUS = RADIUS + 0.42
RUG, PLATFORM = (3.66, 3.2, 2.2), (4.3, 3.5, 3.0)  # half the width, half the depth and the corners' radius of a floor's rug and of the hub's wood platform
LANE, WALK, PATH, PASS = 1.2, 4.0, 2.5, 3.0  # the robots' lane, a main aisle, a side aisle, and the least between two floors
BEHIND = 1.2                               # clear behind every chair and dock


def cell(col, row):
    return COLS[col], FIRST + STEP * (row + (0.5 if col == 1 else 0))


# zone: (its cell, department or None, the one name it carries: a line, and a smaller second line)
ZONES = {
    "people": ((0, 0), "People & admin", ("People & admin",)),
    "product": ((0, 1), "Product", ("Product",)),
    "build": ((0, 2), "Engineering", ("Engineering", "build and DevOps")),
    "quality": ((0, 3), "Engineering", ("Engineering", "quality and security")),
    "design": ((1, 0), "Design", ("Design",)),
    "hub": ((1, 1), "Leadership", ("Leadership",)),
    "lounge": ((1, 2), None, ("Lounge",)),
    "spare": ((2, 0), None, ("Spare bay",)),
    "data": ((2, 1), "Data", ("Data",)),
    "business": ((2, 2), "Business", ("Business",)),
    "marketing": ((2, 3), "Marketing & sales", ("Marketing & sales",)),
}
# The other named places, each named once as well: (x0, y0, x1, y1)
PLACES = {
    "door": (WEST, 1.2, WEST + 0.4, 4.3), "unpacking": (-19.2, 10.0, -16.4, 12.6), "reception": (-7.6, 0.6, -1.2, 5.0), "charging": (COLS[1] - 4.5, 1.5, COLS[1] + 4.5, 4.2),
    "care": (12.9, 1.5, 15.1, 3.2), "outbox": (-19.2, 5.1, -18.65, 8.7), "lift": (-0.6, 53.15, 1.6, 55.35),
    "library": (-11.2, 55.5, -4.8, 58.2), "coffee": (14.0, 55.0, 20.0, 58.5), "kitchen": (-19.4, 15.9, -16.2, 21.9), "server": (-19.3, 32.0, -16.0, 38.0),
    "meeting": (-11.4, 56.5, -1.0, 60.8), "huddle": (14.4, 57.4, 20.4, 60.8), "focus": (-19.2, 30.2, -16.2, 31.6), "training": (-19.1, 20.4, -15.25, 27.2),
    "balcony": (-19.1, 14.8, -14.3, 19.0), "shipped": (3.3, LONG - 0.2, 10.9, LONG),
}
ADDED = ("server", "balcony", "shipped", "reception")    # not in the pictures: they carry no name there, or stand for something real
UPSTAIRS = ("meeting", "huddle", "focus", "training", "balcony", "shipped")
CLOCK = (COLS[1], LONG)                    # the round window in the far wall
NEXT_HIRE = (cell(2, 0)[0] - 2.6, cell(2, 0)[1] + 2.8)  # the stand in the spare bay, on its far side, clear of the name
BREAKS = ("lounge", "coffee", "library", "kitchen")   # where people go when they have no task
STAIR = (cell(1, 2)[0], 51.8)              # around the tree, just behind the lounge
STAIR_FOOT, STAIR_HEAD, STAIR_IN, STAIR_OUT = 320.0, 90.0, 1.75, 3.4
GROWS_AT = 0.0                             # new bays join the entrance end, next to the spare bay
BOOTHS = ((-18.5, 24.6), (-18.5, 26.2))    # phone booths on the ground, between the kitchen and Engineering
PADS, PITCH = 10, 0.9                      # the charging dock: places on each side, and how far apart

# ---- Desks: V-shaped pods of four, two side by side on each floor

PODS = ((-1.75, 0.0, (120, 240)), (1.75, 0.0, (60, 300)))  # where a pod's middle is, and the way its two desks point
DESK, REACH = (1.75, 1.45), 1.42           # a desk for two who face each other, and how far out its middle is
STANDING = (("build", 3), ("product", 0), ("design", 0), ("marketing", 2))  # (zone, which desk): these are standing desks


def turned(x, y, turn):
    c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
    return x * c - y * s, x * s + y * c


def tables(zone):
    """The desks of a zone: (x, y, turn)."""
    x, y = cell(*ZONES[zone][0])
    out = []
    for px, py, ways in PODS:
        for way in ways:
            dx, dy = turned(REACH, 0, way)
            out.append((x + px + dx, y + py + dy, way))
    return out


def desk(zone, seat):
    """The middle of a desk's edge and the way it faces; its chair or dock is on its own -y side."""
    x, y = cell(*ZONES[zone][0])
    if zone == "hub":
        return x + (-0.95, 0.95)[seat], y + 0.66, 180
    px, py, ways = PODS[seat // 4]
    way, side = ways[seat % 4 // 2], seat % 2 * 180
    dx, dy = turned(0.1, 0, way)
    ex, ey = turned(REACH, 0, way)
    fx, fy = turned(0, -0.7, way + side)
    return x + px + dx + ex + fx, y + py + dy + ey + fy, way + side


# What makes each zone its own: (what, x, y, turn, half its width, half its depth), from the middle of the floor
_left, _right = (-2.475, 2.949, 40), (2.475, 2.949, -40)
KIT = {
    "people": (("notes", 0, 3.65, 0, 1.35, 0.28), ("welcome", -2.7, -3.15, -40, 0.9, 0.3), ("plant", *_right, 0.32, 0.32), ("plant", *_left, 0.32, 0.32)),
    "product": (("notes", 0, 3.65, 0, 1.35, 0.28), ("plant", *_right, 0.32, 0.32), ("shelf", *_left, 0.75, 0.2)),
    "build": (("racks3", 0, 3.65, 0, 0.93, 0.31), ("racks2", *_left, 0.62, 0.31), ("plant", *_right, 0.32, 0.32)),
    "quality": (("terminal", 0, 3.65, 0, 1.35, 0.28), ("shelf", *_left, 0.75, 0.2), ("plant", *_right, 0.32, 0.32)),
    "design": (("cork", 0, 3.65, 0, 1.35, 0.28), ("cork", *_left, 0.74, 0.28), ("cork", *_right, 0.74, 0.28)),
    "data": (("chart", 0, 3.65, 0, 1.35, 0.28), ("chart", *_left, 0.74, 0.28), ("usage", *_right, 0.74, 0.28)),
    "business": (("doc", 0, 3.65, 0, 1.35, 0.28), ("plant", *_right, 0.32, 0.32), ("shelf", *_left, 0.75, 0.2)),
    "marketing": (("leaders", 0, 3.65, 0, 1.15, 0.28), ("booth", -1.95, 3.5, 0, 0.49, 0.45), ("booth", 1.95, 3.5, 0, 0.49, 0.45)),
}
SCREENS = ((-2.3, 2.4, 38), (0, 3.25, 0), (2.3, 2.4, -38))  # the hub's three boards
SOFAS, ARMCHAIRS = ((90, 3), (-30, 3), (210, 3)), (30, 150)   # the lounge: (which way from its table, places), and single chairs
SOFA_OUT, ARMCHAIR_OUT = 2.5, 2.7
GREENS = ((160, 3.9), (200, 3.9), (138, 3.95), (222, 3.95), (0, 3.9), (55, 4.1))  # its plants, a soft divider towards Engineering

PLANTS = ((-18.5, 23.2), (-18.5, 29.0), (-18.5, 40.6), (27.6, 20.4), (27.6, 41.6), (27.6, 52.4), (-7.0, 4.3), (-1.8, 4.3), (27.6, 7.4), (29.4, 22.7), (29.5, 30.9), (41.8, 25.0), (41.9, 42.2))  # on the ground, beside the ways: few and large
BENCHES = ((-18.7, 43.6, 90), (27.7, 17.0, -90), (27.7, 44.6, -90), (-6.0, 1.2, 180), (34.0, 25.3, 0), (34.0, 29.3, 180))  # long oak benches along the walls, and one at the reception: x, y, turn
NOOKS = ((-17.0, 38.0), (-17.0, 47.2), (25.2, 58.4))    # easy chairs upstairs
DECK_PLANTS = ((-14.8, 28.8), (-18.9, 33.4), (-14.8, 42.6), (4.4, 60.5), (12.6, 56.8), (27.7, 56.2), (-18.8, 54.4))
MEETING, MEETING_PITCH, MEETING_SCREEN = 5, 1.3, 4.3    # places on each side of the meeting table, how far apart, and its screen
RAMP = 0.66                                # how far the hub's two ramps reach, on the door's side and on the other
BADGES = {"hub": (-3.0, -2.0), "design": (6.6, -3.0), "people": (5.2, -1.7)}  # a zone's badge, from the middle of its floor: over empty floor


def badge(zone):
    """Never over someone at their desk, or over a neighbour: the outer side of the left and right columns."""
    x, y = cell(*ZONES[zone][0])
    dx, dy = BADGES.get(zone) or ((5.8, -2.6) if ZONES[zone][0][0] == 2 else (-5.0, 2.8))
    return x + dx, y + dy

# ---- Ways

HUB = cell(1, 1)


def around(radius, turn):
    return HUB[0] + radius * math.cos(math.radians(turn)), HUB[1] + radius * math.sin(math.radians(turn))


def rounded(line, r):
    """Curves of radius `r` instead of corners: wheels don't turn on the spot, and the hall isn't a board game."""
    loop = line[0] == line[-1]
    points = line[:-1] if loop else line
    out = [] if loop else [points[0]]
    for i in range(0 if loop else 1, len(points) - (0 if loop else 1)):
        a, b, c = points[i - 1], points[i], points[(i + 1) % len(points)]
        u, v = ((p[0] - b[0], p[1] - b[1]) for p in (a, c))
        lu, lv = math.hypot(*u), math.hypot(*v)
        half = math.acos(max(-1, min(1, (u[0] * v[0] + u[1] * v[1]) / lu / lv))) / 2
        cut = min(r / math.tan(half), lu * 0.499, lv * 0.499)
        p, q = (b[0] + u[0] / lu * cut, b[1] + u[1] / lu * cut), (b[0] + v[0] / lv * cut, b[1] + v[1] / lv * cut)
        k = cut * math.tan(half) / math.cos(math.pi / 2 - half) if half < math.pi / 2 - 1e-6 else 0
        w = (u[0] / lu + v[0] / lv, u[1] / lu + v[1] / lv)
        lw = math.hypot(*w)
        o = (b[0] + w[0] / lw * k, b[1] + w[1] / lw * k)
        start, sweep = math.atan2(p[1] - o[1], p[0] - o[0]), 0
        sweep = (math.atan2(q[1] - o[1], q[0] - o[0]) - start + math.pi) % math.tau - math.pi
        far = math.dist(o, p)
        out += [(o[0] + far * math.cos(start + sweep * t / 12), o[1] + far * math.sin(start + sweep * t / 12)) for t in range(13)]
    return out + ([out[0]] if loop else [points[-1]])


def corner(zone, turn):
    """Where the gaps between three floors meet: the lane runs from one such corner to the next, in the middle of the gaps."""
    x, y = cell(*ZONES[zone][0])
    dx, dy = turned(STEP / math.sqrt(3), 0, turn)
    return x + dx, y + dy


_street = EDGE + 2.3                       # the middle of the main aisle along the gallery
_WEST, _EAST = _street + WALK / 2 + LANE / 2, cell(2, 0)[0] + RADIUS + 0.63   # the lanes along the aisles, on the floors' side
_low = cell(1, 0)[1]                       # the middle of the gap between the first two rows of floors
LANES = [
    rounded([corner("hub", a) for a in (0, 60, 120, 180, 240, 300, 0)], 1.6),                                                      # round the hub, half way to its neighbours
    rounded([(-17.9, 9.35), (-15.2, 9.35), (-15.2, 12.3), (_WEST, 12.3), (_WEST, 51.95), (0.5, 51.95), (0.5, 53.0)], 1.0),  # the outbox, the unpacking spot, along the main aisle, along the back to the lift
    [(_EAST, 9.5), (_EAST, 47.3)],                                                                                    # along the east aisle
    rounded([corner("design", a) for a in (120, 180, 240, 300, 360, 420)], 1.6),                                       # round Design, past the dock
    [corner("design", 180), (_WEST, _low)], [corner("design", 0), (_EAST, _low)],                                      # between the rows, to both aisles
    [(COLS[1], cell(1, 0)[1] - STEP / 2), (COLS[1], 4.8)],                                                            # into the dock
]
WALKS = [  # the main aisles, 4 m wide
    [(WEST + 0.1, 2.75), (_street, 2.75), (_street, BACK - 0.1)],                                 # the door, along the gallery, the Library
    [(_street, HUB[1]), (-2.4, HUB[1])],                                                         # the hub
    [(_street, HUB[1] + STEP), (-2.4, HUB[1] + STEP)],                                            # the lounge
]
PATHS = [  # the side aisles, 2.5 m wide
    [(-2.4, HUB[1]), (HUB[0] - PLATFORM[0], HUB[1])], [(-2.4, HUB[1] + STEP), (COLS[1] - RADIUS, HUB[1] + STEP)],
    [(HUB[0] + PLATFORM[0], HUB[1]), (EAST - 0.6, HUB[1])],
    [(25.4, 2.0), (25.4, BACK - 0.6)],                                                           # along the glass, to the wing's doors
    [(9.9, 46.3), (11.95, 48.2), (12.15, 51.5), (13.4, 54.4)],                                   # the lounge, the stair, the coffee bar
]


def pieces(lines):
    return [(a, b) for line in lines for a, b in zip(line, line[1:])]


def meet(p, q, r, s):
    """Where two straight pieces cross, or None."""
    a, b = (q[0] - p[0], q[1] - p[1]), (s[0] - r[0], s[1] - r[1])
    k = a[0] * b[1] - a[1] * b[0]
    if abs(k) < 1e-9:
        return None
    t = ((r[0] - p[0]) * b[1] - (r[1] - p[1]) * b[0]) / k
    u = ((r[0] - p[0]) * a[1] - (r[1] - p[1]) * a[0]) / k
    return (p[0] + a[0] * t, p[1] + a[1] * t) if -1e-6 <= t <= 1 + 1e-6 and -1e-6 <= u <= 1 + 1e-6 else None


def wide(x, y):
    """How wide the way is that crosses the lane here."""
    return WALK if min(to_line((x, y), a, b) for a, b in pieces(WALKS)) < 0.01 else PATH


def crossings():
    """Every place where people cross the lane: (x, y, the way they walk in degrees). Robots give way there."""
    found = []
    for a, b in pieces(WALKS + PATHS):
        for c, d in pieces(LANES):
            p = meet(a, b, c, d)
            if p and all(math.dist(p, f[:2]) > 0.3 for f in found):
                found.append((*p, math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))))
    return found


# ---- Who sits where. Eight places in two pods, four each; an empty string is a free desk, with nothing at it until someone is hired
SEATS = {
    "people": ("legal_assistant", "", "", "hr_recruiter", "executive_assistant", "", "", "intern"),
    "product": ("product_manager", "", "", "", "", "ux_researcher", "business_analyst", ""),
    "build": ("mobile_developer", "", "devops_engineer", "", "", "tech_lead", "frontend_developer", "backend_developer"),
    "quality": ("", "technical_writer", "", "", "", "qa_engineer", "security_engineer", ""),
    "design": ("brand_designer", "", "", "", "", "ui_ux_designer", "", ""),
    "data": ("", "data_engineer", "", "", "", "ml_engineer", "", "data_analyst"),
    "business": ("market_researcher", "", "strategy", "", "", "financial_analyst", "", "operations_manager"),
    "marketing": ("customer_support", "", "content_writer", "marketing_manager", "seo_specialist", "", "sales_representative", "social_media_manager"),
    "hub": ("chief_of_staff", "ceo"),
}
TASKS = ("type", "work", "lean", "listen", "think", "ask", "stuck")  # at their desk, on a task. "ask" was approved in the pictures; the app
WAITS = "outbox"                                                     # sends whoever waits for the owner here (plan, part 12)


def fixture(look):
    """What stands at a desk: it follows the look of whoever sits there."""
    return {"human": "chair", "toolbot": "dock"}[look]


def rest_place(look, evening=False):
    """Where an employee with no task goes."""
    if look == "toolbot":
        return ("charging",)
    return ("home",) if evening else BREAKS


def arrival(look):
    return {"human": "door", "toolbot": "unpacking"}[look]


# The day in the pictures: role -> (place, what they do). Everyone not listed is idle at `rest_place`
DAY = {
    "chief_of_staff": ("desk", "type"), "ceo": ("desk", "listen"), "product_manager": ("desk", "ask"), "business_analyst": ("desk", "work"),
    "ui_ux_designer": ("desk", "type"), "brand_designer": ("library", "idle"), "tech_lead": ("desk", "type"), "frontend_developer": ("desk", "work"),
    "backend_developer": ("desk", "ask"), "devops_engineer": ("desk", "stuck"), "qa_engineer": ("desk", "work"), "security_engineer": ("desk", "work"),
    "technical_writer": ("desk", "think"), "data_engineer": ("desk", "work"), "ml_engineer": ("desk", "think"), "data_analyst": ("desk", "work"),
    "operations_manager": ("desk", "work"), "marketing_manager": ("desk", "type"), "customer_support": ("desk", "listen"), "content_writer": ("desk", "work"),
    "strategy": ("meeting", "talk"), "legal_assistant": ("meeting", "listen"), "financial_analyst": ("meeting", "work"), "seo_specialist": ("meeting", "think"),
    "market_researcher": ("lift", "way"), "hr_recruiter": ("unpacking", "greet"),
    "ux_researcher": ("lounge", "idle"), "executive_assistant": ("desk", "type"), "sales_representative": ("coffee", "idle"),
    "mobile_developer": ("charging", "idle"), "social_media_manager": ("charging", "idle"), "intern": ("charging", "idle"),
}
NIGHT = {"chief_of_staff": ("desk", "type"), "tech_lead": ("desk", "type"), "backend_developer": ("desk", "work"), "qa_engineer": ("desk", "work")}
NEW = {"human": ("strategy", "door"), "toolbot": ("frontend_developer", "unpacking")}  # today's two temporary hires


def where(role, look, night):
    if not night:
        return DAY[role]
    return NIGHT.get(role) or (rest_place(look, True)[0], "idle")


# ---- Shapes, for the tests

def corners(zone):
    x, y = cell(*ZONES[zone][0])
    r = HUB_RADIUS if zone == "hub" else RADIUS
    return [(x + r * math.cos(math.pi * i / 3), y + r * math.sin(math.pi * i / 3)) for i in range(6)]


def soft(shape, x=0.0, y=0.0, n=8):
    """A rectangle with round corners, counterclockwise."""
    w, d, r = shape
    return [(x + sx * (w - r) + r * math.cos(a), y + sy * (d - r) + r * math.sin(a))
            for q, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))) for a in (math.pi / 2 * (q + k / n) for k in range(n + 1))]


def outline(name):
    if name in ZONES:
        return corners(name)
    x0, y0, x1, y1 = PLACES[name]
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def inside(p, shape):
    turns = [(b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]) for a, b in zip(shape, shape[1:] + shape[:1])]
    return all(t >= 0 for t in turns)


def to_line(p, a, b):
    along = (b[0] - a[0]) ** 2 + (b[1] - a[1]) ** 2
    t = max(0, min(1, ((p[0] - a[0]) * (b[0] - a[0]) + (p[1] - a[1]) * (b[1] - a[1])) / along))
    return math.dist(p, (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))


def line_to_line(a, b, c, d):
    return 0.0 if meet(a, b, c, d) else min(to_line(a, c, d), to_line(b, c, d), to_line(c, a, b), to_line(d, a, b))


def apart(one, two):
    """The clear way between two outlines."""
    return min(line_to_line(a, b, c, d) for a, b in zip(one, one[1:] + one[:1]) for c, d in zip(two, two[1:] + two[:1]))


def lane_to(shape):
    """From the lane's middle line to an outline; 0 if it enters it."""
    if any(inside(p, shape) for line in LANES for p in line):
        return 0.0
    return min(line_to_line(a, b, c, d) for a, b in pieces(LANES) for c, d in zip(shape, shape[1:] + shape[:1]))


def neighbours(one, two):
    (a, b), (c, d) = (cell(*ZONES[z][0]) for z in (one, two))
    return abs(math.hypot(a - c, b - d) - STEP) < 0.01
