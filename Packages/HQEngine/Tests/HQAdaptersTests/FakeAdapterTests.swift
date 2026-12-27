import Foundation
import HQGit
import HQModel
import HQTestSupport
import Synchronization
import Testing

@testable import HQAdapters

/// Records every request and answers with a fixed decision.
final class RecordingGate: ApprovalGate {
    let decision: Decision
    let seen = Mutex<[DecisionRequest]>([])

    init(_ decision: Decision) { self.decision = decision }

    func decide(_ request: DecisionRequest) async -> Decision {
        seen.withLock { $0.append(request) }
        return decision
    }

    var requests: [DecisionRequest] { seen.withLock { $0 } }
}

@Suite("FakeAdapter and scenarios")
struct FakeAdapterTests {
    func collect(_ run: AgentRun) async -> [AgentEvent] {
        var events: [AgentEvent] = []
        for await event in run.events { events.append(event) }
        return events
    }

    /// A real HQ work repo and task worktree to run in.
    func worktree() throws -> (HQGit, URL) {
        let base = FileManager.default.temporaryDirectory.appending(path: "hq-adapter-\(UUID().uuidString)")
        let paths = HQPaths(dataRoot: base.appending(path: "data"), workRoot: base.appending(path: "HQ"))
        try paths.createFolders()
        let git = HQGit(paths: paths, redactor: Redactor())
        let repo = try git.prepare(goal: "g1", kind: .none)
        return (git, try git.addWorktree(repo, task: "t2"))
    }

    func request(_ purpose: RunPurpose, in directory: URL, attempt: Int = 1, resume: Resume? = nil) -> RunRequest {
        RunRequest(
            goal: "g1", task: "t2", role: "backend-developer", purpose: purpose, attempt: attempt, prompt: "Build it",
            workingDirectory: directory, resume: resume)
    }

    func adapter(_ name: String, git: HQGit) throws -> FakeAdapter {
        FakeAdapter(scenario: try Scenario.bundled(name), clock: ImmediateClock(), redactor: Redactor(), git: git.git)
    }

