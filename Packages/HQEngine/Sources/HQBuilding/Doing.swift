import Foundation

/// What one employee does now, and where. Everything here follows from an `OfficeScene`; nothing is random.
public struct Doing: Hashable, Sendable {
    public enum Place: Hashable, Sendable {
        case desk
        /// The place in the outbox's queue.
        case outbox(Int)
        case meeting(Int)
        case training(Int)
        /// Beside another employee's desk.
        case visiting(String)
        case rest(Int)
        case charging(Int)
        case home
    }

    public enum Action: String, Hashable, Sendable, CaseIterable {
        /// Hands on the keys, eyes on the screen, hand on the chin.
        case type, read, think
        /// At the desk with nothing new to show: the run is quiet, or work is paused.
        case still, sitBack
        case wait, talk, listen, learn, look
        case stuck, sleep, unknown
        case rest
    }

    public enum Mark: String, Hashable, Sendable { case waiting, stuck, asleep, unknown }

    public var place: Place
    public var action: Action
    public var mark: Mark?
    /// The parcel in their hands.
    public var parcel: String?
    /// Only someone with no task at all may stretch, sip or tidy.
    public var mayIdle = false

    public init(_ place: Place, _ action: Action, mark: Mark? = nil, parcel: String? = nil, mayIdle: Bool = false) {
        self.place = place
        self.action = action
        self.mark = mark
        self.parcel = parcel
        self.mayIdle = mayIdle
    }

    /// Whether they count as busy on their zone's badge.
    public var isBusy: Bool {
        switch action {
        case .type, .read, .think, .still, .talk, .listen, .learn: true
        default: false
        }
    }
}

/// Something that happens once.
public enum Moment: Hashable, Sendable {
    case handover(from: String, next: String)
    case mishap(worker: String)
    /// A card goes up, the clock chimes, and these two celebrate.
    case shipped(goal: String, celebrating: [String])
    case trained(String)
}

/// Turns what is going on into what everyone does. It remembers only who has which place, so that nobody swaps sofas,
/// and what it has already shown, so that nothing plays twice.
public struct OfficeDay: Sendable {
    /// A run that has sent nothing for this long, with no tool running, does nothing new.
    public static let quiet: TimeInterval = 30
    /// How long an error keeps QA at the desk.
    static let visit: TimeInterval = 90

    private enum Queue: Hashable { case outbox, meeting, training, rest, charging }
    /// Whose break is active, or a nap; everyone else's is quiet.
    private var kinds: [String: FloorPlan.Rest.Kind] = [:]
    private var places: [Queue: [Int: String]] = [:]
    private struct Seen {
        var handovers: Set<String>
        var mishaps: Set<String>
        var shipped: Set<String>
        var training: Set<String>
    }
    private var seen: Seen?

    public init() {}

    public mutating func update(
        _ scene: OfficeScene, _ workers: [Worker], evening: Bool, now: Date, perks: Set<Perk> = []
    ) -> (doing: [String: Doing], moments: [Moment]) {
        var out: [String: Doing] = [:]
        let facts = Facts(scene, now)
        for worker in workers { out[worker.id] = facts.doing(worker, evening: evening) }
        // QA comes over to look at an error, if QA has no task and it isn't QA's own.
        if let qa = workers.first(where: { $0.role == "qa_engineer" }), out[qa.id]?.mayIdle == true,
            let mishap = scene.mishaps.last(where: { $0.worker != qa.id && now.timeIntervalSince($0.date) < Self.visit }
            ),
            out[mishap.worker]?.place == .desk
        {
            out[qa.id] = Doing(.visiting(mishap.worker), .look)
        }
        let naps = FloorPlan.order(perks, .nap).count
        kinds = out.compactMapValues { doing in
            guard case .rest = doing.place else { return nil }
            return doing.mayIdle ? .quiet : nil
        }
        for (id, kind) in facts.breaks(naps: naps > 0)
        where out[id]?.mayIdle == true && kinds[id] != nil || facts.mayNap(id, out[id], workers) {
            kinds[id] = kind
            if kind == .nap { out[id] = Doing(.rest(0), .rest, mayIdle: out[id]?.mayIdle ?? false) }
        }
        seat(&out, workers, perks)
        return (out, moments(scene, workers))
    }

