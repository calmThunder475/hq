import Foundation
import HQBuilding
import HQCompany
import HQModel
import HQRuntime

/// The Staff window: what it shows, and the owner's actions in it.
extension AppModel {
    func pullStaff(_ office: Office) async {
        if let read = try? await office.names() {
            let keyed = Dictionary(read.map { (Roster.key($0.key), $0.value) }) { first, _ in first }
            if keyed != names { names = keyed }
        }
        guard staffShown || showNewGoal, let page = try? await office.staffPage(), page != staff else { return }
        staff = page
    }

    func readStaff() async {
        guard let office, let page = try? await office.staffPage() else { return }
        staff = page
    }

    func hire(_ role: String) {
        act("Nobody was hired") { try await $0.hire(role) }
    }

    func release(_ person: StaffPage.Person) {
        act("\(person.name) is still here", done: "\(person.name) has left.") { try await $0.release(person.id) }
    }

    func rename(_ person: StaffPage.Person, to name: String) {
        act("The name couldn't be changed") { try await $0.rename(person.id, to: name) }
    }

    func revoke(_ grant: StaffPage.Grant) {
        act("That permission is still there") { try await $0.revoke(grant: grant.id) }
    }

    func setPriority(_ priority: ProjectPriority, of project: Project) {
        act("The priority couldn't be changed") { try await $0.setProject(project.name, priority: priority) }
    }

    func cardText(_ role: String) -> String { office.flatMap { try? $0.cardText(role) } ?? "" }

    func cardProblems(_ text: String, role: String) -> [String] { office?.problems(in: text, role: role) ?? [] }

    func saveCard(_ role: String, _ text: String) {
        act("The role card wasn't saved", done: "Role card saved. Tasks that start from now on use it.") {
            try await $0.saveCard(role, text)
        }
    }

    var handbookText: String { office?.handbookText ?? "" }

    func saveHandbook(_ text: String) {
        act("The handbook wasn't saved", done: "Handbook saved. Tasks that start from now on use it.") {
            try await $0.saveHandbook(text)
        }
    }
}
