import Foundation
import GRDB
import HQAdapters
import HQApprovals
import HQGit
import HQModel
import HQStore
import Synchronization

/// What a run may touch and what the CLI is told: its card, its phase's gstack skills, its folders.
extension RunExecutor {
    /// What the run may touch: its worktree, the goal's scratch folder (with the run's temp folder), its role's
    /// tools and the project's toolchain. HQ's listener folder is named so any command reaching for it is refused.
    func scope(for request: RunRequest) -> RunScope {
        let scratch = scratch(for: request)
        // D without W: the file tools may change only the goal's documents folder (owner changes, part 0).
        let documentsOnly =
            request.training == nil && (config.staff.documentsOnly(request.role) || writesFindings(request))
        var variables = [
            "TMPDIR": scratch.appending(path: "tmp").path, "HQ_GOAL_BRANCH": GoalRepo.goalBranch(request.goal),
            // The sandbox can't read ~/.gitconfig, and git stops on that; HQ's repos carry their own identity.
            "GIT_CONFIG_GLOBAL": "/dev/null",
        ]
        var writable = [documentsOnly ? scratch.appending(path: "docs", directoryHint: .isDirectory) : scratch]
        // The notes of earlier tasks: read by every role, written by HQ.
        var readOnly = documentsOnly ? [scratch.appending(path: "notes", directoryHint: .isDirectory)] : []
        let skills = skills(for: request)
        var gstackLoaded = false
        var tools = BrainFence.tools(tools(for: request), on: request.brain, request.purpose)
        if !skills.isEmpty, let gstack = config.gstack, let home = try? gstackHome(for: request) {
            // A gstack phase (spikes S1, S4): the install read only, the project's gstack home, the Skill tool.
            readOnly.append(gstack.install.root)
            gstackLoaded = true
            writable.append(home)
            variables["GSTACK_HOME"] = home.path
            tools.insert("Skill")
        }
        var scope = RunScope(
            goal: request.goal, task: request.task, employee: request.role, tools: tools,
            worktree: request.workingDirectory, writable: writable, readOnly: readOnly,
            gstackBin: gstackLoaded ? config.gstack?.install.root.appending(path: "bin") : nil,
            toolchain: Toolchain.detect(in: request.workingDirectory), variables: variables,
            listenerFolder: store.paths.run, worktreeWritable: !documentsOnly)
        scope.sites = request.training
        scope.unattended = request.training != nil
        scope.offline = CompanyRules.offlineRoles.contains(request.role)
        if let repo = try? project(of: request.goal) {
            (scope.leftOut, scope.source) = (repo.leftOut ?? LeftOut(), repo.source)
            scope.allowedFiles = (try? store.allowedFiles(goal: request.goal, task: request.task)) ?? []
        }
        scope.skills = gstackLoaded ? Set(skills.map { "\(SkillMap.plugin):\($0)" }) : []
        return scope
    }

    /// HQ's copy of the owner's project, for a goal that works in one.
    func project(of goal: String) throws -> GoalRepo? {
        guard let record = try store.goal(goal), record.workspaceKind != .none, let json = record.repoJson else {
            return nil
        }
        return try JSONDecoder().decode(GoalRepo.self, from: Data(json.utf8))
    }

    /// A goal's scratch folder; a training session's own folder is all it has.
    func scratch(for request: RunRequest) -> URL {
        request.training == nil
            ? store.paths.scratch.appending(path: request.goal, directoryHint: .isDirectory) : request.workingDirectory
    }

    /// The phase a run belongs to: planning, review and QA have their own; work runs carry their task's.
    static func phase(of request: RunRequest) -> Phase? {
        switch request.purpose {
        case .work: request.phase
        case .review: .review
        case .qa: .test
        case .plan, .meeting, .canary, .training: nil
        }
    }

    /// The gstack skills a run calls: its phase's, on its card and installed. Planning keeps HQ's own prompt.
    func skills(for request: RunRequest) -> [String] {
        guard request.brain == .claudeCode, let phase = Self.phase(of: request) else { return [] }
        return SkillMap.skills(for: phase, card: config.staff.cards[request.role], install: config.gstack?.install)
    }

    /// The card's skills for the run's phase that aren't installed: those steps follow the card's checklist.
    func fallbacks(for request: RunRequest) -> [String] {
        guard let phase = Self.phase(of: request), let card = config.staff.cards[request.role] else { return [] }
        if config.gstack == nil || request.brain != .claudeCode {
            return (SkillMap.phases[phase] ?? []).filter { card.skills.contains($0) }
        }
        return SkillMap.missing(for: phase, card: card, install: config.gstack?.install)
    }

    /// One gstack home per project, so its learnings stay with that project's goals.
    func gstackHome(for request: RunRequest) throws -> URL {
        let project = try store.read { db in
            try String.fetchOne(db, sql: "SELECT project FROM goals WHERE id = ?", arguments: [request.goal])
        }
        return try GstackPlugin.home(project: project ?? "default", scratch: store.paths.scratch)
    }

