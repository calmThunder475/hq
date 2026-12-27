import Foundation

/// The environment every child process HQ starts gets (trial-run finding 5). A Debug build of HQ and its hook
/// helper carry LLVM coverage, which writes `default.profraw` into the working folder of whatever runs it: a
/// worktree, when the CLI runs the hook there. Pointing the profile at /dev/null keeps it out of the owner's work.
public enum ChildEnvironment {
    public static let profileKey = "LLVM_PROFILE_FILE"
    public static let profileValue = "/dev/null"

    public static func clean(_ environment: [String: String]) -> [String: String] {
        var environment = environment
        environment[profileKey] = profileValue
        return environment
    }

    /// HQ's own environment, cleaned: for children that would otherwise inherit it.
    public static var inherited: [String: String] { clean(ProcessInfo.processInfo.environment) }
}
