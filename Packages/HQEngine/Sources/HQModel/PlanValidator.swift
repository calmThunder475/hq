import Foundation

/// One validation problem, rendered as `<json path>: <bad value>: <rule>; <valid example>` for the CEO's
/// re-ask and the owner's problem card.
public struct ValidationIssue: Sendable, Equatable, CustomStringConvertible {
    public let path: String
    public let value: String
    public let rule: String
    public let example: String

    public init(path: String, value: String, rule: String, example: String) {
        self.path = path
        self.value = value
        self.rule = rule
        self.example = example
    }

    public var description: String { "\(path): \(value): \(rule); \(example)" }
}

/// The full list of problems with a plan.
public struct PlanIssues: Error, Sendable, Equatable {
    public let issues: [ValidationIssue]
    public init(_ issues: [ValidationIssue]) { self.issues = issues }
}

/// What the validator needs to know about the office and the goal.
public struct PlanContext: Sendable {
    /// Role slugs that have at least one employee (minimum staff makes this every role once M6 lands).
    public var hiredRoles: Set<String>
    /// Skill names HQ mapped from the installed gstack; `nil` skips the skill check.
    public var availableSkills: Set<String>?
    /// True when the goal works in one of the owner's existing folders (not an HQ scratch goal).
    public var isRealWorkspace: Bool
    /// Roles whose cards give D but not W: they write only the goal's `docs/` folder, never the branch.
    public var documentsOnlyRoles: Set<String>
    /// Each carded role's permission letters; a role that isn't here isn't checked.
    public var rolePermissions: [String: Set<Permission>]
    /// Each carded role's department; a role that isn't here isn't checked.
    public var departments: [String: Department]
    /// The owner's other goals, by id, which this one may build on; `nil` skips the check.
    public var otherGoals: Set<String>?
    /// The goal's own words name another goal, so its plan must say whether it builds on one.
    public var namesAGoal = false

    public init(
        hiredRoles: Set<String>, availableSkills: Set<String>? = nil, isRealWorkspace: Bool = false,
        documentsOnlyRoles: Set<String> = [], rolePermissions: [String: Set<Permission>] = [:],
        departments: [String: Department] = [:]
    ) {
        self.hiredRoles = hiredRoles
        self.availableSkills = availableSkills
        self.isRealWorkspace = isRealWorkspace
        self.documentsOnlyRoles = documentsOnlyRoles
        self.rolePermissions = rolePermissions
        self.departments = departments
    }
}

/// The authoritative plan validator. `plan.schema.json` mirrors its structural rules, and a shared corpus test
/// checks both report the same JSON paths.
public enum PlanValidator {
    static let topLevelKeys: Set<String> = ["size", "ui", "tasks", "touches_sensitive", "after_goal", "understood"]
    static let requiredTaskKeys = [
        "id", "role", "title", "instructions", "depends_on", "done_when", "size", "phase", "touches",
    ]
    static let taskKeys = Set(requiredTaskKeys + ["skill"])
    static let doneWhenKeys: Set<String> = ["command", "file", "review"]

    public static func validate(json data: Data, context: PlanContext) -> Result<ValidatedPlan, PlanIssues> {
        let tree: JSONValue
        do {
            tree = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            return .failure(
                PlanIssues([
                    ValidationIssue(
                        path: "$", value: "not JSON", rule: "the reply must be one JSON object",
                        example: #"{"size": "S", "ui": false, "tasks": [...]}"#)
                ]))
        }
        let structural = structuralIssues(tree)
        if !structural.isEmpty { return .failure(PlanIssues(structural)) }
        let plan: Plan
        do {
            plan = try JSONDecoder().decode(Plan.self, from: data)
        } catch {
            return .failure(
                PlanIssues([
                    ValidationIssue(
                        path: "$", value: "undecodable", rule: String(describing: error),
                        example: "see plan.schema.json")
                ]))
        }
        return validate(plan, context: context)
    }

    public static func validate(_ plan: Plan, context: PlanContext) -> Result<ValidatedPlan, PlanIssues> {
        var issues = semanticIssues(plan, context: context)
        issues += permissionIssues(plan, context: context)
        issues += companyIssues(plan, context: context)
        issues += goalIssues(plan, context: context)
        issues += sizeIssues(plan)
        if !issues.isEmpty { return .failure(PlanIssues(issues)) }
        return .success(
            ValidatedPlan(plan: plan, serialisedAfter: serialisation(plan), needsApproval: context.isRealWorkspace))
    }

    // MARK: Meaning

    static func semanticIssues(_ plan: Plan, context: PlanContext) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        let ids = plan.tasks.map(\.id)
        let idList = ids.count <= 10 ? ids.joined(separator: ", ") : ids.prefix(10).joined(separator: ", ") + ", ..."
        var seen: Set<String> = []
        for (index, task) in plan.tasks.enumerated() where !seen.insert(task.id).inserted {
            issues.append(
                ValidationIssue(
                    path: "tasks[\(index)].id", value: "\"\(task.id)\"",
                    rule: "duplicate id", example: "ids must be unique; used: \(idList)"))
        }
        let roles = context.hiredRoles.sorted()
        let roleList =
            roles.count <= 8 ? roles.joined(separator: ", ") : roles.prefix(8).joined(separator: ", ") + ", ..."
        let phaseByID = Dictionary(plan.tasks.map { ($0.id, $0.phase) }, uniquingKeysWith: { first, _ in first })
        for (index, task) in plan.tasks.enumerated() {
            let path = "tasks[\(index)]"
            if !context.hiredRoles.contains(task.role) {
                issues.append(
                    ValidationIssue(
                        path: "\(path).role", value: "\"\(task.role)\"",
                        rule: "unknown or unhired role", example: "hired roles: \(roleList)"))
            }
            if context.documentsOnlyRoles.contains(task.role) {
                let files = task.doneWhen.compactMap { if case .file(let file) = $0 { file } else { nil } }
                for outside in (task.touches + files) where !outside.hasPrefix("docs/") {
                    issues.append(
                        ValidationIssue(
                            path: "\(path).role", value: "\"\(task.role)\" with \"\(outside)\"",
                            rule: "this role writes only documents under docs/; files in the repo need a role with W",
                            example: "a developer for repo files, or docs/notes.md for this role"))
                    break
                }
            }
            if let skill = task.skill, let skills = context.availableSkills, !skills.contains(skill) {
                issues.append(
                    ValidationIssue(
                        path: "\(path).skill", value: "\"\(skill)\"",
                        rule: "not an installed skill",
                        example: "available: " + skills.sorted().prefix(8).joined(separator: ", ")))
            }
            issues += dependencyIssues(task, at: path, phaseByID: phaseByID, idList: idList)
        }
        if issues.isEmpty, let cycle = findCycle(plan) {
            let index = plan.tasks.firstIndex { $0.id == cycle[0] } ?? 0
            issues.append(
                ValidationIssue(
                    path: "tasks[\(index)].depends_on", value: cycle.joined(separator: " → "),
                    rule: "dependency cycle", example: "remove one of these dependencies"))
        }
        return issues
    }

