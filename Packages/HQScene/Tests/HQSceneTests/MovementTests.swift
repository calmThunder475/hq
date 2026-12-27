import Foundation
import HQBuilding
import Testing
import simd

@testable import HQScene

/// Trial finding 26 and owner change 16: the keys move the owner, from everywhere and at the speeds they asked for.
@MainActor @Suite(.serialized) struct MovementTests {
    private static var made: Task<Stage, Never>?
    private func stage() async -> Stage { await FreeRoamTests.stage(&Self.made) }
    private func run(_ stage: Stage, _ seconds: Double, _ drive: Camera.Drive = .init()) {
        stage.drive(drive)
        for _ in 0..<Int(seconds * 60) { stage.step(1.0 / 60) }
    }
    private func enter(_ stage: Stage, _ view: Camera.View) {
        stage.show(view)
        run(stage, 1.2)
    }

    @Test(arguments: [Camera.View.walk, .fly]) func everyKeyMovesFromTheStart(view: Camera.View) async throws {
        let stage = await stage()
        let keys: [Camera.Drive] = [
            .init(forward: 1), .init(forward: -1), .init(side: 1), .init(side: -1),
        ]
        for key in keys + (view == .fly ? [.init(rise: 1), .init(rise: -1)] : []) {
            stage.goHome()
            run(stage, 1.2)
            enter(stage, view)
            let eye = stage.camera.eye, air = try #require(stage.airs?.hall)
            #expect(air.isOpen(eye) && (view == .fly || stage.crowd.ways.isFree(eye.ground, .hall)))
            run(stage, 2, key)
            #expect(simd_distance(eye, stage.camera.eye) > 0.6, "\(view) \(key)")
        }
    }

    @Test func theSpeedsAreTheOnesAskedFor() async {
        let stage = await stage()
        func fastest(_ view: Camera.View, fast: Bool, _ settings: Stage.Settings) -> Double {
            _ = stage.show(
                OfficeScene(), building: .opening(), settings: settings, now: FreeRoamTests.noon,
                calendar: StageTests.calendar)
            stage.goHome()
            run(stage, 1.2)
            enter(stage, view)
            var best = 0.0, first = 0.0
            stage.drive(.init(forward: 1, isFast: fast))
            for number in 0..<60 {
                stage.step(1.0 / 60)
                let speed = Double(simd_length(stage.camera.speed))
                if number == 0 { first = speed }
                best = max(best, speed)
            }
            stage.drive(.init())
            #expect(first < best * 0.25, "it starts softly")
            return best
        }
        for (view, fast, wanted) in [
            (Camera.View.walk, false, 2.5), (.walk, true, 5.0), (.fly, false, 8), (.fly, true, 20),
        ] {
            #expect(abs(fastest(view, fast: fast, .init()) / wanted - 1) < 0.02)
            #expect(abs(fastest(view, fast: fast, .init(pace: 1.5)) / wanted - 1.5) < 0.03)
            #expect(abs(fastest(view, fast: fast, .init(isGentle: true)) / wanted - 0.55) < 0.02)
        }
    }

    // MARK: The stair

    /// Stands before the stair, looks at it, and holds one key.
    private func approach(_ stage: Stage, _ spot: Spot, aim: Double) {
        stage.camera.stand(at: spot, stage.world)
        let way = FloorPlan.stair - stage.camera.walker.point
        (stage.camera.heading, stage.camera.speed) = (atan2(-way.x, way.y) + aim * .pi / 180, .zero)
    }

    @Test(arguments: 0..<8) func theStairIsClimbedFromEverySide(side: Int) async throws {
        let stage = await stage()
        enter(stage, .walk)
        for (aim, isFast) in [(0.0, false), (25, true), (-25, false)] {
            approach(stage, Spot(FloorPlan.stair + .at(Double(side) * 45, 4.6)), aim: aim)
            stage.drive(.init(forward: 1, isFast: isFast))
            var seconds = 0.0
            while stage.camera.walker.footing != .floor(.gallery), seconds < 25 {
                stage.step(1.0 / 60)
                seconds += 1.0 / 60
            }
            stage.drive(.init())
            #expect(stage.camera.walker.footing == .floor(.gallery), "\(side), \(aim): \(stage.camera.walker)")
            run(stage, 0.5)
        }
    }

