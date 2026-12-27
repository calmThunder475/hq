import Foundation

/// A plan may not set a task up to fail (trial finding 18): its role must be able to write what the task makes and
/// to use the web when the task needs it, and a task must wait for the documents it reads.
extension PlanValidator {
    public static func permissionIssues(_ plan: Plan, context: PlanContext) -> [ValidationIssue] {
        plan.tasks.enumerated().flatMap { index, task -> [ValidationIssue] in
            let path = "tasks[\(index)]"
            var issues = inputIssues(task, at: path, plan: plan)
            guard let permissions = context.rolePermissions[task.role] else { return issues }
            if let output = unwritable(task, permissions, plan: plan) {
                issues.append(
                    ValidationIssue(
                        path: "\(path).role", value: "\"\(task.role)\" with \"\(output)\"",
                        rule: "this role can't write that file, so the task can't be done",
                        example: "give it to a role with D or W (in review and test only D writes), or make it a "
                            + "review point answered in the hand-back"))
            }
            if let sentence = webNeed(task), !permissions.contains(.web) {
                let able = context.rolePermissions.filter { $0.value.contains(.web) }.keys.sorted()
                issues.append(
                    ValidationIssue(
                        path: "\(path).role", value: "\"\(task.role)\" with \"\(sentence.prefix(80))\"",
                        rule: "this role has no web access, so the task can't be done",
                        example: able.isEmpty
                            ? "nobody has the web here: have it work from what is at hand and say what it couldn't "
                                + "look up"
                            : "give the research to \(able.joined(separator: ", ")) in its own task, and have this one "
                                + "depend on it and use its notes"))
            }
            return issues
        }
    }

    /// The first file the task must make that its role has no way to write.
    static func unwritable(_ task: PlanTask, _ permissions: Set<Permission>, plan: Plan) -> String? {
        let before = ancestors(of: task.id, in: plan)
        let given = plan.tasks.filter { before.contains($0.id) }
        let files = task.doneWhen.compactMap { if case .file(let file) = $0 { file } else { nil } }
            .filter { file in !given.contains { makes($0, file) } }
        if task.phase == .review || task.phase == .test {
            // These runs never change the code; a file they check may be someone else's, but a document is theirs.
            return permissions.contains(.documents) ? nil : files.first { $0.hasPrefix("docs/") }
        }
        guard permissions.isDisjoint(with: [.documents, .worktree]) else { return nil }
        return (files + task.touches).first
    }

    /// Documents the task reads that another task makes, without waiting for that task.
    static func inputIssues(_ task: PlanTask, at path: String, plan: Plan) -> [ValidationIssue] {
        let before = ancestors(of: task.id, in: plan)
        var issues: [ValidationIssue] = []
        for document in documents(in: task.instructions) where !makes(task, document) {
            let makers = plan.tasks.filter { $0.id != task.id && makes($0, document) }.map(\.id)
            guard let maker = makers.first, before.isDisjoint(with: makers),
                !makers.contains(where: { ancestors(of: $0, in: plan).contains(task.id) })
            else { continue }
            issues.append(
                ValidationIssue(
                    path: "\(path).depends_on", value: "reads \"\(document)\"",
                    rule: "it needs a document that \(maker) writes, but doesn't wait for \(maker)",
                    example: "add \"\(maker)\" to depends_on"))
        }
        return issues
    }

    /// Every task that must finish before this one, through any number of steps.
    public static func ancestors(of id: String, in plan: Plan) -> Set<String> {
        let needs = Dictionary(plan.tasks.map { ($0.id, $0.dependsOn) }, uniquingKeysWith: { first, _ in first })
        var found: Set<String> = []
        var queue = needs[id] ?? []
        while let next = queue.popLast() {
            if found.insert(next).inserted { queue += needs[next] ?? [] }
        }
        return found
    }

    static func makes(_ task: PlanTask, _ file: String) -> Bool {
        task.touches.contains(file) || task.doneWhen.contains(.file(file))
    }

    public static func documents(in text: String) -> [String] {
        var seen: Set<String> = []
        return matches("docs/[A-Za-z0-9_./-]*[A-Za-z0-9_-]\\.[A-Za-z0-9]+", in: text).filter {
            seen.insert($0).inserted
        }
    }

    // MARK: The web

    static let webWords =
        "\\b(search|browse|look (it |them )?up|check|research|find)\\b.{0,60}\\b(the web|the internet|online)\\b"
        + "|\\bweb ?search|\\bweb research\\b|\\blive (source )?(web ?)?pages?\\b"
        + "|\\bopen (each|every|the) .{0,30}\\b(links?|linked page|source pages?|urls?|web ?sites?|web ?pages?)\\b"
    static let webTitles = "^(web research|research|fact-check|fact check)\\b"
    static let ownCode = "\\b(code|codebase|repo|repository|branch|worktree)\\b"
    static let negated = "\\b(don'?t|do not|never|no need|without|instead of|rather than)\\b"

    /// The sentence that needs the web, if one does. Best effort, on the words a plan uses.
    public static func webNeed(_ task: PlanTask) -> String? {
        let title = task.title.lowercased()
        if contains(webTitles, title), !contains(ownCode, title) { return task.title }
        return task.instructions.components(separatedBy: CharacterSet(charactersIn: ".!?;\n")).first { sentence in
            let words = sentence.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            return contains(webWords, words) && !contains(negated, words)
        }?.trimmingCharacters(in: .whitespaces)
    }

    static func contains(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }
}
