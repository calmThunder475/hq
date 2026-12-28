import CoreGraphics
import Foundation
import HQBuilding
import RealityKit
import Testing

@testable import HQScene

/// The real models, read once for all tests.
@MainActor enum Shared {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../App/HQ/Hall")
        .standardizedFileURL
    private static var loading: Task<Pieces, Never>?
    static func pieces() async -> Pieces {
        if let loading { return await loading.value }
        let task = Task { await Pieces(folder: folder) }
        loading = task
        return await task.value
    }
}

@MainActor @Suite(.serialized) struct StageTests {
    static let noon = Date(timeIntervalSince1970: 1_766_577_600)  // 12:00 UTC
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    func stage(_ building: Building = .opening()) async -> Stage {
        await Stage(building, await Shared.pieces())
    }

    @discardableResult private func show(
        _ stage: Stage, _ scene: OfficeScene, _ building: Building = .opening(), still: Bool = false
    ) -> [Moment] {
        stage.show(
            scene, building: building, settings: .init(reducesMotion: still), now: Self.noon, calendar: Self.calendar)
    }

    private func pass(_ stage: Stage, _ seconds: Double) {
        for _ in 0..<Int(seconds * 20) { stage.step(1.0 / 20) }
    }

    private func working(_ worker: String, _ task: String = "t1") -> OfficeScene {
        var scene = OfficeScene()
        scene.jobs = [.init(goal: "g", task: task, title: task, worker: worker, state: .working, since: Self.noon)]
        scene.runs = [
            .init(
                id: "r-\(task)", goal: "g", task: task, worker: worker, activity: .typing, heard: Self.noon,
                toolRunning: true, status: .running)
        ]
        return scene
    }

    @Test func everyRoleHasBothLooksAndEveryPieceIsThere() async {
        let pieces = await Shared.pieces()
        for look in [Look.human, .toolbot] {
            var building = Building()
            for role in Roster.all { building.hire(Worker(role: role.role, look: look)) }
            let stage = await stage(building)
            show(stage, OfficeScene(), building)
            stage.step(0.1)
            #expect(stage.crowd.figures.count == Roster.all.count)
        }
        #expect(pieces.missing.isEmpty)
        #expect(Roster.all.count == 32)
    }

    @Test func aQuietOfficeComesToRestAndWorkIsCalm() async {
        let stage = await stage()
        show(stage, OfficeScene())
        pass(stage, 6)
        #expect(stage.step(0.05) == .rest)
        show(stage, working("tech_lead"))
        #expect(stage.step(0.05) == .full)
        pass(stage, 90)
        #expect(stage.step(0.05) == .calm)
    }

    @Test func withReduceMotionNobodyIsDrawnBetweenTwoPlaces() async throws {
        let stage = await stage()
        show(stage, OfficeScene(), still: true)
        pass(stage, 2)
        let start = try #require(stage.crowd.figures["tech_lead"]).spot.point
        let desk = try #require(stage.crowd.building.desk(of: "tech_lead")).spot.point
        show(stage, working("tech_lead"), still: true)
        for _ in 0..<60 {
            stage.step(1.0 / 20)
            let now = try #require(stage.crowd.figures["tech_lead"]).spot.point
            #expect(now.distance(to: start) < 0.01 || now.distance(to: desk) < 1)
        }
        #expect(try #require(stage.crowd.figures["tech_lead"]).spot.point.distance(to: desk) < 1)
    }

