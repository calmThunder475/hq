import HQBuilding
import HQCompany
import HQModel
import HQRuntime
import SwiftUI

/// One employee: their name and look, hiring and letting go, what they may always do, and their role's card.
struct StaffDetail: View {
    let model: AppModel
    let person: StaffPage.Person
    @Binding var draft: String?
    @State private var name = ""
    @State private var saved = ""
    @State private var isAsking = false

    private var grants: [StaffPage.Grant] { model.staff.grants.filter { $0.role == person.role } }
    private var worker: Worker? { model.building?.workers[Roster.key(person.id)] }
    private var text: String { draft ?? saved }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            nameAndLook
            if person.permanent { LevelLine(person: person) }
            staffing
            BrainChoice(person: person, brains: model.staff.brains) { model.setBrain($0, for: person.role) }
            if !grants.isEmpty { always }
            Divider()
            card
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            name = person.name
            saved = model.cardText(person.role)
        }
        .confirmationDialog("Let \(person.name) go?", isPresented: $isAsking) {
            Button("Pause the task and let them go") { model.release(person) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "They are on \u{201C}\(person.task ?? "")\u{201D}. HQ pauses it first and keeps the work. "
                    + "When you resume it, someone else goes on with it.")
        }
    }

    private var nameAndLook: some View {
        HStack(spacing: 8) {
            TextField("Name", text: $name).textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                .onSubmit { model.rename(person, to: name.trimmed) }
                .accessibilityIdentifier("staff-name")
            if name.trimmed != person.name, !name.trimmed.isEmpty {
                Button("Rename") { model.rename(person, to: name.trimmed) }
            }
            Spacer()
            if let worker {
                Picker("Look", selection: Binding(get: { worker.look }, set: { model.setLook($0, for: worker.id) })) {
                    Text("Person").tag(Look.human)
                    Text("Robot").tag(Look.toolbot)
                }
                .pickerStyle(.segmented).fixedSize()
                .help("Only how they are drawn. Their work, brain and permissions stay the same.")
            }
        }
    }

    private var staffing: some View {
        let full = model.staff.whyNoHire(person.role)
        return HStack(spacing: 8) {
            Button("Hire another") { model.hire(person.role) }
                .disabled(full != nil).help(full ?? "A temporary \(person.roleName) with the same role card.")
                .accessibilityIdentifier("hire")
            if !person.permanent {
                Button("Let them go") {
                    if person.task == nil || person.status == .paused { model.release(person) } else { isAsking = true }
                }
                .accessibilityIdentifier("release")
            }
        }
        .controlSize(.small)
    }

    private var always: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Always allowed").font(Theme.headline)
            ForEach(grants) { grant in
                HStack(alignment: .firstTextBaseline) {
                    Text(grant.text).font(Theme.mono).textSelection(.enabled)
                    Spacer()
                    Button("Ask me again") { model.revoke(grant) }.controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder private var card: some View {
        let problems = draft.map { model.cardProblems($0, role: person.role) } ?? person.cardProblem.map { [$0] } ?? []
        HStack(alignment: .firstTextBaseline) {
            Text("Role card").font(Theme.headline)
            Text(person.roleName).font(Theme.label).foregroundStyle(Theme.textMuted)
            Spacer()
            if draft != nil { Button("Undo changes") { draft = nil }.controlSize(.small) }
            Button("Save role card") {
                model.saveCard(person.role, text)
                (saved, draft) = (text, nil)
            }
            .mainButton().controlSize(.small)
            .disabled(draft == nil || !problems.isEmpty)
            .help(draft == nil ? "Nothing has changed." : problems.isEmpty ? "" : "Correct the mistakes below first.")
            .accessibilityIdentifier("save-card")
        }
        TextEditor(text: Binding(get: { text }, set: { draft = $0 == saved ? nil : $0 }))
            .font(Theme.mono).scrollContentBackground(.hidden).padding(4)
            .background(Theme.surfaceRaised, in: .rect(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.separator))
            .accessibilityLabel("Role card")
            .accessibilityIdentifier("role-card")
        ForEach(problems, id: \.self) { problem in
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(Theme.mono).foregroundStyle(Theme.brick)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The role's brain, from the Ready ones; the CEO and the reviewers have none to choose.
struct BrainChoice: View {
    let person: StaffPage.Person
    let brains: [Brain]
    let choose: (Brain) -> Void

    /// The main brain, the other Ready ones, and the one it has when that isn't Ready now.
    var choices: [Brain] {
        guard person.brainLock == nil else { return [person.works] }
        return brains.contains(person.works) ? brains : brains + [person.works]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Brain", selection: Binding(get: { person.works }, set: choose)) {
                ForEach(choices, id: \.self) { brain in
                    let isKnown = brains.contains(brain) || person.brainLock != nil
                    Text(isKnown ? brain.title : "\(brain.title) (not ready)").tag(brain)
                }
            }
            .fixedSize().disabled(choices.count < 2)
            .accessibilityIdentifier("staff-brain")
            Text(note).font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
        }
    }

    var note: String {
        if let lock = person.brainLock { return lock }
        if choices.count < 2 { return "Turn on another brain in Settings, Models, to choose it here." }
        let web = brains.contains(.claudeCode) ? " Tasks that need the web stay on Claude Code." : ""
        return "For every \(person.roleName).\(web)"
    }
}

/// Settings → Handbook: the rules everyone gets.
struct HandbookSettings: View {
    let model: AppModel
    @State private var text = ""
    @State private var saved = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Every employee reads this before each task.").font(Theme.body).foregroundStyle(Theme.textMuted)
            TextEditor(text: $text)
                .font(Theme.mono).scrollContentBackground(.hidden).padding(4)
                .background(Theme.surfaceRaised, in: .rect(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.separator))
                .accessibilityLabel("Handbook")
                .accessibilityIdentifier("handbook")
            HStack {
                Spacer()
                Button("Undo changes") { text = saved }.disabled(text == saved)
                Button("Save handbook") {
                    model.saveHandbook(text)
                    saved = text
                }
                .mainButton()
                .disabled(text == saved || text.trimmed.isEmpty)
                .help(
                    text.trimmed.isEmpty ? "The handbook can't be empty." : text == saved ? "Nothing has changed." : "")
            }
        }
        .padding(16)
        .frame(width: 620, height: 480)
        .onAppear {
            saved = model.handbookText
            text = saved
        }
    }
}
