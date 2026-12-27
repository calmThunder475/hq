import HQCompany
import HQModel
import HQRuntime
import SwiftUI

/// The Staff window: who works here, how busy each department is, and who came and went.
struct StaffWindow: View {
    enum Page: String, CaseIterable, Identifiable {
        case people = "People"
        case workload = "Workload"
        case history = "History"
        var id: String { rawValue }
    }

    let model: AppModel
    @State var page = Page.people

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.staff.headline).font(Theme.section).monospacedDigit()
                    .accessibilityIdentifier("headcount")
                Spacer()
                Picker("Page", selection: $page) {
                    ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .accessibilityIdentifier("staff-page")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            if let notice = model.notice {
                Text(notice).font(Theme.label).foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
            Divider()
            switch page {
            case .people: StaffPeople(model: model)
            case .workload: ScrollView { WorkloadPage(page: model.staff, setPriority: model.setPriority) }
            case .history: StaffHistory(changes: model.staff.history)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
        .task {
            model.staffShown = true
            await model.readStaff()
        }
        .onDisappear { model.staffShown = false }
    }
}

struct StaffPeople: View {
    let model: AppModel
    @State var chosen: String?
    /// Cards being edited, so choosing someone else never loses a change.
    @State private var drafts: [String: String] = [:]

    private var person: StaffPage.Person? { model.staff.groups.flatMap(\.people).first { $0.id == chosen } }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(selection: $chosen) {
                    ForEach(model.staff.groups) { group in
                        Section {
                            ForEach(group.people) { StaffRow(person: $0).tag($0.id) }
                        } header: {
                            Text("\(group.department.title) · \(group.people.count)").font(Theme.label)
                                .monospacedDigit()
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .accessibilityIdentifier("staff")
                Divider()
                ToolsFound(checks: model.checks)
            }
            .frame(minWidth: 300, idealWidth: 380, maxHeight: .infinity)
            Group {
                if let person {
                    StaffDetail(model: model, person: person, draft: $drafts[person.role]).id(person.id)
                } else {
                    ContentUnavailableView("Choose someone to see their role card.", systemImage: "person.2")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 400, maxHeight: .infinity)
        }
    }
}

struct StaffRow: View {
    let person: StaffPage.Person

    var body: some View {
        let status = OfficeWords.status(person.status)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: status.symbol).foregroundStyle(status.tint).frame(width: 16)
                .accessibilityHidden(true)
            Face(who: person.id).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(person.name).font(Theme.headline)
                    if !person.permanent {
                        Text("Temporary").font(Theme.label).padding(.horizontal, 4)
                            .background(Theme.surfaceRaised, in: .rect(cornerRadius: 4))
                    }
                }
                Text(line(status.word)).font(Theme.label).foregroundStyle(Theme.textMuted).lineLimit(1)
                if person.cardProblem != nil {
                    Label("Their role card has a mistake", systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.label).foregroundStyle(Theme.brick)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("staff-\(person.id)")
    }

    private func line(_ status: String) -> String {
        let role = person.name.hasPrefix(person.roleName) ? nil : person.roleName
        return [role, person.task.map { "\(status): \($0)" } ?? status, person.brain].compactMap(\.self)
            .joined(separator: " · ")
    }
}

/// The programs the staff run on, as the readiness check found them.
struct ToolsFound: View {
    let checks: [ReadinessCheck]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(checks.filter { [.claude, .gstack].contains($0.kind) }) { check in
                Label {
                    Text(check.detail).font(Theme.label).foregroundStyle(Theme.textMuted).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: check.passed ? "checkmark.circle" : "exclamationmark.triangle.fill")
                        .foregroundStyle(check.passed ? Theme.textMuted : Theme.brick)
                        .accessibilityLabel(check.passed ? "Found" : "Problem")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }
}

struct StaffHistory: View {
    let changes: [Company.Change]

    var body: some View {
        if changes.isEmpty {
            ContentUnavailableView("Nobody has come or gone yet.", systemImage: "door.left.hand.open")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(changes) { change in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: change.kind == .hired ? "arrow.right.to.line" : "arrow.left.to.line")
                        .foregroundStyle(Theme.textMuted).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(change.name) \(change.kind == .hired ? "joined" : "left")").font(Theme.headline)
                        Text(change.why).font(Theme.label).foregroundStyle(Theme.textMuted)
                    }
                    Spacer()
                    Text(change.date, format: .dateTime.day().month().hour().minute())
                        .font(Theme.label).foregroundStyle(Theme.textMuted).monospacedDigit()
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
            .scrollContentBackground(.hidden)
            .accessibilityIdentifier("staff-history")
        }
    }
}

extension OfficeWords {
    static func status(_ status: StaffPage.Status) -> Status {
        switch status {
        case .working: Status(word: "Working", symbol: "circle.fill", tint: Theme.fern)
        case .waiting: Status(word: "Waiting for you", symbol: "exclamationmark.circle.fill", tint: Theme.lamp)
        case .stuck: Status(word: "Stuck", symbol: "exclamationmark.triangle.fill", tint: Theme.brick)
        case .paused: Status(word: "Paused", symbol: "pause.circle")
        case .asleep: Status(word: "Asleep until the limit resets", symbol: "moon.zzz.fill", tint: Theme.info)
        case .free: Status(word: "Free", symbol: "circle")
        }
    }
}
