import Foundation
import GRDB
import HQCompany
import HQGit
import HQModel
import HQOrchestrator
import HQStore

/// Why a folder can't be one of the owner's projects.
public enum ProjectProblem: Error, Sendable, Equatable, CustomStringConvertible {
    case hqsOwn, secrets, tooWide(String), already(String), notAFolder, gone(String), unknown(String)

    public var description: String {
        switch self {
        case .hqsOwn: "HQ-PROJECT-001: that is one of HQ's own folders. Pick a folder of yours."
        case .tooWide(let name):
            "HQ-PROJECT-002: \u{201C}\(name)\u{201D} holds much more than one project. Pick the project's own folder."
        case .already(let name): "HQ-PROJECT-003: that folder is already here as \u{201C}\(name)\u{201D}."
        case .secrets: "HQ-PROJECT-007: HQ never opens folders that hold keys and passwords."
        case .notAFolder: "HQ-PROJECT-004: that isn't a folder HQ can open."
        case .gone(let path):
            "HQ-PROJECT-005: the folder isn't at \(path) any more. Remove the project and add it again."
        case .unknown(let name): "HQ-PROJECT-006: there is no project \u{201C}\(name)\u{201D} with a folder."
        }
    }
}

/// A folder the owner picked, before they say yes: what is in it, and what understanding it may use.
public struct ProjectOffer: Sendable, Equatable, Identifiable {
    public var folder: URL
    public var name: String
    public var look: FolderLook
    public var estimate: Int
    public var id: String { folder.path }

    public init(folder: URL, name: String, look: FolderLook, estimate: Int) {
        (self.folder, self.name, self.look, self.estimate) = (folder, name, look, estimate)
    }
}

/// One of the owner's projects, as the Projects page shows it.
public struct ProjectPage: Sendable, Equatable, Identifiable {
    public enum Stage: Sendable, Equatable {
        /// Employees are reading it now.
        case reading
        case waitsForYou
        case ready
        /// New since the brief; HQ looks again by itself.
        case changed
        case failed(String)
        case gone
    }

    public var name: String
    public var path: String
    public var kind: WorkspaceKind
    public var access: ProjectAccess
    public var leftOut: Int
    public var brief: ProjectBrief?
    public var stage: Stage
    public var id: String { name }

    public init(
        name: String, path: String, kind: WorkspaceKind, access: ProjectAccess, leftOut: Int = 0,
        brief: ProjectBrief? = nil, stage: Stage
    ) {
        (self.name, self.path, self.kind, self.access) = (name, path, kind, access)
        (self.leftOut, self.brief, self.stage) = (leftOut, brief, stage)
    }
}

/// The folder's own mark from macOS, so HQ finds it after a restart or a move. Kept in HQ's data; forgotten with the
/// project.
enum FolderMark {
    static func make(_ folder: URL) -> Data? {
        (try? folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? folder.bookmarkData())
    }

    static func find(_ mark: Data) -> URL? {
        var isStale = false
        let scoped = try? URL(
            resolvingBookmarkData: mark, options: [.withSecurityScope, .withoutUI], relativeTo: nil,
            bookmarkDataIsStale: &isStale)
        if let scoped {
            _ = scoped.startAccessingSecurityScopedResource()
            return scoped
        }
        return try? URL(
            resolvingBookmarkData: mark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &isStale)
    }
}

/// The owner's own projects (owner change 23). Every call here comes from a click of the owner's, except the look for
/// changes, which reads names and dates on this Mac and uses no model.
extension Office {
    /// How long a project must be quiet before HQ looks at what changed.
    static let quiet: TimeInterval = 10 * 60
    static let lookEvery: TimeInterval = 15 * 60

    // MARK: Adding

