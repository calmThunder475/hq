import AppKit
import CoreGraphics
import Foundation
import HQBuilding
import RealityKit

extension Stage {
    /// What the owner wants to see named (owner change 22).
    public struct Labels: Equatable, Sendable {
        /// The departments' badges (B).
        public var showsBadges = true
        /// The small names of places (View, Show place names).
        public var showsPlaces = false
        /// What the pointer is over: an employee's id, or a place's.
        public var hovered: Hover?
        /// Whose panel is open.
        public var chosen: String?
        public var names: [String: String] = [:]
        public init(
            showsBadges: Bool = true, showsPlaces: Bool = false, hovered: Hover? = nil, chosen: String? = nil,
            names: [String: String] = [:]
        ) {
            (self.showsBadges, self.showsPlaces) = (showsBadges, showsPlaces)
            (self.hovered, self.chosen, self.names) = (hovered, chosen, names)
        }
    }
    public enum Hover: Hashable, Sendable { case worker(String), place(String) }

    /// What the app draws over the picture, in points: the departments' badges, the names of places, and the tags over heads.
    public struct Overlay: Sendable {
        public struct Badge: Identifiable, Sendable {
            /// Nil for a place where nobody has a desk: it carries its name alone.
            public let badge: ZoneBadge?
            public let zone: String
            public let name: String
            public let frame: CGRect
            /// 1 for the nearest, less for those further off. One with somebody waiting for the owner never fades.
            public let strength: Double
            public var id: String { zone }
        }
        public struct Tag: Identifiable, Sendable {
            public let id: String
            public let mark: Doing.Mark?
            /// Nil for a mark alone.
            public let name: String?
            /// Others who wait in the same row, counted instead of named.
            public let more: Int
            public let frame: CGRect
            /// Over whose head it belongs. When the tag had to step aside, a thin line leads there.
            public let head: CGPoint
            public let strength: Double
            public var needsYou: Bool { mark == .waiting }
            public var isAside: Bool { hypot(frame.midX - head.x, frame.midY - head.y) > 34 }
        }
        public var badges: [Badge] = []
        public var tags: [Tag] = []
    }

    /// Badges stand on floor where nobody works. Whatever would cover anyone or another label steps aside.
    public func overlay(_ size: CGSize, _ labels: Labels = Labels()) -> Overlay {
        var out = Overlay()
        let lens = camera.lens, picture = CGRect(origin: .zero, size: size)
        // A badge has the same size on screen in every window, so in a small one it steps clear of the desks. Desks stay
        // where they are, so it doesn't move when people do.
        var kept = camera.view == .overview ? desks(size) + pauses(size) : silhouettes(size).map(\.frame)
        let seen = plates(labels).compactMap { item in lens.project(item.place, size).map { (item, $0) } }
        for (item, seen) in seen {
            let name = crowd.building.badgeName(item.zone)
            let wish = CGRect(middle: seen.point, Self.size(of: item.badge, name))
            let frame = Self.free(wish, kept, step: 6)
            kept.append(frame.insetBy(dx: -2, dy: -2))
            let strength = (item.badge?.waiting ?? 0) > 0 ? 1 : fade(seen.distance)
            out.badges.append(.init(badge: item.badge, zone: item.zone, name: name, frame: frame, strength: strength))
        }
        var taken = out.badges.map(\.frame) + silhouettes(size).map(\.frame)
        for wish in tags(labels) {
            guard let seen = lens.project(wish.place, size) else { continue }
            let wide = Self.size(of: wish)
            let head = CGPoint(x: seen.point.x, y: seen.point.y - wide.height / 2 - 3)
            let frame = Self.free(CGRect(middle: head, wide), taken, step: 6)
            if picture.intersects(frame) { taken.append(frame) }
            out.tags.append(
                .init(
                    id: wish.id, mark: wish.mark, name: wish.name, more: wish.more, frame: frame, head: head,
                    strength: wish.mark == .waiting ? 1 : fade(seen.distance)))
        }
        return out
    }

