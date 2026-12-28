import CoreGraphics
import Foundation
import HQBuilding
import Testing
import simd

@testable import HQScene

/// Owner change 14 with the real models: every place by foot and by air, and never in or through anything.
@MainActor @Suite(.serialized) struct FreeRoamTests {
    static let noon = Date(timeIntervalSince1970: 1_766_577_600)

    /// One hall with everyone at their desk, its open space read once.
    private static var made: Task<Stage, Never>?
    private func stage(still: Bool = false) async -> Stage { await Self.stage(&Self.made, still: still) }

    /// Each suite keeps its own hall: suites run beside each other.
    static func stage(_ made: inout Task<Stage, Never>?, still: Bool = false) async -> Stage {
        let task =
            made
            ?? Task {
                let building = Building.opening(), stage = await Stage(building, await Shared.pieces())
                _ = stage.show(OfficeScene(), building: building, settings: .init(), now: noon)
                await stage.readAir()
                return stage
            }
        made = task
        let stage = await task.value
        _ = stage.show(
            OfficeScene(), building: .opening(), settings: .init(reducesMotion: still), now: noon,
            calendar: StageTests.calendar)
        stage.goHome()
        for _ in 0..<60 { stage.step(1.0 / 20) }
        return stage
    }

    /// Nobody closer than half a metre, and nothing where the eyes are.
    private func check(_ stage: Stage, _ what: String) {
        let eye = stage.camera.lens.eye
        if stage.airs?.at(eye)?.isSolid(eye) == true { Issue.record("\(what): in something at \(eye)") }
        // Open cubes are at least 20 cm from anything; a glide may cut a cube's corner by a hair. Doors are narrower.
        if stage.camera.view == .fly, stage.airs?.at(eye).map({ Camera.isRoom(at: eye, in: $0, stage.world) }) != true,
            stage.airs?.at(eye)?.nearest(eye, within: 1).map({ simd_distance($0, eye) < 0.25 }) != true
        {
            Issue.record("\(what): too close to something at \(eye)")
        }
        for figure in stage.crowd.figures.values where figure.presence > 0.3 {
            let feet = Vec(figure.spot.point, figure.height)
            guard eye.y > feet.y, eye.y < feet.y + 1.9 else { continue }
            let far = simd_distance(Vec(eye.x, 0, eye.z), Vec(feet.x, 0, feet.z))
            if far < 0.4 { Issue.record("\(what): \(far) m from \(figure.id)") }
        }
    }

    func arrive(_ stage: Stage, _ what: String) async {
        await stage.search?.value
        for _ in 0..<150 where stage.camera.journey != nil {
            stage.step(1.0 / 30)
            check(stage, what)
        }
        #expect(stage.camera.journey == nil, "\(what) never ends")
    }

    @Test(arguments: [Camera.View.walk, .fly]) func goToReachesEveryPlace(view: Camera.View) async {
        let stage = await stage()
        stage.show(view)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        for place in stage.crowd.building.destinations() {
            stage.go(to: place)
            await stage.search?.value
            // The terrace is over the roof: there the picture fades, unless the owner takes the lift.
            if case .fade = stage.camera.journey, place.spot.deck != .roof {
                Issue.record("no way to \(place.name) in \(view)")
            }
            await arrive(stage, "\(view) to \(place.name)")
            let far = stage.camera.position.point.distance(to: place.spot.point)
            #expect(far < 0.75, "\(place.name): \(far) m away")
            #expect(stage.camera.deck == place.spot.deck, "\(place.name)")
        }
    }

    @Test(arguments: 0..<8) func randomWaysNeverGoIntoAnything(seed: Int) async {
        let stage = await stage()
        var numbers = Numbers(seed: UInt64(seed) + 3)
        stage.show(seed.isMultiple(of: 2) ? .walk : .fly)
        for _ in 0..<40 { stage.step(1.0 / 30) }
        let places = stage.crowd.building.destinations()
        for round in 0..<14 {
            if round.isMultiple(of: 5) {
                stage.go(to: places[Int.random(in: places.indices, using: &numbers)])
                await arrive(stage, "glide")
            }
            // Someone is sent about, so that people move too.
            stage.crowd.play(.handover(from: "tech_lead", next: round.isMultiple(of: 2) ? "ceo" : "ui_ux_designer"))
            stage.camera.drag(.random(in: -900...900, using: &numbers), .random(in: -200...200, using: &numbers))
            stage.camera.drive = .init(
                forward: .random(in: -0.3...1, using: &numbers), side: .random(in: -1...1, using: &numbers),
                rise: .random(in: -1...1, using: &numbers), isFast: .random(using: &numbers))
            for _ in 0..<70 {
                stage.step(1.0 / 30)
                check(stage, "\(stage.camera.view), seed \(seed)")
            }
        }
        stage.camera.drive = .init()
    }

