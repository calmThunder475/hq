import HQBuilding
import HQRuntime
import SwiftUI

/// The Activity page's rows. Read only while the page is on screen.
@MainActor @Observable
final class ActivityModel {
    static let page = 60
    var kind: ActivityEntry.Kind?
    var entries: [ActivityEntry] = []
    var hasMore = false
    var isRead = false

    /// Something new arrives at the top; what the owner scrolled down to stays.
    func pull(_ office: Office) async {
        let wanted = kind
        guard let newest = try? await office.activity(wanted, limit: Self.page), wanted == kind else { return }
        isRead = true
        guard newest.first?.id != entries.first?.id || entries.isEmpty else { return }
        if let known = entries.first?.id, let place = newest.firstIndex(where: { $0.id == known }) {
            entries = newest[..<place] + entries
        } else {
            (entries, hasMore) = (newest, newest.count == Self.page)
        }
    }

    func readMore(_ office: Office) async {
        let wanted = kind
        let next = try? await office.activity(wanted, before: entries.last?.id, limit: Self.page)
        guard let next, wanted == kind else { return }
        entries += next.filter { new in new.id < entries.last?.id ?? .max }
        hasMore = next.count == Self.page
    }

    func show(_ kind: ActivityEntry.Kind?) {
        (self.kind, entries, hasMore, isRead) = (kind, [], false, false)
    }
}

/// What happened in the company, day by day.
struct ActivityView: View {
    let model: AppModel
    private var activity: ActivityModel { model.activity }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("Show", selection: Binding(get: { activity.kind }, set: { show($0) })) {
                Text("Everything").tag(ActivityEntry.Kind?.none)
                ForEach(ActivityEntry.Kind.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .padding(16)
            .accessibilityIdentifier("activity-kind")
            Divider()
            if activity.entries.isEmpty {
                ContentUnavailableView(
                    activity.isRead ? "Nothing yet. What your team does lands here." : "Reading…",
                    systemImage: "clock"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
        .task {
            guard let office = model.office else { return }
            await activity.pull(office)
        }
    }

    private func show(_ kind: ActivityEntry.Kind?) {
        activity.show(kind)
        guard let office = model.office else { return }
        Task { await activity.pull(office) }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Self.days(activity.entries), id: \.day) { day in
                    Text(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(Theme.section).padding(.top, 16).padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(day.entries) { ActivityRow(entry: $0, model: model) }
                }
                if activity.hasMore, let office = model.office {
                    Button("Show earlier") { Task { await activity.readMore(office) } }
                        .buttonStyle(TextButton()).padding(.vertical, 12)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("activity")
    }

    static func days(_ entries: [ActivityEntry]) -> [(day: Date, entries: [ActivityEntry])] {
        Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }.map { (day: $0.key, entries: $0.value) }
    }
}

struct ActivityRow: View {
    let entry: ActivityEntry
    let model: AppModel

    private var worker: Worker? { entry.employee.flatMap { model.building?.workers[Roster.key($0)] } }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(entry.date.formatted(date: .omitted, time: .shortened)).font(Theme.mono)
                .foregroundStyle(Theme.textMuted).frame(width: 56, alignment: .trailing)
            Image(systemName: entry.kind.symbol)
                .foregroundStyle(entry.kind == .trouble ? Theme.brick : Theme.textMuted).frame(width: 16)
                .accessibilityLabel(entry.kind.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.text).font(Theme.body).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if let worker {
                        Button(OfficeWords.name(of: worker, in: model.names)) { model.choose(worker.id) }
                            .buttonStyle(TextButton()).help("Show them in the office")
                    }
                    if entry.kind != .goals, let goal = entry.goalTitle { Text(goal).lineLimit(1) }
                }
                .font(Theme.label).foregroundStyle(Theme.textMuted)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("activity-\(entry.id)")
    }
}

extension ActivityEntry.Kind {
    var title: String {
        switch self {
        case .goals: "Goals"
        case .tasks: "Tasks"
        case .people: "People"
        case .decisions: "Decisions"
        case .trouble: "Problems"
        }
    }
    var symbol: String {
        switch self {
        case .goals: "flag"
        case .tasks: "checklist"
        case .people: "person.2"
        case .decisions: "arrow.triangle.branch"
        case .trouble: "exclamationmark.triangle.fill"
        }
    }
}
