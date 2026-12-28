import Foundation
import GRDB
import HQAdapters
import HQApprovals
import HQStore

/// The owner's answer to an Inbox approval (plan, M3 and M6 Inbox: Allow once / Always for this employee / Deny,
/// and "Allow network: <domain> for this run").
public enum ApprovalAnswer: Sendable, Equatable {
    case allowOnce
    /// A persistent grant for the call's pattern, for the task's employee. Only offered when the approval has a
    /// pattern: never for the deny-outright class or paths outside the workspace.
    case alwaysForEmployee
    /// The chosen domains (from the card's list) join this run's sandbox allowlist until the run ends.
    case allowNetwork(domains: [String])
    case deny

    var name: String {
        switch self {
        case .allowOnce: "allow_once"
        case .alwaysForEmployee: "always_for_employee"
        case .allowNetwork: "allow_network"
        case .deny: "deny"
        }
    }
}

extension Orchestrator {
    /// The grants an answer adds besides the single-use one; it throws when the approval can't take that answer.
    static func grants(for answer: ApprovalAnswer, _ approval: ApprovalRecord, db: Database, now: Date) throws
        -> [GrantRecord]
    {
        switch answer {
        case .deny: return []
        case .allowOnce:
            // For that file and that task, and no longer.
            return leftOutFiles(approval).map {
                GrantRecord(
                    kind: "file", sessionId: approval.sessionId, tool: approval.tool,
                    match: "\(approval.goalId)/\(approval.taskId)/\($0)", approvalId: approval.id, createdAt: now,
                    expiresAt: nil)
            }
        case .alwaysForEmployee:
            guard let pattern = approval.pattern, approval.files == nil, approval.ruleId != "bash:ask:path-outside"
            else {
                throw OrchestratorError.notAnswerable(approval.id)
            }
            guard let task = try TaskRecord.fetchOne(db, key: ["goal_id": approval.goalId, "id": approval.taskId])
            else { throw OrchestratorError.notAnswerable(approval.id) }
            var grant = GrantRecord(
                kind: "persistent", sessionId: nil, tool: approval.tool, match: pattern, approvalId: approval.id,
                createdAt: now, expiresAt: nil)
            grant.employeeId = task.role
            return [grant]
        case .allowNetwork(let domains):
            let offered = Set(offeredDomains(approval))
            guard !domains.isEmpty, Set(domains).isSubset(of: offered) else {
                throw OrchestratorError.notAnswerable(approval.id)
            }
            return domains.map {
                GrantRecord(
                    kind: "network", sessionId: approval.sessionId, tool: approval.tool, match: $0,
                    approvalId: approval.id, createdAt: now, expiresAt: nil)
            }
        }
    }

    /// The files HQ left out that this call needs.
    public static func leftOutFiles(_ approval: ApprovalRecord) -> [String] {
        approval.files.flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
    }

    /// The domains an approval's card offers.
    public static func offeredDomains(_ approval: ApprovalRecord) -> [String] {
        guard let text = approval.domains, let data = text.data(using: .utf8),
            let list = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return list.compactMap(NetworkDomains.valid)
    }

    static func resumeNote(_ answer: ApprovalAnswer, _ approval: ApprovalRecord, _ ownerNote: String?) -> String {
        let call = approval.tool == "Bash" ? "`\(approval.summary)`" : "\(approval.tool) on `\(approval.summary)`"
        return switch answer {
        case .allowOnce where approval.files != nil:
            "The owner allowed \(call) for this task. HQ put the file in your worktree for as long as you work on it; "
                + "it is never committed. Never repeat what it says. Run it again and continue."
        case .allowOnce: "The owner allowed \(call) once. Run it again and continue."
        case .alwaysForEmployee:
            "The owner allowed `\(approval.summary)`, and the same command from now on. Run it again and continue."
        case .allowNetwork(let domains):
            "The owner allowed `\(approval.summary)` with network access to \(domains.joined(separator: ", ")) "
                + "for this run. Run it again and continue."
        case .deny: "The owner denied \(call)\(ownerNote.map { ": \($0)" } ?? ""). Find another way."
        }
    }
}
