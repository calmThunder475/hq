import Foundation

/// A front-matter value: a scalar or a list of scalars. Role cards use only this subset of YAML.
public enum FrontMatterValue: Sendable, Equatable {
    case scalar(String)
    case list([String])

    public var scalar: String? {
        if case .scalar(let value) = self { return value }
        return nil
    }

    public var list: [String]? {
        switch self {
        case .list(let items): items
        case .scalar(let value): value.isEmpty ? [] : nil
        }
    }

    var brief: String {
        switch self {
        case .scalar(let value): "\"\(value)\""
        case .list(let items): "[" + items.joined(separator: ", ") + "]"
        }
    }
}

/// Parses `key: value`, `key: [a, b]` and block lists (`key:` then `  - a` lines). `#` starts a comment.
public enum FrontMatter {
    public static func parse(_ text: String) -> Result<[String: FrontMatterValue], PlanIssues> {
        var values: [String: FrontMatterValue] = [:]
        var issues: [ValidationIssue] = []
        var currentListKey: String?
        for (number, rawLine) in text.components(separatedBy: "\n").enumerated() {
            let line = stripComment(rawLine)
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- "), let key = currentListKey {
                let item = unquote(String(trimmed.dropFirst(2)))
                if case .list(let items) = values[key] { values[key] = .list(items + [item]) }
                continue
            }
            guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" ") else {
                issues.append(
                    ValidationIssue(
                        path: "front matter line \(number + 1)", value: "\"\(trimmed)\"",
                        rule: "expected key: value", example: "department: engineering"))
                continue
            }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if values[key] != nil {
                issues.append(
                    ValidationIssue(
                        path: "front matter.\(key)", value: "repeated", rule: "each field once",
                        example: "\(key): ..."))
            }
            if value.isEmpty {
                values[key] = .list([])
                currentListKey = key
            } else if value.hasPrefix("["), value.hasSuffix("]") {
                let inner = value.dropFirst().dropLast()
                values[key] = .list(
                    inner.split(separator: ",").map { unquote($0.trimmingCharacters(in: .whitespaces)) }
                        .filter { !$0.isEmpty })
                currentListKey = nil
            } else {
                values[key] = .scalar(unquote(value))
                currentListKey = nil
            }
        }
        return issues.isEmpty ? .success(values) : .failure(PlanIssues(issues))
    }

    static func stripComment(_ line: String) -> String {
        var inQuote: Character?
        for (offset, char) in line.enumerated() {
            if char == "\"" || char == "'" { inQuote = inQuote == char ? nil : (inQuote ?? char) }
            if char == "#", inQuote == nil,
                offset == 0 || line[line.index(line.startIndex, offsetBy: offset - 1)] == " "
            {
                return String(line.prefix(offset))
            }
        }
        return line
    }

    static func unquote(_ value: String) -> String {
        if value.count >= 2, let first = value.first, first == value.last, first == "\"" || first == "'" {
            return String(value.dropFirst().dropLast())
        }
        return value
    }
}
