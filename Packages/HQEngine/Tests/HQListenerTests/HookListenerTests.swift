import Darwin
import Foundation
import HQAdapters
import HQHookKit
import HQModel
import Synchronization
import Testing

@testable import HQListener

/// Records what the listener hands it and answers PreToolUse with `answer`.
final class StubGate: ApprovalGate {
    let calls = Mutex<[String]>([])
    let answer: Decision

    init(answer: Decision = .allow) { self.answer = answer }

    func sessionStarted(goal: String, task: String, sessionID: String) async {
        calls.withLock { $0.append("start \(goal)/\(task) \(sessionID)") }
    }

    static func command(_ input: JSONValue) -> String {
        guard case .object(let fields) = input else { return "" }
        return fields["command"]?.stringValue ?? ""
    }

    func decide(_ request: DecisionRequest) async -> Decision {
        calls.withLock {
            $0.append(
                "decide \(request.tool) \(Self.command(request.input))"
            )
        }
        return answer
    }
}

/// A listener on a short socket path (macOS caps `sun_path` at 104 bytes; test temp folders are longer).
struct Rig {
    let folder: URL
    let listener: HookListener
    let gate: StubGate

    init(answer: Decision = .allow) throws {
        folder = URL(filePath: "/private/tmp/hq-\(UUID().uuidString.prefix(8))/run", directoryHint: .isDirectory)
        gate = StubGate(answer: answer)
        listener = HookListener(socket: folder.appending(path: "hook.sock"), gate: gate)
        try listener.start()
    }

    /// Registers a run whose process group is this test's, as the in-process client runs in it.
    func register(session: String = "s1") -> String {
        let token = listener.register(goal: "g1", task: "t1", sessionID: session)
        listener.attach(processGroup: getpgrp(), session: session)
        return token
    }

    func environment(_ token: String) -> [String: String] {
        [HookWire.socketVariable: listener.socketURL.path, HookWire.tokenVariable: token]
    }

    func tearDown() {
        listener.stop()
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }

    static func event(_ name: String, session: String = "s1", command: String = "git status") -> Data {
        var object: [String: Any] = ["hook_event_name": name, "session_id": session]
        if name == "PreToolUse" {
            object["tool_name"] = "Bash"
            object["tool_input"] = ["command": command]
        }
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    /// The hook's stdout, parsed: the permission decision and its reason.
    static func decision(_ output: HookMain.Output) -> (String?, String?) {
        let object = (try? JSONSerialization.jsonObject(with: Data(output.stdout.utf8))) as? [String: Any]
        let specific = object?["hookSpecificOutput"] as? [String: Any]
        return (specific?["permissionDecision"] as? String, specific?["permissionDecisionReason"] as? String)
    }
}

@Suite("Hook listener", .serialized)
struct HookListenerTests {
    @Test func theSocketIsPrivate() throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let folder = try FileManager.default.attributesOfItem(atPath: rig.folder.path)
        let socket = try FileManager.default.attributesOfItem(atPath: rig.listener.socketURL.path)
        #expect(folder[.posixPermissions] as? Int == 0o700)
        #expect(socket[.posixPermissions] as? Int == 0o600)
        #expect(socket[.type] as? FileAttributeType == .typeSocket)
    }

    @Test func eventsReachTheGateOnlyWithTheRunsTokenAndSession() throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let token = rig.register()
        let start = HookMain.respond(input: Rig.event("SessionStart"), environment: rig.environment(token))
        #expect(start == HookMain.Output(stdout: "{}\n", stderr: "", status: 0))
        let allowed = HookMain.respond(input: Rig.event("PreToolUse"), environment: rig.environment(token))
        #expect(Rig.decision(allowed).0 == "allow")
        #expect(rig.gate.calls.withLock { $0 } == ["start g1/t1 s1", "decide Bash git status"])

        let forged = HookMain.respond(input: Rig.event("PreToolUse"), environment: rig.environment("0" + token))
        #expect(Rig.decision(forged).0 == "deny")
        #expect(Rig.decision(forged).1?.hasPrefix("HQ-HOOK-010") == true)
        let otherSession = HookMain.respond(
            input: Rig.event("PreToolUse", session: "s2"), environment: rig.environment(token))
        #expect(Rig.decision(otherSession).0 == "deny")
        let failedStart = HookMain.respond(input: Rig.event("SessionStart"), environment: rig.environment("bad"))
        #expect(failedStart.status == 2)
        #expect(rig.gate.calls.withLock { $0.count } == 2, "refused requests never reach the gate")

