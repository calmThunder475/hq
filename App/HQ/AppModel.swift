import HQBuilding
import HQCanary
import HQCompany
import HQModel
import HQOrchestrator
import HQRuntime
import HQScene
import Observation
import SwiftUI

/// The app's view of the running office. Views read it; every owner action goes through it to `Office`, the one
/// entry point the Inbox, the menu bar and notifications share.
@MainActor
@Observable
final class AppModel {
    private(set) var office: Office?
    private(set) var launchProblem: String?
    var checks: [ReadinessCheck] = []
    private(set) var banners: [Banner] = []
    var snapshot = OfficeSnapshot()
    private(set) var canaryRunning = false
    /// What the last owner action did, in one sentence ("Emergency stop: 2 runs ended, every grant revoked.").
    var notice: String? {
        didSet { fading?.cancel() }
    }
    private var fading: Task<Void, Never>?
    /// The Usage page: tokens and tool calls per goal.
    var usage: [GoalUsage] = []
    /// M4's trial list: the goals, and the questions and decision cards waiting for the owner.
    var goals: [GoalSummary] = []
    var questions: [PendingQuestion] = []
    /// Settings → Models, why its last change was refused, and the router's notice for the Inbox.
    var models = ModelsPage()
    var modelsProblem: String?
    /// Settings → Models → Brains, and the sheet that is open there.
    var brains: [BrainLine] = []
    var brainSheet: BrainSheet?
    /// "Your brains" at first launch, or when the main one needs the owner.
    var brainStep: BrainStep?
    var ownerNotices: [OwnerNotice] = []
    /// What the main window shows, and where it was before (`section`, `go`).
    var place = Place()
    @ObservationIgnored var lastGlance: Glance?
    var trail = Trail()
    var columns = NavigationSplitViewVisibility.all
    var sidebarShown: Bool { columns != .detailOnly }
    /// How the last self-test ended, until the owner closes it.
    var selfTest: SelfTestResult?
    var showNewGoal = false

    /// Everyone's name, by the id the office draws them with.
    var names: [String: String] = [:]
    /// The Staff window; read only while it or the New goal sheet is open.
    var staff = StaffPage()
    var staffShown = false
    /// Views of the office the owner saved with a name.
    var savedViews: [SavedView] = [] {
        didSet { if savedViews != oldValue { SavedView.save(savedViews, to: defaults) } }
    }
    var namesView = false
    var viewName = ""

    /// The 3D office: its feed, its building and the picture.
    let hall = HallModel()
    @ObservationIgnored var voice = OfficeVoice()
    let inspector = InspectorModel()
    let activity = ActivityModel(), meetings = MeetingsModel()
    @ObservationIgnored let away = Away()
    @ObservationIgnored private let presence = MacPresence()
    @ObservationIgnored private let keepAwake = KeepAwake()
    var scene = OfficeScene()
    var building: Building?
    var usageUnreadable = false
    /// Goals already on the Shipped wall, so that only a new one gets a notification.
    @ObservationIgnored var shippedSeen: Set<String>?
    /// What a click in the office asked for: a card in the Inbox, a goal's Report.
    var inboxFocus: String?
    var reportShown: String?
    /// Settings → Office.
    var preferences = OfficePreferences() {
        didSet {
            guard preferences != oldValue else { return }
            preferences.save(to: defaults)
            showOffice()
        }
    }
    /// The window opens on the owner's balcony, unless they or a test say otherwise.
    var opensOnBalcony: Bool {
        preferences.opensOnBalcony && ProcessInfo.processInfo.environment["HQ_OVERVIEW"] != "1"
    }

    var showReadiness = false

    let notifier = Notifier()
    /// Answers that arrived (from a notification) before the office was open.
    private(set) var queued: [(String, ApprovalAnswer)] = []
    var notified: Set<String> = []
    private var polling: Task<Void, Never>?

