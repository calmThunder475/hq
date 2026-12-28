import AppKit
import Foundation
import HQBuilding
import HQScene

// office-shot <models folder> <overview|walk[:place]|fly[:place]|from:x,y,height,heading,nod|balcony|worker id> <hour> <out.jpg> [wide] [frames to time, -1 to time Go to] [staff copies]
// A made-up busy office, for looking at pictures and for timing. The app never uses this.
let arguments = CommandLine.arguments
guard arguments.count > 4, let hour = Double(arguments[3]) else {
    print("office-shot <models> <overview|walk|balcony|worker> <hour> <out.jpg> [wide] [frames] [extra staff]")
    exit(2)
}
let wide = arguments.count > 5 ? Int(arguments[5]) ?? 1600 : 1600
let frames = arguments.count > 6 ? Int(arguments[6]) ?? 0 : 0
let extra = arguments.count > 7 ? Int(arguments[7]) ?? 0 : 0

func sample(_ now: Date) -> OfficeScene {
    var scene = OfficeScene()
    func job(_ task: String, _ worker: String, _ state: OfficeScene.Job.State) {
        scene.jobs.append(.init(goal: "goal", task: task, title: task, worker: worker, state: state, since: now))
    }
    func run(_ worker: String, _ activity: OfficeScene.Activity, _ status: OfficeScene.Run.Status = .running) {
        job("t\(scene.jobs.count)", worker, .working)
        scene.runs.append(
            .init(
                id: "run\(scene.runs.count)", goal: "goal", task: "t\(scene.jobs.count - 1)", worker: worker,
                activity: activity, heard: now, toolRunning: true, status: status))
    }
    run("tech_lead", .typing)
    run("frontend_developer", .typing)
    run("backend_developer", .thinking)
    run("ui_ux_designer", .reading)
    run("ceo", .thinking)
    run("data_engineer", .typing, .failed)
    job("t20", "security_engineer", .stuck)
    job("t21", "marketing_manager", .stuck)
    job("t22", "ml_engineer", .asleep)
    job("t23", "strategy", .asleep)
    for (index, worker) in ["devops_engineer", "product_manager"].enumerated() {
        job("t3\(index)", worker, .waiting)
        scene.parcels.append(
            .init(id: "a\(index)", kind: .heldCall, goal: "goal", worker: worker, title: "npm install"))
    }
    scene.parcels.append(.init(id: "r1", kind: .report, goal: "done", worker: "ceo", title: "Coffee shop website"))
    scene.meetings = [.init(id: "m1", workers: ["legal_assistant", "financial_analyst", "seo_specialist"])]
    scene.decision = "Should the new site use one page for the menu, or one page for each drink?"
    scene.shipped = (0..<5).map {
        .init(id: "s\($0)", title: "Goal number \($0 + 1)", date: now - Double($0) * 86_400, workers: ["ceo"])
    }
    return scene
}

/// With PEAK in the environment: a grown building most of whose people have left again. Its levels stay for a week.
func growAndShrink(_ building: inout Building) {
    guard let peak = Int(ProcessInfo.processInfo.environment["PEAK"] ?? ""), peak > 0 else { return }
    building.rules = GrowthRules(first: .levels)
    for number in 0..<peak {
        let role = Roster.all[number % Roster.all.count]
        building.hire(Worker(role: role.role, id: "peak-\(number)", temporary: true))
    }
    let now = Date(timeIntervalSince1970: 1_766_534_400 + hour * 3600)
    for number in 0..<peak { building.release("peak-\(number)", now: now) }
}

/// A point of the plan: walk:x,y,facing,floor.
func point(_ text: String) -> Spot? {
    let numbers = text.split(separator: ",").compactMap { Double($0) }
    guard numbers.count == 4 else { return nil }
    let deck = numbers[3] == 100 ? Deck.roof : Deck.level(Int(numbers[3]))
    return Spot(Point(numbers[0], numbers[1]), facing: numbers[2], deck: deck)
}

/// A look at the building from anywhere, outside too: from:x,y,height,heading,nod in the plan's metres and degrees.
func pose(_ text: String) throws -> Camera.Pose {
    let numbers = text.split(separator: ",").compactMap { Double($0) }
    guard numbers.count == 5 else { throw CocoaError(.formatting) }
    let place = [numbers[0], numbers[2], -numbers[1]]
    let fields: [String: Any] = [
        "view": "fly", "eye": place, "target": place, "heading": numbers[3] * .pi / 180, "nod": numbers[4] * .pi / 180,
        "turn": 0, "tilt": 1, "distance": 50, "level": 0, "deck": 0,
    ]
    return try JSONDecoder().decode(Camera.Pose.self, from: JSONSerialization.data(withJSONObject: fields))
}

/// To the place or the one that was asked for.
@MainActor func look(_ stage: Stage, _ building: Building) async throws {
    guard arguments[2] != "balcony" else {
        _ = stage.step(0.01)
        return
    }
    let parts = arguments[2].split(separator: ":").map(String.init)
    if parts[0] == "from" {
        try stage.show(pose(parts.last ?? ""))
    } else if let view = Camera.View(rawValue: parts[0]), view != .overview {
        await stage.readAir()
        stage.show(view)
        for _ in 0..<70 { stage.step(1.0 / 30) }
        if let place = building.destinations().first(where: { $0.id == parts.last }) { stage.go(to: place) }
        if let spot = point(parts.last ?? "") { stage.go(to: spot) }
    } else if arguments[2] != "overview" {
        stage.watch(arguments[2])
    }
    for _ in 0..<70 { stage.step(1.0 / 30) }
}

