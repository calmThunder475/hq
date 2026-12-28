"""What the app's hall is made of. Each entry builds one piece on an empty spot, from the same code as the approved pictures.
Places come from `floorplan`; the app puts the pieces there itself, so a hall can grow."""
import contextlib
import json
import math

import bmesh

import gather  # noqa: F401  (finds the warehouse scripts)
import base
import both
import floorplan as F
import hall
import hive
import paint
import people
import team
import things as T
import together
import toolbots
import cars
import wing
import wingplan as W
from base import at, ball, bar, box, cyl, hidden, slab, tube
from gather import part
from hall import ACCENT, NIGHT
from hive import DECK, black, green, oak
from letters import write
from paint import cloth, glass, glow, old, plain
from together import swapped

ANCHORS = {}   # robot -> where its arms start and its face is
KEYS = {"Leadership": "leadership", "Product": "product", "Design": "design", "Engineering": "engineering", "Data": "data",
        "Business": "business", "Marketing & sales": "marketing", "People & admin": "people"}


def nothing(*a, **k):
    pass


def start():
    """No people, no night, no old signs: the app adds what is really there."""
    together.CUT[0], NIGHT[0] = True, False
    hive.landing, hive.clock = together.landing, dial
    together.APART.update(("server", "doors"))
    m, t, h = F.PLACES["meeting"], F.PLACES["training"], F.PLACES["huddle"]
    hive.GAPS.update({  # the same doors as HQBuilding/Doors.swift
        (round(m[0], 2), round(m[1], 2)): (-2.75 - m[0], -1.5 - m[0]), (round(t[0], 2), round(t[1], 2)): (20.8 - t[1], 22.2 - t[1]),
        (round(h[0], 2), round(h[1], 2)): (0.825, 2.075), (round(h[2] - 2.9, 2), round(h[1], 2)): (0.825, 2.075)})
    together.someone, together.place, together.title = nothing, nothing, nothing  # a zone's name is on its badge, which the app draws
    for module in (hive, hall, both, together, T):
        if hasattr(module, "lamp"):
            module.lamp = nothing
    wing.more, wing.resting, wing.lamp = nothing, nothing, nothing
    base.lamp = nothing


# ---- The building

def dial(x, z, r):
    """The clock without its hands: the app turns those to the owner's time."""
    s = black()
    for q, wide in ((r, 0.06), (r * 0.8, 0.022)):
        tube([(x + q * math.cos(a * math.pi / 32), 0, z + q * math.sin(a * math.pi / 32)) for a in range(64)], wide, s, closed=True)
    for i in range(12):
        a = i * math.pi / 6
        bar((x + r * 0.8 * math.cos(a), 0, z + r * 0.8 * math.sin(a)), (x + r * math.cos(a), 0, z + r * math.sin(a)), 0.05 if i % 3 == 0 else 0.03, s, 4)
        bar((x, 0, z), (x + r * 0.8 * math.cos(a), 0, z + r * 0.8 * math.sin(a)), 0.012, s, 4)
    with part("dial"):
        slab([(x + r * math.cos(math.pi * i / 24), z + r * math.sin(math.pi * i / 24)) for i in range(48)], [], 0.008, plain("#DDE6EA", 0.5), rot=(90, 0, 0), loc=(0, 0.1, 0))


def clockhand(far, wide):
    """Points up from the clock's middle, on its hall side."""
    def build():
        bar((0, 0, -0.2), (0, 0, hive.ROUND * far), wide, plain("#C8962E", 0.4, 0.5), 4), ball(0.13, (0, 0, 0), plain("#C8962E", 0.4, 0.5))
    return build


def room(name, *a):
    """Rooms keep their glass, but their ceiling lamps are the app's."""
    ROOM(name, *a)


ROOM = hive.room


def tables(seats=3, deep=1.5, night=False, long=None):
    """Every desk for one is there twice, plain and with a motor; the app shows the one the office has."""
    if seats != 1:
        return wing.PLAIN_TABLE(seats, deep, night, long)
    with part("plain"):
        wing.PLAIN_TABLE(seats, deep, night, long)
    with part("motor"):
        wing.desk_table(seats, deep, night, long)


