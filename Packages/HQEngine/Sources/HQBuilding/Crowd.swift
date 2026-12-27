import Foundation

/// One employee on the floor.
public struct Figure: Sendable, Identifiable {
    /// What is carried: a person has a folder in the hands, a robot a tray.
    public enum Load: Hashable, Sendable { case work, parcel(String) }

    /// A short trip that comes before going back to what they do.
    public struct Errand: Hashable, Sendable {
        public var target: Spot
        public var gesture: Gesture
        public var seconds: Double
        public var load: Load?
    }
    public enum Gesture: String, Hashable, Sendable { case handOver, celebrate, greet, lookAround }

    public let id: String
    public var look: Look
    public internal(set) var spot: Spot
    /// Metres above the hall's floor.
    public internal(set) var height: Double
    public internal(set) var doing: Doing
    public internal(set) var target: Spot
    public internal(set) var route: Route?
    public internal(set) var travelled = 0.0
    public internal(set) var errands: [Errand] = []
    /// Seconds left of the gesture they are making where they stand.
    public internal(set) var pausing = 0.0
    public internal(set) var gesture: Gesture?
    public internal(set) var load: Load?
    /// 0 away, 1 fully there.
    public internal(set) var presence = 1.0
    /// A robot's column at a dock, or a person's way into a chair: 0 travelling, 1 settled.
    public internal(set) var settled = 1.0
    /// Seconds a robot has given way for.
    var yielded = 0.0
    var leaving = false

    /// Someone who only stands somewhere: the owner's own figure.
    public init(id: String, look: Look, at spot: Spot, presence: Double = 1) {
        self.init(
            id: id, look: look, spot: spot, height: Crowd.height(spot), doing: Doing(.desk, .still), target: spot)
        self.presence = presence
    }

    init(id: String, look: Look, spot: Spot, height: Double, doing: Doing, target: Spot) {
        (self.id, self.look, self.spot, self.height) = (id, look, spot, height)
        (self.doing, self.target) = (doing, target)
    }

    public var isTravelling: Bool { spot != target || !errands.isEmpty }
    public var isMoving: Bool { route != nil && settled <= 0 && yielded <= 0 }
}

/// Everyone on the floor, moving. A step of time in, new places out: the same steps always give the same office.
public struct Crowd: Sendable {
    public static let walking = 1.4, rolling = 1.1, lifting = 1.0
    static let settling = 0.45, fading = 0.3
    /// How long a new robot stays in its crate.
    public static let unpacking = 2.4

    public private(set) var figures: [String: Figure] = [:]
    public private(set) var building: Building
    public private(set) var ways: Ways
    /// With Reduce Motion everyone fades between places.
    public var reducesMotion = false
    /// The owner on foot in the office: nobody walks through them.
    public var visitor: Spot?

    public init(_ building: Building) {
        self.building = building
        ways = building.ways
    }

    public mutating func rebuild(_ building: Building) {
        let moved =
            building.rows != self.building.rows || building.extras != self.building.extras
            || building.perks != self.building.perks
        self.building = building
        if moved { ways = building.ways }
        for worker in building.workers.values { figures[worker.id]?.look = worker.look }
    }

    /// Where someone who does this is.
    public func spot(_ doing: Doing, _ id: String, _ look: Look) -> Spot {
        let desk = building.desk(of: id)?.spot ?? FloorPlan.inside
        let work = FloorPlan.work(at: desk, look)
        switch doing.place {
        case .desk: return work
        case .outbox(let number): return FloorPlan.waiting(number)
        case .meeting(let number):
            let seats = FloorPlan.meetingSeats(look)
            return seats[number % seats.count]
        case .training(let number): return FloorPlan.trainingSeat(look, number)
        case .visiting(let other): return building.desk(of: other).map { FloorPlan.beside($0.spot) } ?? work
        case .rest(let number): return number < FloorPlan.rests.count ? FloorPlan.rests[number].spot : work
        case .charging(let number):
            let docks = FloorPlan.chargers(rows: building.rows)
            return number < docks.count ? docks[number] : work
        case .home: return FloorPlan.outside
        }
    }

