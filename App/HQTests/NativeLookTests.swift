import AppKit
import HQBuilding
import HQModel
import HQOrchestrator
import HQScene
import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

/// Windows and sheets look active without taking the keyboard from whoever is using the Mac: in this process only, AppKit
/// is told so whenever it asks before drawing controls in colour.
@MainActor private let looksActive: Void = {
    let yes = imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool)
    for name in ["isKeyWindow", "isMainWindow", "_hasActiveAppearance", "_hasKeyAppearance", "_hasMainAppearance"] {
        class_getInstanceMethod(NSWindow.self, Selector((name))).map { _ = method_setImplementation($0, yes) }
    }
    class_getInstanceMethod(NSApplication.self, Selector(("isActive"))).map { _ = method_setImplementation($0, yes) }
}()

private let photoFolder = ProcessInfo.processInfo.environment["HQ_PHOTOS"]

/// Glass and sheets are drawn by the window server, so a drawing made in memory leaves them out: these are photographs of
/// HQ's own windows. They open for a moment, so they are taken only when asked for:
/// `TEST_RUNNER_HQ_PHOTOS=<folder> xcodebuild … -only-testing:HQTests/NativeLookTests`
@Suite("Native look, photographed", .serialized, .enabled(if: photoFolder != nil && !screenIsLocked()))
@MainActor
struct NativeLookTests {
    private typealias Photographer = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?

    /// The windows as they are on screen, together. A program may always photograph its own.
    static func photograph(_ windows: [NSWindow]) throws -> CGImage {
        let symbol = try #require(
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"))
        let take = unsafeBitCast(symbol, to: Photographer.self)
        var ids = windows.map { UnsafeRawPointer(bitPattern: $0.windowNumber) }
        let list = try #require(CFArrayCreate(nil, &ids, ids.count, nil))
        return try #require(take(.null, list, 0)?.takeRetainedValue())
    }

    func take(_ name: String, _ size: CGSize, dark: Bool, _ view: some View) async throws {
        _ = looksActive
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: 120, y: 120), size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "HQ"
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.ignoresMouseEvents = true
        window.contentView = NSHostingView(rootView: view.environment(\.appearsActive, true))
        window.setContentSize(size)
        window.orderFrontRegardless()
        defer {
            window.sheets.forEach { window.endSheet($0) }
            window.close()
        }
        try await Task.sleep(for: .milliseconds(1500))
        let image = try Self.photograph(window.sheets + [window])
        let folder = URL(filePath: try #require(photoFolder))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            .write(to: folder.appending(path: "\(name)-\(dark ? "dark" : "light").png"))
    }

    static let question: PendingQuestion = {
        var question = plain
        question.goalTitle = "Coffee shop website"
        return question
    }()
    private static let plain = PendingQuestion(
        id: "q1", goal: "g1", task: "t5", text: "Where should the shop keep its orders?",
        options: [
            "SQLite: One file on this Mac. Nothing to install, and enough for one shop.",
            "Postgres: Better when many people order at once, but you run a server for it.",
            "Plain files: Easiest to read, slowest to search.",
        ], recommended: "SQLite", kind: "technical")

    /// Every sheet as the window shows it.
    static func sheets() -> [(name: String, view: AnyView)] {
        let model = AppModel()
        model.brains = [
            BrainViewsTests.line(.claudeCode, .ready), BrainViewsTests.line(.codex, .notSignedIn),
            BrainLine(.gemini, .off), BrainLine(.local, .off),
        ]
        for index in 0..<2 { model.brains[index].path = "/opt/homebrew/bin/tool" }
        model.checks = [
            .init(kind: .claude, passed: true, detail: "/opt/homebrew/bin/claude"),
            .init(kind: .canary, passed: false, detail: "Not run yet", fix: "Run the self-test."),
        ]
        let work = FinishedWork(folder: URL(filePath: "/tmp/x"), files: ["index.html", "styles.css", "menu/drinks.md"])
        return [
            ("brains", AnyView(BrainsStep(model: model, step: .main))),
            ("brains-order", AnyView(BrainsStep(model: model, step: .order))),
            ("readiness", AnyView(ReadinessSheet(model: model))),
            ("turn-on", AnyView(TurnOnBrain(brain: .gemini, model: model))),
            ("install", AnyView(InstallBrain(brain: .codex, model: model))),
            ("new-goal", AnyView(NewGoalSheet(model: model))),
            ("add-project", AnyView(AddProjectSheet(offer: ProjectViewsTests.offer, model: model))),
            ("merge", AnyView(MergeSheet(goal: ProjectViewsTests.goal, model: model, look: ProjectViewsTests.look()))),
            (
                "bring",
                AnyView(
                    BringSheet(
                        goal: TaskBoardViewTests.goals[2], model: model, work: work,
                        folder: URL(filePath: "/Users/me/Projects")))
            ),
        ]
    }

