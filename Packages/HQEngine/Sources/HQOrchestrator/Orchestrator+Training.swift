import Foundation
import HQAdapters
import HQModel
import HQStore

/// What a trainee works from tonight. HQ gathers it, and HQ writes down whatever comes of it.
public struct TrainingBrief: Sendable {
    public var employee: String
    public var role: String
    public var lead: String
    /// "2026-12-24", the session's name.
    public var night: String
    public var folder: URL
    public var drills: [Drill]
    public var notes: [String]
    public var card: String
    public var handbook: String
    /// The official sites of the role's tools.
    public var sites: [String]

    public init(
        employee: String, role: String, lead: String, night: String, folder: URL, drills: [Drill], notes: [String],
        card: String, handbook: String, sites: [String]
    ) {
        self.employee = employee
        self.role = role
        self.lead = lead
        self.night = night
        self.folder = folder
        self.drills = drills
        self.notes = notes
        self.card = card
        self.handbook = handbook
        self.sites = sites
    }
}

public enum TrainingEnd: Sendable, Equatable {
    case done(HQTraining, HQScores)
    /// No slot, paused, or close to the usage limit: another time.
    case notNow
    case limited
    case failed(String)
}

/// Training runs: the trainee in a folder of their own, then their lead, who only reads. Neither can ask the owner
/// anything, change a file of HQ's, or run a command.
extension Orchestrator {
    static let training = "training"

    /// Ends the session that is running, the lead's included.
    nonisolated public func stopTraining() { live.stop(goal: Self.training) }

    /// Training reads official sites and writes under HQ's checks, which only Claude Code gives.
    private var trains: Bool {
        guard let desk = config.brains else { return true }
        return desk.works(.claudeCode) && desk.limit(of: .claudeCode, after: store.now()) == nil
    }

    public func train(_ brief: TrainingBrief) async throws -> TrainingEnd {
        guard startsPausedReason == nil, !health.isDegraded, limits.wake(after: store.now()) == nil, trains else {
            return .notNow
        }
        try lay(brief)
        let task = "\(brief.night)-\(brief.employee)"
        var request = RunRequest(
            goal: Self.training, task: task, role: brief.role, purpose: .training,
            prompt: Prompts.training(brief), workingDirectory: brief.folder)
        request.training = brief.sites
        request.employee = brief.employee
        return try await inSlot(task, role: brief.role) {
            let learned: HQTraining
            switch try await self.trainingRun(request, .training) {
            case .finished(let text):
                guard let block = HQTraining.find(in: text) else { return .failed("no hq-training block") }
                learned = block
            case .limited: return .limited
            case let other: return .failed(RunExecutor.name(other))
            }
            var scoring = RunRequest(
                goal: Self.training, task: task, role: brief.lead, purpose: .meeting,
                prompt: Prompts.scoring(brief), workingDirectory: brief.folder)
            scoring.training = []
            switch try await self.trainingRun(scoring, .review) {
            case .finished(let text):
                guard let scores = HQScores.find(in: text) else { return .failed("no hq-scores block") }
                return .done(learned, scores)
            case .limited: return .limited
            case let other: return .failed(RunExecutor.name(other))
            }
        } ?? .notNow
    }

    /// The lead writes a drill for a change the owner approved; nil when that didn't work out.
    public func draftDrill(for change: String, role: String, lead: String, in folder: URL) async throws -> HQDrill? {
        guard startsPausedReason == nil, !health.isDegraded, limits.wake(after: store.now()) == nil else { return nil }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let task = "drill-\(folder.lastPathComponent)"
        var request = RunRequest(
            goal: Self.training, task: task, role: lead, purpose: .meeting,
            prompt: Prompts.newDrill(for: change, role: role), workingDirectory: folder)
        request.training = []
        let sent = request
        return try await inSlot(task, role: lead) {
            guard case .finished(let text) = try await self.trainingRun(sent, .training) else { return nil }
            return HQDrill.find(in: text)
        } ?? nil
    }

    /// The CEO's answer to a change of wording or skills; nil when it didn't give one, so the owner hears.
    public func judge(_ change: String, role: String, handbook: String, in folder: URL) async throws -> HQRuling? {
        guard config.staff.cards["ceo"] != nil, startsPausedReason == nil, !health.isDegraded,
            limits.wake(after: store.now()) == nil, trains
        else { return nil }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let task = "judge-\(folder.lastPathComponent)"
        var request = RunRequest(
            goal: Self.training, task: task, role: "ceo", purpose: .meeting,
            prompt: Prompts.judge(change, role: role, handbook: handbook), workingDirectory: folder)
        request.training = []
        let sent = request
        return try await inSlot(task, role: "ceo") {
            guard case .finished(let text) = try await self.trainingRun(sent, .question) else { return nil }
            return HQRuling.find(in: text)
        } ?? nil
    }

    private func trainingRun(_ base: RunRequest, _ kind: WorkKind) async throws -> RunOutcome {
        var request = base
        if config.router != nil { request.work = Work(kind: kind, size: .small) }
        let executor = RunExecutor(
            store: store, adapter: adapter, gate: gate, config: config,
            budget: BudgetMeter(limit: GoalBudget(toolCalls: 80)),
            live: live)
        return try await executor.execute(request).outcome
    }

    /// Runs `body` in a working slot; nil when the wait for one was called off.
    private func inSlot<Value: Sendable>(
        _ task: String, role: String, _ body: () async throws -> Value
    ) async throws -> Value? {
        await slots.ask([
            .init(goal: Self.training, task: task, role: role, project: Self.training, order: 99, needsEmployee: false)
        ])
        guard let seat = await slots.seat(goal: Self.training, task: task) else { return nil }
        do {
            let value = try await body()
            await slots.give(back: seat)
            return value
        } catch {
            await slots.give(back: seat)
            throw error
        }
    }

    /// The trainee's folder: the drills without their rubrics, and an empty place for the answers.
    private func lay(_ brief: TrainingBrief) throws {
        let files = FileManager.default
        for folder in ["drills", "answers"] {
            try files.createDirectory(
                at: brief.folder.appending(path: folder, directoryHint: .isDirectory),
                withIntermediateDirectories: true)
        }
        for drill in brief.drills {
            try drill.exercise.write(
                to: brief.folder.appending(path: "drills/\(drill.id).md"), atomically: true, encoding: .utf8)
        }
    }
}
