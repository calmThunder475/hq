"""Owner change 15: the east wing (garage, play zone, gym) and what each office level adds. Numbers only, like `floorplan`, so
`test_wingplan.py` can check them; `wing.py` draws exactly this. In metres, on the hall's own axes."""
import floorplan as F

WEST, EAST, LONG = F.EAST, F.EAST + 14.0, F.LONG      # the wing carries the hall's roof on, behind a glass wall
GARAGE, PLAY, GYM = (0.0, 13.6), (13.6, 34.0), (34.0, LONG)   # from the entrance to the far wall: whole bays of 6.8 m
DECK_HIGH = 4.3
DECK = (29.4, 22.6, EAST - 0.2, 45.0)                 # the wing's mezzanine, on its outer side: x0, y0, x1, y1
STEPS = (32.4, 45.0, EAST - 0.3, 51.8)                # its stair, down to the gym
ROLLER = (27.2, 32.8, 4.0)                            # the car-sized door in the entrance wall: from, to, high
DOORS = (("garage", 12.6), ("play", 24.7), ("gym", 40.0))      # glass doors from the hall: which place, and where along the wall
CAR = (4.9, 2.1)                                      # the space a parked car takes
BAYS = tuple((23.4, 1.7 + 3.1 * k) for k in range(4))         # painted parking bays, noses to the glass
CARS = ("hypercar", "tourer", "classic", "offroader")  # all four at every level; they never move

LEVELS = ("Startup", "Growing", "Scale-up", "HQ", "Campus")
# what: (zone, x, y, half its width, half its depth, clear space around it, the level that brings it)
THINGS = {
    **{f"arcade {k}": ("play", 33.4, 15.0 + 0.95 * k, 0.45, 0.4, 0.0, 1 if k < 3 else 2) for k in range(8)},
    "pool table": ("play", 23.4, 17.3, 1.4, 0.78, 1.2, 2),
    "table tennis": ("play", 28.4, 17.3, 0.77, 1.37, 1.0, 3),
    "foosball": ("play", 23.4, 21.7, 0.75, 0.4, 0.8, 2),
    "putting green": ("play", 21.8, 28.9, 0.8, 3.6, 0.3, 3),
    "slide": ("play", 27.3, 27.6, 1.95, 1.95, 0.6, 5),
    "aquarium": ("play", 24.3, 33.6, 3.0, 0.35, 0.6, 4),
    "court": ("gym", 24.9, 39.4, 4.0, 4.2, 0.3, 4),
    **{f"treadmill {k}": ("gym", 21.9, 45.6 + 1.3 * k, 0.95, 0.45, 0.0, 1 if k < 2 else 2) for k in range(4)},
    **{f"rower {k}": ("gym", 24.7 + 1.2 * k, 46.4, 0.3, 1.2, 0.0, 1 if k < 1 else 2) for k in range(3)},
    "boxing bag": ("gym", 29.2, 46.2, 0.6, 0.6, 0.6, 2),
    "weights": ("gym", 31.5, 48.6, 0.35, 1.3, 0.0, 1),
    "bench": ("gym", 29.9, 49.2, 0.7, 0.35, 0.3, 1),
    "yoga": ("gym", 31.6, 39.4, 1.6, 2.6, 0.3, 1),
    "climbing wall": ("gym", 26.0, 53.0, 4.2, 1.3, 0.4, 3),
    "karaoke": ("deck", 31.9, 24.4, 1.6, 1.4, 0.3, 4),
    **{f"nap pod {k}": ("deck", 32.5, 36.6 + 2.2 * k, 1.1, 0.6, 0.0, 3) for k in range(4)},
}
# What the hall itself gets, for the note and the pictures
HALL = {
    2: ("pantry", "phone booths"), 3: ("sit-stand desks", "curved monitors", "robot barista", "roof terrace"),
    4: ("LED wall", "frosting meeting glass", "podcast booth", "coffee drone"), 5: ("VR pods", "second floor of desks"),
}
PANTRY = (-18.0, 14.2)
MORE_BOOTHS = ((19.3, 26.9), (19.3, 28.1), (19.3, 33.0))
PODCAST = (16.4, 49.0, 19.6, 51.7)
TERRACE = (-10.0, F.LONG + 0.5, 5.6, F.LONG + 7.0, 12.9)
UPPER = F.cell(2, 0)                                  # the second floor of desks stands over the spare bay
UPPER_HALF, UPPER_CUT = (4.5, 4.2), 1.0              # a wood platform with cut corners
UPPER_STEPS = (10.9, 2.9, 17.3, 4.1)                  # its stair along the front: down from the left end, clear of the lane
UPPER_LANDING = (9.8, 10.9)                           # where the stair arrives, along x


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