    @Test("every sheet", arguments: [false, true])
    func everySheet(dark: Bool) async throws {
        for (name, view) in Self.sheets() {
            try await take(
                "sheet-\(name)", CGSize(width: 860, height: 700), dark: dark,
                Color(nsColor: .windowBackgroundColor)
                    .sheet(isPresented: .constant(true)) { view.environment(\.appearsActive, true) })
        }
    }

    private struct Page {
        let name: String, size: CGSize, view: AnyView
        init(_ name: String, _ size: CGSize, _ view: some View) {
            (self.name, self.size, self.view) = (name, size, AnyView(view))
        }
    }

    /// The other pages and settings, full or empty, for the look by hand (owner change 22).
    @Test("the pages", arguments: [false, true])
    func pages(dark: Bool) async throws {
        let empty = AppModel(), model = AppModel()
        model.goals = TaskBoardViewTests.goals
        let wide = CGSize(width: 860, height: 560), tall = CGSize(width: 560, height: 640)
        let views = [
            Page("board", wide, GoalList(model: model)), Page("board-empty", wide, GoalList(model: empty)),
            Page("reports-empty", wide, ReportsView(model: empty)),
            Page("usage", wide, UsageView(model: model)), Page("usage-empty", wide, UsageView(model: empty)),
            Page("activity-empty", wide, ActivityView(model: empty)),
            Page("meetings-empty", wide, MeetingsView(model: empty)),
            Page("decided-empty", wide, DecidedList(decisions: [])),
            Page("items", wide, OfficeItemsPage(perks: Set(Perk.allCases)) { _, _ in }),
            Page("set-general", tall, GeneralSettings(model: empty)),
            Page("set-approvals", tall, ApprovalSettings(model: empty)),
            Page("set-models", tall, ModelsSettings(model: empty)),
            Page("set-usage", tall, UsageSettings(model: empty)),
            Page("set-night", tall, TrainingSettings(model: empty)),
            Page("set-self-test", tall, SelfTestSettings(model: empty)),
        ]
        for page in views { try await take("page-\(page.name)", page.size, dark: dark, page.view) }
    }

    /// Owner change 23: the Projects page, the access picker, a brief, and the sheets around them.
    @Test("projects", arguments: [false, true])
    func projects(dark: Bool) async throws {
        let model = ProjectViewsTests.model(), size = CGSize(width: 1120, height: 820)
        func window(_ model: AppModel) -> some View {
            NavigationSplitView {
                Sidebar(model: model).navigationSplitViewColumnWidth(220)
            } detail: {
                ProjectsPage(model: model)
            }
        }
        model.section = .projects
        try await take("projects", size, dark: dark, window(model))
        let empty = AppModel()
        empty.section = .projects
        try await take("projects-empty", size, dark: dark, window(empty))
        try await take(
            "project-brief", CGSize(width: 700, height: 1320), dark: dark,
            ProjectDetail(project: ProjectViewsTests.projects[0], model: model, showsFiles: true))
        var folder = ProjectViewsTests.look { ($0.behind, $0.branch) = (2, "main") }
        folder.problems = ["You have uncommitted changes in 1 file."]
        let sheets: [(String, AnyView)] = [
            ("add", AnyView(AddProjectSheet(offer: ProjectViewsTests.offer, model: model))),
            (
                "merge",
                AnyView(MergeSheet(goal: ProjectViewsTests.goal, model: model, look: ProjectViewsTests.look()))
            ),
            ("merge-behind", AnyView(MergeSheet(goal: ProjectViewsTests.goal, model: model, look: folder))),
            (
                "goal",
                AnyView(
                    NewGoalSheet(
                        model: model,
                        draft: GoalDraft(title: "Continue where I left off", prompt: "Go on.", project: "Notes app")))
            ),
        ]
        for (name, view) in sheets {
            try await take(
                "project-\(name)", CGSize(width: 860, height: 760), dark: dark,
                Color(nsColor: .windowBackgroundColor)
                    .sheet(isPresented: .constant(true)) { view.environment(\.appearsActive, true) })
        }
    }

