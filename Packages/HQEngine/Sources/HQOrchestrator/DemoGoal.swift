import Foundation
import HQAdapters
import HQGit
import HQModel
import HQStore

/// The demo goal (the DX "magical moment"): the bundled `demo` scenario on the FakeAdapter, in
/// `$HQ_WORK_ROOT/demo/`. It plans, works, holds on an approval until the owner answers it, fails QA once, fixes
/// it and reaches a Report. It needs no `claude` and uses no quota.
public enum DemoGoal {
    public static let id = "demo"
    public static let title = "Demo: a greeting in five steps"
    public static let prompt = """
        Write a short greeting file, review it, and check it. This is HQ's demo: it runs on recorded \
        employees, needs no Claude sign-in and uses no quota.
        """

    /// The adapter the demo runs on; the app's orchestrator for the demo uses it in place of the CLI.
    public static func adapter(clock: any EngineClock, git: HQGit) throws -> FakeAdapter {
        FakeAdapter(scenario: try Scenario.bundled("demo"), clock: clock, redactor: Redactor(), git: git.git)
    }
}

extension Orchestrator {
    /// Creates the demo goal (once; a second call returns the existing one) and moves it as far as it goes
    /// without the owner: the first stop is the held approval.
    @discardableResult
    public func startDemo() async throws -> GoalProgress {
        if try store.goal(DemoGoal.id) == nil {
            let now = store.now()
            _ = try insert(
                GoalRecord(
                    id: DemoGoal.id, title: DemoGoal.title, prompt: DemoGoal.prompt, workspaceKind: .none,
                    workspacePath: nil, budgetToolCalls: nil, createdAt: now, updatedAt: now))
        }
        return try await advance(DemoGoal.id)
    }
}
