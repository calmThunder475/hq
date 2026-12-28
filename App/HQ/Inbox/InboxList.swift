import HQCompany
import HQOrchestrator
import HQRuntime
import SwiftUI

/// The Inbox: what waits for the owner, answered inline, and beside it what the CEO decided (owner change 13).
struct InboxList: View {
    @Bindable var model: AppModel

    var plans: [GoalSummary] { model.goals.filter { $0.state == .awaitingApproval } }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $model.inboxShowsCEO) {
                Text("Waiting for you").tag(false)
                Text("Decided by the CEO").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .padding(8)
            .accessibilityIdentifier("inbox-lists")
            Divider()
            if model.inboxShowsCEO {
                DecidedList(
                    decisions: model.decisions, overturn: { model.overturn($0) },
                    askNextTime: { model.askNextTime($0) })
            } else {
                waiting
            }
        }
    }

    @ViewBuilder private var waiting: some View {
        if model.waitingCount == 0, model.ownerNotices.isEmpty {
            EmptyPage(model.snapshot.emptyInbox(paused: model.pausedBecause), "tray", "New goal") {
                model.showNewGoal = true
            }
        } else {
            InboxCards(
                approvals: model.snapshot.approvals, questions: model.questions, plans: plans,
                answer: { model.answer($0, $1) }, answerQuestion: { model.answer(question: $0, $1) },
                approvePlan: { model.approvePlan($0) }, notices: model.ownerNotices,
                dismissNotice: { model.dismissOwnerNotice($0) },
                reports: model.snapshot.items.filter { $0.kind == .report }, openReport: { model.openReport($0) },
                focus: model.inboxFocus, training: model.training, trainingActions: model.trainingActions,
                budgets: model.goals.filter { $0.state == .budgetPaused }, budgetActions: model.budgetActions)
        }
    }
}

/// The Inbox's cards in a plain stack, not a `List` (trial-run finding 3): a macOS `List` is a table that caches
/// row heights, so two wrapping cards arriving in one update could keep a stale height and draw over each other.
/// A stack measures every card on every layout.
struct InboxCards: View {
    let approvals: [PendingApproval]
    let questions: [PendingQuestion]
    let plans: [GoalSummary]
    let answer: (String, ApprovalAnswer) -> Void
    let answerQuestion: (String, String) -> Void
    let approvePlan: (String) -> Void
    var notices: [OwnerNotice] = []
    var dismissNotice: (String) -> Void = { _ in }
    var reports: [OwnerItem] = []
    var openReport: (String) -> Void = { _ in }
    /// The card a parcel in the office asked for.
    var focus: String?
    var training: TrainingReport?
    var trainingActions = TrainingActions()
    /// Goals that used up their budget.
    var budgets: [GoalSummary] = []
    var budgetActions = BudgetActions()

    var body: some View {
        ScrollViewReader { reader in
            ScrollView { stack }
                .background(.background)
                .accessibilityIdentifier("inbox")
                .onChange(of: focus, initial: true) { focus.map { reader.scrollTo($0, anchor: .top) } }
        }
    }

    /// The card on top: its button is the page's prominent one.
    private var first: String? {
        approvals.first?.id ?? questions.first?.id ?? plans.first?.id ?? budgets.first?.id ?? reports.first?.id
    }

    /// Every card, measured in full: what the snapshot test renders.
    var stack: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(notices) { notice in NoticeRow(notice: notice) { dismissNotice(notice.id) } }
            ForEach(approvals) { approval in
                ApprovalRow(approval: approval) { answer(approval.id, $0) }.id(approval.id)
                    .environment(\.isMainCard, approval.id == first)
            }
            ForEach(questions) { question in
                QuestionRow(question: question) { answerQuestion(question.id, $0) }.id(question.id)
                    .environment(\.isMainCard, question.id == first)
            }
            ForEach(plans) { goal in
                PlanApprovalRow(goal: goal) { approvePlan(goal.id) }.id(goal.id)
                    .environment(\.isMainCard, goal.id == first)
            }
            ForEach(budgets) { goal in
                BudgetCard(goal: goal, actions: budgetActions).id(goal.id)
                    .environment(\.isMainCard, goal.id == first)
            }
            ForEach(reports) { report in
                ReportRow(report: report) { openReport(report.goal) }.id(report.id)
                    .environment(\.isMainCard, report.id == first)
            }
            if let training {
                TrainingReportCard(report: training, actions: trainingActions).id(TrainingBook.goal)
                    .environment(\.isMainCard, first == nil)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity)
    }
}

struct ApprovalRow: View {
    let approval: PendingApproval
    let answer: (ApprovalAnswer) -> Void

    var body: some View {
        NeedsYouCard(title: approval.headline, asker: approval.role) {
            Text(approval.summary).font(Theme.mono).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let why = approval.leftOut {
                Text("\(why). A yes is for this file and this task only.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let preview = approval.preview {
                Text(preview).font(Theme.mono).foregroundStyle(.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Preview of the change")
                    .accessibilityValue(preview)
            }
            HStack {
                Button("Allow once") { answer(.allowOnce) }.mainButton().accessibilityIdentifier("allow-once")
                if approval.pattern != nil {
                    Button("Always for this employee") { answer(.alwaysForEmployee) }
                }
                if !approval.domains.isEmpty {
                    Button("Allow \(approval.domains.joined(separator: ", ")) for this run") {
                        answer(.allowNetwork(domains: approval.domains))
                    }
                }
                Spacer(minLength: 0)
                Button("Deny", role: .destructive) { answer(.deny) }
            }
        }
    }
}