    /// Tells everyone what to do. Those who weren't there before are placed where they belong, or `arrive` in their own
    /// way: people through the door, robots out of a crate.
    public mutating func direct(_ doing: [String: Doing], arriving: Bool = false) {
        for (id, now) in doing.sorted(by: { $0.key < $1.key }) {
            guard let worker = building.workers[id] else { continue }
            let target = spot(now, id, worker.look)
            guard var figure = figures[id] else {
                let start = !arriving ? target : worker.look == .human ? FloorPlan.outside : FloorPlan.crate
                figures[id] = Figure(
                    id: id, look: worker.look, spot: start, height: Self.height(start), doing: now, target: target)
                if now.place == .home { figures[id]?.presence = 0 }
                if arriving { figures[id]?.settled = 0 }
                // The crate opens first.
                if arriving, worker.look == .toolbot { figures[id]?.pausing = Self.unpacking }
                continue
            }
            figure.doing = now
            if figure.leaving || figure.target != target, figure.errands.isEmpty, figure.pausing <= 0 {
                figure.head(for: target)
            }
            figure.leaving = false
            figures[id] = figure
        }
        for id in figures.keys where doing[id] == nil { dismiss(id) }
    }

    /// A temporary hire leaves by the door.
    private mutating func dismiss(_ id: String) {
        guard figures[id]?.leaving == false else { return }
        figures[id]?.leaving = true
        figures[id]?.errands = []
        figures[id]?.pausing = 0
        figures[id]?.head(for: FloorPlan.outside)
    }

    public mutating func play(_ moment: Moment) {
        switch moment {
        case .handover(let from, let next):
            guard let desk = building.desk(of: next) else { return }
            send(
                from, Figure.Errand(target: FloorPlan.beside(desk.spot), gesture: .handOver, seconds: 1.4, load: .work))
        case .shipped(_, let two):
            let middle = Spot(FloorPlan.hub + Point(1.2, -2.2))
            for (index, id) in two.enumerated() {
                let side = index == 0 ? -0.42 : 0.42
                let place = middle.offset(
                    two.count > 1 ? side : 0, 0, turn: two.count > 1 ? (index == 0 ? -90 : 90) : 180)
                send(id, Figure.Errand(target: place, gesture: .celebrate, seconds: 3, load: nil))
            }
        case .mishap, .trained: break  // the X face, the puff and the new skill badge are drawn, not walked
        }
    }

    public mutating func greet(_ look: Look, by id: String) {
        let spot = look == .human ? FloorPlan.doorGreeter : FloorPlan.greeter
        send(id, Figure.Errand(target: spot, gesture: .greet, seconds: 4, load: nil))
    }

    private mutating func send(_ id: String, _ errand: Figure.Errand) {
        guard var figure = figures[id], !figure.leaving else { return }
        figure.errands.append(errand)
        if figure.errands.count == 1, figure.pausing <= 0 { figure.head(for: errand.target, carrying: errand.load) }
        figures[id] = figure
    }

    static func height(_ spot: Spot) -> Double { spot.deck.height + Ways.rise(spot.point, spot.deck) }

    /// Whether anything still moves: if not, the view can rest.
    public var isStill: Bool {
        figures.values.allSatisfy {
            !$0.isTravelling && $0.pausing <= 0 && $0.settled >= 1 && ($0.presence >= 1 || $0.presence <= 0)
        }
    }

    // MARK: Time

    public mutating func step(_ seconds: Double) {
        let people = figures.values.filter { $0.look == .human && $0.isMoving }.map(\.spot)
        var routes = 0  // finding a way takes a moment: at most two in one step
        for id in figures.keys.sorted() {
            guard var figure = figures[id] else { continue }
            if figure.pausing > 0 {
                figure.pausing -= seconds
                if figure.pausing <= 0 { finish(&figure) }
            } else if figure.spot == figure.target {
                arrive(&figure, seconds)
            } else if reducesMotion {
                fade(&figure, seconds)
            } else {
                if figure.route == nil {
                    guard routes < 2 else { continue }
                    routes += 1
                    figure.route = ways.route(from: figure.spot, to: figure.target, figure.look)
                    figure.travelled = 0
                    if figure.route == nil {  // no way there: a fade is better than a wall
                        fade(&figure, seconds)
                        figures[id] = figure
                        continue
                    }
                }
                travel(&figure, seconds, people)
            }
            if figure.leaving, figure.spot == FloorPlan.outside, figure.presence <= 0 {
                figures[id] = nil
            } else {
                figures[id] = figure
            }
        }
    }

    private func finish(_ figure: inout Figure) {
        figure.pausing = 0
        figure.gesture = nil
        if !figure.errands.isEmpty { figure.errands.removeFirst() }
        if let next = figure.errands.first {
            figure.head(for: next.target, carrying: next.load)
        } else {
            figure.head(for: figure.leaving ? FloorPlan.outside : spot(figure.doing, figure.id, figure.look))
        }
    }