    /// From above, what is further off is paler: 1 at the nearest edge of the hall, 0.6 far behind it.
    private func fade(_ far: Double) -> Double {
        guard camera.view == .overview else { return max(0.6, min(1, 1.3 - far / 40)) }
        return max(0.6, min(1, 1.35 - far / 260))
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

    /// From above, a badge beside each department's floor. Inside, over the middle of the ones near the owner.
    private func plates(_ labels: Labels) -> [Plate] {
        let building = crowd.building, eye = camera.lens.eye, deck = camera.deck, isAbove = camera.view == .overview
        var out: [Plate] = []
        if labels.showsBadges {
            for badge in badges() {
                // The floor of that department that is nearest to the owner, on the floor that is shown.
                let zones = building.staffedZones.filter { building.badgeName($0) == building.badgeName(badge.id) }
                let cells = zones.compactMap { id in building.cell(of: id).map { (id: id, cell: $0) } }
                if isAbove {
                    guard let first = cells.first(where: { isShown($0.cell.deck) }) else { continue }
                    let spot = FloorPlan.badge(first.id, in: first.cell)
                    out.append(Plate(zone: badge.id, badge: badge, place: Vec(spot, first.cell.deck.height + 0.4)))
                } else {
                    let near = cells.filter { $0.cell.deck == deck }
                        .map { Vec($0.cell.center, deck.height + 2.7) }
                        .min { simd_distance($0, eye) < simd_distance($1, eye) }
                    guard let near, simd_distance(near, eye) < Self.sight else { continue }
                    out.append(Plate(zone: badge.id, badge: badge, place: near))
                }
            }
            if !isAbove { out.sort { simd_distance($0.place, eye) < simd_distance($1.place, eye) } }
        }
        return out
            + places(labels).map { place in
                Plate(zone: place, badge: nil, place: Vec(FloorPlan.nameplate(place), isAbove ? 0.3 : 2.1))
            }
    }
    /// How far a name is worth reading, in metres, and how near a place's own name appears on foot.
    private static let sight: Float = 20
    public static let nearby = 5.0

    private func isShown(_ deck: Deck) -> Bool { camera.level > .gallery ? deck == camera.level : deck <= .gallery }

    /// The places whose name is there now: under the pointer, within five metres on foot, or all of them when asked.
    private func places(_ labels: Labels) -> [String] {
        guard camera.view == .overview ? camera.level <= .gallery : camera.deck == .hall else { return [] }
        return ZoneBadge.names(crowd.building).filter { place in
            labels.showsPlaces || labels.hovered == .place(place)
                || (camera.view == .walk && FloorPlan.reach(of: place, from: camera.lens.eye.ground) <= Self.nearby)
        }
    }

    /// One for each department, with everyone of it who is busy and who waits.
    public func badges() -> [ZoneBadge] { ZoneBadge.departments(crowd.building, doing) }

    struct Wish { let id: String, mark: Doing.Mark?, name: String?, more: Int, place: Vec }

    /// Tags over heads: whoever needs the owner, whoever the owner points at or has chosen, who speaks in a meeting, and for
    /// a few seconds who comes or goes. Nobody else carries a name. A person who is stuck or asleep has the mark alone; a
    /// robot shows that on its face.
    private func tags(_ labels: Labels) -> [Wish] {
        var out: [Wish] = [], line: [Wish] = []
        for figure in crowd.figures.values.sorted(by: { $0.id < $1.id }) {
            guard figure.presence > 0.3, isDrawn(figure.spot.deck), let body = bodies[figure.id] else { continue }
            let mark = figure.doing.mark, isPointed = labels.hovered == .worker(figure.id) || labels.chosen == figure.id
            let isNamed =
                isPointed || mark == .waiting || passing[figure.id] != nil
                || (figure.doing.action == .talk && figure.isThere && isInMeeting(figure))
            let hasMark = mark != nil && (figure.look == .human || mark == .waiting)
            guard isNamed || hasMark else { continue }
            let name = labels.names[figure.id] ?? crowd.building.workers[figure.id].flatMap { Roster[$0.role]?.label }
            let wish = Wish(
                id: figure.id, mark: isPointed || hasMark ? mark : nil, name: isNamed ? name ?? figure.id : nil,
                more: 0,
                place: Vec(figure.spot.point, figure.height) + Vec(0, body.top - drop(figure), 0))
            if mark == .waiting, !isPointed, case .outbox = figure.doing.place, figure.isThere {
                line.append(wish)
            } else {
                out.append(wish)
            }
        }
        // A long row at the outbox gets one tag with the first name and how many more, not a pile of them.
        guard line.count > 2, let first = line.first else { return out + line }
        return out + [Wish(id: first.id, mark: first.mark, name: first.name, more: line.count - 1, place: first.place)]
    }

    private func isInMeeting(_ figure: Figure) -> Bool {
        if case .meeting = figure.doing.place { true } else { false }
    }

    /// Who comes and who goes, for a few seconds.
    func notePassing(_ seconds: Double) {
        for (id, left) in passing { passing[id] = left > seconds ? left - seconds : nil }
        for figure in crowd.figures.values where figure.presence < 0.99 && figure.presence > 0.01 {
            passing[figure.id] = Self.greeting
        }
    }
    static let greeting = 4.0

    /// What is under the pointer: someone, or a place that has a name.
    public func hover(_ point: CGPoint, _ size: CGSize) -> Hover? {
        if case .worker(let id) = hit(point, size) { return .worker(id) }
        guard camera.view == .overview ? camera.level <= .gallery : camera.deck == .hall,
            let floor = camera.lens.floor(point, size)?.ground
        else { return nil }
        return ZoneBadge.names(crowd.building).first { FloorPlan.reach(of: $0, from: floor) < 0.3 }.map(Hover.place)
    }

    /// The capsule's size: the icon, the name, and the counts that aren't zero.
    public static func size(of badge: ZoneBadge?, _ name: String) -> CGSize {
        guard let badge else { return CGSize(width: width(name) + 22, height: 24) }
        let counts = counts(badge).reduce(0) { $0 + 8 + width($1) }
        return CGSize(width: 11 + 18 + 5 + width(name) + counts + (badge.waiting > 0 ? 19 : 0) + 11, height: 26)
    }
    /// "3 working", "1 waiting": nothing for zero.
    public static func counts(_ badge: ZoneBadge) -> [String] {
        (badge.working > 0 ? ["\(badge.working) working"] : [])
            + (badge.waiting > 0 ? ["\(badge.waiting) waiting"] : [])
    }
    static func size(of tag: Wish) -> CGSize {
        guard let name = tag.name else { return CGSize(width: 24, height: 24) }
        return CGSize(width: width(words(tag.mark, name, tag.more)) + (tag.mark == nil ? 22 : 41), height: 24)
    }
    /// "Needs you: Tech lead and 2 more".
    public static func words(_ mark: Doing.Mark?, _ name: String, _ more: Int) -> String {
        let who = more > 0 ? "\(name) and \(more) more" : name
        return mark == .waiting ? "Needs you: \(who)" : who
    }
    public static let nameFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    private static func width(_ text: String) -> Double {
        (text as NSString).size(withAttributes: [.font: nameFont]).width.rounded(.up)
    }
}

extension CGRect {
    init(middle: CGPoint, _ size: CGSize) {
        self.init(
            x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
    }
}
