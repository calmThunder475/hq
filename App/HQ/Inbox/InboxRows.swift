import HQRuntime
import SwiftUI

/// A question or a meeting's decision card: one button per option, or an answer of the owner's own.
struct QuestionRow: View {
    let question: PendingQuestion
    let answer: (String) -> Void
    @State private var other = ""
    @Environment(AppModel.self) private var model: AppModel?

    /// Who asks, when it's one person.
    private var asker: String? { model?.snapshot.items.first { $0.id == question.id }?.role }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.lamp)
                .accessibilityLabel("Needs you")
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if let asker { Face(who: asker) }
                    Text(question.heading).font(Theme.headline)
                }
                Text(question.about).font(Theme.label).foregroundStyle(Theme.textMuted)
                Text(question.text).font(Theme.body).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(question.options, id: \.self) { option in
                    HStack(alignment: .firstTextBaseline) {
                        choice(option)
                        Text(detail(option)).font(Theme.label).foregroundStyle(Theme.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        if question.recommended == label(option) {
                            Text("Recommended").font(Theme.label)
                                .padding(.horizontal, 4).background(Theme.surfaceRaised, in: .rect(cornerRadius: 4))
                        }
                    }
                }
                HStack {
                    TextField(question.options.isEmpty ? "Your answer" : "Something else…", text: $other)
                        .textFieldStyle(.roundedBorder)
                    Button("Send answer") { answer(other.trimmed) }
                        .controlSize(.small).disabled(other.trimmed.isEmpty)
                    if let again = question.anotherRound(other.trimmed) {
                        Button("Ask another round") { answer(again) }
                            .controlSize(.small).disabled(other.trimmed.isEmpty)
                            .help("The team answers your question first, and you get a new card.")
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("question-\(question.id)")
    }

    /// The recommendation is the card's one prominent button when it comes first.
    @ViewBuilder private func choice(_ option: String) -> some View {
        let button = Button(Self.verb(label(option))) { answer(option) }.controlSize(.small)
        if question.recommended == label(option), option == question.options.first {
            button.mainButton()
        } else {
            button
        }
    }

    /// "Choose A", but "Try again" and "Yes" as they are.
    static func verb(_ label: String) -> String {
        label.contains(" ") || ["Yes", "No"].contains(label) ? label : "Choose \(label)"
    }

    /// What follows the label; nothing for an option that is only a label.
    func detail(_ option: String) -> String {
        option.components(separatedBy: ": ").dropFirst().joined(separator: ": ")
    }

    /// "A" from "A: SQLite".
    func label(_ option: String) -> String {
        option.components(separatedBy: ": ").first ?? option
    }
}

struct PlanApprovalRow: View {
    let goal: GoalSummary
    let approve: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.lamp)
                .accessibilityLabel("Needs you")
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Face(who: "ceo")
                    Text("The CEO's plan for \u{201C}\(goal.title)\u{201D} is ready").font(Theme.headline)
                }
                Text(goal.approvalReason ?? "It waits for you before anyone starts.").font(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
                if !goal.webTasks.isEmpty {
                    Text("Approving it also lets these tasks use the web: \(goal.webTasks.formatted()).")
                        .font(Theme.body).fixedSize(horizontal: false, vertical: true)
                }
                Button("Approve plan") { approve() }.controlSize(.small)
            }
        }
        .padding(.vertical, 8)
    }
}

/// A finished goal waits for the owner's Merge or Discard, which are in its Report.
struct ReportRow: View {
    let report: OwnerItem
    let open: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.lamp)
                .accessibilityLabel("Needs you")
            VStack(alignment: .leading, spacing: 6) {
                Text("\u{201C}\(report.title)\u{201D} is ready to merge").font(Theme.headline)
                Text("Read the Report, then merge or discard the work.").font(Theme.body)
                Button("Open the Report") { open() }.controlSize(.small)
                    .accessibilityIdentifier("open-report")
            }
        }
        .padding(.vertical, 8)
    }
}