def lessons():
    """The training room's two tables, or one and the VR pods."""
    with part("plain"):
        TRAINING()
    with part("vr"):
        wing.vr_training()


TRAINING = both.training


def eastwing():
    """The building around the garage, the play zone and the gym, and what every level has there."""
    deep = W.EAST - W.WEST
    with swapped(hive, WEST=W.WEST, EAST=W.EAST, WIDE=deep, MID=(W.WEST + W.EAST) / 2):
        with hidden():
            hive.roof()
        edge = hive.outline()
        high = [(hive.BAY * (i + 0.5), 0.95, 4.2, 9.8, 6, 11, True) for i in range(hive.BAYS)]
        with hidden(), at(W.EAST + 1.1, 0, 0, 90):
            slab(edge, [hall.arch(*p[:4]) for p in high], 0.34, paint.wall("whitewash", "y"), rot=(90, 0, 0))
            for p in high:
                hall.glazing(*p)
        with at(0, F.LONG + 0.17):
            panes = [(40.6, 0.95, 3.0, 3.0, 4, 3), (40.6, 6.0, 2.8, 4.6, 4, 5)]
            slab([(W.WEST + 0.3, 0), (W.EAST + 0.3, 0), (W.EAST + 0.3, hive.TOP), (W.WEST + 0.3, hive.TOP)], [hall.square(*p[:4]) for p in panes], 0.34, paint.wall("brick", "x"), rot=(90, 0, 0))
            for p in panes:
                hall.glazing(*p)
        a, b, up = W.ROLLER
        with hidden(), at(0, -0.17):
            gate = [(a, 0.02), (b, 0.02), (b, up), (a, up)]
            slab([(W.WEST + 0.17, 0), (W.EAST, 0), (W.EAST, hive.VALLEY), (W.WEST + 0.17, hive.VALLEY)], [hall.square(32.0, 1.0, 4.4, 9.6), gate], 0.34, paint.wall("whitewash", "x"), rot=(90, 0, 0))
            hall.glazing(32.0, 1.0, 4.4, 9.6, 6, 11)
        foot = plain("#8D8A83", 0.85)
        for p, q in ((W.WEST + 0.34, a), (b, W.EAST + 0.34)):
            box((q - p, 0.34, 0.34), ((p + q) / 2, -0.17, 0), foot)
        box((0.34, F.LONG + 0.3, 0.34), (W.EAST + 0.17, F.LONG / 2, 0), foot)
    x, tall = W.WEST, 10.6
    edges = [0.0, *W.GARAGE[1:], *W.PLAY[1:], F.LONG]
    for (a, b), (_, door) in zip(zip(edges, edges[1:]), W.DOORS):
        hive.panes((x, a + 0.05), (x, b - 0.05), 0, tall, (door - a - 0.65, door - a + 0.55), (0.03, 2.15, 5.0, 7.8))
    box((0.22, F.LONG, 0.4), (x, F.LONG / 2, tall), green(), bevel=0)
    box((deep, 0.16, 2.6), (wing.MID, W.GARAGE[1], 0), plain("#E9E5DC", 0.7), bevel=0)
    y = W.PLAY[1]
    hive.panes((W.WEST, y), (29.6, y), 0, 2.9), hive.panes((37.7, y), (W.EAST, y), 0, 2.9)
    with part("noaquarium"):
        hive.panes((29.6, y), (35.9, y), 0, 2.9)
    with swapped(wing, box=yardless):
        wing.roller(True)
        with hidden():
            wing.roller(False)
    with swapped(wing, DRAWN=[False]):
        wing.garage()
    y0, y1 = W.PLAY
    box((deep - 0.3, y1 - y0 - 0.3, 0.006), (wing.MID, (y0 + y1) / 2, 0), cloth("#A59C8C", 160.0, 0.2), bevel=0)
    with at(34.0, 27.3):  # a big rug between the games, with two benches and a long low table
        together.soft((4.0, 3.0, 1.1), 0.02, cloth("#6E8C86", 160.0, 0.22))
        together.soft((3.6, 2.6, 0.9), 0.022, cloth("#C9C3B6", 160.0, 0.22))
        box((2.4, 0.7, 0.06), (0, 0, 0.36), T.timber(), bevel=0.02)
        for s in (-1, 1):
            box((0.08, 0.5, 0.36), (s * 0.95, 0, 0), plain("#2A2B2D", 0.5), bevel=0)
    y0, y1 = W.GYM
    box((deep - 0.3, y1 - y0 - 0.3, 0.006), (wing.MID, (y0 + y1) / 2, 0), plain("#54585A", 0.8), bevel=0)
    wing.LEVEL[0] = 5
    wing.deck()
    way = W.THINGS["slide"][2]
    with part("noslide"):
        hive.rail((W.DECK[0], way - 0.5, DECK), (W.DECK[0], way + 0.5, DECK))