    @Test("the Inbox", arguments: [false, true])
    func inbox(dark: Bool) async throws {
        var inbox = InboxCards(
            approvals: [InboxSnapshotTests.approval], questions: [Self.question], plans: [], answer: { _, _ in },
            answerQuestion: { _, _ in }, approvePlan: { _ in })
        inbox.notices = [OwnerNotice(id: "n1", text: "You're near your Claude usage limit (86% used).")]
        try await take("inbox", CGSize(width: 760, height: 640), dark: dark, inbox)
    }

    /// Light at night is the hardest to read: dark words on glass over a dark floor.
    @Test("over the office", arguments: [(false, 11), (true, 22), (false, 22)])
    func office(dark: Bool, hour: Int) async throws {
        let night = !dark && hour == 22 ? "-night" : ""
        let (model, picture) = try await Self.hall(hour), size = OfficePageTests.size
        let page = ZStack {
            Image(decorative: picture, scale: 2)
            OfficeOverlay(model: model)
            OfficeMoves(model: model)
        }
        model.hall.showsMap = true
        model.hall.showsState = true
        try await take("office\(night)", size, dark: dark, page)
        model.hall.showsState = false
        model.hall.showsGoTo = true
        try await take("go-to\(night)", size, dark: dark, page)
        model.hall.showsGoTo = false
        model.hall.showsHelp = true
        try await take("help\(night)", size, dark: dark, page)
        // Glass gives way to solid when the owner asks macOS for less of it.
        try await take(
            "help\(night)-solid", size, dark: dark, page.environment(\._accessibilityReduceTransparency, true))
    }

    /// Settings → Office, and the bar under the office with the picture over it.
    @Test("settings and the office bar", arguments: [false, true])
    func settings(dark: Bool) async throws {
        let (model, picture) = try await Self.hall(dark ? 22 : 11)
        try await take("settings", CGSize(width: 480, height: 860), dark: dark, OfficeSettings(model: model))
        let bar = VStack(spacing: 0) {
            ZStack {
                Image(decorative: picture, scale: 2)
                OfficeOverlay(model: model)
            }
            .frame(width: OfficePageTests.size.width, height: OfficePageTests.size.height).clipped()
            Divider()
            OfficeBar(model: model)
        }
        let size = CGSize(width: OfficePageTests.size.width, height: OfficePageTests.size.height + 41)
        try await take("office-bar", size, dark: dark, bar)
    }

    static func hall(_ hour: Int) async throws -> (AppModel, CGImage) {
        let now = try OfficePageTests.date(hour), scene = OfficePageTests.busy(now)
        let model = try await OfficePageTests().model(scene)
        model.savedViews = []
        // What the scene's people brought, as the engine would list it.
        model.snapshot.items = scene.parcels.compactMap { parcel in
            OwnerItem.Kind(rawValue: parcel.kind.rawValue).map {
                OwnerItem(id: parcel.id, kind: $0, goal: parcel.goal, role: parcel.worker, title: parcel.title)
            }
        }
        let stage = try #require(model.hall.stage), building = try #require(model.building)
        _ = stage.show(scene, building: building, settings: .init(reducesMotion: true), now: now)
        for _ in 0..<40 { stage.step(1.0 / 20) }
        let size = OfficePageTests.size
        let picture = try #require(
            try await model.hall.painter?.picture(Int(size.width) * 2, Int(size.height) * 2))
        return (model, picture)
    }
}

/// How many pictures a second the office gets in its own window, with every label on glass over it, while the owner flies.
@Suite("Speed with glass", .serialized, .enabled(if: photoFolder != nil && !screenIsLocked()))
@MainActor
struct GlassSpeedTests: OfficeInAWindow {
    @Test("flying with the labels, and without", arguments: [true, false])
    func speed(badges: Bool) async throws {
        let model = try await OfficePageTests().model(OfficePageTests.busy(OfficePageTests.date(11)))
        let hall = model.hall
        let (window, canvas) = try await open(model)
        defer { window.close() }
        window.setContentSize(CGSize(width: 1440, height: 900))
        hall.showsBadges = badges
        hall.showsHelp = false
        try await Task.sleep(for: .seconds(2))
        let before = canvas.drawn, start = ContinuousClock.now
        for turn in 0..<8 {
            hall.show(turn.isMultiple(of: 2) ? .fly : .overview)
            try await Task.sleep(for: .milliseconds(700))
        }
        let time = start.duration(to: .now) / .seconds(1)
        print("SPEED badges \(badges): \(Double(canvas.drawn - before) / time) pictures a second")
        #expect(canvas.drawn > before)
    }