    @Test func theLiftTakesTheOwnerUpAndDown() async {
        let stage = await stage()
        stage.show(.walk)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        let shaft = FloorPlan.Place.lift.center
        stage.go(to: Spot(shaft + Point(0, -1.6)))
        await arrive(stage, "to the lift")
        stage.camera.drive = .init(forward: 1)
        for _ in 0..<40 where !stage.camera.walker.isInLift { stage.step(1.0 / 30) }
        for _ in 0..<10 { stage.step(1.0 / 30) }
        stage.camera.drive = .init()
        #expect(stage.liftStops == [.hall, .gallery, .roof])
        stage.ride(to: .gallery)
        await arrive(stage, "up")
        #expect(abs(Double(stage.camera.lens.eye.y) - FloorPlan.deck - 1.65) < 0.01 && stage.camera.deck == .gallery)
        #expect(abs(stage.liftHeight - FloorPlan.deck) < 0.1)
        stage.ride(to: .hall)
        await arrive(stage, "down")
        #expect(stage.camera.deck == .hall)
    }

    @Test func withReduceMotionEveryWayIsAFade() async {
        let stage = await stage(still: true)
        stage.show(.walk)
        for _ in 0..<30 { stage.step(1.0 / 30) }
        for name in ["meeting", "coffee", "worker-ceo", "floor-1"] {
            guard let place = stage.crowd.building.destinations().first(where: { $0.id == name }) else { continue }
            let before = stage.camera.lens
            stage.go(to: place)
            var seen: Set<[Float]> = [], covered = 0.0
            for _ in 0..<30 {
                stage.step(1.0 / 60)
                let eye = stage.camera.lens.eye
                seen.insert([eye.x, eye.y, eye.z])
                covered = max(covered, stage.camera.veil)
            }
            #expect(seen.count == 2 && seen.contains([before.eye.x, before.eye.y, before.eye.z]), "\(name)")
            #expect(covered > 0.9 && stage.camera.veil == 0)
        }
    }

    @Test func aSavedViewComesBackTheSame() async throws {
        let stage = await stage()
        for view in [Camera.View.walk, .fly, .overview] {
            stage.show(view)
            for _ in 0..<60 { stage.step(1.0 / 30) }
            stage.camera.drag(120, 30)
            stage.camera.drive = .init(forward: 1)
            for _ in 0..<40 { stage.step(1.0 / 30) }
            stage.camera.drive = .init()
            for _ in 0..<40 { stage.step(1.0 / 30) }
            let lens = stage.camera.lens
            let saved = try JSONDecoder().decode(Camera.Pose.self, from: JSONEncoder().encode(stage.camera.pose))
            stage.goHome()
            for _ in 0..<60 { stage.step(1.0 / 30) }
            stage.show(saved)
            await stage.search?.value
            for _ in 0..<150 { stage.step(1.0 / 30) }
            #expect(simd_distance(stage.camera.lens.eye, lens.eye) < 0.01, "\(view)")
            #expect(simd_distance(stage.camera.lens.target, lens.target) < 0.01, "\(view)")
        }
    }

    @Test func doorsOpenForWhoeverComesNear() async throws {
        let stage = await stage()
        stage.show(.walk)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        let door = try #require(stage.crowd.building.doors.first)
        #expect(stage.hall.doors.openness(of: door) == 0)
        stage.go(to: door.spot.offset(0, -0.8))
        await arrive(stage, "to the door")
        for _ in 0..<30 { stage.step(1.0 / 30) }
        #expect(stage.hall.doors.openness(of: door) == 1)
        stage.camera.drive = .init(forward: 1)
        for _ in 0..<30 { stage.step(1.0 / 30) }
        stage.camera.drive = .init()
        #expect(stage.whereabouts == "Meeting room, mezzanine")
        // Esc leaves the room, and the next one goes back to the overview.
        stage.back()
        await arrive(stage, "out of the room")
        #expect(stage.camera.view == .walk && stage.whereabouts != "Meeting room, mezzanine")
        stage.back()
        #expect(stage.camera.view == .overview)
    }

