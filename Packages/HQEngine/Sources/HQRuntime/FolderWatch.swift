import CoreServices
import Foundation
import Synchronization

/// Tells when something in some folders changed: at once, then at most four times a second. It exists only while
/// someone is watched.
final class FolderWatch: Sendable {
    static let quickest = 0.25
    /// How many are open, so a test can see that nobody watched means none.
    static let open = Mutex(0)

    private final class Box: Sendable {
        let onChange: @Sendable () -> Void
        init(_ onChange: @escaping @Sendable () -> Void) { self.onChange = onChange }
    }
    private struct Stream: @unchecked Sendable { let ref: FSEventStreamRef }
    private let stream: Mutex<Stream?>

    init?(_ folders: [URL], _ onChange: @escaping @Sendable () -> Void) {
        let paths = folders.map { $0.path(percentEncoded: false) } as CFArray
        var context = FSEventStreamContext()
        context.info = Unmanaged.passRetained(Box(onChange)).toOpaque()
        context.release = { info in info.map { Unmanaged<Box>.fromOpaque($0).release() } }
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            info.map { Unmanaged<Box>.fromOpaque($0).takeUnretainedValue().onChange() }
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagFileEvents)
        guard
            let ref = FSEventStreamCreate(
                nil, callback, &context, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.quickest,
                flags)
        else { return nil }
        FSEventStreamSetDispatchQueue(ref, DispatchQueue(label: "local.hq.watch"))
        FSEventStreamStart(ref)
        stream = Mutex(Stream(ref: ref))
        Self.open.withLock { $0 += 1 }
    }

    func stop() {
        stream.withLock { held in
            guard let ref = held?.ref else { return }
            FSEventStreamStop(ref)
            FSEventStreamInvalidate(ref)
            FSEventStreamRelease(ref)
            held = nil
            Self.open.withLock { $0 -= 1 }
        }
    }

    deinit { stop() }
}
