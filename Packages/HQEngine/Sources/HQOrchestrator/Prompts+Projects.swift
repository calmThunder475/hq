import Foundation
import HQAdapters
import HQModel

/// What employees are told in the owner's own projects (owner change 23).
extension Prompts {
    static func project(brief: ProjectBrief?, facts: String, leftOut: Int, readOnly: Bool, mayAsk: Bool) -> String {
        var text = """
            ## The owner's project

            This goal is in a project of the owner's. The folder you are in is HQ's own copy of it, at the owner's \
            last commit; look around in it before you plan. The work happens on HQ's branch, and only the owner \
            merges it. \
            Use the project's own tools, tests and style.
            """
        if readOnly {
            text += "\nThe owner allows reading only: the result stays in HQ's copy unless they change that."
        }
        if let leftOut = leftOutNote(leftOut) { text += "\n\(leftOut)" }
        text += brief.map { "\n\n### HQ's brief of it\n\($0.words)" } ?? "\n\nHQ has no brief of it yet."
        if !facts.isEmpty { text += "\n\n### From its history\n\(facts)" }
        text += """


            Say first what you understood: the plan has one more field, "understood", with one or two plain sentences \
            such as "Last work was on the login screen; 2 tests fail; the API is half done." For a goal like "continue \
            where I left off", take the failing tests first, then what is half done, then the next step in the brief.
            """
        if mayAsk {
            text += """

                If it isn't clear what the owner wants, ask one question before you plan: say what you understood and \
                end your turn with a fenced ```hq-question block instead of a plan: {"question": "...", "options": \
                [{"label": "...", "detail": "..."}], "recommended": "..."}. You can ask only once.
                """
        }
        return text
    }

    /// How many, never which.
    static func leftOutNote(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return "HQ left \(count) \(count == 1 ? "file" : "files") out of the copy (private files, build folders, very "
            + "big files). If the task can't go on without one, try to read it: the owner is asked for that file."
    }

    static let briefCheck = """
        This is a project of the owner's that HQ sees for the first time or that has changed. Find out from its \
        README, CLAUDE.md or AGENTS.md and package files how it is built, run and tested. Then try the build and the \
        tests here, in HQ's copy. Don't install anything, don't use the network and don't change any file: when \
        something can't run without that, say so and go on. Hand back: the commands, what builds, which tests \
        fail by name with the first \
        line of each error, and what you couldn't try.
        """

    static func briefWork(isCode: Bool) -> String {
        let look =
            isCode
            ? """
            Read the README, CLAUDE.md or AGENTS.md, the docs, the folder structure, the package and build files, the \
            tests and the newest code. Use the history below and the notes of the build and test check.
            """
            : """
            This is a folder of documents, not code. Look at the folder structure and read the documents that matter \
            most and those changed most recently. Notice what looks unfinished: empty sections, notes to self, drafts.
            """
        return """
            Understand this project of the owner's well enough that a colleague could go on with it, and write its \
            brief. \(look) Change nothing, and never quote anything private.

            Write for the owner: plain, short and true. At most 5 lines a list, one sentence a line. Leave a list \
            empty rather than guess.

            End your reply with one fenced ```hq-brief block:
            {"what": "what it is, in two sentences", "stack": ["Swift 6"], "commands": [{"name": "Build", \
            "command": "swift build"}], "last_work": "what the owner worked on last", "finished": ["..."], \
            "half_done": ["..."], "problems": ["..."], "next": ["the most useful next step first"], \
            "failing_tests": ["test names"], "files": ["the files you read"]}
            """
    }

    static let briefAgain = """
        Your reply had no ```hq-brief block that HQ could read. Write the brief again and end with the block, as valid \
        JSON with at least "what".
        """
}

extension ProjectBrief {
    /// The last readable ```hq-brief block.
    static func find(in text: String) -> ProjectBrief? {
        FencedBlock.bodies("hq-brief", in: text).reversed().lazy.compactMap {
            try? JSONDecoder().decode(ProjectBrief.self, from: Data($0.utf8))
        }.first { !$0.what.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}
