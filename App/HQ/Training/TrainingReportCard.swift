import HQCompany
import HQRuntime
import SwiftUI

/// Monday's Training report in the Inbox: every proposed change with its own Approve and Reject, then what each person
/// did. Changes of wording the CEO made are listed too; permissions and guardrails wait for the owner's Approve.
struct TrainingReportCard: View {
    let report: TrainingReport
    var actions = TrainingActions()
    var opensAll = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.lamp)
                .accessibilityLabel("Needs you")
            VStack(alignment: .leading, spacing: 8) {
                Text("The Training report is here").font(Theme.headline)
                Text(summary).font(Theme.body)
                if let behind = report.behind { muted(behind) }
                ForEach(report.proposals) { change in
                    ProposalRow(change: change, isOpen: opensAll) { actions.answer(change.id ?? 0, $0) }
                }
                if !report.byCEO.isEmpty {
                    muted("The CEO answered \(report.byCEO.count == 1 ? "1 change" : "\(report.byCEO.count) changes"):")
                    ForEach(report.byCEO) { change in
                        muted(
                            "\(change.state == .approved ? "Made" : "Turned down"), \(StaffWords.role(change.role)): "
                                + (change.after.isEmpty ? "took out \u{201C}\(change.before)\u{201D}" : change.after))
                    }
                    muted("Decided by the CEO, in this Inbox, has the reasons and Overturn.")
                }
                if !report.newDrills.isEmpty {
                    muted(
                        "New exercises for approved changes: "
                            + report.newDrills.map { "\(StaffWords.role($0.role)) (\($0.why))" }.formatted() + ".")
                }
                Divider()
                ForEach(report.lines) { line in
                    TrainingLineRow(line: line, isOpen: opensAll) { actions.revert(line.id) }
                }
                Button("Done reading") { actions.close() }.controlSize(.small)
                    .help(report.proposals.isEmpty ? "" : "Changes without an answer come back next Monday.")
                    .accessibilityIdentifier("training-done")
            }
        }
        .padding(.vertical, 8)
    }

    private var summary: String {
        let people = Set(report.lines.map(\.session.employeeId)).count
        let trained = people == 1 ? "1 person trained." : "\(people) people trained."
        let changes = report.proposals.count
        guard changes > 0 else { return trained + " No changes to decide on." }
        return trained + (changes == 1 ? " 1 change needs your answer." : " \(changes) changes need your answer.")
    }

    private func muted(_ text: String) -> some View {
        Text(text).font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
    }
}

enum StaffWords {
    static let capitals: Set<String> = ["ceo", "hr", "ml", "qa", "seo", "ui", "ux"]

    /// "qa-engineer" as "QA engineer".
    static func role(_ slug: String) -> String {
        let words = slug.split(separator: "-").map { capitals.contains(String($0)) ? $0.uppercased() : String($0) }
            .joined(separator: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

struct ProposalRow: View {
    let change: CardProposal
    @State var isOpen = false
    let answer: (Bool) -> Void

    private var place: String {
        change.target == .handbook ? "the handbook, for everyone" : "\(StaffWords.role(change.role))'s role card"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Change \(place)").font(Theme.body.weight(.semibold))
            Text(change.why).font(Theme.body).fixedSize(horizontal: false, vertical: true)
            if let why = change.ownerWhy {
                Text(why).font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(
                    horizontal: false, vertical: true)
            }
            DisclosureGroup("Before and after", isExpanded: $isOpen) {
                VStack(alignment: .leading, spacing: 4) {
                    if !change.before.isEmpty { side("Before", change.before) }
                    side(change.before.isEmpty ? "Added at the end" : "After", change.after)
                }
                .padding(.top, 4)
            }
            .font(Theme.label)
            HStack {
                Button("Approve") { answer(true) }.accessibilityIdentifier("approve-change")
                Button("Reject") { answer(false) }.accessibilityIdentifier("reject-change")
            }
            .controlSize(.small)
        }
        .accessibilityElement(children: .contain)
    }

    private func side(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.label).foregroundStyle(Theme.textMuted)
            Text(text).font(Theme.mono).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceRaised, in: .rect(cornerRadius: 4))
        }
    }
}

struct TrainingLineRow: View {
    let line: TrainingReport.Line
    @State var isOpen = false
    let revert: () -> Void

    private var tidied: Bool { line.session.notesBefore != nil && line.session.notesBefore != line.session.notesAfter }

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(line.session.learned, id: \.self) { Text("Learned: \($0)") }
                ForEach(line.scores, id: \.drill) { score in
                    Text("\(score.title): \(score.score.formatted()) of 10. \(score.why)")
                }
                if tidied {
                    HStack {
                        Text(
                            line.session.notesReverted
                                ? "Notes put back."
                                : "Tidied their notes: \(line.session.notesBefore?.count ?? 0) before, "
                                    + "\(line.session.notesAfter?.count ?? 0) after.")
                        if !line.session.notesReverted {
                            Button("Put the old notes back") { revert() }.controlSize(.small)
                        }
                    }
                }
            }
            .font(Theme.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4).frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack {
                Text(line.name).font(Theme.body)
                Spacer()
                if !line.scores.isEmpty {
                    let mean = line.scores.map(\.score).reduce(0, +) / Double(line.scores.count)
                    Text("\(mean.formatted(.number.precision(.fractionLength(1)))) of 10").font(Theme.label)
                        .foregroundStyle(Theme.textMuted).monospacedDigit()
                }
            }
        }
    }
}
