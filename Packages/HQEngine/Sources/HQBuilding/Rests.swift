import Foundation

// MARK: Breaks

extension FloorPlan {
    /// Every place for a break: the hall's own, then the wing's, the terrace's and the others an item brings. A place's
    /// number never changes.
    public static let rests: [Rest] = breaks + wingRests

    private static let wingRests: [Rest] = {
        func stand(
            _ x: Double, _ y: Double, _ turn: Double, _ place: String, _ pose: String, _ perk: Perk? = nil,
            height: Double = 0, deck: Deck = .hall, kind: Rest.Kind = .active
        ) -> Rest {
            Rest(
                spot: Spot(Point(x, y), facing: turn, deck: deck), place: place, sits: false, pose: pose,
                height: height, kind: kind, perk: perk)
        }
        func sit(
            _ x: Double, _ y: Double, _ turn: Double, _ place: String, _ perk: Perk?, deck: Deck = .gallery,
            pose: String? = nil,
            kind: Rest.Kind = .quiet
        ) -> Rest {
            Rest(
                spot: Spot(Point(x, y), facing: turn, deck: deck), place: place, sits: true, pose: pose, kind: kind,
                perk: perk)
        }
        var out = (0..<4).map {
            stand(30.35, 52.4 + 1.3 * Double($0), 90, "gym", "run", $0 < 2 ? nil : .machines, height: 0.19)
        }
        out += (0..<8).map {
            stand(40.95, 15 + 0.95 * Double($0), -90, "play", "stand_type", $0 < 3 ? nil : .arcadeRow, kind: .quiet)
        }
        out += (0..<3).map {
            sit(
                33.1 + 1.2 * Double($0), 53.2, 0, "gym", $0 < 1 ? nil : .machines, deck: .hall, pose: "row",
                kind: .active)
        }
        out += [
            stand(40.1, 46.2, 90, "gym", "stretch"), stand(40.1, 47.9, 90, "gym", "stretch"),
            sit(39.25, 38.2, -60, "mezzanine", nil, deck: .gallery),
            sit(40.95, 38.2, 60, "mezzanine", nil, deck: .gallery),
            stand(37.6, 52.15, 0, "gym", "punch", .boxingBag),
            stand(29.75, 17.2, -90, "play", "cue", .pool), stand(32.8, 18.75, 160, "play", "mug", .pool, kind: .quiet),
            stand(31.8, 20.95, 0, "play", "stand_type", .foosball),
            stand(31.8, 22.45, 180, "play", "stand_type", .foosball),
            stand(36.8, 15.5, 0, "play", "punch", .tableTennis), stand(36.8, 19.1, 180, "play", "punch", .tableTennis),
            stand(29.85, 33.1, -90, "play", "putt", .puttingGreen, height: 0.05),
            stand(37.1, 59.4, 0, "gym", "climb", .climbingWall, height: 2.3),
            stand(34.2, 45.6, 15, "gym", "shoot", .court), stand(31.5, 47.2, -60, "gym", "stand", .court, kind: .quiet),
            stand(32, 39.3, 0, "play", "mug", .aquarium, kind: .quiet),
            stand(41.1, 31.45, 0, "karaoke", "talk", .karaoke, deck: .gallery, kind: .quiet),
            stand(-17.3, 14.0, 90, "pantry", "mug", .pantry, kind: .quiet),
        ]
        out += (0..<4).map {
            sit(40.9, 43.4 + 2.2 * Double($0), -90, "nap pods", .napPods, deck: .gallery, pose: "nap", kind: .nap)
        }
        for group in Wing.seats {
            out += [-0.45, 0.45].map { sit(group.x + $0, group.y + 1.06, 180, "terrace", .terrace, deck: .roof) }
            out += [(-1.3, -70.0), (1.3, 70)].map {
                sit(group.x + $0.0, group.y - 0.5, $0.1, "terrace", .terrace, deck: .roof)
            }
        }
        return out
    }()

    /// The numbers of the places someone can take, in the order they fill up.
    static func order(_ perks: Set<Perk>, _ kind: Rest.Kind?) -> [Int] {
        let open = rests.indices.filter { rests[$0].perk.map(perks.contains) ?? true }
        let own = open.filter { $0 < breaks.count }, more = open.filter { $0 >= breaks.count && rests[$0].kind != .nap }
        switch kind {
        // Work is coming: they stay in the hall, close to their desk.
        case nil: return own
        case .nap: return open.filter { rests[$0].kind == .nap }
        case .active: return more.filter { rests[$0].kind == .active } + own
        case .quiet:
            // The hall and the wing by turns, a step apart in each, so that the first few don't all share one corner.
            let spread = stride(from: 0, to: more.count, by: 5).flatMap { $0..<min($0 + 1, more.count) }
            let rest = more.indices.filter { !spread.contains($0) }
            let wing = (spread + rest).map { more[$0] }
            var out: [Int] = []
            for index in 0..<max(wing.count, (own.count + 1) / 2) {
                out += own.dropFirst(index * 2).prefix(2)
                out += wing.dropFirst(index).prefix(1)
            }
            return out
        }
    }
}
