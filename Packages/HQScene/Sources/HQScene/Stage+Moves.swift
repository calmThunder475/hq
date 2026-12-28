import CoreGraphics
import Foundation
import HQBuilding
import RealityKit
import simd

/// The owner moving about in the office (owner change 14).
extension Stage {
    var world: Camera.World {
        Camera.World(
            building: crowd.building, ways: crowd.ways, airs: airs, doors: doors, others: feet, lift: liftHeight,
            isStill: settings.reducesMotion, isGentle: settings.isGentle, pace: settings.pace,
            isInverted: settings.isInverted)
    }

    /// Everyone in the picture.
    private var feet: [Vec] {
        crowd.figures.values.filter { $0.presence > 0.3 }.map { Vec($0.spot.point, $0.height) }
    }
    var everyone: [Spot] {
        var out = crowd.figures.values.filter { $0.presence > 0.3 }.map(\.spot)
        if camera.view != .overview { out.append(Spot(camera.lens.eye.ground, deck: camera.deck)) }
        return out
    }
    /// The owner, for whoever would walk into them.
    var visitor: Spot? {
        guard camera.view != .overview else { return nil }
        let deck = camera.deck, eye = camera.lens.eye
        return Double(eye.y) < deck.height + 2.3 ? Spot(eye.ground, deck: deck) : nil
    }

    /// Reads the open space from the models, out of the way of the picture.
    public func readAir() async {
        airsRound += 1
        let round = airsRound, surfaces = await hall.surfaces()
        guard round == airsRound else { return }
        let front = crowd.building.front, levels = crowd.building.levels
        let hasTerrace = crowd.building.perks.contains(.terrace)
        let made = await Task.detached(priority: .userInitiated) {
            Hall.airs(surfaces, front: front, levels: levels, hasTerrace: hasTerrace)
        }.value
        // The building may have changed again.
        guard round == airsRound else { return }
        airs = made
        onNews()
    }

    /// Looks for the way the camera wants, beside the main thread. The camera waits a moment, then fades instead.
    func findWay() {
        guard case .seek = camera.journey, camera.quest.number != sought, let air = airs?.at(camera.quest.from) else {
            return
        }
        let quest = camera.quest, others = world.others
        sought = quest.number
        search?.cancel()
        search = Task { [weak self, wayfinder] in
            let points = await wayfinder.way(in: air, from: quest.from, to: quest.goal, round: others)
            guard !Task.isCancelled else { return }
            self?.camera.found(points, for: quest.number)
            self?.onNews()
        }
    }

    /// Someone waits for the owner to pass: after a moment the owner steps aside.
    func makeRoom(_ seconds: Double) {
        guard let visitor, let waiting = crowd.waitingForVisitor.first else { return waited = 0 }
        waited += seconds
        guard waited > 1, visitor.point.distance(to: waiting.spot.point) < 2 else { return }
        camera.makeRoom(for: [waiting.spot.point] + crowd.next(of: waiting.id, 4), in: world)
    }

    /// On foot there is a soft shadow where the owner stands.
    func showShadow() {
        let isOnFoot = camera.view == .walk && camera.journey == nil
        shadow.isEnabled = isOnFoot
        guard isOnFoot else { return }
        shadow.position = Vec(camera.walker.point, camera.walker.height + 0.02)
    }

    /// Darkest in the middle and gone at the edge.
    static func softShadow() -> Entity {
        let root = Entity()
        for ring in 1...5 {
            let wide = 0.18 * Float(ring)
            var paint = UnlitMaterial(color: .black)
            paint.blending = .transparent(opacity: .init(floatLiteral: 0.07))
            let disc = ModelEntity(
                mesh: .generatePlane(width: wide, depth: wide, cornerRadius: wide / 2), materials: [paint])
            disc.position.y = Float(ring) * 0.0005
            root.addChild(disc)
        }
        root.isEnabled = false
        return root
    }

    // MARK: Going somewhere

    public func show(_ view: Camera.View) {
        camera.show(view, in: world)
        stir()
    }

    public func go(to spot: Spot) {
        following = nil
        camera.go(to: spot, in: world)
        stir()
    }

    public func go(to place: Destination) {
        following = nil
        if let worker = place.worker, camera.view == .overview { return watch(worker) }
        camera.go(to: place.spot, in: world)
        stir()
    }

    /// Glides to whatever is under a double-click.
    public func go(to point: CGPoint, _ size: CGSize) {
        following = nil
        guard let spot = floor(under: point, size) else { return }
        camera.go(to: spot, in: world)
        stir()
    }