    public func offer(_ folder: URL) async throws -> ProjectOffer {
        let folder = folder.resolvingSymlinksInPath().standardizedFileURL
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw ProjectProblem.notAFolder
        }
        let path = CanonicalPath.resolve(folder.path)
        let roots = [setup.paths.dataRoot, setup.paths.workRoot].map { CanonicalPath.resolve($0.path) }
        if roots.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { throw ProjectProblem.hqsOwn }
        let keyFolders = [".ssh", ".gnupg", ".aws", ".git", "Keychains"]
        if folder.pathComponents.contains(where: keyFolders.contains) { throw ProjectProblem.secrets }
        let home = CanonicalPath.resolve(setup.home.path)
        let isTooWide =
            path == "/" || path == home || path == home + "/Library" || home.hasPrefix(path + "/")
            || roots.contains { $0.hasPrefix(path + "/") }
        if isTooWide { throw ProjectProblem.tooWide(folder.lastPathComponent) }
        let known = try store.projectFolders()
        if let same = known.first(where: { CanonicalPath.resolve($0.path) == path }) {
            throw ProjectProblem.already(same.project)
        }
        let git = git
        let look = try await Task.detached { try git.look(at: folder) }.value
        return ProjectOffer(
            folder: folder, name: Self.freeName(folder.lastPathComponent, taken: known.map(\.project)), look: look,
            estimate: OnboardingEstimate.tokens(bytes: look.bytes, isCode: look.kind == .git))
    }

    static func freeName(_ name: String, taken: [String]) -> String {
        let base = [Project.general, "general", ""].contains(name.lowercased()) ? "Project" : name
        guard taken.contains(base) else { return base }
        return (2...).lazy.map { "\(base) \($0)" }.first { !taken.contains($0) } ?? base
    }

    /// The owner's yes: the folder is kept with its access, and the team starts to read HQ's copy of it.
    @discardableResult
    public func addProject(_ offer: ProjectOffer, access: ProjectAccess) async throws -> String {
        let name = Self.freeName(offer.name, taken: try store.projectFolders().map(\.project))
        try await setProject(name, priority: try projects.priorities()[name] ?? .normal)
        let folder = ProjectFolderRecord(
            project: name, path: offer.folder.path, bookmark: FolderMark.make(offer.folder), kind: offer.look.kind,
            access: access, leftOut: offer.look.leftOut, addedAt: store.now())
        try store.write { db in try folder.insert(db) }
        try projectEvent("project.added", name, ["access": .string(access.rawValue)])
        try startLook(at: name)
        return name
    }

    public func setAccess(_ project: String, _ access: ProjectAccess) throws {
        guard try store.projectFolder(project) != nil else { throw ProjectProblem.unknown(project) }
        try store.changeProjectFolder(project) { $0.access = access }
        try projectEvent("project.access", project, ["access": .string(access.rawValue)])
    }

    /// HQ forgets the folder, its bookmark and its brief. The folder itself stays exactly as it is.
    public func removeProject(_ project: String) async throws {
        try store.write { db in _ = try ProjectFolderRecord.deleteOne(db, key: project) }
        for goal in try onboarding(project) { try await orchestrator.discard(goal: goal.id) }
        try projectEvent("project.removed", project, [:])
    }

    private func projectEvent(_ kind: String, _ project: String, _ more: [String: JSONValue]) throws {
        let payload = JSONValue.object(more.merging(["project": .string(project)]) { $1 }).encodedString
        try store.append(EventRecord(timestamp: store.now(), kind: kind, payload: payload, goalId: nil))
    }

    // MARK: The brief

    /// "Refresh", or "Try again" after a look that didn't work out.
    public func refreshBrief(_ project: String) async throws {
        for goal in try onboarding(project) {
            guard try store.tasks(goal: goal.id).contains(where: { $0.taskState == .failed }) else { return }
            try await orchestrator.discard(goal: goal.id)
        }
        try startLook(at: project)
    }

    /// The onboarding goals of a project that are still open.
    func onboarding(_ project: String) throws -> [GoalRecord] {
        try store.read { db in
            try GoalRecord.filter(Column("project") == project && Column("purpose") == GoalPurpose.onboarding.rawValue)
                .fetchAll(db)
        }.filter { ![.merged, .discarded].contains($0.state) }
    }

    func startLook(at project: String) throws {
        guard let folder = try store.projectFolder(project) else { throw ProjectProblem.unknown(project) }
        guard try onboarding(project).isEmpty else { return }
        let url = URL(filePath: folder.path)
        guard FileManager.default.fileExists(atPath: url.path) else { throw ProjectProblem.gone(folder.path) }
        let look = try git.look(at: url)
        try store.changeProjectFolder(project) { $0.leftOut = look.leftOut }
        let estimate = OnboardingEstimate.tokens(bytes: look.bytes, isCode: look.kind == .git)
        let id = Self.goalID("look-at-\(project)", suffix: String(UUID().uuidString.prefix(6)).lowercased())
        let (orchestrator, budget) = (orchestrator, GoalBudget(tokens: OnboardingEstimate.budget(estimate)))
        Task {
            _ = try? await orchestrator.createOnboarding(id: id, folder: folder, budget: budget)
            await self.kick(id)
        }
    }

    /// At launch: folders that moved are found again by their bookmark.
    func findProjects() {
        for folder in (try? store.projectFolders()) ?? [] {
            guard let mark = folder.bookmark, let found = FolderMark.find(mark), found.path != folder.path,
                !found.pathComponents.contains(".Trash")
            else { continue }
            try? store.changeProjectFolder(folder.project) { $0.path = found.path }
        }
    }

    /// Every quarter of an hour: did a project change since its brief? A change must have settled for ten minutes before
    /// employees look, so a day of commits is one look and not twenty.
    func checkProjects(now: Date? = nil) async {
        let now = now ?? store.now()
        guard now.timeIntervalSince(projectsLookedAt) >= Self.lookEvery else { return }
        projectsLookedAt = now
        let git = git
        for folder in (try? store.projectFolders()) ?? [] where folder.briefJson != nil {
            let (url, kind) = (URL(filePath: folder.path), folder.kind)
            guard let mark = try? await Task.detached(operation: { try git.fingerprint(url, kind: kind) }).value else {
                continue
            }
            if mark != folder.seen {
                try? store.changeProjectFolder(folder.project) { ($0.seen, $0.seenAt) = (mark, now) }
                if folder.seen != nil { continue }
            }
            let since = mark == folder.seen ? folder.seenAt ?? now : now
            guard mark != folder.briefed, now.timeIntervalSince(since) >= Self.quiet, pauseReason == nil, !othersGoOn
            else { continue }
            try? startLook(at: folder.project)
        }
    }

    // MARK: Reading

    public func projectPages() throws -> [ProjectPage] {
        try store.projectFolders().map { folder in
            let open = try onboarding(folder.project).last
            let tasks = try open.map { try store.tasks(goal: $0.id) } ?? []
            let waits = try open.map { goal in
                try store.read { db in try OwnerItem.all(db) }.contains { $0.goal == goal.id }
            }
            let stage: ProjectPage.Stage =
                if !FileManager.default.fileExists(atPath: folder.path) {
                    .gone
                } else if waits == true {
                    .waitsForYou
                } else if let failed = tasks.first(where: { $0.taskState == .failed }) {
                    .failed(failed.detail ?? "The look at it stopped.")
                } else if let open {
                    lastError[open.id].map { .failed($0) } ?? .reading
                } else if folder.briefJson == nil {
                    .failed("There is no brief yet.")
                } else {
                    folder.seen != nil && folder.seen != folder.briefed ? .changed : .ready
                }
            return ProjectPage(
                name: folder.project, path: folder.path, kind: folder.kind, access: folder.access,
                leftOut: folder.leftOut, brief: folder.brief, stage: stage)
        }
    }

    /// For the New goal sheet: how much uncommitted work a goal in this project wouldn't see.
    public func uncommitted(in project: String) async -> Int {
        guard let folder = try? store.projectFolder(project), folder.kind == .git else { return 0 }
        let git = git
        return await Task.detached { (try? git.uncommitted(in: URL(filePath: folder.path)).count) ?? 0 }.value
    }

    // MARK: Merging

    public func mergeLook(_ goal: String) async throws -> MergeLook { try await orchestrator.mergeLook(goal: goal) }

    /// The owner's click in the Merge sheet.
    public func merge(_ goal: String, way: MergeWay) async throws -> MergeResult {
        let result = try await orchestrator.merge(goal: goal, way: way)
        guard result == .merged else { return result }
        kickWaiting(for: goal)
        // What the brief says is old now. A look that can't start isn't the merge's problem.
        if let project = try store.goal(goal)?.project { try? startLook(at: project) }
        return result
    }

    public func bringInOwnersCommits(_ goal: String) async throws -> CatchUp {
        try await orchestrator.bringInOwnersCommits(goal: goal)
    }
}
