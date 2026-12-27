import Foundation

/// The hook's answer for one call before grants and the owner: allow, ask the owner, or refuse. `rule` names what
/// decided it (`bash:deny:git-push`), for the decision record, the Report and the inspector.
public enum Verdict: Sendable, Equatable, Comparable {
    case allow(rule: String)
    case ask(rule: String, reason: String)
    case deny(rule: String, denial: Denial)

    public var rule: String {
        switch self {
        case .allow(let rule), .ask(let rule, _), .deny(let rule, _): rule
        }
    }

    var severity: Int {
        switch self {
        case .allow: 0
        case .ask: 1
        case .deny: 2
        }
    }

    public static func < (lhs: Verdict, rhs: Verdict) -> Bool { lhs.severity < rhs.severity }

    /// The strictest of two verdicts; the first wins a tie, so the earliest reason is kept.
    func stricter(_ other: Verdict) -> Verdict { other.severity > severity ? other : self }
}

/// Why a call was refused, with the fixed message the agent reads.
public enum Denial: Sendable, Equatable {
    /// Never allowed, whatever the owner says (`sudo`, `git push`).
    case outright(String)
    /// The call names a path outside the run's workspace.
    case outsideWorkspace(path: String, access: RunScope.Access, worktree: String)
    case network(String)
    /// The SessionStart handshake hasn't arrived.
    case noHandshake
    case paused
    case emergencyStop
    case budget
    /// The owner denied it in the Inbox.
    case ownerDenied(String?)
    /// An approval is waiting; the agent must end its turn.
    case awaitingApproval
    case notOnRoleList(String)
    case badRequest(String)

    public var code: String {
        switch self {
        case .outright: "HQ-HOOK-002"
        case .network: "HQ-HOOK-003"
        case .outsideWorkspace: "HQ-HOOK-004"
        case .noHandshake: "HQ-HOOK-005"
        case .paused, .emergencyStop: "HQ-HOOK-006"
        case .budget: "HQ-HOOK-007"
        case .ownerDenied: "HQ-HOOK-008"
        case .awaitingApproval: "HQ-HOOK-009"
        case .badRequest: "HQ-HOOK-010"
        case .notOnRoleList: "HQ-HOOK-011"
        }
    }

    /// The deny reason the agent reads: code, reason, the allowed alternative, and (except for an approval that is
    /// waiting) "Do not retry this command."
    public var message: String {
        let text: String
        switch self {
        case .outright(let why):
            text = "\(why) is never allowed in HQ. Leave it for the owner and carry on without it."
        case .outsideWorkspace(let path, let access, let worktree):
            let verb = access == .write ? "writing" : "reading"
            text =
                "\(verb) \(path) is outside your worktree, which is not allowed. Work under \(worktree), "
                + "or ask for access through the Inbox."
        case .network(let what):
            text = "\(what) needs the network, which your run doesn't have. Ask for the domain through the Inbox."
        case .noHandshake:
            text = "HQ's safety hooks haven't checked in for this run yet, so every tool call is denied."
        case .paused:
            text = "The owner paused you. End your turn now; HQ resumes you when the owner unpauses."
        case .emergencyStop:
            text = "The owner pressed Emergency stop. End your turn now."
        case .budget:
            text = "Goal budget reached. End your turn; HQ resumes you if the owner raises it."
        case .ownerDenied(let note):
            text = "The owner denied this call\(note.map { ": \($0)" } ?? ""). Find another way, or report blocked."
        case .awaitingApproval:
            return "\(code): Waiting for owner approval. Stop and end your turn now; you will be resumed if the "
                + "owner approves."
        case .notOnRoleList(let tool):
            text = "\(tool) is not one of your role's tools. Use the tools you were given."
        case .badRequest(let why):
            text = "HQ couldn't read this tool call (\(why)), so it is denied."
        }
        return "\(code): \(text) Do not retry this command."
    }
}
