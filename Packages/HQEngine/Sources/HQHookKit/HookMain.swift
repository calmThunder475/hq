import Foundation

/// `hq-hook`: the claude CLI runs it for every hook event with the event's JSON on stdin. It forwards the event
/// to HQ's listener and prints the answer. It never allows anything on its own: every error path denies
/// (PreToolUse) or fails the handshake (SessionStart).
public enum HookMain {
    public struct Output: Equatable, Sendable {
        public var stdout: String
        public var stderr: String
        public var status: Int32

        public init(stdout: String, stderr: String, status: Int32) {
            self.stdout = stdout
            self.stderr = stderr
            self.status = status
        }
    }

    /// Runs `hq-hook` and exits.
    public static func main() -> Never {
        let input = FileHandle.standardInput.readData(ofLength: HookWire.maxFrame + 1)
        let output = respond(input: input, environment: ProcessInfo.processInfo.environment)
        FileHandle.standardOutput.write(Data(output.stdout.utf8))
        FileHandle.standardError.write(Data(output.stderr.utf8))
        exit(output.status)
    }

    public static func respond(
        input: Data, environment: [String: String],
        exchange: (String, Data) throws -> Data = { path, request in
            try HookClient.exchange(socketPath: path, request: request)
        }
    ) -> Output {
        let payload = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any]
        let event = payload?["hook_event_name"] as? String
        guard let payload, let event, input.count <= HookWire.maxFrame else {
            return deny("HQ-HOOK-010: HQ couldn't read this hook call, so it is denied. Do not retry this command.")
        }
        guard let socket = environment[HookWire.socketVariable], let token = environment[HookWire.tokenVariable]
        else {
            return failure(event, "HQ-HOOK-001: hq-hook wasn't started by HQ, so HQ denies every tool call.")
        }
        let reply: HookReply
        do {
            let request = try JSONSerialization.data(
                withJSONObject: ["v": HookWire.version, "token": token, "payload": payload], options: [.sortedKeys])
            reply = try JSONDecoder().decode(HookReply.self, from: try exchange(socket, request))
        } catch {
            return failure(event, "HQ-HOOK-001: HQ's listener didn't answer (\(error)), so HQ denies every tool call.")
        }
        switch (event, reply.verdict) {
        case ("PreToolUse", .allow): return decision("allow", reply.reason ?? "HQ allowed it.")
        case ("PreToolUse", _): return deny(reply.reason ?? "HQ-HOOK-010: HQ denied this call.")
        case (_, .deny): return failure(event, reply.reason ?? "HQ refused this session.")
        default: return Output(stdout: "{}\n", stderr: "", status: 0)
        }
    }

    /// A failure: PreToolUse is denied; SessionStart exits 2 so the handshake fails and HQ stops the run;
    /// observation events are acknowledged (they never change anything).
    static func failure(_ event: String, _ reason: String) -> Output {
        switch event {
        case "PreToolUse": return deny(reason + " Do not retry this command.")
        case "SessionStart": return Output(stdout: "", stderr: reason + "\n", status: 2)
        default: return Output(stdout: "{}\n", stderr: "", status: 0)
        }
    }

    static func deny(_ reason: String) -> Output { decision("deny", reason) }

    static func decision(_ decision: String, _ reason: String) -> Output {
        let object: [String: Any] = [
            "hookSpecificOutput": [
                "hookEventName": "PreToolUse", "permissionDecision": decision, "permissionDecisionReason": reason,
            ]
        ]
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        // Exit code 2 is the CLI's last-resort deny if the JSON is ever lost.
        return Output(stdout: (String(bytes: data, encoding: .utf8) ?? "{}") + "\n", stderr: "", status: 0)
    }
}
