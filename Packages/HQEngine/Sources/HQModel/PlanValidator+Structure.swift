import Foundation

extension PlanValidator {
    // MARK: Structure (mirrored by plan.schema.json)

    static func structuralIssues(_ tree: JSONValue) -> [ValidationIssue] {
        guard case .object(let root) = tree else {
            return [issue("$", tree, "the plan must be a JSON object", #"{"size": "S", "ui": false, "tasks": []}"#)]
        }
        var issues = unknownKeys(root, allowed: topLevelKeys, at: "$")
        switch root["size"] {
        case .string(let value) where GoalSize(rawValue: value) != nil: break
        case let other: issues.append(issue("size", other, "must be one of S, M, L", #""size": "M""#))
        }
        switch root["ui"] {
        case .bool: break
        case let other: issues.append(issue("ui", other, "must be true or false", #""ui": false"#))
        }
        issues += flagIssues(root["touches_sensitive"])
        issues += wordIssues(root, "after_goal", "must be a goal's id or \"none\"", #""after_goal": "none""#)
        issues += wordIssues(root, "understood", "must be a sentence or two", #""understood": "2 tests fail.""#)
        switch root["tasks"] {
        case .array(let tasks) where !tasks.isEmpty:
            for (index, task) in tasks.enumerated() {
                issues += taskIssues(task, at: "tasks[\(index)]")
            }
        case .array:
            issues.append(
                ValidationIssue(
                    path: "tasks", value: "[]", rule: "a plan needs at least one task",
                    example: #""tasks": [{"id": "t1", ...}]"#))
        case let other:
            issues.append(issue("tasks", other, "must be an array of tasks", #""tasks": [{"id": "t1", ...}]"#))
        }
        return issues
    }

    /// A field that may be left out, but not empty.
    static func wordIssues(
        _ root: [String: JSONValue], _ key: String, _ rule: String, _ example: String
    ) -> [ValidationIssue] {
        guard let value = root[key], value.stringValue?.isEmpty != false else { return [] }
        return [issue(key, value, rule, example)]
    }

    /// `touches_sensitive` may be left out, which means false.
    static func flagIssues(_ value: JSONValue?) -> [ValidationIssue] {
        switch value {
        case nil, .bool: []
        case let other: [issue("touches_sensitive", other, "must be true or false", #""touches_sensitive": false"#)]
        }
    }

    static func taskIssues(_ value: JSONValue, at path: String) -> [ValidationIssue] {
        guard case .object(let task) = value else {
            return [
                issue(path, value, "each task must be an object", #"{"id": "t1", "role": "backend-developer", ...}"#)
            ]
        }
        var issues = unknownKeys(task, allowed: taskKeys, at: path)
        for key in requiredTaskKeys where task[key] == nil {
            issues.append(
                ValidationIssue(
                    path: "\(path).\(key)", value: "missing", rule: "required field",
                    example: example(forTaskKey: key)))
        }
        issues += fieldIssues(task, at: path)
        if let field = task["done_when"] { issues += doneWhenIssues(field, at: "\(path).done_when") }
        return issues
    }

    /// Type and format checks for each task field that is present.
    static func fieldIssues(_ task: [String: JSONValue], at path: String) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if let id = task["id"], !isValidID(id) {
            issues.append(issue("\(path).id", id, "lowercase letters, digits and dashes, at most 32", #""id": "t1""#))
        }
        for key in ["role", "title", "instructions"] {
            if let field = task[key], !isNonEmptyString(field) {
                issues.append(issue("\(path).\(key)", field, "must be a non-empty string", example(forTaskKey: key)))
            }
        }
        if let field = task["depends_on"] { issues += stringArrayIssues(field, at: "\(path).depends_on") }
        if let field = task["touches"] { issues += stringArrayIssues(field, at: "\(path).touches") }
        if let field = task["size"], !isEnum(field, GoalSize.allCases.map(\.rawValue)) {
            issues.append(issue("\(path).size", field, "must be one of S, M, L", #""size": "S""#))
        }
        if let field = task["phase"], !isEnum(field, Phase.allCases.map(\.rawValue)) {
            issues.append(
                issue(
                    "\(path).phase", field,
                    "must be one of " + Phase.allCases.map(\.rawValue).joined(separator: ", "), #""phase": "build""#))
        }
        if let field = task["skill"], !isNonEmptyString(field) {
            issues.append(
                issue(
                    "\(path).skill", field, "must be a non-empty string when present",
                    #""skill": "review""#))
        }
        return issues
    }

    static func doneWhenIssues(_ value: JSONValue, at path: String) -> [ValidationIssue] {
        guard case .array(let items) = value, !items.isEmpty else {
            return [issue(path, value, "needs at least one checkable item", #"[{"command": "swift test"}]"#)]
        }
        var issues: [ValidationIssue] = []
        for (index, item) in items.enumerated() {
            let itemPath = "\(path)[\(index)]"
            guard case .object(let fields) = item, fields.count == 1, let (key, field) = fields.first,
                doneWhenKeys.contains(key)
            else {
                issues.append(
                    issue(
                        itemPath, item, "name exactly one of command, file or review",
                        #"{"file": "README.md"}"#))
                continue
            }
            if !isNonEmptyString(field) {
                issues.append(
                    issue("\(itemPath).\(key)", field, "must be a non-empty string", #"{"command": "npm test"}"#))
            }
        }
        return issues
    }

    // MARK: Helpers

    static func issue(_ path: String, _ value: JSONValue?, _ rule: String, _ example: String) -> ValidationIssue {
        ValidationIssue(path: path, value: value?.brief ?? "missing", rule: rule, example: example)
    }

    static func unknownKeys(_ object: [String: JSONValue], allowed: Set<String>, at path: String) -> [ValidationIssue] {
        object.keys.sorted().filter { !allowed.contains($0) }.map { key in
            ValidationIssue(
                path: path == "$" ? key : "\(path).\(key)", value: object[key]?.brief ?? "", rule: "unknown field",
                example: "allowed: " + allowed.sorted().joined(separator: ", "))
        }
    }

    static func stringArrayIssues(_ value: JSONValue, at path: String) -> [ValidationIssue] {
        guard case .array(let items) = value else {
            return [issue(path, value, "must be an array of strings", "[]")]
        }
        return items.enumerated().compactMap { index, item in
            isNonEmptyString(item) ? nil : issue("\(path)[\(index)]", item, "must be a non-empty string", #""t1""#)
        }
    }

    static func isNonEmptyString(_ value: JSONValue) -> Bool {
        if case .string(let text) = value { return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return false
    }

    static func isEnum(_ value: JSONValue, _ allowed: [String]) -> Bool {
        if case .string(let text) = value { return allowed.contains(text) }
        return false
    }

    static func isValidID(_ value: JSONValue) -> Bool {
        guard case .string(let text) = value, (1...32).contains(text.count), let first = text.first else {
            return false
        }
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        return first != "-" && text.allSatisfy { allowed.contains($0) }
    }

    static func example(forTaskKey key: String) -> String {
        switch key {
        case "id": #""id": "t1""#
        case "role": #""role": "backend-developer""#
        case "title": #""title": "Add the export endpoint""#
        case "instructions": #""instructions": "What to do and why""#
        case "depends_on": #""depends_on": []"#
        case "done_when": #""done_when": [{"command": "swift test"}]"#
        case "size": #""size": "S""#
        case "phase": #""phase": "build""#
        case "touches": #""touches": ["Sources/Export/**"]"#
        default: "see plan.schema.json"
        }
    }
}
