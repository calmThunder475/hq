"""Owner change 15: the east wing (garage, play zone, gym) and what each office level adds. Numbers only, like `floorplan`, so
`test_wingplan.py` can check them; `wing.py` draws exactly this. In metres, on the hall's own axes."""
import floorplan as F

WEST, EAST, LONG = F.EAST, F.EAST + 14.0, F.LONG      # the wing carries the hall's roof on, behind a glass wall
GARAGE, PLAY, GYM = (0.0, 13.6), (13.6, 40.8), (40.8, LONG)   # from the entrance to the far wall: whole bays of 6.8 m
DECK_HIGH = 5.0
DECK = (37.8, 29.4, EAST - 0.2, 51.8)                 # the wing's mezzanine, on its outer side: x0, y0, x1, y1
STEPS = (40.8, 51.8, EAST - 0.3, 58.6)                # its stair, down to the gym
ROLLER = (35.6, 41.2, 4.0)                            # the car-sized door in the entrance wall: from, to, high
DOORS = (("garage", 12.6), ("play", 24.7), ("gym", 46.8))      # glass doors from the hall: which place, and where along the wall
CAR = (4.9, 2.1)                                      # the space a parked car takes
BAYS = tuple((31.8, 1.7 + 3.1 * k) for k in range(4))         # painted parking bays, noses to the glass
CARS = ("hypercar", "tourer", "classic", "offroader")  # all four at every level; they never move

LEVELS = ("Startup", "Growing", "Scale-up", "HQ", "Campus")
# what: (zone, x, y, half its width, half its depth, clear space around it, the level that brings it)
THINGS = {
    **{f"arcade {k}": ("play", 41.8, 15 + 0.95 * k, 0.45, 0.4, 0.0, 1 if k < 3 else 2) for k in range(8)},
    "pool table": ("play", 31.8, 17.3, 1.4, 0.78, 1.2, 2),
    "table tennis": ("play", 36.8, 17.3, 0.77, 1.37, 1.0, 3),
    "foosball": ("play", 31.8, 21.7, 0.75, 0.4, 0.8, 2),
    "putting green": ("play", 30.2, 35.7, 0.8, 3.6, 0.3, 3),
    "slide": ("play", 35.7, 34.4, 1.95, 1.95, 0.6, 5),
    "aquarium": ("play", 32.7, 40.4, 3.0, 0.35, 0.6, 4),
    "court": ("gym", 33.3, 46.2, 4.0, 4.2, 0.3, 4),
    **{f"treadmill {k}": ("gym", 30.3, 52.4 + 1.3 * k, 0.95, 0.45, 0.0, 1 if k < 2 else 2) for k in range(4)},
    **{f"rower {k}": ("gym", 33.1 + 1.2 * k, 53.2, 0.3, 1.2, 0.0, 1 if k < 1 else 2) for k in range(3)},
    "boxing bag": ("gym", 37.6, 53, 0.6, 0.6, 0.6, 2),
    "weights": ("gym", 39.9, 55.4, 0.35, 1.3, 0.0, 1),
    "bench": ("gym", 38.3, 56, 0.7, 0.35, 0.3, 1),
    "yoga": ("gym", 40, 46.2, 1.6, 2.6, 0.3, 1),
    "climbing wall": ("gym", 34.4, 59.8, 4.2, 1.3, 0.4, 3),
    "karaoke": ("deck", 40.3, 31.2, 1.6, 1.4, 0.3, 4),
    **{f"nap pod {k}": ("deck", 40.9, 43.4 + 2.2 * k, 1.1, 0.6, 0.0, 3) for k in range(4)},
}
# What the hall itself gets, for the note and the pictures
HALL = {
    2: ("pantry", "phone booths"), 3: ("sit-stand desks", "curved monitors", "robot barista", "roof terrace"),
    4: ("LED wall", "frosting meeting glass", "podcast booth", "coffee drone"), 5: ("VR pods", "second floor of desks"),
}
PANTRY = (-18.0, 14.2)
MORE_BOOTHS = ((27.7, 31.6), (27.7, 32.8), (27.7, 34.0))
PODCAST = (24.8, 55.8, 28.0, 58.5)
TERRACE = (-13.0, F.LONG - 8.2, 4.1, F.LONG - 0.1, 17.3)  # on the flat last bay of the roof, beside the clock
TOWER = (0.5, F.PLACES["lift"][1] + 1.1, 3.7)             # the lift's shaft goes up through it: its middle and how high it stands there
TERRACE_SEATS = (-9.6, -4.4)                          # two groups, 4.6 m from its near edge
TERRACE_PLANTS = ((-12.3, 7.4), (-7.0, 7.4), (-1.6, 7.4), (3.3, 7.4), (3.3, 1.0))  # x, and metres from the near edge
UPPER = F.cell(2, 0)                                  # the second floor of desks stands over the spare bay
UPPER_HALF, UPPER_CUT = (4.5, 4.2), 1.0              # a wood platform with cut corners
UPPER_STEPS = (15.63, 4.1, 22.03, 5.3)                  # its stair along the front: down from the left end, clear of the lane
UPPER_LANDING = (14.53, 15.63)                           # where the stair arrives, along x


def zone(name):
    if name == "deck":
        return DECK
    y0, y1 = {"garage": GARAGE, "play": PLAY, "gym": GYM}[name]
    return WEST, y0, EAST, y1


def box_of(what, clear=False):
    _, x, y, w, d, more, _ = THINGS[what]
    more = more if clear else 0
    return x - w - more, y - d - more, x + w + more, y + d + more


def at_level(level):
    return [name for name, thing in THINGS.items() if thing[-1] <= level]