    /// The floor under a point of the picture, or in front of what is there.
    func floor(under point: CGPoint, _ size: CGSize) -> Spot? {
        let lens = camera.lens, way = lens.ray(point, size)
        let facing = atan2(Double(-way.x), Double(-way.z)) * 180 / .pi
        guard camera.view != .overview else {
            let box = Wing.terrace
            if crowd.building.perks.contains(.terrace), isDrawn(.roof),
                let place = lens.floor(point, size, height: Float(Deck.roof.height))?.ground,
                place.x > box.left, place.x < box.right, place.y > box.near, place.y < box.far
            {
                return Spot(place, facing: facing, deck: .roof)
            }
            for deck in [camera.level, .gallery, .hall] where deck <= max(camera.level, .gallery) {
                guard let place = lens.floor(point, size, height: Float(deck.height))?.ground else { continue }
                let building = crowd.building
                let isThere =
                    deck == .gallery
                    ? Ways.isUpstairs(place, 0, building.perks) : Ways.isIndoors(place, front: building.front)
                if isThere { return Spot(place, facing: facing, deck: deck) }
            }
            return nil
        }
        guard let hit = airs?.at(lens.eye)?.strike(lens.eye, way) else { return nil }
        // A step back from a wall or a desk; the floor itself is where they stand.
        let stop = hit - way * (abs(way.y) > 0.3 ? 0.1 : 0.6)
        return Spot(stop.ground, facing: facing, deck: camera.deck(under: stop + Vec(0, 0.3, 0)))
    }

    /// The floors the lift can take the owner to, while they stand in it or fly in its shaft.
    public var liftStops: [Deck] {
        guard camera.isInLift, camera.journey == nil else { return [] }
        let building = crowd.building, further = camera.view == .walk ? building.levels : []
        return [.hall, .gallery] + further + (building.perks.contains(.terrace) ? [.roof] : [])
    }

    /// The open space is being read: flying waits for it.
    public var isPreparing: Bool { camera.view == .fly && airs == nil }

    /// The keys that are down, and a look round: for the app's keys and for timing.
    public func drive(_ drive: Camera.Drive, turning across: Double = 0) {
        camera.drive = drive
        if across != 0 { camera.drag(across, 0) }
    }

    public func ride(to deck: Deck) {
        camera.ride(to: deck, in: world)
        stir()
    }

    public func show(_ pose: Camera.Pose) {
        following = nil
        camera.show(pose, in: world)
        stir()
    }

    /// Esc: stops following, then leaves a room, then goes back to the overview.
    public func back() {
        if camera.view != .overview {
            if camera.watching != nil {
                following = nil
                return camera.letGo()
            }
            let here = camera.position
            if let door = crowd.building.room(at: here.point, here.deck) {
                camera.go(to: door.spot.offset(0, -1.1, turn: 0), in: world)
                return stir()
            }
        }
        goHome()
    }

    // MARK: Where am I

    /// For the ⌥⌘M panel, line by line.
    var report: [(name: String, value: String)] {
        func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }
        let camera = camera, here = camera.position
        let journey =
            switch camera.journey {
            case nil: camera.climb != nil ? "over the stair" : "none"
            case .ease: "easing"
            case .glide: "gliding"
            case .ride: "in the lift"
            case .slide: "on the slide"
            case .seek: "looking for a way"
            case .fade: "fading"
            }
        return [
            ("View", camera.view.rawValue), ("Glide or fade", journey),
            ("Speed", "\(number(Double(simd_length(camera.speed)))) m/s"),
            (
                "Position",
                "\(number(here.point.x)), \(number(here.point.y)), eyes at \(number(Double(camera.lens.eye.y)))"
            ),
            ("Floor", Building.title(of: camera.deck)), ("Open space", airs == nil ? "being read" : "ready"),
            ("Last step refused by", camera.refusal?.rawValue ?? "nothing"),
        ]
    }

    /// "Engineering: build and DevOps, ground floor."
    public var whereabouts: String {
        let here = camera.position, place = crowd.building.place(at: here.point, here.deck)
        return "\(place.isInside ? "" : "Near ")\(place.name), \(Building.title(of: here.deck))"
    }

    /// The nearest places and which side they are on: "Lounge ahead, Lift on the left."
    public var surroundings: String {
        let here = camera.position
        let near = crowd.building.destinations().filter {
            $0.spot.deck == here.deck && $0.group != .floors && $0.worker == nil
                && $0.spot.point.distance(to: here.point) > 1.5
        }.sorted { $0.spot.point.distance(to: here.point) < $1.spot.point.distance(to: here.point) }.prefix(3)
        let words = near.map { place in
            let way = place.spot.point - here.point
            let turn = remainder(atan2(-way.x, way.y) * 180 / .pi - here.facing, 360)
            let side = turn > 0 ? "on the left" : "on the right"
            return "\(place.name) \(abs(turn) < 45 ? "ahead" : abs(turn) > 135 ? "behind" : side)"
        }
        return words.isEmpty ? "" : words.joined(separator: ", ") + "."
    }
}
