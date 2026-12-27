import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore

extension Orchestrator {
    /// Plans the goal in a working slot, like any other run.
    func planning(_ goal: GoalRecord) async throws -> GoalProgress {
        await slots.ask([
            .init(goal: goal.id, task: "plan", role: "ceo", project: goal.project, order: -1, needsEmployee: false)
        ])
        guard let seat = await slots.seat(goal: goal.id, task: "plan") else {
            guard try load(goal.id).state == .planning else { return try await step(goal.id) }
            return .startsPaused(startsPausedReason ?? "stopped before the CEO began planning")
        }
        // Stopped or discarded while it waited for its turn.
        guard try load(goal.id).state == .planning, startsPausedReason == nil else {
            await slots.give(back: seat)
            if let reason = startsPausedReason { return .startsPaused(reason) }
            return try await step(goal.id)
        }
        let problem: PlanProblem?
        do {
            problem = try await plan(goal)
        } catch {
            await slots.give(back: seat)
            throw error
        }
        await slots.give(back: seat)
        if let problem { return .problem(problem) }
        return try await step(goal.id)
    }

    private enum GraphEvent: Sendable {
        case seat(String, Seat?)
        case ended(String)
    }

    /// Where one `advance` of a goal stands: which tasks wait for a slot, which run, and which had their go.
    private struct Graph {
        var planJSON: String
        var plan: Plan
        var predecessors: [String: [String]]
        /// Each task starts at most once per advance; a task that stops for the owner resumes on the next one.
        var started: Set<String> = []
        var waiting: Set<String> = []
        var live: Set<String> = []
        /// Tasks that wait for the owner's answer about the web.
        var held: Set<String> = []
    }

    func runGraph(_ goal: GoalRecord) async throws -> GoalProgress {
        guard let json = goal.planJson else { return .failed([]) }
        var graph = Graph(
            planJSON: json, plan: try Self.decoder.decode(Plan.self, from: Data(json.utf8)),
            predecessors: try predecessors(goal.id))
        let repo = try goalRepo(goal)
        let budget = BudgetMeter(used: try store.use(goal: goal.id), limit: goal.budget)
        gate.setMeter(budget, for: goal.id)
        defer { gate.setMeter(nil, for: goal.id) }
        var runner = TaskPipeline(
            store: store, git: git,
            executor: RunExecutor(
                store: store, adapter: adapter, gate: gate, config: config,
                budget: budget, live: live),
            clock: clock, config: config, checks: DoneWhenCheck(commands: commands), goal: goal, plan: graph.plan,
            repo: repo, lane: GitLane(), health: health, limits: limits)
        await withTaskGroup(of: GraphEvent.self) { group in
            while true {
                adoptNewPlan(goal.id, &graph)
                runner.plan = graph.plan
                graph.held = (try? heldForWeb(goal, plan: graph.plan)) ?? []
                let next = ready(goal.id, graph, budget).filter { !graph.started.contains($0.id) }
                if next.isEmpty, !canStart(budget), !graph.waiting.isEmpty { await slots.withdraw(goal: goal.id) }
                await slots.ask(next.map { Self.ask($0, project: goal.project, plan: graph.plan) })
                for task in next {
                    graph.started.insert(task.id)
                    graph.waiting.insert(task.id)
                    group.addTask { [slots] in .seat(task.id, await slots.seat(goal: goal.id, task: task.id)) }
                }
                guard !(graph.live.isEmpty && graph.waiting.isEmpty), let event = await group.next() else { break }
                switch event {
                case .ended(let id): graph.live.remove(id)
                case .seat(let id, let seat):
                    graph.waiting.remove(id)
                    guard let seat else { continue }
                    // Paused, re-planned or out of budget while it waited: the slot goes to someone else.
                    guard ready(goal.id, graph, budget).contains(where: { $0.id == id && $0.role == seat.role }) else {
                        graph.started.remove(id)
                        await slots.give(back: seat)
                        continue
                    }
                    graph.live.insert(id)
                    let runner = runner
                    group.addTask { [slots] in
                        await runner.run(id, as: seat.employee)
                        await slots.give(back: seat)
                        return .ended(id)
                    }
                }
            }
        }
        return try settle(goal, plan: graph.plan, repo: repo, budget: budget)
    }

    /// A plan the CEO changed since: its tasks start again under it (trial finding 19).
    private func adoptNewPlan(_ goal: String, _ graph: inout Graph) {
        guard let now = try? load(goal).planJson, now != graph.planJSON,
            let changed = try? Self.decoder.decode(Plan.self, from: Data(now.utf8)),
            let edges = try? predecessors(goal)
        else { return }
        (graph.planJSON, graph.plan, graph.predecessors) = (now, changed, edges)
        graph.started = graph.live.union(graph.waiting)
    }

    private func canStart(_ budget: BudgetMeter) -> Bool {
        !budget.exceeded && !health.isDegraded && startsPausedReason == nil
    }

    /// Tasks that could run now, in the plan's order, whether or not they had their go.
    private func ready(_ goal: String, _ graph: Graph, _ budget: BudgetMeter) -> [TaskRecord] {
        guard canStart(budget), (try? load(goal).state) != .awaitingApproval else { return [] }
        let tasks = (try? store.tasks(goal: goal)) ?? []
        let done = Set(tasks.filter { $0.taskState == .done }.map(\.id))
        return tasks.filter { task in
            !waitsForReserve(task) && [.planned, .working, .inReview, .asleep].contains(task.taskState)
                && !graph.held.contains(task.id)
                && (graph.predecessors[task.id] ?? []).allSatisfy(done.contains)
        }.sorted { ($0.phase, $0.id) < ($1.phase, $1.id) }
    }

    /// New work that only Claude Code can do, while the rest of its plan is the owner's.
    private func waitsForReserve(_ task: TaskRecord) -> Bool {
        guard let desk = config.brains, task.taskState == .planned, task.sessionId == nil else { return false }
        let goal = try? load(task.goalId)
        let workers = desk.workers(task.role, staff: config.staff, goal: goal?.brain, kept: task.brain, needsWeb: false)
        return desk.waitsForReserve(workers, now: store.now())
    }

    private static func ask(_ task: TaskRecord, project: String, plan: Plan) -> WorkSlots.Ask {
        WorkSlots.Ask(
            goal: task.goalId, task: task.id, role: task.role, project: project, order: task.phase.order,
            preferred: task.employeeId, isHard: plan.tasks.first { $0.id == task.id }?.size == .large)
    }

    /// What each task waits for, from the stored edges.
    func predecessors(_ goal: String) throws -> [String: [String]] {
        let edges = try store.read { db in try TaskEdgeRecord.filter(Column("goal_id") == goal).fetchAll(db) }
        return Dictionary(grouping: edges, by: \.taskId).mapValues { $0.map(\.afterTaskId) }
    }
}