    static let readinessSeenKey = "readiness.seen"
    static let selfTestAsksKey = "selftest.asks"
    static let claudePathKey = "brains.claude.path"
    /// Tests never touch the owner's own preferences: UI tests name a suite, unit tests get one of their own.
    let defaults: UserDefaults = {
        let environment = ProcessInfo.processInfo.environment
        let suite = environment["HQ_DEFAULTS_SUITE"] ?? (isUnitTest ? "local.hq.unittest" : nil)
        return suite.flatMap { UserDefaults(suiteName: $0) } ?? .standard
    }()
    static let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// Why no new work can start, in a few words.
    var pausedBecause: String? { launchProblem ?? banners.first { !$0.informational }?.reason }
    /// How many people are at work in the office: what its badges add up to. Nil until the office has been read.
    var atWork: Int?
    /// The bottom left of the office and the menu bar say the same as the badges and the Inbox's count.
    var statusLine: String {
        var now = snapshot
        now.working = atWork ?? now.working
        return now.statusLine(paused: pausedBecause)
    }
    var hasPausingBanner: Bool { banners.contains { !$0.informational && !$0.isCalm } }
    /// Why a new goal would wait, if it would.
    var waitReason: String? { banners.first { !$0.informational }?.sentence }
    var selfTestNeeded: Bool { banners.contains { !$0.informational && $0.fix == .runCanary } }

    /// Settings → Self-test (trial finding 21): off, HQ tests a new Claude Code version by itself.
    var asksBeforeSelfTest = false {
        didSet {
            guard asksBeforeSelfTest != oldValue else { return }
            defaults.set(asksBeforeSelfTest, forKey: Self.selfTestAsksKey)
            guard let office else { return }
            Task {
                await office.setAsksBeforeSelfTest(asksBeforeSelfTest)
                await pull(office)
            }
        }
    }

    /// Settings → Approvals, and the Inbox's second list (owner change 13).
    var rights = DecisionRights()
    var decisions: [CEODecision] = []
    var inboxShowsCEO = false

    /// Monday's Training report, until the owner is done with it.
    var training: TrainingReport?

    private var launching = false
    @ObservationIgnored private var lock: OfficeLock?
    private var startingCanary = false

    init() {
        // Connected before anything else, so an answer from a notification that launched HQ is queued, not lost.
        asksBeforeSelfTest =
            defaults.bool(forKey: Self.selfTestAsksKey)
            || ProcessInfo.processInfo.environment["HQ_SELF_TEST_ASKS"] == "1"
        preferences = OfficePreferences(from: defaults)
        savedViews = SavedView.load(from: defaults)
        notifier.onAnswer = { [weak self] id, answer in
            self?.see(.input)
            self?.answer(id, answer)
        }
        notifier.onDigest = { [weak self] in self?.openDigest() }
        notifier.onShow = { [weak self] id in
            guard let self, let item = snapshot.items.first(where: { $0.id == id }) else { return }
            open(item)
        }
    }

    /// Called by the app delegate and by the window; only the first call opens the office.
    func launch() async {
        // Unit tests run inside HQ.app; that copy must never open the owner's office beside the real one.
        guard !launching, !Self.isUnitTest else { return }
        launching = true
        let environment = ProcessInfo.processInfo.environment
        let override = defaults.string(forKey: Self.claudePathKey).flatMap { $0.isEmpty ? nil : URL(filePath: $0) }
        let hook = Bundle.main.bundleURL.appending(path: "Contents/Helpers/hq-hook")
        do {
            var setup = OfficeSetup(
                paths: HQPaths.resolve(environment: environment), hook: hook, claudeOverride: override,
                staffSource: Bundle.main.resourceURL)
            setup.asksBeforeSelfTest = asksBeforeSelfTest
            lock = try OfficeLock(setup.paths)
            let office = try Office(setup)
            try await office.launch()
            self.office = office
            await pull(office)
            for (id, answer) in queued { await send(id, answer, to: office) }
            queued.removeAll()
        } catch let taken as OfficeLock.Taken {
            launchProblem = "\(taken)"
        } catch {
            launchProblem = "HQ couldn't open its office: \(error)"
        }
        if office?.asksAboutBrains == true, environment["HQ_BRAINS_ASKED"] != "1" { brainStep = .main }
        if brainStep != nil || !defaults.bool(forKey: Self.readinessSeenKey) { showReadiness = true }
        if environment["HQ_NO_NOTIFICATIONS"] != "1" { notifier.setUp() }
        watchPresence(presence)
        startPolling()
    }

