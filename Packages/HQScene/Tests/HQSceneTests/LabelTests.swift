import CoreGraphics
import Foundation
import HQBuilding
import Testing

@testable import HQScene

/// Owner change 22: names only where the owner wants them, lanes as thin paint, and a picture that is never stale.
@Suite(.serialized) @MainActor struct LabelTests {
    static let size = CGSize(width: 1400, height: 900)

    private func stage(_ scene: OfficeScene = OfficeScene(), _ settings: Stage.Settings = .init(reducesMotion: true))
        async
        -> Stage
    {
        let stage = await StageTests().stage()
        _ = stage.show(
            scene, building: .opening(), settings: settings, now: StageTests.noon, calendar: StageTests.calendar)
        for _ in 0..<40 { stage.step(0.05) }
        return stage
    }

    @Test func zeroIsNeverSaid() {
        #expect(Stage.counts(ZoneBadge(id: "data", busy: 0, waiting: 0)).isEmpty)
        #expect(Stage.counts(ZoneBadge(id: "data", busy: 3, waiting: 0)) == ["3 working"])
        #expect(Stage.counts(ZoneBadge(id: "data", busy: 1, waiting: 1)) == ["1 waiting"])
        #expect(Stage.counts(ZoneBadge(id: "data", busy: 4, waiting: 1)) == ["3 working", "1 waiting"])
    }

    /// Hidden, unless the pointer is there, the owner walks within five metres, or they asked for all of them.
    @Test func placeNamesOnlyWhenAsked() async throws {
        let stage = await stage()
        func places(_ labels: Stage.Labels = .init()) -> Set<String> {
            Set(stage.overlay(Self.size, labels).badges.filter { $0.badge == nil }.map(\.zone))
        }
        #expect(places().isEmpty)
        #expect(places(.init(showsPlaces: true)) == Set(ZoneBadge.names(.opening())))
        #expect(places(.init(showsBadges: false, showsPlaces: true)).count == ZoneBadge.names(.opening()).count)
        let dock = FloorPlan.Place.charging.center
        let point = try #require(stage.camera.lens.project(Vec(dock, 0), Self.size)).point
        let hovered = stage.hover(point, Self.size)
        if case .worker = hovered {} else { #expect(hovered == .place("charging")) }
        #expect(places(.init(hovered: .place("charging"))) == ["charging"])
        stage.show(.walk)
        for _ in 0..<60 { stage.step(0.05) }
        await stage.readAir()
        // In the play zone, looking at where its name stands.
        let sign = FloorPlan.nameplate("play"), start = Point(35, 20), way = sign - start
        stage.go(to: Spot(start, facing: atan2(-way.x, way.y) * 180 / .pi))
        stage.step(0.05)
        await stage.search?.value
        for _ in 0..<600 where stage.camera.journey != nil { stage.step(0.05) }
        let eye = stage.camera.lens.eye.ground
        #expect(eye.distance(to: start) < 1)
        #expect(places().contains("play"))
        #expect(places().allSatisfy { FloorPlan.reach(of: $0, from: eye) <= Stage.nearby })
    }

    /// Nobody carries a name but who is pointed at, needs the owner, speaks in a meeting, or just came.
    @Test func peopleAreNamedOnlyWhenItMatters() async throws {
        let quiet = await stage()
        #expect(quiet.overlay(Self.size).tags.allSatisfy { $0.name == nil })
        let named = quiet.overlay(Self.size, .init(hovered: .worker("tech_lead"), names: ["tech_lead": "Ada"])).tags
        #expect(named.first { $0.id == "tech_lead" }?.name == "Ada")
        var scene = OfficeScene()
        scene.meetings = [.init(id: "m", workers: ["ceo", "tech_lead"])]
        scene.runs = [
            .init(
                id: "r", goal: "g", task: "t", worker: "tech_lead", activity: .typing, heard: StageTests.noon,
                toolRunning: false, status: .running, recorded: false)
        ]
        let talks = await stage(scene)
        #expect(talks.overlay(Self.size).tags.filter { $0.name != nil }.map(\.id) == ["tech_lead"], "only who speaks")
        // Someone new is named for a few seconds.
        var building = Building.opening()
        building.hire(Worker(role: "qa_engineer", id: "new", temporary: true))
        _ = quiet.show(
            OfficeScene(), building: building, settings: .init(), now: StageTests.noon, calendar: StageTests.calendar)
        var seen = false
        for _ in 0..<20 {
            quiet.step(0.05)
            seen = seen || quiet.passing["new"] != nil
        }
        for _ in 0..<400 { quiet.step(0.05) }
        #expect(seen && quiet.passing["new"] == nil)
    }

    /// Two thin lines, dashed at crossings; faint at rest, lit only beside a robot that drives, gone when switched off.
    @Test func lanesAreThinPaint() async throws {
        let marks = FloorPlan.laneMarks()
        #expect(FloorPlan.paint == 0.08 && FloorPlan.track == 1)
        #expect(marks.count > 200 && marks.allSatisfy { $0.line.count >= 2 })
        for mark in marks {
            let near = FloorPlan.lanes.map { FloorPlan.distance(mark.middle, $0) }.min() ?? 9
            #expect(abs(near - 0.5) < 0.12, "a line lies half a metre beside the middle, never in it")
        }
        let stage = await stage()
        #expect(stage.hall.lanes.root.isEnabled && stage.hall.lanes.glowing.isEmpty)
        let lane = try #require(FloorPlan.lanes.first?.first)
        stage.hall.lanes.light([lane])
        #expect(!stage.hall.lanes.glowing.isEmpty)
        #expect(stage.hall.lanes.glowing.allSatisfy { $0.middle.distance(to: lane) < 1.2 })
        stage.hall.lanes.light([Point(FloorPlan.columns[0], FloorPlan.first)])
        #expect(stage.hall.lanes.glowing.isEmpty, "a robot beside the lane lights nothing")
        _ = stage.show(
            OfficeScene(), building: .opening(), settings: .init(showsLanes: false), now: StageTests.noon,
            calendar: StageTests.calendar)
        for view in Camera.View.allCases {
            stage.show(view)
            stage.step(0.1)
            #expect(!stage.hall.lanes.root.isEnabled)
        }
        stage.hall.lanes.light([lane])
        #expect(stage.hall.lanes.glowing.isEmpty)
    }

    /// The first step into the hall looks at the office, and the sky follows the clock.
    @Test func walkingInShowsTheOffice() async {
        let stage = await stage()
        stage.show(.walk)
        for _ in 0..<60 { stage.step(0.05) }
        let here = stage.camera.position
        #expect(here.point.distance(to: FloorPlan.welcome.point) < 1)
        let lens = stage.camera.lens
        let rug = lens.project(Vec(FloorPlan.Place.reception.center + Point(-7, 0.1), 0), Self.size)?.point
        #expect(rug.map { CGRect(origin: .zero, size: Self.size).contains($0) } != true, "past the welcome rug")
        for place in ["people", "product", "hub"].map({ FloorPlan.zone($0).cell.center }) {
            let seen = lens.project(Vec(place, 1), Self.size)?.point
            #expect(seen.map { CGRect(origin: .zero, size: Self.size).contains($0) } == true)
        }
        #expect(Outside.dimmed("808080", 1) == "808080" && Outside.dimmed("808080", 0) == "313646")
        #expect(Outside.colours(0).above.x < 0.1 && Outside.colours(8).above.z > 0.8)
    }
}