    private func arrive(_ figure: inout Figure, _ seconds: Double) {
        if let errand = figure.errands.first {
            figure.pausing = errand.seconds
            figure.gesture = errand.gesture
            return
        }
        let away = figure.spot == FloorPlan.outside
        figure.presence = max(0, min(1, figure.presence + (away ? -1 : 1) * seconds / Self.fading))
        figure.settled = min(1, figure.settled + seconds / Self.settling)
        figure.load = figure.doing.parcel.map(Figure.Load.parcel)
    }

    /// Reduce Motion: gone here, back there, and never drawn in between.
    private func fade(_ figure: inout Figure, _ seconds: Double) {
        figure.presence -= seconds / Self.fading
        guard figure.presence <= 0 else { return }
        figure.presence = 0
        figure.spot = figure.target
        figure.height = Self.height(figure.target)
        figure.route = nil
        figure.settled = 1
    }

    private func travel(_ figure: inout Figure, _ seconds: Double, _ people: [Spot]) {
        guard let route = figure.route else { return }
        figure.presence = min(1, figure.presence + seconds / Self.fading)
        if figure.settled > 0 {  // stand up, or lower the column, first
            figure.settled = max(0, figure.settled - seconds / Self.settling)
            return
        }
        if stopsForVisitor(figure) { return }
        if figure.look == .toolbot, gives(way: figure, to: people), figure.yielded < 8 {
            figure.yielded += seconds
            return
        }
        figure.yielded = 0
        figure.travelled += seconds * (figure.look == .human ? Self.walking : Self.rolling)
        guard let here = route.place(at: figure.travelled) else {
            figure.spot = figure.target
            figure.height = Self.height(figure.target)
            figure.route = nil
            return
        }
        figure.spot = Spot(here.point, facing: here.facing ?? figure.spot.facing, deck: here.deck)
        figure.height = here.height
        if here.isHidden { figure.presence = 0 }
    }

    private func stopsForVisitor(_ figure: Figure) -> Bool {
        guard let visitor, visitor.deck == figure.spot.deck || abs(Self.height(visitor) - figure.height) < 1.5 else {
            return false
        }
        // The next step decides: whoever is on their way past goes on.
        guard let next = figure.route?.place(at: figure.travelled + 0.35) else { return false }
        let now = figure.spot.point.distance(to: visitor.point)
        return next.point.distance(to: visitor.point) < 0.85 && next.point.distance(to: visitor.point) < now
    }

    /// Whoever stands still because the owner is in the way.
    public var waitingForVisitor: [Figure] {
        guard visitor != nil else { return [] }
        return figures.values.filter { $0.isMoving && stopsForVisitor($0) }.sorted { $0.id < $1.id }
    }

    /// The next metres of someone's way.
    public func next(of id: String, _ metres: Double) -> [Point] {
        guard let figure = figures[id], let route = figure.route else { return [] }
        return stride(from: 0.0, through: metres, by: 0.3).compactMap { route.place(at: figure.travelled + $0)?.point }
    }

    /// A robot stops for a person who is on the crossing just ahead, or about to step on it.
    private func gives(way robot: Figure, to people: [Spot]) -> Bool {
        guard robot.spot.deck == .hall else { return false }
        return people.contains { person in
            guard person.deck == .hall else { return false }
            let ahead = (person.point - robot.spot.point).turned(-robot.spot.facing)
            return ahead.y > 0 && ahead.y < 1.5 && abs(ahead.x) < 0.9
        }
    }
}

extension Figure {
    fileprivate mutating func head(for spot: Spot, carrying: Load? = nil) {
        target = spot
        route = nil
        travelled = 0
        load = carrying ?? doing.parcel.map(Load.parcel)
    }
}

extension Route {
    struct Here { let point: Point, height: Double, deck: Deck, facing: Double?, isHidden: Bool }

    /// Where the route is after so many metres; nil once it's over.
    func place(at metres: Double) -> Here? {
        var left = metres
        for (from, next) in zip(steps, steps.dropFirst()) {
            let flat = from.point.distance(to: next.point), long = hypot(flat, next.height - from.height)
            if left < long {
                let share = left / long, way = next.point - from.point
                return Here(
                    point: from.point.toward(next.point, share),
                    height: from.height + (next.height - from.height) * share,
                    deck: share < 0.5 ? from.deck : next.deck,
                    facing: flat > 0.01 ? atan2(-way.x, way.y) * 180 / .pi : nil, isHidden: next.kind == .hidden)
            }
            left -= long
        }
        return nil
    }
}
