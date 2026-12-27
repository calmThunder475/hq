import Darwin
import Foundation
import HQAdapters
import HQApprovals
import HQHookKit
import HQModel

extension HookListener {
    /// One request from `hq-hook`, schema-checked: the wire version, the run's token, and the hook's JSON.
    struct Request: Decodable {
        var version: Int
        var token: String
        var payload: JSONValue

        enum CodingKeys: String, CodingKey {
            case version = "v"
            case token, payload
        }
    }

    func handle(_ data: Data, peerPID: pid_t) async -> HookReply {
        guard let request = try? JSONDecoder().decode(Request.self, from: data), request.version == HookWire.version,
            case .object(let payload) = request.payload
        else { return Self.refuse("the request isn't hq-hook's") }
        guard let run = state.withLock({ $0.runs[Self.hash(request.token)] }) else {
            return Self.refuse("no live HQ run matches this token")
        }
        guard payload["session_id"]?.stringValue == run.sessionID else {
            return Self.refuse("the session doesn't match the run's")
        }
        // The adapter records the group before the CLI runs, so a run without one is refused. The real CLI starts
        // its hooks in a process group of their own, so a caller descended from the run's CLI (the group's
        // leader) counts too.
        guard let group = run.processGroup, Self.belongs(peerPID, to: group) else {
            return Self.refuse("the caller isn't one of the run's processes")
        }
        switch payload["hook_event_name"]?.stringValue {
        case "SessionStart":
            await gate.sessionStarted(goal: run.goal, task: run.task, sessionID: run.sessionID)
            return HookReply(.ack)
        case "PreToolUse":
            return await decide(payload, run: run)
        case .some:
            observe(run, request.payload)
            return HookReply(.ack)
        case nil:
            return Self.refuse("the hook event has no name")
        }
    }

    func decide(_ payload: [String: JSONValue], run: Registration) async -> HookReply {
        guard let tool = payload["tool_name"]?.stringValue, let input = payload["tool_input"],
            case .object = input
        else { return Self.refuse("the tool call has no tool or input") }
        let decision = await gate.decide(
            DecisionRequest(goal: run.goal, task: run.task, sessionID: run.sessionID, tool: tool, input: input))
        switch decision {
        case .allow: return HookReply(.allow, reason: "HQ allowed it.")
        case .deny(let reason): return HookReply(.deny, reason: reason)
        case .hold: return HookReply(.deny, reason: Denial.awaitingApproval.message)
        }
    }
}

extension HookListener {
    /// True when `pid` is in `group`, or its chain of parents reaches the group's leader (HQ spawns every run as
    /// its own group leader, so the leader's PID is the group's ID). At most 16 steps; PID 1 ends the walk.
    static func belongs(_ pid: pid_t, to group: pid_t) -> Bool {
        guard group > 1 else { return false }
        if getpgid(pid) == group { return true }
        var current = pid
        for _ in 0..<16 {
            guard let parent = parent(of: current), parent > 1 else { return false }
            if parent == group { return true }
            current = parent
        }
        return false
    }

    static func parent(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }
}
