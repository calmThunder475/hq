import Foundation
import HQBuilding
import RealityKit

/// The office on screen: the hall, everyone in it, the light and the camera. The app gives it what is really going on;
/// it moves people there and says how soon it wants to be drawn again.
@MainActor public final class Stage {
    /// How often a new picture is worth drawing.
    public enum Pace: Comparable, Sendable {
        case rest
        /// Hands typing, a slow blink: twenty pictures a second.
        case calm
        case full
    }

    let root = Entity()
    let light = Light()
    private let skyline = Skyline()
    private let arrivals = Arrivals()
    let hall: Hall
    let wall: Wall
    let pieces: Pieces
    private let people = Entity()
    private(set) var bodies: [String: any Body] = [:]
    let shadow = Stage.softShadow()
    private var looks: [String: Look] = [:]
    let faces: [Robot.Face: PhysicallyBasedMaterial]
    private var screens: [Pictures.Work: [PhysicallyBasedMaterial]] = [:]
    private var effects: Effects
    private let dog: Dog
    let drone: Drone
    let owner: Owner

    public internal(set) var camera: Camera
    /// The open space, once it has been read from the models.
    var airs: Airs?
    var airsRound = 0
    /// The doors as the building is now, for the camera.
    var doors: [Door] = []
    /// Looks for the camera's ways. A test can wait for it.
    let wayfinder = Wayfinder()
    var search: Task<Void, Never>?
    var sought = 0
    /// Something came in between two pictures: the canvas draws again.
    var onNews: () -> Void = {}
    /// Where the lift's platform is.
    private(set) var liftHeight = 0.0
    var waited = 0.0
    public internal(set) var crowd: Crowd
    public private(set) var doing: [String: Doing] = [:]
    public private(set) var scene = OfficeScene()
    public private(set) var settings = Settings()
    /// The task the camera stays with, through every hand-over.
    public internal(set) var following: OfficeScene.Job?
    private var day = OfficeDay()
    private(set) var isOpen = false
    var daylight = Daylight(hour: 12)
    private var time = 0.0
    /// Things that ease to their end get this long after the last change.
    private var busyUntil = 0.0
    private var shownScreens: [String: String] = [:]
    /// Who came or goes, and how many seconds their name still shows.
    var passing: [String: Double] = [:]

    public init(_ building: Building, _ pieces: Pieces, opensOnBalcony: Bool = false) async {
        self.pieces = pieces
        hall = Hall(building, pieces)
        wall = Wall(pieces)
        crowd = Crowd(building)
        camera = Camera(opensOnBalcony: opensOnBalcony)
        doors = building.doors
        effects = Effects(pieces)
        dog = Dog(pieces)
        drone = Drone(pieces)
        owner = Owner(pieces)
        faces = Dictionary(
            uniqueKeysWithValues: Robot.Face.allCases.compactMap { face in
                Pictures.face(face).map { (face, pieces.picture($0, face == .asleep || face == .dark ? 0.6 : 1.5)) }
            })
        for kind in Pictures.Work.allCases {
            screens[kind] = (0..<4).compactMap { Pictures.work(kind, $0) }.map { pieces.picture($0, 0.9) }
        }
        for entity in [
            hall.root, wall.root, light.root, skyline.root, people, effects.root, dog.root, drone.root, owner.root,
        ] {
            root.addChild(entity)
        }
        root.addChild(shadow)
        await light.prepare()
        camera.perks = building.perks
        camera.fit(front: building.front)
    }

    // MARK: What is going on

