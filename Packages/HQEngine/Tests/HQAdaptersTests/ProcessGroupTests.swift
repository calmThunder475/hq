import Foundation
import HQModel
import Testing

@testable import HQAdapters

@Suite("Stopping a run")
struct ProcessGroupTests {
    /// The threads HQ starts runs from block signals, and a child takes that over: without a clean start it heard
    /// neither SIGINT nor SIGTERM, and only went at SIGKILL, 20 seconds later.
    @Test func aChildHearsTheFirstSignal() async throws {
        let sleeper = try await Task.detached {
            try ProcessGroup.spawn("/bin/sleep", arguments: ["60"])
        }.value
        let clock = ContinuousClock(), start = clock.now
        // Reaped as it ends: a dead child that nobody waited for still counts as a group.
        let reaper = Task.detached {
            var status: Int32 = 0
            waitpid(sleeper.pid, &status, 0)
            return status & 0x7f
        }
        #expect(await ProcessGroup.stop(sleeper, grace: .seconds(5), clock: SystemClock()))
        #expect(await reaper.value == SIGINT)
        #expect(clock.now - start < .seconds(4))
    }

    /// A program that is over before HQ looks was still started: `true` as a check must not count as failed.
    @Test func aProgramThatEndedAtOnceIsStillFound() throws {
        let run = try ProcessGroup.spawn("/usr/bin/true", arguments: [])
        var info = siginfo_t()
        // Waits for its end and leaves it in the process table, as it is when HQ looks too late.
        #expect(waitid(P_PID, id_t(run.pid), &info, WEXITED | WNOWAIT) == 0)
        #expect(ProcessGroup.startTime(of: run.pid) == nil && !ProcessGroup.isAlive(run))
        #expect(ProcessGroup.startTime(of: run.pid, orEnded: true) == run.startTime)
        var status: Int32 = 0
        #expect(waitpid(run.pid, &status, 0) == run.pid && status == 0)
    }
}