    @Test(arguments: 0..<8) func theStairLeadsDownFromEverySideOfTheMezzanine(side: Int) async throws {
        let stage = await stage()
        enter(stage, .walk)
        // Eight places along the mezzanine's edge at the stair.
        let from = Point(FloorPlan.stair.x - 1.6 + 0.75 * Double(side), FloorPlan.back + 0.6)
        let spot = Spot(try #require(stage.crowd.ways.nearestFree(from, .gallery)), deck: .gallery)
        approach(stage, spot, aim: 0)
        stage.drive(.init(forward: 1))
        for _ in 0..<1200 where stage.camera.walker.footing != .floor(.hall) { stage.step(1.0 / 60) }
        stage.drive(.init())
        #expect(stage.camera.walker.footing == .floor(.hall), "\(side): \(stage.camera.walker)")
    }

    @Test func onTheStepsTheKeysGoUpAndDownAndLettingGoStops() async {
        let stage = await stage()
        enter(stage, .walk)
        approach(stage, Spot(FloorPlan.stair + .at(180, 4.6)), aim: 0)
        stage.drive(.init(forward: 1))
        for _ in 0..<1200 where stage.camera.walker.height < 2 { stage.step(1.0 / 60) }
        run(stage, 0.6)
        let height = stage.camera.walker.height
        run(stage, 1)
        #expect(height >= 2 && stage.camera.walker.height == height)
        // Looking elsewhere is fine; no aim is needed.
        stage.camera.drag(120, 0)
        run(stage, 0.7, .init(forward: 1))
        #expect(stage.camera.walker.height > height + 0.3)
        run(stage, 1.5)
        let top = stage.camera.walker.height
        run(stage, 1.2, .init(forward: -1))
        #expect(stage.camera.walker.height < top - 0.4)
        run(stage, 12, .init(forward: -1))
        #expect(stage.camera.walker.deck == .hall && stage.camera.walker.height == 0)
    }

    @Test func walkingPastTheStairDoesNotPullTheOwnerIn() async {
        let stage = await stage()
        enter(stage, .walk)
        let from = FloorPlan.stair + Point(-3.9, -3)
        guard stage.crowd.ways.isFree(from, .hall) else { return }
        stage.camera.stand(at: Spot(from), stage.world)
        (stage.camera.heading, stage.camera.speed) = (0, .zero)
        run(stage, 1.5, .init(forward: 1))
        #expect(stage.camera.climb == nil && stage.camera.walker.footing == .floor(.hall))
    }

    // MARK: Doors

    @Test func flyingPassesEveryDoorInAndOut() async throws {
        let stage = await stage()
        enter(stage, .fly)
        let air = try #require(stage.airs?.hall)
        for door in stage.crowd.building.doors {
            for (off, aim, height) in [
                (0.0, 0.0, 1.55), (0.3, 0, 1.55), (-0.3, 0, 1.7), (0, 20, 1.55), (0.1, -20, 2.2),
            ] {
                let place = Vec(door.spot.offset(off, -1.3).point, door.spot.deck.height + height)
                stage.camera.eye = try #require(air.nearest(place))
                (stage.camera.heading, stage.camera.nod) = ((door.spot.facing + aim) * .pi / 180, 0)
                stage.camera.speed = .zero
                func depth() -> Double {
                    (stage.camera.eye.ground - door.spot.point).turned(-door.spot.facing).y
                }
                stage.drive(.init(forward: 1))
                for _ in 0..<120 where depth() < 0.3 {
                    stage.step(1.0 / 60)
                    #expect(!air.isSolid(stage.camera.eye))
                }
                let into = depth()
                #expect(into >= 0.3, "into \(door.spot.point), \(off), \(aim): \(into)")
                run(stage, 0.5)
                stage.drive(.init(forward: -1))
                for _ in 0..<150 where depth() > -0.5 { stage.step(1.0 / 60) }
                #expect(depth() <= -0.5, "out of \(door.spot.point), \(off), \(aim): \(depth())")
                run(stage, 0.3)
            }
        }
    }

    // MARK: Looking, and the open space

    @Test func draggingRightLooksRight() {
        var camera = Camera()
        camera.show(.walk, in: nil)
        for _ in 0..<60 { camera.step(1.0 / 30, in: nil) }
        let before = camera.ahead
        camera.drag(100, 0)
        #expect(camera.ahead.x > before.x + 0.2, "to the right, looking along the hall")
        camera.drag(-100, 60)
        #expect(camera.ahead.y < before.y - 0.1, "down")
        camera.drag(0, -60)
        camera.drag(100, 60, inverted: true)
        #expect(camera.ahead.x < before.x - 0.2 && camera.ahead.y > before.y + 0.1)
    }

    @Test func flyingWaitsForTheOpenSpaceAndThenStartsByItself() async {
        let building = Building.opening(), stage = await Stage(building, await Shared.pieces())
        _ = stage.show(OfficeScene(), building: building, settings: .init(), now: FreeRoamTests.noon)
        enter(stage, .fly)
        #expect(stage.isPreparing)
        let eye = stage.camera.eye
        run(stage, 0.5, .init(forward: 1))
        #expect(stage.camera.eye == eye && stage.camera.refusal == .preparing)
        var told = false
        stage.onNews = { told = true }
        await stage.readAir()
        #expect(told && !stage.isPreparing)
        for _ in 0..<60 { stage.step(1.0 / 60) }
        #expect(simd_distance(stage.camera.eye, eye) > 1, "the key is still down")
        stage.drive(.init())
    }

    @Test(arguments: [Vec(0, 1, -20.6), Vec(-30, 3, -20), Vec(0, 12.55, -56.5), Vec(18.9, 0.02, -30)])
    func whoeverIsOutsideTheOpenSpaceIsBroughtBack(place: Vec) async {
        let stage = await stage()
        enter(stage, .fly)
        stage.camera.eye = place
        run(stage, 1.5)
        #expect(stage.airs?.at(stage.camera.eye)?.isOpen(stage.camera.eye) == true, "\(stage.camera.eye)")
        let eye = stage.camera.eye
        var far: Float = 0
        for drive in [Camera.Drive(forward: 1), .init(forward: -1), .init(side: 1), .init(side: -1)] {
            run(stage, 0.8, drive)
            far = max(far, simd_distance(stage.camera.eye, eye))
        }
        #expect(far > 0.5)
    }

    @Test func aWayThatTakesTooLongIsAFade() async {
        let stage = await stage()
        enter(stage, .fly)
        guard let place = stage.crowd.building.destinations().first(where: { $0.id == "training" }) else { return }
        stage.go(to: place)
        guard case .seek = stage.camera.journey else {
            Issue.record("the way is looked for on the main thread")
            return
        }
        // No pause for the search to report in.
        for _ in 0..<11 { stage.step(1.0 / 60) }
        guard case .fade = stage.camera.journey else {
            Issue.record("it still waits after 180 ms")
            return
        }
        await stage.search?.value
        for _ in 0..<40 { stage.step(1.0 / 60) }
        #expect(stage.camera.journey == nil && stage.camera.position.point.distance(to: place.spot.point) < 0.75)
    }

    /// Finding 26, step 3: a walk round the hall says why each step was refused. Nothing may hold for long.
    @Test(arguments: [Camera.View.walk, .fly]) func aWalkRoundTheHallIsNeverStuck(view: Camera.View) async {
        let stage = await stage()
        enter(stage, view)
        var numbers = Numbers(seed: 26), why: [String: Int] = [:]
        for _ in 0..<60 {
            stage.drive(.init(forward: 1))
            stage.camera.look(.random(in: -500...500, using: &numbers), 0)
            for _ in 0..<60 {
                stage.step(1.0 / 60)
                why[stage.camera.refusal?.rawValue ?? "taken", default: 0] += 1
            }
        }
        stage.drive(.init())
        print("REFUSED", view, why.sorted { $0.key < $1.key })
        // Straight at a wall is the only thing that stops them; every way out works at once.
        var free = 0
        for turn in 0..<8 {
            let eye = stage.camera.eye
            stage.camera.heading = Double(turn) * .pi / 4
            run(stage, 0.5, .init(forward: 1))
            if simd_distance(eye, stage.camera.eye) > 0.3 { free += 1 }
        }
        #expect(free >= 3)
    }
}
