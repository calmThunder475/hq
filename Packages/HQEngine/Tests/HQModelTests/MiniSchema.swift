import Foundation

@testable import HQModel

/// The subset of JSON Schema that `plan.schema.json` uses, enough to check it against the Swift validator.
/// Reports JSON paths in the validator's notation (`tasks[0].id`, `$` for the root).
struct MiniSchema {
    let root: JSONValue

    func validate(_ value: JSONValue) -> [String] {
        var paths: [String] = []
        check(value, against: root, at: "$", into: &paths)
        return paths
    }

    private func child(_ path: String, _ key: String) -> String { path == "$" ? key : "\(path).\(key)" }

    private func resolve(_ schema: [String: JSONValue]) -> [String: JSONValue] {
        guard case .string(let ref)? = schema["$ref"], ref.hasPrefix("#/$defs/"),
            case .object(let rootObject) = root, case .object(let defs)? = rootObject["$defs"],
            case .object(let target)? = defs[String(ref.dropFirst("#/$defs/".count))]
        else { return schema }
        return target
    }

    private func check(_ value: JSONValue, against schemaValue: JSONValue, at path: String, into paths: inout [String])
    {
        guard case .object(let raw) = schemaValue else { return }
        let schema = resolve(raw)
        if case .string(let type)? = schema["type"], !matches(value, type) {
            paths.append(path)
            return
        }
        if case .array(let options)? = schema["enum"], !options.contains(value) {
            paths.append(path)
            return
        }
        switch value {
        case .string(let text):
            if case .number(let min)? = schema["minLength"], Double(text.count) < min { paths.append(path) }
            if case .string(let pattern)? = schema["pattern"],
                text.range(of: pattern, options: .regularExpression) == nil
            {
                paths.append(path)
            }
        case .array(let items):
            if case .number(let min)? = schema["minItems"], Double(items.count) < min {
                paths.append(path)
                return
            }
            if let itemSchema = schema["items"] {
                for (index, item) in items.enumerated() {
                    check(item, against: itemSchema, at: "\(path)[\(index)]", into: &paths)
                }
            }
        case .object(let fields):
            if case .number(let min)? = schema["minProperties"], Double(fields.count) < min {
                paths.append(path)
                return
            }
            if case .number(let max)? = schema["maxProperties"], Double(fields.count) > max {
                paths.append(path)
                return
            }
            var properties: [String: JSONValue] = [:]
            if case .object(let declared)? = schema["properties"] { properties = declared }
            if case .array(let required)? = schema["required"] {
                for case .string(let key) in required where fields[key] == nil { paths.append(child(path, key)) }
            }
            if case .bool(false)? = schema["additionalProperties"] {
                for key in fields.keys where properties[key] == nil { paths.append(child(path, key)) }
            }
            for (key, field) in fields {
                if let propertySchema = properties[key] {
                    check(field, against: propertySchema, at: child(path, key), into: &paths)
                }
            }
        default:
            break
        }
    }

    private func matches(_ value: JSONValue, _ type: String) -> Bool {
        switch (type, value) {
        case ("object", .object), ("array", .array), ("string", .string), ("boolean", .bool), ("number", .number),
            ("null", .null):
            true
        default: false
        }
    }
}
