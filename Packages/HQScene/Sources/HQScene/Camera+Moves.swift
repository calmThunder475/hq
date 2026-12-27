import Foundation
import HQBuilding
import simd

extension Camera {
    /// Metres a second: walking, flying, and the same with Shift.
    static let walking = (slow: 2.5, fast: 5.0), flying = (slow: 8.0, fast: 20.0)
    /// How long a way may be looked for before the picture fades instead.
    static let patience = 0.15

    /// Moves on.
    mutating func step(_ seconds: Double, in world: World?) {
        let isStill = world?.isStill == true
        guard let journey else {
            if view != .overview { travel(seconds, world) }
            let goal = goal
            // Following someone: close behind, never a jump.
            let near = simd_distance(lens.eye, goal.eye) + simd_distance(lens.target, goal.target) < 0.002
            lens = isStill || near || watching == nil ? goal : lens.toward(goal, Double(easing(9, seconds)))
            return
        }
        go(on: journey, seconds, world, isStill)
    }

    private mutating func go(on journey: Journey, _ seconds: Double, _ world: World?, _ isStill: Bool) {
        switch journey {
        case .ease(let from, let length, let wait):
            if isStill { return self.journey = .fade(from: from) }
            passed += seconds
            lens = from.toward(goal, Self.eased((passed - wait) / length))
            if passed >= length + wait { (self.journey, lens) = (nil, goal) }
        case .seek(let from):
            passed += seconds
            if passed > Self.patience { (self.journey, passed) = (.fade(from: from), 0) }
        case .glide(let points, let from, let length): glide(points, from, length, seconds, world)
        case .slide(let points, let length): slide(points, length, seconds)
        case .ride(let from, let length): ride(from, length, seconds)
        case .fade(let from): fade(from, seconds)
        }
    }

    private mutating func ride(_ from: Double, _ length: Double, _ seconds: Double) {
        passed += seconds
        let left = Vec(0, Float((from - walker.height) * (1 - Self.eased(passed / length))), 0)
        lens = Lens(eye: goal.eye + left, target: goal.target + left, angle: goal.angle)
        if passed >= length { (journey, lens) = (nil, goal) }
    }

    private mutating func fade(_ from: Lens, _ seconds: Double) {
        passed += seconds
        let half = 0.2
        lens = passed < half ? from : goal
        veil = passed < half ? passed / half : max(0, 2 - passed / half)
        if passed >= 2 * half { (journey, veil) = (nil, 0) }
    }

    private static func eased(_ share: Double) -> Double {
        let part = max(0, min(1, share))
        return part * part * (3 - 2 * part)
    }

    /// Along the way, looking round to where it ends. Someone who crosses goes first.
    private mutating func glide(_ points: [Vec], _ from: Lens, _ length: Double, _ seconds: Double, _ world: World?) {
        let goal = goal, long = zip(points, points.dropFirst()).map { Double(simd_distance($0.0, $0.1)) }
        let share = Self.eased((passed + seconds) / length)
        var left = share * long.reduce(0, +), place = goal.eye
        for (index, part) in long.enumerated() {
            if left <= part {
                place = blend(points[index], points[index + 1], part > 0 ? Float(left / part) : 1)
                break
            }
            left -= part
        }
        if let world, isBlocked(place, from: lens.eye, by: world.others) {
            held += seconds
            if held > 1.2 { (journey, passed) = (.fade(from: lens), 0) }
            return
        }
        passed += seconds
        if passed >= length { return (journey, lens) = (nil, goal) }
        let look = from.toward(goal, share)
        var way = blend(simd_normalize(from.target - from.eye), simd_normalize(goal.target - goal.eye), Float(share))
        // Straight round: over the side, not through the head.
        if simd_length(way) < 0.2 { way = Vec(-goal.target.z + goal.eye.z, 0, goal.target.x - goal.eye.x) }
        lens = Lens(eye: place, target: place + simd_normalize(way), angle: look.angle)
    }