    static func dependencyIssues(
        _ task: PlanTask, at path: String, phaseByID: [String: Phase], idList: String
    ) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        for (depIndex, dep) in task.dependsOn.enumerated() {
            let depPath = "\(path).depends_on[\(depIndex)]"
            if dep == task.id {
                issues.append(
                    ValidationIssue(
                        path: depPath, value: "\"\(dep)\"", rule: "a task can't depend on itself",
                        example: "valid ids: \(idList)"))
            } else if let depPhase = phaseByID[dep] {
                if task.phase < depPhase {
                    issues.append(
                        ValidationIssue(
                            path: depPath, value: "\"\(dep)\"",
                            rule: "depends on a later phase (\(task.phase.rawValue) → \(depPhase.rawValue))",
                            example: "depend only on tasks in the same or an earlier phase"))
                }
            } else {
                issues.append(
                    ValidationIssue(
                        path: depPath, value: "\"\(dep)\"", rule: "unknown task",
                        example: "valid ids: \(idList)"))
            }
        }
        return issues
    }

    /// The phases a plan of this size must have. The CEO's prompt is written from the same list, so the two can't
    /// disagree (trial finding 15: they did, and every medium plan was rejected).
    public static func requiredPhases(_ size: GoalSize, ui: Bool) -> [Phase] {
        guard size != .small else { return [.build] }
        return ui
            ? [.think, .plan, .design, .build, .review, .test, .ship, .reflect]
            : [.think, .plan, .build, .review, .test, .ship, .reflect]
    }

    static func sizeIssues(_ plan: Plan) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        for (index, task) in plan.tasks.enumerated() where task.phase == .design && !plan.ui {
            issues.append(
                ValidationIssue(
                    path: "tasks[\(index)].phase", value: "\"design\"",
                    rule: "no Design phase when ui is false", example: #"set "ui": true, or remove the task"#))
        }
        let phases = Set(plan.tasks.map(\.phase))
        switch plan.size {
        case .small:
            for (index, task) in plan.tasks.enumerated() {
                if task.phase == .think || task.phase == .design || task.phase == .reflect {
                    issues.append(
                        ValidationIssue(
                            path: "tasks[\(index)].phase", value: "\"\(task.phase.rawValue)\"",
                            rule: "an S goal has no \(task.phase.rawValue.capitalized) phase",
                            example: "S goals run plan (plan-eng-review only), build, review, test, ship"))
                }
                if task.phase == .plan, task.skill != "plan-eng-review" {
                    issues.append(
                        ValidationIssue(
                            path: "tasks[\(index)].skill", value: task.skill.map { "\"\($0)\"" } ?? "none",
                            rule: "an S goal's Plan phase runs only plan-eng-review",
                            example: #""skill": "plan-eng-review""#))
                }
            }
            let builds = plan.tasks.filter { $0.phase == .build }.count
            if builds != 1 {
                issues.append(
                    ValidationIssue(
                        path: "tasks", value: "\(builds) build tasks",
                        rule: "an S goal has exactly one build task", example: "make it an M goal, or merge the tasks"))
            }
        case .medium, .large:
            for phase in requiredPhases(plan.size, ui: plan.ui) where !phases.contains(phase) {
                issues.append(
                    ValidationIssue(
                        path: "tasks", value: "no \(phase.rawValue) task",
                        rule: "an \(plan.size.rawValue) goal runs every phase\(plan.ui ? "" : " except Design")",
                        example: "add a \(phase.rawValue) task"))
            }
        }
        return issues
    }

}