    /// Gives everyone at a shared place their own spot, and keeps it as long as they stay.
    private mutating func seat(_ doing: inout [String: Doing], _ workers: [Worker], _ perks: Set<Perk>) {
        func queue(_ place: Doing.Place) -> Queue? {
            switch place {
            case .outbox: .outbox
            case .meeting: .meeting
            case .training: .training
            case .rest: .rest
            case .charging: .charging
            default: nil
            }
        }
        for (name, taken) in places {
            places[name] = taken.filter { doing[$0.value].flatMap { queue($0.place) } == name }
        }
        // A place that was switched off, or that is for another kind of break, is given up.
        let orders = Dictionary(
            uniqueKeysWithValues: [FloorPlan.Rest.Kind?.none, .quiet, .active, .nap].map {
                ($0, FloorPlan.order(perks, $0))
            })
        places[.rest] = places[.rest]?.filter { number, id in
            guard FloorPlan.rests.indices.contains(number) else { return false }
            return orders[kinds[id]]?.contains(number) == true
        }
        for worker in workers {
            guard let wanted = doing[worker.id]?.place, let name = queue(wanted) else { continue }
            var taken = places[name] ?? [:]
            // People and robots have their own side of the meeting table, so their numbers are apart.
            let first = name == .meeting && worker.look == .toolbot ? 1000 : 0
            let mine = taken.first { $0.value == worker.id }?.key
            let isRest = name == .rest, order = isRest ? orders[kinds[worker.id]] ?? [] : []
            let next =
                isRest
                ? (order + (orders[nil] ?? [])).first { taken[$0] == nil } ?? FloorPlan.rests.count + taken.count
                : (first...).first { taken[$0] == nil } ?? first
            let spot = mine ?? next
            taken[spot] = worker.id
            places[name] = taken
            let number = spot % 1000
            switch name {
            case .outbox: doing[worker.id]?.place = .outbox(number)
            case .meeting: doing[worker.id]?.place = .meeting(number)
            case .training: doing[worker.id]?.place = .training(number)
            case .rest: doing[worker.id]?.place = .rest(number)
            case .charging: doing[worker.id]?.place = .charging(number)
            }
        }
    }

    /// What is new since the last look. The first look shows nothing: a relaunch never repeats a celebration.
    private mutating func moments(_ scene: OfficeScene, _ workers: [Worker]) -> [Moment] {
        let now = Seen(
            handovers: Set(scene.handovers.map(\.id)), mishaps: Set(scene.mishaps.map(\.id)),
            shipped: Set(scene.shipped.map(\.id)), training: scene.training
        )
        defer {
            seen = Seen(
                handovers: now.handovers.union(seen?.handovers ?? []), mishaps: now.mishaps.union(seen?.mishaps ?? []),
                shipped: now.shipped.union(seen?.shipped ?? []), training: now.training
            )
        }
        guard let seen else { return [] }
        let known = Dictionary(uniqueKeysWithValues: workers.map { ($0.id, $0.look) })
        var out: [Moment] = []
        for one in scene.handovers where !seen.handovers.contains(one.id) && one.from != one.next {
            if known[one.from] != nil, known[one.next] != nil { out.append(.handover(from: one.from, next: one.next)) }
        }
        for one in scene.mishaps where !seen.mishaps.contains(one.id) { out.append(.mishap(worker: one.worker)) }
        for one in scene.shipped where !seen.shipped.contains(one.id) {
            let team = one.workers.filter { known[$0] != nil }
            let person = team.first { known[$0] == .human }, robot = team.first { known[$0] == .toolbot }
            let pair = [person, robot].compactMap { $0 }
            let two = pair.count == 2 ? pair : Array(team.prefix(2))
            out.append(.shipped(goal: one.id, celebrating: two))
        }
        out += seen.training.subtracting(now.training).sorted().map(Moment.trained)
        return out
    }
}

/// The scene, looked up by employee.
private struct Facts {
    let scene: OfficeScene
    let now: Date
    let runs: [String: OfficeScene.Run]
    let jobs: [String: [OfficeScene.Job]]
    let parcels: [String: OfficeScene.Parcel]
    let meeting: Set<String>

    init(_ scene: OfficeScene, _ now: Date) {
        self.scene = scene
        self.now = now
        // Someone with two runs shows the one heard from last.
        runs = Dictionary(scene.runs.map { ($0.worker, $0) }) { $0.heard >= $1.heard ? $0 : $1 }
        jobs = Dictionary(grouping: scene.jobs, by: \.worker)
        parcels = Dictionary(scene.parcels.map { ($0.worker, $0) }) { first, _ in first }
        meeting = Set(scene.meetings.flatMap(\.workers))
    }

    func doing(_ worker: Worker, evening: Bool) -> Doing {
        if scene.training.contains(worker.id) { return Doing(.training(0), .learn) }
        let run = runs[worker.id]
        if meeting.contains(worker.id) { return Doing(.meeting(0), run == nil ? .listen : .talk) }
        if let run { return Doing(.desk, action(run)) }
        if scene.asking.contains(worker.id) { return Doing(.visiting("ceo"), .talk) }
        if let parcel = parcels[worker.id] {
            return Doing(.outbox(0), .wait, mark: .waiting, parcel: parcel.id)
        }
        let mine = jobs[worker.id] ?? []
        if let doing = held(mine) { return doing }
        return resting(worker, evening: evening, free: mine.isEmpty)
    }