    @Test(arguments: 0..<12) func whoeverWaitsHasATagWithTheSignAndNobodyElseIsNamed(seed: Int) async {
        var numbers = Numbers(seed: UInt64(seed) + 7), scene = OfficeScene()
        let states: [OfficeScene.Job.State] = [.working, .waiting, .stuck, .asleep, .paused, .planned]
        let building = Building.opening()
        for (index, id) in building.workers.keys.sorted().enumerated() where Bool.random(using: &numbers) {
            let state = states[Int.random(in: 0..<states.count, using: &numbers)]
            scene.jobs.append(
                .init(goal: "g", task: "t\(index)", title: "t", worker: id, state: state, since: Self.noon))
        }
        let stage = await stage()
        show(stage, scene, still: true)
        pass(stage, 2)
        let size = CGSize(width: 1400, height: 900)
        let waiting = stage.doing.filter { $0.value.mark == .waiting }
        for shows in [true, false] {
            let tags = stage.overlay(size, .init(showsBadges: shows)).tags
            // With a long row at the outbox, one tag speaks for all of them.
            let asking = tags.filter(\.needsYou)
            #expect(asking.map { $0.more + 1 }.reduce(0, +) == waiting.count)
            #expect(asking.allSatisfy { waiting[$0.id] != nil && $0.name != nil && $0.strength == 1 })
            #expect(
                tags.filter { !$0.needsYou }.allSatisfy { $0.name == nil && building.workers[$0.id]?.look == .human })
        }
        // One badge for each department, with everyone busy there in it.
        let badges = stage.badges()
        #expect(Set(badges.map(\.id)).count == badges.count)
        #expect(badges.map(\.waiting).reduce(0, +) == waiting.count)
    }

    @Test func parcelsLightsAndCardsAreExactlyWhatIsThere() async {
        let stage = await stage()
        var scene = OfficeScene()
        for count in [0, 1, 7, 12, 13, 30, 3] {
            scene.parcels = (0..<count).map {
                .init(id: "p\($0)", kind: .heldCall, goal: "g", worker: "ceo", title: "npm install")
            }
            scene.shipped = (0..<count).map {
                .init(id: "s\($0)", title: "Goal", date: Self.noon + Double($0), workers: ["ceo"])
            }
            scene.runs = (0..<min(count, 3)).map {
                .init(
                    id: "r\($0)", goal: "g", task: "t", worker: "ceo", activity: .reading, heard: Self.noon,
                    toolRunning: true, status: .running, recorded: $0 == 2)
            }
            show(stage, scene)
            #expect(stage.wall.parcels.count == (count <= 12 ? count : 11))
            #expect(stage.wall.cards.count == min(count, 24))
            #expect(stage.wall.lights.count == min(count, 2))
        }
    }

    /// Owner change 12: in the overview, at night and from the door, whoever is where they belong is never covered.
    @Test(arguments: [0, 1, 2, 3], [CGSize(width: 1400, height: 900), CGSize(width: 2200, height: 1300)])
    func noBadgeOrMarkCoversAnyoneOrAnother(kind: Int, size: CGSize) async {
        var building = Building.opening()
        if kind == 3 {
            for index in 0..<30 {
                building.hire(Worker(role: Roster.all[index].role, id: "t\(index)", temporary: true))
            }
        }
        let stage = await stage(building)
        var scene = OfficeScene()
        for (index, worker) in building.workers.keys.sorted().enumerated() where kind != 1 {
            let one = working(worker, "t\(index)")
            let isWaiting = kind == 2 && index % 3 == 0
            scene.jobs += one.jobs.map { job in
                var job = job
                if isWaiting { job.state = .waiting }
                return job
            }
            if !isWaiting { scene.runs += one.runs }
        }
        for view in [Camera.View.overview, .walk] {
            for (hour, badges) in [(0.0, true), (10, true), (0, false)] {
                _ = stage.show(
                    scene, building: building, settings: .init(reducesMotion: true),
                    now: Self.noon.addingTimeInterval(hour * 3600), calendar: Self.calendar)
                stage.show(view)
                pass(stage, 1)
                let overlay = stage.overlay(size, .init(showsBadges: badges))
                #expect(badges || overlay.badges.allSatisfy { $0.badge == nil }, "B hides every department")
                let picture = CGRect(origin: .zero, size: size), people = stage.silhouettes(size)
                let signs = overlay.badges.map { ($0.id, $0.frame) } + overlay.tags.map { ("!" + $0.id, $0.frame) }
                for (index, sign) in signs.enumerated() where picture.intersects(sign.1) {
                    let covered = people.filter { $0.frame.intersects(sign.1) }.map(\.id)
                    #expect(covered.isEmpty, "\(sign.0) covers \(covered), \(view), \(hour), \(size)")
                    let others = signs.dropFirst(index + 1).filter { $0.1.intersects(sign.1) }.map(\.0)
                    #expect(others.isEmpty, "\(sign.0) and \(others), \(view), \(hour), \(size)")
                }
            }
        }
    }

    /// One name for each department, on its badge: none painted on the floor, and no signs standing there. However many
    /// floors a department has, its name is there once.
    @Test(arguments: [0, 40]) func eachDepartmentIsNamedOnce(hires: Int) async {
        var building = Building.opening()
        for index in 0..<hires {
            building.hire(Worker(role: Roster.all[index % 28].role, id: "t\(index)", temporary: true))
        }
        let stage = await stage(building)
        _ = stage.show(OfficeScene(), building: building, settings: .init(), now: Self.noon, calendar: Self.calendar)
        stage.goHome()
        let names = stage.overlay(CGSize(width: 1400, height: 900)).badges.map(\.name)
        #expect(names.count == 9 && Set(names).count == 9, "\(names)")
        for team in ["build and DevOps", "quality and security"] { #expect(names.contains("Engineering: \(team)")) }
        for department in Department.allCases where department != .engineering {
            #expect(names.filter { $0 == department.title }.count == 1)
        }
        var painted: [String] = []
        func look(_ entity: Entity) {
            if entity.name.hasPrefix("name") || entity.name == "sign" { painted.append(entity.name) }
            entity.children.forEach(look)
        }
        look(stage.hall.root)
        #expect(painted.isEmpty, "\(painted)")
    }

    /// Without the celebration the card still goes up and the moment that rings the chime still comes; only the high-five
    /// is gone.
    @Test(arguments: [true, false]) func theCelebrationSwitchesOffAlone(isOn: Bool) async {
        let stage = await stage()
        let show = { (scene: OfficeScene) in
            stage.show(
                scene, building: .opening(), settings: .init(celebrates: isOn), now: Self.noon, calendar: Self.calendar)
        }
        _ = show(OfficeScene())
        var scene = OfficeScene()
        scene.shipped = [.init(id: "s", title: "Done", date: Self.noon, workers: ["tech_lead", "backend_developer"])]
        #expect(show(scene) == [.shipped(goal: "s", celebrating: ["tech_lead", "backend_developer"])])
        let party = stage.crowd.figures.values.filter { $0.errands.contains { $0.gesture == .celebrate } }.map(\.id)
        #expect(party.sorted() == (isOn ? ["backend_developer", "tech_lead"] : []))
        #expect(stage.wall.cards.keys.sorted() == ["s"])
    }

    @Test func aClickFindsWhoeverIsThere() async throws {
        let stage = await stage(), size = CGSize(width: 1280, height: 800)
        var scene = working("tech_lead")
        scene.parcels = [.init(id: "p1", kind: .plan, goal: "g", worker: "ceo", title: "Plan")]
        scene.shipped = [.init(id: "s1", title: "Done", date: Self.noon, workers: ["ceo"])]
        show(stage, scene, still: true)
        pass(stage, 2)
        let person = try #require(stage.place(of: "tech_lead"))
        #expect(stage.hit(try #require(stage.camera.lens.project(person, size)).point, size) == .worker("tech_lead"))
        let card = Wall.place(card: 0) + Vec(0, 0.2, 0)
        #expect(stage.hit(try #require(stage.camera.lens.project(card, size)).point, size) == .card("s1"))
        let shelf = Wall.place(parcel: 0)
        let parcel = Vec(shelf.point, shelf.height + 0.1)
        #expect(stage.hit(try #require(stage.camera.lens.project(parcel, size)).point, size) == .parcel("p1"))
        #expect(stage.hit(CGPoint(x: 5, y: 5), size) == nil)
    }

    @Test func followGoesOnWithTheTaskThatBuildsOnThisOne() async throws {
        let stage = await stage()
        let first = working("tech_lead", "a")
        show(stage, first)
        stage.follow(first.jobs[0])
        #expect(stage.camera.watching == "tech_lead")
        var second = working("backend_developer", "b")
        second.handovers = [.init(id: "g/a>b", from: "tech_lead", next: "backend_developer")]
        show(stage, second)
        #expect(stage.camera.watching == "backend_developer" && stage.following?.task == "b")
        stage.goHome()
        #expect(stage.camera.watching == nil && stage.following == nil)
    }

    @Test func aLookSwapsTheBodyAndTheDeskAndNothingElse() async throws {
        let stage = await stage(), scene = working("tech_lead")
        show(stage, scene)
        #expect(stage.hall.desks["tech_lead"]?.chair != nil)
        var building = Building.opening()
        building.setLook(.toolbot, for: "tech_lead")
        let before = stage.doing
        show(stage, scene, building)
        stage.step(0.05)
        #expect(stage.hall.desks["tech_lead"]?.chair == nil)
        #expect(stage.crowd.figures["tech_lead"]?.look == .toolbot)
        #expect(stage.doing == before)
    }

    @Test func thePictureShowsTheTimeOfDay() async throws {
        func brightness(_ hour: Double) async throws -> (light: Double, warmth: Double) {
            let stage = await stage()
            let now = Self.noon + (hour - 12) * 3600
            _ = stage.show(
                OfficeScene(), building: .opening(), settings: .init(reducesMotion: true), now: now,
                calendar: Self.calendar)
            stage.step(0.1)
            let image = try #require(try await Painter(stage).picture(200, 144))
            let bytes = try #require(image.dataProvider?.data as Data?)
            var sums = [0.0, 0, 0]
            for pixel in stride(from: 0, to: bytes.count, by: 4) {
                for part in 0..<3 { sums[part] += Double(bytes[pixel + part]) }
            }
            return (sums.reduce(0, +), sums[2] / sums[0])
        }
        // At night every area is readable, and it still doesn't look like day (owner change 22).
        let noon = try await brightness(12), golden = try await brightness(17.6), night = try await brightness(22)
        #expect(noon.light > golden.light && golden.light > night.light * 1.2, "\(noon) \(golden) \(night)")
        #expect(golden.warmth > noon.warmth)
    }
}