    /// Whether a step would come too close to anyone.
    private func isBlocked(_ next: Vec, from now: Vec, by others: [Vec]) -> Bool {
        others.contains { feet in
            guard next.y > feet.y - 0.3, next.y < feet.y + 2.1 else { return false }
            let far = simd_distance(Vec(next.x, 0, next.z), Vec(feet.x, 0, feet.z))
            return far < Self.apart && far < simd_distance(Vec(now.x, 0, now.z), Vec(feet.x, 0, feet.z))
        }
    }

    // MARK: On foot and in the air

    private mutating func travel(_ seconds: Double, _ world: World?) {
        guard let world else { return }
        looked += seconds
        if !drive.isIdle { (watching, aside) = (nil, nil) }
        guard view == .walk || isInTheOpen(world) else { return speed = .zero }
        let pace = view == .walk ? Self.walking : Self.flying
        let fastest = (drive.isFast ? pace.fast : pace.slow) * world.pace * (world.isGentle ? 0.55 : 1)
        var wish = Vec(Float(drive.side), view == .fly ? Float(drive.rise) : 0, Float(drive.forward))
        if simd_length(wish) > 1 { wish = simd_normalize(wish) }
        // Soft starts and stops.
        speed = blend(speed, wish * Float(fastest), easing(world.isGentle || view == .fly ? 6 : 9, seconds))
        if wish == .zero, simd_length(speed) < 0.02 { speed = .zero }
        if view == .walk { walk(seconds, world) } else { shift(speed * Float(seconds), in: world) }
    }

    private mutating func walk(_ seconds: Double, _ world: World) {
        let around = Walker.Around(
            others: world.others.filter { abs(Double($0.y) - walker.height) < 1.5 }.map(\.ground), lift: world.lift)
        var way = Point(Double(speed.x), Double(speed.z)).turned(heading * 180 / .pi) * seconds
        if let aside {
            let left = aside - walker.point
            way = left * min(1, 1.1 * seconds / max(left.length, 1e-6))
            passed += seconds
            if left.length < 0.05 || passed > 3 { self.aside = nil }
        } else if goesOverStair(way, seconds, world, around) {
            return stepUp(seconds)
        }
        let begin = walker.point
        // The plan knows the walls and the furniture; the models know the leaves that hang into the way.
        let air = world.airs?.at(eye)
        let isAtLift = walker.point.distance(to: Wing.shaft(walker.deck)) < 2
        let wasClear = air?.isSolid(eye) == false && !isAtLift
        for part in [way, Point(way.x, 0), Point(0, way.y)] {
            var next = walker
            next.move(part, world.ways, around)
            guard !wasClear || air?.isSolid(Vec(next.point, next.height) + Vec(0, Self.eyes, 0)) != true else {
                continue
            }
            walker = next
            break
        }
        note(way, from: begin, world, around)
        if world.building.perks.contains(.slide), Wing.isOnSlide(walker.point, walker.deck) { return slide(world) }
        stepUp(seconds)
    }

    /// The eyes follow the feet, up a step or a ramp without a jerk.
    private mutating func stepUp(_ seconds: Double) {
        let height = Float(walker.height) + Self.eyes
        let next = eye.y + (height - eye.y) * easing(14, seconds)
        eye = Vec(Float(walker.point.x), abs(next - height) < 0.002 ? height : next, Float(-walker.point.y))
    }

    /// For the ⌥⌘M panel: what the last step met.
    private mutating func note(_ way: Point, from begin: Point, _ world: World, _ around: Walker.Around) {
        let long = way.length, gone = walker.point - begin
        guard long > 1e-4 else { return }
        let isTaken = (gone.x * way.x + gone.y * way.y) / long > long * 0.3
        refusal = isTaken ? nil : walker.refusal(way * (0.12 / long), world.ways, around) ?? .model
    }