    /// Whoever finished a long task a short while ago plays or trains, and after two hours of work sleeps a little; paused
    /// people sleep too, where there are pods. Everyone else's break is a quiet one.
    func breaks(naps: Bool) -> [String: FloorPlan.Rest.Kind] {
        var out: [String: FloorPlan.Rest.Kind] = [:]
        for one in scene.finishes where jobs[one.worker] == nil {
            let isNap = naps && one.seconds >= 2 * 3600, ago = now.timeIntervalSince(one.date)
            guard one.seconds >= 30 * 60, ago >= 0, ago < (isNap ? 30 : 20) * 60 else { continue }
            out[one.worker] = isNap ? .nap : .active
        }
        guard naps else { return out }
        for job in scene.jobs where job.state == .paused || (scene.paused && job.state == .working) {
            out[job.worker] = .nap
        }
        return out
    }

    /// Only someone who sits back at the desk because their work is paused; a robot stays there.
    func mayNap(_ id: String, _ doing: Doing?, _ workers: [Worker]) -> Bool {
        doing?.action == .sitBack && workers.contains { $0.id == id && $0.look == .human }
    }

    /// The desk shows what the run's last event says. A quiet run does nothing new.
    private func action(_ run: OfficeScene.Run) -> Doing.Action {
        if !run.toolRunning, now.timeIntervalSince(run.heard) > OfficeDay.quiet { return .still }
        switch run.activity {
        case .reading: return .read
        case .typing: return .type
        case .thinking: return .think
        }
    }

    /// A task with no live run: stuck, asleep, or between two runs.
    private func held(_ mine: [OfficeScene.Job]) -> Doing? {
        let states = Set(mine.map(\.state))
        if states.contains(.stuck) { return Doing(.desk, .stuck, mark: .stuck) }
        if states.contains(.asleep) { return Doing(.desk, .sleep, mark: .asleep) }
        if states.contains(.unknown) { return Doing(.desk, .unknown, mark: .unknown) }
        if states.contains(.paused) { return Doing(.desk, .sitBack) }
        if states.contains(.working) { return Doing(.desk, scene.paused ? .sitBack : .still) }
        if states.contains(.waiting) { return Doing(.outbox(0), .wait, mark: .waiting) }
        return nil
    }

    private func resting(_ worker: Worker, evening: Bool, free: Bool) -> Doing {
        if worker.look == .toolbot { return Doing(.charging(0), .rest, mayIdle: free) }
        return Doing(evening ? .home : .rest(0), .rest, mayIdle: free)
    }
}

/// A department's badge: how many of its people are busy, and how many of them wait for the owner.
public struct ZoneBadge: Hashable, Sendable, Identifiable {
    public let id: String
    public let busy: Int
    public let waiting: Int
    public var working: Int { busy - waiting }

    public init(id: String, busy: Int, waiting: Int) {
        (self.id, self.busy, self.waiting) = (id, busy, waiting)
    }

    /// The places where nobody has a desk. Their names are hidden until the owner asks (owner change 22).
    public static let places = [
        "lounge", "spare", "charging", "unpacking", "care", "outbox", "garage", "play", "gym",
    ]
    public static func names(_ building: Building) -> [String] {
        places.filter { $0 != "spare" || building.spare?.id == "spare" }
    }

    /// One for every zone with desks.
    public static func all(_ building: Building, _ doing: [String: Doing]) -> [ZoneBadge] {
        building.staffedZones.map { zone in
            let here = (building.seats[zone] ?? []).compactMap { $0 }.compactMap { doing[$0] }
            let waiting = here.filter { $0.mark == .waiting }.count
            return ZoneBadge(id: zone, busy: here.filter(\.isBusy).count + waiting, waiting: waiting)
        }
    }

    /// One for every name: further floors of a department count with its first one, so no name is there twice.
    public static func departments(_ building: Building, _ doing: [String: Doing]) -> [ZoneBadge] {
        var out: [ZoneBadge] = []
        for badge in all(building, doing) {
            let name = building.badgeName(badge.id)
            if let index = out.firstIndex(where: { building.badgeName($0.id) == name }) {
                let first = out[index]
                out[index] = ZoneBadge(
                    id: first.id, busy: first.busy + badge.busy, waiting: first.waiting + badge.waiting)
            } else {
                out.append(badge)
            }
        }
        return out
    }
}

extension FloorPlan {
    /// How far a point is from a place that has a name: 0 inside it.
    public static func reach(of place: String, from point: Point) -> Double {
        if let box = Place(rawValue: place)?.box ?? Wing.Zone(rawValue: place)?.box {
            let across = max(box.left - point.x, 0, point.x - box.right)
            return Point(across, max(box.near - point.y, 0, point.y - box.far)).length
        }
        return max(0, zone(place).cell.center.distance(to: point) - radius)
    }
}