    /// Sixty employees in the larger hall (owner change 22): how fast it draws while the owner flies, and what the Mac's
    /// processor does once everything rests.
    @Test("sixty employees, flying and at rest")
    func sixty() async throws {
        let model = quietModel(), hall = model.hall
        for index in 0..<28 {
            model.building?.hire(Worker(role: Roster.all[index].role, id: "extra\(index)", temporary: true))
        }
        model.showOffice()
        let (window, canvas) = try await open(model)
        defer { window.close() }
        window.setContentSize(CGSize(width: 1440, height: 900))
        try await Task.sleep(for: .seconds(3))
        let before = canvas.drawn, start = ContinuousClock.now
        for turn in 0..<8 {
            hall.show(turn.isMultiple(of: 2) ? .fly : .overview)
            try await Task.sleep(for: .milliseconds(700))
        }
        print("SPEED sixty: \(Double(canvas.drawn - before) / (start.duration(to: .now) / .seconds(1))) a second")
        try await Task.sleep(for: .seconds(20))
        let drawn = canvas.drawn, used = Self.processor()
        try await Task.sleep(for: .seconds(20))
        let share = (Self.processor() - used) / 20 * 100
        print("SPEED at rest: \(share) % of one core, \(canvas.drawn - drawn) pictures in 20 s")
        #expect(model.building?.workers.count == 60)
    }

    /// Seconds of processor time this process has used.
    private static func processor() -> Double {
        var use = rusage()
        getrusage(RUSAGE_SELF, &use)
        return Double(use.ru_utime.tv_sec + use.ru_stime.tv_sec)
            + Double(use.ru_utime.tv_usec + use.ru_stime.tv_usec) / 1e6
    }
}

/// Esc closes every sheet and Return does what it asks for, without a click.
@Suite("Sheets by keyboard", .serialized, .disabled(if: screenIsLocked()))
@MainActor
struct SheetKeyTests: OfficeInAWindow {
    @Test(
        "Esc leaves every sheet",
        arguments: ["readiness", "turn-on", "install", "new-goal", "add-project", "merge", "bring"])
    func escape(name: String) async throws {
        let view = try #require(NativeLookTests.sheets().first { $0.name == name }).view
        #expect(try await isClosed(view, by: "\u{1b}", code: 53))
    }

    @Test("Return turns on, and installs nothing by itself in a sheet that isn't complete")
    func enter() async throws {
        let model = AppModel()
        model.brainSheet = .turnOn(.gemini)
        _ = try await isClosed(TurnOnBrain(brain: .gemini, model: model), by: "\r", code: 36)
        #expect(model.brainSheet == nil, "Return pressed Turn on")
        #expect(try await !isClosed(NewGoalSheet(model: model), by: "\r", code: 36), "a goal without words can't start")
    }

    @Test("the first launch goes back a page, then out, with Esc")
    func firstLaunch() async throws {
        let model = AppModel()
        (model.brainStep, model.showReadiness) = (.order, true)
        _ = try await isClosed(BrainsStep(model: model, step: .order), by: "\u{1b}", code: 53)
        #expect(model.brainStep == .main)
        _ = try await isClosed(BrainsStep(model: model, step: .main), by: "\u{1b}", code: 53)
        #expect(!model.showReadiness && model.brainStep == .main, "it asks again next time")
    }

    private struct Host<Sheet: View>: View {
        let sheet: Sheet
        let closed: () -> Void
        @State private var isShown = true
        var body: some View { Color.clear.sheet(isPresented: $isShown, onDismiss: closed) { sheet } }
    }

    private func isClosed(_ view: some View, by key: String, code: UInt16) async throws -> Bool {
        var isClosed = false
        let window = Self.window(Host(sheet: view) { isClosed = true }, CGSize(width: 700, height: 700))
        defer { window.close() }
        for _ in 0..<40 where window.attachedSheet == nil { try await Task.sleep(for: .milliseconds(50)) }
        let sheet = try #require(window.attachedSheet)
        (sheet.alphaValue, sheet.ignoresMouseEvents) = (0.02, true)
        try await Task.sleep(for: .milliseconds(300))
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: sheet.windowNumber,
                context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
        _ = sheet.performKeyEquivalent(with: event)
        for _ in 0..<30 where !isClosed { try await Task.sleep(for: .milliseconds(50)) }
        return isClosed
    }
}