    /// The office as it is now. The first call puts everyone where they belong; later ones let them walk there.
    public func show(
        _ scene: OfficeScene, building: Building, settings: Settings, now: Date, calendar: Calendar = .current
    ) -> [Moment] {
        self.settings = settings
        crowd.reducesMotion = settings.reducesMotion
        showLanes(settings.showsLanes)
        let changed = scene != self.scene || building != crowd.building
        if building != crowd.building { rebuild(building) }
        let workers = building.workers.values.sorted { $0.id < $1.id }
        let update = day.update(
            scene, workers, evening: settings.hours.isEvening(now, calendar), now: now, perks: building.perks)
        let new = workers.filter { crowd.figures[$0.id] == nil }
        if update.doing != doing || changed { stir() }
        if isOpen { for hire in new { passing[hire.id] = Self.greeting } }
        crowd.direct(update.doing, arriving: isOpen)
        doing = update.doing
        for moment in update.moments { play(moment) }
        if isOpen, !settings.reducesMotion, let hire = new.first { welcome(hire) }
        wall.update(scene, animated: isOpen && !settings.reducesMotion)
        if scene.decision != self.scene.decision || !isOpen { hall.showDecision(scene.decision) }
        if scene.hiring != self.scene.hiring { hall.lightTape(scene.hiring) }
        hall.frost?.isEnabled = !scene.meetings.isEmpty
        self.scene = scene
        if let following { follow(following) }
        setLight(now, calendar)
        dog.go(to: dogSpot(), at: crowd)
        drone.go(to: droneSpot(), has: building.perks.contains(.coffeeDrone))
        isOpen = true
        return update.moments
    }

    private func rebuild(_ building: Building) {
        hall.rebuild(building)
        if isOpen, !settings.reducesMotion { arrivals.bring(hall.new(since: crowd.building.perks)) }
        crowd.rebuild(building)
        camera.perks = building.perks
        camera.fit(front: building.front)
        shownScreens = [:]
        doors = building.doors
        airs = nil
        // What comes in is read where it ends, not where it hangs.
        if !arrivals.isMoving { Task { await readAir() } }
    }

    /// Whoever left the office is taken out of the picture.
    private func clearBodies() {
        for (id, body) in bodies where crowd.figures[id] == nil {
            body.root.removeFromParent()
            bodies[id] = nil
        }
    }

    /// The hub's three screens: the Task board, Activity and Usage.
    public func showBoards(_ boards: [Board]) {
        hall.showBoards(boards)
        stir()
    }

    /// Something changed: draw at full pace until every pose has eased to its end.
    public func stir(for seconds: Double = 1.2) {
        busyUntil = max(busyUntil, time + seconds)
        findWay()
    }

    private func play(_ moment: Moment) {
        stir()
        switch moment {
        case .shipped where !settings.celebrates: return
        case .shipped, .handover: if !settings.reducesMotion { crowd.play(moment) }
        case .mishap(let id):
            if !settings.reducesMotion, let place = place(of: id) { effects.puff(at: place + Vec(0, 0.4, 0)) }
        case .trained: break
        }
    }

    private func welcome(_ hire: Worker) {
        if hire.look == .toolbot { effects.openCrate(for: hire.id) }
        if doing["hr_recruiter"]?.mayIdle == true { crowd.greet(hire.look, by: "hr_recruiter") }
    }

    // MARK: Time

    /// Moves everything on, and says how soon the next picture is wanted.
    @discardableResult public func step(_ seconds: Double) -> Pace {
        time += seconds
        let still = settings.reducesMotion, figures = Array(crowd.figures.values)
        crowd.visitor = visitor
        var left = min(seconds, 0.5)
        while left > 0 {  // small steps, so that nobody jumps over a crossing after a slow picture
            crowd.step(min(left, 1.0 / 20))
            left -= 1.0 / 20
        }
        notePassing(seconds)
        var beat = Beat(time: time, passed: seconds, still: still)
        beat.scale = camera.view == .overview ? 1.15 : 1
        beat.pastime = still ? nil : Pastime.turn(figures, time)
        if camera.view == .walk { beat.guest = camera.lens.eye }
        var turning = false
        for figure in crowd.figures.values {
            let body = body(for: figure)
            beat.raise = figure.doing.place == .desk ? hall.desks[figure.id]?.raise ?? 0 : 0
            body.show(figure, beat)
            body.root.isEnabled = figure.presence > 0.01 && isDrawn(figure.spot.deck)
            if let placed = body as? Placed { turning = turning || !placed.isSettled(figure) || placed.isGlancing }
        }
        clearBodies()
        for level in crowd.building.levels + [.roof] { hall.show(level, isDrawn(level)) }
        lightLanes(under: figures)
        moveFurniture(seconds)
        let out = wall.step(seconds)
        hall.crane.position = Vec(Point(0, Hall.craneHome + 2.4 * out))
        effects.step(seconds, crowd)
        dog.step(seconds, still: still)
        drone.step(seconds)
        owner.step(beat)
        if let id = camera.watching, let place = place(of: id) { camera.aim(place) }
        makeRoom(seconds)
        findWay()
        camera.step(seconds, in: world)
        let isInside =
            camera.lens.isInside(front: crowd.building.front) || (camera.view != .overview && !camera.isComingIn)
        hall.show(inside: isInside)
        showShadow()
        hall.outside.show(sky: camera.view != .overview, phase: light.phase)
        skyline.show(camera.view != .overview && camera.deck == .roof, isDay: daylight.day > 0.5)
        hall.trifles.show(near: isInside ? camera.lens.eye : nil)
        let doorsMove = hall.doors.move(everyone, seconds, still: still)
        let moves =
            !crowd.isStill || doorsMove || abs(liftHeight - liftGoal) > 1e-6 || camera.isMoving || wall.isMoving
            || effects.isMoving || arrivals.isMoving || dog.isMoving || drone.isMoving || owner.isMoving
            || turning || !passing.isEmpty
        if moves || time < busyUntil { return .full }
        let lively = !still && (beat.pastime != nil || figures.contains(where: isLively))
        return lively ? .calm : .rest
    }

