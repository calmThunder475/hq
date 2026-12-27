import HQModel
import SwiftUI

/// Settings → Approvals: who decides what. The first group can't be moved, here or anywhere else.
struct ApprovalSettings: View {
    let model: AppModel
    @State private var rights = DecisionRights()

    var body: some View {
        ApprovalForm(rights: $rights)
            .onAppear { rights = model.decisionRights }
            // "Next time ask me" may add a rule while this window is open.
            .onChange(of: model.decisionRights) { rights = model.decisionRights }
            .onChange(of: rights) { if rights != model.decisionRights { model.decisionRights = rights } }
    }
}

struct ApprovalForm: View {
    @Binding var rights: DecisionRights

    var body: some View {
        Form {
            Section {
                ForEach(DecisionTopic.all(.always), id: \.self) { topic in
                    Label(topic.title, systemImage: "lock").font(Theme.body)
                }
            } header: {
                Text("Always you")
            } footer: {
                note("HQ asks you every time, whatever an employee or the CEO says. No setting changes this.")
            }
            Section {
                ForEach(DecisionTopic.all(.important), id: \.self) { topic in
                    Picker(topic.title, selection: decider(topic)) {
                        Text("Ask me").tag(false)
                        Text("The CEO decides").tag(true)
                    }
                    .accessibilityIdentifier("decides-\(topic.rawValue)")
                }
                LabeledContent("A lot of usage is over") {
                    Stepper(value: $rights.usageThreshold, in: 200_000...10_000_000, step: 200_000) {
                        Text("\(rights.usageThreshold.formatted(.number.notation(.compactName))) tokens")
                            .monospacedDigit()
                    }
                }
                .accessibilityIdentifier("usage-threshold")
            } header: {
                Text("You, unless you hand it over")
            } footer: {
                note(
                    "The web is for reading public pages only. HQ never hires or lets go of a permanent employee by "
                        + "itself, so that one hasn't come up yet.")
            }
            Section {
                ForEach(DecisionTopic.all(.ceo), id: \.self) { Text($0.title).font(Theme.body) }
            } header: {
                Text("The CEO decides")
            } footer: {
                note("Each decision is in the Inbox under Decided by the CEO, with its reason.")
            }
            Section("Ask me about these too") {
                if rights.askMe.isEmpty {
                    note("Nothing yet. Press \u{201C}Next time ask me\u{201D} on a decision to add one.")
                }
                ForEach(rights.askMe) { rule in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.about.map { "Questions like \u{201C}\($0)\u{201D}" } ?? rule.topic.title)
                                .font(Theme.body).lineLimit(3)
                        }
                        Spacer()
                        Button("Remove") { rights.stopAsking(rule) }.controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 620)
    }

    private func decider(_ topic: DecisionTopic) -> Binding<Bool> {
        Binding(get: { rights.ceoDecides(topic) }, set: { rights.hand(topic, toCEO: $0) })
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.label).foregroundStyle(Theme.textMuted)
    }
}
