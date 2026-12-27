import Foundation
import HQModel

/// The prompts HQ sends each kind of run. M4 replaces the CEO's with the full planning brief.
enum Prompts {
    static let questionRule = """
        If you need the owner to decide something, stop and end your turn with a fenced ```hq-question block: \
        {"question": "...", "options": [{"label": "A", "detail": "..."}], "recommended": "A", \
        "kind": "product|technical|access"}. \
        Never offer an option that changes HQ's settings, your permissions or your sandbox: HQ takes such \
        options off the card. Git is HQ's job (branches, commits, merging finished tasks), never a question; if \
        files you need are missing, say which in your hand-back.
        """

    static let beyondRule = """
        If you honestly can't finish the task, don't guess: end your turn with a fenced ```hq-beyond block: \
        {"reason": "what stops you, in one line", "cause": "hard|permissions|inputs", "suggestion": "what would fix \
        it, in one line"}. "hard": you tried and a more capable model might manage; HQ moves the task to one and you \
        carry on. "permissions": your role may not do something it needs, such as using the web or saving a file. \
        "inputs": something you were to work from isn't there. For those two the CEO changes the plan.
        """

    static let lessonsRule = """
        If you learned something a later task would need (how this project builds or tests, a pitfall, a \
        convention), add a fenced ```hq-lessons block: {"mine": ["for your own notes"], "workspace": ["for \
        everyone working in this project"]}. Keep each lesson to one line, and never include secrets.
        """

    static let verdictRule = """
        End your reply with a fenced ```hq-verdict block: {"verdict": "pass" or "fail", "notes": "what to fix"}.
        """

    /// The plan schema, spelled out with its exact values (decision 144); M4's planning brief replaces it.
    static func planSchema(roles: [String]) -> String {
        """
        Reply with one ```json block holding one object:
        {"size": "S" | "M" | "L", "ui": true | false, "touches_sensitive": true | false, "tasks": [task, ...]}
        Each task: {"id": "t1", "role": one of \(roles.joined(separator: ", ")), "title": "...", \
        "instructions": "...", "depends_on": ["t0"], "done_when": [{"file": "path"} | {"command": "a shell \
        command that exits 0"} | {"review": "what the reviewer confirms"}], "size": "S" | "M" | "L", \
        "phase": one of \(Phase.allCases.map(\.rawValue).joined(separator: ", ")), "touches": ["paths/**"]}
        Use the letters S, M and L for sizes, never words. A small goal is one build task, then a review task \
        and a test task that depend on it.
        """
    }

    static func plan(goal: String, title: String, reask: String?, roles: [String] = []) -> String {
        var text = """
            You are HQ's CEO. Plan this goal for your team.
            Goal: \(title)
            \(goal)

            \(planSchema(roles: roles))
            """
        if let reask { text += "\n\n" + reask }
        return text
    }

    static func work(_ task: PlanTask, goal: String, notes: String?, routed: Bool = false) -> String {
        var text = """
            Goal: \(goal)
            Your task (\(task.id), \(task.phase.rawValue)): \(task.title)
            \(task.instructions)
            Done when: \(task.doneWhen.map { "\($0.kind) \($0.value)" }.joined(separator: "; "))
            Work only in this folder. HQ commits your changes when you hand back: don't run git add, git \
            commit or git push.
            """
        if let notes { text += "\n\nThe last review sent this back:\n\(notes)" }
        let rules = [questionRule, routed ? beyondRule : nil, lessonsRule].compactMap { $0 }
        return ([text] + rules).joined(separator: "\n\n")
    }

    static func review(_ task: PlanTask, goal: String, notes: String?) -> String {
        var text = """
            Goal: \(goal)
            Review task \(task.id), "\(task.title)", on this branch against its instructions:
            \(task.instructions)
            """
        if let notes { text += "\nHQ noticed: \(notes)" }
        return text + "\n\n" + verdictRule
    }

    static func qa(_ task: PlanTask, goal: String) -> String {
        let own = task.phase == .test ? "\nThe task's instructions:\n\(task.instructions)" : ""
        return """
            Goal: \(goal)
            Check task \(task.id), "\(task.title)", against every done_when item: \
            \(task.doneWhen.map { "\($0.kind) \($0.value)" }.joined(separator: "; ")).\(own)
            Run the checks; don't change the code.

            \(verdictRule)
            """
    }
}
