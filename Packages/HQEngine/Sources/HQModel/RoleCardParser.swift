import Foundation

/// What a role card is checked against when it loads.
public struct RoleCardContext: Sendable {
    /// Every role slug in the company; `lead` must name one. `nil` skips the check (one card on its own).
    public var knownRoles: Set<String>?
    /// Brains the owner has enabled; only Claude Code before 🛑 gate 4.
    public var enabledBrains: Set<Brain>

    public init(knownRoles: Set<String>? = nil, enabledBrains: Set<Brain> = [.claudeCode]) {
        self.knownRoles = knownRoles
        self.enabledBrains = enabledBrains
    }
}

/// Parses and validates role cards. Errors are reported per field (`front matter.department`, `body.Job`) in
/// the same `<path>: <value>: <rule>; <example>` form as plan errors.
public enum RoleCardParser {
    static let fields: Set<String> = [
        "role", "name", "department", "permissions", "lead", "brain", "model", "accessory", "tools", "skills",
        "phases",
    ]
    static let requiredFields = [
        "role", "name", "department", "permissions", "lead", "brain", "model", "accessory", "phases",
    ]
    static let knownTools: Set<String> = Permission.allCases.reduce(into: []) { $0.formUnion($1.tools) }

    public static func parse(_ text: String, context: RoleCardContext = RoleCardContext()) -> Result<
        RoleCard, PlanIssues
    > {
        guard let (frontMatter, body) = split(text) else {
            return .failure(
                PlanIssues([
                    ValidationIssue(
                        path: "front matter", value: "missing", rule: "a card starts with --- front matter ---",
                        example: "---\nrole: backend-developer\n...\n---")
                ]))
        }
        var issues: [ValidationIssue] = []
        let values: [String: FrontMatterValue]
        switch FrontMatter.parse(frontMatter) {
        case .success(let parsed): values = parsed
        case .failure(let failure): return .failure(failure)
        }
        for key in values.keys.sorted() where !fields.contains(key) {
            issues.append(
                issue(
                    key, values[key]?.brief ?? "", "unknown field",
                    "allowed: " + fields.sorted().joined(separator: ", ")))
        }
        for key in requiredFields where values[key] == nil {
            issues.append(issue(key, "missing", "required field", example(key)))
        }
        let card = build(values, body: body, context: context, issues: &issues)
        issues += bodyIssues(body)
        if let card, issues.isEmpty { return .success(card) }
        return .failure(PlanIssues(issues))
    }

    // One linear check per field; splitting it would scatter the field rules.
    // swiftlint:disable:next function_body_length cyclomatic_complexity
    static func build(
        _ values: [String: FrontMatterValue], body: String, context: RoleCardContext, issues: inout [ValidationIssue]
    ) -> RoleCard? {
        let slugPattern = "^[a-z0-9][a-z0-9-]{0,47}$"
        let role = values["role"]?.scalar ?? ""
        if values["role"] != nil, role.range(of: slugPattern, options: .regularExpression) == nil {
            issues.append(issue("role", values["role"]?.brief ?? "", "a lowercase slug", example("role")))
        }
        let name = values["name"]?.scalar ?? ""
        if values["name"] != nil, name.isEmpty {
            issues.append(issue("name", "\"\"", "must not be empty", example("name")))
        }
        let department = values["department"]?.scalar.flatMap(Department.init(rawValue:))
        if values["department"] != nil, department == nil {
            issues.append(
                issue(
                    "department", values["department"]?.brief ?? "", "unknown department",
                    "one of " + Department.allCases.map(\.rawValue).joined(separator: ", ")))
        }
        let letters = values["permissions"]?.list ?? []
        let permissions = Set(letters.compactMap(Permission.init(rawValue:)))
        if values["permissions"] != nil, letters.isEmpty || permissions.count != Set(letters).count {
            issues.append(
                issue(
                    "permissions", values["permissions"]?.brief ?? "", "a list of R, D, W, T, Web",
                    "permissions: [W, T]"))
        }
        let lead = values["lead"]?.scalar ?? ""
        if values["lead"] != nil, let known = context.knownRoles, !known.contains(lead) {
            issues.append(issue("lead", "\"\(lead)\"", "not a role in the company", "lead: tech-lead"))
        }
        let brain = values["brain"]?.scalar.flatMap(Brain.init(rawValue:))
        if values["brain"] != nil {
            if let brain, !context.enabledBrains.contains(brain) {
                issues.append(
                    issue(
                        "brain", "\"\(brain.rawValue)\"", "not set on a card (choose the brain in the Staff window)",
                        "brain: claude-code"))
            } else if brain == nil {
                issues.append(issue("brain", values["brain"]?.brief ?? "", "unknown brain", "brain: claude-code"))
            }
        }
        let model = values["model"]?.scalar ?? ""
        let accessory = values["accessory"]?.scalar ?? ""
        for (key, value) in [("model", model), ("accessory", accessory)] where values[key] != nil && value.isEmpty {
            issues.append(issue(key, "\"\"", "must not be empty", example(key)))
        }
        let permitted = permissions.reduce(into: Set<String>()) { $0.formUnion($1.tools) }
        let tools = values["tools"].map { Set($0.list ?? []) } ?? permitted
        if values["tools"] != nil {
            let extra = tools.subtracting(permitted).sorted()
            if !extra.isEmpty {
                issues.append(
                    issue(
                        "tools", extra.joined(separator: ", "), "beyond what the permissions allow",
                        "allowed by \(letters.joined(separator: ", ")): " + permitted.sorted().joined(separator: ", ")))
            }
        }
        let phaseNames = values["phases"]?.list ?? []
        let phases = phaseNames.compactMap(Phase.init(rawValue:))
        if values["phases"] != nil, phases.isEmpty || phases.count != phaseNames.count {
            issues.append(
                issue(
                    "phases", values["phases"]?.brief ?? "", "a list of phases",
                    "phases: [build]; one of " + Phase.allCases.map(\.rawValue).joined(separator: ", ")))
        }
        guard let department, let brain, !permissions.isEmpty, !phases.isEmpty else { return nil }
        return RoleCard(
            role: role, name: name, department: department, permissions: permissions, lead: lead, brain: brain,
            model: model, accessory: accessory, tools: tools, skills: values["skills"]?.list ?? [], phases: phases,
            body: body)
    }

    static func bodyIssues(_ body: String) -> [ValidationIssue] {
        let headings = Set(
            body.split(separator: "\n").filter { $0.hasPrefix("## ") }.map {
                $0.dropFirst(3).trimmingCharacters(in: .whitespaces)
            })
        return RoleCard.requiredSections.filter { !headings.contains($0) }.map {
            ValidationIssue(path: "body.\($0)", value: "missing", rule: "required section", example: "## \($0)")
        }
    }

    static func split(_ text: String) -> (String, String)? {
        let lines = text.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
            let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" })
        else { return nil }
        let frontMatter = lines[1..<end].joined(separator: "\n")
        let body = lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (frontMatter, body)
    }

    static func issue(_ field: String, _ value: String, _ rule: String, _ example: String) -> ValidationIssue {
        ValidationIssue(path: "front matter.\(field)", value: value, rule: rule, example: example)
    }

    static func example(_ key: String) -> String {
        switch key {
        case "role": "role: backend-developer"
        case "name": "name: Backend developer"
        case "department": "department: engineering"
        case "permissions": "permissions: [W, T]"
        case "lead": "lead: tech-lead"
        case "brain": "brain: claude-code"
        case "model": "model: sonnet"
        case "accessory": "accessory: headphones"
        case "phases": "phases: [build]"
        default: "see role-card.schema.json"
        }
    }
}
