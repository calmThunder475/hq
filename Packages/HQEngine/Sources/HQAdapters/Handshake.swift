import Foundation
import HQModel

/// The structural handshake (eng review S3): before a run may act, HQ checks that its SessionStart hook answered
/// with exit 0 before `system/init`, and that init reports the sandbox on, `dontAsk`, exactly the requested tools
/// and no MCP servers. Any failure stops the run as `Blocked(.hooks)`.
public struct HandshakeVerifier: Sendable {
    public var expectedTools: Set<String>
    public var expectedMCPServers: Set<String>

    /// Codex and Gemini report neither hooks nor a sandbox. Their proof is the self-test their version passed; here HQ
    /// only checks that the run really is that brain's, under HQ's own settings.
    public var brain: Brain

    public init(expectedTools: Set<String>, expectedMCPServers: Set<String> = [], brain: Brain = .claudeCode) {
        self.expectedTools = expectedTools
        self.brain = brain
        self.expectedMCPServers = expectedMCPServers
    }

    public enum Outcome: Sendable, Equatable {
        /// Not decided yet: `system/init` hasn't arrived.
        case pending
        case passed(SessionInfo)
        case failed([String])
    }

    /// Feed events in order until it returns something other than `.pending`.
    public struct Check: Sendable {
        let verifier: HandshakeVerifier
        var sawSessionStart = false

        public mutating func observe(_ event: AgentEvent) -> Outcome {
            switch event {
            case .hookResponse(let name, let exitCode) where name == "SessionStart":
                sawSessionStart = sawSessionStart || exitCode == 0
                return .pending
            case .initialized(let info):
                let problems = verifier.problems(info, sawSessionStart: sawSessionStart)
                return problems.isEmpty ? .passed(info) : .failed(problems)
            case .exited(let status): return .failed(["the CLI exited (\(status)) before system/init"])
            default: return .pending
            }
        }
    }

    public func start() -> Check { Check(verifier: self) }

    func problems(_ info: SessionInfo, sawSessionStart: Bool) -> [String] {
        if brain != .claudeCode {
            return info.permissionMode == brain.rawValue
                ? [] : ["the run says it is \(info.permissionMode), not \(brain.title)"]
        }
        var problems: [String] = []
        if !sawSessionStart { problems.append("no SessionStart hook answered with exit 0 before system/init") }
        if info.sandboxEnabled != true { problems.append("the sandbox is not enabled") }
        if info.permissionMode != "dontAsk" {
            problems.append("permission mode is \(info.permissionMode), not dontAsk")
        }
        if Set(info.tools) != expectedTools {
            problems.append("tools are \(info.tools.sorted()), expected \(expectedTools.sorted())")
        }
        if Set(info.mcpServers) != expectedMCPServers {
            problems.append("MCP servers are \(info.mcpServers.sorted()), expected \(expectedMCPServers.sorted())")
        }
        return problems
    }
}