def yardless(size, *a, **k):
    if size[1] != 9.0:  # the drive outside isn't drawn in the app: there is no yard
        box(size, *a, **k)


def pantry():
    x, y = W.PANTRY
    with at(-x, -y):
        wing.pantry()


def podcast():
    x0, y0, x1, y1 = W.PODCAST
    with at(-(x0 + x1) / 2, -(y0 + y1) / 2):
        wing.podcast()


def barista():
    with at(-18.3, -56.75), swapped(wing, CUT=[False]):
        wing.barista()


def drone():
    with swapped(wing, CUT=[False]):
        wing.drone(0, 0, 0, 0)


def upstairs():
    x, y = W.UPPER
    with at(-x, -y, -DECK), swapped(wing, DRAWN=[False]), swapped(together, place=nothing):
        wing.upper()


def ultrawide():
    wing.curved("doc", 1, 1.0)


def hatch():
    x, y, _ = W.TOWER
    return x - 1.17, y - 1.17, x + 1.17, y + 1.17


def building():
    def floorless(size, loc, material, *a, **k):  # the app lays the floor itself, bay by bay; there is no yard outside
        if size[0] < 25 or size[1] < 25:
            with part("front") if size[1] < 0.4 and size[0] > 25 and loc[2] == 0 else contextlib.nullcontext():  # the near wall's foot
                box(size, loc, material, *a, **k)

    @contextlib.contextmanager
    def placed(x, y, *a, **k):  # the near wall is its own part: it moves out when the hall grows
        with at(x, y, *a, **k), part("front") if y == -0.9 else contextlib.nullcontext():
            yield
    with swapped(hive, box=floorless, at=placed, EASTWALL=False, SHAFT=hatch()):
        wing.PLAIN_SHELL(True)
    hive.frame(True)
    with part("walk"), hidden():
        for i in range(1, hive.BAYS + 1):
            hive.column(F.EAST - 0.3, min(i * hive.BAY, F.LONG - 0.4), hive.VALLEY - 1.2, i)


def inside():
    x0, y0, x1, y1 = hatch()
    with part("noterrace"), hidden():  # the roof is whole where the lift doesn't go up to it
        box((x1 - x0, y1 - y0, 0.16), ((x0 + x1) / 2, (y0 + y1) / 2, hive.PEAK - 0.1), plain("#8E8F8B", 0.9), bevel=0)
    for x in (F.EDGE, F.EAST - 0.3):
        with hidden(x > 0):
            box((0.16, F.LONG, 0.3), (x, F.LONG / 2, hive.RAIL), green(), bevel=0)
    together.gallery()
    hive.staircase()
    together.under()
    with swapped(both, training=lessons):
        together.upstairs()
    cage()
    with swapped(hive, DOOR=6.5):
        hive.door()


LIFT = 1.1
HOIST = (1.0, 0.7, 0.3)
PLATE = (2 * LIFT - 0.14, 2 * LIFT - 0.3)


def cage():
    def still(size, *a, **k):  # the platform is its own piece: it moves
        if size[0] not in PLATE:
            with part("noterrace") if size == HOIST else contextlib.nullcontext():  # with the terrace it is on top of the tower
                box(size, *a, **k)

    def pulley(*a, **k):
        with part("noterrace"):
            cyl(*a, **k)
    x0, y0, x1, y1 = F.PLACES["lift"]
    with at((x0 + x1) / 2, (y0 + y1) / 2, 0, 90), swapped(both, LIFT=(0, 0), CAGE=LIFT, lowsign=nothing, bot=nothing, box=still, cyl=pulley):
        both.lift()


