import AppKit
import HQBuilding

/// The owner's camera, from keys, menus, the card and the list of places.
extension HallModel {
    public var view: Camera.View { stage?.camera.view ?? .overview }
    /// The picture is this much covered while it fades from one place to another.
    public var veil: Double { stage?.camera.veil ?? 0 }

    private func change(_ body: (Stage) -> Void) {
        guard let stage else { return }
        body(stage)
        canvas?.wake()
        redraw()
    }

    private func move(_ change: (inout Camera, Camera.World) -> Void) {
        self.change { stage in
            change(&stage.camera, stage.world)
            stage.letGoUnlessWatching()
        }
    }

    public func show(_ view: Camera.View) {
        guard view != self.view else { return }
        (aimed, hint) = (nil, nil)
        canvas?.letGoOfPointer()
        change { $0.show(view) }
        if view != .overview { onMove(view) }
    }

    /// V: into the hall and back.
    public func toggleView() { show(view == .walk ? .overview : .walk) }
    public func toggleBadges() { showsBadges.toggle() }
    public func zoom(_ factor: Double) { move { $0.zoom(factor, in: $1) } }

    /// ⌘0 and Home.
    public func goHome() {
        (selected, aimed) = (nil, nil)
        canvas?.letGoOfPointer()
        change { $0.goHome() }
    }

    /// Esc.
    public func goBack() {
        if showsHelp || showsGoTo {
            (showsHelp, showsGoTo) = (false, false)
            return takeKeys()
        }
        if view == .overview { return goHome() }
        (selected, aimed) = (nil, nil)
        change { $0.back() }
    }

    /// A click or the list: the camera glides there and their card opens.
    public func choose(_ worker: String) {
        selected = worker
        change { $0.watch(worker) }
    }

    public func follow(_ job: OfficeScene.Job) { change { $0.follow(job) } }

    public func stopFollowing() { change { $0.letGo() } }

    public func showLevel(_ level: Deck) { change { $0.showLevel(level) } }

    // MARK: Going somewhere

    public var destinations: [Destination] { stage?.crowd.building.destinations(names: names) ?? [] }

    public func go(to place: Destination) {
        aimed = nil
        showsGoTo = false
        selected = place.worker
        change { $0.go(to: place) }
    }

    /// On the mini-map: the place on the floor that is shown.
    public func go(to point: Point, _ deck: Deck) {
        guard let stage else { return }
        change { $0.go(to: Spot(point, facing: stage.camera.position.facing, deck: deck)) }
    }

    public func ride(to deck: Deck) { change { $0.ride(to: deck) } }
    public var liftStops: [Deck] {
        _ = picture
        return stage?.liftStops ?? []
    }

    public var pose: Camera.Pose? { stage?.camera.pose }
    public func show(_ pose: Camera.Pose) { change { $0.show(pose) } }

    /// Tab goes place by place; past the last one it leaves the office.
    func aimNext(_ step: Int) -> Bool {
        let all = destinations
        let now = aimed.flatMap { aimed in all.firstIndex { $0.id == aimed.id } } ?? (step > 0 ? -1 : all.count)
        guard all.indices.contains(now + step) else {
            aimed = nil
            return false
        }
        aimed = all[now + step]
        onAim(all[now + step])
        return true
    }

    func goToAimed() -> Bool {
        guard let aimed else { return false }
        go(to: aimed)
        return true
    }

    /// The card's close button: inside, the owner stays where they are.
    public func closeCard() {
        guard view != .overview else { return goHome() }
        selected = nil
        stopFollowing()
        takeKeys()
    }

    /// The keys go to the hall again, after a panel over it closes.
    public func takeKeys() { canvas?.window?.makeFirstResponder(canvas) }
    /// Something opens over the hall and needs the pointer.
    public func letGoOfPointer() { canvas?.letGoOfPointer() }

    /// W A S D in the overview.
    func hintToMove() {
        hint = "Press V to walk or F to fly"
        hintEnds?.cancel()
        hintEnds = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.hint = nil }
        }
    }

    /// Flying waits until the open space has been read.
    public var isPreparing: Bool {
        _ = picture
        return stage?.isPreparing ?? false
    }

    /// What the ⌥⌘M panel shows.
    public var report: [(name: String, value: String)] {
        _ = picture
        let keys = [
            ("Office has the keys", canvas?.hasKeys == true ? "yes" : "no"), ("Last key", canvas?.lastKey ?? "–"),
            ("Keys held", canvas?.keysHeld ?? "–"), ("Pictures drawn", "\(canvas?.drawn ?? 0)"),
        ]
        return keys + (stage?.report ?? [])
    }

    // MARK: From the picture

    /// Says whether there was something to click on.
    @discardableResult func click(_ point: CGPoint, _ size: CGSize, twice: Bool) -> Bool {
        guard let stage else { return false }
        aimed = nil
        switch stage.hit(point, size) {
        case .worker(let id):
            choose(id)
            if twice { onWatch(id) }
        case .parcel(let id): onHit(.parcel(id))
        case .card(let id): onHit(.card(id))
        case .meeting(let id): onHit(.meeting(id))
        case nil:
            selected = nil
            if twice { change { $0.go(to: point, size) } }
            return false
        }
        return true
    }

    func handle(_ gesture: Gesture) {
        move { camera, world in
            switch gesture {
            case .drag(let across, let along):
                camera.drag(across, along, gently: world.isGentle, inverted: world.isInverted)
            case .look(let right, let above): camera.look(right, above, gently: world.isGentle)
            case .pan(let across, let along): camera.pan(across, along, in: world)
            case .zoom(let factor): camera.zoom(factor, in: world)
            case .rotate(let angle): camera.rotate(angle)
            }
        }
    }

    /// The keys that are down now.
    func drive(_ drive: Camera.Drive) {
        guard let stage, stage.camera.drive != drive else { return }
        if !drive.isIdle { stage.letGo() }
        stage.camera.drive = view == .overview ? Camera.Drive() : drive
        canvas?.wake()
    }

    enum Gesture {
        case drag(Double, Double), pan(Double, Double), zoom(Double), rotate(Double)
        /// To the right and up, whatever the settings say.
        case look(Double, Double)
    }
}
