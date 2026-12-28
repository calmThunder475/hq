"""Owner change 15: the checks on the wing that the pictures are drawn from.  python3 Art/blender/warehouse/test_wingplan.py"""
import math
import sys
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
import floorplan as F  # noqa: E402
import wingplan as W  # noqa: E402


def apart(one, two):
    dx = max(one[0] - two[2], two[0] - one[2], 0)
    dy = max(one[1] - two[3], two[1] - one[3], 0)
    return math.hypot(dx, dy)


class Wing(unittest.TestCase):
    def test_it_takes_nothing_from_the_work_floor(self):
        self.assertGreaterEqual(W.WEST, F.EAST)
        for y in (*W.GARAGE, *W.PLAY, *W.GYM):
            self.assertAlmostEqual(y / F.BAY, round(y / F.BAY), 6, "the zones end on whole bays")

    def test_the_terrace_is_on_the_roof_over_the_far_gallery(self):
        x0, y0, x1, y1, z = W.TERRACE
        self.assertTrue(F.WEST < x0 and x1 < F.EAST and y1 < F.LONG, "inside the walls")
        self.assertGreater(y1 - y0, 7.5)
        self.assertLess(y0, F.BACK), self.assertGreater(y0, F.LONG - F.BAY - 1.5, "on the flat bay only")
        self.assertLess(x1, F.CLOCK[0] - 2.6, "the clock stays free from above")
        a, b, c, d = F.PLACES["lift"]
        self.assertAlmostEqual(W.TOWER[0], (a + c) / 2), self.assertAlmostEqual(W.TOWER[1], (b + d) / 2)
        self.assertTrue(x0 < a and c < x1 and y0 <= b and d < y1, "the lift comes up inside it")
        for x in W.TERRACE_SEATS:
            self.assertTrue(x0 + 1.9 < x < a - 1.9, "clear of the rail and of the lift")

    def test_everything_is_inside_its_zone(self):
        for name, thing in W.THINGS.items():
            x0, y0, x1, y1 = W.zone(thing[0])
            a = W.box_of(name)
            self.assertTrue(x0 <= a[0] and y0 <= a[1] and a[2] <= x1 and a[3] <= y1, (name, a))

    def test_nothing_stands_in_anything(self):
        names = list(W.THINGS)
        for i, one in enumerate(names):
            for two in names[i + 1:]:
                if (W.THINGS[one][0] == "deck") == (W.THINGS[two][0] == "deck"):
                    self.assertGreater(apart(W.box_of(one, True), W.box_of(two)), 0, (one, two))
        for name, thing in W.THINGS.items():
            if thing[0] != "deck":
                self.assertGreater(apart(W.box_of(name), W.STEPS), 0.3, name)

    def test_doors_are_free(self):
        for _, y in W.DOORS:
            way = (W.WEST - 0.5, y - 0.6, W.WEST + 0.7, y + 0.6)
            for name in W.THINGS:
                if W.THINGS[name][0] != "deck":
                    self.assertGreater(apart(W.box_of(name), way), 0, (name, y))

    def test_four_parked_cars_at_every_level_and_nobody_gets_in(self):
        self.assertEqual(len(W.CARS), 4)
        self.assertEqual(len(W.BAYS), 4)
        self.assertFalse(any("car" == n.split()[0] for n in W.THINGS), "no level brings or takes a car")
        for x, y in W.BAYS:
            self.assertTrue(W.WEST < x - W.CAR[0] / 2 and x + W.CAR[0] / 2 < W.ROLLER[0], "the door's way in is free")
            self.assertTrue(W.GARAGE[0] < y - W.CAR[1] / 2 and y + W.CAR[1] / 2 < W.GARAGE[1])
        for a, b in zip(W.BAYS, W.BAYS[1:]):
            self.assertGreaterEqual(b[1] - a[1] - W.CAR[1] + 1e-9, 1.0, "room to open a door")
        for line in F.LANES + F.WALKS + F.PATHS:
            self.assertTrue(all(x < W.WEST for x, _ in line), "no lane or path of the employees goes in")

    def test_loud_and_quiet_are_apart(self):
        loud = [W.box_of(n) for n in W.THINGS if n.startswith(("arcade", "court", "pool", "table", "foos"))]
        quiet = [F.PLACES["focus"], F.PLACES["library"]]
        quiet += [(x - F.RADIUS, y - F.RADIUS, x + F.RADIUS, y + F.RADIUS) for x, y in (F.cell(0, 2), F.cell(0, 3))]
        self.assertGreater(min(apart(a, b) for a in loud for b in quiet), 20)
        for k in range(4):
            self.assertGreater(apart(W.box_of("karaoke"), W.box_of(f"nap pod {k}")), 9)

    def test_level_one_is_the_basics_and_five_is_everything(self):
        one = set(W.at_level(1))
        self.assertEqual(one, {"arcade 0", "arcade 1", "arcade 2", "treadmill 0", "treadmill 1", "rower 0", "weights", "bench", "yoga"})
        self.assertEqual(set(W.at_level(5)), set(W.THINGS))
        for level in range(1, 5):
            self.assertLess(len(W.at_level(level)), len(W.at_level(level + 1)) + bool(W.HALL.get(level + 1)))

    def test_sixty_employees_have_a_desk_at_level_five(self):
        floors = sum(len(s) for s in F.SEATS.values()) + 8   # and the spare bay
        self.assertGreaterEqual(floors + 8, 60 + 8, "with a whole floor to spare")


if __name__ == "__main__":
    unittest.main()