    private func isLively(_ figure: Figure) -> Bool {
        guard figure.presence > 0 else { return false }
        return [.type, .think, .talk].contains(figure.doing.action)
            || (figure.look == .toolbot && figure.doing.mark == .waiting)
    }

    private func body(for figure: Figure) -> any Body {
        if let body = bodies[figure.id], looks[figure.id] == figure.look { return body }
        bodies[figure.id]?.root.removeFromParent()
        let worker = crowd.building.workers[figure.id] ?? Worker(role: figure.id, look: figure.look)
        let body: any Body = figure.look == .human ? Human(worker, pieces) : Robot(worker, pieces, faces)
        people.addChild(body.root)
        bodies[figure.id] = body
        looks[figure.id] = figure.look
        return body
    }

    /// Chairs that roll in and out, the lift's platform, and what is on every desk's screens.
    private func moveFurniture(_ seconds: Double) {
        for (id, desk) in hall.desks {
            let figure = crowd.figures[id], isHere = figure?.spot == figure?.target && figure?.doing.place == .desk
            let sits = isHere ? figure?.seated ?? 0 : 0
            let spot = desk.spot.offset(0, -0.12 - 0.24 * sits)
            desk.chair?.position = Vec(
                spot.point, spot.deck.height + (desk.zone == "hub" ? Hall.hubHeight : FloorPlan.flat))
            light(desk, id, isHere && sits > 0.9 ? figure?.doing.action : nil)
        }
        let goal = liftGoal, far = goal - liftHeight
        let isThere = isRiding || settings.reducesMotion || abs(far) < 2.4 * seconds
        liftHeight = isThere ? goal : liftHeight + (far > 0 ? 2.4 : -2.4) * seconds
        hall.setLift(liftHeight)
        if arrivals.step(seconds) { Task { await readAir() } }
    }

    /// Lines fill in while the run works; an error is red; nobody there, or nothing running, is dark.
    private func light(_ desk: Hall.Desk, _ id: String, _ action: Doing.Action?) {
        var kind = desk.kind, step = 3
        switch action {
        case .type: step = settings.reducesMotion ? 3 : Int(time / 0.8) % 4
        case .read, .think, .still: break
        case .stuck: kind = .error
        default: step = -1
        }
        let state = "\(kind.rawValue)\(step)"
        guard shownScreens[id] != state else { return }
        shownScreens[id] = state
        for (index, screen) in desk.screens.enumerated() {
            let second = index == 1 && kind == .code ? Pictures.Work.terminal : kind
            let pictures = screens[second] ?? []
            screen.model?.materials = [
                pictures.indices.contains(step) ? pictures[step] : pieces.material("screen")
            ]
        }
    }

    /// Where the owner's figure stands, or nil when it is off or they are away.
    public func showOwner(at spot: Spot?) {
        guard spot != owner.goal else { return }
        owner.go(to: spot)
        dog.go(to: dogSpot(), at: crowd)
        stir()
    }
}