@MainActor func shoot() async throws {
    let start = Date()
    let pieces = await Pieces(folder: URL(filePath: arguments[1]))
    var building = Building.opening()
    // With OFF in the environment: without these items ("pool,slide"), or without any ("all").
    let off = ProcessInfo.processInfo.environment["OFF"] ?? ""
    building.setPerks(
        off == "all"
            ? [] : building.perks.subtracting(off.split(separator: ",").compactMap { Perk(rawValue: String($0)) }))
    growAndShrink(&building)
    for number in 0..<extra {
        let role = Roster.all[number % Roster.all.count]
        building.hire(Worker(role: role.role, id: "\(role.role)-\(number)", temporary: true))
    }
    let stage = await Stage(building, pieces, opensOnBalcony: arguments[2] == "balcony")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = Date(timeIntervalSince1970: 1_766_534_400 + hour * 3600)
    var settings = Stage.Settings()
    settings.reducesMotion = frames == 0
    _ = stage.show(sample(now), building: building, settings: settings, now: now, calendar: calendar)
    stage.showBoards([
        Board(number: "9", caption: "open tasks", rows: ["Working  Build the menu page", "Waiting  Install packages"]),
        Board(number: "6", caption: "people working", rows: ["Tech lead  editing", "Designer  reading"]),
        Board(number: "38%", caption: "of the 5-hour limit", rows: ["Coffee shop website  412 calls"]),
    ])
    try await look(stage, building)
    let painter = try Painter(stage)
    print("loaded in", Date().timeIntervalSince(start), "missing:", pieces.missing)
    if frames != 0 { try await measure(painter, now, building, settings, calendar) }
    guard let image = try await painter.picture(wide, wide * 72 / 100) else { return }
    try NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])?
        .write(to: URL(filePath: arguments[4]))
    print("saved", arguments[4])
}

/// Which pictures are under way, and how far apart they came.
@MainActor final class Shown {
    var underWay = 0
    var apart: [Double] = []
    private var last: Double?
    func finished(_ now: Double) {
        underWay -= 1
        if let last { apart.append((now - last) * 1000) }
        last = now
    }
}

/// Two pictures under way at a time, sixty times a second, like the app's own window. Goes to every place by name, then
/// does the same without going anywhere, and says how long the main thread was busy and how far apart the pictures came.
@MainActor func measureGoTo(_ painter: Painter, _ building: Building) async throws {
    let targets = (0..<3).compactMap { _ in painter.texture(wide, wide * 72 / 100) }
    for goes in [true, false] {
        var busy: [Double] = [], waited = 0
        let pictures = Shown()
        for place in building.destinations() where place.worker == nil {
            for number in 0..<70 {
                let begin = CACurrentMediaTime()
                if number == 0, goes { painter.stage.go(to: place) }
                let went = CACurrentMediaTime()
                painter.stage.step(1.0 / 60)
                let stepped = CACurrentMediaTime()
                if pictures.underWay < 2 {
                    pictures.underWay += 1
                    try painter.draw(targets[busy.count % 3], 1.0 / 60) {
                        let now = CACurrentMediaTime()
                        Task { @MainActor in pictures.finished(now) }
                    }
                } else {
                    waited += 1
                }
                let gone = CACurrentMediaTime() - begin
                if gone > 0.016 {
                    let parts = [went - begin, stepped - went, begin + gone - stepped].map { Int($0 * 1000) }
                    print("slow:", place.name, number, "go, step, draw ms", parts)
                }
                busy.append(gone * 1000)
                try await Task.sleep(for: .seconds(max(0, 1.0 / 60 - gone)))
            }
        }
        busy.sort()
        let apart = pictures.apart.sorted()
        let part = { (list: [Double], share: Double) in list[Int(Double(list.count - 1) * share)] }
        print(
            goes ? "go to:" : "staying:", busy.count, "| main thread ms: median", part(busy, 0.5), "99%",
            part(busy, 0.99), "max", part(busy, 1), "| over 16:", busy.filter { $0 > 16 }.count,
            "| pictures apart: median", part(apart, 0.5), "99%", part(apart, 0.99), "| left out", waited)
    }
}

/// Everyone goes home and comes back while the pictures are timed.
@MainActor func measure(
    _ painter: Painter, _ now: Date, _ building: Building, _ settings: Stage.Settings, _ calendar: Calendar
) async throws {
    guard frames > 0 else { return try await measureGoTo(painter, building) }
    guard let texture = painter.texture(wide, wide * 72 / 100) else { return }
    let stage = painter.stage
    var times: [Double] = [], steps: [Double] = [], moving = 0
    _ = stage.show(
        OfficeScene(), building: building, settings: settings, now: now + (hour < 12 ? 12 : -10) * 3600,
        calendar: calendar)
    for number in 0..<frames {
        // Inside, the owner goes round with everyone else.
        stage.drive(.init(forward: 1, side: 0.3), turning: number % 240 < 120 ? 6 : -5)
        let begin = CACurrentMediaTime()
        stage.step(1.0 / 60)
        let half = CACurrentMediaTime()
        try await painter.frame(texture)
        steps.append((half - begin) * 1000)
        times.append((CACurrentMediaTime() - begin) * 1000)
        moving = max(moving, stage.crowd.figures.values.filter(\.isMoving).count)
    }
    times.sort()
    steps.sort()
    let part = { (list: [Double], share: Double) in list[Int(Double(list.count - 1) * share)] }
    print(
        "ms a picture: median", part(times, 0.5), "95%", part(times, 0.95), "max", part(times, 1), "| step: median",
        part(steps, 0.5), "max", part(steps, 1), "| staff", building.workers.count, "levels",
        building.levels.count, "moving at once", moving)
}

Task { @MainActor in
    do { try await shoot() } catch { print("failed:", error) }
    exit(0)
}
RunLoop.main.run()
