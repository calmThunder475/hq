"""Owner changes 11 and 12: the checks on the floor plan that the pictures are drawn from.  python3 Art/blender/warehouse/test_floorplan.py
HQBuildingTests has them again in Swift for the live layout engine, with random hires and looks."""
import ast
import math
import sys
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
import floorplan as F  # noqa: E402


def team():
    """role -> (department, default look), read from team.py without starting Blender."""
    tree = ast.parse((Path(__file__).parent / "team.py").read_text())
    table = next(n.value for n in tree.body if isinstance(n, ast.Assign) and n.targets[0].id == "TEAM")
    return {role: (row[1], row[2]) for role, row in ast.literal_eval(table).items()}


TEAM = team()


class Places(unittest.TestCase):
    def test_the_lane_reaches_everything(self):
        for name in [*F.ZONES, "lift", "charging", "unpacking", "outbox"]:
            self.assertLessEqual(F.lane_to(F.outline(name)), F.GAP / 2 + 0.05, name)

    def test_the_lane_is_one_piece_with_a_loop_around_the_hub(self):
        self.assertEqual(F.LANES[0][0], F.LANES[0][-1])
        self.assertTrue(F.inside(F.HUB, F.LANES[0][:-1]))
        joined, left = [F.LANES[0]], F.LANES[1:]
        while left:
            nxt = next((l for l in left if any(F.to_line(p, a, b) < F.LANE / 2 for one, two in (([l], joined), (joined, [l]))
                        for line in one for p in (line[0], line[-1]) for a, b in F.pieces(two))), None)
            self.assertIsNotNone(nxt, "a piece of lane that nothing leads to")
            joined.append(nxt)
            left.remove(nxt)

    def test_the_lane_never_crosses_a_floor_or_the_lounge_rug(self):
        for zone in F.ZONES:
            self.assertGreaterEqual(F.lane_to(F.outline(zone)), F.LANE / 2, zone)

    def test_the_lane_keeps_clear_of_the_stair(self):
        for a, b in F.pieces(F.LANES):
            self.assertGreaterEqual(F.to_line(F.STAIR, a, b), F.STAIR_OUT + F.LANE / 2 + 0.6)

    def test_a_walkway_meets_the_lane_only_at_a_painted_crossing(self):
        marks = F.crossings()
        self.assertGreaterEqual(len(marks), 4)
        for i, one in enumerate(marks):
            for two in marks[i + 1:]:
                self.assertGreater(math.dist(one[:2], two[:2]), 2)
        for a, b in F.pieces(F.WALKS + F.PATHS):  # step along it: in the lane only while crossing
            for k in range(201):
                p = (a[0] + (b[0] - a[0]) * k / 200, a[1] + (b[1] - a[1]) * k / 200)
                if min(F.to_line(p, c, d) for c, d in F.pieces(F.LANES)) < F.LANE / 2:
                    self.assertLess(min(math.dist(p, m[:2]) for m in marks), F.LANE, p)

    def test_product_sits_between_engineering_and_design(self):
        self.assertTrue(F.neighbours("product", "build"))
        self.assertTrue(F.neighbours("product", "design"))
        self.assertTrue(F.neighbours("build", "quality"))

    def test_people_and_admin_is_next_to_the_door_and_the_unpacking_spot(self):
        for place in ("door", "unpacking"):
            far = {z: F.apart(F.outline(z), F.outline(place)) for z in F.ZONES}
            self.assertEqual(min(far, key=far.get), "people", place)
        self.assertLess(F.apart(F.outline("door"), F.outline("unpacking")), 6)  # the outbox stands between them

    def test_the_lounge_is_at_the_tree_with_the_coffee_bar_next_to_it(self):
        far = {z: math.dist(F.cell(*F.ZONES[z][0]), F.STAIR) for z in F.ZONES}
        self.assertEqual(min(far, key=far.get), "lounge")
        self.assertLess(F.apart(F.outline("lounge"), F.outline("coffee")), 11.1)

    def test_the_lift_stops_by_the_meeting_room(self):
        others = {r: F.apart(F.outline("lift"), F.outline(r)) for r in F.UPSTAIRS}
        self.assertEqual(min(others, key=others.get), "meeting")
        self.assertLess(others["meeting"], 1.5)

    def test_the_spare_bay_is_empty_and_at_the_end_that_grows(self):
        self.assertNotIn("spare", F.SEATS)
        self.assertEqual(F.cell(*F.ZONES["spare"][0])[1], min(F.cell(*z[0])[1] for z in F.ZONES.values()))
        self.assertLess(abs(F.cell(*F.ZONES["spare"][0])[1] - F.GROWS_AT), F.STEP)

    def test_there_is_room_to_pass_even_with_the_spare_bay_full(self):
        zones = list(F.ZONES)
        for i, one in enumerate(zones):
            for two in zones[i + 1:]:
                self.assertGreaterEqual(F.apart(F.outline(one), F.outline(two)), F.PASS, (one, two))
        self.assertGreaterEqual(F.apart(F.outline("charging"), F.outline("design")), F.PASS)

    def test_the_outbox_is_by_the_door_and_on_the_lane(self):
        self.assertEqual(F.WAITS, "outbox")
        shelf = F.outline("outbox")
        self.assertLess(F.apart(shelf, F.outline("door")), 1)
        self.assertLess(F.apart(shelf, F.outline("unpacking")), 3)
        self.assertGreaterEqual(F.lane_to(shelf), F.LANE / 2)  # robots stop in front of the shelf, not in it

    def test_the_server_room_is_next_to_engineering_under_the_left_gallery(self):
        far = {z: F.apart(F.outline(z), F.outline("server")) for z in F.ZONES}
        self.assertEqual(F.ZONES[min(far, key=far.get)][1], "Engineering")
        self.assertLess(F.PLACES["server"][2], F.EDGE)

    def test_the_shipped_wall_is_under_the_clock(self):
        x0, y0, x1, y1 = F.PLACES["shipped"]
        self.assertTrue(x0 < F.CLOCK[0] < x1 and y1 == F.CLOCK[1])

    def test_the_balcony_is_on_the_left_gallery_at_the_door_end(self):
        self.assertIn("balcony", F.UPSTAIRS)
        self.assertLess(F.PLACES["balcony"][2], F.EDGE)
        self.assertLess(F.PLACES["balcony"][3], F.PLACES["training"][1])

    def test_the_next_hire_stand_is_in_the_spare_bay(self):
        self.assertTrue(F.inside(F.NEXT_HIRE, F.outline("spare")))

    def test_the_kitchen_and_the_coffee_bar_are_on_opposite_sides(self):
        self.assertLess(F.PLACES["kitchen"][2], F.EDGE)
        self.assertGreater(F.PLACES["coffee"][0], F.COLS[1])

    def test_quiet_and_loud_are_apart(self):
        x, y = F.cell(*F.ZONES["marketing"][0])
        loud = [F.outline(n) for n in ("lounge", "coffee", "kitchen")] + [corners(x + k[1], y + k[2], *k[3:]) for k in F.KIT["marketing"] if k[0] == "booth"]
        for quiet in ("library", "focus", "quality", "build"):
            for shape in loud:
                self.assertGreaterEqual(F.apart(F.outline(quiet), shape), F.PASS, quiet)

    def test_places_on_one_level_never_overlap(self):
        upstairs = [n for n in F.PLACES if n in F.UPSTAIRS]
        ground = [*F.ZONES, *(n for n in F.PLACES if n not in F.UPSTAIRS)]
        for names in (upstairs, ground):
            for i, one in enumerate(names):
                for two in names[i + 1:]:
                    self.assertGreater(F.apart(F.outline(one), F.outline(two)), 0, (one, two))

    def test_one_cell_and_one_name_for_each_zone(self):
        self.assertEqual(len({z[0] for z in F.ZONES.values()}), len(F.ZONES))
        self.assertEqual(len({z[2] for z in F.ZONES.values()}), len(F.ZONES))


