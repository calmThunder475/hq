import AppKit
import CoreGraphics
import Foundation
import HQBuilding
import RealityKit

extension Stage {
    /// What the app draws over the picture, in points: the badges beside the floors and the marks over heads.
    public struct Overlay: Sendable {
        public struct Badge: Identifiable, Sendable {
            /// Nil for a zone where nobody has a desk: it carries its name alone.
            public let badge: ZoneBadge?
            public let zone: String
            public let name: [String]
            public let frame: CGRect
            public var id: String { zone }
        }
        public struct Mark: Identifiable, Sendable {
            public let sign: Sign
            public let frame: CGRect
            /// Over whose head it belongs. When the mark had to step aside, a thin line leads there.
            public let head: CGPoint
            public var id: String { sign.id }
            public var isAside: Bool { hypot(frame.midX - head.x, frame.midY - head.y) > frame.width }
        }
        public var badges: [Badge] = []
        public var marks: [Mark] = []
    }

    /// Badges stand on floor where nobody works. A mark that would cover anyone or another sign steps aside.
    public func overlay(_ size: CGSize, badgesShown: Bool) -> Overlay {
        var out = Overlay()
        let lens = camera.lens
        if badgesShown {
            // A badge has the same size on screen in every window, so in a small one it steps clear of the desks. Desks
            // stay where they are, so it doesn't move when people do.
            var kept = camera.view == .overview ? desks(size) + pauses(size) : silhouettes(size).map(\.frame)
            for item in plates() {
                guard let seen = lens.project(item.place, size) else { continue }
                let name = crowd.building.badgeName(item.zone)
                let frame = Self.free(CGRect(middle: seen.point, Self.size(of: item.badge, name)), kept, step: 6)
                kept.append(frame.insetBy(dx: -2, dy: -2))
                out.badges.append(.init(badge: item.badge, zone: item.zone, name: name, frame: frame))
            }
        }
        var taken = out.badges.map(\.frame) + silhouettes(size).map(\.frame)
        let picture = CGRect(origin: .zero, size: size)
        for sign in signs(badgesShown: badgesShown) {
            guard let seen = lens.project(sign.place, size) else { continue }
            let wide = max(18, min(34, 420 / seen.distance))
            let head = CGPoint(x: seen.point.x, y: seen.point.y - wide / 2 - 3)
            let frame = Self.free(CGRect(middle: head, CGSize(width: wide, height: wide)), taken, step: wide / 3)
            if picture.intersects(frame) { taken.append(frame) }
            out.marks.append(.init(sign: sign, frame: frame, head: head))
        }
        return out
    }

    /// The nearest free place, looking upward first.
    private static func free(_ wish: CGRect, _ taken: [CGRect], step: CGFloat) -> CGRect {
        for ring in 0..<24 {
            for turn in ring == 0 ? [0.0] : [0, 30, -30, 60, -60, 90, -90, 135, -135, 180] {
                let far = Double(ring) * step, angle = turn * .pi / 180
                let frame = wish.offsetBy(dx: sin(angle) * far, dy: -cos(angle) * far)
                if !taken.contains(where: { $0.intersects(frame) }) { return frame }
            }
        }
        return wish
    }

    /// Everyone in the picture, as the box around their body.
    func silhouettes(_ size: CGSize) -> [(id: String, frame: CGRect)] {
        crowd.figures.values.compactMap { figure in
            guard figure.presence > 0.5, isDrawn(figure.spot.deck), let body = bodies[figure.id] else { return nil }
            return outline(Vec(figure.spot.point, figure.height), body.top - 0.15, drop(figure), size)
                .map { (figure.id, $0) }
        }
    }

    /// Everyone at their own desk, whether they are there now or not.
    private func desks(_ size: CGSize) -> [CGRect] {
        crowd.building.workers.values.compactMap { worker in
            guard let desk = crowd.building.desk(of: worker.id), isDrawn(desk.spot.deck) else { return nil }
            let spot = FloorPlan.work(at: desk.spot, worker.look)
            let low = Vec(spot.point, spot.deck.height + Ways.rise(spot.point, spot.deck))
            return outline(low, (bodies[worker.id]?.top ?? 1.8) - 0.15, 0, size)
        }
    }

    /// Where people rest and where they wait for the owner.
    private func pauses(_ size: CGSize) -> [CGRect] {
        let perks = crowd.building.perks
        let open = FloorPlan.rests.filter { rest in
            rest.spot.deck <= .gallery && rest.perk.map(perks.contains) ?? true
        }
        let spots = open.map(\.spot) + (0..<12).map(FloorPlan.waiting)
        return spots.compactMap { outline(Vec($0.point, $0.deck.height), 1.65, 0, size) }
    }

    private func outline(_ low: Vec, _ top: Float, _ drop: Float, _ size: CGSize) -> CGRect? {
        let lens = camera.lens, larger: Float = camera.view == .overview ? 1.15 : 1
        let high = low + Vec(0, max(0.3, top * larger - drop), 0)
        guard let foot = lens.project(low, size), let head = lens.project(high, size) else { return nil }
        let half = 0.25 * Double(larger) * size.height / 2 / tan(lens.height(size) / 2) / foot.distance
        let left = min(foot.point.x, head.point.x) - half, right = max(foot.point.x, head.point.x) + half
        let above = min(foot.point.y, head.point.y), below = max(foot.point.y, head.point.y)
        return CGRect(x: left, y: above, width: right - left, height: below - above)
    }

    private struct Plate { let zone: String, badge: ZoneBadge?, place: Vec }

    /// From above, beside each floor. Inside, over the middle of the zones near the owner, the nearest first.
    private func plates() -> [Plate] {
        let named = nameplates().map { Plate(zone: $0.id, badge: nil, place: $0.place) }
        guard camera.view != .overview else {
            return badges().map { Plate(zone: $0.badge.id, badge: $0.badge, place: $0.place) } + named
        }
        let eye = camera.lens.eye, deck = camera.deck
        let staffed = badges().compactMap { item in
            crowd.building.cell(of: item.badge.id).flatMap { cell in
                cell.deck == deck
                    ? Plate(zone: item.badge.id, badge: item.badge, place: Vec(cell.center, deck.height + 2.7)) : nil
            }
        }
        let near =
            staffed
            + (deck == .hall ? named.map { Plate(zone: $0.zone, badge: nil, place: $0.place + Vec(0, 2, 0)) } : [])
        return near.filter { simd_distance($0.place, eye) < Self.sight }
            .sorted { simd_distance($0.place, eye) < simd_distance($1.place, eye) }
    }
    /// How far a name is worth reading, in metres.
    private static let sight: Float = 20

    /// The plate's size: the hexagon, the name, how many are busy, and the amber part. A zone without desks has its name.
    public static func size(of badge: ZoneBadge?, _ name: [String]) -> CGSize {
        let words = name.map { width($0) }.max() ?? 0
        guard let badge else { return CGSize(width: words + 14, height: 20) }
        return CGSize(width: size(of: badge).width + words + 9, height: 36)
    }
    public static let nameFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    private static func width(_ text: String) -> Double {
        (text as NSString).size(withAttributes: [.font: nameFont]).width.rounded(.up)
    }

    static func size(of badge: ZoneBadge) -> CGSize {
        let digits = Double(String(badge.busy).count), waiting = Double(String(badge.waiting).count)
        return CGSize(width: 38 + 16 + digits * 7 + (badge.waiting > 0 ? 20 + waiting * 7 : 0), height: 36)
    }
}

extension CGRect {
    init(middle: CGPoint, _ size: CGSize) {
        self.init(
            x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
    }
}
