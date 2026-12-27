import Foundation
import HQModel
import Synchronization

/// Stops a run that has sent nothing for `limit`. With no limit it does nothing.
final class SilenceWatch: Sendable {
    private struct State {
        var last: Date
        var fired = false
    }

    private let state: Mutex<State>
    private let clock: any EngineClock
    private let task = Mutex<Task<Void, Never>?>(nil)

    init(limit: Duration?, clock: any EngineClock, stop: @escaping @Sendable () -> Void) {
        self.clock = clock
        state = Mutex(State(last: clock.now()))
        guard let limit else { return }
        let watching = Task { [weak self] in
            while let due = self?.due(limit) {
                do { try await clock.sleep(until: due) } catch { return }
                if self?.fire(limit) == true { return stop() }
            }
        }
        task.withLock { $0 = watching }
    }

    var fired: Bool { state.withLock { $0.fired } }

    func heard() {
        let now = clock.now()
        state.withLock { $0.last = now }
    }

    func end() { task.withLock { $0?.cancel() } }

    private func due(_ limit: Duration) -> Date {
        state.withLock { $0.last.addingTimeInterval(limit.timeInterval) }
    }

    private func fire(_ limit: Duration) -> Bool {
        let now = clock.now()
        return state.withLock { state in
            guard now >= state.last.addingTimeInterval(limit.timeInterval) else { return false }
            state.fired = true
            return true
        }
    }
}
