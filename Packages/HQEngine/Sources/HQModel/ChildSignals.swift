import Darwin

/// A child takes over the signals its parent's thread blocks or ignores, and Swift's worker threads block them. Without
/// a reset, a stopped run heard neither SIGINT nor SIGTERM and only went at SIGKILL, 20 seconds later.
public enum ChildSignals {
    /// Returns the flags that go with it, for `posix_spawnattr_setflags`.
    public static func reset(_ attributes: inout posix_spawnattr_t?) -> Int32 {
        var none = sigset_t(), stopping = sigset_t()
        sigemptyset(&none)
        sigemptyset(&stopping)
        for signal in [SIGINT, SIGTERM, SIGHUP, SIGPIPE] { sigaddset(&stopping, signal) }
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setsigdefault(&attributes, &stopping)
        return POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF
    }
}
