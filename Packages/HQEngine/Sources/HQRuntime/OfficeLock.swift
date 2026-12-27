import Foundation
import HQModel

/// One HQ per office. A second one on the same data would take the first one's runs for leftovers and stop them, so the
/// lock is taken before anything is opened. The system lets go of it when HQ ends, after a crash too.
public final class OfficeLock: Sendable {
    public struct Taken: Error, Equatable, CustomStringConvertible {
        public var description: String {
            "HQ-LAUNCH-001: another HQ has this office open. Quit one of them, then open HQ."
        }
    }

    private let descriptor: Int32

    public init(_ paths: HQPaths) throws {
        let folder = paths.dataRoot
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "office.lock").path
        descriptor = open(file, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let problem = errno
            close(descriptor)
            throw problem == EWOULDBLOCK ? Taken() : POSIXError(POSIXErrorCode(rawValue: problem) ?? .EIO) as any Error
        }
    }

    deinit { close(descriptor) }
}
