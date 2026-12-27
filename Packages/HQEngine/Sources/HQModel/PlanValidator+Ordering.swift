import Foundation

extension PlanValidator {
    // MARK: Ordering

    /// Depth-first search; returns the ids along the first cycle found, starting and ending with the same id.
    static func findCycle(_ plan: Plan) -> [String]? {
        let deps = Dictionary(plan.tasks.map { ($0.id, $0.dependsOn) }, uniquingKeysWith: { first, _ in first })
        var state: [String: Int] = [:]  // 1 visiting, 2 done
        var stack: [String] = []
        func visit(_ id: String) -> [String]? {
            if state[id] == 2 { return nil }
            if state[id] == 1 {
                guard let start = stack.firstIndex(of: id) else { return [id, id] }
                return Array(stack[start...]) + [id]
            }
            state[id] = 1
            stack.append(id)
            for dep in deps[id] ?? [] where deps[dep] != nil {
                if let cycle = visit(dep) { return cycle }
            }
            stack.removeLast()
            state[id] = 2
            return nil
        }
        for task in plan.tasks {
            if let cycle = visit(task.id) { return cycle }
        }
        return nil
    }

    /// Adds "runs after" edges between tasks whose `touches` overlap (or are unknown) when neither already
    /// precedes the other, in plan order, so two tasks never write the same paths at once.
    static func serialisation(_ plan: Plan) -> [String: [String]] {
        var preds = Dictionary(plan.tasks.map { ($0.id, Set($0.dependsOn)) }, uniquingKeysWith: { first, _ in first })
        var added: [String: [String]] = [:]
        func precedes(_ earlier: String, _ later: String) -> Bool {
            var queue = Array(preds[later] ?? [])
            var seen: Set<String> = []
            while let next = queue.popLast() {
                if next == earlier { return true }
                if seen.insert(next).inserted { queue += preds[next] ?? [] }
            }
            return false
        }
        let tasks = plan.tasks
        for later in tasks.indices {
            for earlier in tasks.indices where earlier < later {
                let first = tasks[earlier]
                let second = tasks[later]
                guard touchesOverlap(first.touches, second.touches) else { continue }
                if precedes(first.id, second.id) || precedes(second.id, first.id) { continue }
                preds[second.id, default: []].insert(first.id)
                added[second.id, default: []].append(first.id)
            }
        }
        return added
    }

    /// Conservative overlap: compare the literal prefix of each glob (up to its first wildcard). An empty list
    /// means "unknown" and overlaps everything.
    public static func touchesOverlap(_ lhs: [String], _ rhs: [String]) -> Bool {
        if lhs.isEmpty || rhs.isEmpty { return true }
        let left = lhs.map(literalPrefix)
        let right = rhs.map(literalPrefix)
        return left.contains { first in right.contains { first.hasPrefix($0) || $0.hasPrefix(first) } }
    }

    public static func literalPrefix(_ glob: String) -> String {
        var trimmed = glob
        while trimmed.hasPrefix("./") { trimmed.removeFirst(2) }
        let end = trimmed.firstIndex { "*?[{".contains($0) } ?? trimmed.endIndex
        return String(trimmed[..<end])
    }

}
