import Foundation
import HQAdapters
import HQModel

/// The CEO's prompts (M4): the planning brief, re-planning a failed task, an employee's question, and a
/// colleague's quick answer. Each asks for one fenced block HQ reads; the CEO never writes HQ's files.
extension Prompts {
    /// One line per hired role: what the role is for and what it may do, from its card when it has one.
    static func staffList(_ roles: [String], staff: StaffLibrary) -> String {
        roles.map { role in
            guard let card = staff.cards[role] else { return "- \(role)" }
            let job =
                card.body.components(separatedBy: "## Job").dropFirst().first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: "\n\n").first?
                .replacingOccurrences(of: "\n", with: " ") ?? ""
            let letters = card.permissions.map(\.rawValue).sorted().joined(separator: ", ")
            let phases = card.phases.map(\.rawValue).joined(separator: ", ")
            return "- \(role) (\(card.name); \(letters); phases: \(phases)): \(job)"
        }.joined(separator: "\n")
    }

    /// The planning brief: the goal, the staff, the phase rules by size, and the schema.
    static func ceoPlan(goal: String, title: String, reask: String?, roles: [String], staff: StaffLibrary) -> String {
        let phases = PlanValidator.requiredPhases(.medium, ui: false).map(\.rawValue).joined(separator: ", ")
        var text = """
            You are HQ's CEO. Turn the owner's goal into the smallest plan your team can finish and HQ can check.

            Goal: \(title)
            \(goal)

            Your staff (use only these roles):
            \(staffList(roles, staff: staff))

            How to plan:
            - Decide the size first. S: one build task and a few files; it skips Think and Design. M: several \
            tasks, with at least one task in each of these phases: \(phases); plus design only when there's a user \
            interface. L: the same phases. HQ rejects an M or \
            L plan with any of them missing, however short that phase's task is.
            - Phases, in order: think (Product manager), plan (Tech lead locks the approach), design (UI/UX or \
            Brand designer), build (developers, writers, the Intern, or the role's own work), review (Tech lead; \
            for non-technical work a second employee from the same department), test (QA engineer checks every \
            done_when item; the Market researcher fact-checks claims and numbers; the Security engineer joins when \
            the goal touches secrets, sign-in or personal data, and `touches_sensitive` is then true), ship and \
            reflect (you).
            - Every task has a role from the list, a short title, instructions a new employee could follow, \
            `depends_on` with only what it truly needs, `touches` naming the files or folders it may change, and \
            `done_when` items HQ can check: a file that must exist, a shell command that must exit 0 in the \
            worktree (the project's own tests or build), or a point the reviewer confirms.
            - Who may change what: only roles with W change files in the repo. Roles with D but not W write \
            documents only, under `docs/` (outside the branch), so their `touches` and `file` items start with \
            `docs/`. Roles with only R read and comment. Give repo files to a role with W. In review and test, only \
            roles with D can leave a document; other reviewers answer in their hand-back.
            - Only roles with Web can look anything up. When a page needs facts, give the research to one of them \
            in its own task that saves its findings and sources under `docs/`, and have the writer's task depend on \
            it and write only from those notes. HQ hands each task the documents and notes of the tasks it depends \
            on, and rejects a plan that gives a task to a role that can't do it.
            - Build tasks that run at the same time must not touch the same files.
            - Small choices of wording, approach and scope are yours: make them, and say which in the task's \
            instructions. Never drop something the owner asked for. A choice whose options differ a lot goes in a \
            task's instructions as a question with an hq-question block.
            - Nothing leaves the office: no task may push, open pull requests, deploy, send messages, post or buy \
            anything. Those become drafts.

            \(planSchema(roles: roles))
            """
        if let reask { text += "\n\n" + reask }
        return text
    }

    static let routeBlock = """
        End your reply with one fenced ```hq-route block, one of:
        {"route": "answer", "answer": "your answer", "why": "one sentence", "rule": "what settles it"}
        {"route": "colleague", "role": "the role to ask", "why": "one sentence"}
        {"route": "owner", "recommended": "what you'd choose, in the words of one of the options if there are any", \
        "why": "one sentence"}
        """

    /// What the CEO may not decide, for its prompts. HQ checks its answers for these too.
    static let ownersCalls = """
        money; anything leaving the office (messages, posts, pushes, deploys); the owner's main branch; what can't be \
        undone; secrets, sign-ins and permissions; work outside the workspace; the owner's projects (adding one, \
        its access, merging into it) and any file HQ left out of a copy; unclear licences; HQ's own rules
        """

    // swiftlint:disable function_parameter_count
    /// An employee asked something: the CEO answers it, passes it to a colleague, or recommends an answer to the owner.
    static func route(
        _ question: Card, from role: String, task: PlanTask, goal: String, roles: [String], mayDecide: Bool,
        ownerWantsToHear: [String]
    ) -> String {
        let options = question.options.map { "- \($0.label)\($0.detail.map { ": \($0)" } ?? "")" }
        var text = """
            You are HQ's CEO. The \(role) working on task \(task.id), "\(task.title)", asked:
            \(question.text)
            \(options.isEmpty ? "" : "Its options:\n" + options.joined(separator: "\n"))
            \(question.recommended.map { "It recommends: \($0)" } ?? "")

            Goal: \(goal)
            Colleagues who could answer: \(roles.filter { $0 != role && $0 != "ceo" }.joined(separator: ", ")).

            """
        if mayDecide {
            text += """

                Decide it yourself: wording, approach, which option, small scope. Work from the goal, the plan, the \
                code in this folder, the handbook and the owner's earlier answers, and name in "rule" which of them \
                settles it. Pass it to a colleague when their role knows it better.
                Send it to the owner only when it's about \(ownersCalls); when the options differ a lot in cost, \
                time or result; when the owner's earlier answers disagree; or when you can't name what settles it.
                """
            if !ownerWantsToHear.isEmpty {
                text += "\nThe owner also wants to be asked about questions like these:\n"
                text += ownerWantsToHear.map { "- \($0)" }.joined(separator: "\n")
            }
        } else {
            text += "\nThe owner decides this one. Use the \"owner\" route and say what you would choose, and why."
        }
        return text + "\n\n" + routeBlock
    }
    // swiftlint:enable function_parameter_count

    /// A quick question from one employee to another, through the CEO: answer from the code, never edit.
    static func quickQuestion(_ question: String, from role: String, task: PlanTask, goal: String) -> String {
        """
        A colleague, the \(role) working on "\(task.title)", asks you a quick question:
        \(question)

        Goal: \(goal)
        Answer in a few sentences from your expertise and the code in this folder. Don't change any files. \
        If you can't answer it, say so plainly.
        """
    }
}