def platform():
    box((PLATE[0], PLATE[0], 0.1), (0, 0, 0), old("#C9952A", "#6E4A2A", 0.66, 1.8)), box((PLATE[1], PLATE[1], 0.012), (0, 0, 0.1), plain("#5A5D5F", 0.5, 0.5), bevel=0)


def crane():
    """The girder; its rails belong to the building. Built with its middle line at y = 0."""
    with at(0, 3.1 - F.LONG), swapped(hive, box=lambda size, *a, **k: None if size[1] > 25 else box(size, *a, **k)):
        hive.crane(True)


def bay():
    """One more bay for a hall that grows: its roof tooth, both walls and its columns, from y = 0 to 6.8."""
    i, kind = 1, "whitewash"
    c, y0 = hive.BAY * (i + 0.5), hive.BAY * i
    with at(0, -y0):
        for x, away in ((F.WEST - 0.17, False), (F.EAST + 1.1, True)):
            edge = [(y0, 0), (y0 + hive.BAY, 0), (y0 + hive.BAY, hive.VALLEY), (hive.crest(i), hive.PEAK), (y0, hive.VALLEY)]
            panes = [(c, 0.95, 4.2, 3.0, 5, 3, False), (c, 5.9, 4.2, 6.2, 6, 7, True)] if not away else [(c, 0.95, 4.2, 9.8, 6, 11, True)]
            with hidden(away), at(x, 0, 0, 90):
                slab(edge, [(hall.arch if p[6] and p[3] > p[2] / 2 else hall.square)(*p[:4]) for p in panes], 0.34, paint.wall(kind, "y"), rot=(90, 0, 0))
                for p in panes:
                    hall.glazing(*p)
        with hidden():
            hive.tooth(i), hive.girder(y0 + hive.BAY)
        hive.column(F.EDGE, y0 + hive.BAY, hive.VALLEY - 1.2)
        box((0.34, hive.BAY, 0.34), (F.EAST + 0.17, c, 0), plain("#8D8A83", 0.85))
        for x in (F.EDGE, F.EAST - 0.3):
            with hidden(x > 0):
                box((0.16, hive.BAY, 0.3), (x, c, hive.RAIL), green(), bevel=0)


# ---- Floors, desks and the rest

def zone(name):
    def build():
        x, y = F.cell(*F.ZONES[name][0])
        with at(-x, -y), swapped(T, table=tables):
            {"hub": hub, "lounge": lounge, "spare": spare}.get(name, lambda: together.department(name))()
    return build


def hub():
    def both_boards():
        with part("boards"):
            wing.PLAIN_BOARDS()
        with part("led"):
            wing.ledwall()
    with swapped(together, screen=nothing, boards=both_boards), swapped(T, chair=nothing, clutter=nothing):
        together.hub()


def lounge():
    with swapped(together, dog=nothing):
        together.lounge()


def spare():
    """The tape is its own part: it lights up when HR opens a role."""
    with part("tape"):
        together.spare()
    with at(*F.NEXT_HIRE, 0, 20):  # the small "Next hire" stand
        cyl(0.16, 0.02, (0, 0, 0), black()), bar((0, 0, 0.02), (0, 0, 0.95), 0.016, black())
        box((0.62, 0.03, 0.4), (0, 0, 0.92), T.timber(), bevel=0.012), box((0.56, 0.012, 0.34), (0, -0.018, 0.95), plain("#F6F3EC", 0.6), bevel=0)
        write("NEXT", 0.1, plain("#2D3130", 0.7), (0, -0.026, 1.14), bold=0.6), write("HIRE", 0.1, plain("#2D3130", 0.7), (0, -0.026, 1.0), bold=0.6)


def charging():
    x0, y0, x1, y1 = F.PLACES["charging"]
    with at(-(x0 + x1) / 2, -(y0 + y1) / 2):
        with swapped(together, write=nothing):
            together.charging()


def pad_glow():
    together.ring_light()


