import Foundation

/// A plan changed while its goal runs: one task replaced by one or more others (trial finding 19).
public struct RevisedPlan: Sendable, Equatable {
    public let plan: Plan
    /// As in `ValidatedPlan`.
    public let serialisedAfter: [String: [String]]
    /// The ids of the tasks that are new or changed.
    public let changed: [String]
}

extension PlanValidator {
    /// Puts `tasks` where task `id` was. One of them keeps `id`, so whatever waited for it still does. Only what
    /// changed is judged: the CEO can't fix the rest of the plan from here.
    public static func revise(_ plan: Plan, replacing id: String, with tasks: [JSONValue], context: PlanContext)
        -> Result<RevisedPlan, PlanIssues>
    {
        guard !tasks.isEmpty else {
            return .failure(
                PlanIssues([
                    ValidationIssue(
                        path: "tasks", value: "[]", rule: "a change needs at least one task",
                        example: "the task \(id), changed")
                ]))
        }
        let structure = tasks.enumerated().flatMap { taskIssues($1, at: "tasks[\($0)]") }
        guard structure.isEmpty, let data = try? JSONEncoder().encode(tasks),
            let new = try? JSONDecoder().decode([PlanTask].self, from: data)
        else { return .failure(PlanIssues(structure)) }
        guard new.contains(where: { $0.id == id }) else {
            return .failure(
                PlanIssues([
                    ValidationIssue(
                        path: "tasks", value: "no \"\(id)\"", rule: "one of the tasks must keep the id \(id)",
                        example: "the last step keeps \(id), because later tasks wait for it")
                ]))
        }
        var next = plan
        let start = plan.tasks.firstIndex { $0.id == id } ?? plan.tasks.endIndex
        next.tasks.removeAll { $0.id == id }
        next.tasks.insert(contentsOf: new, at: start)
        let ids = new.map(\.id)
        let judged = next.tasks.indices.filter { index in
            ids.contains(next.tasks[index].id) || next.tasks[index].dependsOn.contains(id)
        }.map { "tasks[\($0)]" }
        let found =
            semanticIssues(next, context: context) + permissionIssues(next, context: context)
            + companyIssues(next, context: context)
        let issues = found.filter { issue in
            let whole = ["duplicate id", "dependency cycle"].contains(issue.rule)
            return whole || judged.contains { issue.path.hasPrefix($0) }
        }
        guard issues.isEmpty else { return .failure(PlanIssues(issues)) }
        return .success(RevisedPlan(plan: next, serialisedAfter: serialisation(next), changed: ids))
    }
}