    /// The Inbox count and status every 2 s; the CLI and listener checks every 10 min and on wake.
    private func startPolling() {
        polling?.cancel()
        polling = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                tick += 1
                guard let self, let office = self.office else { continue }
                if tick % 300 == 0 { await office.refresh() }
                if await self.isStill(office), tick % 15 != 0 { continue }
                await self.pull(office)
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let office = self.office else { return }
                await office.macWoke()
                await self.pull(office)
            }
        }
    }

    func pull(_ office: Office) async {
        await office.checkReserve()
        checks = await office.checks
        banners = await office.banners
        // A poll can land before the office has begun the test: it's running from the owner's click on.
        canaryRunning = await office.canaryRunning || startingCanary
        goals = (try? await office.goals()) ?? goals
        questions = (try? await office.questions()) ?? questions
        let counted = try? await office.usage()
        (usage, usageUnreadable) = (counted ?? usage, counted == nil)
        let lines = await office.brainLines()
        if lines != brains { brains = lines }
        models = (try? await office.modelsPage()) ?? models
        ownerNotices = (try? office.router.notices()) ?? ownerNotices
        ownerNotices = await office.notices + ownerNotices
        if let failed = await office.selfTestNotice { notifier.post(failed) }
        await pullDecisions(office)
        guard let snapshot = try? await office.snapshot() else { return }
        self.snapshot = snapshot
        keepAwake.set(snapshot.working > 0)
        checkNight(office)
        await pullTraining(office)
        await pullStaff(office)
        await pullOffice(office)
        await pullInspector(office)
        if section == .activity { await activity.pull(office) }
        if section == .meetings { await meetings.pull(office) }
        notifyOwner(snapshot)
    }

    /// Something that went well: shown once, for a few seconds or until the owner closes it (trial finding 24). A
    /// failure is set on `notice` directly and stays until it's closed.
    func announce(_ text: String, for time: Duration = .seconds(6)) {
        notice = text
        fading = Task { [weak self] in
            try? await Task.sleep(for: time)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    // MARK: Owner actions

    func recheck() async {
        guard let office else { return }
        await office.refresh()
        await pull(office)
    }

    func answer(_ id: String, _ answer: ApprovalAnswer) {
        guard let office else { return queued.append((id, answer)) }
        Task { await send(id, answer, to: office) }
    }

    private func send(_ id: String, _ answer: ApprovalAnswer, to office: Office) async {
        do {
            try await office.answer(approval: id, answer)
            announce(answer.done)
        } catch {
            notice = "That answer didn't go through: \(error)"
        }
        await pull(office)
    }

    func runDemo() {
        showReadiness = false
        defaults.set(true, forKey: Self.readinessSeenKey)
        guard let office else { return }
        Task {
            do { try await office.runDemo() } catch { notice = "The demo couldn't start: \(error)" }
            await pull(office)
        }
    }

    /// Runs only after the owner said yes to `CLICanary.expectedUse`.
    func runCanary() {
        guard let office else { return }
        guard !startingCanary else { return }
        startingCanary = true
        canaryRunning = true
        selfTest = nil
        Task {
            do { selfTest = SelfTestResult(try await office.runCanary()) } catch {
                selfTest = SelfTestResult(error: error)
            }
            startingCanary = false
            await pull(office)
        }
    }

    func shutDown() {
        polling?.cancel()
        keepAwake.set(false)
        guard let office else { return }
        Task { await office.shutDown() }
    }
}
