import HQBuilding
import HQRuntime
import HQScene
import SwiftUI

/// The panel beside the office: who they are, then what they do now or what they did. The same for a person and a
/// robot.
struct EmployeeInspector: View {
    static let width: CGFloat = 300
    let model: AppModel
    let worker: Worker?
    private var hall: HallModel { model.hall }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let worker {
                InspectorHeader(model: model, worker: worker).padding(12)
                Picker("Show", selection: Bindable(model.inspector).page) {
                    ForEach(InspectorModel.Page.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .padding(.horizontal, 12).padding(.bottom, 12)
                .accessibilityIdentifier("inspector-pages")
                Divider()
                switch model.inspector.page {
                case .now: InspectorNow(model: model, worker: worker)
                case .watch:
                    WatchPane(office: model.office, employee: InspectorModel.staffID(worker.id))
                case .history: InspectorHistory(model: model)
                }
            } else {
                Text("Click someone in the office, or press ⌥⌘1–⌥⌘9.")
                    .font(Theme.body).foregroundStyle(Theme.textMuted).multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("inspector-empty")
            }
        }
        .controlSize(.small)
        .frame(width: Self.width, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surfaceRaised)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.separator).frame(width: 1) }
        .onExitCommand { close() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("employee-card")
    }

    private func close() {
        if worker == nil { model.inspector.isPinned = false } else { hall.closeCard() }
    }
}

struct InspectorHeader: View {
    let model: AppModel
    let worker: Worker
    private var hall: HallModel { model.hall }

    private var doing: Doing? {
        _ = hall.picture
        return hall.stage?.doing[worker.id]
    }

    var body: some View {
        let status = OfficeWords.status(doing)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Face(who: worker.id, size: 32)
                Text(OfficeWords.name(of: worker, in: model.names)).font(Theme.section)
                    .accessibilityIdentifier("employee-name")
                Spacer()
                Button("Close", systemImage: "xmark") { hall.closeCard() }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .help("Close (Esc)")
                    .accessibilityIdentifier("close-employee")
            }
            Text(worker.department.title + (worker.temporary ? " · Temporary" : ""))
                .font(Theme.label).foregroundStyle(Theme.textMuted)
            HStack {
                Label {
                    Text(status.word)
                } icon: {
                    Image(systemName: status.symbol).foregroundStyle(status.tint)
                }
                .font(Theme.body)
                .accessibilityIdentifier("employee-status")
                Spacer()
                Picker("Look", selection: Binding(get: { worker.look }, set: { model.setLook($0, for: worker.id) })) {
                    Text("Person").tag(Look.human)
                    Text("Robot").tag(Look.toolbot)
                }
                .labelsHidden().fixedSize()
                .help("Only how they are drawn. Their work, brain and permissions stay the same.")
                .accessibilityIdentifier("employee-look")
            }
        }
    }
}

/// The task they are on, or were on last: its log, its files, and a word to them.
struct InspectorNow: View {
    let model: AppModel
    let worker: Worker
    private var hall: HallModel { model.hall }

    private var job: OfficeScene.Job? {
        let mine = model.scene.jobs.filter { $0.worker == worker.id }
        return mine.first { $0.state != .planned } ?? mine.first
    }
    private var item: OwnerItem? {
        let mine = Set(model.scene.parcels.filter { $0.worker == worker.id }.map(\.id))
        return model.snapshot.items.first { mine.contains($0.id) }
    }
    private var isFollowing: Bool {
        _ = hall.picture
        return hall.stage?.following != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                if let now = model.inspector.now {
                    task(now)
                } else if model.inspector.isRead {
                    Text("No work yet. Tasks from your goals land here.")
                        .font(Theme.body).foregroundStyle(Theme.textMuted)
                        .accessibilityIdentifier("inspector-no-work")
                }
                if let job {
                    Toggle("Follow this task", isOn: Binding(get: { isFollowing }, set: { follow($0, job) }))
                        .help("The camera stays with the task when it goes to someone else.")
                        .accessibilityIdentifier("follow")
                }
                if let item {
                    Button(item.kind == .report ? "Open the Report" : "Answer in the Inbox") { model.open(item) }
                        .mainButton()
                        .accessibilityIdentifier("answer-employee")
                }
            }
            .padding(12)
            if let now = model.inspector.now {
                if let crash = now.crash { CrashCard(crash: crash).padding([.horizontal, .bottom], 12) }
                if !model.inspector.files.isEmpty {
                    FilesChanged(files: model.inspector.files).padding([.horizontal, .bottom], 12)
                }
                Divider()
                RunLog(now: now)
                if now.canStop || now.canWrite { MessageBox(model: model, now: now, name: name) }
            } else {
                Spacer(minLength: 0)
            }
        }
    }

    private var name: String { OfficeWords.name(of: worker, in: model.names) }

    @ViewBuilder private func task(_ now: EmployeeNow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(now.goalTitle).font(Theme.label).foregroundStyle(Theme.textMuted).lineLimit(1)
            Text(now.task.title).font(Theme.headline).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("inspector-task")
            Text(line(now)).font(Theme.label).foregroundStyle(Theme.textMuted)
                .accessibilityIdentifier("inspector-state")
        }
    }

    private func line(_ now: EmployeeNow) -> String {
        let state = now.isRunning ? now.purpose : TaskWords.state(now.task.state)
        let since = now.isRunning ? now.started.map { "since \($0.formatted(date: .omitted, time: .shortened))" } : nil
        return [state, since, now.task.modelName].compactMap(\.self).joined(separator: " · ")
    }

    private func follow(_ isOn: Bool, _ job: OfficeScene.Job) {
        if isOn { hall.follow(job) } else { hall.stopFollowing() }
    }
}