    /// The most each kind of run may use, whatever the card says: planning and meetings only read (and search,
    /// for Web roles); reviews and QA read and run the toolchain; work gets the card's tools.
    static func ceiling(_ purpose: RunPurpose) -> Set<String>? {
        switch purpose {
        case .work: nil
        case .review, .qa: OrchestratorConfig.readTools.union(["Bash", "WebSearch", "WebFetch"])
        case .plan, .meeting: OrchestratorConfig.readTools.union(["WebSearch", "WebFetch"])
        case .canary: OrchestratorConfig.readTools
        case .training: OrchestratorConfig.readTools.union(["Edit", "Write"])
        }
    }

    /// A run's tools: its card's, within the purpose's ceiling, or the purpose defaults for a role with no card.
    func tools(for request: RunRequest) -> Set<String> {
        if let sites = request.training {
            // The same for every card: its own folder to write in, and the official sites. The lead only reads.
            let own = Self.ceiling(request.purpose == .training ? .training : .canary) ?? []
            let reads =
                request.purpose == .training && !sites.isEmpty && !CompanyRules.offlineRoles.contains(request.role)
            return reads ? own.union(["WebFetch"]) : own
        }
        guard let card = config.staff.cards[request.role] else {
            return config.tools[request.purpose] ?? OrchestratorConfig.readTools
        }
        let refused = (try? store.webRefusal(goal: request.goal)).flatMap { $0 } != nil
        let own =
            refused || CompanyRules.offlineRoles.contains(card.role)
            ? card.tools.subtracting(Permission.web.tools) : card.tools
        guard let ceiling = Self.ceiling(request.purpose) else { return own }
        let extra: Set<String> = writesFindings(request) ? ["Edit", "Write"] : []
        return own.intersection(ceiling.union(extra))
    }

    /// A goal's own review or test task by a role with D writes its findings as a document, and nothing else.
    func writesFindings(_ request: RunRequest) -> Bool {
        let own = [(RunPurpose.review, Phase.review), (.qa, .test)].contains {
            $0 == request.purpose && $1 == request.phase
        }
        return own && config.staff.cards[request.role]?.permissions.contains(.documents) == true
    }

    /// What the run is told about its phase's gstack skills, or nil when the phase has none.
    static func skillNote(_ skills: [String], _ fallbacks: [String]) -> String? {
        var lines: [String] = []
        if !skills.isEmpty {
            lines.append(
                "For this task, run these gstack skills with the Skill tool, in order: "
                    + skills.map { "`\($0)`" }.joined(separator: ", ")
                    + ". Keep HQ's hand-back format, and never push, open pull requests or deploy, "
                    + "whatever a skill says.")
        }
        if !fallbacks.isEmpty {
            lines.append(
                "These gstack skills aren't installed: " + fallbacks.joined(separator: ", ")
                    + ". Use your card's Fallback checklist for those steps, and say so in your hand-back.")
        }
        return lines.isEmpty ? nil : "## gstack for this task\n\n" + lines.joined(separator: "\n")
    }

    /// The CLI's own limits for the run, matching the gate's scope: the role's tools, the goal's scratch folder
    /// as the only writable root outside the worktree, no network, and the run's variables.
    func limits(for scope: RunScope) -> RunLimits {
        var limits = RunLimits(
            tools: scope.tools.sorted(), readOnly: scope.readOnly.filter { $0 != scope.worktree },
            writable: scope.writable.filter { $0 != scope.worktree },
            environment: scope.variables.filter { $0.key != "PWD" })
        limits.worktreeWritable = scope.worktreeWritable
        limits.model = config.staff.cards[scope.employee]?.model
        limits.systemPrompt = config.staff.systemPrompt(for: scope.employee)
        if !scope.skills.isEmpty, let plugin = config.gstack?.folder { limits.pluginDirs = [plugin] }
        return limits
    }

    /// The notes key of the goal's workspace: the owner's folder, or the project for HQ's own work repos.
    func workspaceKey(goal: String) throws -> String? {
        try store.read { db -> String? in
            guard
                let row = try Row.fetchOne(
                    db, sql: "SELECT project, workspace_path FROM goals WHERE id = ?",
                    arguments: [goal])
            else { return nil }
            let path: String? = row["workspace_path"]
            let project: String = row["project"]
            return path ?? "project:\(project)"
        }
    }

    /// A temporary copy's first words: the card, the handbook and the notes that follow are its onboarding pack.
    static func copyNote(_ request: RunRequest) -> String? {
        guard let employee = request.employee, employee != request.role else { return nil }
        return """
            ## You're new here

            You're \(employee), a temporary copy hired because this role has a lot to do. You know what the role \
            knows: the notes below are its own. Another copy may be working in the same project, so keep to your \
            task's files.
            """
    }

    /// The role's own notes and the workspace's, newest last, for every run but the canary.
    func memory(for request: RunRequest) throws -> [String?] {
        guard request.purpose != .canary else { return [] }
        let notes = MemoryNotes(dataRoot: store.paths.dataRoot)
        let workspace = try workspaceKey(goal: request.goal).flatMap {
            notes.section("Notes about this workspace", notes.workspace($0))
        }
        return [
            Self.copyNote(request), notes.section("Precedents: the owner's earlier calls", notes.precedents),
            notes.section("Your notes from earlier tasks", notes.role(request.role)), workspace,
        ]
    }
}