    /// Flies so far to the right, up and ahead. Along a wall it slides.
    mutating func shift(_ way: Vec, in world: World?) {
        guard view == .fly, journey == nil, let world, simd_length(way) > 1e-6 else { return }
        guard let airs = world.airs else { return refusal = .preparing }
        watching = nil
        let right = Vec(Float(cos(heading)), 0, Float(-sin(heading)))
        let whole = right * way.x + Vec(0, way.y, 0) + ahead * way.z
        let pieces = max(1, Int((simd_length(whole) / 0.1).rounded(.up)))
        for _ in 0..<pieces {
            let part = whole / Float(pieces)
            let options = [
                middling(part, world), part, Vec(part.x, 0, part.z), Vec(part.x, part.y, 0), Vec(0, part.y, part.z),
                Vec(part.x, 0, 0),
                Vec(0, 0, part.z), Vec(0, part.y, 0),
            ]
            let next = options.lazy.filter { $0 != .zero }.map { [eye] in eye + $0 }.first { [eye] place in
                airs.at(eye).map { Self.isRoom(at: place, in: $0, world) } == true
                    && !isBlocked(place, from: eye, by: world.others)
            }
            guard let next else {
                let isHeld = isBlocked(eye + part, from: eye, by: world.others)
                return refusal = isHeld ? .person : airs.at(eye + part) == nil ? .outside : .model
            }
            (eye, refusal) = (next, nil)
        }
    }

    /// Someone has waited for the owner to pass: a step to the side, or up, if the owner isn't moving.
    mutating func makeRoom(for route: [Point], in world: World) {
        guard view != .overview, journey == nil, drive.isIdle, aside == nil else { return }
        guard view == .walk else { return shift(Vec(0, 0.06, 0), in: world) }
        guard case .floor(let deck) = walker.footing else { return }
        let others = world.others.filter { abs(Double($0.y) - walker.height) < 1.5 }.map(\.ground)
        for ring in 2...10 {
            for turn in stride(from: 0.0, to: 360, by: 30) {
                let place = walker.point + Point.at(turn, Double(ring) * 0.25)
                guard world.ways.isFree(place, deck), route.allSatisfy({ $0.distance(to: place) > 0.95 }),
                    others.allSatisfy({ $0.distance(to: place) > 0.7 })
                else { continue }
                (aside, passed) = (place, 0)
                return
            }
        }
    }
}

// MARK: Saved views

extension Camera {
    /// A view the owner saved: enough to come back to the same picture.
    public struct Pose: Codable, Hashable, Sendable {
        var view: View
        var eye, target: [Float]
        var heading, nod, turn, tilt, distance: Double
        var level, deck: Deck
    }

    public var pose: Pose {
        Pose(
            view: view, eye: [eye.x, eye.y, eye.z], target: [target.x, target.y, target.z], heading: heading, nod: nod,
            turn: turn, tilt: tilt, distance: distance, level: level, deck: deck)
    }

    mutating func show(_ pose: Pose, in world: World?) {
        guard pose.eye.count == 3, pose.target.count == 3 else { return }
        let from = lens, before = view
        (watching, isHome, drive, speed, aside, climb) = (nil, false, Drive(), .zero, nil, nil)
        (view, level) = (pose.view, pose.level)
        (turn, tilt, distance) = (pose.turn, pose.tilt, pose.distance)
        (heading, nod) = (pose.heading, pose.nod)
        target = Vec(pose.target[0], pose.target[1], pose.target[2])
        eye = Vec(pose.eye[0], pose.eye[1], pose.eye[2])
        switch view {
        case .overview: return ease()
        case .walk: stand(at: Spot(eye.ground, deck: pose.deck), world)
        case .fly: eye = world?.airs?.at(eye)?.nearest(eye) ?? eye
        }
        if before == .overview { ease(1.2) } else { glide(from: from, world) }
    }
}
