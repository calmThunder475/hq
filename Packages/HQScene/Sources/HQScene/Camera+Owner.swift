import Foundation
import HQBuilding
import simd

/// What the owner does with the camera.
extension Camera {
    mutating func show(_ next: View, in world: World?) {
        guard next != view, journey == nil || view == .overview || next == .overview else { return }
        let before = view
        view = next
        (drive, speed, aside, climb, refusal) = (Drive(), .zero, nil, nil, nil)
        switch (before, next) {
        case (_, .overview):
            if watching == nil { home() }
            ease()
        case (.overview, .walk):
            if watching != nil {
                let way = Vec(Float(sin(turn)), 0, Float(cos(turn)))
                stand(at: Spot((target + way * 3).ground, deck: deck(under: target)), world)
                heading = turn
            } else {
                stand(at: FloorPlan.welcome, world)
                heading = FloorPlan.welcome.facing * .pi / 180
            }
            nod = 0.03
            ease()
        case (.overview, _):
            let place = watching == nil ? Vec(0.5, 7.4, Float(-5 - front)) : target + Vec(0, 1.6, 0)
            eye = world?.airs?.at(place)?.nearest(place, within: 14) ?? place
            looked = 10
            (heading, nod) = watching == nil ? (0, -0.3) : (turn, -0.2)
            ease()
        case (_, .walk):
            let from = eye
            stand(at: Spot(from.ground, deck: deck(under: from)), world)
            glide(from: Lens(eye: from, target: from + ahead, angle: 72), world)
        default: break
        }
        isHome = false
    }

    /// Feet on the nearest free floor.
    mutating func stand(at spot: Spot, _ world: World?) {
        let point = world?.ways.nearestFree(spot.point, spot.deck) ?? spot.point
        walker = Walker(Spot(point, deck: spot.deck))
        eye = Vec(point, walker.height) + Vec(0, Self.eyes, 0)
    }

    /// Goes to a place on the plan and looks the way it says. The overview looks down on it.
    mutating func go(to spot: Spot, in world: World) {
        guard journey == nil || view == .overview else { return }
        (watching, isHome, aside, speed, climb) = (nil, false, nil, .zero, nil)
        let from = lens
        switch view {
        case .overview:
            let isLevel = spot.deck > .gallery && spot.deck != .roof
            if isLevel || level > .gallery { level = isLevel ? spot.deck : .hall }
            target = Vec(spot.point, spot.deck.height)
            distance = min(distance, 17)
            return ease()
        case .walk: stand(at: spot, world)
        case .fly:
            let place = Vec(spot.point, spot.deck.height) + Vec(0, Self.hover, 0)
            eye = world.airs?.at(place)?.nearest(place) ?? place
        }
        (heading, nod) = (spot.facing * .pi / 180, view == .walk ? -0.02 : -0.12)
        glide(from: from, world)
    }

    /// Along the open space between here and there; without a way, or with Reduce Motion, a fade.
    mutating func glide(from: Lens, _ world: World?) {
        passed = 0
        held = 0
        guard let world, !world.isStill, let air = world.airs?.at(from.eye), air.holds(eye) else {
            return journey = .fade(from: from)
        }
        quest = Quest(number: quest.number + 1, from: from.eye, goal: eye)
        journey = .seek(from: from)
    }

    /// The way has been found, or there is none. One that comes too late is left.
    mutating func found(_ points: [Vec]?, for number: Int) {
        guard case .seek(let from) = journey, quest.number == number else { return }
        passed = 0
        guard let points else { return journey = .fade(from: from) }
        let long = zip(points, points.dropFirst()).reduce(0) { $0 + Double(simd_distance($1.0, $1.1)) }
        journey = .glide(points: points, from: from, length: max(0.9, min(3.2, 0.8 + long / 13)))
    }

    /// On the platform, or in the air inside the shaft.
    var isInLift: Bool {
        guard view == .fly else { return view == .walk && walker.isInLift }
        let local = eye.ground - Wing.shaft
        return abs(local.x) < 0.95 && abs(local.y) < 0.95
    }
    /// How high the camera flies over a floor when it goes there.
    static let hover: Float = 1.9