ROUND_4 = 30.2 * 40.8


def corners(x, y, turn, half_w, half_d):
    return [(x + a, y + b) for a, b in (F.turned(i * half_w, j * half_d, turn) for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1)))]


def overlap(one, two):
    return F.apart(one, two) == 0 or F.inside(one[0], two) or F.inside(two[0], one)


class Space(unittest.TestCase):
    """Owner change 12."""

    def test_the_hall_is_at_least_half_as_large_again(self):
        area = (F.EAST - F.WEST) * F.LONG
        self.assertGreaterEqual(area, 1.5 * ROUND_4)
        spare = 1.5 * math.sqrt(3) * F.RADIUS ** 2
        self.assertGreaterEqual((area - spare) / len(TEAM), 10)

    def test_it_grew_by_whole_bays(self):
        self.assertEqual((F.BAY, F.LONG), (6.8, F.BAY * F.BAYS))
        self.assertGreater(F.BAYS, 6)

    def test_it_is_a_third_larger_than_before_change_22(self):
        self.assertGreaterEqual((F.EAST - F.WEST) * F.LONG, 1.3 * 39.7 * 54.4)
        self.assertGreaterEqual((F.EAST + 14 - F.WEST) * F.LONG, 1.3 * 53.7 * 54.4)   # with the wing

    def test_main_aisles_are_four_metres_wide_and_free(self):
        self.assertGreaterEqual(F.WALK, 4)
        self.assertGreaterEqual(F.PATH, 2.5)
        for a, b in F.pieces(F.WALKS):
            turn = math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))
            way = corners((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, turn, math.dist(a, b) / 2 - 0.01, F.WALK / 2 - 0.01)
            for name in [*F.ZONES, *(n for n in F.PLACES if n not in F.UPSTAIRS and n != "door")]:
                self.assertFalse(overlap(way, F.outline(name)), (name, a, b))

    def test_zones_are_apart(self):
        for i, one in enumerate(F.ZONES):
            for two in list(F.ZONES)[i + 1:]:
                self.assertGreaterEqual(F.apart(F.outline(one), F.outline(two)), 3, (one, two))

    def test_at_most_four_desks_a_pod_in_two_pods(self):
        for zone, seats in F.SEATS.items():
            self.assertEqual(len(seats), 2 if zone == "hub" else 8)
        self.assertEqual([len(ways) * 2 for _, _, ways in F.PODS], [4, 4])
        for zone in F.SEATS:
            if zone != "hub":
                left, right = F.tables(zone)[:2], F.tables(zone)[2:]
                for one in left:
                    for two in right:
                        self.assertGreater(F.apart(corners(*one, F.DESK[0] / 2, F.DESK[1] / 2), corners(*two, F.DESK[0] / 2, F.DESK[1] / 2)), 1.2)

    def test_there_is_room_behind_every_chair_and_dock(self):
        for zone, seats in F.SEATS.items():
            x, y = F.cell(*F.ZONES[zone][0])
            things = [corners(x + a, y + b, *rest) for a, b, *rest in (k[1:] for k in F.KIT.get(zone, ()))]
            if zone == "hub":
                things = [corners(x + a, y + b, t, 1.1, 0.1) for a, b, t in F.SCREENS]
            else:
                things += [corners(*t, F.DESK[0] / 2, F.DESK[1] / 2) for t in F.tables(zone)]
            chairs = []
            for seat in range(len(seats)):
                a, b, turn = F.desk(zone, seat)
                chairs.append((a, b, turn))
            for i, (a, b, turn) in enumerate(chairs):
                dx, dy = F.turned(0, -0.74 - F.BEHIND / 2, turn)
                free = corners(a + dx, b + dy, turn, 0.3, F.BEHIND / 2)
                others = [corners(c + F.turned(0, -0.4, t)[0], d + F.turned(0, -0.4, t)[1], t, 0.3, 0.3) for k, (c, d, t) in enumerate(chairs) if k != i]
                for thing in things + others:
                    self.assertFalse(overlap(free, thing), (zone, i, thing))

    def test_nothing_crowds_the_hub(self):
        things = [F.outline(n) for n in [*F.ZONES, *F.PLACES] if n != "hub" and n not in F.UPSTAIRS]
        self.assertGreaterEqual(min(F.apart(F.outline("hub"), t) for t in things), 4)

    def test_storage_charging_and_care_are_at_the_walls(self):
        for name in ("charging", "care", "server", "outbox", "unpacking"):
            x0, y0, x1, y1 = F.PLACES[name]
            self.assertLessEqual(min(x0 - F.WEST, y0, F.EAST - x1, F.LONG - y1), 1.5, name)

    def test_the_reception_is_by_the_door_and_belongs_to_people(self):
        x0, y0, x1, y1 = F.PLACES["reception"]
        far = {z: F.apart(F.outline(z), F.outline("reception")) for z in F.ZONES}
        self.assertEqual(min(far, key=far.get), "people")
        self.assertGreaterEqual(F.apart(F.outline("reception"), F.outline("charging")), 3)
        self.assertGreater(x0, F.WALKS[0][1][0] + F.WALK / 2, "the main aisle stays free")

    def test_lanes_run_along_the_aisles(self):
        beside = sum(math.dist(a, b) for a, b in F.pieces(F.LANES[1:3]))
        self.assertGreater(beside, 0.45 * sum(math.dist(a, b) for a, b in F.pieces(F.LANES)))

    def test_the_lane_is_wide_and_keeps_clear(self):
        self.assertEqual(F.LANE, 1.2)
        solid = [corners(*t, F.DESK[0] / 2, F.DESK[1] / 2) for z in F.SEATS if z != "hub" for t in F.tables(z)]
        for shape in solid:
            self.assertGreaterEqual(F.lane_to(shape), F.LANE / 2 + 0.6)
        marks = F.crossings()
        for lines, wide in ((F.WALKS, F.WALK), (F.PATHS, F.PATH)):
            for a, b in F.pieces(lines):
                for c, d in F.pieces(F.LANES):
                    for k in range(41):
                        p = (c[0] + (d[0] - c[0]) * k / 40, c[1] + (d[1] - c[1]) * k / 40)
                        if min(math.dist(p, m[:2]) for m in marks) > F.WALK / 2 + F.LANE / 2 + 0.9:
                            self.assertGreaterEqual(F.to_line(p, a, b) + 1e-6, wide / 2 + F.LANE / 2, p)   # along the aisle, never on it

    def test_the_spare_bay_takes_a_whole_team(self):
        self.assertGreaterEqual(sum(len(ways) * 2 for _, _, ways in F.PODS), 6)
        for t in F.tables("spare"):
            for c in corners(*t, F.DESK[0] / 2, F.DESK[1] / 2):
                self.assertTrue(F.inside(c, F.outline("spare")))

    def test_every_robot_has_a_pad_and_some_are_spare(self):
        self.assertGreater(2 * F.PADS, sum(look == "toolbot" for _, look in TEAM.values()))
        self.assertLess(F.apart(F.outline("care"), F.outline("charging")), 2)


class Team(unittest.TestCase):
    def test_everyone_has_one_desk_in_their_own_department(self):
        seats = [(role, zone) for zone, roles in F.SEATS.items() for role in roles if role]
        self.assertEqual(sorted(r for r, _ in seats), sorted(TEAM))
        for role, zone in seats:
            self.assertEqual(F.ZONES[zone][1], TEAM[role][0], role)

    def test_the_default_mix(self):
        self.assertEqual(TEAM["business_analyst"][1], "toolbot")

    def test_a_desk_follows_the_look_of_its_owner(self):
        self.assertEqual((F.fixture("human"), F.fixture("toolbot")), ("chair", "dock"))

    def test_where_people_and_robots_are(self):
        for night in (False, True):
            for role, (_, look) in TEAM.items():
                place, doing = F.where(role, look, night)
                if doing == "idle":
                    self.assertIn(place, F.rest_place(look, night), role)
                    self.assertEqual(place == "charging", look == "toolbot", role)
                elif doing in F.TASKS and place != "meeting":
                    self.assertEqual(place, "desk", role)

    def test_new_hires_arrive_their_own_way(self):
        for look, (role, place) in F.NEW.items():
            self.assertEqual(place, F.arrival(look))
        self.assertEqual((F.arrival("human"), F.arrival("toolbot")), ("door", "unpacking"))


if __name__ == "__main__":
    unittest.main()
