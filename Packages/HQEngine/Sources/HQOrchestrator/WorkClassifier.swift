import Foundation
import HQAdapters
import HQModel

/// Names a run's kind of work from its phase, role, size, risk and diff (owner change 7, "What the router weighs").
enum WorkClassifier {
    /// A diff past either limit gets a Large review.
    static let largeDiffLines = 300
    static let largeDiffFiles = 10

    static func work(
        _ task: PlanTask, purpose: RunPurpose, goalSize: GoalSize, realProject: Bool, diff: (files: Int, lines: Int)?
    ) -> Work {
        let words = ([task.title, task.instructions] + task.touches).joined(separator: "\n").lowercased()
        let risky = realProject || isRisky(words)
        let kind: WorkKind =
            switch purpose {
            case .review: review(task, risky: risky, realProject: realProject, diff: diff)
            case .qa: .tests
            case .plan: goalSize == .small ? .smallPlanning : .largePlanning
            case .meeting: .meetingPosition
            case .work: own(task, goalSize: goalSize, risky: risky)
            case .canary: .chore
            case .training: .training
            }
        return Work(kind: kind, size: task.size, risky: risky)
    }

    private static func review(
        _ task: PlanTask, risky: Bool, realProject: Bool, diff: (files: Int, lines: Int)?
    ) -> WorkKind {
        if isSecurity(task) { return .securityReview }
        if task.phase == .review, realProject { return .finalReview }
        let large = diff.map { $0.lines > largeDiffLines || $0.files > largeDiffFiles } ?? (task.size == .large)
        return risky || large ? .riskyReview : .review
    }

    private static func own(_ task: PlanTask, goalSize: GoalSize, risky: Bool) -> WorkKind {
        if isSecurity(task) { return .securityReview }
        switch task.phase {
        case .plan where goalSize == .small: return .smallPlanning
        // Locking a technical approach is architecture; a Product manager's page outline is writing (finding 23).
        case .plan where task.role == "tech-lead" || task.role.hasSuffix("developer"): return .architecture
        case .ship: return .chore
        case .reflect: return .writing
        case .design: return .other
        case .review, .test: return .tests
        case .think, .plan, .build: break
        }
        return hands(task, risky: risky)
    }

    /// Think and build work: by title, role and the files it declares.
    private static func hands(_ task: PlanTask, risky: Bool) -> WorkKind {
        let title = task.title.lowercased()
        if task.size == .small, !risky, matches(title, chores) { return .chore }
        if task.role.contains("research") { return .research }
        if task.role.contains("data") { return .data }
        if task.role == "intern" { return .other }
        let documents = !task.touches.isEmpty && task.touches.allSatisfy { $0.hasSuffix(".md") || $0.hasSuffix(".txt") }
        if task.role.contains("writer") || task.phase == .think || documents { return .writing }
        return task.role == "qa-engineer" || matches(title, "tests?\\b") ? .tests : .code
    }

    static let chores =
        "^(re)?(name|format|move|copy|collect|gather|tidy|sort|clean up|file|list)\\b"
    static let risks =
        "\\b(security|secur(e|ing)|auth\\w*|passwords?|credentials?|secrets?|tokens?|encrypt\\w*|payments?|"
        + "invoices?|billing|legal|contracts?|licen[cs]\\w*|privacy|gdpr|personal data|medical|tax(es)?|bank\\w*)\\b"

    static func isRisky(_ text: String) -> Bool { matches(text, risks) }

    private static func isSecurity(_ task: PlanTask) -> Bool {
        task.role == "security-engineer" || matches(task.title.lowercased(), "\\bsecurity (review|audit|check)")
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// A first guess before there is a plan: a real project, a long brief or a list of parts is planned on Large.
    /// When a small guess comes back as an M or L plan, the CEO plans again on Large.
    static func planning(prompt: String, realProject: Bool) -> Work {
        let items = prompt.split(separator: "\n").filter {
            $0.trimmingCharacters(in: .whitespaces).range(of: "^([-*•]|\\d+[.)])\\s", options: .regularExpression)
                != nil
        }
        let small = !realProject && prompt.count <= 400 && items.count < 3
        return Work(
            kind: small ? .smallPlanning : .largePlanning, size: small ? .small : .medium,
            risky: realProject || isRisky(prompt.lowercased()))
    }
}