    @Test func bundledScenariosUseOnlyRecordedEventShapes() throws {
        let recorded = try Fixtures.recordedTypes
        for name in Scenario.bundledNames {
            let scenario = try Scenario.bundled(name)
            #expect(scenario.name == name)
            for file in scenario.derivedFrom {
                #expect(
                    FileManager.default.fileExists(atPath: Fixtures.root.appending(path: file).path), "\(name): \(file)"
                )
            }
            for script in scenario.runs {
                for step in script.steps {
                    if case .object(let object)? = step.event {
                        #expect(
                            recorded.contains(StreamParser.typeKey(object)), "\(name): \(StreamParser.typeKey(object))")
                    }
                }
            }
        }
    }

    @Test func everyScenarioPlansAValidSmallGoal() throws {
        let context = PlanContext(
            hiredRoles: ["ceo", "tech-lead", "backend-developer", "qa-engineer"], availableSkills: nil,
            isRealWorkspace: false)
        for name in Scenario.bundledNames {
            let scenario = try Scenario.bundled(name)
            let plan = try #require(scenario.runs.first { $0.match.purpose == .plan })
            let texts = plan.steps.compactMap { step -> String? in
                guard case .object(let object)? = step.event, object["type"] == "result" else { return nil }
                return object["result"]?.stringValue
            }
            guard case .json(let data) = PlanReply.classify(try #require(texts.first)) else {
                Issue.record("\(name): the plan run has no JSON"); continue
            }
            let validated = try PlanValidator.validate(json: data, context: context).get()
            #expect(validated.plan.size == .small)
        }
    }

    @Test func happyWorkRunWritesCommitsAndFinishes() async throws {
        let (git, worktree) = try worktree()
        let events = await collect(
            try adapter("happy", git: git).start(request(.work, in: worktree), gate: RecordingGate(.allow)))
        #expect(events.first == .other("system/hook_started"))
        #expect(events.contains(.hookResponse(event: "SessionStart", exitCode: 0)))
        guard case .result(let result)? = events.dropLast().last else { Issue.record("no result"); return }
        #expect(!result.isError)
        #expect(result.sessionID == "fake-g1-t2-work-1")
        #expect(events.last == .exited(status: 0))
        let log = try git.git.run(["log", "--format=%s", "-1"], in: worktree).output
        #expect(log == "t2: done")
        #expect(FileManager.default.fileExists(atPath: worktree.appending(path: "work/t2.txt").path))
    }

    @Test func approvalHoldsThenTheResumedRunFinishes() async throws {
        let (git, worktree) = try worktree()
        let fake = try adapter("needs-approval", git: git)
        let holding = RecordingGate(.hold(approvalID: "a1"))
        let first = await collect(fake.start(request(.work, in: worktree), gate: holding))
        #expect(holding.requests.map(\.tool) == ["Bash"])
        #expect(holding.requests.first?.input == ["command": "npm install -g left-pad"])
        #expect(
            first.contains {
                if case .toolResult(_, true, let text) = $0 {
                    text.contains("Waiting for owner approval")
                } else {
                    false
                }
            })
        guard case .result(let held)? = first.dropLast().last else { Issue.record("no result"); return }
        #expect(held.isError && held.subtype == "error_during_execution")
        #expect(!FileManager.default.fileExists(atPath: worktree.appending(path: "work/t2.txt").path))

        let resume = Resume(sessionID: FakeAdapter.sessionID(for: request(.work, in: worktree)), note: "Allowed once")
        let second = await collect(
            fake.start(request(.work, in: worktree, resume: resume), gate: RecordingGate(.allow)))
        guard case .result(let finished)? = second.dropLast().last else { Issue.record("no result"); return }
        #expect(!finished.isError)
        #expect(finished.sessionID == resume.sessionID)
        #expect(FileManager.default.fileExists(atPath: worktree.appending(path: "work/t2.txt").path))
    }

    @Test func crashEndsWithoutAResultAndTheRetryFinishes() async throws {
        let (git, worktree) = try worktree()
        let fake = try adapter("crash", git: git)
        let crashed = await collect(fake.start(request(.work, in: worktree), gate: RecordingGate(.allow)))
        #expect(crashed.last == .exited(status: 1))
        #expect(!crashed.contains { if case .result = $0 { true } else { false } })
        let retry = await collect(fake.start(request(.work, in: worktree, attempt: 2), gate: RecordingGate(.allow)))
        #expect(retry.last == .exited(status: 0))
    }

    @Test func rateLimitAndQuestionAndQAScenarios() async throws {
        let (git, worktree) = try worktree()
        let limited = await collect(
            try adapter("rate-limit", git: git).start(request(.work, in: worktree), gate: RecordingGate(.allow)))
        let limit = limited.compactMap { if case .rateLimit(let limit) = $0, limit.isLimited { limit } else { nil } }
            .first
        #expect(limit?.resetsAt == Date(timeIntervalSince1970: 1_800_018_000))

        let asked = await collect(
            try adapter("question", git: git).start(request(.work, in: worktree), gate: RecordingGate(.allow)))
        guard case .result(let result)? = asked.dropLast().last, let text = result.text,
            case .question(let question)? = QuestionDetector.detect(text)
        else { Issue.record("question block"); return }
        #expect(question.recommended == "A")

        let qaScenario = try adapter("qa-fail-then-pass", git: git)
        func verdict(attempt: Int) async -> HQVerdict? {
            let events = await collect(
                qaScenario.start(request(.qa, in: worktree, attempt: attempt), gate: RecordingGate(.allow)))
            guard case .result(let result)? = events.dropLast().last else { return nil }
            return result.text.flatMap(HQVerdict.find(in:))
        }
        #expect(await verdict(attempt: 1)?.verdict == .fail)
        #expect(await verdict(attempt: 2)?.verdict == .pass)
    }

    @Test func stopEndsARunWaitingOnTheClock() async throws {
        let (git, worktree) = try worktree()
        let clock = TestClock()
        let fake = FakeAdapter(
            scenario: try Scenario.bundled("happy"), clock: clock, redactor: Redactor(), git: git.git)
        let run = fake.start(request(.work, in: worktree), gate: RecordingGate(.allow))
        try await clock.waitForSleepers(1)
        clock.advance(by: .milliseconds(60))  // past the first three steps (0, 40, 50 ms)
        try await clock.waitForSleepers(1)
        run.stop()
        let events = await collect(run)
        #expect(events.contains(.hookResponse(event: "SessionStart", exitCode: 0)))
        #expect(events.last == .exited(status: 143))
    }

    @Test func unmatchedRequestsFailLoudly() async throws {
        let (git, worktree) = try worktree()
        let events = await collect(
            try adapter("happy", git: git).start(request(.meeting, in: worktree), gate: RecordingGate(.allow)))
        guard case .result(let result)? = events.first else { Issue.record("result"); return }
        #expect(result.isError)
        #expect(result.text?.contains("no run in scenario happy matches meeting") == true)
        #expect(events.last == .exited(status: 1))
    }
}
