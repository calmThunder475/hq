import Foundation
import HQBuilding
import RealityKit
import Testing
import simd

@testable import HQScene

/// Owner change 15 with the real models, everything on: the owner gets everywhere and is never in anything.
@MainActor @Suite(.serialized) struct WingSceneTests {
    private static var made: Task<Stage, Never>?
    static let full = Building.opening()
    /// With every item switched off.
    static let bare: Building = {
        var building = Building.opening()
        building.setPerks([])
        return building
    }()

    private func stage(still: Bool = false) async -> Stage {
        let task =
            Self.made
            ?? Task {
                let stage = await Stage(Self.full, await Shared.pieces())
                _ = stage.show(OfficeScene(), building: Self.full, settings: .init(), now: FreeRoamTests.noon)
                await stage.readAir()
                return stage
            }
        Self.made = task
        let stage = await task.value
        _ = stage.show(
            OfficeScene(), building: Self.full, settings: .init(reducesMotion: still), now: FreeRoamTests.noon,
            calendar: StageTests.calendar)
        stage.goHome()
        for _ in 0..<60 { stage.step(1.0 / 20) }
        return stage
    }

    private func arrive(_ stage: Stage, _ what: String) async {
        await stage.search?.value
        for _ in 0..<200 where stage.camera.journey != nil {
            stage.step(1.0 / 30)
            let eye = stage.camera.lens.eye
            if stage.airs?.at(eye)?.isSolid(eye) == true { Issue.record("\(what): in something at \(eye)") }
        }
        #expect(stage.camera.journey == nil, "\(what) never ends")
    }

