import AppKit
import HQCompany
import HQGit
import HQModel
import HQOrchestrator
import HQRuntime

/// What the New goal sheet starts with when a project's page opened it.
struct GoalDraft: Equatable {
    var title = ""
    var prompt = ""
    var project = Project.general
}

/// The owner's projects (owner change 23). Each call here is a click or a drop of the owner's.
extension AppModel {
    var projectOnPage: ProjectPage? { projects.first { $0.name == projectShown } ?? projects.first }

    /// The standard folder picker: HQ sees only what is picked here or dropped on the window.
    func chooseProject() {
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories) = (true, false, false)
        (panel.prompt, panel.message) = ("Choose", "Choose the folder of one project.")
        if panel.runModal() == .OK, let folder = panel.url { look(at: folder) }
    }

    /// Counts what is in the folder for the sheet that asks. Nothing is added before the sheet's button.
    func look(at folder: URL) {
        guard let office, !looksAtFolder else { return }
        looksAtFolder = true
        Task {
            do { projectOffer = try await office.offer(folder) } catch { notice = "\(error)" }
            looksAtFolder = false
        }
    }

    func addProject(_ offer: ProjectOffer, access: ProjectAccess) {
        act("The project couldn't be added") { [weak self] office in
            let name = try await office.addProject(offer, access: access)
            await self?.show(project: name)
        }
    }

    private func show(project: String) { (projectShown, section) = (project, .projects) }

    func setAccess(_ project: String, _ access: ProjectAccess) {
        act("The access couldn't be changed") { try await $0.setAccess(project, access) }
    }

    func refreshBrief(_ project: String) {
        act("HQ couldn't look at it again") { try await $0.refreshBrief(project) }
    }

    func removeProject(_ project: String) {
        act("The project couldn't be removed", done: "HQ forgot \u{201C}\(project)\u{201D}. The folder is as it was.") {
            try await $0.removeProject(project)
        }
    }

    func newGoal(in project: String, _ title: String = "", _ prompt: String = "") {
        goalDraft = GoalDraft(title: title, prompt: prompt, project: project)
        showNewGoal = true
    }
}

extension ProjectPage {
    /// The folder as the owner knows it: "~/Developer/Notes".
    var shortPath: String { (path as NSString).abbreviatingWithTildeInPath }

    var line: String {
        switch stage {
        case .reading: "Your team is reading it"
        case .waitsForYou: "Waits for you in the Inbox"
        case .ready: brief?.madeAt.map { "Read \($0.formatted(.relative(presentation: .named)))" } ?? "Ready"
        case .changed: "Changed since the brief. HQ reads it again soon."
        case .failed(let why): why
        case .gone: "The folder isn't there any more."
        }
    }

    var symbol: String {
        switch stage {
        case .reading: "circle.fill"
        case .waitsForYou: "exclamationmark.circle.fill"
        case .ready: "checkmark.circle.fill"
        case .changed: "clock"
        case .failed, .gone: "exclamationmark.triangle.fill"
        }
    }
}