def unpacking():
    x0, y0, x1, y1 = F.PLACES["unpacking"]
    mx, my = (x0 + x1) / 2, (y0 + y1) / 2
    with at(-mx, -my):
        w, d = x1 - x0, y1 - y0
        with at(mx, my):
            box((w, d, 0.003), (0, 0, 0.0036), plain(ACCENT["People & admin"], 0.6), bevel=0), box((w - 0.16, d - 0.16, 0.004), (0, 0, 0.0036), plain("#A9A69F", 0.5), bevel=0)
            for up, turn, size in ((0, 8, 0.92), (0.585, -14, 0.8)):
                with at(0.95, 0.92, 0.008 + up, turn, size):
                    T.crate()


def crate():
    """A robot hire's crate. The front is its own part: it folds down and is the ramp."""
    ply, edge = paint.wood("#CDB48C", "#B1946A"), paint.wood("#B1946A", "#927650", "z")
    box((1.25, 1.15, 0.12), (0, 0, 0), edge, bevel=0.004)
    for s in (-1, 1):
        box((0.03, 1.1, 1.62), (s * 0.59, 0, 0.12), ply)
        for y in (-0.5, 0.5):
            box((0.05, 0.1, 1.62), (s * 0.62, y, 0.12), edge)
    box((1.18, 0.03, 1.62), (0, 0.54, 0.12), ply)
    for z in (0.2, 0.92, 1.6):
        box((1.24, 0.05, 0.1), (0, 0.57, z), edge)
    with part("front"):  # standing; it turns about its foot, at y = -0.56 and z = 0.12
        box((1.18, 0.03, 1.5), (0, -0.56, 0.12), ply)
        for z in (0.3, 0.9, 1.45):
            box((1.1, 0.03, 0.05), (0, -0.59, z), edge)


def reception():
    together.reception()


def mat():
    box((1.7, 2.3, 0.004), (0, 0, 0), plain("#5A4636", 0.95), bevel=0), box((1.5, 2.1, 0.005), (0, 0, 0), cloth("#A08A68", 90.0, 0.35), bevel=0)
    write("WELCOME", 0.27, plain("#2D3130", 0.8), (0.0, 0, 0.007), rot=(0, 0, 90), bold=0.6)


def care():
    x0, y0, x1, y1 = F.PLACES["care"]
    with at(-(x0 + x1) / 2, -(y0 + y1) / 2):
        with swapped(together, write=nothing):
            together.care()


def deskplant(k):
    return lambda: T.bush(k, 0.24, ("#B5694C", "#2A2B2D", "#E9E0CC")[k])


def serverroom():
    """Glass on the hall side and at both ends; five racks along the wall. The lights are the app's: one for each live run."""
    x0, y0, x1, y1 = F.PLACES["server"]
    w, d, high = x1 - x0, y1 - y0, 2.6
    hive.panes((w / 2, -d / 2), (w / 2, d / 2), 0, high, (d / 2 - 0.6, d / 2 + 0.6), (0.03,))
    for y in (-d / 2, d / 2):
        hive.panes((-w / 2, y), (w / 2, y), 0, high, None, (0.03,))
    for k in range(6):  # two tiers of racks, the front one low, so that both rows of lights show
        with at(-0.9, (k - 2.5) * 0.92, 0, 90):
            box((0.84, 0.7, 2.1), (0, 0, 0), plain("#26282A", 0.4), bevel=0.012)
            for q in range(10):
                box((0.74, 0.02, 0.14), (0, -0.355, 0.12 + q * 0.19), plain("#3A3D40", 0.35, 0.4), bevel=0)
    with at(w / 2 + 0.03, 0, high - 0.36, 90):
        box((1.6, 0.03, 0.3), (0, 0, 0), plain("#33415C", 0.6), bevel=0.004), write("SERVERS", 0.17, plain("#F6F3EC", 0.6), (0, -0.02, 0.07), bold=0.55)


def glassdoor():
    """A sliding pane one metre wide and high; the app stretches it to its door."""
    s = black()
    box((1.0, 0.012, 1.0), (0, 0, 0), glass(mirror=0.9), bevel=0)
    for x in (-0.485, 0.485):
        box((0.03, 0.03, 1.0), (x, 0, 0), s, bevel=0)
    for z in (0.0, 0.985):
        box((1.0, 0.03, 0.015), (0, 0, z), s, bevel=0)
    box((0.02, 0.07, 0.16), (0.4, 0, 0.42), s, bevel=0)