    @Test(arguments: [Camera.View.walk, .fly]) func everyItemIsInGoTo(view: Camera.View) async {
        let stage = await stage()
        stage.show(view)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        let places = stage.crowd.building.destinations()
        for id in Wing.Zone.allCases.map({ "wing-" + $0.rawValue }) { #expect(places.contains { $0.id == id }) }
        for place in places where place.worker == nil {
            stage.go(to: place)
            await stage.search?.value
            // Only the roof is out of the building: there the picture fades, as with the lift.
            if case .fade = stage.camera.journey, place.spot.deck != .roof, places.last?.spot.deck != .roof {
                Issue.record("no way to \(place.name) in \(view)")
            }
            await arrive(stage, "\(view) to \(place.name)")
            #expect(stage.camera.position.point.distance(to: place.spot.point) < 0.75, "\(place.name)")
            #expect(stage.camera.deck == place.spot.deck, "\(place.name)")
        }
    }

    @Test(arguments: [false, true]) func theSlideEndsInThePlayZone(still: Bool) async {
        let stage = await stage(still: still)
        stage.show(.walk)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        stage.go(to: Spot(Point(38.6, 34.4), facing: 90, deck: .gallery))
        await arrive(stage, "to the slide")
        stage.camera.drive = .init(forward: 1)
        var lowest = 9.0, wasSliding = false
        for _ in 0..<240 where stage.camera.walker.deck == .gallery || stage.camera.journey != nil {
            stage.step(1.0 / 30)
            if case .slide = stage.camera.journey { wasSliding = true }
            lowest = min(lowest, Double(stage.camera.lens.eye.y))
        }
        stage.camera.drive = .init()
        #expect(wasSliding == !still && lowest < 1.7)
        #expect(stage.camera.walker.deck == .hall)
        #expect(stage.camera.walker.point.distance(to: Wing.slideEnd.point) < 0.8)
    }

    @Test func theLiftGoesOutOntoTheTerrace() async {
        let stage = await stage()
        stage.show(.walk)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        stage.go(to: Spot(FloorPlan.Place.lift.center + Point(0, -1.6)))
        await arrive(stage, "to the lift")
        stage.camera.drive = .init(forward: 1)
        for _ in 0..<40 where !stage.camera.walker.isInLift { stage.step(1.0 / 30) }
        for _ in 0..<10 { stage.step(1.0 / 30) }
        stage.camera.drive = .init()
        #expect(stage.liftStops == [.hall, .gallery, .roof])
        stage.ride(to: .roof)
        // The shaft goes on through the roof: a ride with the platform, not a fade.
        guard case .ride = stage.camera.journey else {
            Issue.record("no ride to the roof")
            return
        }
        for _ in 0..<60 { stage.step(1.0 / 30) }
        #expect(abs(stage.liftHeight - Double(stage.camera.lens.eye.y - Camera.eyes)) < 0.15)
        await arrive(stage, "to the roof")
        #expect(stage.camera.deck == .roof && Building.title(of: .roof) == "roof")
        stage.camera.heading = 0
        stage.camera.drive = .init(forward: 1)
        for _ in 0..<90 { stage.step(1.0 / 30) }
        stage.camera.drive = .init()
        #expect(!stage.camera.walker.isInLift && stage.camera.walker.deck == .roof)
        #expect(stage.camera.walker.point.y < Wing.terrace.far)
    }

    @Test func whoeverFliesTakesTheLiftToTheTerraceToo() async {
        let stage = await stage()
        let shaft = FloorPlan.Place.lift.center
        stage.show(.fly)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        #expect(stage.liftStops.isEmpty)
        stage.go(to: Spot(shaft + Point(0, -2.2)))
        await arrive(stage, "to the lift")
        stage.camera.drive = .init(forward: 1)
        for _ in 0..<60 where !stage.camera.isInLift { stage.step(1.0 / 30) }
        stage.camera.drive = .init()
        for _ in 0..<10 { stage.step(1.0 / 30) }
        #expect(stage.liftStops == [.hall, .gallery, .roof])
        for deck in [Deck.gallery, .roof, .hall, .roof] {
            stage.ride(to: deck)
            await arrive(stage, "to \(deck)")
            #expect(stage.camera.deck == deck && stage.camera.isInLift, "\(deck)")
        }
        stage.camera.heading = 0
        stage.camera.drive = .init(forward: 1)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        stage.camera.drive = .init()
        #expect(!stage.camera.isInLift && stage.camera.deck == .roof)
        #expect(stage.camera.position.point.y > Wing.liftDoor.y)
    }

    @Test func aDoubleClickOnTheTerraceFromAboveGoesThere() async throws {
        let stage = await stage(), size = CGSize(width: 1000, height: 720), middle = Wing.terrace.center
        let point = try #require(stage.camera.lens.project(Vec(middle, Deck.roof.height), size)?.point)
        let spot = try #require(stage.floor(under: point, size))
        #expect(spot.deck == .roof && spot.point.distance(to: middle) < 0.1)
    }

    /// It stands over the meeting room, so it isn't drawn while the owner looks at someone in there.
    @Test func fromAboveTheTerraceIsNeverInTheWay() async {
        let stage = await stage()
        #expect(stage.isDrawn(.roof), "in the approved overview it is there")
        stage.go(to: Spot(FloorPlan.Place.meeting.center, deck: .gallery))
        await arrive(stage, "to the meeting room")
        #expect(!stage.isDrawn(.roof))
        stage.go(to: Spot(Wing.terrace.center, deck: .roof))
        await arrive(stage, "to the terrace")
        #expect(stage.isDrawn(.roof))
        stage.goHome()
    }

    @Test func theRoofIsWholeWithoutTheTerrace() async {
        let hall = Hall(Self.full, await Shared.pieces())
        func parts() -> Set<String> {
            var out: Set<String> = []
            hall.root.each { if $0.name.hasPrefix("noterrace") { out.insert($0.name) } }
            return out
        }
        #expect(parts().isEmpty)
        hall.rebuild(Self.bare)
        #expect(parts().contains("noterrace") && parts().contains("noterrace_cut"))
        #expect(hall.root.findEntity(named: "terrace") == nil)
    }

    @Test func switchingAnItemOffTakesItsModelAway() async {
        let hall = Hall(Self.full, await Shared.pieces())
        #expect(hall.pieces.missing.isEmpty, "\(hall.pieces.missing)")
        func holds(_ name: String) -> Bool { hall.root.findEntity(named: name) != nil }
        #expect(holds("led") && !holds("boards") && holds("vr") && !holds("noslide") && hall.frost != nil)
        #expect(hall.desks.values.allSatisfy { $0.screens.count == 1 })
        hall.rebuild(Self.bare)
        #expect(!holds("led") && holds("boards") && !holds("vr") && holds("noslide") && holds("noaquarium"))
        #expect(hall.frost == nil && !holds("motor") && holds("plain"))
        #expect(hall.pieces.missing.isEmpty, "\(hall.pieces.missing)")
    }

    @Test func anItemSwitchedOnAgainComesInAndEndsOnItsPlace() async throws {
        let stage = await Stage(Self.bare, await Shared.pieces())
        func show(_ building: Building, still: Bool) {
            _ = stage.show(
                OfficeScene(), building: building, settings: .init(reducesMotion: still), now: FreeRoamTests.noon,
                calendar: StageTests.calendar)
        }
        show(Self.bare, still: false)
        let table = try #require(Wing.things.first { $0.perk == .pool })
        let place = Vec(table.spot.point, FloorPlan.flat)
        for still in [false, true] {
            show(Self.bare, still: still)
            var building = Self.bare
            building.setPerks([.pool, .pantry])
            show(building, still: still)
            let entity = try #require(stage.hall.brought[.pool]?.first)
            #expect((simd_distance(entity.position, place) < 0.001) == still)
            #expect(stage.step(1.0 / 30) == .full)
            for _ in 0..<150 { stage.step(1.0 / 30) }
            #expect(simd_distance(entity.position, place) < 0.001)
            // Then it is solid where it stands, and nothing is left where it hung.
            for _ in 0..<200 where stage.airs == nil { try await Task.sleep(for: .milliseconds(50)) }
            let air = try #require(stage.airs?.at(place + Vec(0, 0.6, 0)))
            #expect((4...10).contains { air.isSolid(place + Vec(0, Float($0) * 0.1, 0)) }, "still: \(still)")
            #expect(!air.isSolid(place + Vec(0, 3, 0)))
        }
    }

    /// The film of the frosting glass isn't in the way: the owner walks and flies into the meeting room.
    @Test(arguments: [Camera.View.walk, .fly]) func theMeetingRoomIsOpenWithFrostingGlass(view: Camera.View)
        async throws
    {
        let stage = await stage(), door = try #require(stage.crowd.building.doors.first)
        #expect(stage.hall.frost != nil)
        stage.show(view)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        stage.go(to: door.spot.offset(0, -0.8))
        await arrive(stage, "to the door")
        stage.camera.drive = .init(forward: 1)
        for _ in 0..<30 { stage.step(1.0 / 30) }
        stage.camera.drive = .init()
        #expect(stage.whereabouts == "Meeting room, mezzanine")
    }

    @Test func theCarsStandWhereTheyStood() async {
        let hall = Hall(Self.bare, await Shared.pieces())
        func places() -> [Vec] {
            hall.fixedRoot.children.map(\.position).filter { place in
                Wing.cars.contains { simd_distance(Vec($0.spot.point, 0.004), place) < 0.001 }
            }
        }
        let before = places()
        #expect(before.count == 4)
        hall.rebuild(Self.full)
        #expect(places() == before)
    }

    @Test func theGlassIsMilkyOnlyDuringAMeetingAndTheDroneWaitsByWhoeverWorks() async throws {
        let stage = await stage(still: true)
        #expect(stage.hall.frost?.isEnabled == false)
        var scene = OfficeScene()
        scene.meetings = [.init(id: "m", workers: ["ceo"])]
        scene.jobs = [
            .init(goal: "g", task: "t", title: "", worker: "tech_lead", state: .working, since: FreeRoamTests.noon)
        ]
        scene.runs = [
            .init(
                id: "r", goal: "g", task: "t", worker: "tech_lead", activity: .typing, heard: FreeRoamTests.noon,
                toolRunning: true)
        ]
        _ = stage.show(
            scene, building: Self.full, settings: .init(reducesMotion: true), now: FreeRoamTests.noon,
            calendar: StageTests.calendar)
        for _ in 0..<60 { stage.step(1.0 / 20) }
        #expect(stage.hall.frost?.isEnabled == true)
        let desk = try #require(Self.full.desk(of: "tech_lead")).spot
        let far = Vec(desk.point, 0) - stage.drone.root.position
        #expect(simd_length(Vec(far.x, 0, far.z)) < 1.3 && simd_length(Vec(far.x, 0, far.z)) > 0.8)
        #expect(stage.drone.root.isEnabled)
    }
}