    @Test(arguments: [
        ["tech_lead", "ui_ux_designer"], ["ceo", "qa_engineer"], ["product_manager", "tech_lead"],
        ["backend_developer", "ceo"],
    ]) func someoneWhoseWayIsBlockedGetsPast(pair: [String]) async throws {
        let building = Building.opening(), stage = await Stage(building, await Shared.pieces())
        _ = stage.show(OfficeScene(), building: building, settings: .init(), now: Self.noon)
        await stage.readAir()
        let (from, next) = (pair[0], pair[1])
        for _ in 0..<60 { stage.step(1.0 / 20) }
        stage.show(.walk)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        stage.crowd.play(.handover(from: from, next: next))
        stage.step(0.05)
        for _ in 0..<20 { stage.step(1.0 / 20) }
        let way = stage.crowd.next(of: from, 6)
        let ahead = try #require(way.last)
        stage.go(to: Spot(ahead))
        await arrive(stage, "in the way")
        for _ in 0..<1200 where stage.crowd.figures[from]?.errands.isEmpty == false {
            stage.step(1.0 / 20)
            check(stage, "in the way")
        }
        #expect(stage.crowd.figures[from]?.errands.isEmpty == true)
    }

    @Test func aDoubleClickGoesThere() async throws {
        let stage = await stage(), size = CGSize(width: 1280, height: 800)
        let wanted = FloorPlan.zone("lounge").cell.center + Point(0, -4.2)
        let point = try #require(stage.camera.lens.project(Vec(wanted, 0), size)).point
        stage.go(to: point, size)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        #expect(stage.camera.view == .overview && stage.camera.target.ground.distance(to: wanted) < 0.1)
        stage.goHome()
        stage.show(.walk)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        let before = stage.camera.position.point
        stage.go(to: CGPoint(x: 640, y: 520), size)
        await arrive(stage, "a double-click")
        #expect(stage.camera.position.point.distance(to: before) > 1 && stage.camera.view == .walk)
    }

    @Test func whoeverTheOwnerWalksUpToLooksAndNods() async throws {
        let building = Building.opening(), stage = await Stage(building, await Shared.pieces())
        _ = stage.show(
            OfficeScene(), building: building, settings: .init(), now: Self.noon, calendar: StageTests.calendar)
        await stage.readAir()
        stage.show(.walk)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        for id in ["tech_lead", "backend_developer"] {
            let body = try #require(stage.bodies[id] as? Placed), figure = try #require(stage.crowd.figures[id])
            #expect(abs(body.look) < 0.02)
            for side in [1.2, -1.2] {
                stage.go(to: Spot(figure.spot.offset(side, -0.2).point))
                await stage.search?.value
                for _ in 0..<150 { stage.step(1.0 / 30) }
                let way = body.root.convert(position: stage.camera.lens.eye, from: nil)
                #expect(abs(body.look) > 0.8 && (body.look > 0) == (way.x < 0), "\(id), \(side): \(body.look)")
                #expect(!body.isGlancing)
            }
            stage.go(to: Spot(Point(-2.4, 0.9)))
            await stage.search?.value
            for _ in 0..<200 { stage.step(1.0 / 30) }
            #expect(abs(body.look) < 0.02)
        }
    }
}

extension FreeRoamTests {
    /// A grown building: every place on the new level is reached, and the lift goes there and back.
    @Test func aNewLevelIsInGoToAndInTheLift() async throws {
        var building = Building.opening()
        building.rules = GrowthRules(first: .levels)
        for number in 0..<48 {
            building.hire(Worker(role: Roster.all[number % 32].role, id: "extra-\(number)", temporary: true))
        }
        let level = try #require(building.levels.first)
        let stage = await Stage(building, await Shared.pieces())
        _ = stage.show(
            OfficeScene(), building: building, settings: .init(), now: Self.noon, calendar: StageTests.calendar)
        await stage.readAir()
        for view in [Camera.View.fly, .walk] {
            stage.show(view)
            for _ in 0..<60 { stage.step(1.0 / 30) }
            for place in building.destinations() where place.spot.deck == level {
                stage.go(to: place)
                await arrive(stage, "\(view) to \(place.name)")
                #expect(stage.camera.position.point.distance(to: place.spot.point) < 0.75, "\(view) \(place.name)")
                #expect(stage.camera.deck == level)
            }
        }
        stage.go(to: Spot(FloorPlan.Place.lift.center + Point(0, -1.6)))
        await arrive(stage, "to the lift")
        stage.camera.drive = .init(forward: 1)
        for _ in 0..<50 where !stage.camera.walker.isInLift { stage.step(1.0 / 30) }
        for _ in 0..<10 { stage.step(1.0 / 30) }
        stage.camera.drive = .init()
        for deck in [level, .gallery, .hall] {
            #expect(stage.liftStops == [.hall, .gallery] + building.levels + [.roof])
            stage.ride(to: deck)
            await arrive(stage, "to \(deck)")
            for _ in 0..<5 { stage.step(1.0 / 30) }
            #expect(stage.camera.deck == deck && abs(Double(stage.camera.lens.eye.y) - deck.height - 1.65) < 0.02)
        }
    }
}
