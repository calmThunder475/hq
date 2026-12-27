import CoreGraphics
import Foundation
import HQBuilding
import RealityKit

extension Stage {
    // MARK: For the overlay and the owner's clicks

    /// Where someone is, at the middle of their body.
    public func place(of worker: String) -> Vec? {
        crowd.figures[worker].map { Vec($0.spot.point, $0.height + 0.9) }
    }

    public struct Sign: Identifiable, Sendable {
        public let id: String
        public let mark: Doing.Mark
        public let look: Look
        public let place: Vec
    }

    /// Marks over heads. A robot shows its state on its face, so its "!" floats only while the badges are hidden.
    public func signs(badgesShown: Bool) -> [Sign] {
        crowd.figures.values.compactMap { figure in
            guard let mark = figure.doing.mark, figure.presence > 0.5, let body = bodies[figure.id] else { return nil }
            guard figure.look == .human || (mark == .waiting && !badgesShown) else { return nil }
            let place = Vec(figure.spot.point, figure.height) + Vec(0, body.top - drop(figure), 0)
            return Sign(id: figure.id, mark: mark, look: figure.look, place: place)
        }.sorted { $0.id < $1.id }
    }

    /// How much lower the head of someone who sits is. At a standing desk they stand.
    func drop(_ figure: Figure) -> Float {
        let stands = figure.doing.place == .desk && (hall.desks[figure.id]?.raise ?? 0) > 0
        return figure.look == .human && figure.hasSeat && !stands ? 0.4 * Float(figure.seated) : 0
    }

    /// Beside each zone's floor, never over people or a name.
    public func badges() -> [(badge: ZoneBadge, place: Vec)] {
        ZoneBadge.all(crowd.building, doing).compactMap { badge in
            guard let cell = crowd.building.cell(of: badge.id) else { return nil }
            return (badge, Vec(FloorPlan.badge(badge.id, in: cell), cell.deck.height + 0.4))
        }
    }

    /// The other zones carry their name alone. It lies over empty floor beside them.
    func nameplates() -> [(id: String, place: Vec)] {
        ZoneBadge.names(crowd.building).map { ($0, Vec(FloorPlan.nameplate($0), 0.3)) }
    }

    public enum Hit: Hashable, Sendable { case worker(String), parcel(String), card(String), meeting(String) }

    /// What is under a click: whichever person, robot, parcel or card has its middle nearest to it.
    public func hit(_ point: CGPoint, _ size: CGSize) -> Hit? {
        let lens = camera.lens
        var best: (hit: Hit, miss: Double)?
        func consider(_ hit: Hit, _ low: Vec, _ high: Vec, _ wide: Double) {
            guard let foot = lens.project(low, size), let head = lens.project(high, size) else { return }
            let scale = size.height / 2 / tan(lens.height(size) / 2) / foot.distance
            let line = Shape.distance(
                Point(point.x, point.y), Point(foot.point.x, foot.point.y), Point(head.point.x, head.point.y))
            // Of two in one place, the nearer to the camera.
            let miss = line / max(8, wide * scale) + foot.distance * 0.002
            if line < max(8, wide * scale), miss < best?.miss ?? .infinity { best = (hit, miss) }
        }
        for figure in crowd.figures.values where figure.presence > 0.5 {
            let low = Vec(figure.spot.point, figure.height)
            consider(.worker(figure.id), low, low + Vec(0, figure.look == .human ? 1.6 : 1.2, 0), 0.3)
        }
        for (id, parcel) in wall.parcels {
            consider(.parcel(id), parcel.position, parcel.position + Vec(0, 0.26, 0), 0.24)
        }
        for (id, card) in wall.cards { consider(.card(id), card.position, card.position + Vec(0, 0.46, 0), 0.28) }
        if best == nil, let meeting = scene.meetings.first {
            let room = Vec(FloorPlan.Place.meeting.center, Deck.gallery.height)
            consider(.meeting(meeting.id), room, room + Vec(0, 2, 0), 3)
        }
        return best?.hit
    }

    public func watch(_ worker: String) {
        guard let place = place(of: worker) else { return }
        following = nil
        camera.watch(worker, at: place)
        stir()
    }

    /// Stays with a task: when it is finished and someone else builds on it, the camera goes on to them.
    public func follow(_ job: OfficeScene.Job) {
        var now = job
        if !scene.jobs.contains(where: { $0.goal == job.goal && $0.task == job.task }) {
            let next = scene.handovers.first { $0.id.hasPrefix("\(job.goal)/\(job.task)>") }
            let task = next.map { String($0.id.dropFirst("\(job.goal)/\(job.task)>".count)) }
            guard let found = scene.jobs.first(where: { $0.goal == job.goal && $0.task == task }) else {
                return following = job
            }
            now = found
        }
        following = now
        guard camera.watching != now.worker, let place = place(of: now.worker) else { return }
        if camera.watching == nil {
            camera.watch(now.worker, at: place)
        } else {
            camera.passOn(to: now.worker, at: place)
        }
        stir()
    }

    /// Esc.
    public func goHome() {
        following = nil
        camera.reset()
        stir()
    }

    /// The owner took the camera somewhere else.
    public func letGo() { following = nil }

    func letGoUnlessWatching() { if camera.watching == nil { following = nil } }

    /// Another level, from the switcher.
    public func showLevel(_ level: Deck) {
        following = nil
        camera.show(level: level)
        stir()
    }

    /// What stands above the floor on show isn't drawn.
    func isDrawn(_ deck: Deck) -> Bool {
        if deck == .roof { return camera.view != .overview || camera.level <= .gallery }
        return camera.view != .overview || deck <= max(camera.level, .gallery)
    }
}