def balcony():
    box((3.6, 3.0, 0.005), (0, 0, 0), cloth("#C9BBA3", 160.0, 0.2), bevel=0)
    with at(-1.2, 0, 0.005, -90):
        T.sofa(2)
        with at(0.5, 0.02, 0.44, 30):
            T.cushion("#C8962E", 0.42)
    with at(0.25, 0.95, 0.005, 145):
        T.armchair("#8E7A5E")
    with at(0.1, -0.2, 0.005):
        T.lowtable(0.4)
    with at(-1.3, 1.35, 0.005):  # the reading lamp
        cyl(0.15, 0.02, (0, 0, 0), black()), bar((0, 0, 0), (0, 0, 1.5), 0.014, black()), cyl(0.18, 0.24, (0, 0, 1.45), plain("#EFE3C8", 0.8), top=0.11)
    with at(-1.3, -1.45, 0.005):
        T.paddle(1)


def shipped():
    """Two oak ledges and the wall's name. The cards are the app's, one for each merged goal."""
    x0, _, x1, _ = F.PLACES["shipped"]
    for z in (0.0, 0.62):
        box((x1 - x0, 0.07, 0.03), (0, -0.05, z), T.timber(), bevel=0.004)
    write("SHIPPED", 0.24, plain("#F1EDE2", 0.6), (0, -0.02, 1.32), bold=0.55)


def card():
    box((0.56, 0.03, 0.46), (0, 0, 0), T.timber(), bevel=0.004), box((0.5, 0.008, 0.4), (0, -0.018, 0.03), plain("#FBF8EF", 0.7), bevel=0)


def desk_screen():
    with swapped(T, clutter=nothing):
        both.screen("doc", 1, 1.0)


def clutter(seed):
    return lambda: T.clutter(seed, "#5B5E62")


def dock(dept):
    return lambda: both.dock(ACCENT[dept])


def folder():
    box((0.32, 0.02, 0.24), (0, 0, 0), plain("#D8BE86", 0.6), bevel=0.004), box((0.29, 0.012, 0.25), (0, -0.004, 0.012), plain("#FBF8EF", 0.8), bevel=0)


def tray():
    box((0.4, 0.3, 0.02), (0, 0, 0), T.timber(), bevel=0.006)
    for s in (-1, 1):
        box((0.4, 0.015, 0.05), (0, s * 0.145, 0), T.timber(), bevel=0)
    box((0.29, 0.22, 0.03), (0, 0, 0.02), plain("#FBF8EF", 0.8), bevel=0)


def mug():
    cyl(0.04, 0.09, (0, 0, 0), plain("#F0EEE9", 0.35), bevel=0.004)


def laptop():
    box((0.32, 0.22, 0.014), (0, 0.02, 0), plain("#B9BABC", 0.35, 0.7)), box((0.32, 0.2, 0.008), (0, 0.17, 0.0), plain("#B9BABC", 0.35, 0.7), rot=(72, 0, 0))


def tablet():
    box((0.2, 0.27, 0.01), (0, 0, 0), plain("#26282A", 0.3))


def pendant():
    hive.pendant(0, 0)


def bot(role):
    """One robot in parts: the wheels, a mast that grows at a dock, and the body. Its arms and face are the app's."""
    def arms(w, z, pose, y=0.0):
        ANCHORS.setdefault(role, {})["arms"] = [round(v, 4) for v in (w, y, z)]

    def face(z, y, state, x=0):
        ANCHORS.setdefault(role, {})["face"] = [round(v, 4) for v in (x, y, z)]
        box((0.25, 0.03, 0.125), (x, y, z - 0.0625), plain("#17191B", 0.2), bevel=0.014, segments=3)

    def build():
        with part("base"):
            toolbots.wheels(team.accent(role)), toolbots.neck(0.2, 0.3, 0.09)
        with part("mast"):
            toolbots.neck(0.2, 0.56, 0.055)
        with part("body"), swapped(toolbots, arms=arms, face=face):
            toolbots.BOTS[role](team.accent(role), "work", "rest")
    return build


def arm_piece(long):
    """A steel rod along +z, `long` metres, with its joint."""
    def build():
        bar((0, 0, 0), (0, 0, long), 0.015, toolbots.metal(), 8), ball(0.022, (0, 0, 0), toolbots.metal())
    return build


