import Foundation

/// Places in the wing, and those of what the owner can switch off (owner changes 15 and 18).
extension Building {
    /// Where the owner stands before each item, and what it is called there.
    private struct Stand {
        let perk: Perk, name: String, spot: Spot
        init(_ perk: Perk, _ name: String, _ spot: Spot) { (self.perk, self.name, self.spot) = (perk, name, spot) }
    }
    private static let stands: [Stand] = [
        Stand(.boxingBag, "Boxing bag", Spot(Point(36.6, 51.8), facing: -40)),
        Stand(.pool, "Pool table", Spot(Point(31.8, 15.5))),
        Stand(.foosball, "Foosball", Spot(Point(33.6, 21.7), facing: 90)),
        Stand(.pantry, "Pantry", Spot(Point(-16.6, 14.3), facing: 90)),
        Stand(.phoneRow, "Phone booth row", Spot(Point(25.8, 32.4), facing: -80)),
        Stand(.barista, "Robot barista", Spot(Point(18.3, 54.0))),
        Stand(.tableTennis, "Table tennis", Spot(Point(36.8, 14.7))),
        Stand(.puttingGreen, "Putting green", Spot(Point(31.8, 34), facing: 60)),
        Stand(.climbingWall, "Climbing wall", Spot(Point(34.4, 57.2))),
        Stand(.napPods, "Nap pods", Spot(Point(38.9, 46.7), facing: -90, deck: .gallery)),
        Stand(.court, "Half court", Spot(Point(33.3, 43.2))), Stand(.aquarium, "Aquarium", Spot(Point(32.7, 38.7))),
        Stand(.karaoke, "Karaoke booth", Spot(Point(38.25, 31.7), facing: -90, deck: .gallery)),
        Stand(.podcast, "Podcast booth", Spot(Point(25.4, 55.0))),
        Stand(.slide, "Slide", Spot(Point(38.4, 34.4), facing: 90, deck: .gallery)),
        Stand(.terrace, "Roof terrace", Spot(Wing.liftDoor + Point(0, 0.5), deck: .roof)),
    ]

    var wingPlaces: [Destination] {
        var out = Wing.Zone.allCases.map { zone in
            Destination("wing-" + zone.rawValue, zone.title, zone == .deck ? .floors : .rooms, zone.stand)
        }
        out.append(
            Destination("wing-arcade", "Arcade", .rooms, Spot(Point(39.3, 17.6), facing: -90)))
        out += Self.stands.filter { perks.contains($0.perk) }.map {
            Destination($0.perk.rawValue, $0.name, .rooms, $0.spot)
        }
        return out
    }

    /// The wing's zones and the terrace, for "where am I".
    func considerWing(_ point: Point, _ deck: Deck, _ consider: (String, Double) -> Void) {
        func far(_ box: FloorPlan.Box) -> Double {
            hypot(max(box.left - point.x, 0, point.x - box.right), max(box.near - point.y, 0, point.y - box.far))
        }
        for zone in Wing.Zone.allCases where zone.floor == deck { consider(zone.title, far(zone.box)) }
        if deck == .roof { consider("Roof terrace", 0) }
    }
}