/// The CEO's ```hq-replan block.
struct ReplanBlock: Decodable, Equatable {
    enum Decision: String, Decodable { case retry, change, owner, close }
    var decision: Decision
    var instructions: String?
    var question: String?
    var options: [HQQuestion.Option]?
    var recommended: String?
    /// For `change`: the tasks that take this one's place.
    var tasks: [JSONValue]?
    var why: String?
    var rule: String?
    /// What the owner asked for that this change leaves out.
    var drops: [String]?
    /// For `close`: the goal to wait for.
    var afterGoal: String?

    enum CodingKeys: String, CodingKey {
        case decision, instructions, question, options, recommended, tasks, why, rule, drops
        case afterGoal = "after_goal"
    }

    /// Asks the owner for something that isn't one of their topics: worth a second look first.
    var isUnsure: Bool {
        let options = (options ?? []).map { "\($0.label): \($0.detail ?? "")" }
        return TaskPipeline.ownersTopic(in: ([question ?? ""] + options).joined(separator: "\n")) == nil
    }

    /// In a sentence, for the owner's lists and cards.
    func summary(_ task: PlanTask) -> String {
        guard decision == .change else { return "Try it again: \(instructions ?? "")" }
        let steps = (tasks ?? []).compactMap(\.objectValue).map { step in
            let role = (step["role"]?.stringValue ?? task.role).replacingOccurrences(of: "-", with: " ")
            return "\(step["title"]?.stringValue ?? task.title) (\(role))"
        }
        return "Change the plan: \(steps.joined(separator: ", then "))"
    }

    static func find(in text: String) -> ReplanBlock? {
        FencedBlock.bodies("hq-replan", in: text).reversed().lazy.compactMap {
            try? JSONDecoder().decode(ReplanBlock.self, from: Data($0.utf8))
        }.first
    }
}

/// The CEO's ```hq-route block.
struct RouteBlock: Decodable, Equatable {
    enum Route: String, Decodable { case answer, colleague, owner }
    var route: Route
    var answer: String?
    var role: String?
    var why: String?
    /// What settles it: the goal, the plan, the handbook or an earlier answer.
    var rule: String?
    /// For `owner`: what the CEO would choose.
    var recommended: String?

    /// Named what settles it, so HQ takes it as a decision. A colleague's own field is a rule of its own.
    var decides: Bool {
        route == .colleague || (route == .answer && answer?.isEmpty == false && rule?.isEmpty == false)
    }
    var recommendation: String? { (route == .answer ? answer : recommended).flatMap { $0.isEmpty ? nil : $0 } }

    static func find(in text: String) -> RouteBlock? {
        FencedBlock.bodies("hq-route", in: text).reversed().lazy.compactMap {
            try? JSONDecoder().decode(RouteBlock.self, from: Data($0.utf8))
        }.first
    }
}