        rig.listener.unregister(session: "s1")
        let ended = HookMain.respond(input: Rig.event("PreToolUse"), environment: rig.environment(token))
        #expect(Rig.decision(ended).0 == "deny")
    }

    @Test func aHeldCallIsDeniedWithTheWaitingMessage() throws {
        let rig = try Rig(answer: .hold(approvalID: "a1"))
        defer { rig.tearDown() }
        let token = rig.register()
        let output = HookMain.respond(input: Rig.event("PreToolUse"), environment: rig.environment(token))
        #expect(Rig.decision(output).0 == "deny")
        #expect(Rig.decision(output).1?.hasPrefix("HQ-HOOK-009: Waiting for owner approval.") == true)
    }

    @Test func everyErrorPathDenies() throws {
        let rig = try Rig()
        let token = rig.listener.register(goal: "g1", task: "t1", sessionID: "s1")
        let environment = rig.environment(token)
        rig.tearDown()
        let unreachable = HookMain.respond(input: Rig.event("PreToolUse"), environment: environment)
        #expect(Rig.decision(unreachable).0 == "deny")
        #expect(Rig.decision(unreachable).1?.hasPrefix("HQ-HOOK-001") == true)
        #expect(Rig.decision(HookMain.respond(input: Rig.event("PreToolUse"), environment: [:])).0 == "deny")
        #expect(Rig.decision(HookMain.respond(input: Data("not json".utf8), environment: environment)).0 == "deny")
        let garbled = HookMain.respond(input: Rig.event("PreToolUse"), environment: environment) { _, _ in
            Data("{\"verdict\":\"maybe\"}".utf8)
        }
        #expect(Rig.decision(garbled).0 == "deny")
        let timedOut = HookMain.respond(input: Rig.event("PreToolUse"), environment: environment) { _, _ in
            throw HookWire.WireError.timedOut
        }
        #expect(Rig.decision(timedOut).0 == "deny")
        #expect(HookMain.respond(input: Rig.event("SessionStart"), environment: environment).status == 2)
        #expect(HookMain.respond(input: Rig.event("Stop"), environment: environment).stdout == "{}\n")
    }

    @Test func aPeerOutsideTheRunsProcessGroupIsRefused() throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let unattached = rig.listener.register(goal: "g1", task: "t1", sessionID: "s0")
        let early = HookMain.respond(
            input: Rig.event("PreToolUse", session: "s0"), environment: rig.environment(unattached))
        #expect(Rig.decision(early).0 == "deny", "no call is served before the run's group is known")
        let token = rig.listener.register(goal: "g1", task: "t1", sessionID: "s1")
        rig.listener.attach(processGroup: getpgrp() + 7919, session: "s1")
        let outsider = HookMain.respond(input: Rig.event("PreToolUse"), environment: rig.environment(token))
        #expect(Rig.decision(outsider).0 == "deny")
        rig.listener.attach(processGroup: getpgrp(), session: "s1")
        let member = HookMain.respond(input: Rig.event("PreToolUse"), environment: rig.environment(token))
        #expect(Rig.decision(member).0 == "allow")
    }

    /// The real CLI starts hooks in their own process group (seen in the first live canary), so a descendant of
    /// the run's leader belongs to the run; an unrelated process does not.
    @Test func aDescendantOfTheRunsLeaderBelongsAndAStrangerDoesNot() throws {
        let child = try ProcessGroup.spawn("/bin/sleep", arguments: ["5"])
        let stranger = try ProcessGroup.spawn("/bin/sleep", arguments: ["5"])
        defer {
            kill(child.pid, SIGKILL)
            kill(stranger.pid, SIGKILL)
        }
        #expect(getpgid(child.pid) == child.pid, "its own group, like a real hook")
        #expect(HookListener.belongs(child.pid, to: getpid()))
        #expect(!HookListener.belongs(child.pid, to: stranger.pid))
        #expect(!HookListener.belongs(child.pid, to: 1))
    }

    @Test func aStaleSocketIsReplacedButALiveOneIsNot() throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let second = HookListener(socket: rig.listener.socketURL, gate: StubGate())
        #expect(throws: HookListener.ListenerError.alreadyRunning(rig.listener.socketURL.path)) {
            try second.start()
        }
        // Leave a socket file behind with nothing listening, as a crashed HQ would.
        let path = rig.listener.socketURL.path
        rig.listener.stop()
        var address = try HookWire.address(path)
        let orphan = socket(AF_UNIX, SOCK_STREAM, 0)
        _ = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(orphan, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        close(orphan)
        let restarted = HookListener(socket: rig.listener.socketURL, gate: StubGate())
        try restarted.start()
        restarted.stop()
        // Something that isn't a socket is never removed.
        FileManager.default.createFile(atPath: path, contents: Data("keep".utf8))
        #expect(throws: HookListener.ListenerError.notASocket(path)) { try restarted.start() }
        #expect(FileManager.default.contents(atPath: path) == Data("keep".utf8))
    }

    @Test func aSocketPathOverTheLimitIsRefused() {
        let long = URL(filePath: "/private/tmp/" + String(repeating: "x", count: 120) + "/hook.sock")
        let listener = HookListener(socket: long, gate: StubGate())
        #expect(throws: (any Error).self) { try listener.start() }
        try? FileManager.default.removeItem(at: long.deletingLastPathComponent())
    }

    /// The real client, spawned as the CLI would: its process group is the one recorded for the run.
    @Test func theSpawnedHookBinaryGetsTheVerdict() throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let token = rig.listener.register(goal: "g1", task: "t1", sessionID: "s1")
        let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let process = Process()
        process.executableURL = package.appending(path: ".build/debug/hq-hook-dev")
        process.environment = rig.environment(token)
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        // The child is in a process group of its own, as HQ spawns the CLI; the hook waits on stdin, so the
        // group is recorded before it can connect.
        let group = getpgid(process.processIdentifier)
        #expect(group != getpgrp())
        rig.listener.attach(processGroup: group, session: "s1")
        input.fileHandleForWriting.write(Rig.event("PreToolUse", command: "git push"))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let result = HookMain.Output(stdout: String(bytes: data, encoding: .utf8) ?? "", stderr: "", status: 0)
        #expect(Rig.decision(result).0 == "allow", "\(result.stdout)")
        #expect(process.terminationStatus == 0)
        #expect(rig.gate.calls.withLock { $0 } == ["decide Bash git push"])
    }
}
