import Foundation

/// Who may review and test what (owner changes, part 0).
extension PlanValidator {
    static func companyIssues(_ plan: Plan, context: PlanContext) -> [ValidationIssue] {
        reviewIssues(plan, context: context) + sensitiveIssues(plan, context: context)
    }

    /// Work that isn't technical is reviewed by a second employee from the same department.
    static func reviewIssues(_ plan: Plan, context: PlanContext) -> [ValidationIssue] {
        let departments = context.departments
        return plan.tasks.enumerated().compactMap { index, task in
            guard task.phase == .review, let own = departments[task.role] else { return nil }
            let before = ancestors(of: task.id, in: plan)
            let builds = plan.tasks.filter { $0.phase == .build && before.contains($0.id) }
            let theirs = Set(builds.compactMap { departments[$0.role] })
            guard !theirs.isEmpty, theirs.isDisjoint(with: CompanyRules.technical) else { return nil }
            let builders = Set(builds.map(\.role))
            guard !theirs.contains(own) || builders == [task.role] else { return nil }
            let able = departments.filter { theirs.contains($0.value) && builders != [$0.key] }.keys
                .filter(context.hiredRoles.contains).sorted()
            guard !able.isEmpty else { return nil }
            return ValidationIssue(
                path: "tasks[\(index)].role", value: "\"\(task.role)\"",
                rule: "work that isn't technical is reviewed by a second employee from the same department",
                example: "one of " + able.joined(separator: ", "))
        }
    }

    /// A goal that touches secrets, sign-in or personal data is also tested by the Security engineer.
    static func sensitiveIssues(_ plan: Plan, context: PlanContext) -> [ValidationIssue] {
        let role = "security-engineer"
        guard plan.touchesSensitive, context.hiredRoles.contains(role),
            !plan.tasks.contains(where: { $0.phase == .test && $0.role == role })
        else { return [] }
        return [
            ValidationIssue(
                path: "tasks", value: "touches_sensitive without a security test",
                rule: "the Security engineer joins Test when the goal touches secrets, sign-in or personal data",
                example: #"add a task with "role": "security-engineer", "phase": "test""#)
        ]
    }
}