def streettree(k):
    """A young lime tree beside the street: a trunk and a few large faceted crowns. It is only seen from afar."""
    def build():
        high = (6.2, 7.4)[k]
        bar((0, 0, 0), (0, 0, high * 0.55), 0.13, plain("#6B5B49", 0.95), 7)
        for i, (x, y, z, r) in enumerate(((0, 0, 0.7, 1.75), (0.85, 0.35, 0.6, 1.2), (-0.75, 0.55, 0.64, 1.25), (0.1, -0.85, 0.57, 1.15))):
            data = base.cached(("crown", i), lambda s: bmesh.ops.create_icosphere(s, subdivisions=2, radius=1), 0)
            base.put(data, plain(("#5F7D4B", "#6F8E57", "#557245", "#678551")[(i + k) % 4], 0.9), (x, y, high * z), (0, 0, 37 * i), (r, r, r * 0.86))
    return build


def streetlamp():
    s = plain("#2F3437", 0.5, 0.3)
    cyl(0.12, 0.5, (0, 0, 0), s, sides=10), bar((0, 0, 0.4), (0, 0, 5.2), 0.05, s, 8), bar((0, 0, 5.2), (0, 1.1, 5.4), 0.04, s, 6)
    box((0.24, 0.6, 0.08), (0, 1.1, 5.36), s, bevel=0), box((0.18, 0.5, 0.02), (0, 1.1, 5.34), glow("#FFE0B0", 2.2), bevel=0)


PIECES = {
    "building": building, "inside": inside, "bay": bay, "crane": crane, "platform": platform,
    "hour": clockhand(0.5, 0.07), "minute": clockhand(0.75, 0.045), "pendant": pendant,
    **{f"zone_{z}": zone(z) for z in F.ZONES},
    "charging": charging, "pad_glow": pad_glow, "unpacking": unpacking, "crate": crate, "mat": mat, "reception": reception, "outbox": together.shelf, "parcel": together.parcel, "care": care, "stool": lambda: T.stool(),
    "server_room": serverroom, "balcony": balcony, "shipped": shipped, "card": card,
    **{f"deskplant_{k}": deskplant(k) for k in range(3)},
    "desk_screen": desk_screen, "chair": lambda: T.chair(), "chair_lead": lambda: T.chair("#5A4636"), "desklamp": lambda: T.desklamp(False),
    **{f"clutter_{i}": clutter(i * 7 + 3) for i in range(6)}, **{f"dock_{KEYS[d]}": dock(d) for d in KEYS},
    "folder": folder, "tray": tray, "dog": lambda: people.dog(), "dog_nap": lambda: people.dog(True), "mug": mug, "laptop": laptop, "tablet": tablet,
    "arm": arm_piece(0.2), "hand": lambda: toolbots.hand((0, 0, 0)),
    **{f"bot_{r}": bot(r) for r in team.TEAM},
    "glassdoor": glassdoor, "longbench": lambda: together.longbench(), "streetlamp": streetlamp, **{f"streettree_{k}": streettree(k) for k in range(2)},
    "wing": eastwing, **{f"car_{c}": cars.CARS[c] for c in W.CARS},
    **{f"arcade_{k}": (lambda k=k: wing.arcade(k)) for k in range(4)}, "treadmill": lambda: wing.treadmill(0), "rower": wing.rower,
    "pool": wing.pool, "table_tennis": wing.tabletennis, "foosball": wing.foosball, "putting_green": wing.putting, "slide": wing.slide, "aquarium": wing.aquarium,
    "court": wing.court, "boxing_bag": wing.bag, "weights": wing.weights, "bench": wing.bench, "yoga": wing.yoga, "climbing_wall": wing.climbing,
    "karaoke": wing.karaoke, "nap_pod": lambda: wing.pod(False), "pantry": pantry, "booth": lambda: together.booth("#5D6B66"), "podcast": podcast,
    "terrace": wing.terrace, "zone_upper": upstairs, "barista": barista, "drone": drone, "frost": wing.frost, "curved_screen": ultrawide,
}


def anchors(folder):
    (folder / "anchors.json").write_text(json.dumps(ANCHORS, indent=1, sort_keys=True) + "\n")
