import Foundation
import HQBuilding
import simd

/// Where moving about needs help: over the stair, through doors, and back into the open space (owner change 16).
extension Camera {
    // MARK: The stair

    /// Walking into the stair leads round to its foot or its head and over it, as long as the keys are held. Says whether
    /// it took this step.
    mutating func goesOverStair(_ way: Point, _ seconds: Double, _ world: World, _ around: Walker.Around) -> Bool {
        let long = way.length
        guard !drive.isIdle else {
            // On the floor, letting go ends it. On the steps they stand where they are.
            if case .floor = walker.footing { climb = nil }
            return climb != nil
        }
        guard long > 1e-6 else { return climb != nil }
        let ahead = way * (1 / long)
        chooseWay(ahead, world)
        guard var going = climb else { return false }
        // The keys' own direction was eased already; the length of the step is all that counts here.
        let begin = walker.point, isOnWay = going.move(&walker, long, world.ways, around)
        climb = going.ahead.isEmpty ? nil : going
        if isOnWay {
            refusal = nil
            turn(along: walker.point - begin, seconds)
        } else {
            refusal = around.others.isEmpty ? .plan : .person
        }
        return true
    }

    /// Onto the stair, or up or down on it, when the keys change.
    private mutating func chooseWay(_ ahead: Point, _ world: World) {
        switch walker.footing {
        case .floor:
            if climb != nil, !drive.isLike(climbKeys) { climb = nil }
            if climb == nil, world.ways.isStair(ahead: ahead, of: walker, isHeld: refusal == .model || refusal == .plan)
            {
                climb = world.ways.climb(from: walker, up: walker.deck == .hall)
                climbKeys = drive
            }
        case .flight: climb = nil
        case .stair:
            guard climb == nil || !drive.isLike(climbKeys) else { break }
            // Up or down, whichever is nearer to the way they look; sideways goes on as before.
            guard let rise = world.ways.climb(from: walker, up: true) else { break }
            let along = rise.way(from: walker.point).map { $0.x * ahead.x + $0.y * ahead.y } ?? 1
            let goesUp = abs(along) < 0.2 ? climb?.goesUp ?? true : along > 0
            climb = world.ways.climb(from: walker, up: goesUp)
            climbKeys = drive
        }
    }

    /// Looks where the feet go, unless the owner has just looked round.
    private mutating func turn(along way: Point, _ seconds: Double) {
        guard looked > 0.8, way.length > 1e-4 else { return }
        // Going backwards or sideways, they still look the way the keys say.
        let keys = atan2(-drive.side, drive.forward), goal = atan2(-way.x, way.y) - keys
        heading += remainder(goal - heading, 2 * .pi) * Double(easing(5, seconds))
        nod += (-0.02 - nod) * Double(easing(2, seconds))
    }

    // MARK: Doors and small rooms

    /// Open space, or in a doorway, a room or a booth just enough of it.
    static func isRoom(at place: Vec, in air: Air, _ world: World) -> Bool {
        air.isOpen(place) || (air.isSnug(place) && isByDoor(place, world))
    }

    private static func isByDoor(_ place: Vec, _ world: World) -> Bool {
        let deck = deck(under: place, world.building.perks), point = place.ground
        // At the height of a door: not down between the chairs.
        guard Double(place.y) > deck.height + 0.9, Double(place.y) < deck.height + 2.6 else { return false }
        return world.doors.contains { $0.spot.deck == deck && $0.spot.point.distance(to: point) < 1.6 }
            || world.building.room(at: point, deck) != nil
    }

    /// The same step, but towards the middle of the door that is right ahead.
    func middling(_ part: Vec, _ world: World) -> Vec {
        let deck = deck(under: eye), step = simd_length(part)
        let flat = Point(Double(part.x), Double(-part.z)), long = flat.length
        guard long > 1e-6 else { return .zero }
        for door in world.doors where door.spot.deck == deck && door.spot.point.distance(to: eye.ground) < 1.6 {
            let local = (eye.ground - door.spot.point).turned(-door.spot.facing)
            let way = flat.turned(-door.spot.facing) * (1 / long)
            // Only when they fly at it, from either side.
            guard abs(way.y) > 0.7, abs(local.x) < door.wide / 2 + 0.35, abs(local.y) < 1.4 else { continue }
            let low = deck.height + 1.1, top = deck.height + door.high - 0.45, height = Double(eye.y)
            let side = Point(max(-1, min(1, -local.x * 10)), 0).turned(door.spot.facing) * Double(step)
            let rise = max(-1, min(1, (min(max(height, low), top) - height) * 10)) * Double(step)
            let whole = part + Vec(Float(side.x), Float(rise), Float(-side.y))
            guard let air = world.airs?.at(eye) else { return .zero }
            // Right before the frame they get to the middle first.
            if abs(local.x) > 0.12, abs(local.y) < 0.5 { return Vec(Float(side.x), Float(rise), Float(-side.y)) }
            // Beside the frame there is no room to go on yet: first to the middle, then through.
            return Self.isRoom(at: eye + whole, in: air, world)
                ? whole : Vec(Float(side.x), Float(rise), Float(-side.y))
        }
        return .zero
    }

    // MARK: Back into the open

    /// Flying starts and stays in the open space. Whoever is outside it, or in something, is brought to the nearest
    /// open place first. False while there is nothing to go by yet.
    mutating func isInTheOpen(_ world: World) -> Bool {
        guard let airs = world.airs else {
            refusal = .preparing
            return false
        }
        if let air = airs.at(eye), Self.isRoom(at: eye, in: air, world) { return true }
        refusal = .outside
        let deck = deck, air = airs.on(deck) ?? airs.hall, inside = air.clamped(eye)
        guard let place = air.nearest(inside) ?? air.nearest(inside, within: 30) else { return false }
        let far = Double(simd_distance(eye, place))
        eye = place
        if far > 0.5 { ease(0.6) }
        return true
    }
}
