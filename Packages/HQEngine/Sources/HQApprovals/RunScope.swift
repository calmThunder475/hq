import Foundation
import HQModel

/// What one employee run may touch: its worktree, the outside paths the contract's table gives its role, its tools
/// and the project's toolchain. The executor registers one per run; every decision is made against it.
public struct RunScope: Sendable, Equatable {
    public var goal: String
    public var task: String
    /// The employee (role card id) the run belongs to, for persistent grants.
    public var employee: String
    /// The role's built-in tools (`--tools`). A call to any other tool is denied.
    public var tools: Set<String>
    public var worktree: URL
    /// Read and write: the worktree, the goal's scratch folder, the run's temp folder, the gstack home.
    public var writable: [URL]
    /// Read only, besides `writable`: the installed gstack, when the task's phase uses it.
    public var readOnly: [URL]
    /// gstack's `bin/` folder; its executables are auto-allowed by absolute path when set.
    public var gstackBin: URL?
    /// The project's detected toolchain commands (`swift test`, `npm run`, `make`), as word prefixes.
    public var toolchain: [[String]]
    /// Variables whose value HQ sets for the run (`HOME`, `TMPDIR`, `GSTACK_HOME`).
    public var variables: [String: String]
    /// HQ's listener folder: any command naming it is refused.
    public var listenerFolder: URL?
    public var home: URL
    /// False for a role whose cards give it D but not W: its file tools may change only its documents folder.
    public var worktreeWritable: Bool
    /// The gstack skills this run may call with the `Skill` tool, by their `hq-gstack:` name.
    public var skills: Set<String> = []
    /// True for a role that works only on the owner's files: nothing that needs the network, not even by asking.
    public var offline = false
    /// The only sites `WebFetch` may read; nil for a run without such a list.
    public var sites: [String]?
    /// True at night: a call that would need the owner is refused, so no card waits for them in the morning.
    public var unattended = false
    /// In one of the owner's projects: what HQ leaves out, so a call that names such a file waits for the owner.
    public var leftOut: LeftOut?
    /// The owner's folder, only to see whether a file missing from HQ's copy is there. It is never opened.
    public var source: URL?
    /// Left-out files the owner allowed for this task, by their path in the project.
    public var allowedFiles: Set<String> = []

    public init(
        goal: String, task: String, employee: String, tools: Set<String>, worktree: URL, writable: [URL] = [],
        readOnly: [URL] = [], gstackBin: URL? = nil, toolchain: [[String]] = [], variables: [String: String] = [:],
        listenerFolder: URL? = nil, home: URL = FileManager.default.homeDirectoryForCurrentUser,
        worktreeWritable: Bool = true
    ) {
        self.goal = goal
        self.task = task
        self.employee = employee
        self.tools = tools
        self.worktree = worktree.standardizedFileURL
        // A role with D but not W writes only its documents folder; it can still read the worktree.
        self.writable = ((worktreeWritable ? [worktree] : []) + writable).map(\.standardizedFileURL)
        self.readOnly = ((worktreeWritable ? [] : [worktree]) + readOnly).map(\.standardizedFileURL)
        self.worktreeWritable = worktreeWritable
        self.gstackBin = gstackBin?.standardizedFileURL
        self.toolchain = toolchain
        var known = variables
        known["HOME"] = known["HOME"] ?? home.path
        known["PWD"] = known["PWD"] ?? worktree.path
        self.variables = known
        self.listenerFolder = listenerFolder?.standardizedFileURL
        self.home = home.standardizedFileURL
    }

    public enum Access: Sendable { case read, write }

    /// Paths every command may use however it likes.
    static let devices: Set<String> = ["/dev/null", "/dev/stdout", "/dev/stderr", "/dev/stdin", "/dev/tty"]

    public func allows(_ path: String, _ access: Access) -> Bool {
        if Self.devices.contains(CanonicalPath.lexical(path)) { return true }
        let roots = access == .write ? writable : writable + readOnly
        return roots.contains { CanonicalPath.isInside(path, $0.path) }
    }

    /// The owner's Claude settings, which no employee may change.
    public func isClaudeSettings(_ path: String) -> Bool {
        // Both as written and with links followed: the settings may be a link into a dotfiles folder.
        let folder = home.appending(path: ".claude").path
        let real = CanonicalPath.resolve(path)
        return CanonicalPath.lexical(path).hasPrefix(CanonicalPath.lexical(folder) + "/settings")
            || real.hasPrefix(CanonicalPath.resolve(folder) + "/settings")
            || ["settings.json", "settings.local.json"].contains {
                real == CanonicalPath.resolve(folder + "/" + $0)
            }
    }

    public func namesListener(_ text: String) -> Bool {
        guard let listenerFolder else { return false }
        return text.contains(listenerFolder.path) || text.contains("hook.sock")
    }

    /// An absolute path for `text` with `.` and `..` taken out, relative to `cwd`; `~` is the home folder. It
    /// keeps the caller's spelling: compare with `allows` or `CanonicalPath`, never as text.
    public func resolve(_ text: String, cwd: String) -> String {
        var path = text
        if path == "~" {
            path = home.path
        } else if path.hasPrefix("~/") {
            path = home.path + path.dropFirst()
        }
        if !path.hasPrefix("/") { path = cwd + "/" + path }
        return CanonicalPath.lexical(path)
    }
}