    /// The lift: up or down with the platform, through the roof to the terrace too, and a fade to a level above it.
    mutating func ride(to deck: Deck, in world: World) {
        let begin = self.deck
        guard isInLift, journey == nil, deck != begin else { return }
        let from = Double(eye.y), before = lens
        (passed, speed) = (0, .zero)
        if view == .walk {
            walker.ride(to: deck)
            eye = Vec(walker.point, walker.height) + Vec(0, Self.eyes, 0)
        } else {
            let place = Vec(eye.ground, deck.height) + Vec(0, Self.hover, 0)
            eye = world.airs?.at(place)?.nearest(place) ?? place
        }
        let hasShaft = [begin, deck].allSatisfy { [.hall, .gallery, .roof].contains($0) }
        let far = abs(Double(eye.y) - from)
        journey =
            hasShaft && !world.isStill
            ? .ride(from: from, length: 3 + max(0, far - FloorPlan.deck) * 0.2) : .fade(from: before)
    }

    /// A click glides to the employee; the camera stays with them until Esc or a drag. Inside it turns to them.
    public mutating func watch(_ worker: String, at place: Vec) {
        (watching, isHome) = (worker, false)
        aim(place)
        guard view == .overview else { return }
        distance = min(distance, 9)
        tilt = min(tilt, 0.72)
        ease()
    }

    /// Keeps the watched employee in the middle as they move.
    public mutating func aim(_ place: Vec) {
        guard watching != nil else { return }
        if view == .overview {
            target = place + Vec(0, 0.25, 0)
        } else {
            let way = place + Vec(0, 0.4, 0) - eye
            heading = atan2(Double(-way.x), Double(-way.z))
            nod = atan2(Double(way.y), Double(simd_length(Vec(way.x, 0, way.z))))
        }
    }

    /// The work went to someone else, and Follow goes with it.
    public mutating func passOn(to worker: String, at place: Vec) {
        watching = worker
        aim(place)
        if view == .overview { ease() }
    }

    public mutating func letGo() { watching = nil }

    /// Always the overview, from anywhere.
    public mutating func reset() {
        (watching, view, drive, speed, aside, climb) = (nil, .overview, Drive(), .zero, nil, nil)
        home()
        ease()
    }

    /// Drag: round the hall in the overview. Inside, dragging right looks right and down looks down, or the other way
    /// round with "Invert look".
    public mutating func drag(
        _ across: Double, _ along: Double, gently: Bool = false, inverted: Bool = false
    ) {
        guard view != .overview else {
            interrupt()
            turn -= across * 0.005
            tilt = max(0.35, min(1.45, tilt + along * 0.004))
            return
        }
        look(inverted ? -across : across, inverted ? along : -along, gently: gently)
    }

    /// Turns the eyes to the right and up.
    mutating func look(_ right: Double, _ above: Double, gently: Bool = false) {
        guard view != .overview, journey == nil else { return }
        (watching, looked) = (nil, 0)
        let part = gently ? 0.0017 : 0.0032
        heading -= right * part
        nod = max(-1.2, min(1.2, nod + above * part))
    }

    /// Two fingers: over the hall in the overview, sideways and up while flying, a look round on foot.
    mutating func pan(_ across: Double, _ along: Double, in world: World?) {
        switch view {
        case .overview:
            interrupt()
            watching = nil
            let scale = distance * 0.0011
            let right = Vec(Float(cos(turn)), 0, Float(-sin(turn))), back = Vec(Float(sin(turn)), 0, Float(cos(turn)))
            target -= right * Float(across * scale) + back * Float(along * scale)
            target = simd_clamp(
                target, Vec(Float(FloorPlan.west) - 2, 0, Float(-FloorPlan.long)),
                Vec(Float(Wing.east) + 1, 40, Float(-front) + 2))
        case .fly: shift(Vec(Float(-across * 0.012), Float(along * 0.012), 0), in: world)
        case .walk: drag(across, along, gently: world?.isGentle == true, inverted: world?.isInverted == true)
        }
    }

    mutating func zoom(_ factor: Double, in world: World?) {
        switch view {
        case .overview:
            interrupt()
            distance = max(5, min(150 - front, distance / max(0.2, factor)))
        case .fly: shift(Vec(0, 0, Float(max(-3, min(3, (factor - 1) * 9)))), in: world)
        case .walk: break
        }
    }

    /// Turns with two fingers, in radians.
    public mutating func rotate(_ angle: Double) {
        guard view != .overview else {
            interrupt()
            return turn -= angle
        }
        guard journey == nil else { return }
        watching = nil
        heading += angle
    }

    private mutating func interrupt() { (journey, isHome, veil) = (nil, false, 0) }

    /// The hall has grown, or a bay is gone.
    public mutating func fit(front: Double) {
        guard front != self.front else { return }
        self.front = front
        guard view == .overview, watching == nil, isHome else { return }
        home()
        ease(1.6)
    }

    /// Another level of the building, from above.
    public mutating func show(level next: Deck) {
        level = next
        reset()
    }
}
